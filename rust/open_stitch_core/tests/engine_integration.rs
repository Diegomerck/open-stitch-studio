use std::io::Cursor;

use image::{ImageFormat, Rgba, RgbaImage};
use open_stitch_core::export::pes::{encode_move, export_pes, THUMBNAIL_BYTE_LEN};
use open_stitch_core::export::pes_validator::{
    parse_and_validate_pes, sign_extend_12, sign_extend_7,
};
use open_stitch_core::fill::grating::{adjust_stagger, intersect_polygon_with_grating};
use open_stitch_core::fill::pull_comp::apply_fill_compensation;
use open_stitch_core::fill::tatami::tatami_fill_polygon;
use open_stitch_core::fill::underlay::generate_fill_object;
use open_stitch_core::geom::offset::offset_polygon;
use open_stitch_core::geom::running::{bean_running_stitch, even_running_stitch};
use open_stitch_core::model::element::{
    MachineConfig, ReverseRailsMode, SatinMethod, SatinRails, SatinSplitMethod, StitchParams,
    StitchType, StudioObject,
};
use open_stitch_core::model::geometry::{Point2D, Polygon2D, Ring2D};
use open_stitch_core::model::palette::{find_nearest, BROTHER_PALETTE};
use open_stitch_core::model::stitch_plan::{StitchColorBlock, StitchKind, StitchPlan};
use open_stitch_core::routing::autoroute::{
    autoroute_object_order, generate_stitch_plan, objects_from_document,
};
use open_stitch_core::routing::lock_stitch::relative_lock_stitches;
use open_stitch_core::satin::compensation::inset_short_stitches_sawtooth;
use open_stitch_core::satin::rails::{align_rails, plot_points_on_rails, stitch_distance};
use open_stitch_core::satin::rungs::build_flattened_sections;
use open_stitch_core::satin::split_points::get_split_points;
use open_stitch_core::satin::stitches::generate_satin_object;
use open_stitch_core::trace::vtracer_engine::{trace_image, TraceConfig};

fn rect_poly(x0: f64, y0: f64, x1: f64, y1: f64) -> Polygon2D {
    let w = (x1 - x0).abs();
    let h = (y1 - y0).abs();
    Polygon2D {
        outer: vec![
            Point2D::new(x0, y0),
            Point2D::new(x1, y0),
            Point2D::new(x1, y1),
            Point2D::new(x0, y1),
        ],
        holes: Vec::new(),
        area_mm2: w * h,
    }
}

fn donut_poly() -> Polygon2D {
    let outer = vec![
        Point2D::new(0.0, 0.0),
        Point2D::new(20.0, 0.0),
        Point2D::new(20.0, 20.0),
        Point2D::new(0.0, 20.0),
    ];
    let hole = Ring2D {
        points: vec![
            Point2D::new(6.0, 6.0),
            Point2D::new(6.0, 14.0),
            Point2D::new(14.0, 14.0),
            Point2D::new(14.0, 6.0),
        ],
    };
    Polygon2D {
        outer,
        holes: vec![hole],
        area_mm2: 400.0 - 64.0,
    }
}

fn dist(a: Point2D, b: Point2D) -> f64 {
    ((b.x - a.x).powi(2) + (b.y - a.y).powi(2)).sqrt()
}

fn make_obj(id: &str, brother_index: u8, name: &str, polys: Vec<Polygon2D>) -> StudioObject {
    StudioObject {
        id: id.to_string(),
        brother_index,
        brother_name: name.to_string(),
        color_r: 255,
        color_g: 217,
        color_b: 17,
        visible: true,
        is_dark_outline: brother_index == 20,
        stitch_type: StitchType::TatamiFill,
        polygons: polys,
        satin_rails: None,
        params: StitchParams::default(),
        has_fill: true,
        stroke_color_index: None,
        stroke_width_mm: 0.0,
    }
}

#[test]
fn geom_offset_expand_inset_and_running_stitch() {
    let sq = rect_poly(0.0, 0.0, 20.0, 20.0);
    let expanded = offset_polygon(&sq, 1.0);
    assert_eq!(expanded.len(), 1);
    assert!(
        expanded[0].area_mm2 > sq.area_mm2 + 75.0,
        "expected expanded area > 475, got {}",
        expanded[0].area_mm2
    );

    let inset = offset_polygon(&sq, -1.0);
    assert_eq!(inset.len(), 1);
    assert!(
        (inset[0].area_mm2 - 324.0).abs() < 2.0,
        "expected inset area ~324, got {}",
        inset[0].area_mm2
    );

    // Verify donut hole sign convention: expanding solid shrinks hole.
    let donut = donut_poly();
    let d_exp = offset_polygon(&donut, 1.0);
    assert_eq!(d_exp.len(), 1);
    assert_eq!(d_exp[0].holes.len(), 1);
    assert!(d_exp[0].area_mm2 > donut.area_mm2 + 80.0);

    let d_ins = offset_polygon(&donut, -1.0);
    assert_eq!(d_ins.len(), 1);
    assert_eq!(d_ins[0].holes.len(), 1);
    assert!(d_ins[0].area_mm2 < donut.area_mm2 - 80.0);

    // Zhao-Saalfeld even running stitch preserves sharp 90° corner.
    let l_shape = vec![
        Point2D::new(0.0, 0.0),
        Point2D::new(10.0, 0.0),
        Point2D::new(10.0, 10.0),
    ];
    let run = even_running_stitch(&l_shape, 2.5, 0.15);
    assert!(run.len() >= 9);
    assert!(
        run.iter().any(|p| (p.x - 10.0).abs() < 0.05 && p.y.abs() < 0.05),
        "expected exact sharp corner at (10, 0)"
    );
    for w in run.windows(2) {
        assert!(dist(w[0], w[1]) <= 2.6);
    }

    // 3x bean stitch increases stitch count vs single run.
    let bean = bean_running_stitch(&l_shape, 2.5, 0.15, 3);
    assert_eq!(bean.len(), run.len() + (run.len() - 1) * 2);
}

#[test]
fn tatami_fill_stagger_pull_comp_underpath_and_small_detail() {
    // 1. Origin-aligned 4-row stagger repeats every 4 rows.
    let s0 = adjust_stagger(Point2D::new(10.0, 0.0), 0.0, 0.4, 3.0, 4);
    let s1 = adjust_stagger(Point2D::new(10.0, 0.4), 0.0, 0.4, 3.0, 4);
    let s4 = adjust_stagger(Point2D::new(10.0, 1.6), 0.0, 0.4, 3.0, 4);
    assert!((s0.x - s1.x).abs() > 0.5, "row 1 should stagger relative to row 0");
    assert!((s0.x - s4.x).abs() < 1e-4, "row 4 should repeat row 0 phase");

    // 2. Origin-aligned grating on abutting regions lines up on exact Y coordinates.
    let left = rect_poly(0.0, 0.0, 10.0, 10.0);
    let right = rect_poly(10.0, 0.0, 20.0, 10.0);
    let r_left = intersect_polygon_with_grating(&left, 0.0, 0.4);
    let r_right = intersect_polygon_with_grating(&right, 0.0, 0.4);
    assert_eq!(r_left.len(), r_right.len());
    assert!((r_left[0][0].0.y - r_right[0][0].0.y).abs() < 1e-9);

    // 3. Directional pull compensation expands along stitch direction (0° = X) without changing Y.
    let sq = rect_poly(0.0, 0.0, 20.0, 20.0);
    let comp = apply_fill_compensation(&sq, 0.0, 0.0, 0.5, 0.0, false);
    assert_eq!(comp.len(), 1);
    let min_x = comp[0].outer.iter().map(|p| p.x).fold(f64::INFINITY, f64::min);
    let max_x = comp[0].outer.iter().map(|p| p.x).fold(f64::NEG_INFINITY, f64::max);
    let min_y = comp[0].outer.iter().map(|p| p.y).fold(f64::INFINITY, f64::min);
    let max_y = comp[0].outer.iter().map(|p| p.y).fold(f64::NEG_INFINITY, f64::max);
    assert!((max_x - min_x - 21.0).abs() < 0.05, "expected X width ~21.0, got {}", max_x - min_x);
    assert!((max_y - min_y - 20.0).abs() < 0.05, "expected Y height ~20.0, got {}", max_y - min_y);

    // Dark outlines skip pull compensation expansion.
    let dark_comp = apply_fill_compensation(&sq, 0.0, 0.0, 0.5, 0.0, true);
    let dark_min_x = dark_comp[0].outer.iter().map(|p| p.x).fold(f64::INFINITY, f64::min);
    let dark_max_x = dark_comp[0].outer.iter().map(|p| p.x).fold(f64::NEG_INFINITY, f64::max);
    assert!((dark_max_x - dark_min_x - 20.0).abs() < 0.05);

    // 4. Eulerian/Hierholzer + interior underpathing fills a donut without jumps
    // or giant backward diagonal chords across the fill.
    let sq_cmds = tatami_fill_polygon(
        &sq,
        0.0,
        0.5,
        3.0,
        2.0,
        0.15,
        4,
        true,
        0,
        None,
        None,
    );
    assert!(sq_cmds.len() > 200);
    for w in sq_cmds.windows(2) {
        assert!(
            dist(w[0].point(), w[1].point()) <= 3.5,
            "expected continuous forward Tatami tour on square, got jump {:.2} mm",
            dist(w[0].point(), w[1].point())
        );
    }

    let donut = donut_poly();
    let cmds = tatami_fill_polygon(
        &donut,
        0.0,
        0.5,
        3.0,
        2.0,
        0.15,
        4,
        true,
        0,
        None,
        None,
    );
    assert!(cmds.len() > 200, "expected rich donut tatami fill, got {}", cmds.len());
    assert!(cmds.iter().all(|c| c.kind == StitchKind::Stitch));

    // 5. Multi-angle Tatami + Edge-Run underlay increases stitch count vs bare fill,
    // and all underlay stitches are emitted BEFORE top Tatami fill stitches.
    let mut bare = make_obj("sq", 58, "Harvest Gold", vec![sq.clone()]);
    bare.params.edge_run_underlay = false;
    bare.params.tatami_underlay = false;
    bare.params.underpath = false;
    let bare_cmds = generate_fill_object(&bare, None, None);

    let mut with_ul = bare.clone();
    with_ul.params.edge_run_underlay = true;
    with_ul.params.tatami_underlay = true;
    with_ul.params.underpath = true;
    let ul_cmds = generate_fill_object(&with_ul, None, None);
    assert!(
        ul_cmds.len() > bare_cmds.len() + 50,
        "underlay should emit meaningful stabilization stitches"
    );
    let last_edge_or_tatami_ul = ul_cmds
        .iter()
        .take_while(|c| c.is_underlay || c.kind != StitchKind::Stitch)
        .count();
    assert!(
        last_edge_or_tatami_ul > 50,
        "expected leading underlay stitches before top Tatami fill, got {last_edge_or_tatami_ul}"
    );
    let first_top_idx = ul_cmds
        .iter()
        .position(|c| c.kind == StitchKind::Stitch && !c.is_underlay)
        .expect("should contain top Tatami stitches");
    assert_eq!(first_top_idx, last_edge_or_tatami_ul);

    // Packed StitchPlan encodes underlay as 3u8 and top stitches as 0u8 while
    // keeping #PES0001 export completely valid.
    let ul_plan = generate_stitch_plan(&[with_ul], &MachineConfig::default());
    let ul_block = &ul_plan.blocks[0];
    assert!(ul_block.commands.contains(&3u8), "expected packed underlay byte 3");
    assert!(ul_block.commands.contains(&0u8), "expected packed top stitch byte 0");
    let ul_pes = export_pes(&ul_plan, "UNDERLAY_TEST", 0.0, 0.0).expect("export underlay pes");
    let parsed_ul = parse_and_validate_pes(&ul_pes).expect("validate underlay pes");
    assert!(parsed_ul.moves.iter().filter(|m| m.kind == StitchKind::Stitch).count() > 200);

    // 6. Small detail (< 25 mm²) uses denser <= 0.25 mm spacing and perimeter stitch.
    let tiny = rect_poly(0.0, 0.0, 3.0, 3.0); // 9 mm²
    let tiny_cmds = tatami_fill_polygon(&tiny, 0.0, 0.40, 3.0, 2.0, 0.15, 4, true, 0, None, None);
    let coarse_rows = (3.0 / 0.40_f64).floor() as usize;
    let distinct_y = tiny_cmds.iter().filter(|c| c.y > 0.05 && c.y < 2.95).count();
    assert!(
        distinct_y > coarse_rows * 2,
        "tiny shape should use denser <=0.25mm spacing"
    );
}

#[test]
fn satin_column_rails_rungs_adaptive_spacing_sawtooth_and_underlay() {
    // 1. Auto rail reversal detects inverted rail_b.
    let rail_a = vec![Point2D::new(0.0, 0.0), Point2D::new(20.0, 0.0)];
    let rail_b_rev = vec![Point2D::new(20.0, 4.0), Point2D::new(0.0, 4.0)];
    let (a, b) = align_rails(&rail_a, &rail_b_rev, ReverseRailsMode::Automatic);
    assert!((b[0].x - 0.0).abs() < 1e-6);
    assert!((b[1].x - 20.0).abs() < 1e-6);

    // 2. Rung splitting produces two paired flattened_sections.
    let rung = Ring2D {
        points: vec![Point2D::new(10.0, -1.0), Point2D::new(10.0, 5.0)],
    };
    let sections = build_flattened_sections(&a, &b, &[rung], 0.0);
    assert_eq!(sections.len(), 2);

    // 3. Push compensation trims rail ends cleanly.
    let pushed = build_flattened_sections(&a, &b, &[], 1.0);
    assert!((pushed[0].0[0].x - 1.0).abs() < 1e-6);
    assert!((pushed[0].0.last().unwrap().x - 19.0).abs() < 1e-6);

    // 4. Adaptive 2-pass spacing on converging V-column maintains ~uniform outer spacing.
    let v_a = vec![Point2D::new(0.0, 0.0), Point2D::new(15.0, 0.0)];
    let v_b = vec![Point2D::new(0.0, 6.0), Point2D::new(15.0, 0.5)];
    let pairs = plot_points_on_rails(&[(v_a.clone(), v_b.clone())], 0.40, (0.0, 0.0), (0.0, 0.0));
    assert!(pairs.len() >= 25);
    for w in pairs.windows(2).skip(1) {
        let d = stitch_distance(w[1].0, w[1].1, w[0].0, w[0].1);
        assert!(d <= 0.70 && d >= 0.15, "unexpected adaptive spacing {d}");
    }

    // 5. Sawtooth short-stitch inset pulls closely-spaced inner stitches inward.
    let tight_pairs = vec![
        (Point2D::new(0.0, 0.0), Point2D::new(0.0, 4.0)),
        (Point2D::new(0.1, 0.0), Point2D::new(0.1, 4.0)), // < 0.25mm apart
        (Point2D::new(0.6, 0.0), Point2D::new(0.6, 4.0)),
    ];
    let saw = inset_short_stitches_sawtooth(&tight_pairs, 0.25, 15.0, 7.0, SatinSplitMethod::Default);
    assert!(saw[1].0.y > 0.4, "tight pair should be inset inward");
    assert!(saw[1].1.y < 3.6, "tight pair should be inset inward");
    assert!(saw[2].0.y.abs() < 1e-6, "normal-spaced pair should stay on rail");

    // 6. Split methods split wide satin stitches exceeding max_length.
    let p0 = Point2D::new(0.0, 0.0);
    let p1 = Point2D::new(12.0, 0.0);
    for method in [
        SatinSplitMethod::Default,
        SatinSplitMethod::Simple,
        SatinSplitMethod::Staggered,
    ] {
        let (splits, _) = get_split_points(p0, p1, p0, p1, 4.0, method, None, 1, false);
        assert!(!splits.is_empty(), "{method:?} should emit split stitches");
    }

    // 7. All 4 top-layer Satin methods + full underlay stack execute cleanly.
    for method in [
        SatinMethod::Satin,
        SatinMethod::Zigzag,
        SatinMethod::EStitch,
        SatinMethod::SStitch,
    ] {
        let mut obj = make_obj("satin", 20, "Black", Vec::new());
        obj.stitch_type = StitchType::SatinColumn;
        obj.satin_rails = Some(SatinRails {
            rail_a: a.clone(),
            rail_b: b.clone(),
            rungs: vec![Ring2D {
                points: vec![Point2D::new(10.0, -1.0), Point2D::new(10.0, 5.0)],
            }],
            reverse_mode: ReverseRailsMode::Automatic,
        });
        obj.params.satin_method = method;
        obj.params.satin_center_walk_underlay = true;
        obj.params.satin_contour_underlay = true;
        obj.params.satin_zigzag_underlay = true;
        obj.params.satin_pull_comp_mm = 0.2;
        obj.params.satin_max_stitch_length_mm = 7.0;

        let cmds = generate_satin_object(&obj, None);
        assert!(cmds.len() > 80, "{method:?}: expected underlay + top stitches, got {}", cmds.len());
    }
}

#[test]
fn routing_mst_minimizes_jumps_and_adds_lock_stitches() {
    let o_a = make_obj("a", 58, "Harvest Gold", vec![rect_poly(0.0, 0.0, 4.0, 4.0)]);
    let o_b = make_obj("b", 58, "Harvest Gold", vec![rect_poly(40.0, 0.0, 44.0, 4.0)]);
    let o_c = make_obj("c", 58, "Harvest Gold", vec![rect_poly(5.0, 0.0, 9.0, 4.0)]);

    // Naive order a -> b -> c jumps ~36+31 = 67 mm.
    // MST/DFS starting from leftmost `a` should pick a -> c -> b (~1 + 31 = 32 mm).
    let order = autoroute_object_order(&[o_a.clone(), o_b.clone(), o_c.clone()]);
    assert_eq!(order, vec!["a", "c", "b"]);

    // Verify lock stitches are emitted.
    let line = vec![Point2D::new(0.0, 0.0), Point2D::new(2.0, 0.0)];
    let tie_in = relative_lock_stitches(&line, false);
    let tie_out = relative_lock_stitches(&line, true);
    assert_eq!(tie_in.len(), 5);
    assert_eq!(tie_out.len(), 4);

    // Full plan across distant same-color objects emits trims and locks.
    let mut red = make_obj("r", 5, "Red", vec![rect_poly(0.0, 30.0, 6.0, 36.0)]);
    red.stitch_type = StitchType::TatamiFill;
    let plan = generate_stitch_plan(&[o_a, o_b, o_c, red], &MachineConfig::default());
    assert_eq!(plan.color_count, 2);
    assert!(plan.total_trims >= 1, "expected trim for long jump to object b");
    assert!(plan.total_stitches > 100);
    assert!(!plan.exceeds_hoop);
}

#[test]
fn pes_exporter_matches_golden_invariants_and_roundtrips_end_to_end() {
    // 1. Direct encode_move test for short, long, jump, trim, and >2047 subdivision
    //    with exact sign_extend_7 / sign_extend_12 round-trip verification.
    let mut buf = Vec::new();
    encode_move(15, -20, StitchKind::Stitch, &mut buf);
    assert_eq!(buf.len(), 2);
    assert_eq!(buf[0] & 0x80, 0);
    assert_eq!(buf[1] & 0x80, 0);
    assert_eq!(sign_extend_7(buf[0]), 15);
    assert_eq!(sign_extend_7(buf[1]), -20);

    buf.clear();
    encode_move(100, -100, StitchKind::Stitch, &mut buf);
    assert_eq!(buf.len(), 4);
    assert_eq!(buf[0] & 0xF0, 0x80);
    assert_eq!(buf[2] & 0xF0, 0x80);
    assert_eq!(sign_extend_12((((buf[0] & 0x0F) as u16) << 8) | buf[1] as u16), 100);
    assert_eq!(sign_extend_12((((buf[2] & 0x0F) as u16) << 8) | buf[3] as u16), -100);

    buf.clear();
    encode_move(30, -10, StitchKind::Jump, &mut buf);
    assert_eq!(buf.len(), 4);
    assert_eq!(buf[0] & 0xF0, 0x90);
    assert_eq!(buf[2] & 0xF0, 0x90);
    assert_eq!(sign_extend_12((((buf[0] & 0x0F) as u16) << 8) | buf[1] as u16), 30);
    assert_eq!(sign_extend_12((((buf[2] & 0x0F) as u16) << 8) | buf[3] as u16), -10);

    buf.clear();
    encode_move(-25, 40, StitchKind::Trim, &mut buf);
    assert_eq!(buf.len(), 4);
    assert_eq!(buf[0] & 0xF0, 0xA0);
    assert_eq!(buf[2] & 0xF0, 0xA0);
    assert_eq!(sign_extend_12((((buf[0] & 0x0F) as u16) << 8) | buf[1] as u16), -25);
    assert_eq!(sign_extend_12((((buf[2] & 0x0F) as u16) << 8) | buf[3] as u16), 40);

    buf.clear();
    encode_move(3000, -500, StitchKind::Stitch, &mut buf);
    assert_eq!(buf.len(), 7); // jump (2047,-500)=4B + stitch (953,0)=2B+1B
    // Decode subdivided move stream directly.
    let mut pos = 0usize;
    let mut decoded_moves: Vec<(i32, i32, StitchKind)> = Vec::new();
    while pos < buf.len() {
        let b0 = buf[pos];
        let mut is_jump = false;
        let dx = if (b0 & 0x80) != 0 {
            is_jump = (b0 & 0x10) != 0;
            let b1 = buf[pos + 1];
            pos += 2;
            sign_extend_12((((b0 & 0x0F) as u16) << 8) | b1 as u16)
        } else {
            pos += 1;
            sign_extend_7(b0)
        };
        let y0 = buf[pos];
        let dy = if (y0 & 0x80) != 0 {
            is_jump = is_jump || (y0 & 0x10) != 0;
            let y1 = buf[pos + 1];
            pos += 2;
            sign_extend_12((((y0 & 0x0F) as u16) << 8) | y1 as u16)
        } else {
            pos += 1;
            sign_extend_7(y0)
        };
        decoded_moves.push((
            dx,
            dy,
            if is_jump {
                StitchKind::Jump
            } else {
                StitchKind::Stitch
            },
        ));
    }
    assert_eq!(decoded_moves.len(), 2);
    assert_eq!(decoded_moves[0].2, StitchKind::Jump);
    assert_eq!(decoded_moves[0].0, 2047);
    assert_eq!(decoded_moves[1].2, StitchKind::Stitch);
    assert_eq!(decoded_moves.iter().map(|m| m.0).sum::<i32>(), 3000);
    assert_eq!(decoded_moves.iter().map(|m| m.1).sum::<i32>(), -500);

    // 2. Multi-color manual plan test matching test/pes_exporter_test.dart invariants.
    let plan = StitchPlan {
        blocks: vec![
            StitchColorBlock {
                brother_index: 5,
                brother_name: "Red".into(),
                color_r: 237,
                color_g: 23,
                color_b: 31,
                object_ids: vec!["l1".into()],
                coords_mm: vec![0.0, 0.0, 0.0, 0.0, 3.0, 0.0, 3.0, 3.0],
                commands: vec![1, 0, 0, 0],
                stitch_count: 3,
                jump_count: 1,
                trim_count: 0,
            },
            StitchColorBlock {
                brother_index: 2,
                brother_name: "Blue".into(),
                color_r: 10,
                color_g: 85,
                color_b: 163,
                object_ids: vec!["l2".into()],
                coords_mm: vec![10.0, 10.0, 10.0, 10.0, 20.0, 10.0],
                commands: vec![2, 0, 0],
                stitch_count: 2,
                jump_count: 0,
                trim_count: 1,
            },
            StitchColorBlock {
                brother_index: 20,
                brother_name: "Black".into(),
                color_r: 0,
                color_g: 0,
                color_b: 0,
                object_ids: vec!["l3".into()],
                coords_mm: vec![25.0, 25.0, 25.0, 25.0, 28.0, 28.0],
                commands: vec![2, 0, 0],
                stitch_count: 2,
                jump_count: 0,
                trim_count: 1,
            },
        ],
        total_stitches: 7,
        total_jumps: 1,
        total_trims: 2,
        color_count: 3,
        bounds: open_stitch_core::model::geometry::Bounds2D {
            min_x: 0.0,
            min_y: 0.0,
            max_x: 28.0,
            max_y: 28.0,
        },
        width_mm: 28.0,
        height_mm: 28.0,
        exceeds_hoop: false,
    };

    let bytes = export_pes(&plan, "My Logo!", 0.0, 0.0).expect("export pes");
    let parsed = parse_and_validate_pes(&bytes).expect("validate pes");
    assert_eq!(parsed.pec_offset, 22);
    assert_eq!(parsed.label, "MY LOGO_        ");
    assert_eq!(parsed.palette_indices, vec![5, 2, 20]);
    assert_eq!(parsed.color_changes, vec![0x02, 0x01]);
    assert_eq!(
        parsed.total_bytes,
        parsed.end_offset + 4 * THUMBNAIL_BYTE_LEN
    );
    assert!(parsed.moves.iter().any(|m| m.kind == StitchKind::Jump));
    assert!(parsed.moves.iter().any(|m| m.kind == StitchKind::Trim));
    assert!(parsed.moves.iter().any(|m| m.kind == StitchKind::Stitch));

    // 3. Full Phase 1 -> Phase 2 roundtrip: trace_image -> objects -> generate_stitch_plan -> export_pes.
    let mut img = RgbaImage::from_pixel(120, 120, Rgba([255, 255, 255, 255]));
    for y in 20..100 {
        for x in 20..100 {
            let dx = x as f64 - 60.0;
            let dy = y as f64 - 60.0;
            let d = (dx * dx + dy * dy).sqrt();
            if d <= 34.0 {
                img.put_pixel(x, y, Rgba([255, 217, 17, 255]));
            } else if d <= 38.0 {
                img.put_pixel(x, y, Rgba([0, 0, 0, 255]));
            }
        }
    }
    let mut png = Vec::new();
    img.write_to(&mut Cursor::new(&mut png), ImageFormat::Png)
        .unwrap();

    let doc = trace_image(
        &png,
        &TraceConfig {
            target_width_mm: 80.0,
            filter_speckle: 1,
            ..TraceConfig::default()
        },
    )
    .expect("trace");
    let objs = objects_from_document(&doc, &StitchParams::default());
    let plan2 = generate_stitch_plan(&objs, &MachineConfig::default());
    assert!(plan2.total_stitches > 500);
    assert!(plan2.color_count >= 2);
    let pes2 = export_pes(&plan2, "ROUNDTRIP", 0.0, 0.0).expect("export roundtrip");
    let parsed2 = parse_and_validate_pes(&pes2).expect("validate roundtrip");
    assert_eq!(parsed2.label, "ROUNDTRIP       ");
    assert!(!parsed2.moves.is_empty());

    // 4. Hidden objects are excluded from exported palette and stitches.
    let mut vis_red = make_obj("visible", 5, "Red", vec![rect_poly(0.0, 0.0, 10.0, 10.0)]);
    vis_red.color_r = 237;
    vis_red.color_g = 23;
    vis_red.color_b = 31;
    vis_red.stitch_type = StitchType::RunningStitch;
    vis_red.visible = true;

    let mut hidden_green = make_obj("hidden", 14, "Lime Green", vec![rect_poly(15.0, 15.0, 25.0, 25.0)]);
    hidden_green.color_r = 112;
    hidden_green.color_g = 188;
    hidden_green.color_b = 31;
    hidden_green.stitch_type = StitchType::RunningStitch;
    hidden_green.visible = false;

    let vis_plan = generate_stitch_plan(&[vis_red, hidden_green], &MachineConfig::default());
    let vis_pes = export_pes(&vis_plan, "VIS_TEST", 0.0, 0.0).expect("export vis_test");
    let parsed_vis = parse_and_validate_pes(&vis_pes).expect("validate vis_test");
    assert_eq!(parsed_vis.palette_indices, vec![5]);
}

#[test]
fn brother_palette_invariants_match_golden_vectors() {
    assert_eq!(BROTHER_PALETTE.len(), 64);
    for (i, entry) in BROTHER_PALETTE.iter().enumerate() {
        assert_eq!(entry.index as usize, i + 1);
        assert_eq!(find_nearest(entry.r, entry.g, entry.b).index, entry.index);
    }

    assert_eq!(find_nearest(255, 0, 0).index, 5); // Red
    assert_eq!(find_nearest(0, 0, 0).index, 20); // Black
    assert_eq!(find_nearest(255, 255, 255).index, 29); // White
    assert_eq!(find_nearest(255, 255, 0).index, 13); // Yellow
    assert_eq!(find_nearest(10, 85, 163).index, 2); // Blue
}

#[test]
fn open_running_and_open_satin_paths_do_not_close_loop() {
    let open_poly = Polygon2D {
        outer: vec![
            Point2D::new(0.0, 0.0),
            Point2D::new(10.0, 0.0),
            Point2D::new(20.0, 5.0),
        ],
        holes: Vec::new(),
        area_mm2: -1.0, // sentinel marking an open polyline
    };

    // 1. Open Running Stitch ends near (20, 5) instead of returning to (0, 0).
    let mut run_obj = make_obj("open_run", 20, "Black", vec![open_poly.clone()]);
    run_obj.stitch_type = StitchType::RunningStitch;
    let run_plan = generate_stitch_plan(&[run_obj], &MachineConfig::default());
    assert_eq!(run_plan.blocks.len(), 1);
    let blk = &run_plan.blocks[0];
    let last_top = (0..blk.commands.len())
        .rev()
        .find(|&i| blk.commands[i] == 0)
        .expect("should contain top running stitch");
    let lx = blk.coords_mm[2 * last_top] as f64;
    let ly = blk.coords_mm[2 * last_top + 1] as f64;
    assert!(
        dist(Point2D::new(lx, ly), Point2D::new(20.0, 5.0)) < 1.0,
        "expected open running stitch to end near (20, 5), got ({lx:.2}, {ly:.2})"
    );

    // 2. Open Satin Column generates clean stitches along the open centerline.
    let mut satin_obj = make_obj("open_satin", 20, "Black", vec![open_poly]);
    satin_obj.stitch_type = StitchType::SatinColumn;
    satin_obj.satin_rails = None;
    satin_obj.params.satin_width_mm = 2.0;
    let satin_plan = generate_stitch_plan(&[satin_obj], &MachineConfig::default());
    assert!(
        satin_plan.total_stitches > 20,
        "expected open satin stitches > 20, got {}",
        satin_plan.total_stitches
    );
    assert!(
        satin_plan.bounds.min_y >= -2.5 && satin_plan.bounds.max_y <= 7.5,
        "expected open satin Y bounds within [-2.5, 7.5], got [{:.2}, {:.2}]",
        satin_plan.bounds.min_y,
        satin_plan.bounds.max_y
    );
}

#[test]
fn concave_u_shape_tatami_has_no_exterior_chord_stitches() {
    use open_stitch_core::model::geometry::point_in_polygon;

    // U-shape with a wide concave gap spanning x in [4, 16], y in [4, 16].
    let u_poly = Polygon2D {
        outer: vec![
            Point2D::new(0.0, 0.0),
            Point2D::new(20.0, 0.0),
            Point2D::new(20.0, 16.0),
            Point2D::new(16.0, 16.0),
            Point2D::new(16.0, 4.0),
            Point2D::new(4.0, 4.0),
            Point2D::new(4.0, 16.0),
            Point2D::new(0.0, 16.0),
        ],
        holes: Vec::new(),
        area_mm2: 20.0 * 16.0 - 12.0 * 12.0,
    };

    let cmds = tatami_fill_polygon(&u_poly, 0.0, 0.5, 3.0, 2.0, 0.15, 4, true, 0, None, None);
    assert!(cmds.len() > 100);

    // No consecutive Stitch->Stitch move may cross through the concave void x in (5, 15), y > 5.
    for w in cmds.windows(2) {
        if w[0].kind == StitchKind::Stitch && w[1].kind == StitchKind::Stitch {
            for k in 1..4 {
                let t = k as f64 / 4.0;
                let mx = w[0].x + (w[1].x - w[0].x) * t;
                let my = w[0].y + (w[1].y - w[0].y) * t;
                let in_void = mx > 5.0 && mx < 15.0 && my > 5.0;
                assert!(
                    !in_void && (point_in_polygon(Point2D::new(mx, my), &u_poly)
                        || mx < 0.05 || mx > 19.95 || my < 0.05 || my > 15.95
                        || (mx > 3.95 && mx < 4.05) || (mx > 15.95 && mx < 16.05)
                        || (my > 3.95 && my < 4.05)),
                    "stitch chord ({:.2},{:.2}) -> ({:.2},{:.2}) crossed outside U-shape at ({mx:.2},{my:.2})",
                    w[0].x, w[0].y, w[1].x, w[1].y
                );
            }
        }
    }
}

#[test]
fn separate_nearby_dark_outlines_jump_instead_of_stitching_gap() {
    let left = rect_poly(0.0, 0.0, 2.0, 1.0);
    let right = rect_poly(3.0, 0.0, 5.0, 1.0); // 1.0 mm open gap between shapes
    let o1 = make_obj("d1", 20, "Black", vec![left]);
    let o2 = make_obj("d2", 20, "Black", vec![right]);

    let plan = generate_stitch_plan(&[o1, o2], &MachineConfig::default());
    assert_eq!(plan.blocks.len(), 1);
    let blk = &plan.blocks[0];
    assert!(
        blk.jump_count >= 1 || blk.trim_count >= 1,
        "expected jump/trim between separate dark outlines 1.0 mm apart"
    );

    // Ensure no consecutive Stitch->Stitch move spans across the void x in (2.15, 2.85).
    let n = blk.commands.len();
    for i in 1..n {
        if (blk.commands[i] == 0 || blk.commands[i] == 3)
            && (blk.commands[i - 1] == 0 || blk.commands[i - 1] == 3)
        {
            let x0 = blk.coords_mm[2 * (i - 1)] as f64;
            let x1 = blk.coords_mm[2 * i] as f64;
            let crosses_gap = (x0 < 2.15 && x1 > 2.85) || (x1 < 2.15 && x0 > 2.85);
            assert!(
                !crosses_gap,
                "stray stitch crossed open gap between dark outlines: {x0:.2} -> {x1:.2}"
            );
        }
    }
}

#[test]
fn thin_diagonal_dark_outline_and_annulus_emit_smooth_contours_without_inversion() {
    // 1. Thin diagonal black ribbon (length ~21 mm, width ~1.2 mm).
    let ribbon = Polygon2D {
        outer: vec![
            Point2D::new(0.0, 0.0),
            Point2D::new(15.0, 15.0),
            Point2D::new(14.1, 15.9),
            Point2D::new(-0.9, 0.9),
        ],
        holes: Vec::new(),
        area_mm2: 1.27 * 21.21,
    };
    let mut ribbon_obj = make_obj("diag_ribbon", 20, "Black", vec![ribbon.clone()]);
    ribbon_obj.is_dark_outline = true;
    let ribbon_cmds = generate_fill_object(&ribbon_obj, None, None);
    assert!(
        ribbon_cmds.len() >= 20,
        "expected smooth concentric contour stitches on diagonal ribbon, got {}",
        ribbon_cmds.len()
    );
    // All emitted stitches should hug the ribbon (no wild outlier coordinates).
    for c in &ribbon_cmds {
        assert!(
            c.x >= -1.5 && c.x <= 15.5 && c.y >= -0.5 && c.y <= 16.5,
            "unexpected outlier stitch ({:.2}, {:.2}) on diagonal ribbon",
            c.x,
            c.y
        );
    }

    // 2. Thin closed annulus (outer radius 10 mm, inner radius 8.8 mm -> 1.2 mm wall).
    let segs = 36usize;
    let make_circle = |r: f64| -> Vec<Point2D> {
        (0..segs)
            .map(|i| {
                let a = 2.0 * std::f64::consts::PI * i as f64 / segs as f64;
                Point2D::new(r * a.cos(), r * a.sin())
            })
            .collect()
    };
    let outer_r = make_circle(10.0);
    let inner_r = make_circle(8.8);
    let area = std::f64::consts::PI * (10.0 * 10.0 - 8.8 * 8.8);
    let annulus = Polygon2D {
        outer: outer_r,
        holes: vec![Ring2D { points: inner_r }],
        area_mm2: area,
    };

    // Deep inset (-1.0 mm) on a 1.2 mm wall must return empty (NEVER invert into a giant solid circle!).
    let deep_inset = offset_polygon(&annulus, -1.0);
    assert!(
        deep_inset.is_empty(),
        "deep inset of 1.2mm annulus should be empty, got {} polygons (first area {:.1})",
        deep_inset.len(),
        deep_inset.first().map(|p| p.area_mm2).unwrap_or(0.0)
    );

    let mut annulus_obj = make_obj("thin_ring", 20, "Black", vec![annulus]);
    annulus_obj.is_dark_outline = true;
    let ring_cmds = generate_fill_object(&annulus_obj, None, None);
    assert!(ring_cmds.len() >= 40);
    // No stitch should fall deep inside the hollow center (r < 8.0 mm).
    for c in &ring_cmds {
        let r = (c.x * c.x + c.y * c.y).sqrt();
        assert!(
            r >= 8.2 && r <= 10.2,
            "thin annulus emitted stitch at radius {r:.2} mm (expected [8.2, 10.2])"
        );
    }
}

#[test]
fn dst_and_jef_exporters_validate_headers_colors_moves_and_end_markers() {
    use open_stitch_core::export::dst::{export_dst, parse_and_validate_dst, DST_END_RECORD};
    use open_stitch_core::export::jef::{export_jef, parse_and_validate_jef};

    let plan = StitchPlan {
        blocks: vec![
            StitchColorBlock {
                brother_index: 5,
                brother_name: "Red".into(),
                color_r: 237,
                color_g: 23,
                color_b: 31,
                object_ids: vec!["l1".into()],
                coords_mm: vec![0.0, 0.0, 0.0, 0.0, 18.0, 0.0, 18.0, 5.0],
                commands: vec![1, 0, 0, 0],
                stitch_count: 3,
                jump_count: 1,
                trim_count: 0,
            },
            StitchColorBlock {
                brother_index: 20,
                brother_name: "Black".into(),
                color_r: 0,
                color_g: 0,
                color_b: 0,
                object_ids: vec!["l2".into()],
                coords_mm: vec![30.0, 10.0, 30.0, 10.0, 35.0, 15.0],
                commands: vec![2, 0, 0],
                stitch_count: 2,
                jump_count: 0,
                trim_count: 1,
            },
            StitchColorBlock {
                brother_index: 29,
                brother_name: "White".into(),
                color_r: 240,
                color_g: 240,
                color_b: 240,
                object_ids: vec!["l3".into()],
                coords_mm: vec![36.0, 16.0, 40.0, 16.0],
                commands: vec![1, 0],
                stitch_count: 1,
                jump_count: 1,
                trim_count: 0,
            },
        ],
        total_stitches: 6,
        total_jumps: 2,
        total_trims: 1,
        color_count: 3,
        bounds: open_stitch_core::model::geometry::Bounds2D {
            min_x: 0.0,
            min_y: 0.0,
            max_x: 40.0,
            max_y: 16.0,
        },
        width_mm: 40.0,
        height_mm: 16.0,
        exceeds_hoop: false,
    };

    // Validate .DST
    let dst_bytes = export_dst(&plan, "Phase Five!", 0.0, 0.0).expect("export dst");
    assert_eq!(
        &dst_bytes[dst_bytes.len() - 3..],
        &DST_END_RECORD,
        "DST must end with [0x00, 0x00, 0xF3]"
    );
    let parsed_dst = parse_and_validate_dst(&dst_bytes).expect("validate dst");
    assert_eq!(parsed_dst.label, "PHASE FIVE_     ");
    assert_eq!(parsed_dst.color_changes, 2);
    assert!(parsed_dst.stitch_count >= 5);
    assert!(parsed_dst.jump_count >= 2);
    assert!(parsed_dst.plus_x > 0 && parsed_dst.minus_x > 0);
    assert!(parsed_dst.plus_y > 0 && parsed_dst.minus_y > 0);

    // Validate .JEF
    let jef_bytes = export_jef(&plan, "Phase Five!", 0.0, 0.0).expect("export jef");
    assert_eq!(
        &jef_bytes[jef_bytes.len() - 2..],
        &[0x80, 0x10],
        "JEF must end with [0x80, 0x10]"
    );
    let parsed_jef = parse_and_validate_jef(&jef_bytes).expect("validate jef");
    assert_eq!(parsed_jef.thread_count, 3);
    assert_eq!(parsed_jef.stitch_offset, 116 + 8 * 3);
    assert_eq!(parsed_jef.color_changes, 2);
    assert_eq!(parsed_jef.color_ids[1], 1); // Black -> JEF #1
    assert_eq!(parsed_jef.color_ids[2], 2); // White -> JEF #2
    assert!(parsed_jef.stitch_count >= 5);
    assert!(parsed_jef.jump_count >= 2);

    // Also validate a real traced/generated StitchPlan through both exporters.
    let mut img = RgbaImage::from_pixel(100, 100, Rgba([255, 255, 255, 255]));
    for y in 20..80 {
        for x in 20..80 {
            let dx = x as f64 - 50.0;
            let dy = y as f64 - 50.0;
            let d = (dx * dx + dy * dy).sqrt();
            if d <= 24.0 {
                img.put_pixel(x, y, Rgba([255, 217, 17, 255]));
            } else if d <= 28.0 {
                img.put_pixel(x, y, Rgba([0, 0, 0, 255]));
            }
        }
    }
    let mut png = Vec::new();
    img.write_to(&mut Cursor::new(&mut png), ImageFormat::Png)
        .unwrap();
    let doc = trace_image(
        &png,
        &TraceConfig {
            target_width_mm: 60.0,
            filter_speckle: 1,
            ..TraceConfig::default()
        },
    )
    .expect("trace");
    let objs = objects_from_document(&doc, &StitchParams::default());
    let real_plan = generate_stitch_plan(&objs, &MachineConfig::default());

    let real_dst = export_dst(&real_plan, "REAL_DST", 0.0, 0.0).expect("export real dst");
    let parsed_real_dst = parse_and_validate_dst(&real_dst).expect("validate real dst");
    assert_eq!(parsed_real_dst.label, "REAL_DST        ");
    assert!(parsed_real_dst.stitch_count > 100);

    let real_jef = export_jef(&real_plan, "REAL_JEF", 0.0, 0.0).expect("export real jef");
    let parsed_real_jef = parse_and_validate_jef(&real_jef).expect("validate real jef");
    assert_eq!(parsed_real_jef.thread_count, real_plan.blocks.len());
    assert!(parsed_real_jef.stitch_count > 100);
}

#[test]
fn curved_thin_smile_arc_has_no_horizontal_chord_across_gap() {
    use open_stitch_core::model::geometry::signed_area;

    // Realistic 20 mm-wide, 1.0 mm-thick curved U-shaped smile polygon
    // arcing from (0, 0) down to (10, 5) and back up to (20, 0).
    let steps = 30usize;
    let mut upper = Vec::with_capacity(steps + 1);
    let mut lower = Vec::with_capacity(steps + 1);
    for i in 0..=steps {
        let t = i as f64 / steps as f64;
        let x = 20.0 * t;
        let y_mid = 5.0 * (std::f64::consts::PI * t).sin();
        // Local tangent & outward normal
        let dx = 20.0;
        let dy = 5.0 * std::f64::consts::PI * (std::f64::consts::PI * t).cos();
        let len = (dx * dx + dy * dy).sqrt();
        let nx = -dy / len;
        let ny = dx / len;
        upper.push(Point2D::new(x - nx * 0.5, y_mid - ny * 0.5));
        lower.push(Point2D::new(x + nx * 0.5, y_mid + ny * 0.5));
    }
    lower.reverse();
    let mut outer = upper;
    outer.extend(lower);
    let area = signed_area(&outer).abs();
    let smile = Polygon2D {
        outer,
        holes: Vec::new(),
        area_mm2: area,
    };

    let mut smile_obj = make_obj("smile", 20, "Black", vec![smile.clone()]);
    smile_obj.is_dark_outline = true;
    smile_obj.params.lock_stitches = true;

    let check_no_gap_crossing = |label: &str, pts: &[(Point2D, Point2D)]| {
        for &(a, b) in pts {
            for k in 1..16 {
                let t = k as f64 / 16.0;
                let mx = a.x + (b.x - a.x) * t;
                let my = a.y + (b.y - a.y) * t;
                let in_open_gap = mx > 4.5 && mx < 15.5 && my < 2.2;
                assert!(
                    !in_open_gap,
                    "{label}: stray stitch ({:.2},{:.2}) -> ({:.2},{:.2}) crossed smile gap at ({mx:.2},{my:.2})",
                    a.x, a.y, b.x, b.y
                );
            }
        }
    };

    // 1. Direct generate_fill_object (thin dark outline contour mode).
    let fill_cmds = generate_fill_object(&smile_obj, None, None);
    let fill_stitch_count = fill_cmds.iter().filter(|c| c.kind == StitchKind::Stitch).count();
    assert!(
        fill_stitch_count >= 30,
        "expected rich smile coverage (>= 30 stitches), got {fill_stitch_count}"
    );
    let fill_pairs: Vec<(Point2D, Point2D)> = fill_cmds
        .windows(2)
        .filter(|w| w[0].kind == StitchKind::Stitch && w[1].kind == StitchKind::Stitch)
        .map(|w| (w[0].point(), w[1].point()))
        .collect();
    check_no_gap_crossing("generate_fill_object", &fill_pairs);

    // 2. Full generate_stitch_plan (including lock stitches & MachineConfig constraints).
    let plan = generate_stitch_plan(&[smile_obj], &MachineConfig::default());
    assert_eq!(plan.blocks.len(), 1);
    let blk = &plan.blocks[0];
    assert!(blk.stitch_count >= 30);
    let mut plan_pairs = Vec::new();
    for i in 1..blk.commands.len() {
        if (blk.commands[i] == 0 || blk.commands[i] == 3)
            && (blk.commands[i - 1] == 0 || blk.commands[i - 1] == 3)
        {
            plan_pairs.push((
                Point2D::new(blk.coords_mm[2 * (i - 1)] as f64, blk.coords_mm[2 * (i - 1) + 1] as f64),
                Point2D::new(blk.coords_mm[2 * i] as f64, blk.coords_mm[2 * i + 1] as f64),
            ));
        }
    }
    check_no_gap_crossing("generate_stitch_plan", &plan_pairs);

    // 3. Direct tatami_fill_polygon on a thick curved U-smile (width 3.0 mm).
    let mut t_upper = Vec::with_capacity(steps + 1);
    let mut t_lower = Vec::with_capacity(steps + 1);
    for i in 0..=steps {
        let t = i as f64 / steps as f64;
        let x = 20.0 * t;
        let y_mid = 6.5 * (std::f64::consts::PI * t).sin();
        let dx = 20.0;
        let dy = 6.5 * std::f64::consts::PI * (std::f64::consts::PI * t).cos();
        let len = (dx * dx + dy * dy).sqrt();
        let nx = -dy / len;
        let ny = dx / len;
        t_upper.push(Point2D::new(x - nx * 1.2, y_mid - ny * 1.2));
        t_lower.push(Point2D::new(x + nx * 1.2, y_mid + ny * 1.2));
    }
    t_lower.reverse();
    let mut t_outer = t_upper;
    t_outer.extend(t_lower);
    let thick_smile = Polygon2D {
        area_mm2: signed_area(&t_outer).abs(),
        outer: t_outer,
        holes: Vec::new(),
    };
    let tatami_cmds = tatami_fill_polygon(&thick_smile, 0.0, 0.4, 3.0, 2.0, 0.1, 4, true, 0, None, None);
    let tatami_pairs: Vec<(Point2D, Point2D)> = tatami_cmds
        .windows(2)
        .filter(|w| w[0].kind == StitchKind::Stitch && w[1].kind == StitchKind::Stitch)
        .map(|w| (w[0].point(), w[1].point()))
        .collect();
    check_no_gap_crossing("tatami_fill_polygon_thick_smile", &tatami_pairs);
}

#[test]
fn thin_black_crease_preserved_and_large_curved_fill_keeps_density_and_low_jumps() {
    use open_stitch_core::model::geometry::signed_area;

    // 1. Connected #20 Black outline polygon with BOTH a thick ear tip (6x6 mm)
    //    and a thin 0.35 mm arm/belly crease extending down from y=6 to y=16.
    let ear_and_crease = Polygon2D {
        outer: vec![
            Point2D::new(0.0, 0.0),
            Point2D::new(6.0, 0.0),
            Point2D::new(6.0, 6.0),
            Point2D::new(3.35, 6.0),
            Point2D::new(3.35, 16.0),
            Point2D::new(3.0, 16.0),
            Point2D::new(3.0, 6.0),
            Point2D::new(0.0, 6.0),
        ],
        holes: Vec::new(),
        area_mm2: 36.0 + 3.5,
    };
    let mut black_obj = make_obj("ear_crease", 20, "Black", vec![ear_and_crease]);
    black_obj.is_dark_outline = true;
    let plan = generate_stitch_plan(&[black_obj], &MachineConfig::default());
    assert_eq!(plan.blocks.len(), 1);
    let blk = &plan.blocks[0];
    let has_crease_stitch = (0..blk.commands.len()).any(|i| {
        (blk.commands[i] == 0 || blk.commands[i] == 3)
            && blk.coords_mm[2 * i + 1] > 14.0
            && blk.coords_mm[2 * i] >= 2.8
            && blk.coords_mm[2 * i] <= 3.6
    });
    assert!(
        has_crease_stitch,
        "thin 0.35 mm black crease must receive stitches and never disappear"
    );
    assert!(
        blk.stitch_count >= 120,
        "expected full-density stitches on thick ear tip + crease, got {}",
        blk.stitch_count
    );
    assert!(
        blk.jump_count + blk.trim_count <= 4,
        "expected minimal jumps/trims on single connected outline, got {} jumps + {} trims",
        blk.jump_count,
        blk.trim_count
    );

    // 2. Large curved yellow polygon (R = 25 mm) with gentle concave dent fills at
    //    full 0.40 mm Tatami density with <= 2 jumps/trims.
    let segs = 64usize;
    let outer: Vec<Point2D> = (0..segs)
        .map(|i| {
            let a = 2.0 * std::f64::consts::PI * i as f64 / segs as f64;
            let r = 25.0 - 3.0 * (3.0 * a).cos();
            Point2D::new(r * a.cos(), r * a.sin())
        })
        .collect();
    let area = signed_area(&outer).abs();
    let yellow_body = Polygon2D {
        outer,
        holes: Vec::new(),
        area_mm2: area,
    };
    let mut yellow_obj = make_obj("yellow_body", 58, "Harvest Gold", vec![yellow_body]);
    yellow_obj.params.row_spacing_mm = 0.40;
    yellow_obj.params.edge_run_underlay = true;
    yellow_obj.params.tatami_underlay = false;
    let y_plan = generate_stitch_plan(&[yellow_obj], &MachineConfig::default());
    let y_blk = &y_plan.blocks[0];
    assert!(
        y_blk.stitch_count >= 1500,
        "expected full 0.40 mm Tatami density (>= 1500 stitches), got {}",
        y_blk.stitch_count
    );
    assert!(
        y_blk.jump_count + y_blk.trim_count <= 2,
        "expected <= 2 jumps/trims on large curved yellow body, got {} jumps + {} trims",
        y_blk.jump_count,
        y_blk.trim_count
    );
}

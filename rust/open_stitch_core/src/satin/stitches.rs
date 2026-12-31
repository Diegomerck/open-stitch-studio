use crate::model::element::{ReverseRailsMode, SatinMethod, StudioObject};
use crate::model::geometry::Point2D;
use crate::model::stitch_plan::StitchCommand;
use crate::satin::compensation::inset_short_stitches_sawtooth;
use crate::satin::rails::{align_rails, dist, plot_points_on_rails, rails_from_centerline, SatinSection};
use crate::satin::rungs::build_flattened_sections;
use crate::satin::split_points::get_split_points;
use crate::satin::underlay::{center_walk_underlay, contour_underlay, zigzag_underlay};

/// Generates underlay + top-layer stitches for a `SatinColumn` object.
///
/// Uses explicit `obj.satin_rails` (two rails + cross-rungs) when provided,
/// or derives smooth Chaikin two-rail columns along each polygon perimeter.
pub fn generate_satin_object(obj: &StudioObject, _start_hint: Option<Point2D>) -> Vec<StitchCommand> {
    let p = &obj.params;

    if let Some(ref sr) = obj.satin_rails {
        let (ra, rb) = align_rails(&sr.rail_a, &sr.rail_b, sr.reverse_mode);
        let sections = build_flattened_sections(&ra, &rb, &sr.rungs, p.satin_push_comp_mm);
        return generate_satin_from_sections(&sections, obj);
    }

    let mut out: Vec<StitchCommand> = Vec::new();
    for poly in &obj.polygons {
        let closed = poly.area_mm2 >= 0.0 && poly.outer.len() >= 3;
        if let Some((ra, rb)) = rails_from_centerline(&poly.outer, p.satin_width_mm, closed) {
            let (ra, rb) = align_rails(&ra, &rb, ReverseRailsMode::None);
            let sections = build_flattened_sections(&ra, &rb, &[], p.satin_push_comp_mm);
            let cmds = generate_satin_from_sections(&sections, obj);
            if !cmds.is_empty() {
                if let Some(prev) = out.last().copied() {
                    let d = dist(prev.point(), cmds[0].point());
                    if d > 3.0 {
                        out.push(StitchCommand::trim(cmds[0].x, cmds[0].y));
                    } else if d > 0.15 {
                        out.push(StitchCommand::jump(cmds[0].x, cmds[0].y));
                    }
                }
                out.extend(cmds);
            }
        }
    }
    out
}

pub fn generate_satin_from_sections(
    sections: &[SatinSection],
    obj: &StudioObject,
) -> Vec<StitchCommand> {
    if sections.is_empty() {
        return Vec::new();
    }
    let p = &obj.params;
    let mut out: Vec<StitchCommand> = Vec::new();

    // 1. Underlay stack (Center-Walk -> Contour -> Zigzag)
    if p.satin_center_walk_underlay {
        let mut ul = center_walk_underlay(
            sections,
            p.running_stitch_length_mm,
            p.running_stitch_tolerance_mm,
            1,
        );
        for cmd in &mut ul {
            cmd.is_underlay = true;
        }
        out.extend(ul);
    }
    if p.satin_contour_underlay {
        let mut ul = contour_underlay(
            sections,
            p.satin_contour_inset_mm,
            p.running_stitch_length_mm,
            p.running_stitch_tolerance_mm,
        );
        for cmd in &mut ul {
            cmd.is_underlay = true;
        }
        out.extend(ul);
    }
    if p.satin_zigzag_underlay {
        let mut ul = zigzag_underlay(
            sections,
            p.satin_zigzag_spacing_mm,
            p.satin_contour_inset_mm * 0.5,
            p.satin_max_stitch_length_mm,
        );
        for cmd in &mut ul {
            cmd.is_underlay = true;
        }
        out.extend(ul);
    }

    // 2. Top layer
    let pull_mm = if obj.is_dark_outline {
        (0.0, 0.0)
    } else {
        (p.satin_pull_comp_mm, p.satin_pull_comp_mm)
    };
    let pull_pct = if obj.is_dark_outline {
        (0.0, 0.0)
    } else {
        let r = p.satin_pull_comp_percent / 100.0;
        (r, r)
    };

    let top = match p.satin_method {
        SatinMethod::Satin => do_satin_top(sections, obj, pull_mm, pull_pct),
        SatinMethod::Zigzag => do_zigzag_top(sections, obj, pull_mm, pull_pct),
        SatinMethod::EStitch => do_e_stitch_top(sections, obj, pull_mm, pull_pct),
        SatinMethod::SStitch => do_s_stitch_top(sections, obj, pull_mm, pull_pct),
    };
    out.extend(top);
    out
}

fn do_satin_top(
    sections: &[SatinSection],
    obj: &StudioObject,
    pull_mm: (f64, f64),
    pull_pct: (f64, f64),
) -> Vec<StitchCommand> {
    let p = &obj.params;
    let pairs = plot_points_on_rails(sections, p.satin_spacing_mm, pull_mm, pull_pct);
    let short_pairs = inset_short_stitches_sawtooth(
        &pairs,
        p.satin_short_stitch_distance_mm,
        p.satin_short_stitch_inset_percent,
        p.satin_max_stitch_length_mm,
        p.satin_split_method,
    );

    let mut out = Vec::with_capacity(pairs.len() * 2);
    let mut last_pt: Option<Point2D> = None;
    let mut last_short: Option<Point2D> = None;
    let mut last_count: Option<usize> = None;

    for (i, (&(a, b), &(a_s, b_s))) in pairs.iter().zip(short_pairs.iter()).enumerate() {
        if let (Some(lp), Some(ls)) = (last_pt, last_short) {
            let (splits, _) = get_split_points(
                lp,
                a,
                ls,
                a_s,
                p.satin_max_stitch_length_mm,
                p.satin_split_method,
                last_count,
                (2 * i) as u32,
                true,
            );
            for sp in splits {
                out.push(StitchCommand::stitch(sp.x, sp.y));
            }
        }
        out.push(StitchCommand::stitch(a_s.x, a_s.y));

        let (splits, count) = get_split_points(
            a,
            b,
            a_s,
            b_s,
            p.satin_max_stitch_length_mm,
            p.satin_split_method,
            None,
            (2 * i + 1) as u32,
            false,
        );
        last_count = count;
        for sp in splits {
            out.push(StitchCommand::stitch(sp.x, sp.y));
        }
        out.push(StitchCommand::stitch(b_s.x, b_s.y));

        last_pt = Some(b);
        last_short = Some(b_s);
    }

    out
}

fn do_zigzag_top(
    sections: &[SatinSection],
    obj: &StudioObject,
    pull_mm: (f64, f64),
    pull_pct: (f64, f64),
) -> Vec<StitchCommand> {
    let p = &obj.params;
    let raw_pairs = plot_points_on_rails(sections, (p.satin_spacing_mm * 0.5).max(0.08), pull_mm, pull_pct);
    let zig_pts: Vec<Point2D> = raw_pairs
        .into_iter()
        .enumerate()
        .map(|(i, (a, b))| if i % 2 == 0 { a } else { b })
        .collect();
    let pairs: Vec<(Point2D, Point2D)> = zig_pts
        .chunks_exact(2)
        .map(|c| (c[0], c[1]))
        .collect();
    let short_pairs = inset_short_stitches_sawtooth(
        &pairs,
        p.satin_short_stitch_distance_mm,
        p.satin_short_stitch_inset_percent,
        p.satin_max_stitch_length_mm,
        p.satin_split_method,
    );

    let mut out = Vec::with_capacity(pairs.len() * 2);
    let mut last_pt: Option<Point2D> = None;
    let mut last_short: Option<Point2D> = None;

    for (i, (&(a, b), &(a_s, b_s))) in pairs.iter().zip(short_pairs.iter()).enumerate() {
        if let (Some(lp), Some(ls)) = (last_pt, last_short) {
            let (splits, _) = get_split_points(
                lp,
                a,
                ls,
                a_s,
                p.satin_max_stitch_length_mm,
                p.satin_split_method,
                None,
                (2 * i) as u32,
                true,
            );
            for sp in splits {
                out.push(StitchCommand::stitch(sp.x, sp.y));
            }
        }
        out.push(StitchCommand::stitch(a_s.x, a_s.y));

        let (splits, _) = get_split_points(
            a,
            b,
            a_s,
            b_s,
            p.satin_max_stitch_length_mm,
            p.satin_split_method,
            None,
            (2 * i + 1) as u32,
            false,
        );
        for sp in splits {
            out.push(StitchCommand::stitch(sp.x, sp.y));
        }
        out.push(StitchCommand::stitch(b_s.x, b_s.y));

        last_pt = Some(b);
        last_short = Some(b_s);
    }

    out
}

fn do_e_stitch_top(
    sections: &[SatinSection],
    obj: &StudioObject,
    pull_mm: (f64, f64),
    pull_pct: (f64, f64),
) -> Vec<StitchCommand> {
    let p = &obj.params;
    let pairs = plot_points_on_rails(sections, p.satin_spacing_mm, pull_mm, pull_pct);
    let short_pairs = inset_short_stitches_sawtooth(
        &pairs,
        p.satin_short_stitch_distance_mm,
        p.satin_short_stitch_inset_percent,
        p.satin_max_stitch_length_mm,
        p.satin_split_method,
    );

    let mut out = Vec::with_capacity(pairs.len() * 3);
    for (i, (&(a, b), &(a_s, b_s))) in pairs.iter().zip(short_pairs.iter()).enumerate() {
        let (splits, _) = get_split_points(
            a,
            b,
            a_s,
            b_s,
            p.satin_max_stitch_length_mm,
            p.satin_split_method,
            None,
            (2 * i + 1) as u32,
            false,
        );
        out.push(StitchCommand::stitch(a_s.x, a_s.y));
        for sp in &splits {
            out.push(StitchCommand::stitch(sp.x, sp.y));
        }
        out.push(StitchCommand::stitch(b_s.x, b_s.y));
        for sp in splits.iter().rev() {
            out.push(StitchCommand::stitch(sp.x, sp.y));
        }
        out.push(StitchCommand::stitch(a_s.x, a_s.y));
    }
    out
}

fn do_s_stitch_top(
    sections: &[SatinSection],
    obj: &StudioObject,
    pull_mm: (f64, f64),
    pull_pct: (f64, f64),
) -> Vec<StitchCommand> {
    let p = &obj.params;
    let pairs = plot_points_on_rails(sections, p.satin_spacing_mm, pull_mm, pull_pct);
    let short_pairs = inset_short_stitches_sawtooth(
        &pairs,
        p.satin_short_stitch_distance_mm,
        p.satin_short_stitch_inset_percent,
        p.satin_max_stitch_length_mm,
        p.satin_split_method,
    );

    let mut out = Vec::with_capacity(pairs.len() * 2);
    for (i, (&(a, b), &(a_s, b_s))) in pairs.iter().zip(short_pairs.iter()).enumerate() {
        let (splits, _) = get_split_points(
            a,
            b,
            a_s,
            b_s,
            p.satin_max_stitch_length_mm,
            p.satin_split_method,
            None,
            i as u32,
            false,
        );
        let mut rung = Vec::with_capacity(splits.len() + 2);
        rung.push(a_s);
        rung.extend(splits);
        rung.push(b_s);
        if i % 2 == 0 {
            rung.reverse();
        }
        for pt in rung {
            out.push(StitchCommand::stitch(pt.x, pt.y));
        }
    }
    out
}

use std::io::Cursor;

use image::{ImageFormat, Rgba, RgbaImage};
use open_stitch_core::model::geometry::{point_in_polygon, BezCmd, Point2D};
use open_stitch_core::trace::svg_import::import_svg;
use open_stitch_core::trace::vtracer_engine::{trace_image, TraceClusteringMode, TraceConfig};

fn encode_png(img: &RgbaImage) -> Vec<u8> {
    let mut buf = Vec::new();
    img.write_to(&mut Cursor::new(&mut buf), ImageFormat::Png)
        .expect("encode png");
    buf
}

fn fill_circle(img: &mut RgbaImage, cx: f64, cy: f64, r: f64, color: Rgba<u8>) {
    let (w, h) = img.dimensions();
    let r2 = r * r;
    for y in 0..h {
        for x in 0..w {
            let dx = x as f64 + 0.5 - cx;
            let dy = y as f64 + 0.5 - cy;
            if dx * dx + dy * dy <= r2 {
                img.put_pixel(x, y, color);
            }
        }
    }
}

fn fill_rect(img: &mut RgbaImage, x0: u32, y0: u32, x1: u32, y1: u32, color: Rgba<u8>) {
    let (w, h) = img.dimensions();
    for y in y0..y1.min(h) {
        for x in x0..x1.min(w) {
            img.put_pixel(x, y, color);
        }
    }
}

/// Builds a synthetic 240x240 flat cartoon PNG with:
/// - solid white exterior background
/// - yellow body circle with 4 px black outline ring
/// - red cheek circle
/// - small 8x5 px black nose
/// - 3 separated 2 px black toes with 3 px yellow gaps
/// - black eye containing a small 7x7 px white highlight
fn synthetic_cartoon_png() -> Vec<u8> {
    let white = Rgba([255, 255, 255, 255]);
    let black = Rgba([0, 0, 0, 255]);
    let yellow = Rgba([255, 217, 17, 255]); // Brother #58 Harvest Gold
    let red = Rgba([254, 55, 15, 255]); // Brother #28 Vermillion

    let mut img = RgbaImage::from_pixel(240, 240, white);

    // Body outer black border + yellow interior
    fill_circle(&mut img, 120.0, 120.0, 88.0, black);
    fill_circle(&mut img, 120.0, 120.0, 84.0, yellow);

    // Red cheek circle
    fill_circle(&mut img, 76.0, 134.0, 16.0, red);

    // Small 8x5 px black nose
    fill_rect(&mut img, 116, 120, 124, 125, black);

    // Black eye with interior 7x7 white highlight
    fill_circle(&mut img, 96.0, 96.0, 14.0, black);
    fill_circle(&mut img, 92.0, 92.0, 3.8, white);

    // 3 separated 2 px black toes with 3 px yellow gaps between them
    fill_rect(&mut img, 108, 176, 110, 196, black);
    fill_rect(&mut img, 113, 176, 115, 196, black);
    fill_rect(&mut img, 118, 176, 120, 196, black);

    encode_png(&img)
}

#[test]
fn vtracer_cutout_cartoon_preserves_details_and_avoids_overlap() {
    let png = synthetic_cartoon_png();
    let target_w = 90.0;
    let scale = target_w / 240.0;

    for mode in [TraceClusteringMode::ColorCluster, TraceClusteringMode::Watershed] {
        let cfg = TraceConfig {
            clustering: mode,
            target_width_mm: target_w,
            filter_speckle: 1,
            layer_difference: 16,
            watershed_detail: 128,
            ..TraceConfig::default()
        };

        let doc = trace_image(&png, &cfg).unwrap_or_else(|e| panic!("{mode:?} failed: {e}"));
        assert!((doc.width_mm - 90.0).abs() < 1e-6);
        assert!((doc.height_mm - 90.0).abs() < 1e-6);
        assert!(!doc.shapes.is_empty(), "{mode:?}: expected traced shapes");

        // No giant background white shape covering the canvas.
        let giant_white = doc
            .shapes
            .iter()
            .any(|s| s.brother_index == 29 && s.total_area_mm2 > 2000.0);
        assert!(
            !giant_white,
            "{mode:?}: exterior white background should be stripped"
        );

        let has_yellow = doc.shapes.iter().any(|s| s.brother_index == 58);
        let has_black = doc.shapes.iter().any(|s| s.brother_index == 20);
        let has_red = doc.shapes.iter().any(|s| s.brother_index == 28);
        let has_white_highlight = doc
            .shapes
            .iter()
            .any(|s| s.brother_index == 29 && s.total_area_mm2 < 40.0);

        assert!(has_yellow, "{mode:?}: missing yellow body");
        assert!(has_black, "{mode:?}: missing black outline/details");
        assert!(has_red, "{mode:?}: missing red cheek");
        assert!(
            has_white_highlight,
            "{mode:?}: missing interior white eye highlight"
        );

        // Cutout non-overlapping invariant: an interior yellow sample point
        // must be inside a yellow polygon and NOT inside any black polygon.
        let yellow_sample = Point2D::new(150.0 * scale, 120.0 * scale);
        let in_yellow = doc
            .shapes
            .iter()
            .filter(|s| s.brother_index == 58)
            .any(|s| s.polygons.iter().any(|p| point_in_polygon(yellow_sample, p)));
        let in_black = doc
            .shapes
            .iter()
            .filter(|s| s.brother_index == 20)
            .any(|s| s.polygons.iter().any(|p| point_in_polygon(yellow_sample, p)));

        assert!(
            in_yellow,
            "{mode:?}: interior yellow sample should lie inside yellow polygon"
        );
        assert!(
            !in_black,
            "{mode:?}: cutout black shape must NOT cover interior yellow fill"
        );

        // Verify smooth cubic Bezier curves are emitted.
        let has_cubic = doc.shapes.iter().any(|s| {
            s.subpaths
                .iter()
                .any(|sp| sp.commands.iter().any(|c| matches!(c, BezCmd::CubicTo { .. })))
        });
        assert!(has_cubic, "{mode:?}: expected smooth CubicTo curves");

        // Verify white highlight is sorted after black outlines (on top).
        let last_black = doc
            .shapes
            .iter()
            .rposition(|s| s.is_dark_outline)
            .unwrap_or(0);
        let first_small_white = doc
            .shapes
            .iter()
            .position(|s| s.brother_index == 29 && s.total_area_mm2 < 40.0)
            .unwrap();
        assert!(
            first_small_white > last_black,
            "{mode:?}: small white highlight should sort after dark outlines"
        );
    }
}

#[test]
fn vtracer_transparent_png_preserves_hole() {
    let transparent = Rgba([0, 0, 0, 0]);
    let blue = Rgba([10, 85, 163, 255]); // Brother #2 Blue

    let mut img = RgbaImage::from_pixel(120, 120, transparent);
    fill_circle(&mut img, 60.0, 60.0, 44.0, blue);
    fill_circle(&mut img, 60.0, 60.0, 20.0, transparent);
    let png = encode_png(&img);

    let cfg = TraceConfig {
        target_width_mm: 60.0,
        filter_speckle: 1,
        ..TraceConfig::default()
    };

    let doc = trace_image(&png, &cfg).expect("trace donut");
    assert_eq!(doc.shapes.len(), 1, "expected only the blue donut shape");
    assert_eq!(doc.shapes[0].brother_index, 2);
    assert!(
        doc.shapes[0].polygons.iter().any(|p| p.holes.len() == 1),
        "expected donut polygon to preserve 1 interior hole"
    );
}

#[test]
fn svg_import_transforms_and_holes() {
    let svg = r##"
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" width="100" height="100">
  <g transform="translate(10, 20) scale(2)">
    <circle id="dot" cx="10" cy="10" r="5" fill="#FE370F" />
  </g>
  <path id="frame" fill="#FFD911" fill-rule="evenodd"
    d="M 50 10 L 90 10 L 90 50 L 50 50 Z M 60 20 L 80 20 L 80 40 L 60 40 Z" />
</svg>
"##;

    let doc = import_svg(svg, 100.0).expect("import svg");
    assert!((doc.width_mm - 100.0).abs() < 1e-6);
    assert!((doc.height_mm - 100.0).abs() < 1e-6);
    assert_eq!(doc.shapes.len(), 2);

    let dot = doc.shapes.iter().find(|s| s.id == "dot_fill").expect("dot");
    assert_eq!(dot.brother_index, 28); // Vermillion
    // Center after translate(10, 20) scale(2) of (10,10) r=5 -> (30, 40) r=10
    assert!((dot.bounds.min_x - 20.0).abs() < 0.25);
    assert!((dot.bounds.max_x - 40.0).abs() < 0.25);
    assert!((dot.bounds.min_y - 30.0).abs() < 0.25);
    assert!((dot.bounds.max_y - 50.0).abs() < 0.25);

    let frame = doc
        .shapes
        .iter()
        .find(|s| s.id == "frame_fill")
        .expect("frame");
    assert_eq!(frame.brother_index, 58); // Harvest Gold
    assert_eq!(frame.polygons.len(), 1);
    assert_eq!(frame.polygons[0].holes.len(), 1);
    // Outer 40x40 = 1600, hole 20x20 = 400 -> net area 1200 mm²
    assert!((frame.total_area_mm2 - 1200.0).abs() < 1.0);
}

#[test]
fn vtracer_absorbs_tiny_brown_smile_tip_and_dark_olive_eye_dots_into_black() {
    let white = Rgba([255, 255, 255, 255]);
    let black = Rgba([0, 0, 0, 255]);
    let yellow = Rgba([255, 217, 17, 255]); // Brother #58 Harvest Gold
    let red = Rgba([254, 55, 15, 255]); // Brother #28 Vermillion
    let aa_olive_eye = Rgba([68, 76, 10, 255]); // AA olive-brown tint inside eye
    let aa_brown_tip = Rgba([130, 96, 40, 255]); // Tiny < 0.5 mm² brown tip touching smile end
    let mid_brown_detail = Rgba([150, 95, 28, 255]); // Larger > 0.8 mm² detail touching black (must NOT be absorbed)

    // 320x320 at 90 mm width -> 0.28125 mm/px -> 0.079 mm²/px.
    let mut img = RgbaImage::from_pixel(320, 320, white);
    fill_circle(&mut img, 160.0, 160.0, 118.0, black);
    fill_circle(&mut img, 160.0, 160.0, 112.0, yellow);
    fill_circle(&mut img, 96.0, 178.0, 18.0, red);

    // Black eye with interior white catchlight and tiny AA olive-brown dot.
    fill_circle(&mut img, 128.0, 126.0, 20.0, black);
    fill_circle(&mut img, 122.0, 120.0, 6.0, white);
    fill_rect(&mut img, 134, 132, 138, 136, aa_olive_eye);

    // Smile arc in black with a tiny 2x2 px (~0.32 mm²) warm-brown AA tip touching its right end.
    for x in 130..190 {
        let t = (x - 130) as f64 / 60.0;
        let y = (196.0 + 16.0 * (std::f64::consts::PI * t).sin()).round() as u32;
        fill_rect(&mut img, x, y, x + 1, y + 4, black);
    }
    fill_rect(&mut img, 190, 196, 192, 198, aa_brown_tip);

    // Thin 3 px black arm/belly crease that must remain intact as #20 Black
    // (visioncortex's `patch_good` drops <3 px thread-like patches when `filter_speckle > 0`).
    fill_rect(&mut img, 108, 224, 111, 256, black);

    // Larger (> 0.8 mm², 6x6 px = 2.8 mm²) non-black brown detail touching black outline (kept separate).
    fill_rect(&mut img, 206, 206, 212, 212, mid_brown_detail);

    let png = encode_png(&img);
    let cfg = TraceConfig {
        target_width_mm: 90.0,
        filter_speckle: 1,
        ..TraceConfig::default()
    };

    let doc = trace_image(&png, &cfg).expect("trace");
    assert!(
        !doc.shapes.iter().any(|s| s.brother_index == 41),
        "must not emit #41 Dark Olive shape in traced eyes"
    );
    assert!(
        !doc.shapes
            .iter()
            .any(|s| s.brother_index != 20 && s.brother_index != 29 && s.total_area_mm2 < 0.5),
        "tiny dark/brown edge specks (< 0.5 mm²) touching #20 Black should be absorbed"
    );
    assert!(
        doc.shapes
            .iter()
            .any(|s| s.brother_index != 20 && s.brother_index != 29 && s.brother_index != 58 && s.brother_index != 28 && s.total_area_mm2 >= 0.8),
        "larger non-black detail (> 0.8 mm²) touching black must NOT be absorbed"
    );
    assert!(doc.shapes.iter().any(|s| s.brother_index == 58)); // Harvest Gold
    assert!(doc.shapes.iter().any(|s| s.brother_index == 28)); // Vermillion
    assert!(doc.shapes.iter().any(|s| s.brother_index == 20)); // Black
    assert!(doc
        .shapes
        .iter()
        .any(|s| s.brother_index == 29 && s.total_area_mm2 < 40.0)); // White highlight preserved
    // Verify the thin 3 px black crease (y ~ 63..72 mm, x ~ 30.8 mm) survived in #20 Black.
    let scale = 90.0 / 320.0;
    let crease_pt = Point2D::new(109.5 * scale, 240.0 * scale);
    assert!(
        doc.shapes
            .iter()
            .filter(|s| s.brother_index == 20)
            .any(|s| s.polygons.iter().any(|p| point_in_polygon(crease_pt, p))),
        "thin 3 px black arm/belly crease at ({:.2}, {:.2}) must be preserved",
        crease_pt.x,
        crease_pt.y
    );
}

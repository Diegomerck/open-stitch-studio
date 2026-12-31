use std::fmt::Write as _;

use anyhow::{bail, Result};

use crate::model::element::{StitchType, StudioObject};
use crate::model::geometry::Point2D;

fn xml_escape(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for ch in input.chars() {
        match ch {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&apos;"),
            _ => out.push(ch),
        }
    }
    out
}

fn stitch_type_slug(t: StitchType) -> &'static str {
    match t {
        StitchType::TatamiFill => "tatami_fill",
        StitchType::TatamiWithOutline => "tatami_with_outline",
        StitchType::SatinColumn => "satin_column",
        StitchType::RunningStitch => "running_stitch",
    }
}

fn append_ring_path_data(out: &mut String, ring: &[Point2D], min_x: f64, min_y: f64, closed: bool) {
    if ring.is_empty() {
        return;
    }
    let first = ring[0];
    let _ = write!(out, "M {:.3} {:.3}", first.x - min_x, first.y - min_y);
    for p in &ring[1..] {
        let _ = write!(out, " L {:.3} {:.3}", p.x - min_x, p.y - min_y);
    }
    if closed {
        out.push_str(" Z");
    }
}

/// Exports visible vector layers from `objects` as a standalone millimeter SVG.
pub fn export_svg(objects: &[StudioObject], label: &str) -> Result<String> {
    let visible: Vec<&StudioObject> = objects
        .iter()
        .filter(|o| {
            o.visible
                && (!o.polygons.is_empty()
                    || o.satin_rails
                        .as_ref()
                        .is_some_and(|sr| !sr.rail_a.is_empty() || !sr.rail_b.is_empty()))
        })
        .collect();

    if visible.is_empty() {
        bail!("No visible vector objects to export as SVG");
    }

    let mut min_x = f64::INFINITY;
    let mut min_y = f64::INFINITY;
    let mut max_x = f64::NEG_INFINITY;
    let mut max_y = f64::NEG_INFINITY;

    let mut include = |p: Point2D| {
        if !p.x.is_finite() || !p.y.is_finite() {
            return;
        }
        if p.x < min_x {
            min_x = p.x;
        }
        if p.y < min_y {
            min_y = p.y;
        }
        if p.x > max_x {
            max_x = p.x;
        }
        if p.y > max_y {
            max_y = p.y;
        }
    };

    for obj in &visible {
        for poly in &obj.polygons {
            for &p in &poly.outer {
                include(p);
            }
            for h in &poly.holes {
                for &p in &h.points {
                    include(p);
                }
            }
        }
        if let Some(sr) = &obj.satin_rails {
            for &p in &sr.rail_a {
                include(p);
            }
            for &p in &sr.rail_b {
                include(p);
            }
            for rung in &sr.rungs {
                for &p in &rung.points {
                    include(p);
                }
            }
        }
    }

    if !min_x.is_finite() || !min_y.is_finite() {
        bail!("Vector objects contain no finite coordinates");
    }

    let width = (max_x - min_x).max(0.1);
    let height = (max_y - min_y).max(0.1);
    let safe_label = if label.trim().is_empty() {
        "OPEN_STITCH"
    } else {
        label.trim()
    };

    let mut svg = String::with_capacity(1024);
    svg.push_str("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n");
    let _ = writeln!(
        svg,
        "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"{width:.3}mm\" height=\"{height:.3}mm\" viewBox=\"0 0 {width:.3} {height:.3}\">"
    );
    let _ = writeln!(svg, "  <title>{}</title>", xml_escape(safe_label));

    for obj in visible {
        let hex = format!("#{:02X}{:02X}{:02X}", obj.color_r, obj.color_g, obj.color_b);
        let id = xml_escape(&obj.id);
        let brother_name = xml_escape(&obj.brother_name);
        let st_slug = stitch_type_slug(obj.stitch_type);

        if obj.stitch_type == StitchType::SatinColumn {
            if let Some(sr) = &obj.satin_rails {
                let mut d = String::new();
                if sr.rail_a.len() >= 2 {
                    append_ring_path_data(&mut d, &sr.rail_a, min_x, min_y, false);
                }
                if sr.rail_b.len() >= 2 {
                    if !d.is_empty() {
                        d.push(' ');
                    }
                    append_ring_path_data(&mut d, &sr.rail_b, min_x, min_y, false);
                }
                for rung in &sr.rungs {
                    if rung.points.len() >= 2 {
                        if !d.is_empty() {
                            d.push(' ');
                        }
                        append_ring_path_data(&mut d, &rung.points, min_x, min_y, false);
                    }
                }
                if !d.is_empty() {
                    let _ = writeln!(
                        svg,
                        "  <path id=\"{id}\" d=\"{d}\" fill=\"none\" stroke=\"{hex}\" stroke-width=\"0.4\" stroke-linecap=\"round\" stroke-linejoin=\"round\" data-brother-index=\"{}\" data-brother-name=\"{brother_name}\" data-stitch-type=\"{st_slug}\"/>",
                        obj.brother_index
                    );
                }
                continue;
            }
        }

        // Group closed fill polygons into one compound path per object when
        // possible, and emit open paths as strokes.
        let mut fill_d = String::new();
        let mut stroke_d = String::new();

        for poly in &obj.polygons {
            let is_open = poly.area_mm2 < 0.0 || poly.outer.len() < 3;
            let force_stroke =
                is_open || obj.stitch_type == StitchType::RunningStitch || obj.stitch_type == StitchType::SatinColumn;

            if force_stroke {
                if poly.outer.len() >= 2 {
                    if !stroke_d.is_empty() {
                        stroke_d.push(' ');
                    }
                    append_ring_path_data(&mut stroke_d, &poly.outer, min_x, min_y, !is_open);
                }
            } else {
                if !fill_d.is_empty() {
                    fill_d.push(' ');
                }
                append_ring_path_data(&mut fill_d, &poly.outer, min_x, min_y, true);
                for hole in &poly.holes {
                    if hole.points.len() >= 3 {
                        fill_d.push(' ');
                        append_ring_path_data(&mut fill_d, &hole.points, min_x, min_y, true);
                    }
                }
            }
        }

        if !fill_d.is_empty() {
            let stroke_attr = if obj.stitch_type == StitchType::TatamiWithOutline {
                format!("stroke=\"{hex}\" stroke-width=\"0.3\"")
            } else {
                "stroke=\"none\"".to_string()
            };
            let _ = writeln!(
                svg,
                "  <path id=\"{id}\" d=\"{fill_d}\" fill=\"{hex}\" fill-rule=\"evenodd\" {stroke_attr} data-brother-index=\"{}\" data-brother-name=\"{brother_name}\" data-stitch-type=\"{st_slug}\"/>",
                obj.brother_index
            );
        }

        if !stroke_d.is_empty() {
            let stroke_width = if obj.stitch_type == StitchType::SatinColumn {
                obj.params.satin_width_mm.max(0.2)
            } else {
                0.4
            };
            let _ = writeln!(
                svg,
                "  <path id=\"{id}\" d=\"{stroke_d}\" fill=\"none\" stroke=\"{hex}\" stroke-width=\"{stroke_width:.2}\" stroke-linecap=\"round\" stroke-linejoin=\"round\" data-brother-index=\"{}\" data-brother-name=\"{brother_name}\" data-stitch-type=\"{st_slug}\"/>",
                obj.brother_index
            );
        }
    }

    svg.push_str("</svg>\n");
    Ok(svg)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::element::StitchParams;
    use crate::model::geometry::{Polygon2D, Ring2D};
    use crate::trace::svg_import::import_svg;

    fn make_obj(id: &str, stitch_type: StitchType, polys: Vec<Polygon2D>) -> StudioObject {
        StudioObject {
            id: id.to_string(),
            brother_index: 58,
            brother_name: "Harvest & Gold".to_string(),
            color_r: 255,
            color_g: 217,
            color_b: 17,
            visible: true,
            is_dark_outline: false,
            stitch_type,
            polygons: polys,
            satin_rails: None,
            params: StitchParams::default(),
        }
    }

    #[test]
    fn export_svg_emits_mm_dimensions_escapes_xml_and_round_trips() {
        let donut = Polygon2D {
            outer: vec![
                Point2D::new(10.0, 10.0),
                Point2D::new(50.0, 10.0),
                Point2D::new(50.0, 50.0),
                Point2D::new(10.0, 50.0),
            ],
            holes: vec![Ring2D {
                points: vec![
                    Point2D::new(20.0, 20.0),
                    Point2D::new(20.0, 40.0),
                    Point2D::new(40.0, 40.0),
                    Point2D::new(40.0, 20.0),
                ],
            }],
            area_mm2: 1200.0,
        };
        let open_line = Polygon2D {
            outer: vec![Point2D::new(10.0, 55.0), Point2D::new(50.0, 55.0)],
            holes: Vec::new(),
            area_mm2: -1.0,
        };

        let objects = vec![
            make_obj("donut<1>", StitchType::TatamiFill, vec![donut]),
            make_obj("line_1", StitchType::RunningStitch, vec![open_line]),
        ];

        let svg = export_svg(&objects, "Test <A&B>").expect("svg export should succeed");
        assert!(svg.contains("width=\"40.000mm\" height=\"45.000mm\""));
        assert!(svg.contains("<title>Test &lt;A&amp;B&gt;</title>"));
        assert!(svg.contains("fill-rule=\"evenodd\""));
        assert!(svg.contains("data-brother-name=\"Harvest &amp; Gold\""));
        assert!(svg.contains("id=\"donut&lt;1&gt;\""));
        assert!(svg.contains("fill=\"none\""));

        // Verify SVG parses back cleanly through usvg / import_svg.
        let doc = import_svg(&svg, 40.0).expect("exported svg should re-import cleanly");
        assert_eq!(doc.shapes.len(), 2);
        assert_eq!(doc.shapes[0].polygons[0].holes.len(), 1);
    }

    #[test]
    fn export_svg_rejects_empty_objects() {
        let err = export_svg(&[], "EMPTY").unwrap_err();
        assert!(err.to_string().contains("No visible vector objects"));
    }
}

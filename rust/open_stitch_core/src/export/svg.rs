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
        let fill_hex = format!("#{:02X}{:02X}{:02X}", obj.color_r, obj.color_g, obj.color_b);
        let has_vector_stroke = obj.stroke_color_index.is_some() && obj.stroke_width_mm > 0.0;
        let stroke_hex = obj.stroke_color_index.map(|idx| {
            let c = crate::model::palette::by_index(idx);
            format!("#{:02X}{:02X}{:02X}", c.r, c.g, c.b)
        });
        let stroke_data_attr = obj
            .stroke_color_index
            .map(|idx| format!(" data-stroke-brother-index=\"{idx}\""))
            .unwrap_or_default();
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
                    let s_hex = stroke_hex.as_deref().unwrap_or(&fill_hex);
                    let s_w = if has_vector_stroke {
                        obj.stroke_width_mm
                    } else {
                        0.4
                    };
                    let _ = writeln!(
                        svg,
                        "  <path id=\"{id}\" d=\"{d}\" fill=\"none\" stroke=\"{s_hex}\" stroke-width=\"{s_w:.2}\" stroke-linecap=\"round\" stroke-linejoin=\"round\" data-brother-index=\"{}\" data-brother-name=\"{brother_name}\" data-stitch-type=\"{st_slug}\"{stroke_data_attr}/>",
                        obj.brother_index
                    );
                }
                continue;
            }
        }

        // Group closed polygons into one compound path per object, and emit
        // open paths as strokes.
        let mut closed_d = String::new();
        let mut stroke_d = String::new();

        for poly in &obj.polygons {
            let is_open = poly.area_mm2 < 0.0 || poly.outer.len() < 3;
            let force_open_stroke = is_open
                || (!has_vector_stroke
                    && obj.has_fill
                    && (obj.stitch_type == StitchType::RunningStitch
                        || obj.stitch_type == StitchType::SatinColumn));

            if force_open_stroke {
                if poly.outer.len() >= 2 {
                    if !stroke_d.is_empty() {
                        stroke_d.push(' ');
                    }
                    append_ring_path_data(&mut stroke_d, &poly.outer, min_x, min_y, !is_open);
                }
            } else {
                if !closed_d.is_empty() {
                    closed_d.push(' ');
                }
                append_ring_path_data(&mut closed_d, &poly.outer, min_x, min_y, true);
                for hole in &poly.holes {
                    if hole.points.len() >= 3 {
                        closed_d.push(' ');
                        append_ring_path_data(&mut closed_d, &hole.points, min_x, min_y, true);
                    }
                }
            }
        }

        if !closed_d.is_empty() {
            let (fill_attr, stroke_attr) = if obj.has_fill && has_vector_stroke {
                let s_hex = stroke_hex.as_deref().unwrap_or(&fill_hex);
                (
                    format!("fill=\"{fill_hex}\" fill-rule=\"evenodd\""),
                    format!(
                        "stroke=\"{s_hex}\" stroke-width=\"{:.2}\" stroke-linecap=\"round\" stroke-linejoin=\"round\"{stroke_data_attr}",
                        obj.stroke_width_mm
                    ),
                )
            } else if obj.has_fill {
                let stroke_part = if obj.stitch_type == StitchType::TatamiWithOutline {
                    format!("stroke=\"{fill_hex}\" stroke-width=\"0.3\"")
                } else {
                    "stroke=\"none\"".to_string()
                };
                (
                    format!("fill=\"{fill_hex}\" fill-rule=\"evenodd\""),
                    stroke_part,
                )
            } else if has_vector_stroke {
                let s_hex = stroke_hex.as_deref().unwrap_or(&fill_hex);
                (
                    "fill=\"none\"".to_string(),
                    format!(
                        "stroke=\"{s_hex}\" stroke-width=\"{:.2}\" stroke-linecap=\"round\" stroke-linejoin=\"round\"{stroke_data_attr}",
                        obj.stroke_width_mm
                    ),
                )
            } else {
                // Keep geometry visible even if both fill & stroke are turned off.
                (
                    "fill=\"none\"".to_string(),
                    format!("stroke=\"{fill_hex}\" stroke-width=\"0.4\""),
                )
            };
            let _ = writeln!(
                svg,
                "  <path id=\"{id}\" d=\"{closed_d}\" {fill_attr} {stroke_attr} data-brother-index=\"{}\" data-brother-name=\"{brother_name}\" data-stitch-type=\"{st_slug}\"/>",
                obj.brother_index
            );
        }

        if !stroke_d.is_empty() {
            let s_hex = stroke_hex.as_deref().unwrap_or(&fill_hex);
            let stroke_width = if has_vector_stroke {
                obj.stroke_width_mm
            } else if obj.stitch_type == StitchType::SatinColumn {
                obj.params.satin_width_mm.max(0.2)
            } else {
                0.4
            };
            let _ = writeln!(
                svg,
                "  <path id=\"{id}\" d=\"{stroke_d}\" fill=\"none\" stroke=\"{s_hex}\" stroke-width=\"{stroke_width:.2}\" stroke-linecap=\"round\" stroke-linejoin=\"round\" data-brother-index=\"{}\" data-brother-name=\"{brother_name}\" data-stitch-type=\"{st_slug}\"{stroke_data_attr}/>",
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
            has_fill: true,
            stroke_color_index: None,
            stroke_width_mm: 0.0,
        }
    }

    #[test]
    fn export_svg_supports_fill_only_stroke_only_and_fill_plus_stroke() {
        let rect = Polygon2D {
            outer: vec![
                Point2D::new(0.0, 0.0),
                Point2D::new(20.0, 0.0),
                Point2D::new(20.0, 20.0),
                Point2D::new(0.0, 20.0),
            ],
            holes: Vec::new(),
            area_mm2: 400.0,
        };

        let fill_only = make_obj("fill_only", StitchType::TatamiFill, vec![rect.clone()]);

        let mut stroke_only = make_obj("stroke_only", StitchType::TatamiFill, vec![rect.clone()]);
        stroke_only.has_fill = false;
        stroke_only.stroke_color_index = Some(20); // Black #000000
        stroke_only.stroke_width_mm = 1.25;

        let mut fill_and_stroke = make_obj("fill_and_stroke", StitchType::TatamiFill, vec![rect]);
        fill_and_stroke.has_fill = true;
        fill_and_stroke.stroke_color_index = Some(5); // Red #ED171F
        fill_and_stroke.stroke_width_mm = 0.80;

        let svg = export_svg(&[fill_only, stroke_only, fill_and_stroke], "APPEARANCE")
            .expect("svg export should succeed");

        assert!(svg.contains("id=\"fill_only\""));
        assert!(svg.contains("fill=\"#FFD911\" fill-rule=\"evenodd\" stroke=\"none\""));

        assert!(svg.contains("id=\"stroke_only\""));
        assert!(svg.contains("fill=\"none\" stroke=\"#000000\" stroke-width=\"1.25\""));

        assert!(svg.contains("id=\"fill_and_stroke\""));
        assert!(svg.contains("fill=\"#FFD911\" fill-rule=\"evenodd\" stroke=\"#ED171F\" stroke-width=\"0.80\""));

        let doc = import_svg(&svg, 20.0).expect("exported svg should re-import cleanly");
        // fill_only (1 fill) + stroke_only (1 stroke) + fill_and_stroke (1 fill + 1 stroke) = 4 shapes.
        assert_eq!(doc.shapes.len(), 4);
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

use anyhow::{bail, Context, Result};
use kurbo::{BezPath, Point};
use usvg::tiny_skia_path::{PathSegment, Transform};

use crate::model::geometry::{
    classify_rings_into_polygons, compute_bounds, flatten_bez_path_to_rings, BezCmd,
    VectorDocument, VectorShape, VectorSubPath,
};
use crate::model::palette;

const DEFAULT_SVG_FLATTEN_TOL_MM: f64 = 0.06;

/// Parses an SVG string into our shared millimeter `VectorDocument` IR.
pub fn import_svg(svg_text: &str, target_width_mm: f64) -> Result<VectorDocument> {
    if svg_text.trim().is_empty() {
        bail!("svg_text cannot be empty");
    }
    if !target_width_mm.is_finite() || target_width_mm <= 0.0 {
        bail!("target_width_mm must be positive and finite");
    }

    let options = usvg::Options::default();
    let resolvers = usvg::Resolvers::default();
    let tree =
        usvg::Tree::from_str(svg_text, &options, &resolvers).context("failed to parse SVG")?;

    let size = tree.size();
    let src_w = size.width() as f64;
    let src_h = size.height() as f64;
    if src_w <= 0.0 || src_h <= 0.0 {
        bail!("SVG viewBox/dimensions must be positive");
    }

    let scale = target_width_mm / src_w;
    let width_mm = target_width_mm;
    let height_mm = src_h * scale;

    let mut shapes = Vec::new();
    let mut counter = 0usize;
    collect_group(tree.root(), scale, &mut shapes, &mut counter);

    Ok(VectorDocument {
        source_width_px: src_w.round().max(1.0) as u32,
        source_height_px: src_h.round().max(1.0) as u32,
        width_mm,
        height_mm,
        shapes,
    })
}

fn collect_group(
    group: &usvg::Group,
    scale: f64,
    shapes: &mut Vec<VectorShape>,
    counter: &mut usize,
) {
    for node in group.children() {
        match node {
            usvg::Node::Group(g) => {
                collect_group(g, scale, shapes, counter);
            }
            usvg::Node::Path(path) => {
                if !path.is_visible() {
                    continue;
                }
                let xf = path.abs_transform();
                let (subpaths, kurbo_path) = convert_usvg_path(path.data(), xf, scale);
                if subpaths.is_empty() {
                    continue;
                }

                let base_id = path.id();

                if let Some(fill) = path.fill() {
                    if fill.opacity().get() > 0.0 {
                        if let usvg::Paint::Color(c) = fill.paint() {
                            let rings = flatten_bez_path_to_rings(
                                &kurbo_path,
                                DEFAULT_SVG_FLATTEN_TOL_MM,
                            );
                            let polygons = classify_rings_into_polygons(rings);
                            if !polygons.is_empty() {
                                let total_area_mm2: f64 =
                                    polygons.iter().map(|p| p.area_mm2).sum();
                                let bounds = compute_bounds(&polygons, &subpaths);
                                let brother = palette::find_nearest(c.red, c.green, c.blue);
                                let is_dark = brother.index == 20
                                    || palette::is_dark_ink(c.red, c.green, c.blue);
                                let id = if base_id.is_empty() {
                                    format!("svg_fill_{}", *counter)
                                } else {
                                    format!("{base_id}_fill")
                                };
                                *counter += 1;

                                shapes.push(VectorShape {
                                    id,
                                    color_r: c.red,
                                    color_g: c.green,
                                    color_b: c.blue,
                                    color_a: (fill.opacity().get() * 255.0).round() as u8,
                                    brother_index: brother.index,
                                    brother_name: brother.name.to_string(),
                                    brother_r: brother.r,
                                    brother_g: brother.g,
                                    brother_b: brother.b,
                                    is_dark_outline: is_dark,
                                    stroke_width_mm: None,
                                    subpaths: subpaths.clone(),
                                    polygons,
                                    bounds,
                                    total_area_mm2,
                                });
                            }
                        }
                    }
                }

                if let Some(stroke) = path.stroke() {
                    if stroke.opacity().get() > 0.0 {
                        if let usvg::Paint::Color(c) = stroke.paint() {
                            let rings = flatten_bez_path_to_rings(
                                &kurbo_path,
                                DEFAULT_SVG_FLATTEN_TOL_MM,
                            );
                            let polygons = classify_rings_into_polygons(rings);
                            let total_area_mm2: f64 = polygons.iter().map(|p| p.area_mm2).sum();
                            let bounds = compute_bounds(&polygons, &subpaths);
                            let brother = palette::find_nearest(c.red, c.green, c.blue);
                            let is_dark = brother.index == 20
                                || palette::is_dark_ink(c.red, c.green, c.blue);
                            let id = if base_id.is_empty() {
                                format!("svg_stroke_{}", *counter)
                            } else {
                                format!("{base_id}_stroke")
                            };
                            *counter += 1;

                            shapes.push(VectorShape {
                                id,
                                color_r: c.red,
                                color_g: c.green,
                                color_b: c.blue,
                                color_a: (stroke.opacity().get() * 255.0).round() as u8,
                                brother_index: brother.index,
                                brother_name: brother.name.to_string(),
                                brother_r: brother.r,
                                brother_g: brother.g,
                                brother_b: brother.b,
                                is_dark_outline: is_dark,
                                stroke_width_mm: Some(stroke.width().get() as f64 * scale),
                                subpaths,
                                polygons,
                                bounds,
                                total_area_mm2,
                            });
                        }
                    }
                }
            }
            usvg::Node::Image(_) | usvg::Node::Text(_) => {}
        }
    }
}

fn transform_point(x: f32, y: f32, xf: Transform, scale: f64) -> (f64, f64) {
    let mut pt = usvg::tiny_skia_path::Point::from_xy(x, y);
    xf.map_point(&mut pt);
    (pt.x as f64 * scale, pt.y as f64 * scale)
}

fn convert_usvg_path(
    path: &usvg::tiny_skia_path::Path,
    xf: Transform,
    scale: f64,
) -> (Vec<VectorSubPath>, BezPath) {
    let mut subpaths = Vec::new();
    let mut current_cmds: Vec<BezCmd> = Vec::new();
    let mut current_closed = false;
    let mut kurbo_path = BezPath::new();

    for seg in path.segments() {
        match seg {
            PathSegment::MoveTo(p) => {
                if !current_cmds.is_empty() {
                    subpaths.push(VectorSubPath {
                        commands: std::mem::take(&mut current_cmds),
                        closed: current_closed,
                    });
                    current_closed = false;
                }
                let (x, y) = transform_point(p.x, p.y, xf, scale);
                current_cmds.push(BezCmd::MoveTo { x, y });
                kurbo_path.move_to(Point::new(x, y));
            }
            PathSegment::LineTo(p) => {
                let (x, y) = transform_point(p.x, p.y, xf, scale);
                current_cmds.push(BezCmd::LineTo { x, y });
                kurbo_path.line_to(Point::new(x, y));
            }
            PathSegment::QuadTo(p1, p) => {
                let (x1, y1) = transform_point(p1.x, p1.y, xf, scale);
                let (x, y) = transform_point(p.x, p.y, xf, scale);
                current_cmds.push(BezCmd::QuadTo { x1, y1, x, y });
                kurbo_path.quad_to(Point::new(x1, y1), Point::new(x, y));
            }
            PathSegment::CubicTo(p1, p2, p) => {
                let (x1, y1) = transform_point(p1.x, p1.y, xf, scale);
                let (x2, y2) = transform_point(p2.x, p2.y, xf, scale);
                let (x, y) = transform_point(p.x, p.y, xf, scale);
                current_cmds.push(BezCmd::CubicTo {
                    x1,
                    y1,
                    x2,
                    y2,
                    x,
                    y,
                });
                kurbo_path.curve_to(Point::new(x1, y1), Point::new(x2, y2), Point::new(x, y));
            }
            PathSegment::Close => {
                current_cmds.push(BezCmd::Close);
                kurbo_path.close_path();
                current_closed = true;
                subpaths.push(VectorSubPath {
                    commands: std::mem::take(&mut current_cmds),
                    closed: current_closed,
                });
                current_closed = false;
            }
        }
    }

    if !current_cmds.is_empty() {
        subpaths.push(VectorSubPath {
            commands: current_cmds,
            closed: current_closed,
        });
    }

    (subpaths, kurbo_path)
}

use std::collections::VecDeque;

use anyhow::{bail, Context, Result};
use image::RgbaImage;
use kurbo::{BezPath, Point};
use serde::{Deserialize, Serialize};
use vtracer::ir::{Paint, PathCmd};
use vtracer::{Clustering, ColorImage, Config, FitMode, Hierarchical};

use crate::model::geometry::{
    classify_rings_into_polygons, compute_bounds, flatten_bez_path_to_rings, BezCmd, Bounds2D,
    Point2D, VectorDocument, VectorShape, VectorSubPath,
};
use crate::model::palette;

/// Region clustering algorithm exposed to Dart.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum TraceClusteringMode {
    ColorCluster,
    Watershed,
    Binary,
}

/// Configuration for `vtracer` 1.0 seam-free cutout tracing.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TraceConfig {
    pub clustering: TraceClusteringMode,
    pub target_width_mm: f64,
    pub max_colors: Option<u32>,
    pub color_precision: i32,
    pub layer_difference: i32,
    pub filter_speckle: u32,
    pub corner_threshold: i32,
    pub splice_threshold: i32,
    pub length_threshold: f64,
    pub watershed_detail: u32,
    pub remove_background: bool,
    pub snap_dark_outlines: bool,
    pub flatten_tolerance_mm: f64,
}

impl Default for TraceConfig {
    fn default() -> Self {
        Self {
            clustering: TraceClusteringMode::ColorCluster,
            target_width_mm: 90.0,
            max_colors: None,
            color_precision: 6,
            layer_difference: 16,
            filter_speckle: 2,
            corner_threshold: 60,
            splice_threshold: 45,
            length_threshold: 4.0,
            watershed_detail: 128,
            remove_background: true,
            snap_dark_outlines: true,
            flatten_tolerance_mm: 0.04,
        }
    }
}

/// Traces encoded PNG/JPEG image bytes into a seam-free cutout `VectorDocument`.
pub fn trace_image(image_bytes: &[u8], config: &TraceConfig) -> Result<VectorDocument> {
    if image_bytes.is_empty() {
        bail!("image_bytes cannot be empty");
    }
    if !config.target_width_mm.is_finite() || config.target_width_mm <= 0.0 {
        bail!("target_width_mm must be positive and finite");
    }

    let mut rgba = image::load_from_memory(image_bytes)
        .context("failed to decode raster image")?
        .to_rgba8();

    let (width, height) = rgba.dimensions();
    if width == 0 || height == 0 {
        bail!("image has zero dimension");
    }

    if config.remove_background {
        strip_exterior_background(&mut rgba);
    }

    if config.snap_dark_outlines {
        snap_dark_pixels_to_black(&mut rgba);
    }

    let color_image = ColorImage {
        pixels: rgba.into_raw(),
        width: width as usize,
        height: height as usize,
    };

    let clustering = match config.clustering {
        TraceClusteringMode::ColorCluster => Clustering::ColorCluster,
        TraceClusteringMode::Watershed => Clustering::Watershed,
        TraceClusteringMode::Binary => Clustering::Binary,
    };

    let vt_cfg = Config {
        clustering,
        hierarchical: Hierarchical::Cutout,
        mode: FitMode::Spline,
        filter_speckle: config.filter_speckle as usize,
        color_precision: config.color_precision.clamp(1, 8),
        layer_difference: config.layer_difference.clamp(0, 255),
        corner_threshold: config.corner_threshold.clamp(0, 180),
        splice_threshold: config.splice_threshold.clamp(0, 180),
        length_threshold: config.length_threshold.clamp(1.0, 20.0),
        watershed_detail: config.watershed_detail.clamp(16, 1024),
        max_colors: config.max_colors.map(|c| (c as usize).clamp(2, 64)),
        ..Config::default()
    };

    let pipeline = vt_cfg
        .build()
        .map_err(|e| anyhow::anyhow!("vtracer config error: {e:?}"))?;
    let doc = pipeline
        .run(&color_image)
        .map_err(|e| anyhow::anyhow!("vtracer run error: {e:?}"))?;

    let scale = config.target_width_mm / width as f64;
    let width_mm = config.target_width_mm;
    let height_mm = height as f64 * scale;
    let flatten_tol = config.flatten_tolerance_mm.clamp(0.01, 0.5);

    let mut shapes = Vec::with_capacity(doc.shapes.len());

    for (idx, shape) in doc.shapes.into_iter().enumerate() {
        let Paint::Solid(color) = shape.paint;

        let mut subpaths = Vec::with_capacity(shape.path.subpaths.len());
        let mut kurbo_path = BezPath::new();

        for sp in shape.path.subpaths {
            let mut commands = Vec::with_capacity(sp.commands.len());
            let mut closed = false;

            for cmd in sp.commands {
                match cmd {
                    PathCmd::MoveTo(p) => {
                        let x = p.x * scale;
                        let y = p.y * scale;
                        commands.push(BezCmd::MoveTo { x, y });
                        kurbo_path.move_to(Point::new(x, y));
                    }
                    PathCmd::LineTo(p) => {
                        let x = p.x * scale;
                        let y = p.y * scale;
                        commands.push(BezCmd::LineTo { x, y });
                        kurbo_path.line_to(Point::new(x, y));
                    }
                    PathCmd::CubicTo(c1, c2, p) => {
                        let x1 = c1.x * scale;
                        let y1 = c1.y * scale;
                        let x2 = c2.x * scale;
                        let y2 = c2.y * scale;
                        let x = p.x * scale;
                        let y = p.y * scale;
                        commands.push(BezCmd::CubicTo {
                            x1,
                            y1,
                            x2,
                            y2,
                            x,
                            y,
                        });
                        kurbo_path.curve_to(
                            Point::new(x1, y1),
                            Point::new(x2, y2),
                            Point::new(x, y),
                        );
                    }
                    PathCmd::Close => {
                        commands.push(BezCmd::Close);
                        kurbo_path.close_path();
                        closed = true;
                    }
                }
            }

            if !commands.is_empty() {
                subpaths.push(VectorSubPath { commands, closed });
            }
        }

        if subpaths.is_empty() {
            continue;
        }

        let rings = flatten_bez_path_to_rings(&kurbo_path, flatten_tol);
        let polygons = classify_rings_into_polygons(rings);
        if polygons.is_empty() && shape.stroke.is_none() {
            continue;
        }

        let total_area_mm2: f64 = polygons.iter().map(|p| p.area_mm2).sum();
        let bounds = compute_bounds(&polygons, &subpaths);
        let brother = palette::find_nearest(color.r, color.g, color.b);
        let is_dark = brother.index == 20 || palette::is_dark_ink(color.r, color.g, color.b);

        shapes.push(VectorShape {
            id: format!("trace_{idx}"),
            color_r: color.r,
            color_g: color.g,
            color_b: color.b,
            color_a: color.a,
            brother_index: brother.index,
            brother_name: brother.name.to_string(),
            brother_r: brother.r,
            brother_g: brother.g,
            brother_b: brother.b,
            is_dark_outline: is_dark,
            stroke_width_mm: shape.stroke.map(|w| w * scale),
            subpaths,
            polygons,
            bounds,
            total_area_mm2,
        });
    }

    // Absorb tiny dark/brown/warm-gray/olive anti-aliased edge specks touching #20 Black
    // (such as a brown tip at the end of a smile or an olive dot inside an eye).
    absorb_tiny_black_edge_specks(&mut shapes);

    // Sew-out order: normal fills (largest first), then dark outlines,
    // then tiny bright white highlights (< 40 mm²) last so they stay on top.
    shapes.sort_by(|a, b| {
        let bucket = |s: &VectorShape| -> u8 {
            if s.brother_index == 29 && s.total_area_mm2 < 40.0 {
                2
            } else if s.is_dark_outline {
                1
            } else {
                0
            }
        };
        bucket(a)
            .cmp(&bucket(b))
            .then_with(|| b.total_area_mm2.total_cmp(&a.total_area_mm2))
    });

    Ok(VectorDocument {
        source_width_px: width,
        source_height_px: height,
        width_mm,
        height_mm,
        shapes,
    })
}

/// Removes exterior border-connected solid backgrounds while preserving
/// interior bright details (e.g., white eye highlights).
fn strip_exterior_background(img: &mut RgbaImage) {
    let (w, h) = img.dimensions();
    if w == 0 || h == 0 {
        return;
    }

    // Count transparent pixels along the border.
    let mut border_total = 0usize;
    let mut border_transparent = 0usize;
    for x in 0..w {
        for y in [0, h - 1] {
            border_total += 1;
            if img.get_pixel(x, y)[3] < 128 {
                border_transparent += 1;
            }
        }
    }
    for y in 1..h.saturating_sub(1) {
        for x in [0, w - 1] {
            border_total += 1;
            if img.get_pixel(x, y)[3] < 128 {
                border_transparent += 1;
            }
        }
    }

    // If the image already has transparency on the border, just zero alpha < 128.
    if border_total > 0 && border_transparent * 100 > border_total {
        for p in img.pixels_mut() {
            if p[3] < 128 {
                *p = image::Rgba([0, 0, 0, 0]);
            }
        }
        return;
    }

    // Otherwise check whether at least 3 of 4 corners agree on a background color.
    let corners = [
        img.get_pixel(0, 0).0,
        img.get_pixel(w - 1, 0).0,
        img.get_pixel(0, h - 1).0,
        img.get_pixel(w - 1, h - 1).0,
    ];

    let tol: i32 = 24;
    let close = |a: [u8; 4], b: [u8; 4]| -> bool {
        (a[0] as i32 - b[0] as i32).abs() <= tol
            && (a[1] as i32 - b[1] as i32).abs() <= tol
            && (a[2] as i32 - b[2] as i32).abs() <= tol
    };

    let bg = corners
        .iter()
        .copied()
        .find(|cand| corners.iter().filter(|c| close(*cand, **c)).count() >= 3);

    let Some(bg_color) = bg else {
        return;
    };

    // 4-connected BFS flood fill starting from matching border pixels only.
    let wu = w as usize;
    let hu = h as usize;
    let mut visited = vec![false; wu * hu];
    let mut queue: VecDeque<(u32, u32)> = VecDeque::new();

    let mut try_seed = |x: u32, y: u32| {
        let idx = y as usize * wu + x as usize;
        if visited[idx] {
            return;
        }
        let px = img.get_pixel(x, y).0;
        if px[3] < 128 || close(px, bg_color) {
            visited[idx] = true;
            queue.push_back((x, y));
        }
    };

    for x in 0..w {
        try_seed(x, 0);
        try_seed(x, h - 1);
    }
    for y in 1..h.saturating_sub(1) {
        try_seed(0, y);
        try_seed(w - 1, y);
    }

    while let Some((x, y)) = queue.pop_front() {
        img.put_pixel(x, y, image::Rgba([0, 0, 0, 0]));

        let neighbors = [
            (x.checked_sub(1), Some(y)),
            (if x + 1 < w { Some(x + 1) } else { None }, Some(y)),
            (Some(x), y.checked_sub(1)),
            (Some(x), if y + 1 < h { Some(y + 1) } else { None }),
        ];

        for (nx_opt, ny_opt) in neighbors {
            if let (Some(nx), Some(ny)) = (nx_opt, ny_opt) {
                let nidx = ny as usize * wu + nx as usize;
                if visited[nidx] {
                    continue;
                }
                let px = img.get_pixel(nx, ny).0;
                if px[3] < 128 || close(px, bg_color) {
                    visited[nidx] = true;
                    queue.push_back((nx, ny));
                }
            }
        }
    }
}

/// Snaps opaque very dark ink pixels to pure black without dilating them,
/// preserving thin separated strokes (e.g., toes) and tiny details (e.g., nose).
fn snap_dark_pixels_to_black(img: &mut RgbaImage) {
    for p in img.pixels_mut() {
        if p[3] >= 128 {
            let r = p[0];
            let g = p[1];
            let b = p[2];
            let lum = 0.2126 * r as f64 + 0.7152 * g as f64 + 0.0722 * b as f64;
            let max_c = r.max(g).max(b);
            if (lum < 55.0 && max_c < 120)
                || (lum < 75.0
                    && max_c < 100
                    && g <= r.saturating_add(14)
                    && b <= r.saturating_add(14))
            {
                p[0] = 0;
                p[1] = 0;
                p[2] = 0;
            }
        }
    }
}

fn bounds_within_margin(a: &Bounds2D, b: &Bounds2D, margin: f64) -> bool {
    a.min_x <= b.max_x + margin
        && a.max_x >= b.min_x - margin
        && a.min_y <= b.max_y + margin
        && a.max_y >= b.min_y - margin
}

fn point_to_ring_dist_sq(p: Point2D, ring: &[Point2D]) -> f64 {
    let n = ring.len();
    if n == 0 {
        return f64::INFINITY;
    }
    let mut best = f64::INFINITY;
    for i in 0..n {
        let a = ring[i];
        let b = ring[(i + 1) % n];
        let dx = b.x - a.x;
        let dy = b.y - a.y;
        let len_sq = dx * dx + dy * dy;
        let d2 = if len_sq < 1e-12 {
            p.dist_sq(a)
        } else {
            let t = (((p.x - a.x) * dx + (p.y - a.y) * dy) / len_sq).clamp(0.0, 1.0);
            let q = Point2D::new(a.x + t * dx, a.y + t * dy);
            p.dist_sq(q)
        };
        if d2 < best {
            best = d2;
        }
    }
    best
}

fn shapes_min_distance(speck: &VectorShape, target: &VectorShape, limit_mm: f64) -> f64 {
    let limit_sq = limit_mm * limit_mm;
    let mut best_sq = f64::INFINITY;
    for sp in &speck.polygons {
        let step = (sp.outer.len() / 24).max(1);
        for &pt in sp.outer.iter().step_by(step) {
            for tp in &target.polygons {
                let d_outer = point_to_ring_dist_sq(pt, &tp.outer);
                if d_outer < best_sq {
                    best_sq = d_outer;
                    if best_sq <= limit_sq * 0.04 {
                        return best_sq.sqrt();
                    }
                }
                for hole in &tp.holes {
                    let d_hole = point_to_ring_dist_sq(pt, &hole.points);
                    if d_hole < best_sq {
                        best_sq = d_hole;
                        if best_sq <= limit_sq * 0.04 {
                            return best_sq.sqrt();
                        }
                    }
                }
            }
        }
    }
    best_sq.sqrt()
}

/// Absorbs tiny dark/brown/warm-gray/olive anti-aliased edge specks
/// (`total_area_mm2 < 1.5`) touching a `#20 Black` shape directly into that
/// Black shape so they never generate spurious extra thread changes.
fn absorb_tiny_black_edge_specks(shapes: &mut Vec<VectorShape>) {
    const MAX_SPECK_AREA_MM2: f64 = 0.5;
    const TOUCH_MARGIN_MM: f64 = 0.35;

    let black_indices: Vec<usize> = shapes
        .iter()
        .enumerate()
        .filter_map(|(i, s)| if s.brother_index == 20 { Some(i) } else { None })
        .collect();
    if black_indices.is_empty() {
        return;
    }

    let is_absorbable = |s: &VectorShape| -> bool {
        if s.brother_index == 20 || s.brother_index == 29 {
            return false;
        }
        if s.total_area_mm2 >= MAX_SPECK_AREA_MM2 {
            return false;
        }
        let lum = 0.2126 * s.color_r as f64 + 0.7152 * s.color_g as f64 + 0.0722 * s.color_b as f64;
        lum < 135.0
            || matches!(
                s.brother_index,
                17 | 19 | 23 | 24 | 26 | 35 | 36 | 40 | 41 | 50
            )
    };

    let mut absorbed = vec![false; shapes.len()];
    let mut assignments: Vec<(usize, usize)> = Vec::new();

    for i in 0..shapes.len() {
        if !is_absorbable(&shapes[i]) {
            continue;
        }
        let mut best_target: Option<usize> = None;
        let mut best_dist = TOUCH_MARGIN_MM;
        for &j in &black_indices {
            if !bounds_within_margin(&shapes[i].bounds, &shapes[j].bounds, TOUCH_MARGIN_MM) {
                continue;
            }
            let d = shapes_min_distance(&shapes[i], &shapes[j], TOUCH_MARGIN_MM);
            if d <= best_dist {
                best_dist = d;
                best_target = Some(j);
            }
        }
        if let Some(target_idx) = best_target {
            absorbed[i] = true;
            assignments.push((i, target_idx));
        }
    }

    if assignments.is_empty() {
        return;
    }

    for (src_idx, dst_idx) in assignments {
        let polys = std::mem::take(&mut shapes[src_idx].polygons);
        let subpaths = std::mem::take(&mut shapes[src_idx].subpaths);
        shapes[dst_idx].polygons.extend(polys);
        shapes[dst_idx].subpaths.extend(subpaths);
        shapes[dst_idx].total_area_mm2 = shapes[dst_idx].polygons.iter().map(|p| p.area_mm2).sum();
        shapes[dst_idx].bounds =
            compute_bounds(&shapes[dst_idx].polygons, &shapes[dst_idx].subpaths);
    }

    let mut keep_idx = 0usize;
    shapes.retain(|_| {
        let keep = !absorbed[keep_idx];
        keep_idx += 1;
        keep
    });
}

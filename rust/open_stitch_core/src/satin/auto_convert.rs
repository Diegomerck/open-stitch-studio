use std::f64::consts::PI;

use crate::geom::offset::{dedup_ring, ensure_ccw, offset_ring};
use crate::model::element::{ReverseRailsMode, SatinRails};
use crate::model::geometry::{signed_area, Point2D, Polygon2D, Ring2D};
use crate::satin::rails::{dist, polyline_length};

const CORNER_RUNG_COS_CLOSED: f64 = 0.9397; // cos(20°)
const CORNER_RUNG_COS_RIBBON: f64 = 0.9511; // cos(18°)
const CORNER_RUNG_COS_OPEN: f64 = 0.9659; // cos(15°)
const RUNG_EXTEND_MM: f64 = 0.35;

fn normalize(x: f64, y: f64) -> Option<(f64, f64)> {
    let len = (x * x + y * y).sqrt();
    if len < 1e-8 {
        None
    } else {
        Some((x / len, y / len))
    }
}

fn ring_perimeter(ring: &[Point2D]) -> f64 {
    if ring.len() < 2 {
        return 0.0;
    }
    let mut sum = 0.0;
    for i in 0..ring.len() {
        sum += dist(ring[i], ring[(i + 1) % ring.len()]);
    }
    sum
}

fn ring_bbox_aspect(ring: &[Point2D]) -> (f64, f64, f64) {
    let mut min_x = f64::INFINITY;
    let mut min_y = f64::INFINITY;
    let mut max_x = f64::NEG_INFINITY;
    let mut max_y = f64::NEG_INFINITY;
    for p in ring {
        min_x = min_x.min(p.x);
        min_y = min_y.min(p.y);
        max_x = max_x.max(p.x);
        max_y = max_y.max(p.y);
    }
    let w = (max_x - min_x).max(0.0);
    let h = (max_y - min_y).max(0.0);
    let min_dim = w.min(h).max(1e-4);
    let max_dim = w.max(h);
    (w, h, max_dim / min_dim)
}

fn nearest_index(ring: &[Point2D], target: Point2D) -> usize {
    let mut best_i = 0usize;
    let mut best_d2 = f64::INFINITY;
    for (i, &p) in ring.iter().enumerate() {
        let d2 = p.dist_sq(target);
        if d2 < best_d2 {
            best_d2 = d2;
            best_i = i;
        }
    }
    best_i
}

fn rotate_ring(ring: &[Point2D], start: usize) -> Vec<Point2D> {
    if ring.is_empty() {
        return Vec::new();
    }
    let n = ring.len();
    let s = start % n;
    let mut out = Vec::with_capacity(n);
    for i in 0..n {
        out.push(ring[(s + i) % n]);
    }
    out
}

fn make_extended_rung(a: Point2D, b: Point2D, extend_mm: f64) -> Option<Ring2D> {
    let (ux, uy) = normalize(b.x - a.x, b.y - a.y)?;
    Some(Ring2D {
        points: vec![
            Point2D::new(a.x - ux * extend_mm, a.y - uy * extend_mm),
            Point2D::new(b.x + ux * extend_mm, b.y + uy * extend_mm),
        ],
    })
}

/// Builds corner-bisector cross-rungs for a pair of closed rails where `rail_a`
/// and `rail_b` are open vertex arrays (not yet tail-closed) with matching winding.
fn build_closed_rungs(
    rail_a: &[Point2D],
    rail_b: &[Point2D],
    cos_threshold: f64,
    max_spacing_mm: f64,
) -> Vec<Ring2D> {
    let n = rail_a.len();
    if n < 3 || rail_b.len() < 3 {
        return Vec::new();
    }

    let mut rungs: Vec<Ring2D> = Vec::new();
    let mut acc_len = 0.0;
    let mut last_rung_s = -max_spacing_mm;

    for i in 0..n {
        let prev = rail_a[(i + n - 1) % n];
        let curr = rail_a[i];
        let next = rail_a[(i + 1) % n];
        if i > 0 {
            acc_len += dist(prev, curr);
        }

        let is_corner = if let (Some(u1), Some(u2)) = (
            normalize(curr.x - prev.x, curr.y - prev.y),
            normalize(next.x - curr.x, next.y - curr.y),
        ) {
            (u1.0 * u2.0 + u1.1 * u2.1) < cos_threshold
        } else {
            false
        };

        let needs_spacing = acc_len - last_rung_s >= max_spacing_mm && i > 0;
        if is_corner || needs_spacing {
            let b_idx = nearest_index(rail_b, curr);
            let bp = rail_b[b_idx];
            if dist(curr, bp) > 0.08 {
                if let Some(r) = make_extended_rung(curr, bp, RUNG_EXTEND_MM) {
                    rungs.push(r);
                    last_rung_s = acc_len;
                }
            }
        }
    }

    rungs
}

/// Builds smooth miter-clamped parallel rails at `±half_w` around an open or
/// closed polyline, returning `(rail_a, rail_b, corner_rungs)`.
fn miter_offset_rails(
    pts: &[Point2D],
    half_w: f64,
    closed: bool,
) -> Option<(Vec<Point2D>, Vec<Point2D>, Vec<Ring2D>)> {
    let clean = dedup_ring(pts);
    let n = clean.len();
    if n < 2 || (closed && n < 3) {
        return None;
    }

    let seg_normal = |a: Point2D, b: Point2D| -> Option<(f64, f64)> {
        let (tx, ty) = normalize(b.x - a.x, b.y - a.y)?;
        Some((-ty, tx))
    };

    let mut rail_a: Vec<Point2D> = Vec::with_capacity(n + 1);
    let mut rail_b: Vec<Point2D> = Vec::with_capacity(n + 1);
    let mut rungs: Vec<Ring2D> = Vec::new();
    let cos_thresh = if closed {
        CORNER_RUNG_COS_CLOSED
    } else {
        CORNER_RUNG_COS_OPEN
    };

    for i in 0..n {
        let p = clean[i];
        let prev = if i > 0 {
            Some(clean[i - 1])
        } else if closed {
            Some(clean[n - 1])
        } else {
            None
        };
        let next = if i + 1 < n {
            Some(clean[i + 1])
        } else if closed {
            Some(clean[0])
        } else {
            None
        };

        let (pa, pb, is_corner) = match (prev, next) {
            (None, Some(nx)) => {
                let (nx_v, ny_v) = seg_normal(p, nx)?;
                (
                    Point2D::new(p.x + nx_v * half_w, p.y + ny_v * half_w),
                    Point2D::new(p.x - nx_v * half_w, p.y - ny_v * half_w),
                    false,
                )
            }
            (Some(pv), None) => {
                let (nx_v, ny_v) = seg_normal(pv, p)?;
                (
                    Point2D::new(p.x + nx_v * half_w, p.y + ny_v * half_w),
                    Point2D::new(p.x - nx_v * half_w, p.y - ny_v * half_w),
                    false,
                )
            }
            (Some(pv), Some(nx)) => {
                let (n1x, n1y) = seg_normal(pv, p)?;
                let (n2x, n2y) = seg_normal(p, nx)?;
                let dot_n = (n1x * n2x + n1y * n2y).clamp(-1.0, 1.0);
                let corner = dot_n < cos_thresh;
                if let Some((bx, by)) = normalize(n1x + n2x, n1y + n2y) {
                    let denom = (bx * n1x + by * n1y).abs().max(0.45);
                    let scale = (1.0 / denom).min(2.2);
                    (
                        Point2D::new(p.x + bx * half_w * scale, p.y + by * half_w * scale),
                        Point2D::new(p.x - bx * half_w * scale, p.y - by * half_w * scale),
                        corner,
                    )
                } else {
                    (
                        Point2D::new(p.x + n1x * half_w, p.y + n1y * half_w),
                        Point2D::new(p.x - n1x * half_w, p.y - n1y * half_w),
                        true,
                    )
                }
            }
            (None, None) => return None,
        };

        rail_a.push(pa);
        rail_b.push(pb);
        if is_corner && i > 0 {
            if let Some(r) = make_extended_rung(pa, pb, RUNG_EXTEND_MM) {
                rungs.push(r);
            }
        }
    }

    if closed {
        if let (Some(&fa), Some(&fb)) = (rail_a.first(), rail_b.first()) {
            rail_a.push(fa);
            rail_b.push(fb);
        }
    }

    if rail_a.len() >= 2 && rail_b.len() >= 2 {
        Some((rail_a, rail_b, rungs))
    } else {
        None
    }
}

/// Converts a thin closed ribbon / ink stroke polygon (no holes) into two
/// aligned rails splitting at the farthest endpoint pair, plus corner rungs.
fn ribbon_to_satin(outer: &[Point2D]) -> Option<SatinRails> {
    let ring = ensure_ccw(outer);
    let n = ring.len();
    if n < 4 {
        return None;
    }

    // Find farthest vertex pair (two ends of the ribbon stroke).
    let mut best_d2 = -1.0;
    let mut i0 = 0usize;
    let mut i1 = n / 2;
    for i in 0..n {
        for j in (i + 1)..n {
            let d2 = ring[i].dist_sq(ring[j]);
            if d2 > best_d2 {
                best_d2 = d2;
                i0 = i;
                i1 = j;
            }
        }
    }

    let mut rail_a = Vec::new();
    let mut idx = i0;
    loop {
        rail_a.push(ring[idx]);
        if idx == i1 {
            break;
        }
        idx = (idx + 1) % n;
    }

    let mut rail_b = Vec::new();
    idx = i1;
    loop {
        rail_b.push(ring[idx]);
        if idx == i0 {
            break;
        }
        idx = (idx + 1) % n;
    }
    // Reverse so both rails travel i0 -> i1.
    rail_b.reverse();

    if rail_a.len() < 2 || rail_b.len() < 2 {
        return None;
    }

    // Compute corner-bisector + evenly spaced cross-rungs along the ribbon.
    let mut rungs: Vec<Ring2D> = Vec::new();
    let len_a = polyline_length(&rail_a);
    let mut acc = 0.0;
    let mut last_s = -8.0;
    for i in 1..(rail_a.len() - 1) {
        acc += dist(rail_a[i - 1], rail_a[i]);
        let is_corner = if let (Some(u1), Some(u2)) = (
            normalize(rail_a[i].x - rail_a[i - 1].x, rail_a[i].y - rail_a[i - 1].y),
            normalize(rail_a[i + 1].x - rail_a[i].x, rail_a[i + 1].y - rail_a[i].y),
        ) {
            (u1.0 * u2.0 + u1.1 * u2.1) < CORNER_RUNG_COS_RIBBON
        } else {
            false
        };
        let needs_spacing = len_a > 12.0 && acc - last_s >= 8.0 && acc < len_a - 2.0;
        if is_corner || needs_spacing {
            let b_idx = nearest_index(&rail_b, rail_a[i]);
            if b_idx > 0 && b_idx + 1 < rail_b.len() && dist(rail_a[i], rail_b[b_idx]) > 0.08 {
                if let Some(r) = make_extended_rung(rail_a[i], rail_b[b_idx], RUNG_EXTEND_MM) {
                    rungs.push(r);
                    last_s = acc;
                }
            }
        }
    }

    Some(SatinRails {
        rail_a,
        rail_b,
        rungs,
        reverse_mode: ReverseRailsMode::Automatic,
    })
}

/// Automatically converts thin closed vector outlines, annular rings,
/// elongated ink ribbons, or open polylines into proper two-rail Satin Columns
/// with smooth mitered corners and cross-rungs.
pub fn auto_convert_to_satin(polygons: &[Polygon2D], satin_width_mm: f64) -> Option<SatinRails> {
    let poly = polygons.iter().find(|p| p.outer.len() >= 2)?;
    let width = satin_width_mm.clamp(0.6, 12.0);
    let half_w = width * 0.5;

    // Case 1: Annular / hollow outline polygon (outer + interior hole).
    if !poly.holes.is_empty() && poly.outer.len() >= 3 && poly.holes[0].points.len() >= 3 {
        let ra_open = ensure_ccw(&poly.outer);
        let rb_raw = ensure_ccw(&poly.holes[0].points);
        if ra_open.len() >= 3 && rb_raw.len() >= 3 {
            let start_b = nearest_index(&rb_raw, ra_open[0]);
            let rb_open = rotate_ring(&rb_raw, start_b);
            let rungs = build_closed_rungs(&ra_open, &rb_open, CORNER_RUNG_COS_CLOSED, 12.0);

            let mut rail_a = ra_open;
            let mut rail_b = rb_open;
            rail_a.push(rail_a[0]);
            rail_b.push(rail_b[0]);

            return Some(SatinRails {
                rail_a,
                rail_b,
                rungs,
                reverse_mode: ReverseRailsMode::Automatic,
            });
        }
    }

    // Case 3a: Open polyline / stroke.
    if poly.area_mm2 < 0.0 || poly.outer.len() == 2 {
        let (rail_a, rail_b, rungs) = miter_offset_rails(&poly.outer, half_w, false)?;
        return Some(SatinRails {
            rail_a,
            rail_b,
            rungs,
            reverse_mode: ReverseRailsMode::Automatic,
        });
    }

    // Case 2: Thin closed ribbon / ink stroke polygon.
    let outer_ccw = ensure_ccw(&poly.outer);
    if outer_ccw.len() >= 4 {
        let area = signed_area(&outer_ccw).abs();
        let perim = ring_perimeter(&outer_ccw);
        if area > 1e-3 && perim > 1e-3 {
            let isoperimetric = (perim * perim) / (4.0 * PI * area);
            let est_width = (2.0 * area) / perim;
            let (_, _, aspect) = ring_bbox_aspect(&outer_ccw);
            if isoperimetric > 2.2 || (est_width <= 8.0 && aspect >= 2.2) {
                if let Some(rails) = ribbon_to_satin(&outer_ccw) {
                    return Some(rails);
                }
            }
        }
    }

    // Case 3b: General closed outline -> parallel outer/inner border rails via cavalier_contours.
    if outer_ccw.len() >= 3 {
        let out_rings = offset_ring(&outer_ccw, half_w);
        let in_rings = offset_ring(&outer_ccw, -half_w);

        if let (Some(ra_raw), Some(rb_raw)) = (
            out_rings.into_iter().max_by(|a, b| signed_area(a).abs().total_cmp(&signed_area(b).abs())),
            in_rings.into_iter().max_by(|a, b| signed_area(a).abs().total_cmp(&signed_area(b).abs())),
        ) {
            let ra_open = ensure_ccw(&ra_raw);
            let rb_ccw = ensure_ccw(&rb_raw);
            if ra_open.len() >= 3 && rb_ccw.len() >= 3 {
                let start_b = nearest_index(&rb_ccw, ra_open[0]);
                let rb_open = rotate_ring(&rb_ccw, start_b);
                let rungs = build_closed_rungs(&ra_open, &rb_open, CORNER_RUNG_COS_CLOSED, 12.0);
                let mut rail_a = ra_open;
                let mut rail_b = rb_open;
                rail_a.push(rail_a[0]);
                rail_b.push(rail_b[0]);
                return Some(SatinRails {
                    rail_a,
                    rail_b,
                    rungs,
                    reverse_mode: ReverseRailsMode::Automatic,
                });
            }
        }

        // Fallback when inner offset collapses on small shapes: miter-clamped normal offset.
        let (rail_a, rail_b, rungs) = miter_offset_rails(&outer_ccw, half_w, true)?;
        return Some(SatinRails {
            rail_a,
            rail_b,
            rungs,
            reverse_mode: ReverseRailsMode::Automatic,
        });
    }

    None
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::geom::offset::ensure_cw;
    use crate::model::element::{StitchParams, StitchType, StudioObject};
    use crate::satin::stitches::generate_satin_object;

    fn make_satin_obj(polys: Vec<Polygon2D>, rails: SatinRails) -> StudioObject {
        StudioObject {
            id: "satin_test".to_string(),
            brother_index: 20,
            brother_name: "Black".to_string(),
            color_r: 0,
            color_g: 0,
            color_b: 0,
            visible: true,
            is_dark_outline: false,
            stitch_type: StitchType::SatinColumn,
            polygons: polys,
            satin_rails: Some(rails),
            params: StitchParams::default(),
            has_fill: false,
            stroke_color_index: Some(20),
            stroke_width_mm: 2.0,
        }
    }

    #[test]
    fn annular_ring_converts_to_aligned_satin_rails() {
        let outer = vec![
            Point2D::new(0.0, 0.0),
            Point2D::new(20.0, 0.0),
            Point2D::new(20.0, 20.0),
            Point2D::new(0.0, 20.0),
        ];
        let hole = ensure_cw(&[
            Point2D::new(3.0, 3.0),
            Point2D::new(17.0, 3.0),
            Point2D::new(17.0, 17.0),
            Point2D::new(3.0, 17.0),
        ]);
        let poly = Polygon2D {
            outer,
            holes: vec![Ring2D { points: hole }],
            area_mm2: 400.0 - 196.0,
        };
        let rails = auto_convert_to_satin(&[poly.clone()], 2.0).expect("annular ring should convert");
        assert!(rails.rail_a.len() >= 5);
        assert!(rails.rail_b.len() >= 5);
        assert!(rails.rungs.len() >= 3);
        let stitches = generate_satin_object(&make_satin_obj(vec![poly], rails), None);
        assert!(stitches.len() > 20);
    }

    #[test]
    fn thin_ribbon_and_bent_l_shape_split_into_two_rails() {
        let ribbon = Polygon2D {
            outer: vec![
                Point2D::new(0.0, 0.0),
                Point2D::new(25.0, 0.0),
                Point2D::new(25.0, 2.0),
                Point2D::new(0.0, 2.0),
            ],
            holes: Vec::new(),
            area_mm2: 50.0,
        };
        let rails = auto_convert_to_satin(&[ribbon.clone()], 2.0).expect("ribbon should convert");
        assert!(rails.rail_a.len() >= 2);
        assert!(rails.rail_b.len() >= 2);
        let stitches = generate_satin_object(&make_satin_obj(vec![ribbon], rails), None);
        assert!(stitches.len() > 20);

        // L-shaped bent ribbon.
        let l_shape = Polygon2D {
            outer: vec![
                Point2D::new(0.0, 0.0),
                Point2D::new(20.0, 0.0),
                Point2D::new(20.0, 2.0),
                Point2D::new(2.0, 2.0),
                Point2D::new(2.0, 18.0),
                Point2D::new(0.0, 18.0),
            ],
            holes: Vec::new(),
            area_mm2: 72.0,
        };
        let l_rails = auto_convert_to_satin(&[l_shape.clone()], 2.0).expect("L ribbon should convert");
        assert!(l_rails.rail_a.len() >= 2 && l_rails.rail_b.len() >= 2);
        let l_stitches = generate_satin_object(&make_satin_obj(vec![l_shape], l_rails), None);
        assert!(l_stitches.len() > 20);
    }

    #[test]
    fn closed_square_border_generates_mitered_rails_and_corner_rungs() {
        let sq = Polygon2D {
            outer: vec![
                Point2D::new(0.0, 0.0),
                Point2D::new(20.0, 0.0),
                Point2D::new(20.0, 20.0),
                Point2D::new(0.0, 20.0),
            ],
            holes: Vec::new(),
            area_mm2: 400.0,
        };
        let rails = auto_convert_to_satin(&[sq.clone()], 2.4).expect("square should convert");
        assert!(rails.rail_a.len() >= 5);
        assert!(rails.rail_b.len() >= 5);
        assert!(rails.rungs.len() >= 3);
        let stitches = generate_satin_object(&make_satin_obj(vec![sq], rails), None);
        assert!(stitches.len() > 30);
    }

    #[test]
    fn open_polyline_with_corner_generates_parallel_rails_and_rung() {
        let open = Polygon2D {
            outer: vec![
                Point2D::new(0.0, 0.0),
                Point2D::new(15.0, 0.0),
                Point2D::new(15.0, 15.0),
            ],
            holes: Vec::new(),
            area_mm2: -1.0,
        };
        let rails = auto_convert_to_satin(&[open.clone()], 2.0).expect("open polyline should convert");
        assert_eq!(rails.rail_a.len(), 3);
        assert_eq!(rails.rail_b.len(), 3);
        assert_eq!(rails.rungs.len(), 1);
        let stitches = generate_satin_object(&make_satin_obj(vec![open], rails), None);
        assert!(stitches.len() > 20);
    }
}

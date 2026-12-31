use crate::geom::offset::dedup_ring;
use crate::model::geometry::{signed_area, Point2D, Polygon2D, Ring2D};

fn perp_distance(p: Point2D, a: Point2D, b: Point2D) -> f64 {
    let dx = b.x - a.x;
    let dy = b.y - a.y;
    let len_sq = dx * dx + dy * dy;
    if len_sq <= 1e-12 {
        return ((p.x - a.x).powi(2) + (p.y - a.y).powi(2)).sqrt();
    }
    let cross = ((p.x - a.x) * dy - (p.y - a.y) * dx).abs();
    cross / len_sq.sqrt()
}

fn rdp_recurse(points: &[Point2D], start: usize, end: usize, tol: f64, keep: &mut [bool]) {
    if end <= start + 1 {
        return;
    }
    let a = points[start];
    let b = points[end];
    let mut max_dist = -1.0f64;
    let mut split_idx = start;

    for (i, &p) in points.iter().enumerate().take(end).skip(start + 1) {
        let d = perp_distance(p, a, b);
        if d > max_dist {
            max_dist = d;
            split_idx = i;
        }
    }

    if max_dist > tol && split_idx > start && split_idx < end {
        keep[split_idx] = true;
        rdp_recurse(points, start, split_idx, tol, keep);
        rdp_recurse(points, split_idx, end, tol, keep);
    }
}

/// Simplifies an open polyline using Ramer–Douglas–Peucker with `tolerance_mm`.
pub fn rdp_open(points: &[Point2D], tolerance_mm: f64) -> Vec<Point2D> {
    if points.len() <= 2 || !tolerance_mm.is_finite() || tolerance_mm <= 0.0 {
        return points.to_vec();
    }
    let mut keep = vec![false; points.len()];
    keep[0] = true;
    keep[points.len() - 1] = true;
    rdp_recurse(points, 0, points.len() - 1, tolerance_mm, &mut keep);

    let mut out = Vec::new();
    for (i, &p) in points.iter().enumerate() {
        if keep[i] {
            out.push(p);
        }
    }
    if out.len() < 2 {
        vec![points[0], *points.last().unwrap()]
    } else {
        out
    }
}

/// Simplifies a closed ring using Ramer–Douglas–Peucker split at the two
/// farthest vertices so seam bias is minimized and polygons never collapse.
pub fn rdp_closed(ring: &[Point2D], tolerance_mm: f64) -> Vec<Point2D> {
    let cleaned = dedup_ring(ring);
    let n = cleaned.len();
    if n <= 3 || !tolerance_mm.is_finite() || tolerance_mm <= 0.0 {
        return cleaned;
    }

    // Find vertex farthest from index 0, then vertex farthest from that vertex.
    let mut idx_a = 0usize;
    let mut max_d2 = -1.0f64;
    for (i, &p) in cleaned.iter().enumerate().skip(1) {
        let d2 = cleaned[0].dist_sq(p);
        if d2 > max_d2 {
            max_d2 = d2;
            idx_a = i;
        }
    }

    let mut idx_b = (idx_a + 1) % n;
    max_d2 = -1.0;
    for (i, &p) in cleaned.iter().enumerate() {
        if i == idx_a {
            continue;
        }
        let d2 = cleaned[idx_a].dist_sq(p);
        if d2 > max_d2 {
            max_d2 = d2;
            idx_b = i;
        }
    }

    // Build the two arcs a -> ... -> b and b -> ... -> a.
    let mut arc1 = Vec::new();
    let mut i = idx_a;
    loop {
        arc1.push(cleaned[i]);
        if i == idx_b {
            break;
        }
        i = (i + 1) % n;
    }

    let mut arc2 = Vec::new();
    i = idx_b;
    loop {
        arc2.push(cleaned[i]);
        if i == idx_a {
            break;
        }
        i = (i + 1) % n;
    }

    let s1 = rdp_open(&arc1, tolerance_mm);
    let s2 = rdp_open(&arc2, tolerance_mm);

    let mut combined = Vec::with_capacity(s1.len() + s2.len());
    combined.extend_from_slice(&s1[..s1.len().saturating_sub(1)]);
    combined.extend_from_slice(&s2[..s2.len().saturating_sub(1)]);
    let combined = dedup_ring(&combined);

    // Safety guard: never collapse a valid closed polygon into a line/point.
    if combined.len() >= 3 && signed_area(&combined).abs() > 1e-6 {
        return combined;
    }

    // Try finding a third vertex farthest from line (idx_a, idx_b) so a huge
    // tolerance still preserves a minimal non-degenerate triangle.
    let pa = cleaned[idx_a];
    let pb = cleaned[idx_b];
    let mut idx_c = 0usize;
    let mut max_perp = -1.0f64;
    for (k, &p) in cleaned.iter().enumerate() {
        if k == idx_a || k == idx_b {
            continue;
        }
        let d = perp_distance(p, pa, pb);
        if d > max_perp {
            max_perp = d;
            idx_c = k;
        }
    }
    if max_perp > 1e-6 {
        let tri = vec![cleaned[idx_a], cleaned[idx_b], cleaned[idx_c]];
        if signed_area(&tri).abs() > 1e-6 {
            // Keep original ring ordering so winding is preserved.
            let mut idxs = [idx_a, idx_b, idx_c];
            idxs.sort_unstable();
            return vec![cleaned[idxs[0]], cleaned[idxs[1]], cleaned[idxs[2]]];
        }
    }

    cleaned
}

/// Simplifies every polygon in `polygons` using Ramer–Douglas–Peucker.
///
/// Open paths (`area_mm2 < 0.0`) remain open and keep `area_mm2 = -1.0`.
/// Collapsed interior holes (`|area| <= 1e-4`) are dropped.
pub fn simplify_polygons(polygons: &[Polygon2D], tolerance_mm: f64) -> Vec<Polygon2D> {
    let mut out = Vec::with_capacity(polygons.len());
    for poly in polygons {
        if poly.area_mm2 < 0.0 {
            let simplified = rdp_open(&poly.outer, tolerance_mm);
            if simplified.len() >= 2 {
                out.push(Polygon2D {
                    outer: simplified,
                    holes: Vec::new(),
                    area_mm2: -1.0,
                });
            }
            continue;
        }

        if poly.outer.len() < 3 {
            out.push(poly.clone());
            continue;
        }

        let outer = rdp_closed(&poly.outer, tolerance_mm);
        let outer_area = signed_area(&outer).abs();
        let mut holes = Vec::with_capacity(poly.holes.len());
        let mut holes_area = 0.0;
        for h in &poly.holes {
            let hs = rdp_closed(&h.points, tolerance_mm);
            let ha = signed_area(&hs).abs();
            if hs.len() >= 3 && ha > 1e-4 {
                holes_area += ha;
                holes.push(Ring2D { points: hs });
            }
        }

        out.push(Polygon2D {
            outer,
            holes,
            area_mm2: (outer_area - holes_area).max(0.0),
        });
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::f64::consts::TAU;

    #[test]
    fn rdp_open_removes_collinear_points() {
        let pts: Vec<Point2D> = (0..=10).map(|i| Point2D::new(i as f64, 0.0)).collect();
        let simplified = rdp_open(&pts, 0.05);
        assert_eq!(simplified.len(), 2);
        assert_eq!(simplified[0], Point2D::new(0.0, 0.0));
        assert_eq!(simplified[1], Point2D::new(10.0, 0.0));
    }

    #[test]
    fn rdp_closed_reduces_dense_circle_while_preserving_area() {
        let r = 20.0;
        let circle: Vec<Point2D> = (0..200)
            .map(|i| {
                let a = TAU * (i as f64) / 200.0;
                Point2D::new(r * a.cos(), r * a.sin())
            })
            .collect();
        let orig_area = signed_area(&circle).abs();
        let simplified = rdp_closed(&circle, 0.25);
        let new_area = signed_area(&simplified).abs();

        assert!(simplified.len() < 40, "got {} verts", simplified.len());
        assert!(simplified.len() >= 12, "got {} verts", simplified.len());
        assert!((new_area - orig_area).abs() / orig_area < 0.05);
    }

    #[test]
    fn simplify_preserves_open_path_sentinel() {
        let pts: Vec<Point2D> = (0..20).map(|i| Point2D::new(i as f64, 0.0)).collect();
        let poly = Polygon2D {
            outer: pts,
            holes: Vec::new(),
            area_mm2: -1.0,
        };
        let res = simplify_polygons(&[poly], 0.1);
        assert_eq!(res.len(), 1);
        assert!(res[0].area_mm2 < 0.0);
        assert_eq!(res[0].outer.len(), 2);
    }

    #[test]
    fn huge_tolerance_never_collapses_closed_polygon() {
        let r = 10.0;
        let circle: Vec<Point2D> = (0..64)
            .map(|i| {
                let a = TAU * (i as f64) / 64.0;
                Point2D::new(r * a.cos(), r * a.sin())
            })
            .collect();
        let simplified = rdp_closed(&circle, 1000.0);
        assert!(simplified.len() >= 3);
        assert!(signed_area(&simplified).abs() > 1e-4);
    }

    #[test]
    fn simplify_preserves_interior_hole() {
        let rect_pts = |x0: f64, y0: f64, x1: f64, y1: f64| -> Vec<Point2D> {
            vec![
                Point2D::new(x0, y0),
                Point2D::new((x0 + x1) * 0.5, y0),
                Point2D::new(x1, y0),
                Point2D::new(x1, (y0 + y1) * 0.5),
                Point2D::new(x1, y1),
                Point2D::new((x0 + x1) * 0.5, y1),
                Point2D::new(x0, y1),
                Point2D::new(x0, (y0 + y1) * 0.5),
            ]
        };
        let poly = Polygon2D {
            outer: rect_pts(0.0, 0.0, 20.0, 20.0),
            holes: vec![Ring2D {
                points: rect_pts(5.0, 5.0, 15.0, 15.0),
            }],
            area_mm2: 300.0,
        };
        let res = simplify_polygons(&[poly], 0.1);
        assert_eq!(res.len(), 1);
        assert_eq!(res[0].outer.len(), 4);
        assert_eq!(res[0].holes.len(), 1);
        assert_eq!(res[0].holes[0].points.len(), 4);
        assert!((res[0].area_mm2 - 300.0).abs() < 1e-2);
    }
}

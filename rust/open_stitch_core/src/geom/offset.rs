use cavalier_contours::polyline::{BooleanOp, PlineSource, PlineSourceMut, PlineVertex, Polyline};

use crate::model::geometry::{classify_rings_into_polygons, signed_area, Point2D, Polygon2D};

/// Ensures a closed ring is wound counter-clockwise (positive signed area).
pub fn ensure_ccw(ring: &[Point2D]) -> Vec<Point2D> {
    let mut cleaned = dedup_ring(ring);
    if signed_area(&cleaned) < 0.0 {
        cleaned.reverse();
    }
    cleaned
}

/// Ensures a closed ring is wound clockwise (negative signed area).
pub fn ensure_cw(ring: &[Point2D]) -> Vec<Point2D> {
    let mut cleaned = dedup_ring(ring);
    if signed_area(&cleaned) > 0.0 {
        cleaned.reverse();
    }
    cleaned
}

/// Removes consecutive near-duplicate vertices and closes implicit duplicate tail.
pub fn dedup_ring(ring: &[Point2D]) -> Vec<Point2D> {
    let eps_sq = 1e-10;
    let mut out: Vec<Point2D> = Vec::with_capacity(ring.len());
    for &p in ring {
        if let Some(last) = out.last() {
            if last.dist_sq(p) <= eps_sq {
                continue;
            }
        }
        out.push(p);
    }
    while out.len() >= 2 && out[0].dist_sq(*out.last().unwrap()) <= eps_sq {
        out.pop();
    }
    out
}

/// Flattens a `cavalier_contours` polyline (which may contain arc bulges)
/// back into a clean polyline ring of `Point2D` with sagitta <= `max_err`.
pub(crate) fn flatten_cavalier_pline(pline: &Polyline<f64>, max_err: f64) -> Vec<Point2D> {
    let count = pline.vertex_count();
    if count < 3 {
        return Vec::new();
    }
    let mut pts = Vec::with_capacity(count);
    for i in 0..count {
        let v = pline.at(i);
        let next = pline.at((i + 1) % count);
        pts.push(Point2D::new(v.x, v.y));

        if v.bulge.abs() > 1e-6 {
            // Bulge = tan(sweep / 4)
            let sweep = 4.0 * v.bulge.atan();
            let dx = next.x - v.x;
            let dy = next.y - v.y;
            let chord = (dx * dx + dy * dy).sqrt();
            if chord > 1e-6 {
                let half_angle = sweep.abs() * 0.5;
                let radius = (chord * 0.5) / half_angle.sin().max(1e-6);
                let sagitta_ratio = (1.0 - max_err / radius.max(max_err)).clamp(-1.0, 1.0);
                let max_step = 2.0 * sagitta_ratio.acos().max(0.05);
                let steps = (sweep.abs() / max_step).ceil().clamp(2.0, 24.0) as usize;

                // Arc center from chord midpoint + perpendicular offset.
                let mx = (v.x + next.x) * 0.5;
                let my = (v.y + next.y) * 0.5;
                let nx = -dy / chord;
                let ny = dx / chord;
                let d_to_center = (chord * 0.5) / half_angle.tan();
                let sign = if v.bulge >= 0.0 { 1.0 } else { -1.0 };
                let cx = mx + sign * nx * d_to_center;
                let cy = my + sign * ny * d_to_center;
                let start_ang = (v.y - cy).atan2(v.x - cx);

                for s in 1..steps {
                    let t = s as f64 / steps as f64;
                    let ang = start_ang + sweep * t;
                    pts.push(Point2D::new(cx + radius * ang.cos(), cy + radius * ang.sin()));
                }
            }
        }
    }
    dedup_ring(&pts)
}

/// Offsets a single closed ring using `cavalier_contours::parallel_offset`.
///
/// For a CCW ring, positive `delta_mm` offsets **outward** (right-hand side in
/// `cavalier_contours`), and negative `delta_mm` offsets **inward**.
pub fn offset_ring(ring: &[Point2D], delta_mm: f64) -> Vec<Vec<Point2D>> {
    let cleaned = dedup_ring(ring);
    if cleaned.len() < 3 {
        return Vec::new();
    }
    if delta_mm.abs() <= 1e-6 {
        return vec![cleaned];
    }

    let mut pline = Polyline::new_closed();
    for p in &cleaned {
        pline.add_vertex(PlineVertex::new(p.x, p.y, 0.0));
    }

    // In `cavalier_contours`, `parallel_offset` shifts positive values inward
    // on CCW rings (left side), so negate `delta_mm` so `delta_mm > 0` expands
    // CCW outer rings outward and shrinks CW hole rings inward.
    let raw = pline.parallel_offset(-delta_mm);
    raw.into_iter()
        .map(|p| flatten_cavalier_pline(&p, 0.04))
        .filter(|r| r.len() >= 3 && signed_area(r).abs() > 1e-4)
        .collect()
}

/// Offsets a polygon (outer + holes) by `delta_mm` (> 0 expands, < 0 shrinks).
pub fn offset_polygon(poly: &Polygon2D, delta_mm: f64) -> Vec<Polygon2D> {
    if poly.outer.len() < 3 {
        return Vec::new();
    }
    if delta_mm.abs() <= 1e-6 {
        return vec![poly.clone()];
    }

    let outer_ccw = ensure_ccw(&poly.outer);
    if signed_area(&outer_ccw).abs() <= 1e-4 {
        return Vec::new();
    }

    // When insetting a polygon with holes, subtracting expanded holes from the
    // shrunk outer ring via boolean difference prevents thin shells from
    // inverting into phantom solid rings.
    if delta_mm < 0.0 && !poly.holes.is_empty() {
        let mut outer_pline = Polyline::new_closed();
        for p in &outer_ccw {
            outer_pline.add_vertex(PlineVertex::new(p.x, p.y, 0.0));
        }
        let mut current_pos: Vec<Polyline<f64>> = outer_pline
            .parallel_offset(-delta_mm)
            .into_iter()
            .filter_map(|mut p| {
                if p.area() < 0.0 {
                    p.invert_direction_mut();
                }
                if p.area().abs() > 1e-4 {
                    Some(p)
                } else {
                    None
                }
            })
            .collect();
        if current_pos.is_empty() {
            return Vec::new();
        }

        let mut collected_holes: Vec<Polyline<f64>> = Vec::new();
        for hole in &poly.holes {
            let hole_cw = ensure_cw(&hole.points);
            if signed_area(&hole_cw).abs() <= 1e-4 {
                continue;
            }
            let mut hole_pline = Polyline::new_closed();
            for p in &hole_cw {
                hole_pline.add_vertex(PlineVertex::new(p.x, p.y, 0.0));
            }
            let expanded_holes: Vec<Polyline<f64>> = hole_pline
                .parallel_offset(-delta_mm)
                .into_iter()
                .filter_map(|mut p| {
                    if p.area() < 0.0 {
                        p.invert_direction_mut();
                    }
                    if p.area().abs() > 1e-4 {
                        Some(p)
                    } else {
                        None
                    }
                })
                .collect();

            for exp_hole in expanded_holes {
                let mut next_pos: Vec<Polyline<f64>> = Vec::new();
                for pos in current_pos {
                    let res = pos.boolean(&exp_hole, BooleanOp::Not);
                    for p in res.pos_plines {
                        let mut pl = p.pline;
                        if pl.area() < 0.0 {
                            pl.invert_direction_mut();
                        }
                        if pl.area().abs() > 1e-4 {
                            next_pos.push(pl);
                        }
                    }
                    for h in res.neg_plines {
                        let mut pl = h.pline;
                        if pl.area() > 0.0 {
                            pl.invert_direction_mut();
                        }
                        if pl.area().abs() > 1e-2 {
                            // Merge overlapping expanded holes via BooleanOp::Or so
                            // multi-hole shapes never misclassify intersecting holes.
                            let mut h_pos = pl.clone();
                            h_pos.invert_direction_mut();
                            let mut merged = h_pos;
                            let mut remaining = Vec::with_capacity(collected_holes.len());
                            for existing in collected_holes.drain(..) {
                                let mut ex_pos = existing.clone();
                                ex_pos.invert_direction_mut();
                                let union = merged.boolean(&ex_pos, BooleanOp::Or);
                                if union.pos_plines.len() == 1 {
                                    let mut u = union.pos_plines[0].pline.clone();
                                    if u.area() < 0.0 {
                                        u.invert_direction_mut();
                                    }
                                    merged = u;
                                } else {
                                    remaining.push(existing);
                                }
                            }
                            merged.invert_direction_mut();
                            remaining.push(merged);
                            collected_holes = remaining;
                        }
                    }
                }
                current_pos = next_pos;
                if current_pos.is_empty() {
                    return Vec::new();
                }
            }
        }

        let mut candidate_rings: Vec<Vec<Point2D>> =
            Vec::with_capacity(current_pos.len() + collected_holes.len());
        for pl in current_pos {
            let r = flatten_cavalier_pline(&pl, 0.04);
            if r.len() >= 3 && signed_area(&r).abs() > 1e-4 {
                candidate_rings.push(r);
            }
        }
        for pl in collected_holes {
            let r = flatten_cavalier_pline(&pl, 0.04);
            if r.len() >= 3 && signed_area(&r).abs() > 1e-4 {
                candidate_rings.push(r);
            }
        }
        return classify_rings_into_polygons(candidate_rings);
    }

    let mut candidate_rings = offset_ring(&outer_ccw, delta_mm);
    if candidate_rings.is_empty() {
        return Vec::new();
    }

    // For a CW hole ring, right-hand side is toward the hole interior:
    // delta > 0 shrinks the hole (expanding solid), delta < 0 enlarges hole (shrinking solid).
    for hole in &poly.holes {
        let hole_cw = ensure_cw(&hole.points);
        if signed_area(&hole_cw).abs() <= 1e-4 {
            continue;
        }
        let shifted = offset_ring(&hole_cw, delta_mm);
        for r in shifted {
            if signed_area(&r).abs() > 1e-2 {
                candidate_rings.push(r);
            }
        }
    }

    classify_rings_into_polygons(candidate_rings)
}

/// Applies corner-preserving Laplacian smoothing to a closed outline ring.
///
/// Sharp corners (turn angle > ~35°) and long straight segments (>= 1.5 mm)
/// are kept fixed so intentional corners stay crisp while staircase/pixel
/// jitter on diagonal curves is smoothed out.
pub fn smooth_outline_ring(ring: &[Point2D], passes: usize) -> Vec<Point2D> {
    let mut curr = dedup_ring(ring);
    if curr.len() < 4 || passes == 0 {
        return curr;
    }

    for _ in 0..passes {
        let n = curr.len();
        if n < 4 {
            break;
        }
        let mut next = Vec::with_capacity(n);
        for i in 0..n {
            let prev = curr[(i + n - 1) % n];
            let p = curr[i];
            let nxt = curr[(i + 1) % n];

            let v1x = p.x - prev.x;
            let v1y = p.y - prev.y;
            let v2x = nxt.x - p.x;
            let v2y = nxt.y - p.y;
            let l1 = (v1x * v1x + v1y * v1y).sqrt();
            let l2 = (v2x * v2x + v2y * v2y).sqrt();

            if l1 < 1e-6 || l2 < 1e-6 || l1 >= 1.5 || l2 >= 1.5 {
                next.push(p);
                continue;
            }
            let cos_theta = ((v1x * v2x + v1y * v2y) / (l1 * l2)).clamp(-1.0, 1.0);
            if cos_theta < 0.82 {
                next.push(p);
            } else {
                next.push(Point2D::new(
                    0.25 * prev.x + 0.50 * p.x + 0.25 * nxt.x,
                    0.25 * prev.y + 0.50 * p.y + 0.25 * nxt.y,
                ));
            }
        }
        curr = dedup_ring(&next);
    }

    curr
}

/// Cleans duplicate vertices and re-classifies rings for a valid polygon.
pub fn repair_polygon(poly: &Polygon2D) -> Vec<Polygon2D> {
    let mut rings = Vec::with_capacity(1 + poly.holes.len());
    let outer = ensure_ccw(&poly.outer);
    if outer.len() >= 3 && signed_area(&outer).abs() > 1e-4 {
        rings.push(outer);
    } else {
        return Vec::new();
    }
    for hole in &poly.holes {
        let h = ensure_cw(&hole.points);
        if h.len() >= 3 && signed_area(&h).abs() > 1e-4 {
            rings.push(h);
        }
    }
    classify_rings_into_polygons(rings)
}

/// Exact port of Ink/Stitch `offset_points(pos0, pos1, offset_mm, offset_pct)`.
///
/// Extends/contracts endpoints along the segment axis `(pos1 - pos0).unit()`.
/// Positive offsets widen the segment; negative offsets inset both ends.
pub fn offset_points(
    pos0: Point2D,
    pos1: Point2D,
    offset_mm: (f64, f64),
    offset_pct: (f64, f64),
) -> (Point2D, Point2D) {
    let dx = pos1.x - pos0.x;
    let dy = pos1.y - pos0.y;
    let dist = (dx * dx + dy * dy).sqrt();
    if dist < 1e-6 {
        return (pos0, pos1);
    }

    let ux = dx / dist;
    let uy = dy / dist;

    let mut d0 = offset_mm.0 + dist * offset_pct.0;
    let mut d1 = offset_mm.1 + dist * offset_pct.1;

    // Prevent inversion when insetting past the midpoint.
    let min_remaining = (dist * 0.02).min(0.05);
    if dist + d0 + d1 < min_remaining {
        let target_shrink = -(dist - min_remaining) * 0.5;
        d0 = d0.max(target_shrink);
        d1 = d1.max(target_shrink);
    }

    let out0 = Point2D::new(pos0.x - ux * d0, pos0.y - uy * d0);
    let out1 = Point2D::new(pos1.x + ux * d1, pos1.y + uy * d1);
    (out0, out1)
}

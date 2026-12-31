use crate::geom::offset::offset_points;
use crate::model::element::ReverseRailsMode;
use crate::model::geometry::Point2D;

pub type SatinSection = (Vec<Point2D>, Vec<Point2D>);

#[inline]
pub fn dist(a: Point2D, b: Point2D) -> f64 {
    ((b.x - a.x).powi(2) + (b.y - a.y).powi(2)).sqrt()
}

pub fn polyline_length(pts: &[Point2D]) -> f64 {
    pts.windows(2).map(|w| dist(w[0], w[1])).sum()
}

pub fn interpolate_distance(pts: &[Point2D], target_d: f64) -> Point2D {
    if pts.is_empty() {
        return Point2D::new(0.0, 0.0);
    }
    if pts.len() == 1 || target_d <= 0.0 {
        return pts[0];
    }

    let mut acc = 0.0;
    for w in pts.windows(2) {
        let seg = dist(w[0], w[1]);
        if seg < 1e-9 {
            continue;
        }
        if acc + seg >= target_d {
            let t = ((target_d - acc) / seg).clamp(0.0, 1.0);
            return Point2D::new(w[0].x + (w[1].x - w[0].x) * t, w[0].y + (w[1].y - w[0].y) * t);
        }
        acc += seg;
    }

    *pts.last().unwrap()
}

pub fn interpolate_normalized(pts: &[Point2D], t: f64) -> Point2D {
    let total = polyline_length(pts);
    interpolate_distance(pts, t.clamp(0.0, 1.0) * total)
}

/// Projects `p` onto polyline `pts`, returning `(distance_along_polyline, perpendicular_dist)`.
pub fn project_point(pts: &[Point2D], p: Point2D) -> (f64, f64) {
    if pts.len() < 2 {
        return (0.0, pts.first().map(|&q| dist(p, q)).unwrap_or(f64::INFINITY));
    }
    let mut best_d2 = f64::INFINITY;
    let mut best_s = 0.0;
    let mut acc = 0.0;

    for w in pts.windows(2) {
        let a = w[0];
        let b = w[1];
        let dx = b.x - a.x;
        let dy = b.y - a.y;
        let seg_len_sq = dx * dx + dy * dy;
        if seg_len_sq < 1e-12 {
            continue;
        }
        let t = (((p.x - a.x) * dx + (p.y - a.y) * dy) / seg_len_sq).clamp(0.0, 1.0);
        let qx = a.x + t * dx;
        let qy = a.y + t * dy;
        let d2 = (p.x - qx).powi(2) + (p.y - qy).powi(2);
        if d2 < best_d2 {
            best_d2 = d2;
            best_s = acc + t * seg_len_sq.sqrt();
        }
        acc += seg_len_sq.sqrt();
    }

    (best_s, best_d2.sqrt())
}

/// Returns the sub-polyline spanning arc lengths `[start_d, end_d]`.
pub fn substring_by_distance(pts: &[Point2D], start_d: f64, end_d: f64) -> Vec<Point2D> {
    let total = polyline_length(pts);
    if pts.len() < 2 || total < 1e-6 {
        return Vec::new();
    }
    let s0 = start_d.clamp(0.0, total);
    let s1 = end_d.clamp(0.0, total);
    if s1 - s0 < 1e-5 {
        return Vec::new();
    }

    let mut out = vec![interpolate_distance(pts, s0)];
    let mut acc = 0.0;
    for w in pts.windows(2) {
        acc += dist(w[0], w[1]);
        if acc > s0 + 1e-5 && acc < s1 - 1e-5 {
            out.push(w[1]);
        }
    }
    out.push(interpolate_distance(pts, s1));
    out
}

/// Exact port of `get_rails_to_reverse` in `inkstitch-ref/lib/elements/satin_column/rails.py`.
pub fn align_rails(
    rail_a: &[Point2D],
    rail_b: &[Point2D],
    mode: ReverseRailsMode,
) -> (Vec<Point2D>, Vec<Point2D>) {
    let mut a = rail_a.to_vec();
    let mut b = rail_b.to_vec();

    let (rev_a, rev_b) = match mode {
        ReverseRailsMode::First => (true, false),
        ReverseRailsMode::Second => (false, true),
        ReverseRailsMode::Both => (true, true),
        ReverseRailsMode::None => (false, false),
        ReverseRailsMode::Automatic => {
            if a.len() >= 2 && b.len() >= 2 {
                let mut sum_normal = 0.0;
                let mut sum_rev = 0.0;
                for i in 0..10 {
                    let t = i as f64 / 10.0;
                    let p0 = interpolate_normalized(&a, t);
                    let p1 = interpolate_normalized(&b, t);
                    let p1_rev = interpolate_normalized(&b, 1.0 - t);
                    sum_normal += dist(p0, p1);
                    sum_rev += dist(p0, p1_rev);
                }
                (false, sum_normal > sum_rev)
            } else {
                (false, false)
            }
        }
    };

    if rev_a {
        a.reverse();
    }
    if rev_b {
        b.reverse();
    }
    (a, b)
}

/// Perpendicular normal distance between consecutive satin stitch pairs.
/// Direct port of `_stitch_distance` in `inkstitch-ref/lib/elements/satin_column/rails.py`.
pub fn stitch_distance(pos0: Point2D, pos1: Point2D, prev0: Point2D, prev1: Point2D) -> f64 {
    let sx = prev1.x - prev0.x;
    let sy = prev1.y - prev0.y;
    let slen = (sx * sx + sy * sy).sqrt();
    if slen < 0.01 {
        return dist(pos0, prev0).min(dist(pos1, prev0));
    }
    // Rotate previous stitch vector left 90° for normal.
    let nx = -sy / slen;
    let ny = sx / slen;
    let d0 = ((pos0.x - prev0.x) * nx + (pos0.y - prev0.y) * ny).abs();
    let d1 = ((pos1.x - prev1.x) * nx + (pos1.y - prev1.y) * ny).abs();
    d0.max(d1)
}

/// Exact port of `plot_points_on_rails` with 2-pass adaptive perpendicular spacing
/// so converging V-tips and tight curves maintain uniform thread density.
pub fn plot_points_on_rails(
    sections: &[SatinSection],
    spacing_mm: f64,
    pull_comp_mm: (f64, f64),
    pull_comp_pct: (f64, f64),
) -> Vec<(Point2D, Point2D)> {
    let sp = spacing_mm.max(0.08);
    let mut pairs: Vec<(Point2D, Point2D)> = Vec::new();
    let mut old_pos0 = Point2D::new(0.0, 0.0);
    let mut old_pos1 = Point2D::new(0.0, 0.0);
    let mut last_sec0: Option<&[Point2D]> = None;
    let mut last_sec1: Option<&[Point2D]> = None;

    for (sec_idx, (sec0, sec1)) in sections.iter().enumerate() {
        if sec0.len() < 2 || sec1.len() < 2 {
            continue;
        }
        last_sec0 = Some(sec0);
        last_sec1 = Some(sec1);

        if sec_idx == 0 {
            old_pos0 = sec0[0];
            old_pos1 = sec1[0];
            pairs.push(offset_points(old_pos0, old_pos1, pull_comp_mm, pull_comp_pct));
        }

        let len0 = polyline_length(sec0);
        let len1 = polyline_length(sec1);
        let num_points = len0.max(len1).max(0.01) / sp;
        let section_stitch_spacing = 1.0 / num_points;

        let d_start = stitch_distance(sec0[0], sec1[0], old_pos0, old_pos1);
        let mut to_travel = (1.0 - (d_start / sp).min(1.0)) * section_stitch_spacing;
        let mut cursor = 0.0;
        let mut iterations = 0usize;
        let mut guard = 0usize;
        let max_guard = ((num_points * 8.0).ceil() as usize).max(64);

        while cursor + to_travel <= 1.0 && guard < max_guard {
            guard += 1;
            iterations += 1;

            let t = (cursor + to_travel).clamp(0.0, 1.0);
            let pos0 = interpolate_normalized(sec0, t);
            let pos1 = interpolate_normalized(sec1, t);

            if iterations <= 2 {
                let d = stitch_distance(pos0, pos1, old_pos0, old_pos1);
                if d > 0.01 && ((sp - d) / sp).abs() > 0.05 {
                    let mut revised = (sp / d) * to_travel;
                    if iterations == 1 {
                        revised = revised.min((1.0 - cursor).max(1e-5));
                    }
                    if revised > 1e-5 && revised.is_finite() {
                        to_travel = revised;
                        continue;
                    }
                }
            }

            cursor += to_travel.max(1e-5);
            to_travel = section_stitch_spacing;
            old_pos0 = pos0;
            old_pos1 = pos1;
            pairs.push(offset_points(pos0, pos1, pull_comp_mm, pull_comp_pct));
            iterations = 0;
        }
    }

    if let (Some(s0), Some(s1)) = (last_sec0, last_sec1) {
        if let (Some(&e0), Some(&e1)) = (s0.last(), s1.last()) {
            if !pairs.is_empty() && stitch_distance(e0, e1, old_pos0, old_pos1) > 0.1 {
                pairs.push(offset_points(e0, e1, pull_comp_mm, pull_comp_pct));
            }
        }
    }

    pairs
}

/// Applies one pass of Chaikin corner-cutting smoothing to a polyline.
fn chaikin_smooth(pts: &[Point2D], closed: bool) -> Vec<Point2D> {
    if pts.len() < 3 {
        return pts.to_vec();
    }
    let mut out = Vec::with_capacity(pts.len() * 2);
    if !closed {
        out.push(pts[0]);
    }
    let count = if closed { pts.len() } else { pts.len() - 1 };
    for i in 0..count {
        let a = pts[i];
        let b = pts[(i + 1) % pts.len()];
        out.push(Point2D::new(a.x * 0.75 + b.x * 0.25, a.y * 0.75 + b.y * 0.25));
        out.push(Point2D::new(a.x * 0.25 + b.x * 0.75, a.y * 0.25 + b.y * 0.75));
    }
    if !closed {
        out.push(*pts.last().unwrap());
    }
    out
}

/// Generates a clean two-rail satin pair from a single contour/centerline
/// using 2 passes of Chaikin smoothing + miter-clamped perpendicular normals.
pub fn rails_from_centerline(
    centerline: &[Point2D],
    width_mm: f64,
    closed: bool,
) -> Option<(Vec<Point2D>, Vec<Point2D>)> {
    if centerline.len() < 2 {
        return None;
    }
    let smooth1 = chaikin_smooth(centerline, closed);
    let mut smooth = chaikin_smooth(&smooth1, closed);
    if closed && smooth.len() >= 3 {
        smooth.push(smooth[0]);
    }
    if smooth.len() < 2 {
        return None;
    }

    let half_w = (width_mm * 0.5).max(0.2);
    let n = smooth.len();
    let mut rail_a = Vec::with_capacity(n);
    let mut rail_b = Vec::with_capacity(n);

    for i in 0..n {
        let prev = if i > 0 {
            smooth[i - 1]
        } else if closed {
            smooth[n - 2]
        } else {
            smooth[0]
        };
        let next = if i + 1 < n {
            smooth[i + 1]
        } else if closed {
            smooth[1]
        } else {
            smooth[n - 1]
        };
        let tx = next.x - prev.x;
        let ty = next.y - prev.y;
        let tlen = (tx * tx + ty * ty).sqrt();
        if tlen < 1e-6 {
            continue;
        }
        let nx = -ty / tlen;
        let ny = tx / tlen;
        let p = smooth[i];
        rail_a.push(Point2D::new(p.x + nx * half_w, p.y + ny * half_w));
        rail_b.push(Point2D::new(p.x - nx * half_w, p.y - ny * half_w));
    }

    if rail_a.len() >= 2 && rail_b.len() >= 2 {
        Some((rail_a, rail_b))
    } else {
        None
    }
}

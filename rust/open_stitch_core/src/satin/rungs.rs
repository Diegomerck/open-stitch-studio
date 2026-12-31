use crate::model::geometry::{Point2D, Ring2D};
use crate::satin::compensation::apply_push_comp;
use crate::satin::rails::{polyline_length, project_point, substring_by_distance, SatinSection};

fn segments_cross(a1: Point2D, a2: Point2D, b1: Point2D, b2: Point2D) -> bool {
    let d1x = a2.x - a1.x;
    let d1y = a2.y - a1.y;
    let d2x = b2.x - b1.x;
    let d2y = b2.y - b1.y;
    let denom = d1x * d2y - d1y * d2x;
    if denom.abs() < 1e-10 {
        return false;
    }
    let dx = b1.x - a1.x;
    let dy = b1.y - a1.y;
    let t = (dx * d2y - dy * d2x) / denom;
    let u = (dx * d1y - dy * d1x) / denom;
    t >= -1e-4 && t <= 1.0 + 1e-4 && u >= -1e-4 && u <= 1.0 + 1e-4
}

fn count_rung_crossings(rung: &[Point2D], rail: &[Point2D]) -> usize {
    let mut count = 0usize;
    for rw in rung.windows(2) {
        for pw in rail.windows(2) {
            if segments_cross(rw[0], rw[1], pw[0], pw[1]) {
                count += 1;
            }
        }
    }
    count
}

fn nearest_projection_along_rail(rung: &[Point2D], rail: &[Point2D]) -> f64 {
    let mut best_d = f64::INFINITY;
    let mut best_s = 0.0;
    for &p in rung {
        let (s, d) = project_point(rail, p);
        if d < best_d {
            best_d = d;
            best_s = s;
        }
    }
    // Also check exact intersection midpoints between rung and rail.
    for rw in rung.windows(2) {
        let mid = Point2D::new((rw[0].x + rw[1].x) * 0.5, (rw[0].y + rw[1].y) * 0.5);
        let (s, d) = project_point(rail, mid);
        if d < best_d {
            best_d = d;
            best_s = s;
        }
    }
    best_s
}

/// Port of `SatinColumn.flattened_sections`: applies push compensation,
/// cuts both rails at valid cross-rungs, and returns paired sections.
pub fn build_flattened_sections(
    rail_a: &[Point2D],
    rail_b: &[Point2D],
    rungs: &[Ring2D],
    push_comp_mm: f64,
) -> Vec<SatinSection> {
    let a = apply_push_comp(rail_a, push_comp_mm, push_comp_mm);
    let b = apply_push_comp(rail_b, push_comp_mm, push_comp_mm);

    if a.len() < 2 || b.len() < 2 {
        return Vec::new();
    }

    let len_a = polyline_length(&a);
    let len_b = polyline_length(&b);
    if len_a < 1e-4 || len_b < 1e-4 {
        return Vec::new();
    }

    if rungs.is_empty() {
        return vec![(a, b)];
    }

    let mut cuts_a: Vec<f64> = Vec::new();
    let mut cuts_b: Vec<f64> = Vec::new();

    for rung in rungs {
        let pts = &rung.points;
        if pts.len() < 2 {
            continue;
        }
        // Match Ink/Stitch: ignore rungs that cross the combined rails more than twice.
        let crossings = count_rung_crossings(pts, &a) + count_rung_crossings(pts, &b);
        if crossings > 2 {
            continue;
        }

        let sa = nearest_projection_along_rail(pts, &a);
        let sb = nearest_projection_along_rail(pts, &b);

        if sa > 0.05 && sa < len_a - 0.05 && sb > 0.05 && sb < len_b - 0.05 {
            cuts_a.push(sa);
            cuts_b.push(sb);
        }
    }

    cuts_a.sort_by(|x, y| x.total_cmp(y));
    cuts_b.sort_by(|x, y| x.total_cmp(y));

    let mut bounds_a = Vec::with_capacity(cuts_a.len() + 2);
    bounds_a.push(0.0);
    for c in cuts_a {
        if c - *bounds_a.last().unwrap() > 0.05 {
            bounds_a.push(c);
        }
    }
    bounds_a.push(len_a);

    let mut bounds_b = Vec::with_capacity(cuts_b.len() + 2);
    bounds_b.push(0.0);
    for c in cuts_b {
        if c - *bounds_b.last().unwrap() > 0.05 {
            bounds_b.push(c);
        }
    }
    bounds_b.push(len_b);

    let seg_count = (bounds_a.len() - 1).min(bounds_b.len() - 1);
    let mut sections = Vec::with_capacity(seg_count);
    for i in 0..seg_count {
        let sa = substring_by_distance(&a, bounds_a[i], bounds_a[i + 1]);
        let sb = substring_by_distance(&b, bounds_b[i], bounds_b[i + 1]);
        if sa.len() >= 2 && sb.len() >= 2 {
            sections.push((sa, sb));
        }
    }

    if sections.is_empty() {
        vec![(a, b)]
    } else {
        sections
    }
}

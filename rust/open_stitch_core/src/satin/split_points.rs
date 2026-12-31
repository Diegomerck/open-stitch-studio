use crate::geom::running::{split_segment_even_dist, split_segment_even_n, split_segment_stagger_phase};
use crate::model::element::SatinSplitMethod;
use crate::model::geometry::Point2D;
use crate::satin::rails::dist;

/// Direct port of `get_split_points` in `inkstitch-ref/lib/elements/satin_column/split_points.py`.
#[allow(clippy::too_many_arguments)]
pub fn get_split_points(
    a: Point2D,
    b: Point2D,
    a_short: Point2D,
    b_short: Point2D,
    max_length_mm: f64,
    method: SatinSplitMethod,
    forced_count: Option<usize>,
    row_num: u32,
    from_end: bool,
) -> (Vec<Point2D>, Option<usize>) {
    if max_length_mm <= 0.1 {
        return (Vec::new(), Some(1));
    }

    match method {
        SatinSplitMethod::Default => {
            if dist(a, b) <= max_length_mm {
                return (Vec::new(), Some(1));
            }
            if let Some(count) = forced_count {
                let pts = split_segment_even_n(a, b, count);
                (pts, Some(count))
            } else {
                let pts = split_segment_even_dist(a, b, max_length_mm);
                let count = pts.len() + 1;
                (pts, Some(count))
            }
        }
        SatinSplitMethod::Simple => {
            let pts = split_staggered(a, b, a_short, b_short, max_length_mm, row_num, from_end, 1);
            (pts, None)
        }
        SatinSplitMethod::Staggered => {
            let pts = split_staggered(a, b, a_short, b_short, max_length_mm, row_num, from_end, 4);
            (pts, None)
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn split_staggered(
    a: Point2D,
    b: Point2D,
    a_short: Point2D,
    b_short: Point2D,
    max_length_mm: f64,
    row_num: u32,
    from_end: bool,
    staggers: u32,
) -> Vec<Point2D> {
    let total = dist(a, b);
    if total <= max_length_mm {
        return Vec::new();
    }

    let (p0, p1, s0, s1) = if from_end {
        (b, a, b_short, a_short)
    } else {
        (a, b, a_short, b_short)
    };

    let ux = (p1.x - p0.x) / total;
    let uy = (p1.y - p0.y) / total;
    let proj_s0 = ((s0.x - p0.x) * ux + (s0.y - p0.y) * uy).max(0.0);
    let proj_s1 = ((s1.x - p0.x) * ux + (s1.y - p0.y) * uy).min(total);

    let mut pts = split_segment_stagger_phase(
        p0,
        p1,
        max_length_mm,
        staggers,
        row_num,
        proj_s0,
        Some(proj_s1),
    );
    if from_end {
        pts.reverse();
    }
    pts
}

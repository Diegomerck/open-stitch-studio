use crate::model::geometry::Point2D;
use crate::model::element::SatinSplitMethod;
use crate::geom::offset::offset_points;
use crate::satin::rails::{dist, polyline_length, substring_by_distance};

fn extend_end(rail: &[Point2D], extra_mm: f64, at_end: bool) -> Vec<Point2D> {
    if rail.len() < 2 || extra_mm <= 1e-5 {
        return rail.to_vec();
    }
    let mut out = rail.to_vec();
    if at_end {
        let n = out.len();
        let a = out[n - 2];
        let b = out[n - 1];
        let d = dist(a, b);
        if d > 1e-6 {
            let ux = (b.x - a.x) / d;
            let uy = (b.y - a.y) / d;
            out[n - 1] = Point2D::new(b.x + ux * extra_mm, b.y + uy * extra_mm);
        }
    } else {
        let a = out[0];
        let b = out[1];
        let d = dist(a, b);
        if d > 1e-6 {
            let ux = (a.x - b.x) / d;
            let uy = (a.y - b.y) / d;
            out[0] = Point2D::new(a.x + ux * extra_mm, a.y + uy * extra_mm);
        }
    }
    out
}

/// Port of `apply_push_comp` in `inkstitch-ref/lib/elements/satin_column/compensation.py`.
///
/// Negative `start_mm` / `end_mm` extends the rail outward; positive values trim it inward.
pub fn apply_push_comp(rail: &[Point2D], start_mm: f64, end_mm: f64) -> Vec<Point2D> {
    if rail.len() < 2 {
        return rail.to_vec();
    }
    let mut out = rail.to_vec();
    let mut trim_start = start_mm;
    let mut trim_end = end_mm;

    if trim_start < 0.0 {
        out = extend_end(&out, -trim_start, false);
        trim_start = 0.0;
    }
    if trim_end < 0.0 {
        out = extend_end(&out, -trim_end, true);
        trim_end = 0.0;
    }
    if trim_start <= 1e-6 && trim_end <= 1e-6 {
        return out;
    }

    let total = polyline_length(&out);
    if trim_start + trim_end >= total - 0.15 {
        return out;
    }
    substring_by_distance(&out, trim_start, total - trim_end)
}

/// Port of `inset_short_stitches_sawtooth` in `inkstitch-ref/lib/elements/satin_column/satin_column.py`.
///
/// Prevents thread buildup along tight inner curves by insetting closely-spaced
/// rail needle penetrations in an alternating sawtooth pattern.
pub fn inset_short_stitches_sawtooth(
    pairs: &[(Point2D, Point2D)],
    short_dist_mm: f64,
    inset_percent: f64,
    max_stitch_len_mm: f64,
    split_method: SatinSplitMethod,
) -> Vec<(Point2D, Point2D)> {
    let inset_ratio = (inset_percent / 100.0).clamp(0.0, 0.5);
    if short_dist_mm <= 1e-4 || inset_ratio <= 1e-4 || pairs.is_empty() {
        return pairs.to_vec();
    }

    let mut shortened = Vec::with_capacity(pairs.len());
    let mut last_a: Option<Point2D> = None;
    let mut last_b: Option<Point2D> = None;

    for &(a, b) in pairs {
        let width = dist(a, b);
        let mut inset = inset_ratio * width;
        if matches!(split_method, SatinSplitMethod::Default) && max_stitch_len_mm > 0.0 {
            inset = inset.min(max_stitch_len_mm / 3.0);
        }

        let offset_a = if last_a.map(|la| dist(a, la) >= short_dist_mm).unwrap_or(true) {
            last_a = Some(a);
            0.0
        } else {
            -inset
        };

        let offset_b = if last_b.map(|lb| dist(b, lb) >= short_dist_mm).unwrap_or(true) {
            last_b = Some(b);
            0.0
        } else {
            -inset
        };

        shortened.push(offset_points(a, b, (offset_a, offset_b), (0.0, 0.0)));
    }

    shortened
}

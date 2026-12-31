use crate::model::geometry::Point2D;

fn dist(a: Point2D, b: Point2D) -> f64 {
    ((b.x - a.x).powi(2) + (b.y - a.y).powi(2)).sqrt()
}

/// Port of `RelativeLock` (`half_stitch`: `"0 0.5 1 0.5 0"`) from
/// `inkstitch-ref/lib/stitch_plan/lock_stitch.py`.
///
/// Steps along the first stitch direction (clamped to `0.5..=1.5 mm`) to lock
/// thread tension before trims/color changes and after jumps/starts.
pub fn relative_lock_stitches(stitches: &[Point2D], at_end: bool) -> Vec<Point2D> {
    if stitches.len() < 2 {
        return Vec::new();
    }

    let ordered: Vec<Point2D> = if at_end {
        stitches.iter().rev().copied().collect()
    } else {
        stitches.to_vec()
    };

    let anchor = ordered[0];
    let (ux, uy, length) = get_direction_and_length(&ordered);

    let pattern: &[f64] = if at_end {
        // Omit duplicate anchor point at end.
        &[0.5, 1.0, 0.5, 0.0]
    } else {
        &[0.0, 0.5, 1.0, 0.5, 0.0]
    };

    pattern
        .iter()
        .map(|&delta| {
            Point2D::new(
                anchor.x + delta * length * ux,
                anchor.y + delta * length * uy,
            )
        })
        .collect()
}

fn get_direction_and_length(ordered: &[Point2D]) -> (f64, f64, f64) {
    let anchor = ordered[0];
    let limit = ordered.len().min(16);
    for &p in &ordered[1..limit] {
        let d = dist(anchor, p);
        if d > 0.5 {
            let ux = (p.x - anchor.x) / d;
            let uy = (p.y - anchor.y) / d;
            let clamped = d.clamp(0.5, 1.5);
            return (ux, uy, clamped);
        }
    }
    (1.0, 0.0, 0.5)
}

/// Port of `AbsoluteLock` (`back_forth`: `"1 1 -1 -1"`) from
/// `inkstitch-ref/lib/stitch_plan/lock_stitch.py`.
pub fn absolute_lock_stitches(stitches: &[Point2D], at_end: bool, step_mm: f64) -> Vec<Point2D> {
    if stitches.len() < 2 {
        return Vec::new();
    }
    let ordered: Vec<Point2D> = if at_end {
        stitches.iter().rev().copied().collect()
    } else {
        stitches.to_vec()
    };
    let a = ordered[0];
    let (ux, uy, _) = get_direction_and_length(&ordered);
    let step = step_mm.clamp(0.3, 2.0);
    let deltas = if at_end {
        vec![step, 0.0, step, 0.0]
    } else {
        vec![0.0, step, 0.0, step, 0.0]
    };
    deltas
        .into_iter()
        .map(|t| Point2D::new(a.x + ux * t, a.y + uy * t))
        .collect()
}

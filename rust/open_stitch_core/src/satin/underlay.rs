use crate::geom::running::{even_running_stitch, split_segment_even_dist};
use crate::model::geometry::Point2D;
use crate::model::stitch_plan::StitchCommand;
use crate::satin::rails::{dist, plot_points_on_rails, SatinSection};

/// Center-Walk underlay running down the midpoint centerline of a Satin column.
pub fn center_walk_underlay(
    sections: &[SatinSection],
    stitch_len_mm: f64,
    tol_mm: f64,
    repeats: u32,
) -> Vec<StitchCommand> {
    let pairs = plot_points_on_rails(sections, 0.8, (0.0, 0.0), (0.0, 0.0));
    if pairs.is_empty() {
        return Vec::new();
    }
    let center: Vec<Point2D> = pairs
        .into_iter()
        .map(|(a, b)| Point2D::new((a.x + b.x) * 0.5, (a.y + b.y) * 0.5))
        .collect();

    let run = even_running_stitch(&center, stitch_len_mm.max(0.8), tol_mm.max(0.05));
    let mut out: Vec<StitchCommand> = run.iter().map(|p| StitchCommand::stitch(p.x, p.y)).collect();
    let reps = repeats.clamp(1, 3);
    for r in 1..reps {
        if r % 2 == 1 {
            out.extend(run.iter().rev().skip(1).map(|p| StitchCommand::stitch(p.x, p.y)));
        } else {
            out.extend(run.iter().skip(1).map(|p| StitchCommand::stitch(p.x, p.y)));
        }
    }
    out
}

/// Contour-Walk underlay traveling up one inset rail and down the other.
pub fn contour_underlay(
    sections: &[SatinSection],
    inset_mm: f64,
    stitch_len_mm: f64,
    tol_mm: f64,
) -> Vec<StitchCommand> {
    let inset = inset_mm.abs().max(0.1);
    let pairs = plot_points_on_rails(sections, tol_mm.max(0.2), (-inset, -inset), (0.0, 0.0));
    if pairs.is_empty() {
        return Vec::new();
    }
    let side_a: Vec<Point2D> = pairs.iter().map(|p| p.0).collect();
    let side_b: Vec<Point2D> = pairs.iter().rev().map(|p| p.1).collect();

    let mut run_a = even_running_stitch(&side_a, stitch_len_mm.max(0.8), tol_mm.max(0.05));
    let run_b = even_running_stitch(&side_b, stitch_len_mm.max(0.8), tol_mm.max(0.05));

    if let (Some(&end_a), Some(&start_b)) = (run_a.last(), run_b.first()) {
        if dist(end_a, start_b) > stitch_len_mm {
            run_a.extend(split_segment_even_dist(end_a, start_b, stitch_len_mm));
        }
    }
    run_a.extend(run_b);

    run_a
        .into_iter()
        .map(|p| StitchCommand::stitch(p.x, p.y))
        .collect()
}

/// Zigzag ("German") underlay crisscrossing softly underneath the Satin top layer.
pub fn zigzag_underlay(
    sections: &[SatinSection],
    spacing_mm: f64,
    inset_mm: f64,
    max_stitch_len_mm: f64,
) -> Vec<StitchCommand> {
    let inset = inset_mm.abs();
    let pairs = plot_points_on_rails(
        sections,
        (spacing_mm * 0.5).max(0.4),
        (-inset, -inset),
        (0.0, 0.0),
    );
    if pairs.is_empty() {
        return Vec::new();
    }

    let forward: Vec<Point2D> = pairs
        .iter()
        .enumerate()
        .map(|(i, &(a, b))| if i % 2 == 0 { a } else { b })
        .collect();
    let backward: Vec<Point2D> = pairs
        .iter()
        .enumerate()
        .rev()
        .map(|(i, &(a, b))| if i % 2 == 0 { b } else { a })
        .collect();

    let mut out: Vec<StitchCommand> = Vec::new();
    let max_len = max_stitch_len_mm.max(1.5);
    let mut push_with_split = |pts: &[Point2D]| {
        for &p in pts {
            if let Some(prev) = out.last().copied() {
                if dist(prev.point(), p) > max_len {
                    for mid in split_segment_even_dist(prev.point(), p, max_len) {
                        out.push(StitchCommand::stitch(mid.x, mid.y));
                    }
                }
            }
            out.push(StitchCommand::stitch(p.x, p.y));
        }
    };

    push_with_split(&forward);
    push_with_split(&backward);
    out
}

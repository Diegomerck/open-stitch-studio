use std::f64::consts::{PI, TAU};

use crate::model::geometry::Point2D;

fn dist(a: Point2D, b: Point2D) -> f64 {
    ((b.x - a.x).powi(2) + (b.y - a.y).powi(2)).sqrt()
}

fn sub(a: Point2D, b: Point2D) -> Point2D {
    Point2D::new(a.x - b.x, a.y - b.y)
}

fn add(a: Point2D, b: Point2D) -> Point2D {
    Point2D::new(a.x + b.x, a.y + b.y)
}

fn mul(a: Point2D, s: f64) -> Point2D {
    Point2D::new(a.x * s, a.y * s)
}

fn dot(a: Point2D, b: Point2D) -> f64 {
    a.x * b.x + a.y * b.y
}

fn vec_len(a: Point2D) -> f64 {
    (a.x * a.x + a.y * a.y).sqrt()
}

fn rem_euclid_tau(angle: f64) -> f64 {
    angle.rem_euclid(TAU)
}

/// Modular angular interval containing either all angles or < half a circle.
/// Direct port of `AngleInterval` in `inkstitch-ref/lib/stitches/running_stitch.py`.
#[derive(Debug, Clone, Copy)]
struct AngleInterval {
    a: f64,
    b: f64,
    is_all: bool,
}

impl AngleInterval {
    fn all_angles() -> Self {
        Self {
            a: 0.0,
            b: TAU,
            is_all: true,
        }
    }

    fn from_ball(p: Point2D, epsilon: f64) -> Self {
        let d = vec_len(p);
        if d <= epsilon {
            return Self::all_angles();
        }
        let center = p.y.atan2(p.x);
        let delta = (epsilon / d).clamp(-1.0, 1.0).asin();
        Self {
            a: center - delta,
            b: center + delta,
            is_all: false,
        }
    }

    fn from_segment(a: Point2D, b: Point2D) -> Option<Self> {
        let angle_a = a.y.atan2(a.x);
        let angle_b = b.y.atan2(b.x);
        let diff = rem_euclid_tau(angle_b - angle_a);
        if diff == 0.0 || (diff - PI).abs() < 1e-12 {
            None
        } else if diff < PI {
            Some(Self {
                a: angle_a - 1e-6,
                b: angle_b + 1e-6,
                is_all: false,
            })
        } else {
            Some(Self {
                a: angle_b - 1e-6,
                b: angle_a + 1e-6,
                is_all: false,
            })
        }
    }

    fn contains_angle(&self, angle: f64) -> bool {
        if self.is_all {
            return true;
        }
        rem_euclid_tau(angle - self.a) <= rem_euclid_tau(self.b - self.a)
    }

    fn contains_point(&self, p: Point2D) -> bool {
        self.contains_angle(p.y.atan2(p.x))
    }

    fn intersect(self, other: Option<Self>) -> Option<Self> {
        let other = other?;
        if self.is_all {
            Some(other)
        } else if other.is_all {
            Some(self)
        } else if self.contains_angle(other.a) {
            if other.contains_angle(self.b) {
                Some(Self {
                    a: other.a,
                    b: self.b,
                    is_all: false,
                })
            } else {
                Some(other)
            }
        } else if other.contains_angle(self.a) {
            if self.contains_angle(other.b) {
                Some(Self {
                    a: self.a,
                    b: other.b,
                    is_all: false,
                })
            } else {
                Some(self)
            }
        } else {
            None
        }
    }

    fn cut_segment(&self, origin: Point2D, a: Point2D, b: Point2D) -> Option<Point2D> {
        if self.is_all {
            return None;
        }
        let seg_arc = match Self::from_segment(sub(a, origin), sub(b, origin)) {
            Some(arc) => arc,
            None => return Some(a),
        };
        if seg_arc.contains_angle(self.a) {
            Some(cut_segment_with_angle(origin, self.a, a, b))
        } else if seg_arc.contains_angle(self.b) {
            Some(cut_segment_with_angle(origin, self.b, a, b))
        } else {
            None
        }
    }
}

fn cut_segment_with_angle(origin: Point2D, angle: f64, a: Point2D, b: Point2D) -> Point2D {
    let p = sub(a, origin);
    let d = sub(b, a);
    let c = Point2D::new(angle.cos(), angle.sin());
    let denom = d.x * c.y - d.y * c.x;
    if denom.abs() < 1e-12 {
        return a;
    }
    let t = ((p.y * c.x - p.x * c.y) / denom).clamp(0.0, 1.0);
    add(a, mul(d, t))
}

fn cut_segment_with_circle(origin: Point2D, r: f64, a: Point2D, b: Point2D) -> Point2D {
    let p = sub(a, origin);
    let d = sub(b, a);
    let p2 = dot(p, p);
    let d2 = dot(d, d);
    if d2 < 1e-12 {
        return b;
    }
    let r2 = r * r;
    let pd = dot(p, d);
    let disc = (pd * pd + r2 * d2 - p2 * d2).max(0.0);
    let t = ((disc.sqrt() - pd) / d2).clamp(0.0, 1.0);
    add(a, mul(d, t))
}

/// Zhao-Saalfeld sleeve-fitting single stitch step.
fn take_stitch(
    start: Point2D,
    points: &[Point2D],
    idx: usize,
    stitch_length: f64,
    tolerance: f64,
) -> (Option<Point2D>, Option<usize>) {
    if idx >= points.len() {
        return (None, None);
    }
    let mut sleeve = AngleInterval::all_angles();
    let mut last = start;

    for i in idx..points.len() {
        let p = points[i];
        let rel = sub(p, start);
        if sleeve.contains_point(rel) {
            if dist(start, p) < stitch_length {
                match sleeve.intersect(Some(AngleInterval::from_ball(rel, tolerance))) {
                    Some(next_sleeve) => {
                        sleeve = next_sleeve;
                        last = p;
                        continue;
                    }
                    None => {
                        return (Some(last), Some(i));
                    }
                }
            } else {
                let cut = cut_segment_with_circle(start, stitch_length, last, p);
                return (Some(cut), Some(i));
            }
        } else {
            let mut cut = sleeve.cut_segment(start, last, p).unwrap_or(last);
            if dist(start, cut) > stitch_length {
                cut = cut_segment_with_circle(start, stitch_length, last, p);
            }
            return (Some(cut), Some(i));
        }
    }

    (points.last().copied(), None)
}

/// Splits a polyline at sharp corners (turn angle > 45°).
pub fn path_to_curves(points: &[Point2D], min_len: f64) -> Vec<Vec<Point2D>> {
    if points.len() < 3 {
        return vec![points.to_vec()];
    }
    let mut curves = Vec::new();
    let mut last = 0usize;
    let mut last_seg = sub(points[1], points[0]);
    let mut seg_len = vec_len(last_seg);

    for i in 1..(points.len() - 1) {
        let a = last_seg;
        let b = sub(points[i + 1], points[i]);
        let aabb = dot(a, a) * dot(b, b);
        let ab = dot(a, b);
        let abab = ab * ab.abs();

        // Turn angle > 45 deg: cos(theta) <= sqrt(0.5)
        if aabb > 0.0 && abab <= 0.5 * aabb {
            if seg_len >= min_len {
                curves.push(points[last..=i].to_vec());
                last = i;
            }
            seg_len = 0.0;
        }

        if dot(b, b) > 0.0 {
            last_seg = b;
        }
        seg_len += vec_len(b);
    }

    curves.push(points[last..].to_vec());
    curves
}

fn stitch_curve_evenly(
    points: &[Point2D],
    stitch_length: f64,
    tolerance: f64,
) -> Vec<Point2D> {
    if points.len() < 2 {
        return Vec::new();
    }
    let n = points.len();
    let mut dist_left = vec![0.0f64; n];
    for j in (0..(n - 1)).rev() {
        dist_left[j] = dist_left[j + 1] + dist(points[j], points[j + 1]);
    }

    let mut i = Some(1usize);
    let mut last = points[0];
    let mut stitches = Vec::new();
    let mut guard = 0usize;
    let max_iters = (n * 8)
        .max((dist_left[0] / stitch_length.max(0.05)).ceil() as usize * 16)
        .max(256);

    while let Some(idx) = i {
        if idx >= n || guard >= max_iters {
            break;
        }
        guard += 1;

        let d = dist(last, points[idx]) + dist_left[idx];
        if d <= 1e-6 {
            break;
        }
        let target_len = d / (d / stitch_length).ceil() + 1e-6;
        let (stitch_opt, next_idx) = take_stitch(last, points, idx, target_len, tolerance);
        if let Some(st) = stitch_opt {
            if dist(last, st) > 1e-6 {
                stitches.push(st);
                last = st;
            } else {
                // Guarantee forward progress on degenerate micro-steps without jumping across arcs.
                if idx < n && dist(last, points[idx]) > 1e-4 {
                    stitches.push(points[idx]);
                    last = points[idx];
                }
                i = Some(next_idx.unwrap_or(idx + 1).max(idx + 1));
                continue;
            }
        }
        i = next_idx;
    }

    // If the iteration guard stopped early, walk remaining vertices sequentially
    // (never jump directly across open space to `points.last()`).
    if let Some(rem_idx) = i {
        if rem_idx < n {
            for &pt in &points[rem_idx..] {
                if dist(last, pt) > stitch_length {
                    for mid in split_segment_even_dist(last, pt, stitch_length) {
                        stitches.push(mid);
                        last = mid;
                    }
                }
                if dist(last, pt) > 1e-4 {
                    stitches.push(pt);
                    last = pt;
                }
            }
        }
    }

    if let Some(&end_pt) = points.last() {
        if stitches.last().map(|&p| dist(p, end_pt) > 1e-4).unwrap_or(true) {
            stitches.push(end_pt);
        }
    }

    stitches
}

/// Port of Ink/Stitch `even_running_stitch` using Zhao-Saalfeld sleeve fitting.
/// Includes start and end points.
pub fn even_running_stitch(
    points: &[Point2D],
    stitch_length_mm: f64,
    tolerance_mm: f64,
) -> Vec<Point2D> {
    if points.is_empty() {
        return Vec::new();
    }
    if points.len() == 1 {
        return vec![points[0]];
    }

    let sl = stitch_length_mm.max(0.1);
    let tol = tolerance_mm.max(0.01);
    let mut stitches = vec![points[0]];

    for curve in path_to_curves(points, 2.0 * tol) {
        let mut part = stitch_curve_evenly(&curve, sl, tol);
        stitches.append(&mut part);
    }

    stitches
}

/// Running stitch with optional triple/bean repeat (`repeats >= 3`).
pub fn bean_running_stitch(
    points: &[Point2D],
    stitch_length_mm: f64,
    tolerance_mm: f64,
    repeats: u32,
) -> Vec<Point2D> {
    let base = even_running_stitch(points, stitch_length_mm, tolerance_mm);
    if repeats < 3 || base.len() < 2 {
        return base;
    }

    let extra_pairs = (repeats.min(7) - 1) / 2;
    let mut out = Vec::with_capacity(base.len() * (1 + 2 * extra_pairs as usize));
    out.push(base[0]);
    for w in base.windows(2) {
        let a = w[0];
        let b = w[1];
        for _ in 0..extra_pairs {
            out.push(b);
            out.push(a);
        }
        out.push(b);
    }
    out
}

/// Splits segment `(a, b)` into `segments` equal parts, returning only interior points.
pub fn split_segment_even_n(a: Point2D, b: Point2D, segments: usize) -> Vec<Point2D> {
    if segments <= 1 {
        return Vec::new();
    }
    (1..segments)
        .map(|i| {
            let t = i as f64 / segments as f64;
            Point2D::new(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)
        })
        .collect()
}

/// Splits segment `(a, b)` evenly so no piece exceeds `max_length`, returning interior points.
pub fn split_segment_even_dist(a: Point2D, b: Point2D, max_length: f64) -> Vec<Point2D> {
    let d = dist(a, b);
    if d <= max_length || max_length <= 0.05 {
        return Vec::new();
    }
    let segments = (d / max_length).ceil() as usize;
    split_segment_even_n(a, b, segments)
}

/// Splits segment `(a, b)` with staggered phase for satin long-stitch splitting.
pub fn split_segment_stagger_phase(
    a: Point2D,
    b: Point2D,
    segment_length: f64,
    num_staggers: u32,
    this_segment_num: u32,
    min_val: f64,
    max_val: Option<f64>,
) -> Vec<Point2D> {
    let distance = dist(a, b);
    if distance < 1e-6 || segment_length <= 0.05 {
        return Vec::new();
    }
    let ns = num_staggers.max(1) as f64;
    let stagger_phase = (this_segment_num as f64 / ns).rem_euclid(1.0);
    let mut progress = stagger_phase * segment_length;
    let max_v = max_val.unwrap_or(distance);

    let mut out = Vec::new();
    while progress < distance {
        if progress > min_val && progress < max_v {
            let t = progress / distance;
            out.push(Point2D::new(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t));
        }
        progress += segment_length;
    }
    out
}

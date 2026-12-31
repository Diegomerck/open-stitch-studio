use crate::model::geometry::{point_in_polygon, Point2D, Polygon2D};

/// Unit vector along stitch row direction ("east").
#[inline]
pub fn east(angle_rad: f64) -> Point2D {
    Point2D::new(angle_rad.cos(), angle_rad.sin())
}

/// Unit normal vector perpendicular to stitch rows ("north").
#[inline]
pub fn north(angle_rad: f64) -> Point2D {
    Point2D::new(-angle_rad.sin(), angle_rad.cos())
}

#[inline]
pub fn dot(a: Point2D, b: Point2D) -> f64 {
    a.x * b.x + a.y * b.y
}

#[inline]
pub fn dist(a: Point2D, b: Point2D) -> f64 {
    ((b.x - a.x).powi(2) + (b.y - a.y).powi(2)).sqrt()
}

/// Global origin-aligned row number matching `inkstitch-ref/lib/stitches/fill.py`.
#[inline]
pub fn row_num(point: Point2D, angle_rad: f64, row_spacing_mm: f64) -> i64 {
    (dot(point, north(angle_rad)) / row_spacing_mm.max(0.05)).round() as i64
}

/// Origin-aligned brick stagger offset matching `inkstitch-ref/lib/stitches/fill.py`.
///
/// With `staggers = 4`, row phases repeat every 4 rows at 0%, 25%, 50%, 75% of
/// `max_stitch_length_mm`, anchored to canvas origin `(0, 0)` so abutting fill
/// shapes at the same angle & spacing tile invisibly.
pub fn adjust_stagger(
    stitch: Point2D,
    angle_rad: f64,
    row_spacing_mm: f64,
    max_stitch_length_mm: f64,
    staggers: u32,
) -> Point2D {
    let st = staggers.max(1) as f64;
    let e = east(angle_rad);
    let this_row = row_num(stitch, angle_rad, row_spacing_mm) as f64;
    let stagger_phase = (this_row / st).rem_euclid(1.0);
    let stagger_offset = stagger_phase * max_stitch_length_mm;
    let offset = (dot(stitch, e) - stagger_offset).rem_euclid(max_stitch_length_mm);
    Point2D::new(stitch.x - offset * e.x, stitch.y - offset * e.y)
}

/// Intersects a polygon (outer + holes) with an origin-aligned parallel grating.
///
/// Returns rows of `(start, end)` segments oriented along `east(angle_rad)`.
pub fn intersect_polygon_with_grating(
    poly: &Polygon2D,
    angle_rad: f64,
    row_spacing_mm: f64,
) -> Vec<Vec<(Point2D, Point2D)>> {
    if poly.outer.len() < 3 {
        return Vec::new();
    }
    let spacing = row_spacing_mm.max(0.08);
    let e = east(angle_rad);
    let n = north(angle_rad);

    let mut min_n = f64::INFINITY;
    let mut max_n = f64::NEG_INFINITY;
    for &p in &poly.outer {
        let pn = dot(p, n);
        if pn < min_n {
            min_n = pn;
        }
        if pn > max_n {
            max_n = pn;
        }
    }
    if !min_n.is_finite() || max_n - min_n < 1e-4 {
        return Vec::new();
    }

    // Align row coordinates to exact integer multiples of `spacing` from origin.
    let first_idx = (min_n / spacing).floor() as i64;
    let last_idx = (max_n / spacing).ceil() as i64;

    let mut rows = Vec::new();
    let mut xs: Vec<f64> = Vec::with_capacity(16);

    let intersect_ring = |ring: &[Point2D], y_n: f64, xs: &mut Vec<f64>| {
        let len = ring.len();
        if len < 3 {
            return;
        }
        for i in 0..len {
            let a = ring[i];
            let b = ring[(i + 1) % len];
            let ay = dot(a, n);
            let by = dot(b, n);
            // Half-open crossing test avoids double-counting vertices.
            if (ay <= y_n) != (by <= y_n) {
                let dy = by - ay;
                if dy.abs() < 1e-12 {
                    continue;
                }
                let t = (y_n - ay) / dy;
                let ax = dot(a, e);
                let bx = dot(b, e);
                xs.push(ax + t * (bx - ax));
            }
        }
    };

    for row_i in first_idx..=last_idx {
        let y_n = row_i as f64 * spacing;
        if y_n <= min_n + 1e-6 || y_n >= max_n - 1e-6 {
            continue;
        }
        xs.clear();
        intersect_ring(&poly.outer, y_n, &mut xs);
        for hole in &poly.holes {
            intersect_ring(&hole.points, y_n, &mut xs);
        }

        if xs.len() < 2 {
            continue;
        }
        xs.sort_by(|a, b| a.total_cmp(b));

        let mut segs = Vec::new();
        let pair_count = xs.len() / 2;
        for k in 0..pair_count {
            let x0 = xs[2 * k];
            let x1 = xs[2 * k + 1];
            if x1 - x0 < 0.05 {
                continue;
            }
            let p0 = Point2D::new(e.x * x0 + n.x * y_n, e.y * x0 + n.y * y_n);
            let p1 = Point2D::new(e.x * x1 + n.x * y_n, e.y * x1 + n.y * y_n);
            let mid = Point2D::new((p0.x + p1.x) * 0.5, (p0.y + p1.y) * 0.5);
            if !point_in_polygon(mid, poly) {
                continue;
            }
            segs.push((p0, p1));
        }

        if !segs.is_empty() {
            rows.push(segs);
        }
    }

    rows
}

/// Generates staggered needle penetrations along a single Tatami fill row.
pub fn stitch_row(
    beg: Point2D,
    end: Point2D,
    angle_rad: f64,
    row_spacing_mm: f64,
    max_stitch_length_mm: f64,
    staggers: u32,
    skip_last: bool,
) -> Vec<Point2D> {
    let seg_len = dist(beg, end);
    if seg_len < 1e-4 {
        return vec![beg];
    }

    let max_len = max_stitch_length_mm.max(0.5);
    let row_dir = Point2D::new((end.x - beg.x) / seg_len, (end.y - beg.y) / seg_len);
    let mut out = Vec::with_capacity((seg_len / max_len).ceil() as usize + 3);
    out.push(beg);

    let mut first_stitch = adjust_stagger(beg, angle_rad, row_spacing_mm, max_len, staggers);
    let delta = Point2D::new(first_stitch.x - beg.x, first_stitch.y - beg.y);
    let mut proj = dot(delta, row_dir);

    while proj < -1e-6 {
        first_stitch = Point2D::new(
            first_stitch.x + row_dir.x * max_len,
            first_stitch.y + row_dir.y * max_len,
        );
        proj += max_len;
    }

    while proj >= max_len {
        first_stitch = Point2D::new(
            first_stitch.x - row_dir.x * max_len,
            first_stitch.y - row_dir.y * max_len,
        );
        proj -= max_len;
    }

    let mut offset = proj;
    while offset < seg_len {
        if offset > 0.05 && offset < seg_len - 0.05 {
            out.push(Point2D::new(
                beg.x + row_dir.x * offset,
                beg.y + row_dir.y * offset,
            ));
        }
        offset += max_len;
    }

    if !skip_last {
        if let Some(&last) = out.last() {
            if dist(last, end) > 0.05 {
                out.push(end);
            }
        }
    }

    out
}

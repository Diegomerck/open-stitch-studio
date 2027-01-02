use crate::geom::boolean::{boolean_polygon_sets, BooleanOpKind};
use crate::model::geometry::{Point2D, Polygon2D};

const MIN_CUT_LEN_MM: f64 = 0.05;
const SLIT_HALF_WIDTH_MM: f64 = 0.005;
const ENDPOINT_EPS_MM: f64 = 1e-4;

#[inline]
fn pt_dist(a: Point2D, b: Point2D) -> f64 {
    a.dist_sq(b).sqrt()
}

/// Computes intersection parameters `(t, u)` for segments `p -> p2` and `q -> q2`.
/// Returns `Some((t, u, hit_point))` when `0 <= t <= 1` and `0 <= u <= 1`.
fn segment_intersection(
    p: Point2D,
    p2: Point2D,
    q: Point2D,
    q2: Point2D,
) -> Option<(f64, f64, Point2D)> {
    let rx = p2.x - p.x;
    let ry = p2.y - p.y;
    let sx = q2.x - q.x;
    let sy = q2.y - q.y;
    let denom = rx * sy - ry * sx;
    if denom.abs() < 1e-10 {
        return None;
    }
    let qpx = q.x - p.x;
    let qpy = q.y - p.y;
    let t = (qpx * sy - qpy * sx) / denom;
    let u = (qpx * ry - qpy * rx) / denom;
    if (-1e-7..=1.0 + 1e-7).contains(&t) && (-1e-7..=1.0 + 1e-7).contains(&u) {
        let tc = t.clamp(0.0, 1.0);
        let uc = u.clamp(0.0, 1.0);
        Some((tc, uc, Point2D::new(p.x + rx * tc, p.y + ry * tc)))
    } else {
        None
    }
}

fn polyline_length(pts: &[Point2D]) -> f64 {
    let mut len = 0.0;
    for w in pts.windows(2) {
        len += pt_dist(w[0], w[1]);
    }
    len
}

/// Splits an open polyline along segment `a -> b`, handling multiple crossings.
/// Returns `None` if fewer than 2 non-degenerate pieces are produced.
fn split_open_polyline(pts: &[Point2D], a: Point2D, b: Point2D) -> Option<Vec<Vec<Point2D>>> {
    if pts.len() < 2 {
        return None;
    }
    let first_pt = pts[0];
    let last_pt = pts[pts.len() - 1];

    let mut pieces: Vec<Vec<Point2D>> = Vec::new();
    let mut current: Vec<Point2D> = vec![pts[0]];
    let mut cut_count = 0usize;

    for i in 0..pts.len() - 1 {
        let p0 = pts[i];
        let p1 = pts[i + 1];

        if let Some((_t, _u, hit)) = segment_intersection(p0, p1, a, b) {
            let near_overall_start = pt_dist(hit, first_pt) <= ENDPOINT_EPS_MM;
            let near_overall_end = pt_dist(hit, last_pt) <= ENDPOINT_EPS_MM;
            if !near_overall_start && !near_overall_end {
                if current
                    .last()
                    .is_none_or(|prev| pt_dist(*prev, hit) > ENDPOINT_EPS_MM)
                {
                    current.push(hit);
                }
                if current.len() >= 2 && polyline_length(&current) >= MIN_CUT_LEN_MM {
                    pieces.push(current);
                    cut_count += 1;
                }
                current = vec![hit];
            }
        }

        if current
            .last()
            .is_none_or(|prev| pt_dist(*prev, p1) > ENDPOINT_EPS_MM)
        {
            current.push(p1);
        }
    }

    if current.len() >= 2 && polyline_length(&current) >= MIN_CUT_LEN_MM {
        pieces.push(current);
    }

    if cut_count >= 1 && pieces.len() >= 2 {
        Some(pieces)
    } else {
        None
    }
}

/// Builds a razor-thin rectangular slit polygon along `a -> b` with half-width
/// `SLIT_HALF_WIDTH_MM`.
fn build_cut_slit(a: Point2D, b: Point2D) -> Option<Polygon2D> {
    let dx = b.x - a.x;
    let dy = b.y - a.y;
    let len = (dx * dx + dy * dy).sqrt();
    if len < MIN_CUT_LEN_MM {
        return None;
    }
    let nx = (-dy / len) * SLIT_HALF_WIDTH_MM;
    let ny = (dx / len) * SLIT_HALF_WIDTH_MM;
    let outer = vec![
        Point2D::new(a.x - nx, a.y - ny),
        Point2D::new(b.x - nx, b.y - ny),
        Point2D::new(b.x + nx, b.y + ny),
        Point2D::new(a.x + nx, a.y + ny),
    ];
    Some(Polygon2D {
        outer,
        holes: Vec::new(),
        area_mm2: len * SLIT_HALF_WIDTH_MM * 2.0,
    })
}

/// Cuts open polylines and closed polygons along the segment `cut_start -> cut_end`.
///
/// Returns an empty `Vec` if no polygon in `polygons` was cleanly cut.
/// When at least one polygon is cut, each split piece is returned in its own
/// `Vec<Polygon2D>` (and any untouched sibling polygons are grouped together
/// into one trailing `Vec<Polygon2D>`).
pub fn knife_cut_polygons(
    polygons: &[Polygon2D],
    cut_start: Point2D,
    cut_end: Point2D,
) -> Vec<Vec<Polygon2D>> {
    if polygons.is_empty() || pt_dist(cut_start, cut_end) < MIN_CUT_LEN_MM {
        return Vec::new();
    }

    let slit = match build_cut_slit(cut_start, cut_end) {
        Some(s) => s,
        None => return Vec::new(),
    };

    let mut cut_groups: Vec<Vec<Polygon2D>> = Vec::new();
    let mut untouched: Vec<Polygon2D> = Vec::new();
    let mut any_cut = false;

    for poly in polygons {
        let is_open = poly.area_mm2 < 0.0 || poly.outer.len() < 3;
        if is_open {
            if let Some(pieces) = split_open_polyline(&poly.outer, cut_start, cut_end) {
                any_cut = true;
                for piece in pieces {
                    cut_groups.push(vec![Polygon2D {
                        outer: piece,
                        holes: Vec::new(),
                        area_mm2: -1.0,
                    }]);
                }
            } else {
                untouched.push(poly.clone());
            }
        } else {
            let res = boolean_polygon_sets(
                std::slice::from_ref(poly),
                std::slice::from_ref(&slit),
                BooleanOpKind::Difference,
            );
            if res.len() >= 2 {
                any_cut = true;
                for piece in res {
                    cut_groups.push(vec![piece]);
                }
            } else if res.len() == 1 && res[0].holes.len() < poly.holes.len() {
                // Single-side cut opening a hole (e.g., donut -> C-shape).
                any_cut = true;
                cut_groups.push(res);
            } else {
                untouched.push(poly.clone());
            }
        }
    }

    if !any_cut {
        return Vec::new();
    }
    if !untouched.is_empty() {
        cut_groups.push(untouched);
    }
    cut_groups
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::geom::offset::ensure_cw;
    use crate::model::geometry::Ring2D;

    fn rect(x0: f64, y0: f64, x1: f64, y1: f64) -> Polygon2D {
        Polygon2D {
            outer: vec![
                Point2D::new(x0, y0),
                Point2D::new(x1, y0),
                Point2D::new(x1, y1),
                Point2D::new(x0, y1),
            ],
            holes: Vec::new(),
            area_mm2: (x1 - x0).abs() * (y1 - y0).abs(),
        }
    }

    #[test]
    fn horizontal_and_diagonal_cuts_split_square_in_two() {
        let sq = rect(0.0, 0.0, 20.0, 20.0);

        let h_cut = knife_cut_polygons(
            std::slice::from_ref(&sq),
            Point2D::new(-5.0, 10.0),
            Point2D::new(25.0, 10.0),
        );
        assert_eq!(h_cut.len(), 2);
        for g in &h_cut {
            assert_eq!(g.len(), 1);
            assert!((g[0].area_mm2 - 200.0).abs() < 1.0);
        }

        let d_cut = knife_cut_polygons(
            &[sq],
            Point2D::new(-5.0, -5.0),
            Point2D::new(25.0, 25.0),
        );
        assert_eq!(d_cut.len(), 2);
        for g in &d_cut {
            assert!((g[0].area_mm2 - 200.0).abs() < 1.0);
        }
    }

    #[test]
    fn donut_full_cut_and_single_side_cut() {
        let donut = Polygon2D {
            outer: rect(0.0, 0.0, 30.0, 30.0).outer,
            holes: vec![Ring2D {
                points: ensure_cw(&rect(10.0, 10.0, 20.0, 20.0).outer),
            }],
            area_mm2: 800.0,
        };

        let full = knife_cut_polygons(
            std::slice::from_ref(&donut),
            Point2D::new(-5.0, 15.0),
            Point2D::new(35.0, 15.0),
        );
        assert_eq!(full.len(), 2);
        assert!(full[0][0].holes.is_empty());
        assert!(full[1][0].holes.is_empty());

        let one_side = knife_cut_polygons(
            &[donut],
            Point2D::new(-5.0, 15.0),
            Point2D::new(15.0, 15.0),
        );
        assert_eq!(one_side.len(), 1);
        assert!(one_side[0][0].holes.is_empty());
    }

    #[test]
    fn open_polyline_single_and_double_cut() {
        let line = Polygon2D {
            outer: vec![Point2D::new(0.0, 0.0), Point2D::new(20.0, 0.0)],
            holes: Vec::new(),
            area_mm2: -1.0,
        };
        let split1 = knife_cut_polygons(
            &[line],
            Point2D::new(10.0, -5.0),
            Point2D::new(10.0, 5.0),
        );
        assert_eq!(split1.len(), 2);
        assert!(split1[0][0].area_mm2 < 0.0);
        assert!(split1[1][0].area_mm2 < 0.0);
        assert!((split1[0][0].outer.last().unwrap().x - 10.0).abs() < 1e-4);
        assert!((split1[1][0].outer.first().unwrap().x - 10.0).abs() < 1e-4);

        let zigzag = Polygon2D {
            outer: vec![
                Point2D::new(0.0, 0.0),
                Point2D::new(10.0, 10.0),
                Point2D::new(20.0, 0.0),
            ],
            holes: Vec::new(),
            area_mm2: -1.0,
        };
        let split2 = knife_cut_polygons(
            &[zigzag],
            Point2D::new(-5.0, 5.0),
            Point2D::new(25.0, 5.0),
        );
        assert_eq!(split2.len(), 3);
    }

    #[test]
    fn non_intersecting_and_partial_nick_return_empty() {
        let sq = rect(0.0, 0.0, 20.0, 20.0);
        assert!(knife_cut_polygons(
            std::slice::from_ref(&sq),
            Point2D::new(30.0, 0.0),
            Point2D::new(30.0, 20.0),
        )
        .is_empty());
        assert!(knife_cut_polygons(
            &[sq],
            Point2D::new(-5.0, 10.0),
            Point2D::new(5.0, 10.0),
        )
        .is_empty());
    }
}

use crate::fill::grating::{dot, east, north};
use crate::geom::offset::{offset_polygon, repair_polygon};
use crate::model::geometry::{Point2D, Polygon2D, Ring2D};

/// Applies isotropic `expand_mm` plus directional pull compensation along
/// the Tatami stitch direction `east(angle_rad)`.
///
/// Dark outline layers skip pull expansion by default (matching `AGENTS.md`)
/// so thin linework like toes, smile, and borders never bloat or fuse.
pub fn apply_fill_compensation(
    poly: &Polygon2D,
    angle_rad: f64,
    expand_mm: f64,
    pull_comp_mm: f64,
    pull_comp_pct: f64,
    is_dark_outline: bool,
) -> Vec<Polygon2D> {
    let base_polys = if expand_mm.abs() > 1e-4 {
        offset_polygon(poly, expand_mm)
    } else {
        repair_polygon(poly)
    };

    if is_dark_outline || (pull_comp_mm.abs() <= 1e-4 && pull_comp_pct.abs() <= 1e-4) {
        return base_polys;
    }

    let e = east(angle_rad);
    let n = north(angle_rad);
    let pct_ratio = pull_comp_pct / 100.0;

    let mut out = Vec::with_capacity(base_polys.len());
    for p in base_polys {
        let mut min_e = f64::INFINITY;
        let mut max_e = f64::NEG_INFINITY;
        for &v in &p.outer {
            let ve = dot(v, e);
            if ve < min_e {
                min_e = ve;
            }
            if ve > max_e {
                max_e = ve;
            }
        }
        let span_e = (max_e - min_e).max(0.0);
        let center_e = (min_e + max_e) * 0.5;
        let extra_per_side = pull_comp_mm + 0.5 * span_e * pct_ratio;
        if extra_per_side.abs() <= 1e-4 || span_e <= 1e-3 {
            out.push(p);
            continue;
        }

        // Scale strictly along the stitch direction `east`, leaving the
        // perpendicular `north` coordinate completely unchanged so adjacent
        // stitch rows remain exact without distorting height.
        let scale_e = ((span_e + 2.0 * extra_per_side) / span_e).max(0.1);
        let transform_pt = |pt: Point2D| -> Point2D {
            let pe = dot(pt, e);
            let pn = dot(pt, n);
            let new_e = center_e + (pe - center_e) * scale_e;
            Point2D::new(e.x * new_e + n.x * pn, e.y * new_e + n.y * pn)
        };

        let outer: Vec<Point2D> = p.outer.iter().copied().map(transform_pt).collect();
        let holes: Vec<Ring2D> = p
            .holes
            .iter()
            .map(|h| Ring2D {
                points: h.points.iter().copied().map(transform_pt).collect(),
            })
            .collect();

        let stretched = Polygon2D {
            outer,
            holes,
            area_mm2: p.area_mm2 * scale_e,
        };
        out.extend(repair_polygon(&stretched));
    }

    out
}

use crate::fill::pull_comp::apply_fill_compensation;
use crate::fill::tatami::{
    sanitize_polygon_stitches, segment_inside_polygon_tol, tatami_fill_polygon,
    SMALL_DETAIL_AREA_MM2,
};
use crate::geom::offset::{offset_polygon, smooth_outline_ring};
use crate::geom::running::{even_running_stitch, split_segment_even_dist};
use crate::model::element::{StitchType, StudioObject};
use crate::model::geometry::{signed_area, Point2D, Polygon2D, Ring2D};
use crate::model::stitch_plan::StitchCommand;

fn dist(a: Point2D, b: Point2D) -> f64 {
    ((b.x - a.x).powi(2) + (b.y - a.y).powi(2)).sqrt()
}

fn ring_perimeter(ring: &[Point2D]) -> f64 {
    if ring.len() < 2 {
        return 0.0;
    }
    let mut total = 0.0;
    for i in 0..ring.len() {
        total += dist(ring[i], ring[(i + 1) % ring.len()]);
    }
    total
}

fn polygon_characteristic_width(poly: &Polygon2D) -> f64 {
    let mut perim = ring_perimeter(&poly.outer);
    for h in &poly.holes {
        perim += ring_perimeter(&h.points);
    }
    if perim < 1e-4 {
        return 0.0;
    }
    2.0 * poly.area_mm2 / perim
}

fn smooth_polygon(poly: &Polygon2D, passes: usize) -> Polygon2D {
    let s_outer = smooth_outline_ring(&poly.outer, passes);
    let orig_area = signed_area(&poly.outer).abs();
    let outer = if s_outer.len() >= 3 && signed_area(&s_outer).abs() >= 0.5 * orig_area {
        s_outer
    } else {
        poly.outer.clone()
    };
    let holes = poly
        .holes
        .iter()
        .map(|h| {
            let s_h = smooth_outline_ring(&h.points, passes);
            Ring2D {
                points: if s_h.len() >= 3 { s_h } else { h.points.clone() },
            }
        })
        .collect();
    Polygon2D {
        outer,
        holes,
        area_mm2: poly.area_mm2,
    }
}

fn rotate_ring_closest_to(ring: &[Point2D], target: Point2D) -> Vec<Point2D> {
    if ring.is_empty() {
        return Vec::new();
    }
    let best_i = (0..ring.len())
        .min_by(|&a, &b| dist(ring[a], target).total_cmp(&dist(ring[b], target)))
        .unwrap_or(0);
    let mut out = Vec::with_capacity(ring.len() + 1);
    out.extend_from_slice(&ring[best_i..]);
    out.extend_from_slice(&ring[..best_i]);
    out.push(out[0]);
    out
}

fn subdivide_polyline(closed: &[Point2D], max_len: f64) -> Vec<Point2D> {
    if closed.len() < 2 {
        return closed.to_vec();
    }
    let mut out = Vec::with_capacity(closed.len() * 2);
    out.push(closed[0]);
    for w in closed.windows(2) {
        if dist(w[0], w[1]) > max_len {
            out.extend(split_segment_even_dist(w[0], w[1], max_len));
        }
        if out.last().map(|&l| dist(l, w[1]) > 1e-4).unwrap_or(true) {
            out.push(w[1]);
        }
    }
    out
}

fn emit_ring_running_stitch(
    ring: &[Point2D],
    stitch_len_mm: f64,
    tol_mm: f64,
    start_hint: Option<Point2D>,
    enclosing_poly: &Polygon2D,
) -> Vec<StitchCommand> {
    if ring.len() < 3 {
        return Vec::new();
    }
    let closed = if let Some(hint) = start_hint {
        rotate_ring_closest_to(ring, hint)
    } else {
        let mut r = ring.to_vec();
        r.push(r[0]);
        r
    };
    let simplified = even_running_stitch(&closed, stitch_len_mm, tol_mm);
    let pts = if simplified.len() >= 2
        && simplified
            .windows(2)
            .all(|w| segment_inside_polygon_tol(w[0], w[1], enclosing_poly, 0.08))
    {
        simplified
    } else {
        subdivide_polyline(&closed, stitch_len_mm)
    };
    pts.into_iter()
        .map(|p| StitchCommand::stitch(p.x, p.y))
        .collect()
}

fn append_with_connector(
    out: &mut Vec<StitchCommand>,
    next: Vec<StitchCommand>,
    max_travel_mm: f64,
    enclosing_poly: Option<&Polygon2D>,
) {
    if next.is_empty() {
        return;
    }
    if let Some(prev) = out.last().copied() {
        let d = dist(prev.point(), next[0].point());
        if d < 0.05 {
            out.extend(next.into_iter().skip(1));
            return;
        }
        if d > 3.0 {
            out.push(StitchCommand::trim(next[0].x, next[0].y));
        } else if d > max_travel_mm {
            out.push(StitchCommand::jump(next[0].x, next[0].y));
        } else {
            let safe = match enclosing_poly {
                Some(poly) => {
                    d <= 1.0 || segment_inside_polygon_tol(prev.point(), next[0].point(), poly, 0.15)
                }
                None => d <= 0.8,
            };
            if !safe {
                out.push(StitchCommand::jump(next[0].x, next[0].y));
            }
        }
    }
    out.extend(next);
}

/// Emits a lightweight inset perimeter running stitch before Tatami fill.
pub fn generate_edge_run_underlay(
    poly: &Polygon2D,
    inset_mm: f64,
    stitch_len_mm: f64,
    tol_mm: f64,
) -> Vec<StitchCommand> {
    let inset_polys = offset_polygon(poly, -inset_mm.abs().max(0.15));
    let mut out = Vec::new();
    for ip in inset_polys {
        let mut ring = ip.outer;
        if ring.len() < 3 {
            continue;
        }
        ring.push(ring[0]);
        let pts = even_running_stitch(&ring, stitch_len_mm.max(1.0), tol_mm.max(0.05));
        let cmds: Vec<StitchCommand> = pts
            .into_iter()
            .map(|p| StitchCommand::underlay(p.x, p.y))
            .collect();
        append_with_connector(&mut out, cmds, 2.0, Some(poly));
    }
    out
}

/// Emits a coarse inset Tatami underlay oriented at `underlay_angle_rad`.
#[allow(clippy::too_many_arguments)]
pub fn generate_tatami_underlay(
    poly: &Polygon2D,
    underlay_angle_rad: f64,
    spacing_mm: f64,
    inset_mm: f64,
    max_stitch_len_mm: f64,
    running_len_mm: f64,
    running_tol_mm: f64,
) -> Vec<StitchCommand> {
    let inset_polys = offset_polygon(poly, -inset_mm.abs().max(0.2));
    let mut out = Vec::new();
    for ip in inset_polys {
        if ip.area_mm2 < 4.0 {
            continue;
        }
        let mut cmds = tatami_fill_polygon(
            &ip,
            underlay_angle_rad,
            spacing_mm.max(0.8),
            max_stitch_len_mm.max(2.5),
            running_len_mm,
            running_tol_mm,
            4,
            true,
            0,
            None,
            None,
        );
        for cmd in &mut cmds {
            if matches!(cmd.kind, crate::model::stitch_plan::StitchKind::Stitch) {
                cmd.is_underlay = true;
            }
        }
        append_with_connector(&mut out, cmds, 2.0, Some(poly));
    }
    out
}

/// Generates all stitches (underlay + top Tatami + optional perimeter) for a fill object.
pub fn generate_fill_object(
    obj: &StudioObject,
    start_hint: Option<Point2D>,
    end_hint: Option<Point2D>,
) -> Vec<StitchCommand> {
    let p = &obj.params;
    let angle_rad = p.angle_deg.to_radians();
    let mut out = Vec::new();

    for poly in &obj.polygons {
        let compensated = apply_fill_compensation(
            poly,
            angle_rad,
            p.expand_mm,
            p.pull_comp_mm,
            p.pull_comp_percent,
            obj.is_dark_outline,
        );

        for cp in compensated {
            let mut poly_cmds: Vec<StitchCommand> = Vec::new();
            let is_small = cp.area_mm2 < SMALL_DETAIL_AREA_MM2;
            let w_eff = polygon_characteristic_width(&cp);

            // Skip bulky underlay on tiny highlights/details (< 25 mm²) and narrow dark outlines.
            if !is_small && !(obj.is_dark_outline && w_eff < 2.5) {
                if p.edge_run_underlay {
                    let edge_run = generate_edge_run_underlay(
                        &cp,
                        0.4,
                        p.running_stitch_length_mm,
                        p.running_stitch_tolerance_mm,
                    );
                    append_with_connector(&mut poly_cmds, edge_run, 2.0, Some(&cp));
                }

                if p.tatami_underlay {
                    let ul_angle = (p.angle_deg + p.tatami_underlay_angle_offset_deg).to_radians();
                    let ul = generate_tatami_underlay(
                        &cp,
                        ul_angle,
                        p.tatami_underlay_spacing_mm,
                        p.tatami_underlay_inset_mm,
                        p.max_stitch_length_mm.max(3.0),
                        p.running_stitch_length_mm,
                        p.running_stitch_tolerance_mm,
                    );
                    append_with_connector(&mut poly_cmds, ul, 2.0, Some(&cp));
                }
            }

            // Full-density Tatami fill for all shapes (preserving 0.40 mm spacing,
            // <= 0.25 mm on small details, and fallback_perimeter on ultra-thin creases).
            let fill_cmds = tatami_fill_polygon(
                &cp,
                angle_rad,
                p.row_spacing_mm,
                p.max_stitch_length_mm,
                p.running_stitch_length_mm,
                p.running_stitch_tolerance_mm,
                p.staggers,
                p.underpath,
                p.gap_fill_rows,
                start_hint,
                end_hint,
            );
            append_with_connector(&mut poly_cmds, fill_cmds, 2.0, Some(&cp));

            // Add a smooth un-inset outer border for larger dark outlines (`!is_small`,
            // since `tatami_fill_polygon` already emits a crisp perimeter for small details).
            if obj.is_dark_outline && !is_small {
                let smoothed = smooth_polygon(&cp, 1);
                let run_len = p.running_stitch_length_mm.min(1.5);
                let run_tol = p.running_stitch_tolerance_mm.min(0.06);
                let hint = poly_cmds.last().map(|c| c.point()).or(start_hint);
                let outline_cmds =
                    emit_ring_running_stitch(&smoothed.outer, run_len, run_tol, hint, &cp);
                append_with_connector(&mut poly_cmds, outline_cmds, 2.0, Some(&cp));
                for h in &smoothed.holes {
                    let hint = poly_cmds.last().map(|c| c.point()).or(start_hint);
                    let h_cmds = emit_ring_running_stitch(&h.points, run_len, run_tol, hint, &cp);
                    append_with_connector(&mut poly_cmds, h_cmds, 2.0, Some(&cp));
                }
            } else if matches!(obj.stitch_type, StitchType::TatamiWithOutline) && !is_small {
                let hint = poly_cmds.last().map(|c| c.point()).or(start_hint);
                let outline_cmds = emit_ring_running_stitch(
                    &cp.outer,
                    p.running_stitch_length_mm,
                    p.running_stitch_tolerance_mm,
                    hint,
                    &cp,
                );
                append_with_connector(&mut poly_cmds, outline_cmds, 2.0, Some(&cp));
            }

            let poly_cmds = sanitize_polygon_stitches(poly_cmds, &cp, 0.18);
            append_with_connector(&mut out, poly_cmds, 2.0, None);
        }
    }

    out
}

use cavalier_contours::polyline::{BooleanOp, PlineSource, PlineSourceMut, PlineVertex, Polyline};
use serde::{Deserialize, Serialize};

use crate::geom::offset::{dedup_ring, ensure_ccw, ensure_cw, flatten_cavalier_pline};
use crate::model::geometry::{point_in_ring, signed_area, Point2D, Polygon2D, Ring2D};

const FLATTEN_ERR_MM: f64 = 0.04;
const MIN_AREA_MM2: f64 = 1e-4;
const MAX_UNION_ITERS: usize = 512;

/// Boolean set operation applied to closed polygon regions in millimeter space.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum BooleanOpKind {
    Union,
    Difference,
    Intersect,
    Exclude,
}

/// Multi-layer Pathfinder set operation preserving layer attribution.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum PathfinderOpKind {
    Divide,
    Trim,
    Merge,
    Crop,
    Outline,
}

/// Input layer for multi-layer Pathfinder operations ordered bottom-to-top.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PathfinderLayerInput {
    pub color_key: u32,
    pub polygons: Vec<Polygon2D>,
}

/// Resulting piece from a multi-layer Pathfinder operation referencing the
/// originating input layer (`source_index`).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PathfinderPiece {
    pub source_index: u32,
    pub polygons: Vec<Polygon2D>,
}

/// Internal normalized polygon: outer ring is CCW (`area > 0`) and each hole
/// is also stored CCW (`area > 0`) so `cavalier_contours` boolean operations
/// treat both uniformly as positive closed regions.
#[derive(Debug, Clone)]
struct NormPoly {
    outer: Polyline<f64>,
    holes: Vec<Polyline<f64>>,
}

fn ring_to_ccw_pline(ring: &[Point2D]) -> Option<Polyline<f64>> {
    let cleaned = dedup_ring(ring);
    if cleaned.len() < 3 {
        return None;
    }
    let ccw = ensure_ccw(&cleaned);
    if signed_area(&ccw).abs() <= MIN_AREA_MM2 {
        return None;
    }
    let mut pline = Polyline::new_closed();
    for p in ccw {
        pline.add_vertex(PlineVertex::new(p.x, p.y, 0.0));
    }
    if pline.area() < 0.0 {
        pline.invert_direction_mut();
    }
    if pline.area().abs() <= MIN_AREA_MM2 {
        None
    } else {
        Some(pline)
    }
}

fn ensure_pline_ccw(mut pl: Polyline<f64>) -> Option<Polyline<f64>> {
    if pl.vertex_count() < 3 {
        return None;
    }
    if pl.area() < 0.0 {
        pl.invert_direction_mut();
    }
    if pl.area().abs() <= MIN_AREA_MM2 {
        None
    } else {
        Some(pl)
    }
}

fn normalize_polygons(polygons: &[Polygon2D]) -> Vec<NormPoly> {
    let mut out = Vec::new();
    for poly in polygons {
        if poly.area_mm2 < 0.0 || poly.outer.len() < 3 {
            continue;
        }
        let Some(outer) = ring_to_ccw_pline(&poly.outer) else {
            continue;
        };
        let mut holes = Vec::new();
        for h in &poly.holes {
            if let Some(hp) = ring_to_ccw_pline(&h.points) {
                holes.push(hp);
            }
        }
        out.push(NormPoly { outer, holes });
    }
    out
}

fn norm_to_polygon(np: &NormPoly) -> Option<Polygon2D> {
    let outer_pts = ensure_ccw(&flatten_cavalier_pline(&np.outer, FLATTEN_ERR_MM));
    if outer_pts.len() < 3 {
        return None;
    }
    let outer_area = signed_area(&outer_pts).abs();
    if outer_area <= MIN_AREA_MM2 {
        return None;
    }

    let mut holes = Vec::new();
    let mut holes_area = 0.0;
    for h in &np.holes {
        let hole_pts = ensure_cw(&flatten_cavalier_pline(h, FLATTEN_ERR_MM));
        if hole_pts.len() < 3 {
            continue;
        }
        let ha = signed_area(&hole_pts).abs();
        if ha <= MIN_AREA_MM2 {
            continue;
        }
        holes_area += ha;
        holes.push(Ring2D { points: hole_pts });
    }

    Some(Polygon2D {
        outer: outer_pts,
        holes,
        area_mm2: (outer_area - holes_area).max(0.0),
    })
}

fn pline_bbox(pl: &Polyline<f64>) -> (f64, f64, f64, f64) {
    let mut min_x = f64::INFINITY;
    let mut min_y = f64::INFINITY;
    let mut max_x = f64::NEG_INFINITY;
    let mut max_y = f64::NEG_INFINITY;
    for i in 0..pl.vertex_count() {
        let v = pl.at(i);
        if v.x < min_x {
            min_x = v.x;
        }
        if v.y < min_y {
            min_y = v.y;
        }
        if v.x > max_x {
            max_x = v.x;
        }
        if v.y > max_y {
            max_y = v.y;
        }
    }
    (min_x, min_y, max_x, max_y)
}

fn bbox_overlaps(a: (f64, f64, f64, f64), b: (f64, f64, f64, f64)) -> bool {
    const EPS: f64 = 1e-4;
    !(a.2 < b.0 - EPS || b.2 < a.0 - EPS || a.3 < b.1 - EPS || b.3 < a.1 - EPS)
}

fn pline_sample_point(pl: &Polyline<f64>) -> Option<Point2D> {
    let ring = flatten_cavalier_pline(pl, FLATTEN_ERR_MM);
    if ring.len() < 3 {
        return None;
    }
    // Use an average vertex or interior centroid fallback? For hole assignment,
    // any vertex on a strictly interior hole ring lies strictly inside the outer
    // ring; try vertex 0 first, else centroid.
    let v0 = ring[0];
    if v0.x.is_finite() && v0.y.is_finite() {
        Some(v0)
    } else {
        None
    }
}

fn hole_inside_outer(hole: &Polyline<f64>, outer: &Polyline<f64>) -> bool {
    if hole.area().abs() >= outer.area().abs() - MIN_AREA_MM2 {
        return false;
    }
    let outer_ring = flatten_cavalier_pline(outer, FLATTEN_ERR_MM);
    if outer_ring.len() < 3 {
        return false;
    }
    // Check that the hole is contained within outer using boolean difference
    // when bounding boxes overlap, falling back to point-in-ring test.
    if !bbox_overlaps(pline_bbox(hole), pline_bbox(outer)) {
        return false;
    }
    let diff = hole.boolean(outer, BooleanOp::Not);
    if !diff.pos_plines.is_empty() {
        return false;
    }
    if let Some(sample) = pline_sample_point(hole) {
        return point_in_ring(sample, &outer_ring);
    }
    true
}

fn merge_ccw_plines(input: Vec<Polyline<f64>>) -> Vec<Polyline<f64>> {
    let mut work: Vec<Polyline<f64>> = input.into_iter().filter_map(ensure_pline_ccw).collect();
    if work.len() <= 1 {
        return work;
    }

    let mut iters = 0usize;
    let mut merged_any = true;
    while merged_any && work.len() > 1 && iters < MAX_UNION_ITERS {
        merged_any = false;
        iters += 1;
        'outer: for i in 0..work.len() {
            for j in (i + 1)..work.len() {
                if !bbox_overlaps(pline_bbox(&work[i]), pline_bbox(&work[j])) {
                    continue;
                }
                let res = work[i].boolean(&work[j], BooleanOp::Or);
                if res.pos_plines.len() == 1 && res.neg_plines.is_empty() {
                    if let Some(u) = ensure_pline_ccw(res.pos_plines[0].pline.clone()) {
                        work.remove(j);
                        work[i] = u;
                        merged_any = true;
                        break 'outer;
                    }
                }
            }
        }
    }
    work
}

/// Subtracts a set of CCW cutter regions from a set of CCW solid regions and
/// reassigns resulting holes back to their enclosing solid piece.
fn subtract_cutters_from_ccw_solids(
    solids: Vec<Polyline<f64>>,
    cutters: Vec<Polyline<f64>>,
) -> Vec<NormPoly> {
    let mut current_solids: Vec<Polyline<f64>> =
        solids.into_iter().filter_map(ensure_pline_ccw).collect();
    if current_solids.is_empty() {
        return Vec::new();
    }

    let merged_cutters = merge_ccw_plines(cutters);
    if merged_cutters.is_empty() {
        return current_solids
            .into_iter()
            .map(|outer| NormPoly {
                outer,
                holes: Vec::new(),
            })
            .collect();
    }

    let mut collected_holes: Vec<Polyline<f64>> = Vec::new();

    for cutter in merged_cutters {
        let cutter_bb = pline_bbox(&cutter);
        let mut next_solids: Vec<Polyline<f64>> = Vec::new();
        for solid in current_solids {
            if !bbox_overlaps(pline_bbox(&solid), cutter_bb) {
                next_solids.push(solid);
                continue;
            }
            let res = solid.boolean(&cutter, BooleanOp::Not);
            for p in res.pos_plines {
                if let Some(pl) = ensure_pline_ccw(p.pline) {
                    next_solids.push(pl);
                }
            }
            for h in res.neg_plines {
                if let Some(pl) = ensure_pline_ccw(h.pline) {
                    collected_holes.push(pl);
                }
            }
        }
        current_solids = next_solids;
        if current_solids.is_empty() {
            return Vec::new();
        }
    }

    // Merge overlapping holes so multi-cutter intersections stay clean.
    let merged_holes = merge_ccw_plines(collected_holes);

    let mut out: Vec<NormPoly> = current_solids
        .into_iter()
        .map(|outer| NormPoly {
            outer,
            holes: Vec::new(),
        })
        .collect();

    // Assign each hole to the smallest enclosing solid piece.
    for hole in merged_holes {
        let mut best_idx: Option<usize> = None;
        let mut best_area = f64::INFINITY;
        let hole_ring = flatten_cavalier_pline(&hole, FLATTEN_ERR_MM);
        if hole_ring.len() < 3 {
            continue;
        }
        let sample = hole_ring[0];
        let hole_area = hole.area().abs();
        let hole_bb = pline_bbox(&hole);

        for (i, np) in out.iter().enumerate() {
            let s_area = np.outer.area().abs();
            if s_area <= hole_area + MIN_AREA_MM2 || s_area >= best_area {
                continue;
            }
            if !bbox_overlaps(pline_bbox(&np.outer), hole_bb) {
                continue;
            }
            let outer_ring = flatten_cavalier_pline(&np.outer, FLATTEN_ERR_MM);
            if point_in_ring(sample, &outer_ring) {
                best_area = s_area;
                best_idx = Some(i);
            }
        }

        if let Some(idx) = best_idx {
            out[idx].holes.push(hole);
        }
    }

    out
}

fn intersect_ccw_sets(a: &[Polyline<f64>], b: &[Polyline<f64>]) -> Vec<Polyline<f64>> {
    let mut out = Vec::new();
    for pa in a {
        let bb_a = pline_bbox(pa);
        for pb in b {
            if !bbox_overlaps(bb_a, pline_bbox(pb)) {
                continue;
            }
            let res = pa.boolean(pb, BooleanOp::And);
            for p in res.pos_plines {
                if let Some(pl) = ensure_pline_ccw(p.pline) {
                    out.push(pl);
                }
            }
        }
    }
    out
}

fn subtract_ccw_sets(a: &[Polyline<f64>], b: &[Polyline<f64>]) -> Vec<Polyline<f64>> {
    let mut current: Vec<Polyline<f64>> = a.iter().cloned().filter_map(ensure_pline_ccw).collect();
    for pb in b {
        let bb_b = pline_bbox(pb);
        let mut next = Vec::new();
        for pa in current {
            if !bbox_overlaps(pline_bbox(&pa), bb_b) {
                next.push(pa);
                continue;
            }
            let res = pa.boolean(pb, BooleanOp::Not);
            for p in res.pos_plines {
                if let Some(pl) = ensure_pline_ccw(p.pline) {
                    next.push(pl);
                }
            }
        }
        current = next;
        if current.is_empty() {
            break;
        }
    }
    current
}

fn intersect_norm(a: &NormPoly, b: &NormPoly) -> Vec<NormPoly> {
    if !bbox_overlaps(pline_bbox(&a.outer), pline_bbox(&b.outer)) {
        return Vec::new();
    }
    let res = a.outer.boolean(&b.outer, BooleanOp::And);
    let solids: Vec<Polyline<f64>> = res
        .pos_plines
        .into_iter()
        .filter_map(|p| ensure_pline_ccw(p.pline))
        .collect();
    if solids.is_empty() {
        return Vec::new();
    }

    let mut cutters: Vec<Polyline<f64>> = Vec::new();
    for n in res.neg_plines {
        if let Some(pl) = ensure_pline_ccw(n.pline) {
            cutters.push(pl);
        }
    }
    cutters.extend(a.holes.iter().cloned());
    cutters.extend(b.holes.iter().cloned());

    subtract_cutters_from_ccw_solids(solids, cutters)
}

fn subtract_norm(a: &NormPoly, b: &NormPoly) -> Vec<NormPoly> {
    if !bbox_overlaps(pline_bbox(&a.outer), pline_bbox(&b.outer)) {
        return vec![a.clone()];
    }

    let mut cutters = vec![b.outer.clone()];
    cutters.extend(a.holes.iter().cloned());
    let mut parts = subtract_cutters_from_ccw_solids(vec![a.outer.clone()], cutters);

    // Preserve any islands of `a` that lie inside holes of `b`.
    if !b.holes.is_empty() {
        let mut islands: Vec<NormPoly> = Vec::new();
        for hb in &b.holes {
            let hb_norm = NormPoly {
                outer: hb.clone(),
                holes: Vec::new(),
            };
            islands.extend(intersect_norm(a, &hb_norm));
        }
        if !islands.is_empty() {
            parts = union_norm_sets(parts, islands);
        }
    }

    parts
}

fn try_union_two_norm(a: &NormPoly, b: &NormPoly) -> Option<Vec<NormPoly>> {
    if !bbox_overlaps(pline_bbox(&a.outer), pline_bbox(&b.outer)) {
        return None;
    }

    // Disjoint if outer rings don't overlap (unless merely touching? check area).
    let overlap = a.outer.boolean(&b.outer, BooleanOp::And);
    let has_overlap_area = overlap
        .pos_plines
        .iter()
        .any(|p| p.pline.area().abs() > MIN_AREA_MM2);

    // Check if b is strictly inside one of a's holes (or vice versa).
    if has_overlap_area {
        for ha in &a.holes {
            if hole_inside_outer(&b.outer, ha) {
                return None;
            }
        }
        for hb in &b.holes {
            if hole_inside_outer(&a.outer, hb) {
                return None;
            }
        }
    } else {
        // Also allow merging if they share a boundary edge (Or yields 1 solid).
        let u_probe = a.outer.boolean(&b.outer, BooleanOp::Or);
        if u_probe.pos_plines.len() != 1 {
            return None;
        }
    }

    let u = a.outer.boolean(&b.outer, BooleanOp::Or);
    let solids: Vec<Polyline<f64>> = u
        .pos_plines
        .into_iter()
        .filter_map(|p| ensure_pline_ccw(p.pline))
        .collect();
    if solids.is_empty() {
        return None;
    }

    let mut cutters: Vec<Polyline<f64>> = Vec::new();
    for n in u.neg_plines {
        if let Some(pl) = ensure_pline_ccw(n.pline) {
            cutters.push(pl);
        }
    }

    // Remaining holes:
    //   (a.holes \ b.outer) ∪ (b.holes \ a.outer) ∪ (a.holes ∩ b.holes)
    if !a.holes.is_empty() {
        cutters.extend(subtract_ccw_sets(&a.holes, std::slice::from_ref(&b.outer)));
    }
    if !b.holes.is_empty() {
        cutters.extend(subtract_ccw_sets(&b.holes, std::slice::from_ref(&a.outer)));
    }
    if !a.holes.is_empty() && !b.holes.is_empty() {
        cutters.extend(intersect_ccw_sets(&a.holes, &b.holes));
    }

    Some(subtract_cutters_from_ccw_solids(solids, cutters))
}

fn union_norm_sets(set_a: Vec<NormPoly>, set_b: Vec<NormPoly>) -> Vec<NormPoly> {
    let mut work: Vec<NormPoly> = Vec::with_capacity(set_a.len() + set_b.len());
    work.extend(set_a);
    work.extend(set_b);

    let mut iters = 0usize;
    let mut merged = true;
    while merged && work.len() > 1 && iters < MAX_UNION_ITERS {
        merged = false;
        iters += 1;
        'outer: for i in 0..work.len() {
            for j in (i + 1)..work.len() {
                if let Some(res) = try_union_two_norm(&work[i], &work[j]) {
                    // Only commit the merge when it genuinely simplifies or changes
                    // the pair (avoids infinite loops on two touching-at-a-point rings
                    // that produce 2 identical components).
                    if res.len() == 1
                        || res.len() < 2
                        || res.iter().any(|r| !r.holes.is_empty())
                        || (work[i].outer.area() - res[0].outer.area()).abs() > MIN_AREA_MM2
                    {
                        work.remove(j);
                        work.remove(i);
                        work.extend(res);
                        merged = true;
                        break 'outer;
                    }
                }
            }
        }
    }

    work
}

/// Applies a 2D boolean operation (`Union`, `Difference`, or `Intersect`) to
/// two closed polygon sets using `cavalier_contours`.
///
/// Open polygons (`area_mm2 < 0.0` or `< 3` vertices) are skipped.
pub fn boolean_polygon_sets(
    subject: &[Polygon2D],
    clip: &[Polygon2D],
    op: BooleanOpKind,
) -> Vec<Polygon2D> {
    let a = normalize_polygons(subject);
    let b = normalize_polygons(clip);

    let result_norm: Vec<NormPoly> = match op {
        BooleanOpKind::Union => {
            if a.is_empty() {
                b
            } else if b.is_empty() {
                a
            } else {
                union_norm_sets(a, b)
            }
        }
        BooleanOpKind::Difference => {
            if a.is_empty() || b.is_empty() {
                a
            } else {
                let mut current = a;
                for cb in &b {
                    let mut next = Vec::new();
                    for ca in &current {
                        next.extend(subtract_norm(ca, cb));
                    }
                    current = next;
                    if current.is_empty() {
                        break;
                    }
                }
                current
            }
        }
        BooleanOpKind::Intersect => {
            if a.is_empty() || b.is_empty() {
                Vec::new()
            } else {
                let mut out = Vec::new();
                for ca in &a {
                    for cb in &b {
                        out.extend(intersect_norm(ca, cb));
                    }
                }
                union_norm_sets(out, Vec::new())
            }
        }
        BooleanOpKind::Exclude => {
            if a.is_empty() {
                b
            } else if b.is_empty() {
                a
            } else {
                let mut a_minus_b = a.clone();
                for cb in &b {
                    let mut next = Vec::new();
                    for ca in &a_minus_b {
                        next.extend(subtract_norm(ca, cb));
                    }
                    a_minus_b = next;
                    if a_minus_b.is_empty() {
                        break;
                    }
                }
                let mut b_minus_a = b;
                for ca in &a {
                    let mut next = Vec::new();
                    for cb in &b_minus_a {
                        next.extend(subtract_norm(cb, ca));
                    }
                    b_minus_a = next;
                    if b_minus_a.is_empty() {
                        break;
                    }
                }
                let mut out = Vec::with_capacity(a_minus_b.len() + b_minus_a.len());
                out.extend(a_minus_b);
                out.extend(b_minus_a);
                out
            }
        }
    };

    result_norm
        .iter()
        .filter_map(norm_to_polygon)
        .collect()
}

fn subtract_norm_list(subject: &[NormPoly], clip: &[NormPoly]) -> Vec<NormPoly> {
    if subject.is_empty() || clip.is_empty() {
        return subject.to_vec();
    }
    let mut current = subject.to_vec();
    for cb in clip {
        let mut next = Vec::new();
        for ca in &current {
            next.extend(subtract_norm(ca, cb));
        }
        current = next;
        if current.is_empty() {
            break;
        }
    }
    current
}

fn intersect_norm_list(a: &[NormPoly], b: &[NormPoly]) -> Vec<NormPoly> {
    if a.is_empty() || b.is_empty() {
        return Vec::new();
    }
    let mut out = Vec::new();
    for ca in a {
        for cb in b {
            out.extend(intersect_norm(ca, cb));
        }
    }
    out
}

/// Applies a multi-layer Pathfinder operation (`Divide`, `Trim`, or `Merge`)
/// across closed-polygon layers ordered bottom-to-top.
pub fn pathfinder_polygon_layers(
    layers: &[PathfinderLayerInput],
    op: PathfinderOpKind,
) -> Vec<PathfinderPiece> {
    if layers.is_empty() {
        return Vec::new();
    }

    match op {
        PathfinderOpKind::Divide => {
            // Partition accumulated regions bottom-to-top so every overlapping
            // intersection is sliced out and tagged with the topmost owner.
            let mut regions: Vec<(usize, NormPoly)> = Vec::new();
            for (idx, layer) in layers.iter().enumerate() {
                let incoming = normalize_polygons(&layer.polygons);
                if incoming.is_empty() {
                    continue;
                }
                let mut next_regions: Vec<(usize, NormPoly)> = Vec::new();
                for (owner, existing) in regions {
                    let rem = subtract_norm_list(std::slice::from_ref(&existing), &incoming);
                    for r in rem {
                        next_regions.push((owner, r));
                    }
                    let inter = intersect_norm_list(std::slice::from_ref(&existing), &incoming);
                    for it in inter {
                        next_regions.push((idx, it));
                    }
                }
                let prev_all: Vec<NormPoly> = next_regions.iter().map(|(_, p)| p.clone()).collect();
                let added_rem = subtract_norm_list(&incoming, &prev_all);
                for a in added_rem {
                    next_regions.push((idx, a));
                }
                regions = next_regions;
            }
            regions
                .into_iter()
                .filter_map(|(owner, np)| {
                    norm_to_polygon(&np).map(|p| PathfinderPiece {
                        source_index: owner as u32,
                        polygons: vec![p],
                    })
                })
                .collect()
        }
        PathfinderOpKind::Trim | PathfinderOpKind::Merge => {
            // Walk top-to-bottom subtracting upper occluders from lower layers.
            let mut occluders: Vec<NormPoly> = Vec::new();
            let mut trimmed_by_idx: Vec<(usize, u32, Vec<NormPoly>)> = Vec::new();
            for (idx, layer) in layers.iter().enumerate().rev() {
                let norm = normalize_polygons(&layer.polygons);
                if norm.is_empty() {
                    continue;
                }
                let kept = if occluders.is_empty() {
                    norm.clone()
                } else {
                    subtract_norm_list(&norm, &occluders)
                };
                if !kept.is_empty() {
                    trimmed_by_idx.push((idx, layer.color_key, kept));
                }
                occluders.extend(norm);
            }
            trimmed_by_idx.reverse();

            if op == PathfinderOpKind::Trim {
                return trimmed_by_idx
                    .into_iter()
                    .filter_map(|(idx, _color, polys)| {
                        let out: Vec<Polygon2D> =
                            polys.iter().filter_map(norm_to_polygon).collect();
                        if out.is_empty() {
                            None
                        } else {
                            Some(PathfinderPiece {
                                source_index: idx as u32,
                                polygons: out,
                            })
                        }
                    })
                    .collect();
            }

            // Merge: union trimmed polygons that share the same color_key.
            let mut grouped: Vec<(u32, usize, Vec<NormPoly>)> = Vec::new();
            for (idx, color_key, polys) in trimmed_by_idx {
                if let Some(slot) = grouped.iter_mut().find(|(ck, _, _)| *ck == color_key) {
                    let prev = std::mem::take(&mut slot.2);
                    slot.2 = union_norm_sets(prev, polys);
                    slot.1 = idx;
                } else {
                    grouped.push((color_key, idx, union_norm_sets(polys, Vec::new())));
                }
            }
            grouped
                .into_iter()
                .filter_map(|(_ck, idx, polys)| {
                    let out: Vec<Polygon2D> =
                        polys.iter().filter_map(norm_to_polygon).collect();
                    if out.is_empty() {
                        None
                    } else {
                        Some(PathfinderPiece {
                            source_index: idx as u32,
                            polygons: out,
                        })
                    }
                })
                .collect()
        }
        PathfinderOpKind::Crop => {
            if layers.len() < 2 {
                return Vec::new();
            }
            let mask_polys = normalize_polygons(&layers.last().unwrap().polygons);
            if mask_polys.is_empty() {
                return Vec::new();
            }
            let mut out = Vec::new();
            for (idx, layer) in layers[..layers.len() - 1].iter().enumerate() {
                let subj = normalize_polygons(&layer.polygons);
                if subj.is_empty() {
                    continue;
                }
                let clipped = intersect_norm_list(&subj, &mask_polys);
                let polys: Vec<Polygon2D> =
                    clipped.iter().filter_map(norm_to_polygon).collect();
                if !polys.is_empty() {
                    out.push(PathfinderPiece {
                        source_index: idx as u32,
                        polygons: polys,
                    });
                }
            }
            out
        }
        PathfinderOpKind::Outline => {
            let mut out = Vec::new();
            for (idx, layer) in layers.iter().enumerate() {
                let mut open_rings: Vec<Polygon2D> = Vec::new();
                for poly in &layer.polygons {
                    if poly.outer.len() >= 2 {
                        let mut ring = poly.outer.clone();
                        if poly.area_mm2 >= 0.0 && poly.outer.len() >= 3 {
                            ring.push(poly.outer[0]);
                        }
                        open_rings.push(Polygon2D {
                            outer: ring,
                            holes: Vec::new(),
                            area_mm2: -1.0,
                        });
                    }
                    for h in &poly.holes {
                        if h.points.len() >= 3 {
                            let mut ring = h.points.clone();
                            ring.push(h.points[0]);
                            open_rings.push(Polygon2D {
                                outer: ring,
                                holes: Vec::new(),
                                area_mm2: -1.0,
                            });
                        }
                    }
                }
                if !open_rings.is_empty() {
                    out.push(PathfinderPiece {
                        source_index: idx as u32,
                        polygons: open_rings,
                    });
                }
            }
            out
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn rect(x0: f64, y0: f64, x1: f64, y1: f64) -> Polygon2D {
        let outer = vec![
            Point2D::new(x0, y0),
            Point2D::new(x1, y0),
            Point2D::new(x1, y1),
            Point2D::new(x0, y1),
        ];
        Polygon2D {
            area_mm2: (x1 - x0).abs() * (y1 - y0).abs(),
            outer,
            holes: Vec::new(),
        }
    }

    fn total_area(polys: &[Polygon2D]) -> f64 {
        polys.iter().map(|p| p.area_mm2).sum()
    }

    #[test]
    fn union_overlapping_rects() {
        let a = vec![rect(0.0, 0.0, 10.0, 10.0)];
        let b = vec![rect(5.0, 0.0, 15.0, 10.0)];
        let res = boolean_polygon_sets(&a, &b, BooleanOpKind::Union);
        assert_eq!(res.len(), 1);
        assert!((total_area(&res) - 150.0).abs() < 1e-2);
    }

    #[test]
    fn subtract_punches_hole() {
        let a = vec![rect(0.0, 0.0, 20.0, 20.0)];
        let b = vec![rect(5.0, 5.0, 15.0, 15.0)];
        let res = boolean_polygon_sets(&a, &b, BooleanOpKind::Difference);
        assert_eq!(res.len(), 1);
        assert_eq!(res[0].holes.len(), 1);
        assert!((total_area(&res) - 300.0).abs() < 1e-2);
    }

    #[test]
    fn subtract_cuts_corner() {
        let a = vec![rect(0.0, 0.0, 10.0, 10.0)];
        let b = vec![rect(5.0, 5.0, 15.0, 15.0)];
        let res = boolean_polygon_sets(&a, &b, BooleanOpKind::Difference);
        assert_eq!(res.len(), 1);
        assert!(res[0].holes.is_empty());
        assert!((total_area(&res) - 75.0).abs() < 1e-2);
    }

    #[test]
    fn subtract_donut_preserves_center_island() {
        let a = vec![rect(0.0, 0.0, 30.0, 30.0)];
        let donut = Polygon2D {
            outer: rect(5.0, 5.0, 25.0, 25.0).outer,
            holes: vec![Ring2D {
                points: ensure_cw(&rect(10.0, 10.0, 20.0, 20.0).outer),
            }],
            area_mm2: 300.0,
        };
        let res = boolean_polygon_sets(&a, &[donut], BooleanOpKind::Difference);
        assert!((total_area(&res) - 600.0).abs() < 1e-1);
        assert_eq!(res.len(), 2);
    }

    #[test]
    fn intersect_overlapping_rects() {
        let a = vec![rect(0.0, 0.0, 10.0, 10.0)];
        let b = vec![rect(5.0, 2.0, 15.0, 8.0)];
        let res = boolean_polygon_sets(&a, &b, BooleanOpKind::Intersect);
        assert_eq!(res.len(), 1);
        assert!((total_area(&res) - 30.0).abs() < 1e-2);
    }

    #[test]
    fn intersect_disjoint_returns_empty() {
        let a = vec![rect(0.0, 0.0, 10.0, 10.0)];
        let b = vec![rect(20.0, 20.0, 30.0, 30.0)];
        let res = boolean_polygon_sets(&a, &b, BooleanOpKind::Intersect);
        assert!(res.is_empty());
    }

    #[test]
    fn multi_polygon_union_and_existing_holes() {
        let a = vec![
            Polygon2D {
                outer: rect(0.0, 0.0, 20.0, 20.0).outer,
                holes: vec![Ring2D {
                    points: ensure_cw(&rect(4.0, 4.0, 8.0, 8.0).outer),
                }],
                area_mm2: 384.0,
            },
            rect(30.0, 0.0, 40.0, 10.0),
        ];
        let b = vec![rect(15.0, 0.0, 35.0, 10.0)];
        let res = boolean_polygon_sets(&a, &b, BooleanOpKind::Union);
        assert_eq!(res.len(), 1);
        assert_eq!(res[0].holes.len(), 1);
        // 400 - 16 + 100 + 100 (overlap: 15..20 -> 50, 30..35 -> 50) = 584
        assert!((total_area(&res) - 584.0).abs() < 1e-1);
    }

    #[test]
    fn exclude_overlapping_and_concentric_rects() {
        let a = vec![rect(0.0, 0.0, 10.0, 10.0)];
        let b = vec![rect(5.0, 0.0, 15.0, 10.0)];
        let res = boolean_polygon_sets(&a, &b, BooleanOpKind::Exclude);
        assert_eq!(res.len(), 2);
        assert!((total_area(&res) - 100.0).abs() < 1e-1);

        let outer = vec![rect(0.0, 0.0, 20.0, 20.0)];
        let inner = vec![rect(5.0, 5.0, 15.0, 15.0)];
        let donut = boolean_polygon_sets(&outer, &inner, BooleanOpKind::Exclude);
        assert_eq!(donut.len(), 1);
        assert_eq!(donut[0].holes.len(), 1);
        assert!((total_area(&donut) - 300.0).abs() < 1e-1);
    }

    #[test]
    fn pathfinder_divide_splits_overlapping_rects_preserving_area() {
        let layers = vec![
            PathfinderLayerInput {
                color_key: 1,
                polygons: vec![rect(0.0, 0.0, 10.0, 10.0)],
            },
            PathfinderLayerInput {
                color_key: 2,
                polygons: vec![rect(5.0, 0.0, 15.0, 10.0)],
            },
        ];
        let pieces = pathfinder_polygon_layers(&layers, PathfinderOpKind::Divide);
        assert_eq!(pieces.len(), 3);
        let sum_area: f64 = pieces.iter().map(|p| total_area(&p.polygons)).sum();
        assert!((sum_area - 150.0).abs() < 1e-1);
    }

    #[test]
    fn pathfinder_trim_removes_hidden_overlap() {
        let layers = vec![
            PathfinderLayerInput {
                color_key: 1,
                polygons: vec![rect(0.0, 0.0, 10.0, 10.0)],
            },
            PathfinderLayerInput {
                color_key: 2,
                polygons: vec![rect(5.0, 0.0, 15.0, 10.0)],
            },
        ];
        let pieces = pathfinder_polygon_layers(&layers, PathfinderOpKind::Trim);
        assert_eq!(pieces.len(), 2);
        assert_eq!(pieces[0].source_index, 0);
        assert!((total_area(&pieces[0].polygons) - 50.0).abs() < 1e-1);
        assert_eq!(pieces[1].source_index, 1);
        assert!((total_area(&pieces[1].polygons) - 100.0).abs() < 1e-1);
    }

    #[test]
    fn pathfinder_merge_unions_same_color_and_trims_different() {
        let layers = vec![
            PathfinderLayerInput {
                color_key: 10,
                polygons: vec![rect(0.0, 0.0, 10.0, 10.0)],
            },
            PathfinderLayerInput {
                color_key: 10,
                polygons: vec![rect(5.0, 0.0, 15.0, 10.0)],
            },
            PathfinderLayerInput {
                color_key: 20,
                polygons: vec![rect(10.0, 0.0, 20.0, 10.0)],
            },
        ];
        let pieces = pathfinder_polygon_layers(&layers, PathfinderOpKind::Merge);
        assert_eq!(pieces.len(), 2);
        let a_total: f64 = total_area(&pieces[0].polygons);
        let b_total: f64 = total_area(&pieces[1].polygons);
        assert!((a_total - 100.0).abs() < 1e-1);
        assert!((b_total - 100.0).abs() < 1e-1);
    }

    #[test]
    fn pathfinder_crop_intersects_lower_layers_with_top_mask() {
        let layers = vec![
            PathfinderLayerInput {
                color_key: 1,
                polygons: vec![rect(0.0, 0.0, 20.0, 10.0)],
            },
            PathfinderLayerInput {
                color_key: 2,
                polygons: vec![rect(10.0, 0.0, 30.0, 10.0)],
            },
        ];
        let pieces = pathfinder_polygon_layers(&layers, PathfinderOpKind::Crop);
        assert_eq!(pieces.len(), 1);
        assert_eq!(pieces[0].source_index, 0);
        assert!((total_area(&pieces[0].polygons) - 100.0).abs() < 1e-1);
    }

    #[test]
    fn pathfinder_outline_emits_open_stroke_polylines() {
        let layers = vec![PathfinderLayerInput {
            color_key: 1,
            polygons: vec![rect(0.0, 0.0, 10.0, 10.0)],
        }];
        let pieces = pathfinder_polygon_layers(&layers, PathfinderOpKind::Outline);
        assert_eq!(pieces.len(), 1);
        assert_eq!(pieces[0].polygons.len(), 1);
        assert!(pieces[0].polygons[0].area_mm2 < 0.0);
        assert_eq!(pieces[0].polygons[0].outer.len(), 5);
    }
}

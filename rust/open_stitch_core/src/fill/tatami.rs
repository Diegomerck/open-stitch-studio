use std::collections::{HashMap, HashSet};
use std::f64::consts::PI;

use petgraph::algo::dijkstra;
use petgraph::graph::{NodeIndex, UnGraph};
use petgraph::visit::EdgeRef;
use rstar::primitives::{GeomWithData, Line as RLine};
use rstar::{AABB, RTree};

use crate::fill::grating::{dist, intersect_polygon_with_grating, stitch_row};
use crate::geom::running::{even_running_stitch, split_segment_even_dist};
use crate::model::geometry::{point_in_polygon, Point2D, Polygon2D};
use crate::model::stitch_plan::{StitchCommand, StitchKind};

/// Small-detail threshold below which Tatami spacing tightens to `<= 0.25 mm`
/// and a crisp perimeter running stitch is emitted.
pub const SMALL_DETAIL_AREA_MM2: f64 = 25.0;

#[derive(Debug, Clone)]
struct OutlineRing {
    points: Vec<Point2D>,
    cum_len: Vec<f64>,
    total_len: f64,
}

impl OutlineRing {
    fn from_ring(ring: &[Point2D]) -> Option<Self> {
        if ring.len() < 3 {
            return None;
        }
        let mut cum_len = Vec::with_capacity(ring.len() + 1);
        cum_len.push(0.0);
        let mut total = 0.0;
        for i in 0..ring.len() {
            total += dist(ring[i], ring[(i + 1) % ring.len()]);
            cum_len.push(total);
        }
        if total < 1e-4 {
            return None;
        }
        Some(Self {
            points: ring.to_vec(),
            cum_len,
            total_len: total,
        })
    }

    /// Projects `p` onto the closed ring, returning `(distance_along_ring, dist_to_ring)`.
    fn project(&self, p: Point2D) -> (f64, f64) {
        let mut best_d2 = f64::INFINITY;
        let mut best_s = 0.0;
        let n = self.points.len();

        for i in 0..n {
            let a = self.points[i];
            let b = self.points[(i + 1) % n];
            let dx = b.x - a.x;
            let dy = b.y - a.y;
            let seg_len_sq = dx * dx + dy * dy;
            if seg_len_sq < 1e-12 {
                continue;
            }
            let t = (((p.x - a.x) * dx + (p.y - a.y) * dy) / seg_len_sq).clamp(0.0, 1.0);
            let qx = a.x + t * dx;
            let qy = a.y + t * dy;
            let d2 = (p.x - qx).powi(2) + (p.y - qy).powi(2);
            if d2 < best_d2 {
                best_d2 = d2;
                best_s = self.cum_len[i] + t * seg_len_sq.sqrt();
            }
        }
        (best_s, best_d2.sqrt())
    }

    fn point_at(&self, s: f64) -> Point2D {
        let s_wrap = s.rem_euclid(self.total_len);
        let n = self.points.len();
        for i in 0..n {
            let s0 = self.cum_len[i];
            let s1 = self.cum_len[i + 1];
            if s_wrap <= s1 + 1e-9 || i + 1 == n {
                let seg = s1 - s0;
                if seg < 1e-9 {
                    return self.points[i];
                }
                let t = ((s_wrap - s0) / seg).clamp(0.0, 1.0);
                let a = self.points[i];
                let b = self.points[(i + 1) % n];
                return Point2D::new(a.x + t * (b.x - a.x), a.y + t * (b.y - a.y));
            }
        }
        self.points[0]
    }

    /// Walks along the **shorter** arc between perimeter distances `s1` and `s2`,
    /// collecting all intermediate ring vertices so travel hugs concave curves.
    fn extract_subpath(&self, s1: f64, s2: f64) -> Vec<Point2D> {
        let total = self.total_len;
        let a = s1.rem_euclid(total);
        let b = s2.rem_euclid(total);
        let fwd_len = (b - a).rem_euclid(total);
        let bwd_len = (a - b).rem_euclid(total);

        let p_start = self.point_at(a);
        let p_end = self.point_at(b);
        let mut out = vec![p_start];
        let n = self.points.len();

        if fwd_len <= bwd_len {
            let mut inner: Vec<(f64, Point2D)> = Vec::new();
            for i in 0..n {
                let si = self.cum_len[i];
                let offset = (si - a).rem_euclid(total);
                if offset > 1e-4 && offset < fwd_len - 1e-4 {
                    inner.push((offset, self.points[i]));
                }
            }
            inner.sort_by(|x, y| x.0.total_cmp(&y.0));
            for (_, p) in inner {
                if out.last().map(|&l| dist(l, p) > 1e-4).unwrap_or(true) {
                    out.push(p);
                }
            }
        } else {
            let mut inner: Vec<(f64, Point2D)> = Vec::new();
            for i in 0..n {
                let si = self.cum_len[i];
                let offset = (a - si).rem_euclid(total);
                if offset > 1e-4 && offset < bwd_len - 1e-4 {
                    inner.push((offset, self.points[i]));
                }
            }
            inner.sort_by(|x, y| x.0.total_cmp(&y.0));
            for (_, p) in inner {
                if out.last().map(|&l| dist(l, p) > 1e-4).unwrap_or(true) {
                    out.push(p);
                }
            }
        }

        if out.last().map(|&l| dist(l, p_end) > 1e-4).unwrap_or(true) {
            out.push(p_end);
        }
        out
    }
}

fn dist_to_ring(p: Point2D, ring: &[Point2D]) -> f64 {
    let n = ring.len();
    if n == 0 {
        return f64::INFINITY;
    }
    let mut best_d2 = f64::INFINITY;
    for i in 0..n {
        let a = ring[i];
        let b = ring[(i + 1) % n];
        let dx = b.x - a.x;
        let dy = b.y - a.y;
        let len_sq = dx * dx + dy * dy;
        let d2 = if len_sq < 1e-12 {
            (p.x - a.x).powi(2) + (p.y - a.y).powi(2)
        } else {
            let t = (((p.x - a.x) * dx + (p.y - a.y) * dy) / len_sq).clamp(0.0, 1.0);
            (p.x - (a.x + t * dx)).powi(2) + (p.y - (a.y + t * dy)).powi(2)
        };
        if d2 < best_d2 {
            best_d2 = d2;
        }
    }
    best_d2.sqrt()
}

fn dist_to_polygon_boundary(p: Point2D, poly: &Polygon2D) -> f64 {
    let mut d = dist_to_ring(p, &poly.outer);
    for hole in &poly.holes {
        d = d.min(dist_to_ring(p, &hole.points));
    }
    d
}

/// Returns `true` when the straight segment `(a, b)` stays strictly inside or on
/// the boundary of `poly` (within `boundary_tol`) without crossing any outer or hole edges.
pub(crate) fn segment_inside_polygon_tol(
    a: Point2D,
    b: Point2D,
    poly: &Polygon2D,
    boundary_tol: f64,
) -> bool {
    let seg_len = dist(a, b);
    if seg_len <= 1e-4 {
        return true;
    }

    let crosses_ring = |ring: &[Point2D]| -> bool {
        let n = ring.len();
        if n < 3 {
            return false;
        }
        for i in 0..n {
            if let Some(cross) = segment_crosses(a, b, ring[i], ring[(i + 1) % n]) {
                if boundary_tol <= 1e-3
                    || (dist(cross, a) > boundary_tol && dist(cross, b) > boundary_tol)
                {
                    return true;
                }
            }
        }
        false
    };

    if crosses_ring(&poly.outer) {
        return false;
    }
    for hole in &poly.holes {
        if crosses_ring(&hole.points) {
            return false;
        }
    }

    // Dense sampling (<= 0.2 mm spacing) prevents thin curved arcs from bridging empty gaps.
    let samples = ((seg_len / 0.2).ceil() as usize).clamp(4, 128);
    for k in 1..samples {
        let t = k as f64 / samples as f64;
        let p = Point2D::new(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t);
        if !point_in_polygon(p, poly) && dist_to_polygon_boundary(p, poly) > boundary_tol {
            return false;
        }
    }
    true
}

/// Returns `true` when the straight segment `(a, b)` stays strictly inside or on
/// the boundary of `poly` without crossing any outer or hole edges.
#[allow(dead_code)]
pub(crate) fn segment_inside_polygon(a: Point2D, b: Point2D, poly: &Polygon2D) -> bool {
    segment_inside_polygon_tol(a, b, poly, 1e-3)
}

/// Final safety pass ensuring no consecutive `Stitch -> Stitch` move longer than
/// `1.2 mm` ever cuts outside `poly`; inserts a `Jump` or `Trim` instead.
pub(crate) fn sanitize_polygon_stitches(
    cmds: Vec<StitchCommand>,
    poly: &Polygon2D,
    boundary_tol: f64,
) -> Vec<StitchCommand> {
    if cmds.len() < 2 {
        return cmds;
    }
    let mut out = Vec::with_capacity(cmds.len());
    let mut prev_pt: Option<Point2D> = None;

    for cmd in cmds {
        if cmd.kind == StitchKind::Stitch {
            if let Some(prev) = prev_pt {
                let d = dist(prev, cmd.point());
                if d > 1.2 && !segment_inside_polygon_tol(prev, cmd.point(), poly, boundary_tol) {
                    if d > 3.0 {
                        out.push(StitchCommand::trim(cmd.x, cmd.y));
                    } else {
                        out.push(StitchCommand::jump(cmd.x, cmd.y));
                    }
                }
            }
        }
        prev_pt = Some(cmd.point());
        out.push(cmd);
    }

    out
}

fn path_inside_polygon(pts: &[Point2D], poly: &Polygon2D) -> bool {
    if pts.len() < 2 {
        return true;
    }
    pts.windows(2)
        .all(|w| segment_inside_polygon_tol(w[0], w[1], poly, 0.12))
}

fn rotate_ring_closest_to(ring: &[Point2D], target: Point2D) -> Vec<Point2D> {
    if ring.is_empty() {
        return Vec::new();
    }
    let best_i = (0..ring.len())
        .min_by(|&a, &b| dist(ring[a], target).total_cmp(&dist(ring[b], target)))
        .unwrap_or(0);
    let mut rotated = Vec::with_capacity(ring.len() + 1);
    rotated.extend_from_slice(&ring[best_i..]);
    rotated.extend_from_slice(&ring[..best_i]);
    rotated.push(rotated[0]);
    rotated
}

fn build_outlines(poly: &Polygon2D) -> Vec<OutlineRing> {
    let mut outlines = Vec::with_capacity(1 + poly.holes.len());
    if let Some(outer) = OutlineRing::from_ring(&poly.outer) {
        outlines.push(outer);
    }
    for hole in &poly.holes {
        if let Some(h) = OutlineRing::from_ring(&hole.points) {
            outlines.push(h);
        }
    }
    outlines
}

fn project_to_outlines(outlines: &[OutlineRing], p: Point2D) -> (usize, f64, f64) {
    let mut best_idx = 0usize;
    let mut best_s = 0.0;
    let mut best_dist = f64::INFINITY;
    for (idx, ring) in outlines.iter().enumerate() {
        let (s, d) = ring.project(p);
        if d < best_dist {
            best_dist = d;
            best_idx = idx;
            best_s = s;
        }
    }
    (best_idx, best_s, best_dist)
}

fn segment_crosses(a1: Point2D, a2: Point2D, b1: Point2D, b2: Point2D) -> Option<Point2D> {
    let d1x = a2.x - a1.x;
    let d1y = a2.y - a1.y;
    let d2x = b2.x - b1.x;
    let d2y = b2.y - b1.y;
    let denom = d1x * d2y - d1y * d2x;
    if denom.abs() < 1e-10 {
        return None;
    }
    let dx = b1.x - a1.x;
    let dy = b1.y - a1.y;
    let t = (dx * d2y - dy * d2x) / denom;
    let u = (dx * d1y - dy * d1x) / denom;
    if t > 1e-4 && t < 1.0 - 1e-4 && u > 1e-4 && u < 1.0 - 1e-4 {
        Some(Point2D::new(a1.x + t * d1x, a1.y + t * d1y))
    } else {
        None
    }
}

#[derive(Debug, Clone, Copy)]
struct GraphEdge {
    u: usize,
    v: usize,
    is_segment: bool,
    seg_idx: Option<usize>,
    used: bool,
}

#[derive(Debug, Clone, Copy)]
struct PathStep {
    u: usize,
    v: usize,
    is_segment: bool,
    seg_idx: Option<usize>,
}

struct TravelGraph {
    graph: UnGraph<Point2D, f64>,
    static_graph: UnGraph<Point2D, f64>,
    node_points: Vec<Point2D>,
    /// Mapping from fill segment index to travel graph edge indices crossed by that fill row.
    crossed_by_seg: HashMap<usize, Vec<(NodeIndex, NodeIndex)>>,
    /// Maps fill-graph node index to travel-graph `NodeIndex`.
    fill_to_travel: Vec<NodeIndex>,
}

/// Generates Tatami fill stitches using Ink/Stitch's Eulerian fill graph +
/// Hierholzer lawn-mowing traversal + `rstar`-indexed interior underpathing.
#[allow(clippy::too_many_arguments)]
pub fn tatami_fill_polygon(
    poly: &Polygon2D,
    angle_rad: f64,
    row_spacing_mm: f64,
    max_stitch_length_mm: f64,
    running_stitch_len_mm: f64,
    running_stitch_tol_mm: f64,
    staggers: u32,
    underpath: bool,
    gap_fill_rows: u32,
    start_hint: Option<Point2D>,
    _end_hint: Option<Point2D>,
) -> Vec<StitchCommand> {
    let outlines = build_outlines(poly);
    if outlines.is_empty() {
        return Vec::new();
    }

    let is_small = poly.area_mm2 < SMALL_DETAIL_AREA_MM2;
    let effective_spacing = if is_small {
        row_spacing_mm.min(0.25)
    } else {
        row_spacing_mm
    };

    let rows = intersect_polygon_with_grating(poly, angle_rad, effective_spacing);
    let segments: Vec<(Point2D, Point2D)> = rows.into_iter().flatten().collect();

    if segments.is_empty() {
        return fallback_perimeter(poly, running_stitch_len_mm, running_stitch_tol_mm);
    }

    // Build fill stitch nodes from all grating segment endpoints.
    let mut nodes: Vec<Point2D> = Vec::with_capacity(segments.len() * 2);
    let mut node_outline: Vec<(usize, f64)> = Vec::with_capacity(segments.len() * 2);
    let mut edges: Vec<GraphEdge> = Vec::with_capacity(segments.len() * 4);

    for (seg_idx, &(a, b)) in segments.iter().enumerate() {
        let u = nodes.len();
        nodes.push(a);
        let (oa, sa, _) = project_to_outlines(&outlines, a);
        node_outline.push((oa, sa));

        let v = nodes.len();
        nodes.push(b);
        let (ob, sb, _) = project_to_outlines(&outlines, b);
        node_outline.push((ob, sb));

        edges.push(GraphEdge {
            u,
            v,
            is_segment: true,
            seg_idx: Some(seg_idx),
            used: false,
        });
    }

    // Group nodes by outline ring and sort by perimeter projection.
    let mut outline_nodes: Vec<Vec<(f64, usize)>> = vec![Vec::new(); outlines.len()];
    for (nid, &(oid, s)) in node_outline.iter().enumerate() {
        outline_nodes[oid].push((s, nid));
    }

    // Add outline edges + double every other edge (Ink/Stitch Eulerian construction).
    let mut adjacency_outline_pairs: HashSet<(usize, usize)> = HashSet::new();
    for group in &mut outline_nodes {
        if group.len() < 2 {
            continue;
        }
        group.sort_by(|a, b| a.0.total_cmp(&b.0));
        let m = group.len();
        for i in 0..m {
            let n1 = group[i].1;
            let n2 = group[(i + 1) % m].1;
            let key = (n1.min(n2), n1.max(n2));
            adjacency_outline_pairs.insert(key);
            edges.push(GraphEdge {
                u: n1,
                v: n2,
                is_segment: false,
                seg_idx: None,
                used: false,
            });
            if i % 2 == 0 {
                edges.push(GraphEdge {
                    u: n1,
                    v: n2,
                    is_segment: false,
                    seg_idx: None,
                    used: false,
                });
            }
        }
    }

    // Eulerize any remaining odd-degree vertices by pairing nearest odd nodes.
    let mut degrees = vec![0usize; nodes.len()];
    for e in &edges {
        degrees[e.u] += 1;
        degrees[e.v] += 1;
    }
    let mut odd_nodes: Vec<usize> = degrees
        .iter()
        .enumerate()
        .filter_map(|(i, &d)| if d % 2 == 1 { Some(i) } else { None })
        .collect();
    while odd_nodes.len() >= 2 {
        let a = odd_nodes.remove(0);
        let mut best_pos = 0usize;
        let mut best_d = f64::INFINITY;
        for (pos, &b) in odd_nodes.iter().enumerate() {
            let d = dist(nodes[a], nodes[b]);
            if d < best_d {
                best_d = d;
                best_pos = pos;
            }
        }
        let b = odd_nodes.remove(best_pos);
        edges.push(GraphEdge {
            u: a,
            v: b,
            is_segment: false,
            seg_idx: None,
            used: false,
        });
    }

    // Build interior travel graph with `rstar` R-tree over fill segments.
    let mut travel = if underpath {
        build_travel_graph(
            poly,
            &outlines,
            &nodes,
            &outline_nodes,
            &segments,
            angle_rad,
        )
    } else {
        build_boundary_only_travel_graph(&outlines, &nodes, &outline_nodes)
    };

    // Build adjacency list for Hierholzer traversal.
    let mut adj: Vec<Vec<usize>> = vec![Vec::new(); nodes.len()];
    for (eid, e) in edges.iter().enumerate() {
        adj[e.u].push(eid);
        adj[e.v].push(eid);
    }

    // Traverse every connected component that has unused segment edges.
    let mut result: Vec<StitchCommand> = Vec::new();
    let mut remaining_segments: usize = segments.len();

    while remaining_segments > 0 {
        // Choose starting node closest to `start_hint` (or last stitch emitted).
        let target = result
            .last()
            .map(|c| c.point())
            .or(start_hint)
            .unwrap_or(nodes[0]);

        let start_node = (0..nodes.len())
            .filter(|&nid| adj[nid].iter().any(|&eid| !edges[eid].used && edges[eid].is_segment))
            .min_by(|&a, &b| dist(nodes[a], target).total_cmp(&dist(nodes[b], target)));

        let Some(start_node) = start_node else {
            break;
        };

        let mut raw_path = hierholzer_component(start_node, &mut edges, &adj);
        if raw_path.is_empty() {
            continue;
        }

        // Insert optional gap-fill rows (always even count).
        let even_gap = if gap_fill_rows % 2 == 1 {
            gap_fill_rows + 1
        } else {
            gap_fill_rows
        };
        if even_gap > 0 {
            raw_path = insert_gap_fill_steps(raw_path, &nodes, even_gap);
        }

        // Collapse sequential outline edges between fill segments.
        let collapsed = collapse_outline_runs(&raw_path, &adjacency_outline_pairs);
        let mut first_in_component = true;

        for step in collapsed {
            if step.is_segment {
                remaining_segments = remaining_segments.saturating_sub(1);
                let beg = nodes[step.u];
                let end = nodes[step.v];
                let pts = stitch_row(
                    beg,
                    end,
                    angle_rad,
                    effective_spacing,
                    max_stitch_length_mm,
                    staggers,
                    false,
                );
                for (i, p) in pts.into_iter().enumerate() {
                    if i == 0 {
                        if let Some(last) = result.last().copied() {
                            let d = dist(last.point(), p);
                            if !first_in_component && d < 0.05 {
                                continue;
                            }
                            if d >= 0.05 {
                                if d > 3.0 {
                                    result.push(StitchCommand::trim(p.x, p.y));
                                } else if d > 2.0
                                    || (d > 1.2
                                        && !segment_inside_polygon_tol(last.point(), p, poly, 0.15))
                                {
                                    result.push(StitchCommand::jump(p.x, p.y));
                                }
                            }
                        }
                    }
                    result.push(StitchCommand::stitch(p.x, p.y));
                }
                first_in_component = false;

                // Remove interior travel edges crossed by this completed fill row.
                if let Some(seg_idx) = step.seg_idx {
                    if let Some(crossed) = travel.crossed_by_seg.remove(&seg_idx) {
                        for (tu, tv) in crossed {
                            if let Some(eid) = travel.graph.find_edge(tu, tv) {
                                travel.graph.remove_edge(eid);
                            }
                        }
                    }
                }
            } else {
                // Travel along shortest path strictly inside the polygon.
                let from_pt = nodes[step.u];
                let to_pt = nodes[step.v];
                let t_start = travel.fill_to_travel[step.u];
                let t_end = travel.fill_to_travel[step.v];
                match shortest_travel_path(
                    &travel,
                    &outlines,
                    poly,
                    t_start,
                    t_end,
                    from_pt,
                    to_pt,
                    running_stitch_len_mm,
                    running_stitch_tol_mm,
                ) {
                    Some(travel_pts) => {
                        for (ti, p) in travel_pts.into_iter().enumerate() {
                            if let Some(last) = result.last().copied() {
                                let d = dist(last.point(), p);
                                if d < 0.05 {
                                    continue;
                                }
                                if ti == 0
                                    && d > 1.2
                                    && !segment_inside_polygon_tol(last.point(), p, poly, 0.15)
                                {
                                    if d > 3.0 {
                                        result.push(StitchCommand::trim(p.x, p.y));
                                    } else {
                                        result.push(StitchCommand::jump(p.x, p.y));
                                    }
                                }
                            }
                            result.push(StitchCommand::underlay(p.x, p.y));
                        }
                    }
                    None => {
                        let start_pt = result.last().map(|c| c.point()).unwrap_or(from_pt);
                        let d = dist(start_pt, to_pt);
                        if d > 3.0 {
                            result.push(StitchCommand::trim(to_pt.x, to_pt.y));
                        } else if d > 0.05 {
                            result.push(StitchCommand::jump(to_pt.x, to_pt.y));
                        }
                    }
                }
                first_in_component = false;
            }
        }
    }

    // Small details (< 25 mm²): append crisp perimeter running stitch.
    if is_small {
        let ring = if let Some(last) = result.last() {
            rotate_ring_closest_to(&poly.outer, last.point())
        } else {
            let mut r = poly.outer.clone();
            if let Some(&first) = r.first() {
                r.push(first);
            }
            r
        };
        let perim = even_running_stitch(&ring, running_stitch_len_mm.min(1.5), running_stitch_tol_mm.min(0.1));
        for (i, p) in perim.into_iter().enumerate() {
            if let Some(last) = result.last().copied() {
                let d = dist(last.point(), p);
                if d < 0.05 {
                    continue;
                }
                if i == 0
                    && (d > 2.0
                        || (d > 1.2 && !segment_inside_polygon_tol(last.point(), p, poly, 0.15)))
                {
                    if d > 3.0 {
                        result.push(StitchCommand::trim(p.x, p.y));
                    } else {
                        result.push(StitchCommand::jump(p.x, p.y));
                    }
                }
            }
            result.push(StitchCommand::stitch(p.x, p.y));
        }
    }

    sanitize_polygon_stitches(result, poly, 0.18)
}

/// Hierholzer traversal preferring `"segment"` edges over `"outline"` edges
/// (lawn-mowing order).
fn hierholzer_component(
    start_node: usize,
    edges: &mut [GraphEdge],
    adj: &[Vec<usize>],
) -> Vec<PathStep> {
    let mut stack: Vec<(usize, Option<(usize, bool, Option<usize>)>)> = vec![(start_node, None)];
    let mut path_rev: Vec<PathStep> = Vec::new();
    let mut last_vertex: Option<usize> = None;
    let mut last_meta: Option<(bool, Option<usize>)> = None;

    while let Some(&(curr, curr_meta)) = stack.last() {
        // Prefer an unused fill segment edge for clean back-and-forth rows.
        let next_eid = adj[curr]
            .iter()
            .copied()
            .find(|&eid| !edges[eid].used && edges[eid].is_segment)
            .or_else(|| adj[curr].iter().copied().find(|&eid| !edges[eid].used));

        if let Some(eid) = next_eid {
            edges[eid].used = true;
            let next_v = if edges[eid].u == curr {
                edges[eid].v
            } else {
                edges[eid].u
            };
            stack.push((
                next_v,
                Some((eid, edges[eid].is_segment, edges[eid].seg_idx)),
            ));
        } else {
            if let (Some(lv), Some((is_seg, seg_idx))) = (last_vertex, last_meta) {
                path_rev.push(PathStep {
                    u: curr,
                    v: lv,
                    is_segment: is_seg,
                    seg_idx,
                });
            }
            last_vertex = Some(curr);
            last_meta = curr_meta.map(|(_, is_seg, seg_idx)| (is_seg, seg_idx));
            stack.pop();
        }
    }

    // Reverse post-order edges so the Euler tour walks forward cleanly.
    path_rev.reverse();
    path_rev
}

fn insert_gap_fill_steps(path: Vec<PathStep>, nodes: &[Point2D], num_rows: u32) -> Vec<PathStep> {
    if path.len() < 3 || num_rows == 0 {
        return path;
    }
    let mut out: Vec<PathStep> = Vec::with_capacity(path.len() + num_rows as usize * 2);
    let mut rows_in_section = 0usize;
    let mut prev_seg = false;

    for step in path {
        if step.is_segment && !prev_seg {
            rows_in_section += 1;
        }
        if !step.is_segment && !prev_seg && rows_in_section > 3 && out.len() >= 2 {
            // Repeat the last segment back and forth to stabilize the seam.
            if let Some(last_seg) = out.iter().rev().find(|s| s.is_segment).copied() {
                if dist(nodes[last_seg.u], nodes[last_seg.v]) > 0.1 {
                    for k in 0..num_rows {
                        let (a, b) = if k % 2 == 0 {
                            (last_seg.v, last_seg.u)
                        } else {
                            (last_seg.u, last_seg.v)
                        };
                        out.push(PathStep {
                            u: a,
                            v: b,
                            is_segment: true,
                            seg_idx: None,
                        });
                    }
                }
            }
            rows_in_section = 0;
        }
        prev_seg = step.is_segment;
        out.push(step);
    }
    out
}

fn collapse_outline_runs(
    path: &[PathStep],
    direct_outline_pairs: &HashSet<(usize, usize)>,
) -> Vec<PathStep> {
    let mut out = Vec::with_capacity(path.len());
    let mut run_start: Option<usize> = None;

    for &step in path {
        if step.is_segment {
            if let Some(rs) = run_start.take() {
                if rs != step.u {
                    let _is_neighbor =
                        direct_outline_pairs.contains(&(rs.min(step.u), rs.max(step.u)));
                    out.push(PathStep {
                        u: rs,
                        v: step.u,
                        is_segment: false,
                        seg_idx: None,
                    });
                }
            }
            out.push(step);
        } else if run_start.is_none() {
            run_start = Some(step.u);
        }
    }

    // Omit trailing `!is_segment` outline runs after the last fill segment of a
    // component so no useless return-to-start travel chord is emitted.
    out
}

fn build_boundary_only_travel_graph(
    outlines: &[OutlineRing],
    nodes: &[Point2D],
    outline_nodes: &[Vec<(f64, usize)>],
) -> TravelGraph {
    let mut graph = UnGraph::new_undirected();
    let mut fill_to_travel = Vec::with_capacity(nodes.len());
    let mut node_points = Vec::with_capacity(nodes.len());

    for &p in nodes {
        let idx = graph.add_node(p);
        fill_to_travel.push(idx);
        node_points.push(p);
    }

    for (oid, group) in outline_nodes.iter().enumerate() {
        let m = group.len();
        if m < 2 {
            continue;
        }
        for i in 0..m {
            let (s1, fn1) = group[i];
            let (s2, fn2) = group[(i + 1) % m];
            let n1 = fill_to_travel[fn1];
            let n2 = fill_to_travel[fn2];
            let subpath = outlines[oid].extract_subpath(s1, s2);
            if subpath.len() <= 2 {
                let d = dist(node_points[n1.index()], node_points[n2.index()]);
                let weight = d.min(outlines[oid].total_len).max(0.01) * 3.0;
                graph.add_edge(n1, n2, weight);
            } else {
                let mut prev_idx = n1;
                for &mid_pt in &subpath[1..(subpath.len() - 1)] {
                    let mid_idx = graph.add_node(mid_pt);
                    node_points.push(mid_pt);
                    let d = dist(node_points[prev_idx.index()], mid_pt).max(0.01);
                    graph.add_edge(prev_idx, mid_idx, d * 3.0);
                    prev_idx = mid_idx;
                }
                let d = dist(node_points[prev_idx.index()], node_points[n2.index()]).max(0.01);
                graph.add_edge(prev_idx, n2, d * 3.0);
            }
        }
    }

    let static_graph = graph.clone();
    TravelGraph {
        graph,
        static_graph,
        node_points,
        crossed_by_seg: HashMap::new(),
        fill_to_travel,
    }
}

fn build_travel_graph(
    poly: &Polygon2D,
    outlines: &[OutlineRing],
    nodes: &[Point2D],
    outline_nodes: &[Vec<(f64, usize)>],
    fill_segments: &[(Point2D, Point2D)],
    fill_angle_rad: f64,
) -> TravelGraph {
    let mut travel = build_boundary_only_travel_graph(outlines, nodes, outline_nodes);

    // Match Ink/Stitch: denser travel grid for smaller shapes.
    let grid_spacing = if poly.area_mm2 < 500.0 { 1.0 } else { 2.0 };
    let diag_spacing = grid_spacing * std::f64::consts::SQRT_2;

    let mut raw_travel_segs: Vec<(Point2D, Point2D)> = Vec::new();
    for (ang, sp) in [
        (fill_angle_rad + PI * 0.25, grid_spacing),
        (fill_angle_rad - PI * 0.25, grid_spacing),
        (fill_angle_rad + PI * 0.5, diag_spacing),
    ] {
        for row in intersect_polygon_with_grating(poly, ang, sp) {
            raw_travel_segs.extend(row);
        }
    }

    if raw_travel_segs.is_empty() {
        return travel;
    }

    // Build `rstar` R-tree over fill segments for fast crossing detection.
    let seg_entries: Vec<GeomWithData<RLine<[f64; 2]>, usize>> = fill_segments
        .iter()
        .enumerate()
        .map(|(idx, &(a, b))| GeomWithData::new(RLine::new([a.x, a.y], [b.x, b.y]), idx))
        .collect();
    let seg_tree = RTree::bulk_load(seg_entries);

    fn add_travel_node(travel: &mut TravelGraph, p: Point2D) -> NodeIndex {
        let idx = travel.graph.add_node(p);
        travel.node_points.push(p);
        idx
    }

    fn register_travel_edge_crossings(
        travel: &mut TravelGraph,
        seg_tree: &RTree<GeomWithData<RLine<[f64; 2]>, usize>>,
        fill_segments: &[(Point2D, Point2D)],
        a: Point2D,
        b: Point2D,
        na: NodeIndex,
        nb: NodeIndex,
    ) {
        let min_x = a.x.min(b.x);
        let min_y = a.y.min(b.y);
        let max_x = a.x.max(b.x);
        let max_y = a.y.max(b.y);
        let bbox = AABB::from_corners([min_x, min_y], [max_x, max_y]);
        for entry in seg_tree.locate_in_envelope_intersecting(bbox) {
            let sidx = entry.data;
            let (sa, sb) = fill_segments[sidx];
            if segment_crosses(a, b, sa, sb).is_some() {
                travel
                    .crossed_by_seg
                    .entry(sidx)
                    .or_default()
                    .push((na, nb));
            }
        }
    }

    // Connect travel segment endpoints to their nearest visible outline neighbor.
    for &(a, b) in &raw_travel_segs {
        let na = add_travel_node(&mut travel, a);
        let nb = add_travel_node(&mut travel, b);

        // Attach endpoints to nearest boundary node whose connecting segment stays inside `poly`.
        for (pt, tn) in [(a, na), (b, nb)] {
            let (oid, _, _) = project_to_outlines(outlines, pt);
            let mut candidates: Vec<(f64, NodeIndex)> = outline_nodes[oid]
                .iter()
                .map(|&(_, fnid)| {
                    let ni = travel.fill_to_travel[fnid];
                    (dist(travel.node_points[ni.index()], pt), ni)
                })
                .collect();
            candidates.sort_by(|x, y| x.0.total_cmp(&y.0));
            for (d, nearest) in candidates.into_iter().take(3) {
                let nearest_pt = travel.node_points[nearest.index()];
                if segment_inside_polygon_tol(pt, nearest_pt, poly, 0.12) {
                    travel.graph.add_edge(tn, nearest, d * 3.0 + 0.05);
                    break;
                }
            }
        }

        // Weight interior travel edges inversely by distance to boundary so
        // shortest paths hug the interior center (matching Ink/Stitch).
        let mid = Point2D::new((a.x + b.x) * 0.5, (a.y + b.y) * 0.5);
        let (_, _, dist_to_border) = project_to_outlines(outlines, mid);
        let len = dist(a, b);
        let weight = len / (dist_to_border + 0.1);
        travel.graph.add_edge(na, nb, weight);

        // Record crossed fill segments using the `rstar` R-tree.
        register_travel_edge_crossings(&mut travel, &seg_tree, fill_segments, a, b, na, nb);
    }

    // Link intersecting travel segments so interior routes can turn at grid nodes.
    let n_segs = raw_travel_segs.len().min(180);
    for i in 0..n_segs {
        let (a1, a2) = raw_travel_segs[i];
        let u_a = travel.fill_to_travel.len() + i * 2;
        for j in (i + 1)..n_segs {
            let (b1, b2) = raw_travel_segs[j];
            if let Some(cross) = segment_crosses(a1, a2, b1, b2) {
                let u_b = travel.fill_to_travel.len() + j * 2;
                let na = NodeIndex::new(u_a);
                let nb = NodeIndex::new(u_b);
                let pa = travel.node_points[na.index()];
                let pb = travel.node_points[nb.index()];
                let ok_a = segment_inside_polygon_tol(pa, cross, poly, 0.12);
                let ok_b = segment_inside_polygon_tol(pb, cross, poly, 0.12);
                if !ok_a && !ok_b {
                    continue;
                }
                let nc = add_travel_node(&mut travel, cross);
                let (_, _, d_border) = project_to_outlines(outlines, cross);
                let factor = 1.0 / (d_border + 0.1);
                if ok_a {
                    let da = dist(pa, cross);
                    travel.graph.add_edge(na, nc, da * factor);
                    register_travel_edge_crossings(&mut travel, &seg_tree, fill_segments, pa, cross, na, nc);
                }
                if ok_b {
                    let db = dist(pb, cross);
                    travel.graph.add_edge(nb, nc, db * factor);
                    register_travel_edge_crossings(&mut travel, &seg_tree, fill_segments, pb, cross, nb, nc);
                }
            }
        }
    }

    travel.static_graph = travel.graph.clone();
    travel
}

fn try_graph_path(
    graph: &UnGraph<Point2D, f64>,
    points: &[Point2D],
    start: NodeIndex,
    end: NodeIndex,
    poly: &Polygon2D,
) -> Option<Vec<Point2D>> {
    let dists: HashMap<NodeIndex, f64> = dijkstra(graph, start, Some(end), |e| *e.weight())
        .into_iter()
        .collect();
    if !dists.contains_key(&end) {
        return None;
    }
    let path = reconstruct_path(graph, &dists, start, end, points);
    if path.len() >= 2 && path_inside_polygon(&path, poly) {
        Some(path)
    } else {
        None
    }
}

fn subdivide_raw_path(pts: &[Point2D], max_len: f64) -> Vec<Point2D> {
    if pts.len() < 2 {
        return pts.to_vec();
    }
    let mut out = Vec::with_capacity(pts.len() * 2);
    out.push(pts[0]);
    for w in pts.windows(2) {
        out.extend(split_segment_even_dist(w[0], w[1], max_len));
        if out.last().map(|&l| dist(l, w[1]) > 1e-4).unwrap_or(true) {
            out.push(w[1]);
        }
    }
    out
}

#[allow(clippy::too_many_arguments)]
fn shortest_travel_path(
    travel: &TravelGraph,
    outlines: &[OutlineRing],
    poly: &Polygon2D,
    start: NodeIndex,
    end: NodeIndex,
    from_pt: Point2D,
    to_pt: Point2D,
    running_len_mm: f64,
    running_tol_mm: f64,
) -> Option<Vec<Point2D>> {
    if dist(from_pt, to_pt) <= running_len_mm * 1.15
        && segment_inside_polygon_tol(from_pt, to_pt, poly, 0.12)
    {
        return Some(vec![from_pt, to_pt]);
    }

    // Tier 1: Active travel graph (prefers uncrossed interior underpaths).
    let raw_pts = try_graph_path(&travel.graph, &travel.node_points, start, end, poly)
        // Tier 2: Static travel graph fallback (stays strictly inside polygon even after rows are crossed).
        .or_else(|| try_graph_path(&travel.static_graph, &travel.node_points, start, end, poly))
        // Tier 3: Boundary contour fallback when both endpoints lie on the same ring.
        .or_else(|| {
            let (oid_a, s_a, d_a) = project_to_outlines(outlines, from_pt);
            let (oid_b, s_b, d_b) = project_to_outlines(outlines, to_pt);
            if oid_a == oid_b && d_a <= 0.15 && d_b <= 0.15 {
                let sub = outlines[oid_a].extract_subpath(s_a, s_b);
                if sub.len() >= 2 && path_inside_polygon(&sub, poly) {
                    return Some(sub);
                }
            }
            None
        })?;

    let simplified = even_running_stitch(&raw_pts, running_len_mm, running_tol_mm);
    if simplified.len() >= 2 && path_inside_polygon(&simplified, poly) {
        Some(simplified)
    } else {
        Some(subdivide_raw_path(&raw_pts, running_len_mm))
    }
}

fn reconstruct_path(
    graph: &UnGraph<Point2D, f64>,
    dists: &HashMap<NodeIndex, f64>,
    start: NodeIndex,
    end: NodeIndex,
    points: &[Point2D],
) -> Vec<Point2D> {
    let mut path = vec![points[end.index()]];
    let mut curr = end;
    let mut guard = 0usize;
    let max_steps = graph.node_count().max(16);

    while curr != start && guard < max_steps {
        guard += 1;
        let curr_d = match dists.get(&curr) {
            Some(&d) => d,
            None => break,
        };
        let mut best_prev: Option<(NodeIndex, f64)> = None;
        for edge in graph.edges(curr) {
            let nbr = if edge.source() == curr {
                edge.target()
            } else {
                edge.source()
            };
            if let Some(&nd) = dists.get(&nbr) {
                let err = (nd + *edge.weight() - curr_d).abs();
                if err < 1e-4
                    && best_prev
                        .map(|(_, bd)| nd < bd)
                        .unwrap_or(true)
                {
                    best_prev = Some((nbr, nd));
                }
            }
        }
        if let Some((prev, _)) = best_prev {
            path.push(points[prev.index()]);
            curr = prev;
        } else {
            break;
        }
    }

    path.reverse();
    path
}

fn fallback_perimeter(
    poly: &Polygon2D,
    running_len_mm: f64,
    running_tol_mm: f64,
) -> Vec<StitchCommand> {
    let mut ring = poly.outer.clone();
    if let Some(&first) = ring.first() {
        ring.push(first);
    }
    even_running_stitch(&ring, running_len_mm.min(1.5), running_tol_mm.min(0.1))
        .into_iter()
        .map(|p| StitchCommand::stitch(p.x, p.y))
        .collect()
}

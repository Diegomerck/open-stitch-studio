use std::collections::HashMap;

use crate::fill::tatami::segment_inside_polygon_tol;
use crate::fill::underlay::generate_fill_object;
use crate::geom::running::{bean_running_stitch, even_running_stitch, split_segment_even_dist};
use crate::model::element::{MachineConfig, StitchParams, StitchType, StudioObject};
use crate::model::geometry::{Bounds2D, Point2D, VectorDocument};
use crate::model::stitch_plan::{StitchColorBlock, StitchCommand, StitchKind, StitchPlan};
use crate::routing::lock_stitch::relative_lock_stitches;
use crate::satin::stitches::generate_satin_object;

/// Thresholds matching `AGENTS.md` and v0.1 machine tuning.
const TRAVEL_MAX_MM: f64 = 2.0;
const TRIM_THRESHOLD_MM: f64 = 3.0;

fn dist(a: Point2D, b: Point2D) -> f64 {
    ((b.x - a.x).powi(2) + (b.y - a.y).powi(2)).sqrt()
}

fn object_sample_points(obj: &StudioObject) -> Vec<Point2D> {
    let mut pts = Vec::new();
    if let Some(ref sr) = obj.satin_rails {
        pts.extend(sr.rail_a.iter().copied().step_by((sr.rail_a.len() / 16).max(1)));
        pts.extend(sr.rail_b.iter().copied().step_by((sr.rail_b.len() / 16).max(1)));
    }
    for poly in &obj.polygons {
        let step = (poly.outer.len() / 24).max(1);
        pts.extend(poly.outer.iter().copied().step_by(step));
    }
    if pts.is_empty() {
        pts.push(Point2D::new(0.0, 0.0));
    }
    pts
}

fn nearest_pair_distance(a: &[Point2D], b: &[Point2D]) -> f64 {
    let mut best = f64::INFINITY;
    for &pa in a {
        for &pb in b {
            let d = dist(pa, pb);
            if d < best {
                best = d;
            }
        }
    }
    if best.is_finite() { best } else { 0.0 }
}

/// Computes a Minimum Spanning Tree (Prim) + shortest-branch-first DFS preorder
/// across `objects` to minimize jump distances (port of `autoroute.py`).
pub fn autoroute_object_order(objects: &[StudioObject]) -> Vec<String> {
    let n = objects.len();
    if n <= 1 {
        return objects.iter().map(|o| o.id.clone()).collect();
    }

    let samples: Vec<Vec<Point2D>> = objects.iter().map(object_sample_points).collect();

    // Start from the leftmost object (matching Ink/Stitch `autoroute.py`).
    let start = samples
        .iter()
        .enumerate()
        .min_by(|(_, a), (_, b)| {
            let ax = a.iter().map(|p| p.x).fold(f64::INFINITY, f64::min);
            let bx = b.iter().map(|p| p.x).fold(f64::INFINITY, f64::min);
            ax.total_cmp(&bx)
        })
        .map(|(i, _)| i)
        .unwrap_or(0);

    // Prim's MST.
    let mut in_tree = vec![false; n];
    let mut min_edge = vec![f64::INFINITY; n];
    let mut parent: Vec<Option<usize>> = vec![None; n];
    min_edge[start] = 0.0;

    let mut children: Vec<Vec<(usize, f64)>> = vec![Vec::new(); n];

    for _ in 0..n {
        let next = (0..n)
            .filter(|&i| !in_tree[i])
            .min_by(|&a, &b| min_edge[a].total_cmp(&min_edge[b]));
        let Some(u) = next else { break };
        in_tree[u] = true;
        if let Some(p) = parent[u] {
            children[p].push((u, min_edge[u]));
        }

        for v in 0..n {
            if !in_tree[v] {
                let d = nearest_pair_distance(&samples[u], &samples[v]);
                if d < min_edge[v] {
                    min_edge[v] = d;
                    parent[v] = Some(u);
                }
            }
        }
    }

    // Sort children by ascending edge distance for shortest-jump DFS traversal.
    for list in &mut children {
        list.sort_by(|a, b| a.1.total_cmp(&b.1));
    }

    let mut order = Vec::with_capacity(n);
    let mut stack = vec![start];
    while let Some(u) = stack.pop() {
        order.push(objects[u].id.clone());
        // Push in reverse so shortest edge is visited first.
        for &(child, _) in children[u].iter().rev() {
            stack.push(child);
        }
    }

    order
}

/// Converts a traced/imported `VectorDocument` into `StudioObject`s using `defaults`.
pub fn objects_from_document(doc: &VectorDocument, defaults: &StitchParams) -> Vec<StudioObject> {
    doc.shapes
        .iter()
        .enumerate()
        .map(|(i, shape)| {
            let mut params = defaults.clone();
            // Auto-offset angles across distinct color indices to reduce fabric pull.
            const ANGLE_CYCLE: [f64; 4] = [45.0, 135.0, 0.0, 90.0];
            if (defaults.angle_deg - 45.0).abs() < 1e-4 {
                params.angle_deg = ANGLE_CYCLE[i % ANGLE_CYCLE.len()];
            }
            let stitch_type = if shape.stroke_width_mm.is_some() {
                StitchType::RunningStitch
            } else {
                StitchType::TatamiFill
            };

            StudioObject {
                id: shape.id.clone(),
                brother_index: shape.brother_index,
                brother_name: shape.brother_name.clone(),
                color_r: shape.brother_r,
                color_g: shape.brother_g,
                color_b: shape.brother_b,
                visible: true,
                is_dark_outline: shape.is_dark_outline,
                stitch_type,
                polygons: shape.polygons.clone(),
                satin_rails: None,
                params,
                has_fill: shape.stroke_width_mm.is_none(),
                stroke_color_index: shape.stroke_width_mm.map(|_| shape.brother_index),
                stroke_width_mm: shape.stroke_width_mm.unwrap_or(0.0),
            }
        })
        .collect()
}

fn generate_running_object(obj: &StudioObject) -> Vec<StitchCommand> {
    let p = &obj.params;
    let mut out: Vec<StitchCommand> = Vec::new();
    for poly in &obj.polygons {
        let mut ring = poly.outer.clone();
        if ring.len() < 2 {
            continue;
        }
        let is_open = poly.area_mm2 < 0.0 || ring.len() == 2;
        if !is_open {
            ring.push(ring[0]);
        }
        let pts = bean_running_stitch(
            &ring,
            p.running_stitch_length_mm,
            p.running_stitch_tolerance_mm,
            p.bean_repeats,
        );
        let cmds: Vec<StitchCommand> = pts
            .into_iter()
            .map(|pt| StitchCommand::stitch(pt.x, pt.y))
            .collect();
        if !cmds.is_empty() {
            if let Some(prev) = out.last().copied() {
                let d = dist(prev.point(), cmds[0].point());
                if d > TRIM_THRESHOLD_MM {
                    out.push(StitchCommand::trim(cmds[0].x, cmds[0].y));
                } else if d > 0.15 {
                    out.push(StitchCommand::jump(cmds[0].x, cmds[0].y));
                }
            }
            out.extend(cmds);
        }
    }
    out
}

fn generate_single_object(
    obj: &StudioObject,
    start_hint: Option<Point2D>,
    end_hint: Option<Point2D>,
) -> Vec<StitchCommand> {
    match obj.stitch_type {
        StitchType::TatamiFill | StitchType::TatamiWithOutline => {
            generate_fill_object(obj, start_hint, end_hint)
        }
        StitchType::SatinColumn => generate_satin_object(obj, start_hint),
        StitchType::RunningStitch => generate_running_object(obj),
    }
}

/// Subdivides any consecutive `Stitch` move exceeding `max_len_mm`.
fn enforce_max_stitch_length(cmds: Vec<StitchCommand>, max_len_mm: f64) -> Vec<StitchCommand> {
    if max_len_mm <= 0.5 || cmds.len() < 2 {
        return cmds;
    }
    let mut out = Vec::with_capacity(cmds.len());
    let mut prev: Option<StitchCommand> = None;

    for cmd in cmds {
        if let Some(p) = prev {
            if cmd.kind == StitchKind::Stitch && dist(p.point(), cmd.point()) > max_len_mm {
                for mid in split_segment_even_dist(p.point(), cmd.point(), max_len_mm) {
                    out.push(StitchCommand {
                        x: mid.x,
                        y: mid.y,
                        kind: StitchKind::Stitch,
                        is_underlay: cmd.is_underlay,
                    });
                }
            }
        }
        out.push(cmd);
        prev = Some(cmd);
    }

    out
}

/// Generates a routed, lock-stitched, machine-constrained `StitchPlan`.
pub fn generate_stitch_plan(objects: &[StudioObject], machine: &MachineConfig) -> StitchPlan {
    let visible: Vec<&StudioObject> = objects.iter().filter(|o| o.visible).collect();
    if visible.is_empty() {
        return StitchPlan::empty();
    }

    // Group contiguous objects sharing the same Brother palette index into color blocks
    // (preserving explicit color-layer sew-out order such as fills -> dark outlines -> white highlights).
    let mut groups: Vec<Vec<&StudioObject>> = Vec::new();
    for obj in visible {
        if let Some(last_group) = groups.last_mut() {
            if last_group[0].brother_index == obj.brother_index {
                last_group.push(obj);
                continue;
            }
        }
        groups.push(vec![obj]);
    }

    let mut blocks: Vec<StitchColorBlock> = Vec::with_capacity(groups.len());
    let mut total_stitches = 0u32;
    let mut total_jumps = 0u32;
    let mut total_trims = 0u32;

    let mut min_x = f64::INFINITY;
    let mut min_y = f64::INFINITY;
    let mut max_x = f64::NEG_INFINITY;
    let mut max_y = f64::NEG_INFINITY;

    for group in groups {
        let owned_group: Vec<StudioObject> = group.iter().map(|o| (*o).clone()).collect();
        let ordered_ids = autoroute_object_order(&owned_group);
        let obj_map: HashMap<&str, &StudioObject> =
            group.iter().map(|o| (o.id.as_str(), *o)).collect();

        let first = group[0];
        let mut block_cmds: Vec<StitchCommand> = Vec::new();
        let mut object_ids: Vec<String> = Vec::with_capacity(ordered_ids.len());
        let mut prev_end: Option<Point2D> = None;
        let mut prev_obj: Option<&StudioObject> = None;

        for (oi, oid) in ordered_ids.iter().enumerate() {
            let Some(&obj) = obj_map.get(oid.as_str()) else {
                continue;
            };
            object_ids.push(obj.id.clone());

            let next_hint = ordered_ids
                .get(oi + 1)
                .and_then(|nid| obj_map.get(nid.as_str()))
                .and_then(|no| object_sample_points(no).into_iter().next());

            let raw_cmds = generate_single_object(obj, prev_end, next_hint);
            if raw_cmds.is_empty() {
                continue;
            }

            let raw_pts: Vec<Point2D> = raw_cmds.iter().map(|c| c.point()).collect();
            let wants_locks = obj.params.lock_stitches;

            if block_cmds.is_empty() {
                // Start of color block: tie-in lock stitch.
                if wants_locks {
                    let tie_in = relative_lock_stitches(&raw_pts, false);
                    for p in tie_in {
                        block_cmds.push(StitchCommand::underlay(p.x, p.y));
                    }
                }
                block_cmds.extend(raw_cmds);
            } else {
                let last_pt = block_cmds.last().unwrap().point();
                let next_pt = raw_cmds[0].point();
                let gap = dist(last_pt, next_pt);

                let inside_neighbor = prev_obj
                    .map(|po| {
                        po.polygons
                            .iter()
                            .any(|p| segment_inside_polygon_tol(last_pt, next_pt, p, 0.15))
                    })
                    .unwrap_or(false)
                    || obj
                        .polygons
                        .iter()
                        .any(|p| segment_inside_polygon_tol(last_pt, next_pt, p, 0.15));

                let allow_travel = if obj.is_dark_outline {
                    gap <= 0.6 || (gap < TRAVEL_MAX_MM && inside_neighbor)
                } else {
                    gap <= 0.8 || (gap < TRAVEL_MAX_MM && inside_neighbor)
                };

                if allow_travel {
                    // Travel-stitch short gaps when touching or safely inside a neighboring shape.
                    let travel = even_running_stitch(&[last_pt, next_pt], 1.8, 0.15);
                    for p in travel.into_iter().skip(1) {
                        block_cmds.push(StitchCommand::underlay(p.x, p.y));
                    }
                    block_cmds.extend(raw_cmds.into_iter().skip(1));
                } else if gap <= TRIM_THRESHOLD_MM {
                    block_cmds.push(StitchCommand::jump(next_pt.x, next_pt.y));
                    block_cmds.extend(raw_cmds);
                } else {
                    // Long gap: tie-off -> trim -> tie-in.
                    if wants_locks {
                        let prev_pts: Vec<Point2D> = block_cmds
                            .iter()
                            .rev()
                            .take(16)
                            .rev()
                            .map(|c| c.point())
                            .collect();
                        for p in relative_lock_stitches(&prev_pts, true) {
                            block_cmds.push(StitchCommand::underlay(p.x, p.y));
                        }
                    }
                    block_cmds.push(StitchCommand::trim(next_pt.x, next_pt.y));
                    if wants_locks {
                        for p in relative_lock_stitches(&raw_pts, false) {
                            block_cmds.push(StitchCommand::underlay(p.x, p.y));
                        }
                    }
                    block_cmds.extend(raw_cmds);
                }
            }

            prev_end = block_cmds.last().map(|c| c.point());
            prev_obj = Some(obj);
        }

        // End of color block: tie-off lock stitch.
        if first.params.lock_stitches && block_cmds.len() >= 2 {
            let tail_pts: Vec<Point2D> = block_cmds
                .iter()
                .rev()
                .take(16)
                .rev()
                .map(|c| c.point())
                .collect();
            for p in relative_lock_stitches(&tail_pts, true) {
                block_cmds.push(StitchCommand::underlay(p.x, p.y));
            }
        }

        let final_cmds = enforce_max_stitch_length(block_cmds, machine.max_stitch_length_mm);
        if final_cmds.is_empty() {
            continue;
        }

        let mut coords_mm = Vec::with_capacity(final_cmds.len() * 2);
        let mut commands = Vec::with_capacity(final_cmds.len());
        let mut s_count = 0u32;
        let mut j_count = 0u32;
        let mut t_count = 0u32;

        for cmd in &final_cmds {
            coords_mm.push(cmd.x as f32);
            coords_mm.push(cmd.y as f32);
            let encoded = match cmd.kind {
                StitchKind::Stitch if cmd.is_underlay => 3u8,
                StitchKind::Stitch => 0u8,
                StitchKind::Jump => 1u8,
                StitchKind::Trim => 2u8,
            };
            commands.push(encoded);

            match cmd.kind {
                StitchKind::Stitch => s_count += 1,
                StitchKind::Jump => j_count += 1,
                StitchKind::Trim => t_count += 1,
            }

            if cmd.x < min_x {
                min_x = cmd.x;
            }
            if cmd.y < min_y {
                min_y = cmd.y;
            }
            if cmd.x > max_x {
                max_x = cmd.x;
            }
            if cmd.y > max_y {
                max_y = cmd.y;
            }
        }

        total_stitches += s_count;
        total_jumps += j_count;
        total_trims += t_count;

        blocks.push(StitchColorBlock {
            brother_index: first.brother_index,
            brother_name: first.brother_name.clone(),
            color_r: first.color_r,
            color_g: first.color_g,
            color_b: first.color_b,
            object_ids,
            coords_mm,
            commands,
            stitch_count: s_count,
            jump_count: j_count,
            trim_count: t_count,
        });
    }

    let bounds = if min_x.is_finite() {
        Bounds2D {
            min_x,
            min_y,
            max_x,
            max_y,
        }
    } else {
        Bounds2D::empty()
    };

    let width_mm = bounds.width();
    let height_mm = bounds.height();
    let exceeds_hoop = width_mm > machine.hoop_width_mm + 0.01
        || height_mm > machine.hoop_height_mm + 0.01;
    let color_count = blocks.len() as u32;

    StitchPlan {
        blocks,
        total_stitches,
        total_jumps,
        total_trims,
        color_count,
        bounds,
        width_mm,
        height_mm,
        exceeds_hoop,
    }
}

use anyhow::{bail, Result};

use crate::model::stitch_plan::{StitchKind, StitchPlan};

/// Maximum signed stitch/jump delta per Melco `.EXP` command (12.7 mm in 0.1 mm units).
///
/// Must stay within `[-127, 127]` because `-128` (`0x80`) is the escape byte.
pub const EXP_MAX_STEP: i32 = 127;
/// Escape prefix byte indicating a control command in `.EXP`.
pub const EXP_ESCAPE: u8 = 0x80;
/// 4-byte Melco color change command (`0x80, 0x01, 0x00, 0x00`).
pub const EXP_COLOR_CHANGE: [u8; 4] = [0x80, 0x01, 0x00, 0x00];
/// 2-byte jump prefix followed by signed `(dx, dy)` step bytes.
pub const EXP_JUMP_PREFIX: [u8; 2] = [0x80, 0x04];
/// 2-byte end-of-pattern marker (`0x80, 0x80`).
pub const EXP_END_RECORD: [u8; 2] = [0x80, 0x80];

/// Decoded summary produced by `parse_and_validate_exp`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ParsedExp {
    pub stitch_count: usize,
    pub jump_count: usize,
    pub color_changes: usize,
    pub moves: Vec<(i32, i32, StitchKind)>,
}

/// Encodes a single relative `(dx, dy)` move (in `0.1 mm` units) into one or more
/// Melco/Bernina `.EXP` byte commands, subdividing moves exceeding `±127` into
/// intermediate jump commands.
pub fn encode_exp_move(dx: i32, dy: i32, kind: StitchKind, out: &mut Vec<u8>) {
    let mut rem_x = dx;
    let mut rem_y = dy;

    while rem_x.abs() > EXP_MAX_STEP || rem_y.abs() > EXP_MAX_STEP {
        let step_x = rem_x.clamp(-EXP_MAX_STEP, EXP_MAX_STEP);
        let step_y = rem_y.clamp(-EXP_MAX_STEP, EXP_MAX_STEP);
        out.extend_from_slice(&EXP_JUMP_PREFIX);
        out.push(step_x as i8 as u8);
        out.push(step_y as i8 as u8);
        rem_x -= step_x;
        rem_y -= step_y;
    }

    match kind {
        StitchKind::Trim => {
            if rem_x != 0 || rem_y != 0 {
                // Zero-length jump pulse signals trim before travel on Melco/Bernina.
                out.extend_from_slice(&[EXP_ESCAPE, 0x04, 0x00, 0x00]);
            }
            out.extend_from_slice(&EXP_JUMP_PREFIX);
            out.push(rem_x as i8 as u8);
            out.push(rem_y as i8 as u8);
        }
        StitchKind::Jump => {
            out.extend_from_slice(&EXP_JUMP_PREFIX);
            out.push(rem_x as i8 as u8);
            out.push(rem_y as i8 as u8);
        }
        StitchKind::Stitch => {
            out.push(rem_x as i8 as u8);
            out.push(rem_y as i8 as u8);
        }
    }
}

/// Exports a `StitchPlan` to a binary Melco/Bernina `.EXP` buffer using
/// Y-up `0.1 mm` relative coordinates, jump escapes, color changes, and the
/// trailing `[0x80, 0x80]` end marker. Pure Rust and 100% WASM-safe.
pub fn export_exp(
    plan: &StitchPlan,
    _label: &str,
    offset_x_mm: f64,
    offset_y_mm: f64,
) -> Result<Vec<u8>> {
    let active_blocks: Vec<_> = plan
        .blocks
        .iter()
        .filter(|b| !b.commands.is_empty() && b.coords_mm.len() >= 2)
        .collect();

    let center_x = (plan.bounds.min_x + plan.bounds.max_x) * 0.5;
    let center_y = (plan.bounds.min_y + plan.bounds.max_y) * 0.5;

    let mut out = Vec::with_capacity(plan.total_stitches as usize * 2 + 16);
    let mut cur_x = 0i32;
    let mut cur_y = 0i32;

    for (layer_idx, block) in active_blocks.iter().enumerate() {
        if layer_idx > 0 {
            out.extend_from_slice(&EXP_COLOR_CHANGE);
        }
        let count = block.commands.len().min(block.coords_mm.len() / 2);
        for i in 0..count {
            let x_mm = block.coords_mm[2 * i] as f64;
            let y_mm = block.coords_mm[2 * i + 1] as f64;
            let ix = ((x_mm - center_x + offset_x_mm) * 10.0).round() as i32;
            // Melco/Bernina .EXP uses Y-up coordinates (opposite of design Y-down).
            let iy = -((y_mm - center_y + offset_y_mm) * 10.0).round() as i32;
            let kind = StitchKind::from_u8(block.commands[i]);

            encode_exp_move(ix - cur_x, iy - cur_y, kind, &mut out);
            cur_x = ix;
            cur_y = iy;
        }
    }

    out.extend_from_slice(&EXP_END_RECORD);
    Ok(out)
}

/// Decodes and validates a binary Melco/Bernina `.EXP` buffer.
pub fn parse_and_validate_exp(bytes: &[u8]) -> Result<ParsedExp> {
    if bytes.len() < 2 {
        bail!("EXP buffer too short: {}", bytes.len());
    }
    if bytes.len() % 2 != 0 {
        bail!("EXP buffer length {} is not even", bytes.len());
    }
    if bytes[bytes.len() - 2..] != EXP_END_RECORD {
        bail!(
            "EXP missing end marker [0x80, 0x80], got {:02X?}",
            &bytes[bytes.len() - 2..]
        );
    }

    let body = &bytes[..bytes.len() - 2];
    let mut i = 0usize;
    let mut stitch_count = 0usize;
    let mut jump_count = 0usize;
    let mut color_changes = 0usize;
    let mut moves = Vec::new();

    while i < body.len() {
        let b0 = body[i];
        let b1 = body[i + 1];
        if b0 == EXP_ESCAPE {
            match b1 {
                0x01 => {
                    if i + 4 > body.len() {
                        bail!("truncated EXP color change at byte {i}");
                    }
                    color_changes += 1;
                    i += 4;
                }
                0x04 => {
                    if i + 4 > body.len() {
                        bail!("truncated EXP jump at byte {i}");
                    }
                    let dx = body[i + 2] as i8 as i32;
                    let dy = body[i + 3] as i8 as i32;
                    jump_count += 1;
                    moves.push((dx, dy, StitchKind::Jump));
                    i += 4;
                }
                0x02 => {
                    if i + 4 > body.len() {
                        bail!("truncated EXP explicit stitch at byte {i}");
                    }
                    let dx = body[i + 2] as i8 as i32;
                    let dy = body[i + 3] as i8 as i32;
                    stitch_count += 1;
                    moves.push((dx, dy, StitchKind::Stitch));
                    i += 4;
                }
                0x80 => {
                    bail!("unexpected EXP end marker before end of buffer at byte {i}");
                }
                other => {
                    bail!("unknown EXP escape command 0x80 0x{other:02X} at byte {i}");
                }
            }
        } else {
            let dx = b0 as i8 as i32;
            let dy = b1 as i8 as i32;
            stitch_count += 1;
            moves.push((dx, dy, StitchKind::Stitch));
            i += 2;
        }
    }

    Ok(ParsedExp {
        stitch_count,
        jump_count,
        color_changes,
        moves,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::geometry::Bounds2D;
    use crate::model::stitch_plan::StitchColorBlock;

    #[test]
    fn normal_stitch_roundtrips_full_range_without_escape_byte() {
        for v in -EXP_MAX_STEP..=EXP_MAX_STEP {
            let mut buf = Vec::new();
            encode_exp_move(v, -v, StitchKind::Stitch, &mut buf);
            assert_eq!(buf.len(), 2);
            assert_ne!(buf[0], EXP_ESCAPE);
            buf.extend_from_slice(&EXP_END_RECORD);
            let parsed = parse_and_validate_exp(&buf).expect("parse exp");
            assert_eq!(parsed.stitch_count, 1);
            assert_eq!(parsed.moves[0], (v, -v, StitchKind::Stitch));
        }
    }

    #[test]
    fn long_exp_move_subdivides_within_max_step() {
        let mut buf = Vec::new();
        encode_exp_move(305, -250, StitchKind::Stitch, &mut buf);
        buf.extend_from_slice(&EXP_END_RECORD);
        let parsed = parse_and_validate_exp(&buf).expect("parse subdivided exp");
        assert!(parsed.jump_count >= 2);
        assert_eq!(parsed.stitch_count, 1);
        let mut sum_x = 0;
        let mut sum_y = 0;
        for (dx, dy, _) in &parsed.moves {
            assert!(dx.abs() <= EXP_MAX_STEP);
            assert!(dy.abs() <= EXP_MAX_STEP);
            sum_x += dx;
            sum_y += dy;
        }
        assert_eq!((sum_x, sum_y), (305, -250));
    }

    #[test]
    fn empty_plan_produces_valid_2_byte_exp() {
        let plan = StitchPlan::empty();
        let bytes = export_exp(&plan, "EMPTY", 0.0, 0.0).expect("export empty exp");
        assert_eq!(bytes, vec![0x80, 0x80]);
        let parsed = parse_and_validate_exp(&bytes).expect("validate empty exp");
        assert_eq!(parsed.stitch_count, 0);
        assert_eq!(parsed.jump_count, 0);
        assert_eq!(parsed.color_changes, 0);
    }

    #[test]
    fn multi_color_plan_roundtrips_with_y_up_and_offset() {
        let plan = StitchPlan {
            blocks: vec![
                StitchColorBlock {
                    brother_index: 58,
                    brother_name: "Harvest Gold".to_string(),
                    color_r: 255,
                    color_g: 217,
                    color_b: 17,
                    object_ids: vec!["a".to_string()],
                    coords_mm: vec![0.0, 0.0, 10.0, 0.0, 10.0, 10.0],
                    commands: vec![
                        StitchKind::Jump as u8,
                        StitchKind::Stitch as u8,
                        StitchKind::Stitch as u8,
                    ],
                    stitch_count: 2,
                    jump_count: 1,
                    trim_count: 0,
                },
                StitchColorBlock {
                    brother_index: 20,
                    brother_name: "Black".to_string(),
                    color_r: 0,
                    color_g: 0,
                    color_b: 0,
                    object_ids: vec!["b".to_string()],
                    coords_mm: vec![10.0, 10.0, 0.0, 10.0],
                    commands: vec![StitchKind::Trim as u8, StitchKind::Stitch as u8],
                    stitch_count: 1,
                    jump_count: 0,
                    trim_count: 1,
                },
            ],
            total_stitches: 3,
            total_jumps: 1,
            total_trims: 1,
            color_count: 2,
            bounds: Bounds2D {
                min_x: 0.0,
                min_y: 0.0,
                max_x: 10.0,
                max_y: 10.0,
            },
            width_mm: 10.0,
            height_mm: 10.0,
            exceeds_hoop: false,
        };

        let bytes = export_exp(&plan, "MULTI", 2.0, -3.0).expect("export exp");
        let parsed = parse_and_validate_exp(&bytes).expect("validate exp");
        assert_eq!(parsed.color_changes, 1);
        assert_eq!(parsed.stitch_count, 3);
        assert!(parsed.jump_count >= 2);
        // First jump: x = (0 - 5 + 2)*10 = -30, y = -((0 - 5 - 3)*10) = +80.
        assert_eq!(parsed.moves[0], (-30, 80, StitchKind::Jump));
    }
}

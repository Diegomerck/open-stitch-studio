use anyhow::{bail, Result};

use crate::model::palette::by_index;
use crate::model::stitch_plan::{StitchKind, StitchPlan};

/// Fixed 256-byte Singer `.XXX` header length.
pub const XXX_HEADER_LEN: usize = 256;
/// Maximum signed stitch step in `0.1 mm` units before escape command.
pub const XXX_MAX_STEP: i32 = 124;
/// Escape byte introducing Singer `.XXX` control commands.
pub const XXX_ESCAPE: u8 = 0x7F;
/// 4-byte end-of-design marker for Singer `.XXX`.
pub const XXX_END_MARKER: [u8; 4] = [0x7F, 0x7F, 0x02, 0x14];

/// Decoded summary produced by `parse_and_validate_xxx`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ParsedXxx {
    pub stitch_count: usize,
    pub jump_count: usize,
    pub color_changes: usize,
    pub palette_rgb: Vec<(u8, u8, u8)>,
    pub moves: Vec<(i32, i32, StitchKind)>,
}

/// Encodes a single relative `(dx, dy)` move in `0.1 mm` units into `.XXX` bytes.
pub fn encode_xxx_move(dx: i32, dy: i32, kind: StitchKind, out: &mut Vec<u8>) {
    let mut rem_x = dx;
    let mut rem_y = dy;
    while rem_x.abs() > XXX_MAX_STEP || rem_y.abs() > XXX_MAX_STEP {
        let sx = rem_x.clamp(-XXX_MAX_STEP, XXX_MAX_STEP);
        let sy = rem_y.clamp(-XXX_MAX_STEP, XXX_MAX_STEP);
        out.extend_from_slice(&[XXX_ESCAPE, 0x01, sx as i8 as u8, sy as i8 as u8]);
        rem_x -= sx;
        rem_y -= sy;
    }

    match kind {
        StitchKind::Trim => {
            out.extend_from_slice(&[XXX_ESCAPE, 0x03, rem_x as i8 as u8, rem_y as i8 as u8]);
        }
        StitchKind::Jump => {
            out.extend_from_slice(&[XXX_ESCAPE, 0x01, rem_x as i8 as u8, rem_y as i8 as u8]);
        }
        StitchKind::Stitch => {
            out.push(rem_x as i8 as u8);
            out.push(rem_y as i8 as u8);
        }
    }
}

/// Exports a `StitchPlan` to a pure-Rust, WASM-safe Singer `.XXX` binary buffer
/// with 256-byte header, stitch/jump/trim/color-change commands, end marker,
/// and trailing 0RGB palette table (21 × 4 bytes).
pub fn export_xxx(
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

    let mut stitch_bytes = Vec::with_capacity(plan.total_stitches as usize * 2 + 16);
    let mut cur_x = 0i32;
    let mut cur_y = 0i32;
    let mut total_commands = 0u32;

    for (layer_idx, block) in active_blocks.iter().enumerate() {
        if layer_idx > 0 {
            stitch_bytes.extend_from_slice(&[XXX_ESCAPE, 0x08]);
            total_commands += 1;
        }
        let count = block.commands.len().min(block.coords_mm.len() / 2);
        for i in 0..count {
            let x_mm = block.coords_mm[2 * i] as f64;
            let y_mm = block.coords_mm[2 * i + 1] as f64;
            let ix = ((x_mm - center_x + offset_x_mm) * 10.0).round() as i32;
            let iy = -((y_mm - center_y + offset_y_mm) * 10.0).round() as i32;
            let kind = StitchKind::from_u8(block.commands[i]);
            encode_xxx_move(ix - cur_x, iy - cur_y, kind, &mut stitch_bytes);
            cur_x = ix;
            cur_y = iy;
            total_commands += 1;
        }
    }
    stitch_bytes.extend_from_slice(&XXX_END_MARKER);

    let mut header = [0u8; XXX_HEADER_LEN];
    // Total stitch/command count (LE u32 at offset 0x27)
    header[0x27..0x2B].copy_from_slice(&total_commands.to_le_bytes());
    // Color count (LE u16 at offset 0x2B)
    let color_count = active_blocks.len().max(1) as u16;
    header[0x2B..0x2D].copy_from_slice(&color_count.to_le_bytes());

    // Build 21-entry trailing 0RGB palette table (84 bytes)
    let mut palette = Vec::with_capacity(21 * 4);
    for idx in 0..21 {
        if idx < active_blocks.len() {
            let e = by_index(active_blocks[idx].brother_index);
            palette.extend_from_slice(&[0x00, e.r, e.g, e.b]);
        } else {
            palette.extend_from_slice(&[0x00, 0x00, 0x00, 0x00]);
        }
    }

    let mut out = Vec::with_capacity(XXX_HEADER_LEN + stitch_bytes.len() + palette.len());
    out.extend_from_slice(&header);
    out.extend_from_slice(&stitch_bytes);
    out.extend_from_slice(&palette);
    Ok(out)
}

/// Decodes and validates a binary Singer `.XXX` buffer produced by `export_xxx`.
pub fn parse_and_validate_xxx(bytes: &[u8]) -> Result<ParsedXxx> {
    const PALETTE_LEN: usize = 21 * 4;
    if bytes.len() < XXX_HEADER_LEN + XXX_END_MARKER.len() + PALETTE_LEN {
        bail!("XXX buffer too short: {}", bytes.len());
    }
    let body_end = bytes.len() - PALETTE_LEN;
    let body = &bytes[XXX_HEADER_LEN..body_end];
    if body.len() < 4 || body[body.len() - 4..] != XXX_END_MARKER {
        bail!("XXX missing end marker [0x7F, 0x7F, 0x02, 0x14]");
    }

    let stream = &body[..body.len() - 4];
    let mut i = 0usize;
    let mut stitch_count = 0usize;
    let mut jump_count = 0usize;
    let mut color_changes = 0usize;
    let mut moves = Vec::new();

    while i < stream.len() {
        let b0 = stream[i];
        if b0 == XXX_ESCAPE {
            if i + 2 > stream.len() {
                bail!("XXX truncated escape at {i}");
            }
            match stream[i + 1] {
                0x08 => {
                    color_changes += 1;
                    i += 2;
                }
                0x01 | 0x03 => {
                    if i + 4 > stream.len() {
                        bail!("XXX truncated jump/trim at {i}");
                    }
                    let dx = stream[i + 2] as i8 as i32;
                    let dy = stream[i + 3] as i8 as i32;
                    jump_count += 1;
                    moves.push((dx, dy, StitchKind::Jump));
                    i += 4;
                }
                other => bail!("XXX unexpected escape code 0x{other:02X}"),
            }
        } else {
            if i + 2 > stream.len() {
                bail!("XXX truncated stitch at {i}");
            }
            let dx = b0 as i8 as i32;
            let dy = stream[i + 1] as i8 as i32;
            stitch_count += 1;
            moves.push((dx, dy, StitchKind::Stitch));
            i += 2;
        }
    }

    let mut palette_rgb = Vec::with_capacity(21);
    for idx in 0..21 {
        let off = body_end + idx * 4;
        palette_rgb.push((bytes[off + 1], bytes[off + 2], bytes[off + 3]));
    }

    Ok(ParsedXxx {
        stitch_count,
        jump_count,
        color_changes,
        palette_rgb,
        moves,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::geometry::Bounds2D;
    use crate::model::stitch_plan::StitchColorBlock;

    #[test]
    fn empty_plan_produces_valid_xxx() {
        let bytes = export_xxx(&StitchPlan::empty(), "EMPTY", 0.0, 0.0).expect("export xxx");
        let parsed = parse_and_validate_xxx(&bytes).expect("validate xxx");
        assert_eq!(parsed.stitch_count, 0);
        assert_eq!(parsed.color_changes, 0);
    }

    #[test]
    fn multi_color_and_long_moves_roundtrip_xxx() {
        let plan = StitchPlan {
            blocks: vec![
                StitchColorBlock {
                    brother_index: 5,
                    brother_name: "Red".to_string(),
                    color_r: 237,
                    color_g: 23,
                    color_b: 31,
                    object_ids: vec!["a".to_string()],
                    coords_mm: vec![0.0, 0.0, 20.0, 0.0],
                    commands: vec![StitchKind::Jump as u8, StitchKind::Stitch as u8],
                    stitch_count: 1,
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
                    coords_mm: vec![20.0, 0.0, 20.0, 10.0],
                    commands: vec![StitchKind::Trim as u8, StitchKind::Stitch as u8],
                    stitch_count: 1,
                    jump_count: 0,
                    trim_count: 1,
                },
            ],
            total_stitches: 2,
            total_jumps: 1,
            total_trims: 1,
            color_count: 2,
            bounds: Bounds2D {
                min_x: 0.0,
                min_y: 0.0,
                max_x: 20.0,
                max_y: 10.0,
            },
            width_mm: 20.0,
            height_mm: 10.0,
            exceeds_hoop: false,
        };
        let bytes = export_xxx(&plan, "MULTI", 0.0, 0.0).expect("export xxx");
        let parsed = parse_and_validate_xxx(&bytes).expect("validate xxx");
        assert_eq!(parsed.color_changes, 1);
        assert_eq!(parsed.stitch_count, 2);
        assert!(parsed.jump_count >= 2);
    }
}

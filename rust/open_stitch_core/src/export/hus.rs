use anyhow::{bail, Result};

use crate::model::palette::by_index;
use crate::model::stitch_plan::{StitchKind, StitchPlan};

/// Husqvarna Viking `.HUS` header magic constant (`0x00C8AF5B` LE).
pub const HUS_MAGIC: u32 = 0x00C8_AF5B;
/// Fixed header length before color table.
pub const HUS_HEADER_LEN: usize = 42;
/// Attribute byte constants inside `.HUS` command stream.
pub const HUS_CMD_STITCH: u8 = 0x80;
pub const HUS_CMD_JUMP: u8 = 0x81;
pub const HUS_CMD_COLOR_CHANGE: u8 = 0x84;
pub const HUS_CMD_TRIM: u8 = 0x88;
pub const HUS_CMD_END: u8 = 0x90;

/// Simplified canonical 29-color Husqvarna Viking palette RGB entries.
pub const HUS_PALETTE: [(u8, u8, u8); 29] = [
    (0, 0, 0),       // 0 Black
    (0, 0, 255),     // 1 Blue
    (0, 255, 0),     // 2 Light Green
    (255, 0, 0),     // 3 Red
    (255, 0, 255),   // 4 Purple
    (255, 255, 0),   // 5 Yellow
    (128, 128, 128), // 6 Grey
    (51, 154, 255),  // 7 Light Blue
    (0, 128, 0),     // 8 Green
    (255, 128, 0),   // 9 Orange
    (255, 192, 203), // 10 Pink
    (128, 64, 0),    // 11 Brown
    (255, 255, 255), // 12 White
    (0, 0, 128),     // 13 Dark Blue
    (0, 128, 128),   // 14 Teal
    (128, 0, 0),     // 15 Dark Red
    (128, 0, 128),   // 16 Dark Purple
    (204, 153, 0),   // 17 Gold
    (64, 64, 64),    // 18 Dark Grey
    (173, 216, 230), // 19 Ice Blue
    (144, 238, 144), // 20 Mint
    (255, 99, 71),   // 21 Coral
    (218, 112, 214), // 22 Orchid
    (240, 230, 140), // 23 Khaki
    (192, 192, 192), // 24 Silver
    (255, 218, 185), // 25 Peach
    (160, 82, 45),   // 26 Sienna
    (85, 107, 47),   // 27 Olive
    (245, 245, 220), // 28 Cream
];

/// Decoded summary produced by `parse_and_validate_hus`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ParsedHus {
    pub stitch_count: usize,
    pub jump_count: usize,
    pub color_count: usize,
    pub color_indices: Vec<u16>,
    pub moves: Vec<(i32, i32, StitchKind)>,
}

/// Maps an RGB color to the nearest Husqvarna palette index (`0..=28`).
pub fn nearest_hus_color(r: u8, g: u8, b: u8) -> u16 {
    let mut best = 0u16;
    let mut best_d = u32::MAX;
    for (i, &(pr, pg, pb)) in HUS_PALETTE.iter().enumerate() {
        let dr = r as i32 - pr as i32;
        let dg = g as i32 - pg as i32;
        let db = b as i32 - pb as i32;
        let d = (dr * dr + dg * dg + db * db) as u32;
        if d < best_d {
            best_d = d;
            best = i as u16;
        }
    }
    best
}

/// Exports a `StitchPlan` to a pure-Rust, WASM-safe Husqvarna Viking `.HUS`
/// binary buffer containing magic `0x00C8AF5B`, stitch/color counts, hoop
/// extents, Husqvarna color index table, and attribute/X/Y delta streams.
pub fn export_hus(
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

    let mut color_indices = Vec::with_capacity(active_blocks.len().max(1));
    if active_blocks.is_empty() {
        color_indices.push(0u16);
    } else {
        for b in &active_blocks {
            let e = by_index(b.brother_index);
            color_indices.push(nearest_hus_color(e.r, e.g, e.b));
        }
    }

    let mut attrs = Vec::new();
    let mut xs = Vec::new();
    let mut ys = Vec::new();
    let mut cur_x = 0i32;
    let mut cur_y = 0i32;
    let mut min_x = 0i32;
    let mut max_x = 0i32;
    let mut min_y = 0i32;
    let mut max_y = 0i32;

    for (layer_idx, block) in active_blocks.iter().enumerate() {
        if layer_idx > 0 {
            attrs.push(HUS_CMD_COLOR_CHANGE);
            xs.push(0i8 as u8);
            ys.push(0i8 as u8);
        }
        let count = block.commands.len().min(block.coords_mm.len() / 2);
        for i in 0..count {
            let x_mm = block.coords_mm[2 * i] as f64;
            let y_mm = block.coords_mm[2 * i + 1] as f64;
            let ix = ((x_mm - center_x + offset_x_mm) * 10.0).round() as i32;
            let iy = -((y_mm - center_y + offset_y_mm) * 10.0).round() as i32;
            let kind = StitchKind::from_u8(block.commands[i]);

            let mut rem_x = ix - cur_x;
            let mut rem_y = iy - cur_y;
            while rem_x.abs() > 127 || rem_y.abs() > 127 {
                let sx = rem_x.clamp(-127, 127);
                let sy = rem_y.clamp(-127, 127);
                attrs.push(HUS_CMD_JUMP);
                xs.push(sx as i8 as u8);
                ys.push(sy as i8 as u8);
                rem_x -= sx;
                rem_y -= sy;
            }
            let cmd = match kind {
                StitchKind::Stitch => HUS_CMD_STITCH,
                StitchKind::Jump => HUS_CMD_JUMP,
                StitchKind::Trim => HUS_CMD_TRIM,
            };
            attrs.push(cmd);
            xs.push(rem_x as i8 as u8);
            ys.push(rem_y as i8 as u8);

            cur_x = ix;
            cur_y = iy;
            min_x = min_x.min(cur_x);
            max_x = max_x.max(cur_x);
            min_y = min_y.min(cur_y);
            max_y = max_y.max(cur_y);
        }
    }
    attrs.push(HUS_CMD_END);
    xs.push(0);
    ys.push(0);

    let color_table_bytes = color_indices.len() * 2;
    let attr_offset = (HUS_HEADER_LEN + color_table_bytes) as u32;
    let x_offset = attr_offset + attrs.len() as u32;
    let y_offset = x_offset + xs.len() as u32;

    let mut out = Vec::with_capacity(y_offset as usize + ys.len());
    out.extend_from_slice(&HUS_MAGIC.to_le_bytes()); // 0..4
    out.extend_from_slice(&(attrs.len() as u32).to_le_bytes()); // 4..8
    out.extend_from_slice(&(color_indices.len() as u32).to_le_bytes()); // 8..12
    out.extend_from_slice(&(max_x as i16).to_le_bytes()); // 12..14
    out.extend_from_slice(&(max_y as i16).to_le_bytes()); // 14..16
    out.extend_from_slice(&(min_x as i16).to_le_bytes()); // 16..18
    out.extend_from_slice(&(min_y as i16).to_le_bytes()); // 18..20
    out.extend_from_slice(&attr_offset.to_le_bytes()); // 20..24
    out.extend_from_slice(&x_offset.to_le_bytes()); // 24..28
    out.extend_from_slice(&y_offset.to_le_bytes()); // 28..32
    out.extend_from_slice(&0u32.to_le_bytes()); // 32..36 reserved
    out.extend_from_slice(&0u32.to_le_bytes()); // 36..40 reserved
    out.extend_from_slice(&0u16.to_le_bytes()); // 40..42 reserved

    for idx in &color_indices {
        out.extend_from_slice(&idx.to_le_bytes());
    }
    out.extend_from_slice(&attrs);
    out.extend_from_slice(&xs);
    out.extend_from_slice(&ys);
    Ok(out)
}

/// Decodes and validates a binary `.HUS` buffer generated by `export_hus`.
pub fn parse_and_validate_hus(bytes: &[u8]) -> Result<ParsedHus> {
    if bytes.len() < HUS_HEADER_LEN {
        bail!("HUS buffer too short: {}", bytes.len());
    }
    let magic = u32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]);
    if magic != HUS_MAGIC {
        bail!("HUS invalid magic: 0x{magic:08X}");
    }
    let cmd_count = u32::from_le_bytes([bytes[4], bytes[5], bytes[6], bytes[7]]) as usize;
    let color_count = u32::from_le_bytes([bytes[8], bytes[9], bytes[10], bytes[11]]) as usize;
    let attr_off = u32::from_le_bytes([bytes[20], bytes[21], bytes[22], bytes[23]]) as usize;
    let x_off = u32::from_le_bytes([bytes[24], bytes[25], bytes[26], bytes[27]]) as usize;
    let y_off = u32::from_le_bytes([bytes[28], bytes[29], bytes[30], bytes[31]]) as usize;
    if y_off + cmd_count > bytes.len() {
        bail!("HUS truncated stream data");
    }

    let mut color_indices = Vec::with_capacity(color_count);
    for i in 0..color_count {
        let off = HUS_HEADER_LEN + i * 2;
        if off + 2 > bytes.len() {
            bail!("HUS truncated color table");
        }
        color_indices.push(u16::from_le_bytes([bytes[off], bytes[off + 1]]));
    }

    let mut stitch_count = 0usize;
    let mut jump_count = 0usize;
    let mut moves = Vec::new();
    let mut saw_end = false;

    for i in 0..cmd_count {
        let cmd = bytes[attr_off + i];
        let dx = bytes[x_off + i] as i8 as i32;
        let dy = bytes[y_off + i] as i8 as i32;
        match cmd {
            HUS_CMD_STITCH => {
                stitch_count += 1;
                moves.push((dx, dy, StitchKind::Stitch));
            }
            HUS_CMD_JUMP | HUS_CMD_TRIM => {
                jump_count += 1;
                moves.push((dx, dy, StitchKind::Jump));
            }
            HUS_CMD_COLOR_CHANGE => {}
            HUS_CMD_END => {
                saw_end = true;
                break;
            }
            other => bail!("HUS unknown attribute command 0x{other:02X}"),
        }
    }
    if !saw_end {
        bail!("HUS missing end marker 0x90");
    }

    Ok(ParsedHus {
        stitch_count,
        jump_count,
        color_count,
        color_indices,
        moves,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::geometry::Bounds2D;
    use crate::model::stitch_plan::StitchColorBlock;

    #[test]
    fn empty_plan_produces_valid_hus() {
        let bytes = export_hus(&StitchPlan::empty(), "EMPTY", 0.0, 0.0).expect("export hus");
        let parsed = parse_and_validate_hus(&bytes).expect("validate hus");
        assert_eq!(parsed.stitch_count, 0);
        assert_eq!(parsed.color_count, 1);
    }

    #[test]
    fn multi_color_plan_roundtrips_hus() {
        let plan = StitchPlan {
            blocks: vec![
                StitchColorBlock {
                    brother_index: 5,
                    brother_name: "Red".to_string(),
                    color_r: 237,
                    color_g: 23,
                    color_b: 31,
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
        let bytes = export_hus(&plan, "MULTI", 0.0, 0.0).expect("export hus");
        let parsed = parse_and_validate_hus(&bytes).expect("validate hus");
        assert_eq!(parsed.color_count, 2);
        assert_eq!(parsed.stitch_count, 3);
        assert_eq!(parsed.jump_count, 2);
    }
}

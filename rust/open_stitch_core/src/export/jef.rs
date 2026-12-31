use anyhow::{bail, Result};

use crate::model::palette::by_index;
use crate::model::stitch_plan::{StitchKind, StitchPlan};

/// Base header length before the per-thread color & thread-type tables.
pub const JEF_BASE_HEADER_LEN: usize = 116;
/// Maximum signed stitch/jump delta per `.JEF` command (0.1 mm units).
///
/// Must stay within `[-127, 127]` because `-128` (`0x80`) is the escape prefix.
pub const JEF_MAX_STEP: i32 = 127;
/// Standard Janome thread-type constant stored in the `.JEF` header table.
pub const JEF_THREAD_TYPE_STANDARD: u32 = 0x0000_000D;
/// Deterministic, WASM-safe 14-byte ASCII timestamp (`YYYYMMDDHHMMSS`).
pub const JEF_TIMESTAMP_ASCII: &[u8; 14] = b"20260101000000";

/// Standard Janome JEF thread palette (`code 1..=78`, RGB).
pub const JEF_PALETTE: [(u32, u8, u8, u8); 78] = [
    (1, 0, 0, 0),         // Black
    (2, 255, 255, 255),   // White
    (3, 255, 255, 23),    // Sunflower
    (4, 250, 160, 96),    // Orange Tint
    (5, 92, 118, 73),     // Olive Green
    (6, 64, 192, 48),     // Green
    (7, 101, 194, 200),   // Sky
    (8, 172, 128, 190),   // Purple
    (9, 245, 188, 203),   // Pink
    (10, 255, 0, 0),      // Red
    (11, 192, 128, 0),    // Brown
    (12, 0, 0, 240),      // Blue
    (13, 228, 195, 93),   // Gold
    (14, 165, 42, 42),    // Dark Brown
    (15, 213, 176, 212),  // Pale Violet
    (16, 252, 242, 148),  // Pale Yellow
    (17, 240, 208, 192),  // Pale Pink
    (18, 255, 192, 0),    // Peach
    (19, 201, 164, 128),  // Beige
    (20, 155, 61, 75),    // Wine Red
    (21, 160, 184, 204),  // Pale Sky
    (22, 127, 194, 28),   // Yellow Green
    (23, 185, 185, 185),  // Silver Gray
    (24, 160, 160, 160),  // Gray
    (25, 152, 214, 189),  // Pale Aqua
    (26, 184, 240, 240),  // Baby Blue
    (27, 54, 139, 160),   // Powder Blue
    (28, 79, 131, 171),   // Bright Blue
    (29, 56, 108, 174),   // Slate Blue
    (30, 83, 114, 124),   // Dark Gray
    (31, 224, 255, 255),  // Light Blue
    (32, 232, 218, 205),  // Cream
    (33, 225, 205, 180),  // Ivory
    (34, 240, 160, 192),  // Salmon Pink
    (35, 232, 120, 160),  // Coral
    (36, 220, 48, 84),    // Burnt Rose
    (37, 255, 110, 0),    // Tangerine
    (38, 255, 148, 0),    // Pumpkin
    (39, 255, 192, 48),   // Marigold
    (40, 255, 230, 48),   // Canary Yellow
    (41, 232, 244, 112),  // Lemon Yellow
    (42, 192, 232, 96),   // Lime
    (43, 120, 198, 96),   // Mint
    (44, 48, 150, 72),    // Emerald
    (45, 0, 100, 60),     // Deep Green
    (46, 0, 68, 36),      // Forest Green
    (47, 48, 108, 84),    // Pine
    (48, 0, 132, 132),    // Teal
    (49, 48, 176, 176),   // Turquoise
    (50, 16, 84, 164),    // Royal Blue
    (51, 14, 32, 120),    // Navy Blue
    (52, 44, 52, 132),    // Midnight Blue
    (53, 88, 96, 176),    // Periwinkle
    (54, 120, 100, 180),  // Lavender
    (55, 112, 48, 160),   // Violet
    (56, 100, 16, 112),   // Royal Purple
    (57, 160, 32, 132),   // Magenta
    (58, 212, 64, 136),   // Dark Fuchsia
    (59, 244, 72, 140),   // Deep Rose
    (60, 196, 20, 52),    // Carmine
    (61, 136, 16, 36),    // Burgundy
    (62, 180, 64, 24),    // Rust
    (63, 208, 92, 24),    // Clay Brown
    (64, 168, 116, 48),   // Light Brown
    (65, 136, 92, 44),    // Saddle Brown
    (66, 92, 56, 24),     // Chestnut
    (67, 56, 28, 12),     // Dark Chocolate
    (68, 100, 92, 64),    // Khaki
    (69, 132, 120, 80),   // Brass
    (70, 184, 152, 48),   // Antique Gold
    (71, 240, 208, 48),   // Harvest Gold
    (72, 240, 180, 180),  // Flesh Pink
    (73, 208, 144, 144),  // Dusty Rose
    (74, 88, 92, 92),     // Pewter
    (75, 48, 52, 56),     // Charcoal
    (76, 132, 144, 168),  // Blue Gray
    (77, 192, 196, 192),  // Warm Gray
    (78, 255, 224, 176),  // Cream Yellow
];

/// Decoded summary produced by `parse_and_validate_jef`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ParsedJef {
    pub stitch_offset: usize,
    pub thread_count: usize,
    pub point_count: usize,
    pub hoop_code: u32,
    pub color_ids: Vec<u32>,
    pub thread_types: Vec<u32>,
    pub stitch_count: usize,
    pub jump_count: usize,
    pub color_changes: usize,
    pub moves: Vec<(i32, i32, StitchKind)>,
}

/// Maps an RGB color to the nearest Janome `.JEF` palette code (`1..=78`)
/// using perceptual redmean distance matching `model::palette`.
pub fn nearest_jef_color(r: u8, g: u8, b: u8) -> u32 {
    if let Some(&(code, _, _, _)) = JEF_PALETTE
        .iter()
        .find(|&&(_, pr, pg, pb)| pr == r && pg == g && pb == b)
    {
        return code;
    }

    let cr = r as f64;
    let cg = g as f64;
    let cb = b as f64;
    let mut best_code = 1u32;
    let mut best_dist = f64::INFINITY;

    for &(code, pr, pg, pb) in &JEF_PALETTE {
        let er = pr as f64;
        let eg = pg as f64;
        let eb = pb as f64;
        let r_mean = (cr + er) * 0.5;
        let dr = cr - er;
        let dg = cg - eg;
        let db = cb - eb;
        let dist = (2.0 + r_mean / 256.0) * dr * dr
            + 4.0 * dg * dg
            + (2.0 + (255.0 - r_mean) / 256.0) * db * db;
        if dist < best_dist {
            best_dist = dist;
            best_code = code;
        }
    }

    best_code
}

/// Encodes a relative `(dx, dy)` move into `.JEF` 2-byte stitch or 4-byte
/// `0x80 0x02 dx dy` jump/trim commands, clamping steps to `[-127, 127]` so
/// `-128` (`0x80`) is never emitted as a raw stitch delta.
pub fn encode_jef_move(dx: i32, dy: i32, kind: StitchKind, out: &mut Vec<u8>) {
    if kind == StitchKind::Trim {
        out.extend_from_slice(&[0x80, 0x02, 0x00, 0x00]);
        if dx == 0 && dy == 0 {
            return;
        }
    }

    let mut rem_x = dx;
    let mut rem_y = dy;

    while rem_x.abs() > JEF_MAX_STEP || rem_y.abs() > JEF_MAX_STEP {
        let step_x = rem_x.clamp(-JEF_MAX_STEP, JEF_MAX_STEP);
        let step_y = rem_y.clamp(-JEF_MAX_STEP, JEF_MAX_STEP);
        out.push(0x80);
        out.push(0x02);
        out.push(step_x as i8 as u8);
        out.push(step_y as i8 as u8);
        rem_x -= step_x;
        rem_y -= step_y;
    }

    match kind {
        StitchKind::Stitch => {
            out.push(rem_x as i8 as u8);
            out.push(rem_y as i8 as u8);
        }
        StitchKind::Jump | StitchKind::Trim => {
            out.push(0x80);
            out.push(0x02);
            out.push(rem_x as i8 as u8);
            out.push(rem_y as i8 as u8);
        }
    }
}

fn select_hoop_code(ext_left: i32, ext_top: i32, ext_right: i32, ext_bottom: i32) -> u32 {
    let width = ext_left + ext_right;
    let height = ext_top + ext_bottom;
    if width <= 500 && height <= 500 {
        1 // Hoop C (50 x 50 mm)
    } else if width <= 1100 && height <= 1100 {
        0 // Hoop A (110 x 110 mm / 126 x 110 mm)
    } else if width <= 1400 && height <= 2000 {
        2 // Hoop B (140 x 200 mm)
    } else {
        4 // Hoop D (200 x 200 mm)
    }
}

fn write_hoop_margins(
    out: &mut Vec<u8>,
    half_w: i32,
    half_h: i32,
    ext_left: i32,
    ext_top: i32,
    ext_right: i32,
    ext_bottom: i32,
) {
    let left = half_w - ext_left;
    let top = half_h - ext_top;
    let right = half_w - ext_right;
    let bottom = half_h - ext_bottom;
    let values = if left >= 0 && top >= 0 && right >= 0 && bottom >= 0 {
        [left, top, right, bottom]
    } else {
        [-1, -1, -1, -1]
    };
    for v in values {
        out.extend_from_slice(&v.to_le_bytes());
    }
}

/// Exports a `StitchPlan` to a binary Janome `.JEF` buffer with full header,
/// Brother-to-JEF thread table, 2-byte signed stitch deltas, `0x80` escape
/// commands for jumps/color changes, and trailing `[0x80, 0x10]` end marker.
/// Pure Rust and 100% WASM-safe.
pub fn export_jef(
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

    let color_ids: Vec<u32> = if active_blocks.is_empty() {
        vec![1] // Black fallback
    } else {
        active_blocks
            .iter()
            .map(|b| {
                let entry = by_index(b.brother_index);
                nearest_jef_color(entry.r, entry.g, entry.b)
            })
            .collect()
    };

    let center_x = (plan.bounds.min_x + plan.bounds.max_x) * 0.5;
    let center_y = (plan.bounds.min_y + plan.bounds.max_y) * 0.5;

    let mut stitch_bytes = Vec::new();
    let mut cur_x = 0i32;
    let mut cur_y = 0i32;
    let mut min_x = 0i32;
    let mut max_x = 0i32;
    let mut min_y = 0i32;
    let mut max_y = 0i32;

    for (layer_idx, block) in active_blocks.iter().enumerate() {
        if layer_idx > 0 {
            // Color change escape.
            stitch_bytes.push(0x80);
            stitch_bytes.push(0x01);
        }
        let count = block.commands.len().min(block.coords_mm.len() / 2);
        for i in 0..count {
            let x_mm = block.coords_mm[2 * i] as f64;
            let y_mm = block.coords_mm[2 * i + 1] as f64;
            let ix = ((x_mm - center_x + offset_x_mm) * 10.0).round() as i32;
            // Janome .JEF uses Y-up coordinates (opposite of design/PES Y-down).
            let iy = -((y_mm - center_y + offset_y_mm) * 10.0).round() as i32;
            let kind = StitchKind::from_u8(block.commands[i]);

            encode_jef_move(ix - cur_x, iy - cur_y, kind, &mut stitch_bytes);
            cur_x = ix;
            cur_y = iy;

            min_x = min_x.min(cur_x);
            max_x = max_x.max(cur_x);
            min_y = min_y.min(cur_y);
            max_y = max_y.max(cur_y);
        }
    }

    // End-of-pattern marker.
    stitch_bytes.push(0x80);
    stitch_bytes.push(0x10);

    let thread_count = color_ids.len();
    let stitch_offset = (JEF_BASE_HEADER_LEN + 8 * thread_count) as u32;
    let point_count = (stitch_bytes.len() / 2) as u32;

    let ext_left = (-min_x).max(0);
    let ext_top = max_y.max(0);
    let ext_right = max_x.max(0);
    let ext_bottom = (-min_y).max(0);
    let hoop_code = select_hoop_code(ext_left, ext_top, ext_right, ext_bottom);

    let mut out = Vec::with_capacity(stitch_offset as usize + stitch_bytes.len());

    // 0..4: stitch_offset
    out.extend_from_slice(&stitch_offset.to_le_bytes());
    // 4..8: flags
    out.extend_from_slice(&0x0000_0014u32.to_le_bytes());
    // 8..22: deterministic ASCII timestamp (14 bytes)
    out.extend_from_slice(JEF_TIMESTAMP_ASCII);
    // 22..24: padding
    out.extend_from_slice(&[0x00, 0x00]);
    // 24..28: thread_count
    out.extend_from_slice(&(thread_count as u32).to_le_bytes());
    // 28..32: point_count (stitch byte pairs)
    out.extend_from_slice(&point_count.to_le_bytes());
    // 32..36: hoop_code
    out.extend_from_slice(&hoop_code.to_le_bytes());
    // 36..52: extents [left, top, right, bottom]
    out.extend_from_slice(&(ext_left as u32).to_le_bytes());
    out.extend_from_slice(&(ext_top as u32).to_le_bytes());
    out.extend_from_slice(&(ext_right as u32).to_le_bytes());
    out.extend_from_slice(&(ext_bottom as u32).to_le_bytes());
    // 52..116: margins for 4 standard Janome hoops (64 bytes)
    write_hoop_margins(&mut out, 550, 550, ext_left, ext_top, ext_right, ext_bottom);
    write_hoop_margins(&mut out, 250, 250, ext_left, ext_top, ext_right, ext_bottom);
    write_hoop_margins(&mut out, 700, 1000, ext_left, ext_top, ext_right, ext_bottom);
    write_hoop_margins(&mut out, 1000, 1000, ext_left, ext_top, ext_right, ext_bottom);

    debug_assert_eq!(out.len(), JEF_BASE_HEADER_LEN);

    // 116 .. 116 + 4*N: JEF color IDs
    for &cid in &color_ids {
        out.extend_from_slice(&cid.to_le_bytes());
    }
    // 116 + 4*N .. 116 + 8*N: thread types
    for _ in 0..thread_count {
        out.extend_from_slice(&JEF_THREAD_TYPE_STANDARD.to_le_bytes());
    }

    debug_assert_eq!(out.len(), stitch_offset as usize);

    // Stitch body
    out.extend_from_slice(&stitch_bytes);
    Ok(out)
}

/// Decodes and validates a binary Janome `.JEF` buffer against format invariants.
pub fn parse_and_validate_jef(bytes: &[u8]) -> Result<ParsedJef> {
    if bytes.len() < JEF_BASE_HEADER_LEN + 2 {
        bail!("JEF buffer too short: {}", bytes.len());
    }

    let read_u32 = |off: usize| -> u32 {
        u32::from_le_bytes([bytes[off], bytes[off + 1], bytes[off + 2], bytes[off + 3]])
    };

    let stitch_offset = read_u32(0) as usize;
    let thread_count = read_u32(24) as usize;
    let point_count = read_u32(28) as usize;
    let hoop_code = read_u32(32);

    let expected_offset = JEF_BASE_HEADER_LEN + 8 * thread_count;
    if stitch_offset != expected_offset {
        bail!("JEF stitch_offset mismatch: expected {expected_offset}, got {stitch_offset}");
    }
    if hoop_code > 4 {
        bail!("invalid JEF hoop code: {hoop_code}");
    }
    if stitch_offset + 2 > bytes.len() {
        bail!("JEF stitch body missing");
    }

    let mut color_ids = Vec::with_capacity(thread_count);
    let mut thread_types = Vec::with_capacity(thread_count);
    for i in 0..thread_count {
        let cid = read_u32(JEF_BASE_HEADER_LEN + 4 * i);
        if !(1..=78).contains(&cid) {
            bail!("JEF color ID out of range 1..=78: {cid}");
        }
        color_ids.push(cid);

        let ttype = read_u32(JEF_BASE_HEADER_LEN + 4 * thread_count + 4 * i);
        if ttype != JEF_THREAD_TYPE_STANDARD {
            bail!("unexpected JEF thread type at index {i}: {ttype}");
        }
        thread_types.push(ttype);
    }

    let body = &bytes[stitch_offset..];
    if body.len() % 2 != 0 {
        bail!("JEF stitch body length {} is not even", body.len());
    }
    if point_count != body.len() / 2 {
        bail!(
            "JEF point_count mismatch: header={point_count}, actual={}",
            body.len() / 2
        );
    }

    let mut pos = 0usize;
    let mut stitch_count = 0usize;
    let mut jump_count = 0usize;
    let mut color_changes = 0usize;
    let mut moves = Vec::new();
    let mut found_end = false;

    while pos + 1 < body.len() {
        let b0 = body[pos];
        let b1 = body[pos + 1];
        if b0 == 0x80 {
            match b1 {
                0x01 => {
                    color_changes += 1;
                    pos += 2;
                }
                0x02 => {
                    if pos + 3 >= body.len() {
                        bail!("truncated JEF jump command at body offset {pos}");
                    }
                    let dx = body[pos + 2] as i8 as i32;
                    let dy = body[pos + 3] as i8 as i32;
                    jump_count += 1;
                    moves.push((dx, dy, StitchKind::Jump));
                    pos += 4;
                }
                0x10 => {
                    pos += 2;
                    found_end = true;
                    break;
                }
                other => bail!("unknown JEF escape command 0x80 0x{other:02X}"),
            }
        } else {
            let dx = b0 as i8 as i32;
            let dy = b1 as i8 as i32;
            if dx == -128 {
                bail!("illegal JEF raw delta -128 (0x80)");
            }
            stitch_count += 1;
            moves.push((dx, dy, StitchKind::Stitch));
            pos += 2;
        }
    }

    if !found_end {
        bail!("JEF missing end marker [0x80, 0x10]");
    }
    if pos != body.len() {
        bail!("JEF has {} trailing bytes after end marker", body.len() - pos);
    }

    Ok(ParsedJef {
        stitch_offset,
        thread_count,
        point_count,
        hoop_code,
        color_ids,
        thread_types,
        stitch_count,
        jump_count,
        color_changes,
        moves,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::palette::BROTHER_PALETTE;

    #[test]
    fn brother_palette_maps_cleanly_to_jef_codes() {
        assert_eq!(nearest_jef_color(0, 0, 0), 1); // Black
        assert_eq!(nearest_jef_color(255, 255, 255), 2); // White
        for entry in &BROTHER_PALETTE {
            let code = nearest_jef_color(entry.r, entry.g, entry.b);
            assert!(
                (1..=78).contains(&code),
                "Brother #{} ({}) mapped to invalid JEF code {code}",
                entry.index,
                entry.name
            );
        }
    }

    #[test]
    fn long_jef_move_subdivides_and_never_emits_minus_128() {
        let mut buf = Vec::new();
        encode_jef_move(300, -300, StitchKind::Stitch, &mut buf);
        let mut pos = 0;
        let mut sum_x = 0;
        let mut sum_y = 0;
        let mut jumps = 0;
        let mut stitches = 0;
        while pos + 1 < buf.len() {
            if buf[pos] == 0x80 && buf[pos + 1] == 0x02 {
                let dx = buf[pos + 2] as i8 as i32;
                let dy = buf[pos + 3] as i8 as i32;
                assert!(dx.abs() <= JEF_MAX_STEP);
                assert!(dy.abs() <= JEF_MAX_STEP);
                sum_x += dx;
                sum_y += dy;
                jumps += 1;
                pos += 4;
            } else {
                let dx = buf[pos] as i8 as i32;
                let dy = buf[pos + 1] as i8 as i32;
                assert_ne!(dx, -128);
                assert!(dx.abs() <= JEF_MAX_STEP);
                assert!(dy.abs() <= JEF_MAX_STEP);
                sum_x += dx;
                sum_y += dy;
                stitches += 1;
                pos += 2;
            }
        }
        assert_eq!((sum_x, sum_y), (300, -300));
        assert!(jumps >= 2);
        assert_eq!(stitches, 1);
    }

    #[test]
    fn empty_plan_produces_valid_jef() {
        let plan = StitchPlan::empty();
        let bytes = export_jef(&plan, "Empty", 0.0, 0.0).expect("export empty jef");
        let parsed = parse_and_validate_jef(&bytes).expect("validate empty jef");
        assert_eq!(parsed.stitch_offset, 124);
        assert_eq!(parsed.thread_count, 1);
        assert_eq!(parsed.color_ids, vec![1]);
        assert_eq!(parsed.stitch_count, 0);
        assert_eq!(parsed.color_changes, 0);
        assert_eq!(&bytes[bytes.len() - 2..], &[0x80, 0x10]);
    }
}

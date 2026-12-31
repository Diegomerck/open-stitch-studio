use anyhow::{bail, Result};

use crate::export::pes::sanitize_label_bytes;
use crate::model::stitch_plan::{StitchKind, StitchPlan};

/// Fixed byte length of the Tajima `.DST` ASCII header.
pub const DST_HEADER_LEN: usize = 512;
/// Maximum signed delta per `.DST` stitch/jump record (12.1 mm in 0.1 mm units).
pub const DST_MAX_STEP: i32 = 121;
/// 3-byte Tajima color change command.
pub const DST_COLOR_CHANGE: [u8; 3] = [0x00, 0x00, 0xC3];
/// 3-byte Tajima end-of-pattern command.
pub const DST_END_RECORD: [u8; 3] = [0x00, 0x00, 0xF3];

/// Decoded summary produced by `parse_and_validate_dst`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ParsedDst {
    pub label: String,
    pub header_stitch_count: usize,
    pub header_color_changes: usize,
    pub plus_x: i32,
    pub minus_x: i32,
    pub plus_y: i32,
    pub minus_y: i32,
    pub stitch_count: usize,
    pub jump_count: usize,
    pub color_changes: usize,
    pub record_count: usize,
    pub moves: Vec<(i32, i32, StitchKind)>,
}

/// Decomposes a signed integer in `-121..=121` into balanced ternary digits
/// `(d81, d27, d9, d3, d1)` where each digit is in `{-1, 0, +1}`.
#[inline]
fn to_balanced_ternary(v: i32) -> (i32, i32, i32, i32, i32) {
    let mut rem = v.clamp(-DST_MAX_STEP, DST_MAX_STEP);
    let d81 = if rem > 40 {
        rem -= 81;
        1
    } else if rem < -40 {
        rem += 81;
        -1
    } else {
        0
    };
    let d27 = if rem > 13 {
        rem -= 27;
        1
    } else if rem < -13 {
        rem += 27;
        -1
    } else {
        0
    };
    let d9 = if rem > 4 {
        rem -= 9;
        1
    } else if rem < -4 {
        rem += 9;
        -1
    } else {
        0
    };
    let d3 = if rem > 1 {
        rem -= 3;
        1
    } else if rem < -1 {
        rem += 3;
        -1
    } else {
        0
    };
    let d1 = rem;
    (d81, d27, d9, d3, d1)
}

/// Encodes a single relative `(dx, dy)` step (in 0.1 mm units, clamped to
/// `[-121, 121]`) into a 3-byte Tajima `.DST` balanced-ternary record.
pub fn encode_dst_record(dx: i32, dy: i32, is_jump: bool) -> [u8; 3] {
    let (x81, x27, x9, x3, x1) = to_balanced_ternary(dx);
    let (y81, y27, y9, y3, y1) = to_balanced_ternary(dy);

    let mut b0 = 0u8;
    let mut b1 = 0u8;
    let mut b2 = if is_jump { 0x83u8 } else { 0x03u8 };

    // X bits
    if x1 == 1 {
        b0 |= 0x01;
    } else if x1 == -1 {
        b0 |= 0x02;
    }
    if x3 == 1 {
        b1 |= 0x01;
    } else if x3 == -1 {
        b1 |= 0x02;
    }
    if x9 == 1 {
        b0 |= 0x04;
    } else if x9 == -1 {
        b0 |= 0x08;
    }
    if x27 == 1 {
        b1 |= 0x04;
    } else if x27 == -1 {
        b1 |= 0x08;
    }
    if x81 == 1 {
        b2 |= 0x04;
    } else if x81 == -1 {
        b2 |= 0x08;
    }

    // Y bits
    if y1 == 1 {
        b0 |= 0x80;
    } else if y1 == -1 {
        b0 |= 0x40;
    }
    if y3 == 1 {
        b1 |= 0x80;
    } else if y3 == -1 {
        b1 |= 0x40;
    }
    if y9 == 1 {
        b0 |= 0x20;
    } else if y9 == -1 {
        b0 |= 0x10;
    }
    if y27 == 1 {
        b1 |= 0x20;
    } else if y27 == -1 {
        b1 |= 0x10;
    }
    if y81 == 1 {
        b2 |= 0x20;
    } else if y81 == -1 {
        b2 |= 0x10;
    }

    [b0, b1, b2]
}

/// Decodes a 3-byte Tajima `.DST` stitch/jump record back to `(dx, dy, is_jump)`.
pub fn decode_dst_record(rec: [u8; 3]) -> (i32, i32, bool) {
    let [b0, b1, b2] = rec;
    let mut x = 0i32;
    let mut y = 0i32;

    if (b0 & 0x01) != 0 {
        x += 1;
    }
    if (b0 & 0x02) != 0 {
        x -= 1;
    }
    if (b0 & 0x04) != 0 {
        x += 9;
    }
    if (b0 & 0x08) != 0 {
        x -= 9;
    }
    if (b0 & 0x10) != 0 {
        y -= 9;
    }
    if (b0 & 0x20) != 0 {
        y += 9;
    }
    if (b0 & 0x40) != 0 {
        y -= 1;
    }
    if (b0 & 0x80) != 0 {
        y += 1;
    }

    if (b1 & 0x01) != 0 {
        x += 3;
    }
    if (b1 & 0x02) != 0 {
        x -= 3;
    }
    if (b1 & 0x04) != 0 {
        x += 27;
    }
    if (b1 & 0x08) != 0 {
        x -= 27;
    }
    if (b1 & 0x10) != 0 {
        y -= 27;
    }
    if (b1 & 0x20) != 0 {
        y += 27;
    }
    if (b1 & 0x40) != 0 {
        y -= 3;
    }
    if (b1 & 0x80) != 0 {
        y += 3;
    }

    if (b2 & 0x04) != 0 {
        x += 81;
    }
    if (b2 & 0x08) != 0 {
        x -= 81;
    }
    if (b2 & 0x10) != 0 {
        y -= 81;
    }
    if (b2 & 0x20) != 0 {
        y += 81;
    }

    let is_jump = (b2 & 0x80) != 0;
    (x, y, is_jump)
}

/// Encodes a relative `(dx, dy)` move into one or more 3-byte `.DST` records,
/// subdividing moves exceeding `±121` (12.1 mm) into intermediate jump steps.
pub fn encode_dst_move(dx: i32, dy: i32, kind: StitchKind, out: &mut Vec<u8>) {
    let mut rem_x = dx;
    let mut rem_y = dy;

    while rem_x.abs() > DST_MAX_STEP || rem_y.abs() > DST_MAX_STEP {
        let step_x = rem_x.clamp(-DST_MAX_STEP, DST_MAX_STEP);
        let step_y = rem_y.clamp(-DST_MAX_STEP, DST_MAX_STEP);
        out.extend_from_slice(&encode_dst_record(step_x, step_y, true));
        rem_x -= step_x;
        rem_y -= step_y;
    }

    let is_jump = matches!(kind, StitchKind::Jump | StitchKind::Trim);
    out.extend_from_slice(&encode_dst_record(rem_x, rem_y, is_jump));
}

#[allow(clippy::too_many_arguments)]
fn build_dst_header(
    label: &str,
    record_count: usize,
    color_changes: usize,
    min_x: i32,
    max_x: i32,
    min_y: i32,
    max_y: i32,
    end_x: i32,
    end_y: i32,
) -> [u8; DST_HEADER_LEN] {
    let mut header = [0x20u8; DST_HEADER_LEN];
    let la_bytes = sanitize_label_bytes(label);
    let la_str = std::str::from_utf8(&la_bytes).unwrap_or("OPEN_STITCH     ");

    let ax_sign = if end_x < 0 { '-' } else { '+' };
    let ay_sign = if end_y < 0 { '-' } else { '+' };

    let fields = format!(
        "LA:{la_str}\r\
         ST:{:7}\r\
         CO:{:3}\r\
         +X:{:5}\r\
         -X:{:5}\r\
         +Y:{:5}\r\
         -Y:{:5}\r\
         AX:{ax_sign}{:5}\r\
         AY:{ay_sign}{:5}\r\
         MX:+    0\r\
         MY:+    0\r\
         PD:******\r",
        record_count.min(9_999_999),
        color_changes.min(999),
        max_x.max(0).min(99_999),
        (-min_x).max(0).min(99_999),
        max_y.max(0).min(99_999),
        (-min_y).max(0).min(99_999),
        end_x.abs().min(99_999),
        end_y.abs().min(99_999),
    );

    let bytes = fields.as_bytes();
    let copy_len = bytes.len().min(DST_HEADER_LEN - 1);
    header[..copy_len].copy_from_slice(&bytes[..copy_len]);
    header[copy_len] = 0x1A;
    header
}

/// Exports a `StitchPlan` to a binary Tajima `.DST` buffer with a 512-byte ASCII
/// header, balanced-ternary 3-byte stitch records, color-change markers, and
/// trailing `[0x00, 0x00, 0xF3]` end record. Pure Rust and 100% WASM-safe.
pub fn export_dst(
    plan: &StitchPlan,
    label: &str,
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

    let mut stitch_bytes = Vec::new();
    let mut cur_x = 0i32;
    let mut cur_y = 0i32;
    let mut min_x = 0i32;
    let mut max_x = 0i32;
    let mut min_y = 0i32;
    let mut max_y = 0i32;
    let mut color_changes = 0usize;

    for (layer_idx, block) in active_blocks.iter().enumerate() {
        if layer_idx > 0 {
            stitch_bytes.extend_from_slice(&DST_COLOR_CHANGE);
            color_changes += 1;
        }
        let count = block.commands.len().min(block.coords_mm.len() / 2);
        for i in 0..count {
            let x_mm = block.coords_mm[2 * i] as f64;
            let y_mm = block.coords_mm[2 * i + 1] as f64;
            let ix = ((x_mm - center_x + offset_x_mm) * 10.0).round() as i32;
            // Tajima .DST uses Y-up coordinates (opposite of design/PES Y-down).
            let iy = -((y_mm - center_y + offset_y_mm) * 10.0).round() as i32;
            let kind = StitchKind::from_u8(block.commands[i]);

            encode_dst_move(ix - cur_x, iy - cur_y, kind, &mut stitch_bytes);
            cur_x = ix;
            cur_y = iy;

            min_x = min_x.min(cur_x);
            max_x = max_x.max(cur_x);
            min_y = min_y.min(cur_y);
            max_y = max_y.max(cur_y);
        }
    }

    let record_count = stitch_bytes.len() / 3;
    stitch_bytes.extend_from_slice(&DST_END_RECORD);

    let header = build_dst_header(
        label,
        record_count,
        color_changes,
        min_x,
        max_x,
        min_y,
        max_y,
        cur_x,
        cur_y,
    );

    let mut out = Vec::with_capacity(DST_HEADER_LEN + stitch_bytes.len());
    out.extend_from_slice(&header);
    out.extend_from_slice(&stitch_bytes);
    Ok(out)
}

fn parse_header_field<'a>(header_text: &'a str, prefix: &str) -> Result<&'a str> {
    for part in header_text.split('\r') {
        if let Some(val) = part.strip_prefix(prefix) {
            return Ok(val);
        }
    }
    bail!("missing DST header field {prefix}");
}

/// Decodes and validates a binary Tajima `.DST` buffer against header and record invariants.
pub fn parse_and_validate_dst(bytes: &[u8]) -> Result<ParsedDst> {
    if bytes.len() < DST_HEADER_LEN + 3 {
        bail!("DST buffer too short: {}", bytes.len());
    }
    if (bytes.len() - DST_HEADER_LEN) % 3 != 0 {
        bail!(
            "DST stitch body length {} is not a multiple of 3",
            bytes.len() - DST_HEADER_LEN
        );
    }

    let header = &bytes[..DST_HEADER_LEN];
    if !header.contains(&0x1A) {
        bail!("missing 0x1A terminator inside DST header");
    }
    let eof_pos = header.iter().position(|&b| b == 0x1A).unwrap();
    let header_text = std::str::from_utf8(&header[..eof_pos])?;

    let label = parse_header_field(header_text, "LA:")?.to_string();
    let header_stitch_count: usize = parse_header_field(header_text, "ST:")?.trim().parse()?;
    let header_color_changes: usize = parse_header_field(header_text, "CO:")?.trim().parse()?;
    let plus_x: i32 = parse_header_field(header_text, "+X:")?.trim().parse()?;
    let minus_x: i32 = parse_header_field(header_text, "-X:")?.trim().parse()?;
    let plus_y: i32 = parse_header_field(header_text, "+Y:")?.trim().parse()?;
    let minus_y: i32 = parse_header_field(header_text, "-Y:")?.trim().parse()?;

    let body = &bytes[DST_HEADER_LEN..];
    let total_records = body.len() / 3;
    let end_rec = [body[body.len() - 3], body[body.len() - 2], body[body.len() - 1]];
    if end_rec != DST_END_RECORD {
        bail!("DST missing end marker [0x00, 0x00, 0xF3], got {end_rec:02X?}");
    }

    let record_count = total_records - 1;
    let mut stitch_count = 0usize;
    let mut jump_count = 0usize;
    let mut color_changes = 0usize;
    let mut moves = Vec::with_capacity(record_count);

    for i in 0..record_count {
        let base = i * 3;
        let rec = [body[base], body[base + 1], body[base + 2]];
        if rec == DST_COLOR_CHANGE {
            color_changes += 1;
            continue;
        }
        if (rec[2] & 0x03) != 0x03 {
            bail!("DST record {i} missing base control bits 0x03: {rec:02X?}");
        }
        let (dx, dy, is_jump) = decode_dst_record(rec);
        if is_jump {
            jump_count += 1;
            moves.push((dx, dy, StitchKind::Jump));
        } else {
            stitch_count += 1;
            moves.push((dx, dy, StitchKind::Stitch));
        }
    }

    if header_stitch_count != record_count {
        bail!(
            "DST ST header mismatch: header={header_stitch_count}, actual={record_count}"
        );
    }
    if header_color_changes != color_changes {
        bail!(
            "DST CO header mismatch: header={header_color_changes}, actual={color_changes}"
        );
    }

    Ok(ParsedDst {
        label,
        header_stitch_count,
        header_color_changes,
        plus_x,
        minus_x,
        plus_y,
        minus_y,
        stitch_count,
        jump_count,
        color_changes,
        record_count,
        moves,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn balanced_ternary_roundtrips_full_range() {
        for v in -DST_MAX_STEP..=DST_MAX_STEP {
            let rx = encode_dst_record(v, 0, false);
            assert_eq!(decode_dst_record(rx), (v, 0, false));

            let ry = encode_dst_record(0, v, true);
            assert_eq!(decode_dst_record(ry), (0, v, true));

            let rd = encode_dst_record(v, -v, v % 2 == 0);
            assert_eq!(decode_dst_record(rd), (v, -v, v % 2 == 0));
        }
    }

    #[test]
    fn long_dst_move_subdivides_within_max_step() {
        let mut buf = Vec::new();
        encode_dst_move(305, -250, StitchKind::Stitch, &mut buf);
        assert_eq!(buf.len() % 3, 0);
        let n = buf.len() / 3;
        assert!(n >= 3);

        let mut sum_x = 0;
        let mut sum_y = 0;
        for i in 0..n {
            let rec = [buf[3 * i], buf[3 * i + 1], buf[3 * i + 2]];
            let (dx, dy, is_jump) = decode_dst_record(rec);
            assert!(dx.abs() <= DST_MAX_STEP);
            assert!(dy.abs() <= DST_MAX_STEP);
            if i < n - 1 {
                assert!(is_jump, "intermediate subdivided step must be a jump");
            } else {
                assert!(!is_jump, "final step preserves Stitch kind");
            }
            sum_x += dx;
            sum_y += dy;
        }
        assert_eq!((sum_x, sum_y), (305, -250));
    }

    #[test]
    fn empty_plan_produces_valid_515_byte_dst() {
        let plan = StitchPlan::empty();
        let bytes = export_dst(&plan, "Empty", 0.0, 0.0).expect("export empty dst");
        assert_eq!(bytes.len(), 515);
        let parsed = parse_and_validate_dst(&bytes).expect("validate empty dst");
        assert_eq!(parsed.label, "EMPTY           ");
        assert_eq!(parsed.record_count, 0);
        assert_eq!(parsed.color_changes, 0);
    }
}

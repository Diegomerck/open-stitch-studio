use anyhow::{bail, Result};

use crate::export::pes::{
    PEC_HEADER_LEN, PEC_STITCH_HEADER_LEN, PES_SIGNATURE, THUMBNAIL_BYTE_LEN,
};
use crate::model::stitch_plan::StitchKind;

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DecodedMove {
    pub dx: i32,
    pub dy: i32,
    pub kind: StitchKind,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ParsedPes {
    pub pec_offset: usize,
    pub label: String,
    pub palette_indices: Vec<u8>,
    pub graphic_offset: usize,
    pub moves: Vec<DecodedMove>,
    pub color_changes: Vec<u8>,
    pub end_offset: usize,
    pub total_bytes: usize,
}

#[inline]
pub fn sign_extend_7(b: u8) -> i32 {
    if (b & 0x40) != 0 {
        b as i32 - 128
    } else {
        b as i32
    }
}

#[inline]
pub fn sign_extend_12(v: u16) -> i32 {
    if (v & 0x0800) != 0 {
        v as i32 - 4096
    } else {
        v as i32
    }
}

/// Decodes and validates a binary `#PES0001` buffer against all format invariants.
pub fn parse_and_validate_pes(bytes: &[u8]) -> Result<ParsedPes> {
    if bytes.len() < 12 {
        bail!("PES buffer too short: {}", bytes.len());
    }
    if &bytes[0..8] != PES_SIGNATURE {
        bail!("invalid PES signature");
    }

    let pec_offset = u32::from_le_bytes([bytes[8], bytes[9], bytes[10], bytes[11]]) as usize;
    if pec_offset + PEC_HEADER_LEN + PEC_STITCH_HEADER_LEN >= bytes.len() {
        bail!("PEC header exceeds buffer length");
    }
    if &bytes[pec_offset..pec_offset + 3] != b"LA:" {
        bail!("missing LA: at pecOffset {pec_offset}");
    }
    if bytes[pec_offset + 19] != 0x0D {
        bail!("missing 0x0D terminator after LA: label");
    }
    if &bytes[pec_offset + 32..pec_offset + 36] != &[0xFF, 0x00, 0x06, 0x26] {
        bail!("invalid PEC thumbnail descriptor");
    }

    let label = String::from_utf8_lossy(&bytes[pec_offset + 3..pec_offset + 19]).to_string();
    let color_count = bytes[pec_offset + 48] as usize + 1;
    let palette_indices = bytes[pec_offset + 49..pec_offset + 49 + color_count].to_vec();
    for &idx in &palette_indices {
        if !(1..=64).contains(&idx) {
            bail!("Brother palette index out of range 1..=64: {idx}");
        }
    }

    let stitch_hdr = pec_offset + PEC_HEADER_LEN;
    let graphic_offset = bytes[stitch_hdr + 2] as usize
        | ((bytes[stitch_hdr + 3] as usize) << 8)
        | ((bytes[stitch_hdr + 4] as usize) << 16);

    let mut pos = stitch_hdr + PEC_STITCH_HEADER_LEN;
    let mut moves = Vec::new();
    let mut color_changes = Vec::new();
    let end_offset;

    loop {
        if pos >= bytes.len() {
            bail!("PEC stitch block terminated without 0xFF end marker");
        }
        let b0 = bytes[pos];
        if b0 == 0xFF {
            end_offset = pos + 1;
            break;
        }
        if b0 == 0xFE && pos + 2 < bytes.len() && bytes[pos + 1] == 0xB0 {
            color_changes.push(bytes[pos + 2]);
            pos += 3;
            continue;
        }

        let mut is_jump = false;
        let mut is_trim = false;
        let dx = if (b0 & 0x80) != 0 {
            let b1 = bytes[pos + 1];
            if (b0 & 0x20) != 0 {
                is_trim = true;
            }
            if (b0 & 0x10) != 0 {
                is_jump = true;
            }
            pos += 2;
            sign_extend_12((((b0 & 0x0F) as u16) << 8) | b1 as u16)
        } else {
            pos += 1;
            sign_extend_7(b0)
        };

        if pos >= bytes.len() {
            bail!("truncated Y axis byte");
        }
        let y0 = bytes[pos];
        let dy = if (y0 & 0x80) != 0 {
            let y1 = bytes[pos + 1];
            if (y0 & 0x20) != 0 {
                is_trim = true;
            }
            if (y0 & 0x10) != 0 {
                is_jump = true;
            }
            pos += 2;
            sign_extend_12((((y0 & 0x0F) as u16) << 8) | y1 as u16)
        } else {
            pos += 1;
            sign_extend_7(y0)
        };

        let kind = if is_trim {
            StitchKind::Trim
        } else if is_jump {
            StitchKind::Jump
        } else {
            StitchKind::Stitch
        };
        moves.push(DecodedMove { dx, dy, kind });
    }

    if stitch_hdr + graphic_offset != end_offset {
        bail!(
            "graphicOffset mismatch: expected {}, got {}",
            end_offset - stitch_hdr,
            graphic_offset
        );
    }

    let expected_total = end_offset + (1 + color_count) * THUMBNAIL_BYTE_LEN;
    if bytes.len() != expected_total {
        bail!(
            "total PES length mismatch: expected {expected_total}, got {}",
            bytes.len()
        );
    }

    Ok(ParsedPes {
        pec_offset,
        label,
        palette_indices,
        graphic_offset,
        moves,
        color_changes,
        end_offset,
        total_bytes: bytes.len(),
    })
}

use anyhow::Result;

use crate::model::palette::BROTHER_PALETTE;
use crate::model::stitch_plan::{StitchKind, StitchPlan};

/// Magic signature for PES version 1 files.
pub const PES_SIGNATURE: &[u8; 8] = b"#PES0001";
/// Fixed byte length of the minimal `#PES0001` header before the PEC block.
pub const PES_HEADER_LEN: usize = 22;
/// Fixed byte length of the PEC metadata header.
pub const PEC_HEADER_LEN: usize = 512;
/// Fixed byte length of the PEC stitch block header.
pub const PEC_STITCH_HEADER_LEN: usize = 20;
/// Monochrome 48x38 thumbnail dimensions (6 bytes/row * 38 rows = 228 bytes).
pub const THUMBNAIL_WIDTH: i32 = 48;
pub const THUMBNAIL_HEIGHT: i32 = 38;
pub const THUMBNAIL_BYTE_LEN: usize = 228;

pub const JUMP_FLAG: u8 = 0x10;
pub const TRIM_FLAG: u8 = 0x20;

/// Sanitizes `raw_label` into a 16-byte uppercase ASCII field space-padded with `0x20`.
pub fn sanitize_label_bytes(raw_label: &str) -> [u8; 16] {
    let cleaned: String = raw_label
        .to_uppercase()
        .chars()
        .map(|c| {
            if c.is_ascii_uppercase() || c.is_ascii_digit() || c == '_' || c == '-' || c == ' ' {
                c
            } else {
                '_'
            }
        })
        .collect();
    let trimmed = cleaned.trim();
    let effective = if trimmed.is_empty() {
        "OPEN_STITCH"
    } else {
        trimmed
    };

    let mut out = [0x20u8; 16];
    for (i, b) in effective.bytes().take(16).enumerate() {
        out[i] = if (0x20..=0x7E).contains(&b) { b } else { b'_' };
    }
    out
}

/// Encodes a single signed axis delta (in 0.1 mm units).
///
/// Uses 1-byte short form for normal stitches when `-64 <= delta <= 63`.
/// Otherwise uses 2-byte long form (`0x80 | flag | high4`, `low8`).
pub fn encode_axis(delta: i32, flag: u8, out: &mut Vec<u8>) {
    let clamped = delta.clamp(-2048, 2047);
    if flag == 0 && (-64..=63).contains(&clamped) {
        out.push((clamped & 0x7F) as u8);
    } else {
        let high = 0x80 | (flag & 0x70) | (((clamped >> 8) & 0x0F) as u8);
        let low = (clamped & 0xFF) as u8;
        out.push(high);
        out.push(low);
    }
}

/// Encodes a relative `(dx, dy)` move into PEC bytes, subdividing deltas
/// exceeding `±2047` into intermediate jump moves.
pub fn encode_move(dx: i32, dy: i32, kind: StitchKind, out: &mut Vec<u8>) {
    let mut rem_x = dx;
    let mut rem_y = dy;

    while !(-2047..=2047).contains(&rem_x) || !(-2047..=2047).contains(&rem_y) {
        let step_x = rem_x.clamp(-2047, 2047);
        let step_y = rem_y.clamp(-2047, 2047);
        encode_axis(step_x, JUMP_FLAG, out);
        encode_axis(step_y, JUMP_FLAG, out);
        rem_x -= step_x;
        rem_y -= step_y;
    }

    let flag = match kind {
        StitchKind::Stitch => 0,
        StitchKind::Jump => JUMP_FLAG,
        StitchKind::Trim => TRIM_FLAG,
    };
    encode_axis(rem_x, flag, out);
    encode_axis(rem_y, flag, out);
}

/// Exports a `StitchPlan` to a binary Brother `#PES0001` file with embedded
/// 512-byte PEC header, relative stitch block, alternating color-change markers,
/// `0xFF` end marker, and 48x38 monochrome thumbnails.
///
/// Mirrors `lib/exporters/pes_exporter.dart` byte-for-byte and is 100% WASM-safe.
pub fn export_pes(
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

    let max_idx = BROTHER_PALETTE.len() as u8;
    let palette_indices: Vec<u8> = if active_blocks.is_empty() {
        vec![20] // Fallback Black
    } else {
        active_blocks
            .iter()
            .map(|b| b.brother_index.clamp(1, max_idx))
            .collect()
    };

    let center_x = (plan.bounds.min_x + plan.bounds.max_x) * 0.5;
    let center_y = (plan.bounds.min_y + plan.bounds.max_y) * 0.5;

    let mut min_x = 0i32;
    let mut max_x = 0i32;
    let mut min_y = 0i32;
    let mut max_y = 0i32;
    let mut has_coord = false;

    let mut layer_coords: Vec<Vec<(i32, i32, StitchKind)>> = Vec::with_capacity(active_blocks.len());
    for block in &active_blocks {
        let count = block.commands.len().min(block.coords_mm.len() / 2);
        let mut pts = Vec::with_capacity(count);
        for i in 0..count {
            let x_mm = block.coords_mm[2 * i] as f64;
            let y_mm = block.coords_mm[2 * i + 1] as f64;
            let ix = ((x_mm - center_x + offset_x_mm) * 10.0).round() as i32;
            let iy = ((y_mm - center_y + offset_y_mm) * 10.0).round() as i32;
            let kind = StitchKind::from_u8(block.commands[i]);
            pts.push((ix, iy, kind));

            if !has_coord {
                has_coord = true;
                min_x = ix;
                max_x = ix;
                min_y = iy;
                max_y = iy;
            } else {
                min_x = min_x.min(ix);
                max_x = max_x.max(ix);
                min_y = min_y.min(iy);
                max_y = max_y.max(iy);
            }
        }
        layer_coords.push(pts);
    }

    let width_units = if has_coord { max_x - min_x } else { 0 };
    let height_units = if has_coord { max_y - min_y } else { 0 };

    // Encode stitch bytes.
    let stitch_bytes = encode_stitch_block(&layer_coords);

    let mut out = Vec::with_capacity(
        PES_HEADER_LEN
            + PEC_HEADER_LEN
            + PEC_STITCH_HEADER_LEN
            + stitch_bytes.len()
            + (1 + palette_indices.len()) * THUMBNAIL_BYTE_LEN,
    );

    // 1. Minimal PES v1 header (22 bytes, pecOffset = 22).
    out.extend_from_slice(&build_pes_header(PES_HEADER_LEN as u32, width_units, height_units));
    // 2. PEC Header (exact 512 bytes).
    out.extend_from_slice(&build_pec_header(label, &palette_indices));
    // 3. PEC Stitch Block Header (20 bytes).
    let graphic_offset = (PEC_STITCH_HEADER_LEN + stitch_bytes.len()) as u32;
    out.extend_from_slice(&build_pec_stitch_header(
        graphic_offset,
        width_units,
        height_units,
        min_x,
        min_y,
    ));
    // 4. Relative stitch commands ending with 0xFF.
    out.extend_from_slice(&stitch_bytes);
    // 5. Monochrome 48x38 1bpp thumbnails: full design + one per color entry.
    out.extend_from_slice(&render_thumbnail(&layer_coords, min_x, max_x, min_y, max_y));
    if active_blocks.is_empty() {
        out.extend_from_slice(&[0u8; THUMBNAIL_BYTE_LEN]);
    } else {
        for layer in &layer_coords {
            out.extend_from_slice(&render_thumbnail(
                std::slice::from_ref(layer),
                min_x,
                max_x,
                min_y,
                max_y,
            ));
        }
    }

    Ok(out)
}

fn build_pes_header(pec_offset: u32, width_units: i32, height_units: i32) -> [u8; PES_HEADER_LEN] {
    let mut buf = [0u8; PES_HEADER_LEN];
    buf[0..8].copy_from_slice(PES_SIGNATURE);
    buf[8..12].copy_from_slice(&pec_offset.to_le_bytes());
    let hoop_size: u16 = if width_units <= 1000 && height_units <= 1000 {
        0
    } else {
        1
    };
    buf[12..14].copy_from_slice(&hoop_size.to_le_bytes());
    buf[14..16].copy_from_slice(&0x0001u16.to_le_bytes());
    buf[16..18].copy_from_slice(&0x0000u16.to_le_bytes());
    buf[18..20].copy_from_slice(&0xFFFFu16.to_le_bytes());
    buf[20..22].copy_from_slice(&0x0000u16.to_le_bytes());
    buf
}

fn build_pec_header(label: &str, palette_indices: &[u8]) -> [u8; PEC_HEADER_LEN] {
    let mut header = [0x20u8; PEC_HEADER_LEN];
    header[0] = b'L';
    header[1] = b'A';
    header[2] = b':';
    header[3..19].copy_from_slice(&sanitize_label_bytes(label));
    header[19] = 0x0D;
    header[32] = 0xFF;
    header[33] = 0x00;
    header[34] = 0x06;
    header[35] = 0x26;

    let count = palette_indices.len().min(255);
    header[48] = count.saturating_sub(1) as u8;
    for (i, &idx) in palette_indices.iter().take(count).enumerate() {
        header[49 + i] = idx.clamp(1, 64);
    }
    header
}

fn build_pec_stitch_header(
    graphic_offset: u32,
    width_units: i32,
    height_units: i32,
    min_x: i32,
    min_y: i32,
) -> [u8; PEC_STITCH_HEADER_LEN] {
    let mut buf = [0u8; PEC_STITCH_HEADER_LEN];
    buf[0] = 0x00;
    buf[1] = 0x00;
    buf[2] = (graphic_offset & 0xFF) as u8;
    buf[3] = ((graphic_offset >> 8) & 0xFF) as u8;
    buf[4] = ((graphic_offset >> 16) & 0xFF) as u8;
    buf[5] = 0x31;
    buf[6] = 0xFF;
    buf[7] = 0xF0;

    let w = width_units.clamp(i16::MIN as i32, i16::MAX as i32) as i16;
    let h = height_units.clamp(i16::MIN as i32, i16::MAX as i32) as i16;
    buf[8..10].copy_from_slice(&w.to_le_bytes());
    buf[10..12].copy_from_slice(&h.to_le_bytes());
    buf[12..14].copy_from_slice(&0x01E0u16.to_le_bytes());
    buf[14..16].copy_from_slice(&0x01B0u16.to_le_bytes());

    let origin_x: u16 = 0x9000 | ((-min_x) & 0x0FFF) as u16;
    let origin_y: u16 = 0x9000 | ((-min_y) & 0x0FFF) as u16;
    buf[16..18].copy_from_slice(&origin_x.to_be_bytes());
    buf[18..20].copy_from_slice(&origin_y.to_be_bytes());
    buf
}

fn encode_stitch_block(layers: &[Vec<(i32, i32, StitchKind)>]) -> Vec<u8> {
    let mut out = Vec::new();
    let mut cur_x = 0i32;
    let mut cur_y = 0i32;
    let mut color_toggle = 0x02u8;

    for (layer_idx, layer) in layers.iter().enumerate() {
        if layer_idx > 0 {
            out.push(0xFE);
            out.push(0xB0);
            out.push(color_toggle);
            color_toggle = if color_toggle == 0x02 { 0x01 } else { 0x02 };
        }
        for &(x, y, kind) in layer {
            encode_move(x - cur_x, y - cur_y, kind, &mut out);
            cur_x = x;
            cur_y = y;
        }
    }

    out.push(0xFF);
    out
}

fn render_thumbnail(
    layers: &[Vec<(i32, i32, StitchKind)>],
    min_x: i32,
    max_x: i32,
    min_y: i32,
    max_y: i32,
) -> [u8; THUMBNAIL_BYTE_LEN] {
    let mut bitmap = [0u8; THUMBNAIL_BYTE_LEN];
    let span_x = max_x - min_x;
    let span_y = max_y - min_y;
    if span_x <= 0 && span_y <= 0 {
        return bitmap;
    }

    let pad = 2.0f64;
    let avail_w = THUMBNAIL_WIDTH as f64 - pad * 2.0;
    let avail_h = THUMBNAIL_HEIGHT as f64 - pad * 2.0;
    let scale_x = if span_x > 0 {
        avail_w / span_x as f64
    } else {
        avail_w
    };
    let scale_y = if span_y > 0 {
        avail_h / span_y as f64
    } else {
        avail_h
    };
    let scale = scale_x.min(scale_y);
    let offset_x = (THUMBNAIL_WIDTH as f64 - span_x as f64 * scale) * 0.5;
    let offset_y = (THUMBNAIL_HEIGHT as f64 - span_y as f64 * scale) * 0.5;

    let set_pixel = |bmp: &mut [u8; THUMBNAIL_BYTE_LEN], px: i32, py: i32| {
        if !(0..THUMBNAIL_WIDTH).contains(&px) || !(0..THUMBNAIL_HEIGHT).contains(&py) {
            return;
        }
        let byte_idx = (py * 6 + (px >> 3)) as usize;
        let bit_idx = (px & 7) as u8;
        bmp[byte_idx] |= 1u8 << bit_idx;
    };

    let draw_line = |bmp: &mut [u8; THUMBNAIL_BYTE_LEN], x0: i32, y0: i32, x1: i32, y1: i32| {
        let mut cx = x0;
        let mut cy = y0;
        let dx = (x1 - x0).abs();
        let dy = -(y1 - y0).abs();
        let sx = if x0 < x1 { 1 } else { -1 };
        let sy = if y0 < y1 { 1 } else { -1 };
        let mut err = dx + dy;

        loop {
            set_pixel(bmp, cx, cy);
            if cx == x1 && cy == y1 {
                break;
            }
            let e2 = 2 * err;
            if e2 >= dy {
                err += dy;
                cx += sx;
            }
            if e2 <= dx {
                err += dx;
                cy += sy;
            }
        }
    };

    for layer in layers {
        let mut prev: Option<(i32, i32)> = None;
        for &(x, y, kind) in layer {
            let px = (offset_x + (x - min_x) as f64 * scale).round() as i32;
            let py = (offset_y + (y - min_y) as f64 * scale).round() as i32;
            if kind == StitchKind::Stitch {
                if let Some((lx, ly)) = prev {
                    draw_line(&mut bitmap, lx, ly, px, py);
                } else {
                    set_pixel(&mut bitmap, px, py);
                }
            }
            prev = Some((px, py));
        }
    }

    bitmap
}

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../models/design.dart';
import '../models/stitch_point.dart';
import 'brother_palette.dart';
import 'exporter_base.dart';

/// Pure-Dart exporter producing valid Brother `#PES0001` binary files with an
/// embedded 512-byte PEC header, relative stitch block, color changes, and
/// 48×38 monochrome thumbnail graphics.
class PesExporter extends EmbroideryExporter {
  const PesExporter();

  /// Magic header signature for PES version 1 files.
  static const String pesSignature = '#PES0001';

  /// Fixed byte length of the minimal `#PES0001` header before the PEC block.
  static const int pesHeaderLength = 22;

  /// Fixed byte length of the PEC metadata header.
  static const int pecHeaderLength = 512;

  /// Fixed byte length of the PEC stitch block header.
  static const int pecStitchHeaderLength = 20;

  /// Thumbnail dimensions in pixels (6 bytes/row × 38 rows = 228 bytes).
  static const int thumbnailWidth = 48;
  static const int thumbnailHeight = 38;
  static const int thumbnailByteLength = 228;

  /// PEC control byte flag for a 2-byte jump move (`0x80 | 0x10`).
  static const int jumpFlag = 0x10;

  /// PEC control byte flag for a 2-byte trim move (`0x80 | 0x20`).
  static const int trimFlag = 0x20;

  @override
  String get formatName => 'Brother PES (#PES0001)';

  @override
  String get fileExtension => 'pes';

  @override
  Uint8List export(EmbroideryDesign design) {
    final activeLayers = design.visibleObjects
        .where((obj) => obj.stitches.isNotEmpty)
        .toList(growable: false);

    final paletteIndices = activeLayers.isEmpty
        ? <int>[20] // Fallback Black index when exporting an empty design.
        : <int>[
            for (final layer in activeLayers)
              layer.color.brotherIndex.clamp(1, BrotherPalette.colors.length),
          ];

    // Convert design coordinates (mm) into centered 0.1 mm integer coordinates.
    final bounds = design.bounds;
    final centerX = bounds.centerX;
    final centerY = bounds.centerY;

    var minX = 0;
    var maxX = 0;
    var minY = 0;
    var maxY = 0;
    var hasCoord = false;

    final layerCoords = <List<({int x, int y, StitchType type})>>[];
    for (final layer in activeLayers) {
      final pts = <({int x, int y, StitchType type})>[];
      for (final p in layer.stitches) {
        final ix = ((p.x - centerX) * 10.0).round();
        final iy = ((p.y - centerY) * 10.0).round();
        pts.add((x: ix, y: iy, type: p.type));
        if (!hasCoord) {
          hasCoord = true;
          minX = maxX = ix;
          minY = maxY = iy;
        } else {
          if (ix < minX) minX = ix;
          if (ix > maxX) maxX = ix;
          if (iy < minY) minY = iy;
          if (iy > maxY) maxY = iy;
        }
      }
      layerCoords.add(pts);
    }

    final widthUnits = hasCoord ? (maxX - minX) : 0;
    final heightUnits = hasCoord ? (maxY - minY) : 0;

    // Encode stitch bytes.
    final stitchBytes = _encodeStitches(layerCoords);

    // Build output buffer.
    final out = BytesBuilder(copy: false);

    // 1. Minimal PES v1 header (22 bytes, pecOffset = 22).
    out.add(_buildPesHeader(
      pecOffset: pesHeaderLength,
      widthUnits: widthUnits,
      heightUnits: heightUnits,
    ));

    // 2. PEC Header (exact 512 bytes).
    out.add(_buildPecHeader(
      label: design.name,
      paletteIndices: paletteIndices,
    ));

    // 3. PEC Stitch Block Header (20 bytes).
    out.add(_buildPecStitchHeader(
      graphicOffset: pecStitchHeaderLength + stitchBytes.length,
      widthUnits: widthUnits,
      heightUnits: heightUnits,
      minX: minX,
      minY: minY,
    ));

    // 4. Relative stitch commands ending with 0xFF.
    out.add(stitchBytes);

    // 5. Monochrome 48x38 1bpp thumbnails: full design + one per color entry.
    out.add(_renderThumbnail(
      layers: layerCoords,
      minX: minX,
      maxX: maxX,
      minY: minY,
      maxY: maxY,
    ));

    if (activeLayers.isEmpty) {
      out.add(Uint8List(thumbnailByteLength));
    } else {
      for (final layer in layerCoords) {
        out.add(_renderThumbnail(
          layers: [layer],
          minX: minX,
          maxX: maxX,
          minY: minY,
          maxY: maxY,
        ));
      }
    }

    return out.toBytes();
  }

  /// Sanitizes [rawLabel] into a 16-byte uppercase ASCII field space-padded with `0x20`.
  static List<int> sanitizeLabelBytes(String rawLabel) {
    final cleaned = rawLabel
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9_\- ]'), '_')
        .trim();
    final effective = cleaned.isEmpty ? 'OPEN_STITCH' : cleaned;
    final ascii = asciiEncode(effective);
    final result = List<int>.filled(16, 0x20);
    final copyLen = math.min(16, ascii.length);
    for (var i = 0; i < copyLen; i++) {
      result[i] = ascii[i];
    }
    return result;
  }

  /// Encodes a single signed axis delta [delta] (in 0.1 mm units).
  ///
  /// Uses 1-byte short form for normal stitches when `-64 <= delta <= 63`.
  /// Otherwise uses 2-byte long form (`0x80 | flag | high4`, `low8`).
  static List<int> encodeAxis(int delta, {required int flag}) {
    final clamped = delta.clamp(-2048, 2047);
    if (flag == 0 && clamped >= -64 && clamped <= 63) {
      return <int>[clamped & 0x7F];
    }
    final high = 0x80 | (flag & 0x70) | ((clamped >> 8) & 0x0F);
    final low = clamped & 0xFF;
    return <int>[high, low];
  }

  /// Encodes a relative `(dx, dy)` move of type [type] into PEC byte form.
  ///
  /// Automatically subdivides deltas larger than ±2047 into intermediate jump moves.
  static List<int> encodeMove(int dx, int dy, StitchType type) {
    final bytes = <int>[];
    var remX = dx;
    var remY = dy;

    while (remX < -2047 || remX > 2047 || remY < -2047 || remY > 2047) {
      final stepX = remX.clamp(-2047, 2047);
      final stepY = remY.clamp(-2047, 2047);
      bytes.addAll(encodeAxis(stepX, flag: jumpFlag));
      bytes.addAll(encodeAxis(stepY, flag: jumpFlag));
      remX -= stepX;
      remY -= stepY;
    }

    final int flag;
    switch (type) {
      case StitchType.stitch:
        flag = 0;
      case StitchType.jump:
        flag = jumpFlag;
      case StitchType.trim:
        flag = trimFlag;
    }

    bytes.addAll(encodeAxis(remX, flag: flag));
    bytes.addAll(encodeAxis(remY, flag: flag));
    return bytes;
  }

  Uint8List _buildPesHeader({
    required int pecOffset,
    required int widthUnits,
    required int heightUnits,
  }) {
    final data = ByteData(pesHeaderLength);
    final sig = ascii.encode(pesSignature);
    for (var i = 0; i < sig.length; i++) {
      data.setUint8(i, sig[i]);
    }
    data.setUint32(8, pecOffset, Endian.little);
    final hoopSize = (widthUnits <= 1000 && heightUnits <= 1000) ? 0 : 1;
    data.setUint16(12, hoopSize, Endian.little);
    data.setUint16(14, 0x0001, Endian.little);
    data.setUint16(16, 0x0000, Endian.little);
    data.setUint16(18, 0xFFFF, Endian.little);
    data.setUint16(20, 0x0000, Endian.little);
    return data.buffer.asUint8List();
  }

  Uint8List _buildPecHeader({
    required String label,
    required List<int> paletteIndices,
  }) {
    final header = Uint8List(pecHeaderLength)..fillRange(0, pecHeaderLength, 0x20);
    // LA:
    header[0] = 0x4C; // 'L'
    header[1] = 0x41; // 'A'
    header[2] = 0x3A; // ':'

    // 16-byte design label
    final labelBytes = sanitizeLabelBytes(label);
    for (var i = 0; i < 16; i++) {
      header[3 + i] = labelBytes[i];
    }

    header[19] = 0x0D; // CR
    // [20..31] remain 0x20.
    // Thumbnail descriptor bytes for 48x38 graphic.
    header[32] = 0xFF;
    header[33] = 0x00;
    header[34] = 0x06; // 6 bytes per row (48 px)
    header[35] = 0x26; // 38 rows
    // [36..47] remain 0x20.

    final count = math.min(paletteIndices.length, 255);
    header[48] = math.max(0, count - 1);
    for (var i = 0; i < count; i++) {
      header[49 + i] = paletteIndices[i].clamp(1, 64);
    }

    return header;
  }

  Uint8List _buildPecStitchHeader({
    required int graphicOffset,
    required int widthUnits,
    required int heightUnits,
    required int minX,
    required int minY,
  }) {
    final data = ByteData(pecStitchHeaderLength);
    data.setUint8(0, 0x00);
    data.setUint8(1, 0x00);
    // 24-bit little-endian graphic offset.
    data.setUint8(2, graphicOffset & 0xFF);
    data.setUint8(3, (graphicOffset >> 8) & 0xFF);
    data.setUint8(4, (graphicOffset >> 16) & 0xFF);

    data.setUint8(5, 0x31);
    data.setUint8(6, 0xFF);
    data.setUint8(7, 0xF0);

    data.setInt16(8, widthUnits.clamp(-32768, 32767), Endian.little);
    data.setInt16(10, heightUnits.clamp(-32768, 32767), Endian.little);
    data.setUint16(12, 0x01E0, Endian.little); // 480
    data.setUint16(14, 0x01B0, Endian.little); // 432

    final originX = 0x9000 | ((-minX) & 0x0FFF);
    final originY = 0x9000 | ((-minY) & 0x0FFF);
    data.setUint16(16, originX, Endian.big);
    data.setUint16(18, originY, Endian.big);

    return data.buffer.asUint8List();
  }

  Uint8List _encodeStitches(
    List<List<({int x, int y, StitchType type})>> layers,
  ) {
    final builder = BytesBuilder(copy: false);
    var curX = 0;
    var curY = 0;
    var colorToggle = 0x02;

    for (var layerIdx = 0; layerIdx < layers.length; layerIdx++) {
      if (layerIdx > 0) {
        // PEC color change marker: 0xFE 0xB0 <0x02|0x01 alternating>.
        builder.addByte(0xFE);
        builder.addByte(0xB0);
        builder.addByte(colorToggle);
        colorToggle = colorToggle == 0x02 ? 0x01 : 0x02;
      }

      for (final pt in layers[layerIdx]) {
        final dx = pt.x - curX;
        final dy = pt.y - curY;
        builder.add(encodeMove(dx, dy, pt.type));
        curX = pt.x;
        curY = pt.y;
      }
    }

    // PEC end-of-stitch-data marker.
    builder.addByte(0xFF);
    return builder.toBytes();
  }

  Uint8List _renderThumbnail({
    required List<List<({int x, int y, StitchType type})>> layers,
    required int minX,
    required int maxX,
    required int minY,
    required int maxY,
  }) {
    final bitmap = Uint8List(thumbnailByteLength);
    final spanX = maxX - minX;
    final spanY = maxY - minY;
    if (spanX <= 0 && spanY <= 0) return bitmap;

    const pad = 2.0;
    const availW = thumbnailWidth - pad * 2.0;
    const availH = thumbnailHeight - pad * 2.0;
    final scaleX = spanX > 0 ? availW / spanX : availW;
    final scaleY = spanY > 0 ? availH / spanY : availH;
    final scale = math.min(scaleX, scaleY);
    final offsetX = (thumbnailWidth - spanX * scale) * 0.5;
    final offsetY = (thumbnailHeight - spanY * scale) * 0.5;

    void setPixel(int px, int py) {
      if (px < 0 || py < 0 || px >= thumbnailWidth || py >= thumbnailHeight) {
        return;
      }
      final byteIdx = py * 6 + (px >> 3);
      final bitIdx = px & 7; // LSB-first bit order.
      bitmap[byteIdx] |= (1 << bitIdx);
    }

    void drawLine(int x0, int y0, int x1, int y1) {
      var cx = x0;
      var cy = y0;
      final dx = (x1 - x0).abs();
      final dy = -(y1 - y0).abs();
      final sx = x0 < x1 ? 1 : -1;
      final sy = y0 < y1 ? 1 : -1;
      var err = dx + dy;

      while (true) {
        setPixel(cx, cy);
        if (cx == x1 && cy == y1) break;
        final e2 = 2 * err;
        if (e2 >= dy) {
          err += dy;
          cx += sx;
        }
        if (e2 <= dx) {
          err += dx;
          cy += sy;
        }
      }
    }

    for (final layer in layers) {
      int? prevPx;
      int? prevPy;
      for (final pt in layer) {
        final px = (offsetX + (pt.x - minX) * scale).round();
        final py = (offsetY + (pt.y - minY) * scale).round();
        if (pt.type == StitchType.stitch && prevPx != null && prevPy != null) {
          drawLine(prevPx, prevPy, px, py);
        } else if (pt.type == StitchType.stitch) {
          setPixel(px, py);
        }
        prevPx = px;
        prevPy = py;
      }
    }

    return bitmap;
  }

  static List<int> asciiEncode(String value) => value.codeUnits
      .map((c) => (c >= 0x20 && c <= 0x7E) ? c : 0x5F)
      .toList(growable: false);
}

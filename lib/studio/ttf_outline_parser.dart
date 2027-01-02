import 'dart:math' as math;
import 'dart:typed_data';

import '../src/rust/geom/lettering.dart';
import '../src/rust/model/geometry.dart';

/// Pure-Dart, WASM-safe TrueType (`.TTF` / SFNT `glyf`) outline parser that
/// converts vector glyphs directly into millimeter [Polygon2D]s with preserved
/// interior counter holes.
class TtfFontParser {
  TtfFontParser._({
    required this.bytes,
    required this.unitsPerEm,
    required this.numGlyphs,
    required this.numHMetrics,
    required this.indexToLocFormat,
    required this.cmapOffset,
    required this.locaOffset,
    required this.glyfOffset,
    required this.hmtxOffset,
    required this.data,
  });

  final Uint8List bytes;
  final ByteData data;
  final int unitsPerEm;
  final int numGlyphs;
  final int numHMetrics;
  final int indexToLocFormat;
  final int cmapOffset;
  final int locaOffset;
  final int glyfOffset;
  final int hmtxOffset;

  /// Parses SFNT TrueType font bytes, returning `null` if required tables
  /// (`head`, `hhea`, `maxp`, `hmtx`, `cmap`, `loca`, `glyf`) are absent
  /// (e.g., CFF-only `.OTF` without `glyf`).
  static TtfFontParser? parse(Uint8List bytes) {
    if (bytes.length < 12) return null;
    final data = ByteData.sublistView(bytes);
    final numTables = data.getUint16(4, Endian.big);
    if (12 + numTables * 16 > bytes.length) return null;

    final tables = <String, int>{};
    for (var i = 0; i < numTables; i++) {
      final base = 12 + i * 16;
      final tag = String.fromCharCodes(bytes.sublist(base, base + 4));
      final offset = data.getUint32(base + 8, Endian.big);
      if (offset < bytes.length) {
        tables[tag] = offset;
      }
    }

    final head = tables['head'];
    final hhea = tables['hhea'];
    final maxp = tables['maxp'];
    final hmtx = tables['hmtx'];
    final cmap = tables['cmap'];
    final loca = tables['loca'];
    final glyf = tables['glyf'];
    if (head == null ||
        hhea == null ||
        maxp == null ||
        hmtx == null ||
        cmap == null ||
        loca == null ||
        glyf == null) {
      return null;
    }
    if (head + 52 > bytes.length ||
        hhea + 36 > bytes.length ||
        maxp + 6 > bytes.length) {
      return null;
    }

    final unitsPerEm = data.getUint16(head + 18, Endian.big);
    final indexToLocFormat = data.getInt16(head + 50, Endian.big);
    final numHMetrics = data.getUint16(hhea + 34, Endian.big);
    final numGlyphs = data.getUint16(maxp + 4, Endian.big);
    if (unitsPerEm == 0 || numGlyphs == 0) return null;

    return TtfFontParser._(
      bytes: bytes,
      data: data,
      unitsPerEm: unitsPerEm,
      numGlyphs: numGlyphs,
      numHMetrics: numHMetrics,
      indexToLocFormat: indexToLocFormat,
      cmapOffset: cmap,
      locaOffset: loca,
      glyfOffset: glyf,
      hmtxOffset: hmtx,
    );
  }

  /// Resolves a Unicode code point to its glyph ID using `cmap` format 4 or 12.
  int glyphIdForChar(int codePoint) {
    if (cmapOffset + 4 > bytes.length) return 0;
    final numSubtables = data.getUint16(cmapOffset + 2, Endian.big);
    int? chosen;
    int? chosenFormat;
    for (var i = 0; i < numSubtables; i++) {
      final rec = cmapOffset + 4 + i * 8;
      if (rec + 8 > bytes.length) break;
      final platformId = data.getUint16(rec, Endian.big);
      final encodingId = data.getUint16(rec + 2, Endian.big);
      final subOff = cmapOffset + data.getUint32(rec + 4, Endian.big);
      if (subOff + 2 > bytes.length) continue;
      final fmt = data.getUint16(subOff, Endian.big);
      final isUnicode = platformId == 0 || (platformId == 3 && (encodingId == 1 || encodingId == 10));
      if (!isUnicode) continue;
      if (fmt == 12) {
        chosen = subOff;
        chosenFormat = 12;
        break;
      }
      if (fmt == 4 && chosenFormat == null) {
        chosen = subOff;
        chosenFormat = 4;
      }
    }
    if (chosen == null) return 0;

    if (chosenFormat == 12 && chosen + 16 <= bytes.length) {
      final numGroups = data.getUint32(chosen + 12, Endian.big);
      for (var i = 0; i < numGroups; i++) {
        final gOff = chosen + 16 + i * 12;
        if (gOff + 12 > bytes.length) break;
        final start = data.getUint32(gOff, Endian.big);
        final end = data.getUint32(gOff + 4, Endian.big);
        final startGid = data.getUint32(gOff + 8, Endian.big);
        if (codePoint >= start && codePoint <= end) {
          return startGid + (codePoint - start);
        }
      }
      return 0;
    }

    if (chosenFormat == 4 && chosen + 14 <= bytes.length && codePoint <= 0xFFFF) {
      final segCount = data.getUint16(chosen + 6, Endian.big) ~/ 2;
      final endCodes = chosen + 14;
      final startCodes = endCodes + segCount * 2 + 2;
      final idDeltas = startCodes + segCount * 2;
      final idRangeOffsets = idDeltas + segCount * 2;
      for (var i = 0; i < segCount; i++) {
        if (idRangeOffsets + i * 2 + 2 > bytes.length) break;
        final endC = data.getUint16(endCodes + i * 2, Endian.big);
        if (codePoint > endC) continue;
        final startC = data.getUint16(startCodes + i * 2, Endian.big);
        if (codePoint < startC) return 0;
        final delta = data.getInt16(idDeltas + i * 2, Endian.big);
        final rangeOff = data.getUint16(idRangeOffsets + i * 2, Endian.big);
        if (rangeOff == 0) {
          return (codePoint + delta) & 0xFFFF;
        }
        final gidAddr = idRangeOffsets + i * 2 + rangeOff + (codePoint - startC) * 2;
        if (gidAddr + 2 > bytes.length) return 0;
        final gid = data.getUint16(gidAddr, Endian.big);
        return gid == 0 ? 0 : (gid + delta) & 0xFFFF;
      }
    }
    return 0;
  }

  /// Advance width in font units.
  int advanceWidthForGlyph(int gid) {
    if (numHMetrics == 0) return unitsPerEm ~/ 2;
    final idx = gid < numHMetrics ? gid : numHMetrics - 1;
    final off = hmtxOffset + idx * 4;
    if (off + 2 > bytes.length) return unitsPerEm ~/ 2;
    return data.getUint16(off, Endian.big);
  }

  (int start, int end)? _glyphByteRange(int gid) {
    if (gid < 0 || gid >= numGlyphs) return null;
    if (indexToLocFormat == 0) {
      final off = locaOffset + gid * 2;
      if (off + 4 > bytes.length) return null;
      final s = data.getUint16(off, Endian.big) * 2;
      final e = data.getUint16(off + 2, Endian.big) * 2;
      return (glyfOffset + s, glyfOffset + e);
    }
    final off = locaOffset + gid * 4;
    if (off + 8 > bytes.length) return null;
    final s = data.getUint32(off, Endian.big);
    final e = data.getUint32(off + 4, Endian.big);
    return (glyfOffset + s, glyfOffset + e);
  }

  /// Extracts flattened contour rings in font units (Y-up) for [gid].
  List<List<Point2D>> extractGlyphContours(int gid, {int depth = 0}) {
    if (depth > 4) return const [];
    final range = _glyphByteRange(gid);
    if (range == null || range.$1 >= range.$2 || range.$2 > bytes.length) {
      return const [];
    }
    final start = range.$1;
    if (start + 10 > bytes.length) return const [];
    final numContours = data.getInt16(start, Endian.big);
    if (numContours == 0) return const [];

    if (numContours < 0) {
      // Compound glyph
      final out = <List<Point2D>>[];
      var pos = start + 10;
      while (pos + 4 <= range.$2) {
        final flags = data.getUint16(pos, Endian.big);
        final subGid = data.getUint16(pos + 2, Endian.big);
        pos += 4;
        double dx = 0, dy = 0;
        if ((flags & 0x0001) != 0) {
          if (pos + 4 > bytes.length) break;
          dx = data.getInt16(pos, Endian.big).toDouble();
          dy = data.getInt16(pos + 2, Endian.big).toDouble();
          pos += 4;
        } else {
          if (pos + 2 > bytes.length) break;
          dx = data.getInt8(pos).toDouble();
          dy = data.getInt8(pos + 1).toDouble();
          pos += 2;
        }
        // Skip optional scale / 2x2 matrix
        if ((flags & 0x0008) != 0) {
          pos += 2;
        } else if ((flags & 0x0040) != 0) {
          pos += 4;
        } else if ((flags & 0x0080) != 0) {
          pos += 8;
        }
        for (final contour in extractGlyphContours(subGid, depth: depth + 1)) {
          out.add(
            contour.map((p) => Point2D(x: p.x + dx, y: p.y + dy)).toList(),
          );
        }
        if ((flags & 0x0020) == 0) break;
      }
      return out;
    }

    // Simple glyph
    var pos = start + 10;
    if (pos + numContours * 2 + 2 > bytes.length) return const [];
    final endPts = <int>[];
    for (var i = 0; i < numContours; i++) {
      endPts.add(data.getUint16(pos, Endian.big));
      pos += 2;
    }
    final instLen = data.getUint16(pos, Endian.big);
    pos += 2 + instLen;
    if (pos > bytes.length) return const [];

    final totalPts = endPts.last + 1;
    final flags = <int>[];
    while (flags.length < totalPts && pos < bytes.length) {
      final f = bytes[pos++];
      flags.add(f);
      if ((f & 0x08) != 0 && pos < bytes.length) {
        final repeat = bytes[pos++];
        for (var r = 0; r < repeat && flags.length < totalPts; r++) {
          flags.add(f);
        }
      }
    }
    if (flags.length < totalPts) return const [];

    final xs = List<double>.filled(totalPts, 0.0);
    var curX = 0;
    for (var i = 0; i < totalPts; i++) {
      final f = flags[i];
      if ((f & 0x02) != 0) {
        if (pos >= bytes.length) break;
        final d = bytes[pos++];
        curX += (f & 0x10) != 0 ? d : -d;
      } else if ((f & 0x10) == 0) {
        if (pos + 2 > bytes.length) break;
        curX += data.getInt16(pos, Endian.big);
        pos += 2;
      }
      xs[i] = curX.toDouble();
    }

    final ys = List<double>.filled(totalPts, 0.0);
    var curY = 0;
    for (var i = 0; i < totalPts; i++) {
      final f = flags[i];
      if ((f & 0x04) != 0) {
        if (pos >= bytes.length) break;
        final d = bytes[pos++];
        curY += (f & 0x20) != 0 ? d : -d;
      } else if ((f & 0x20) == 0) {
        if (pos + 2 > bytes.length) break;
        curY += data.getInt16(pos, Endian.big);
        pos += 2;
      }
      ys[i] = curY.toDouble();
    }

    final contours = <List<Point2D>>[];
    var cStart = 0;
    for (final cEnd in endPts) {
      if (cEnd < cStart || cEnd >= totalPts) break;
      final rawPts = <(Point2D pt, bool onCurve)>[];
      for (var i = cStart; i <= cEnd; i++) {
        rawPts.add((Point2D(x: xs[i], y: ys[i]), (flags[i] & 0x01) != 0));
      }
      cStart = cEnd + 1;
      if (rawPts.length < 2) continue;

      final flattened = _flattenQuadraticContour(rawPts);
      if (flattened.length >= 3) {
        contours.add(flattened);
      }
    }
    return contours;
  }

  static List<Point2D> _flattenQuadraticContour(
    List<(Point2D pt, bool onCurve)> pts,
  ) {
    final n = pts.length;
    final out = <Point2D>[];

    Point2D mid(Point2D a, Point2D b) =>
        Point2D(x: (a.x + b.x) * 0.5, y: (a.y + b.y) * 0.5);

    void addQuad(Point2D p0, Point2D p1, Point2D p2) {
      const steps = 4;
      for (var s = 1; s <= steps; s++) {
        final t = s / steps;
        final u = 1.0 - t;
        out.add(
          Point2D(
            x: u * u * p0.x + 2 * u * t * p1.x + t * t * p2.x,
            y: u * u * p0.y + 2 * u * t * p1.y + t * t * p2.y,
          ),
        );
      }
    }

    Point2D current;
    var startIdx = 0;
    if (pts[0].$2) {
      current = pts[0].$1;
      startIdx = 1;
    } else if (pts.last.$2) {
      current = pts.last.$1;
    } else {
      current = mid(pts.last.$1, pts[0].$1);
    }
    out.add(current);

    var i = startIdx;
    while (i < n) {
      final (pt, onCurve) = pts[i];
      if (onCurve) {
        out.add(pt);
        current = pt;
        i++;
      } else {
        final next = pts[(i + 1) % n];
        if (next.$2) {
          addQuad(current, pt, next.$1);
          current = next.$1;
          i += 2;
        } else {
          final implied = mid(pt, next.$1);
          addQuad(current, pt, implied);
          current = implied;
          i++;
        }
      }
    }
    return out;
  }

  /// Lays out [text] into millimeter [Polygon2D]s (Y-down baseline coordinates)
  /// with automatic outer/hole counter classification.
  List<Polygon2D> layoutTextPolygons({
    required String text,
    required double fontSizeMm,
    required double letterSpacingMm,
    required TextAlignment alignment,
    double originX = 0.0,
    double originY = 0.0,
  }) {
    final scale = fontSizeMm.clamp(4.0, 80.0) / unitsPerEm;
    final lineHeight = fontSizeMm * 1.3;
    final lines = text.split('\n');
    final result = <Polygon2D>[];

    double signedArea(List<Point2D> ring) {
      var a = 0.0;
      for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
        a += ring[j].x * ring[i].y - ring[i].x * ring[j].y;
      }
      return a * 0.5;
    }

    for (var li = 0; li < lines.length; li++) {
      final line = lines[li];
      if (line.isEmpty) continue;
      final glyphs = <(int gid, double advMm)>[];
      var totalW = 0.0;
      for (final rune in line.runes) {
        final gid = glyphIdForChar(rune);
        final advMm = advanceWidthForGlyph(gid) * scale;
        glyphs.add((gid, advMm));
        totalW += advMm + letterSpacingMm;
      }
      if (glyphs.isNotEmpty) totalW -= letterSpacingMm;

      var cursorX = switch (alignment) {
        TextAlignment.left => 0.0,
        TextAlignment.center => -totalW * 0.5,
        TextAlignment.right => -totalW,
      };
      final baseY = originY + li * lineHeight;

      for (final (gid, advMm) in glyphs) {
        final contours = extractGlyphContours(gid);
        if (contours.isNotEmpty) {
          final scaledRings = contours
              .map(
                (c) => c
                    .map(
                      (p) => Point2D(
                        x: originX + cursorX + p.x * scale,
                        y: baseY - p.y * scale,
                      ),
                    )
                    .toList(growable: false),
              )
              .toList(growable: false);
          // Separate outer rings and holes by signed area sign relative to largest ring.
          var largestIdx = 0;
          var largestAbs = 0.0;
          final areas = scaledRings.map(signedArea).toList(growable: false);
          for (var i = 0; i < areas.length; i++) {
            final absA = areas[i].abs();
            if (absA > largestAbs) {
              largestAbs = absA;
              largestIdx = i;
            }
          }
          final outerSign = areas[largestIdx] >= 0 ? 1.0 : -1.0;
          final outers = <List<Point2D>>[];
          final holes = <Ring2D>[];
          for (var i = 0; i < scaledRings.length; i++) {
            if (areas[i].abs() < 1e-4) continue;
            if ((areas[i] >= 0 ? 1.0 : -1.0) == outerSign) {
              outers.add(scaledRings[i]);
            } else {
              holes.add(Ring2D(points: scaledRings[i]));
            }
          }
          for (var oi = 0; oi < outers.length; oi++) {
            final outerA = signedArea(outers[oi]).abs();
            final attachedHoles = oi == 0 ? holes : const <Ring2D>[];
            final holeA = attachedHoles.fold<double>(
              0.0,
              (sum, h) => sum + signedArea(h.points).abs(),
            );
            result.add(
              Polygon2D(
                outer: outers[oi],
                holes: attachedHoles,
                areaMm2: math.max(0.0, outerA - holeA),
              ),
            );
          }
        }
        cursorX += advMm + letterSpacingMm;
      }
    }

    return result;
  }
}

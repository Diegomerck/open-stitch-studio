import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:open_stitch_studio/exporters/brother_palette.dart';
import 'package:open_stitch_studio/exporters/pes_exporter.dart';
import 'package:open_stitch_studio/models/design.dart';
import 'package:open_stitch_studio/models/stitch_object.dart';
import 'package:open_stitch_studio/models/stitch_point.dart';

class _DecodedMove {
  const _DecodedMove(this.dx, this.dy, this.type);

  final int dx;
  final int dy;
  final StitchType type;
}

class _DecodedPec {
  const _DecodedPec({
    required this.moves,
    required this.colorChanges,
    required this.endOffset,
  });

  final List<_DecodedMove> moves;
  final List<int> colorChanges;
  final int endOffset;
}

int _signExtend7(int b) => (b & 0x40) != 0 ? b - 128 : b;

int _signExtend12(int v) => (v & 0x800) != 0 ? v - 4096 : v;

_DecodedPec _decodePecStitches(Uint8List bytes, int startOffset) {
  final moves = <_DecodedMove>[];
  final colorChanges = <int>[];
  var pos = startOffset;

  while (pos < bytes.length) {
    final b0 = bytes[pos];
    if (b0 == 0xFF) {
      return _DecodedPec(
        moves: moves,
        colorChanges: colorChanges,
        endOffset: pos + 1,
      );
    }
    if (b0 == 0xFE && pos + 2 < bytes.length && bytes[pos + 1] == 0xB0) {
      colorChanges.add(bytes[pos + 2]);
      pos += 3;
      continue;
    }

    int dx;
    int dy;
    var isJump = false;
    var isTrim = false;

    if ((b0 & 0x80) != 0) {
      final b1 = bytes[pos + 1];
      if ((b0 & 0x20) != 0) isTrim = true;
      if ((b0 & 0x10) != 0) isJump = true;
      dx = _signExtend12(((b0 & 0x0F) << 8) | b1);
      pos += 2;
    } else {
      dx = _signExtend7(b0);
      pos += 1;
    }

    final y0 = bytes[pos];
    if ((y0 & 0x80) != 0) {
      final y1 = bytes[pos + 1];
      if ((y0 & 0x20) != 0) isTrim = true;
      if ((y0 & 0x10) != 0) isJump = true;
      dy = _signExtend12(((y0 & 0x0F) << 8) | y1);
      pos += 2;
    } else {
      dy = _signExtend7(y0);
      pos += 1;
    }

    final StitchType type;
    if (isTrim) {
      type = StitchType.trim;
    } else if (isJump) {
      type = StitchType.jump;
    } else {
      type = StitchType.stitch;
    }
    moves.add(_DecodedMove(dx, dy, type));
  }

  fail('PEC stitch block terminated without 0xFF end marker.');
}

void main() {
  const exporter = PesExporter();

  group('BrotherPalette', () {
    test('contains 64 colors indexed 1..64', () {
      expect(BrotherPalette.colors.length, 64);
      for (var i = 0; i < 64; i++) {
        expect(BrotherPalette.colors[i].index, i + 1);
      }
    });

    test('matches every exact palette RGB back to itself', () {
      for (final entry in BrotherPalette.colors) {
        final matched = BrotherPalette.findNearest(entry.r, entry.g, entry.b);
        expect(matched.index, entry.index);
      }
    });

    test('maps primary RGB values to expected Brother indices', () {
      expect(BrotherPalette.findNearest(255, 0, 0).index, 5); // Red
      expect(BrotherPalette.findNearest(0, 0, 0).index, 20); // Black
      expect(BrotherPalette.findNearest(255, 255, 255).index, 29); // White
      expect(BrotherPalette.findNearest(255, 255, 0).index, 13); // Yellow
      expect(BrotherPalette.findNearest(10, 85, 163).index, 2); // Blue
    });
  });

  group('PesExporter', () {
    test('writes valid #PES0001 header, PEC offset, LA: label, and palette', () {
      final red = BrotherPalette.byIndex(5).toThreadColor();
      final blue = BrotherPalette.byIndex(2).toThreadColor();
      final black = BrotherPalette.byIndex(20).toThreadColor();

      final design = EmbroideryDesign(
        name: 'My Logo!',
        targetWidthMm: 40,
        targetHeightMm: 40,
        objects: [
          StitchObject(
            id: 'l1',
            name: 'Red',
            color: red,
            sourceColorArgb: red.argb,
            fillType: StitchFillType.runningStitch,
            stitchAngleDeg: 0,
            densityMm: 0.6,
            stitchLengthMm: 3,
            polygons: const [],
            stitches: const [
              StitchPoint(0, 0, type: StitchType.jump),
              StitchPoint(0, 0, type: StitchType.stitch),
              StitchPoint(3, 0, type: StitchType.stitch),
              StitchPoint(3, 3, type: StitchType.stitch),
            ],
          ),
          StitchObject(
            id: 'l2',
            name: 'Blue',
            color: blue,
            sourceColorArgb: blue.argb,
            fillType: StitchFillType.runningStitch,
            stitchAngleDeg: 0,
            densityMm: 0.6,
            stitchLengthMm: 3,
            polygons: const [],
            stitches: const [
              StitchPoint(10, 10, type: StitchType.trim),
              StitchPoint(10, 10, type: StitchType.stitch),
              StitchPoint(20, 10, type: StitchType.stitch),
            ],
          ),
          StitchObject(
            id: 'l3',
            name: 'Black',
            color: black,
            sourceColorArgb: black.argb,
            fillType: StitchFillType.runningStitch,
            stitchAngleDeg: 0,
            densityMm: 0.6,
            stitchLengthMm: 3,
            polygons: const [],
            stitches: const [
              StitchPoint(25, 25, type: StitchType.trim),
              StitchPoint(25, 25, type: StitchType.stitch),
              StitchPoint(28, 28, type: StitchType.stitch),
            ],
          ),
        ],
      );

      final bytes = exporter.export(design);
      final bd = ByteData.sublistView(bytes);

      // 1. Magic signature
      expect(ascii.decode(bytes.sublist(0, 8)), '#PES0001');

      // 2. uint32 LE PEC offset points directly to LA:
      final pecOffset = bd.getUint32(8, Endian.little);
      expect(pecOffset, PesExporter.pesHeaderLength);
      expect(ascii.decode(bytes.sublist(pecOffset, pecOffset + 3)), 'LA:');

      // 3. 16-byte space-padded label + CR
      final label = ascii.decode(bytes.sublist(pecOffset + 3, pecOffset + 19));
      expect(label, 'MY LOGO_        ');
      expect(bytes[pecOffset + 19], 0x0D);

      // 4. Thumbnail descriptor
      expect(bytes.sublist(pecOffset + 32, pecOffset + 36), [0xFF, 0x00, 0x06, 0x26]);

      // 5. Color count - 1 and Brother palette indices
      expect(bytes[pecOffset + 48], 2); // 3 colors - 1
      expect(bytes[pecOffset + 49], 5); // Red
      expect(bytes[pecOffset + 50], 2); // Blue
      expect(bytes[pecOffset + 51], 20); // Black

      // 6. Stitch block header & graphic offset
      final stitchHeaderOffset = pecOffset + PesExporter.pecHeaderLength;
      final graphicOffset = bytes[stitchHeaderOffset + 2] |
          (bytes[stitchHeaderOffset + 3] << 8) |
          (bytes[stitchHeaderOffset + 4] << 16);
      expect(
        bytes.sublist(stitchHeaderOffset + 5, stitchHeaderOffset + 8),
        [0x31, 0xFF, 0xF0],
      );

      // 7. Decode stitch block and verify color change markers & end marker
      final stitchStart = stitchHeaderOffset + PesExporter.pecStitchHeaderLength;
      final decoded = _decodePecStitches(bytes, stitchStart);
      expect(decoded.colorChanges, [0x02, 0x01]);
      expect(bytes[decoded.endOffset - 1], 0xFF);
      expect(stitchHeaderOffset + graphicOffset, decoded.endOffset);

      // 8. Thumbnail blocks: (1 full + 3 layers) * 228 bytes
      final expectedTotal = decoded.endOffset + 4 * PesExporter.thumbnailByteLength;
      expect(bytes.length, expectedTotal);

      // Verify jumps, trims, and normal stitches round-trip
      expect(decoded.moves.any((m) => m.type == StitchType.jump), isTrue);
      expect(decoded.moves.any((m) => m.type == StitchType.trim), isTrue);
      expect(decoded.moves.any((m) => m.type == StitchType.stitch), isTrue);
    });

    test('encodes 1-byte short, 2-byte long, jump, and trim moves accurately', () {
      // Short normal stitch (+15, -20) => 2 bytes total
      final shortMove = PesExporter.encodeMove(15, -20, StitchType.stitch);
      expect(shortMove.length, 2);
      expect(_signExtend7(shortMove[0]), 15);
      expect(_signExtend7(shortMove[1]), -20);
      expect(shortMove[0] & 0x80, 0);
      expect(shortMove[1] & 0x80, 0);

      // Long normal stitch (+100, -100) => 4 bytes with 0x80 flag
      final longMove = PesExporter.encodeMove(100, -100, StitchType.stitch);
      expect(longMove.length, 4);
      expect(longMove[0] & 0xF0, 0x80);
      expect(longMove[2] & 0xF0, 0x80);
      expect(_signExtend12(((longMove[0] & 0x0F) << 8) | longMove[1]), 100);
      expect(_signExtend12(((longMove[2] & 0x0F) << 8) | longMove[3]), -100);

      // Jump move => 4 bytes with 0x90 flag
      final jumpMove = PesExporter.encodeMove(30, -10, StitchType.jump);
      expect(jumpMove.length, 4);
      expect(jumpMove[0] & 0xF0, 0x90);
      expect(jumpMove[2] & 0xF0, 0x90);
      expect(_signExtend12(((jumpMove[0] & 0x0F) << 8) | jumpMove[1]), 30);
      expect(_signExtend12(((jumpMove[2] & 0x0F) << 8) | jumpMove[3]), -10);

      // Trim move => 4 bytes with 0xA0 flag
      final trimMove = PesExporter.encodeMove(-25, 40, StitchType.trim);
      expect(trimMove.length, 4);
      expect(trimMove[0] & 0xF0, 0xA0);
      expect(trimMove[2] & 0xF0, 0xA0);
      expect(_signExtend12(((trimMove[0] & 0x0F) << 8) | trimMove[1]), -25);
      expect(_signExtend12(((trimMove[2] & 0x0F) << 8) | trimMove[3]), 40);
    });

    test('subdivides oversized deltas (>2047) into intermediate jumps', () {
      final bytes = PesExporter.encodeMove(3000, -500, StitchType.stitch);
      // Terminated with 0xFF for decoder
      final withEnd = Uint8List.fromList([...bytes, 0xFF]);
      final decoded = _decodePecStitches(withEnd, 0);
      expect(decoded.moves.length, 2);
      expect(decoded.moves[0].type, StitchType.jump);
      expect(decoded.moves[0].dx, 2047);
      expect(decoded.moves[1].type, StitchType.stitch);
      final sumX = decoded.moves.fold<int>(0, (acc, m) => acc + m.dx);
      final sumY = decoded.moves.fold<int>(0, (acc, m) => acc + m.dy);
      expect(sumX, 3000);
      expect(sumY, -500);
    });

    test('excludes hidden layers from exported palette and stitches', () {
      final red = BrotherPalette.byIndex(5).toThreadColor();
      final green = BrotherPalette.byIndex(14).toThreadColor();

      final design = EmbroideryDesign(
        name: 'VIS_TEST',
        targetWidthMm: 20,
        targetHeightMm: 20,
        objects: [
          StitchObject(
            id: 'visible',
            name: 'Red',
            color: red,
            sourceColorArgb: red.argb,
            fillType: StitchFillType.runningStitch,
            stitchAngleDeg: 0,
            densityMm: 0.6,
            stitchLengthMm: 3,
            polygons: const [],
            visible: true,
            stitches: const [
              StitchPoint(0, 0, type: StitchType.jump),
              StitchPoint(5, 5, type: StitchType.stitch),
            ],
          ),
          StitchObject(
            id: 'hidden',
            name: 'Green',
            color: green,
            sourceColorArgb: green.argb,
            fillType: StitchFillType.runningStitch,
            stitchAngleDeg: 0,
            densityMm: 0.6,
            stitchLengthMm: 3,
            polygons: const [],
            visible: false,
            stitches: const [
              StitchPoint(10, 10, type: StitchType.trim),
              StitchPoint(15, 15, type: StitchType.stitch),
            ],
          ),
        ],
      );

      final bytes = exporter.export(design);
      final pecOffset = ByteData.sublistView(bytes).getUint32(8, Endian.little);
      expect(bytes[pecOffset + 48], 0); // Only 1 active color
      expect(bytes[pecOffset + 49], 5); // Red only
    });
  });
}

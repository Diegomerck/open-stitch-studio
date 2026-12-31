import 'package:flutter_test/flutter_test.dart';
import 'package:open_stitch_studio/exporters/brother_palette.dart';

void main() {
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

    test('keeps warm dark browns out of olive/green/gold threads', () {
      for (final rgb in const [
        (75, 55, 20),
        (60, 42, 15),
        (90, 72, 18),
        (48, 30, 10),
        (68, 76, 10),
        (72, 74, 15),
        (70, 75, 15),
      ]) {
        final match = BrotherPalette.findNearest(rgb.$1, rgb.$2, rgb.$3);
        expect(match.index, anyOf(20, 23, 24));
        expect(match.index, isNot(41));
      }
      expect(BrotherPalette.findNearest(85, 92, 12).index, isNot(41));
      expect(BrotherPalette.findNearest(20, 60, 30).index, anyOf(44, 50, 54));
      expect(BrotherPalette.findNearest(55, 78, 12).index, anyOf(41, 50, 56));
    });
  });
}

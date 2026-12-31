import '../models/stitch_object.dart';

/// Entry in the canonical 64-color Brother PEC/PES thread palette.
class BrotherThreadColor {
  const BrotherThreadColor({
    required this.index,
    required this.name,
    required this.r,
    required this.g,
    required this.b,
  });

  /// 1-based Brother PEC palette index (`1..64`).
  final int index;

  /// Official Brother/PEC thread description.
  final String name;

  final int r;
  final int g;
  final int b;

  /// Packed `0xAARRGGBB` color value.
  int get argb =>
      0xFF000000 | ((r & 0xFF) << 16) | ((g & 0xFF) << 8) | (b & 0xFF);

  /// Converts this palette entry to the domain [ThreadColor] model.
  ThreadColor toThreadColor() => ThreadColor(
        r: r,
        g: g,
        b: b,
        name: name,
        brotherIndex: index,
      );
}

/// Standard 64-color Brother PEC thread RGB palette with perceptual nearest-color matching.
class BrotherPalette {
  const BrotherPalette._();

  /// Canonical 64 Brother PEC thread colors (indices 1..64).
  static const List<BrotherThreadColor> colors = [
    BrotherThreadColor(index: 1, name: 'Prussian Blue', r: 14, g: 31, b: 124),
    BrotherThreadColor(index: 2, name: 'Blue', r: 10, g: 85, b: 163),
    BrotherThreadColor(index: 3, name: 'Teal Green', r: 0, g: 135, b: 119),
    BrotherThreadColor(index: 4, name: 'Corn Flower Blue', r: 75, g: 107, b: 175),
    BrotherThreadColor(index: 5, name: 'Red', r: 237, g: 23, b: 31),
    BrotherThreadColor(index: 6, name: 'Reddish Brown', r: 209, g: 92, b: 0),
    BrotherThreadColor(index: 7, name: 'Magenta', r: 145, g: 54, b: 151),
    BrotherThreadColor(index: 8, name: 'Light Lilac', r: 228, g: 154, b: 203),
    BrotherThreadColor(index: 9, name: 'Lilac', r: 145, g: 95, b: 172),
    BrotherThreadColor(index: 10, name: 'Mint Green', r: 158, g: 214, b: 125),
    BrotherThreadColor(index: 11, name: 'Deep Gold', r: 232, g: 169, b: 0),
    BrotherThreadColor(index: 12, name: 'Orange', r: 254, g: 186, b: 53),
    BrotherThreadColor(index: 13, name: 'Yellow', r: 255, g: 255, b: 0),
    BrotherThreadColor(index: 14, name: 'Lime Green', r: 112, g: 188, b: 31),
    BrotherThreadColor(index: 15, name: 'Brass', r: 186, g: 152, b: 0),
    BrotherThreadColor(index: 16, name: 'Silver', r: 168, g: 168, b: 168),
    BrotherThreadColor(index: 17, name: 'Russet Brown', r: 125, g: 111, b: 0),
    BrotherThreadColor(index: 18, name: 'Cream Brown', r: 255, g: 255, b: 179),
    BrotherThreadColor(index: 19, name: 'Pewter', r: 79, g: 85, b: 86),
    BrotherThreadColor(index: 20, name: 'Black', r: 0, g: 0, b: 0),
    BrotherThreadColor(index: 21, name: 'Ultramarine', r: 11, g: 61, b: 145),
    BrotherThreadColor(index: 22, name: 'Royal Purple', r: 119, g: 1, b: 118),
    BrotherThreadColor(index: 23, name: 'Dark Gray', r: 41, g: 49, b: 51),
    BrotherThreadColor(index: 24, name: 'Dark Brown', r: 42, g: 19, b: 1),
    BrotherThreadColor(index: 25, name: 'Deep Rose', r: 246, g: 74, b: 138),
    BrotherThreadColor(index: 26, name: 'Light Brown', r: 178, g: 118, b: 36),
    BrotherThreadColor(index: 27, name: 'Salmon Pink', r: 252, g: 187, b: 197),
    BrotherThreadColor(index: 28, name: 'Vermillion', r: 254, g: 55, b: 15),
    BrotherThreadColor(index: 29, name: 'White', r: 240, g: 240, b: 240),
    BrotherThreadColor(index: 30, name: 'Violet', r: 106, g: 28, b: 138),
    BrotherThreadColor(index: 31, name: 'Seacrest', r: 168, g: 221, b: 196),
    BrotherThreadColor(index: 32, name: 'Sky Blue', r: 37, g: 132, b: 187),
    BrotherThreadColor(index: 33, name: 'Pumpkin', r: 254, g: 179, b: 67),
    BrotherThreadColor(index: 34, name: 'Cream Yellow', r: 255, g: 243, b: 107),
    BrotherThreadColor(index: 35, name: 'Khaki', r: 208, g: 166, b: 96),
    BrotherThreadColor(index: 36, name: 'Clay Brown', r: 209, g: 84, b: 0),
    BrotherThreadColor(index: 37, name: 'Leaf Green', r: 102, g: 186, b: 73),
    BrotherThreadColor(index: 38, name: 'Peacock Blue', r: 19, g: 74, b: 70),
    BrotherThreadColor(index: 39, name: 'Gray', r: 135, g: 135, b: 135),
    BrotherThreadColor(index: 40, name: 'Warm Gray', r: 216, g: 204, b: 198),
    BrotherThreadColor(index: 41, name: 'Dark Olive', r: 67, g: 86, b: 7),
    BrotherThreadColor(index: 42, name: 'Linen', r: 253, g: 217, b: 222),
    BrotherThreadColor(index: 43, name: 'Pink', r: 249, g: 147, b: 188),
    BrotherThreadColor(index: 44, name: 'Deep Green', r: 0, g: 56, b: 34),
    BrotherThreadColor(index: 45, name: 'Lavender', r: 178, g: 175, b: 212),
    BrotherThreadColor(index: 46, name: 'Wisteria Violet', r: 104, g: 106, b: 176),
    BrotherThreadColor(index: 47, name: 'Beige', r: 239, g: 227, b: 185),
    BrotherThreadColor(index: 48, name: 'Carmine', r: 247, g: 56, b: 102),
    BrotherThreadColor(index: 49, name: 'Amber Red', r: 181, g: 75, b: 100),
    BrotherThreadColor(index: 50, name: 'Olive Green', r: 19, g: 43, b: 26),
    BrotherThreadColor(index: 51, name: 'Dark Fuchsia', r: 199, g: 1, b: 86),
    BrotherThreadColor(index: 52, name: 'Tangerine', r: 254, g: 158, b: 50),
    BrotherThreadColor(index: 53, name: 'Light Blue', r: 168, g: 222, b: 235),
    BrotherThreadColor(index: 54, name: 'Emerald Green', r: 0, g: 103, b: 62),
    BrotherThreadColor(index: 55, name: 'Purple', r: 78, g: 41, b: 144),
    BrotherThreadColor(index: 56, name: 'Moss Green', r: 47, g: 126, b: 32),
    BrotherThreadColor(index: 57, name: 'Flesh Pink', r: 255, g: 204, b: 204),
    BrotherThreadColor(index: 58, name: 'Harvest Gold', r: 255, g: 217, b: 17),
    BrotherThreadColor(index: 59, name: 'Electric Blue', r: 9, g: 91, b: 166),
    BrotherThreadColor(index: 60, name: 'Lemon Yellow', r: 240, g: 249, b: 112),
    BrotherThreadColor(index: 61, name: 'Fresh Green', r: 227, g: 243, b: 91),
    BrotherThreadColor(index: 62, name: 'Applique Material', r: 255, g: 153, b: 0),
    BrotherThreadColor(index: 63, name: 'Applique Position', r: 255, g: 240, b: 141),
    BrotherThreadColor(index: 64, name: 'Applique', r: 255, g: 200, b: 200),
  ];

  /// Looks up a Brother palette entry by 1-based [index] (`1..64`).
  static BrotherThreadColor byIndex(int index) {
    final clamped = index.clamp(1, colors.length);
    return colors[clamped - 1];
  }

  /// Finds the nearest Brother thread color to RGB ([r], [g], [b]) using
  /// perceptual redmean weighted distance with low-luminance warm/dark guards
  /// mirrored from Rust `model::palette::find_nearest`.
  static BrotherThreadColor findNearest(int r, int g, int b) {
    final cr = r.clamp(0, 255);
    final cg = g.clamp(0, 255);
    final cb = b.clamp(0, 255);

    for (final entry in colors) {
      if (entry.r == cr && entry.g == cg && entry.b == cb) {
        return entry;
      }
    }

    final lum = 0.2126 * cr + 0.7152 * cg + 0.0722 * cb;
    final maxC = cr > cg ? (cr > cb ? cr : cb) : (cg > cb ? cg : cb);
    final minC = cr < cg ? (cr < cb ? cr : cb) : (cg < cb ? cg : cb);
    final chroma = maxC - minC;

    var best = colors.first;
    var bestDist = double.infinity;

    for (final entry in colors) {
      final rMean = (cr + entry.r) * 0.5;
      final dr = cr - entry.r;
      final dg = cg - entry.g;
      final db = cb - entry.b;
      var dist = (2.0 + rMean / 256.0) * dr * dr +
          4.0 * dg * dg +
          (2.0 + (255.0 - rMean) / 256.0) * db * db;

      if (lum < 115.0 && cg <= cr + 14 && entry.g > entry.r + 4) {
        dist += 45000.0;
      }

      if (lum < 95.0) {
        final entryLum = 0.2126 * entry.r + 0.7152 * entry.g + 0.0722 * entry.b;
        final dLum = lum - entryLum;
        dist += 6.0 * dLum * dLum;

        if (cg <= cr + 14 && entry.index == 17) {
          dist += 18000.0;
        }

        if (lum < 42.0 && maxC < 65) {
          if (chroma <= 18 &&
              entry.index != 20 &&
              entry.index != 23 &&
              entry.index != 24) {
            dist += 25000.0;
          } else if (cr >= cg + 8 &&
              cr > cb + 12 &&
              entry.index != 20 &&
              entry.index != 24) {
            dist += 25000.0;
          }
        }
      }

      if (dist < bestDist) {
        bestDist = dist;
        best = entry;
      }
    }

    return best;
  }

  /// Finds the nearest Brother thread color to a packed `0xAARRGGBB` integer.
  static BrotherThreadColor findNearestArgb(int argb) => findNearest(
        (argb >> 16) & 0xFF,
        (argb >> 8) & 0xFF,
        argb & 0xFF,
      );
}

import 'brother_palette.dart';

/// Supported commercial embroidery thread brands.
enum ThreadBrand {
  brother,
  madeiraPolyneon,
  isacord40;

  String get id => switch (this) {
        ThreadBrand.brother => 'brother',
        ThreadBrand.madeiraPolyneon => 'madeira_polyneon',
        ThreadBrand.isacord40 => 'isacord_40',
      };

  static ThreadBrand fromId(String? raw) {
    if (raw == null) return ThreadBrand.brother;
    for (final b in ThreadBrand.values) {
      if (b.id == raw || b.name == raw) return b;
    }
    return ThreadBrand.brother;
  }
}

/// A single thread spool entry belonging to a commercial [ThreadBrand] chart.
///
/// Pure Dart (zero `package:flutter`, `dart:ui`, or `dart:io` imports).
class ThreadSwatch {
  const ThreadSwatch({
    required this.brand,
    required this.code,
    required this.name,
    required this.r,
    required this.g,
    required this.b,
  });

  final ThreadBrand brand;
  final String code;
  final String name;
  final int r;
  final int g;
  final int b;

  /// Packed `0xAARRGGBB` color integer.
  int get argb =>
      0xFF000000 | ((r & 0xFF) << 16) | ((g & 0xFF) << 8) | (b & 0xFF);

  /// Uppercase CSS hex string (`#RRGGBB`).
  String get hex {
    String h(int v) => (v & 0xFF).toRadixString(16).padLeft(2, '0').toUpperCase();
    return '#${h(r)}${h(g)}${h(b)}';
  }

  /// Nearest canonical 1-based Brother PEC palette index (`1..64`) for `.PES` export.
  int get brotherFallbackIndex {
    if (brand == ThreadBrand.brother) {
      final parsed = int.tryParse(code);
      if (parsed != null && parsed >= 1 && parsed <= 64) {
        return parsed;
      }
    }
    return BrotherPalette.findNearest(r, g, b).index;
  }

  /// Resolves the canonical Brother PEC entry used when encoding binary `.PES`.
  BrotherThreadColor toBrotherFallback() =>
      BrotherPalette.byIndex(brotherFallbackIndex);

  factory ThreadSwatch.fromBrother(BrotherThreadColor c) => ThreadSwatch(
        brand: ThreadBrand.brother,
        code: '${c.index}',
        name: c.name,
        r: c.r,
        g: c.g,
        b: c.b,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ThreadSwatch &&
          other.brand == brand &&
          other.code == code &&
          other.r == r &&
          other.g == g &&
          other.b == b);

  @override
  int get hashCode => Object.hash(brand, code, r, g, b);
}

/// Commercial embroidery thread chart database with perceptual redmean
/// nearest-swatch matching and cross-brand conversion.
class ThreadCharts {
  const ThreadCharts._();

  /// Canonical 64-color Brother PEC/PES thread chart.
  static final List<ThreadSwatch> brother = List<ThreadSwatch>.unmodifiable(
    BrotherPalette.colors.map(ThreadSwatch.fromBrother),
  );

  /// Madeira Polyneon 40 polyester chart (48 core production colors).
  static const List<ThreadSwatch> madeiraPolyneon = [
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1801', name: 'Super White', r: 245, g: 245, b: 242),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1800', name: 'Black', r: 15, g: 15, b: 15),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1811', name: 'Silver', r: 184, g: 186, b: 188),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1810', name: 'Smoke Gray', r: 120, g: 123, b: 126),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1841', name: 'Charcoal', r: 58, g: 62, b: 68),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1803', name: 'Cream', r: 244, g: 234, b: 204),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1823', name: 'Pale Yellow', r: 252, g: 240, b: 132),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1824', name: 'Yellow', r: 255, g: 224, b: 0),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1825', name: 'Gold', r: 242, g: 185, b: 15),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1861', name: 'Antique Gold', r: 204, g: 148, b: 36),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1865', name: 'Orange', r: 250, g: 118, b: 22),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1863', name: 'Tangerine', r: 255, g: 156, b: 48),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1837', name: 'Coral', r: 240, g: 98, b: 82),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1838', name: 'Tomato Red', r: 228, g: 52, b: 34),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1839', name: 'Christmas Red', r: 214, g: 26, b: 32),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1836', name: 'Crimson', r: 176, g: 18, b: 38),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1835', name: 'Burgundy', r: 122, g: 22, b: 40),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1822', name: 'Baby Pink', r: 248, g: 188, b: 202),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1821', name: 'Rose Pink', r: 240, g: 128, b: 162),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1819', name: 'Hot Pink', r: 232, g: 52, b: 126),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1816', name: 'Magenta', r: 188, g: 30, b: 116),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1831', name: 'Lavender', r: 182, g: 158, b: 212),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1832', name: 'Violet', r: 128, g: 76, b: 174),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1833', name: 'Purple', r: 88, g: 36, b: 136),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1834', name: 'Deep Plum', r: 64, g: 20, b: 86),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1846', name: 'Ice Blue', r: 176, g: 220, b: 240),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1845', name: 'Sky Blue', r: 92, g: 174, b: 226),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1844', name: 'Azure Blue', r: 34, g: 126, b: 204),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1843', name: 'Royal Blue', r: 22, g: 76, b: 168),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1842', name: 'Navy', r: 18, g: 36, b: 92),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1876', name: 'Aqua', r: 58, g: 196, b: 204),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1878', name: 'Turquoise', r: 0, g: 156, b: 168),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1879', name: 'Teal', r: 0, g: 112, b: 116),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1848', name: 'Mint', r: 148, g: 218, b: 162),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1849', name: 'Lime Green', r: 126, g: 198, b: 42),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1850', name: 'Kelly Green', r: 36, g: 154, b: 68),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1851', name: 'Emerald', r: 0, g: 118, b: 68),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1852', name: 'Forest Green', r: 18, g: 78, b: 42),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1854', name: 'Olive', r: 108, g: 118, b: 44),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1855', name: 'Army Green', r: 70, g: 82, b: 46),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1856', name: 'Sand', r: 214, g: 192, b: 148),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1857', name: 'Tan', r: 194, g: 148, b: 96),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1859', name: 'Chestnut', r: 154, g: 92, b: 48),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1858', name: 'Chocolate', r: 92, g: 50, b: 28),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1860', name: 'Espresso', r: 52, g: 28, b: 18),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1871', name: 'Copper', r: 188, g: 106, b: 56),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1882', name: 'Peach', r: 248, g: 192, b: 158),
    ThreadSwatch(brand: ThreadBrand.madeiraPolyneon, code: '1890', name: 'Neon Yellow', r: 238, g: 252, b: 28),
  ];

  /// Isacord 40 polyester embroidery thread chart (48 core production colors).
  static const List<ThreadSwatch> isacord40 = [
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '0015', name: 'White', r: 246, g: 246, b: 243),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '0020', name: 'Black', r: 12, g: 12, b: 14),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '0145', name: 'Sterling', r: 192, g: 195, b: 198),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '0131', name: 'Smoke', r: 132, g: 136, b: 140),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '0108', name: 'Anthracite', r: 62, g: 66, b: 70),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '0761', name: 'Ivory', r: 244, g: 234, b: 202),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '0520', name: 'Daffodil', r: 252, g: 238, b: 112),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '0504', name: 'Yellow', r: 255, g: 222, b: 0),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '0704', name: 'Gold', r: 238, g: 180, b: 20),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '0822', name: 'Vegas Gold', r: 198, g: 158, b: 76),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '1102', name: 'Pumpkin', r: 244, g: 112, b: 22),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '1010', name: 'Orange', r: 254, g: 148, b: 36),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '1532', name: 'Coral Reef', r: 242, g: 102, b: 92),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '1800', name: 'Wildfire', r: 228, g: 48, b: 36),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '1902', name: 'Poinsettia', r: 212, g: 24, b: 34),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '1904', name: 'Cardinal', r: 172, g: 16, b: 36),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '2115', name: 'Burgundy', r: 118, g: 20, b: 42),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '2564', name: 'Blush Pink', r: 248, g: 190, b: 204),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '2550', name: 'Bubblegum', r: 242, g: 124, b: 164),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '2520', name: 'Fuchsia', r: 224, g: 46, b: 124),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '2702', name: 'Berry', r: 178, g: 28, b: 106),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '2920', name: 'Lilac', r: 184, g: 160, b: 214),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '2910', name: 'Violet', r: 126, g: 72, b: 172),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '2900', name: 'Deep Purple', r: 84, g: 34, b: 132),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '3040', name: 'Eggplant', r: 62, g: 22, b: 84),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '3761', name: 'Powder Blue', r: 174, g: 218, b: 238),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '3820', name: 'Celestial', r: 88, g: 170, b: 224),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '3640', name: 'Sapphire', r: 30, g: 118, b: 198),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '3622', name: 'Royal', r: 20, g: 72, b: 162),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '3544', name: 'Navy', r: 16, g: 34, b: 88),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '4114', name: 'Caribbean', r: 54, g: 194, b: 202),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '4220', name: 'Peacock', r: 0, g: 152, b: 166),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '4174', name: 'Teal', r: 0, g: 108, b: 114),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '5324', name: 'Spearmint', r: 146, g: 214, b: 160),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '5610', name: 'Lime', r: 120, g: 194, b: 40),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '5510', name: 'Emerald', r: 34, g: 148, b: 68),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '5633', name: 'Shamrock', r: 0, g: 116, b: 64),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '5415', name: 'Forest', r: 18, g: 74, b: 40),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '5740', name: 'Moss', r: 104, g: 116, b: 42),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '5940', name: 'Olive Drab', r: 68, g: 78, b: 44),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '0842', name: 'Khaki', r: 210, g: 188, b: 142),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '0932', name: 'Camel', r: 188, g: 142, b: 92),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '1141', name: 'Cinnamon', r: 148, g: 88, b: 46),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '1366', name: 'Dark Brown', r: 88, g: 48, b: 26),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '1375', name: 'Espresso', r: 48, g: 26, b: 16),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '0941', name: 'Bronze', r: 176, g: 108, b: 56),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '1755', name: 'Peach', r: 248, g: 194, b: 162),
    ThreadSwatch(brand: ThreadBrand.isacord40, code: '0542', name: 'Safety Yellow', r: 236, g: 250, b: 34),
  ];

  static List<ThreadSwatch> swatchesFor(ThreadBrand brand) => switch (brand) {
        ThreadBrand.brother => brother,
        ThreadBrand.madeiraPolyneon => madeiraPolyneon,
        ThreadBrand.isacord40 => isacord40,
      };

  static ThreadSwatch? findByCode(ThreadBrand brand, String code) {
    final normalized = code.trim();
    for (final s in swatchesFor(brand)) {
      if (s.code == normalized) return s;
    }
    return null;
  }

  /// Finds the perceptually nearest swatch in [brand] using redmean distance.
  static ThreadSwatch findNearest(ThreadBrand brand, int r, int g, int b) {
    if (brand == ThreadBrand.brother) {
      return ThreadSwatch.fromBrother(BrotherPalette.findNearest(r, g, b));
    }
    final cr = r.clamp(0, 255);
    final cg = g.clamp(0, 255);
    final cb = b.clamp(0, 255);
    final list = swatchesFor(brand);

    for (final s in list) {
      if (s.r == cr && s.g == cg && s.b == cb) return s;
    }

    var best = list.first;
    var bestDist = double.infinity;
    for (final s in list) {
      final rMean = (cr + s.r) * 0.5;
      final dr = cr - s.r;
      final dg = cg - s.g;
      final db = cb - s.b;
      final dist = (2.0 + rMean / 256.0) * dr * dr +
          4.0 * dg * dg +
          (2.0 + (255.0 - rMean) / 256.0) * db * db;
      if (dist < bestDist) {
        bestDist = dist;
        best = s;
      }
    }
    return best;
  }

  /// Converts a swatch from any brand to its nearest match in [targetBrand].
  static ThreadSwatch convertBrand(ThreadSwatch swatch, ThreadBrand targetBrand) {
    if (swatch.brand == targetBrand) return swatch;
    return findNearest(targetBrand, swatch.r, swatch.g, swatch.b);
  }
}

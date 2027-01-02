import 'dart:math' as math;

import 'brother_palette.dart';

/// Supported commercial embroidery thread brands.
enum ThreadBrand {
  brother,
  madeiraPolyneon,
  isacord40,
  robisonAnton,
  sulkyRayon40,
  dmcEmbroidery;

  String get id => switch (this) {
        ThreadBrand.brother => 'brother',
        ThreadBrand.madeiraPolyneon => 'madeira_polyneon',
        ThreadBrand.isacord40 => 'isacord_40',
        ThreadBrand.robisonAnton => 'robison_anton',
        ThreadBrand.sulkyRayon40 => 'sulky_rayon_40',
        ThreadBrand.dmcEmbroidery => 'dmc_embroidery',
      };

  String get displayName => switch (this) {
        ThreadBrand.brother => 'Brother',
        ThreadBrand.madeiraPolyneon => 'Madeira Polyneon',
        ThreadBrand.isacord40 => 'Isacord 40',
        ThreadBrand.robisonAnton => 'Robison-Anton',
        ThreadBrand.sulkyRayon40 => 'Sulky Rayon 40',
        ThreadBrand.dmcEmbroidery => 'DMC Embroidery',
      };

  String get shortLabel => switch (this) {
        ThreadBrand.brother => 'Brother',
        ThreadBrand.madeiraPolyneon => 'Madeira',
        ThreadBrand.isacord40 => 'Isacord',
        ThreadBrand.robisonAnton => 'R-A',
        ThreadBrand.sulkyRayon40 => 'Sulky',
        ThreadBrand.dmcEmbroidery => 'DMC',
      };

  static ThreadBrand fromId(String? raw) {
    if (raw == null) return ThreadBrand.brother;
    for (final b in ThreadBrand.values) {
      if (b.id == raw || b.name == raw) return b;
    }
    return ThreadBrand.brother;
  }
}

/// CIELAB color coordinate (D65 illuminant).
class LabColor {
  const LabColor(this.l, this.a, this.b);

  final double l;
  final double a;
  final double b;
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
    return ThreadCharts.findNearestBrotherIndexLab(r, g, b);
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

/// Converts sRGB (0..255) to perceptual CIELAB (D65 reference white).
LabColor rgbToLab(int r, int g, int b) {
  double linearize(int channel) {
    final v = channel.clamp(0, 255) / 255.0;
    return v <= 0.04045
        ? v / 12.92
        : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  }

  final rl = linearize(r);
  final gl = linearize(g);
  final bl = linearize(b);

  // sRGB D65 to XYZ (scaled 0..100).
  final x = (rl * 0.4124564 + gl * 0.3575761 + bl * 0.1804375) * 100.0;
  final y = (rl * 0.2126729 + gl * 0.7151522 + bl * 0.0721750) * 100.0;
  final z = (rl * 0.0193339 + gl * 0.1191920 + bl * 0.9503041) * 100.0;

  double f(double t) {
    const delta = 6.0 / 29.0;
    const delta3 = delta * delta * delta;
    if (t > delta3) return math.pow(t, 1.0 / 3.0).toDouble();
    return t / (3.0 * delta * delta) + 4.0 / 29.0;
  }

  const xn = 95.047;
  const yn = 100.000;
  const zn = 108.883;

  final fx = f(x / xn);
  final fy = f(y / yn);
  final fz = f(z / zn);

  return LabColor(
    116.0 * fy - 16.0,
    500.0 * (fx - fy),
    200.0 * (fy - fz),
  );
}

/// Computes the CIEDE2000 (ΔE00) perceptual color difference between two
/// [LabColor] values (0.0 = identical, ~1.0 = just noticeable, >10 = distinct).
double deltaE2000(LabColor c1, LabColor c2) {
  final l1 = c1.l, a1 = c1.a, b1 = c1.b;
  final l2 = c2.l, a2 = c2.a, b2 = c2.b;

  final cStar1 = math.sqrt(a1 * a1 + b1 * b1);
  final cStar2 = math.sqrt(a2 * a2 + b2 * b2);
  final avgCStar = 0.5 * (cStar1 + cStar2);

  final avgCStar7 = math.pow(avgCStar, 7).toDouble();
  const pow25_7 = 6103515625.0; // 25^7
  final g = 0.5 * (1.0 - math.sqrt(avgCStar7 / (avgCStar7 + pow25_7)));

  final a1p = (1.0 + g) * a1;
  final a2p = (1.0 + g) * a2;
  final c1p = math.sqrt(a1p * a1p + b1 * b1);
  final c2p = math.sqrt(a2p * a2p + b2 * b2);

  double hueDeg(double y, double x) {
    if (y == 0.0 && x == 0.0) return 0.0;
    final deg = math.atan2(y, x) * 180.0 / math.pi;
    return deg < 0.0 ? deg + 360.0 : deg;
  }

  final h1p = hueDeg(b1, a1p);
  final h2p = hueDeg(b2, a2p);

  final dLp = l2 - l1;
  final dCp = c2p - c1p;

  double dhp;
  if (c1p * c2p == 0.0) {
    dhp = 0.0;
  } else {
    final diff = h2p - h1p;
    if (diff.abs() <= 180.0) {
      dhp = diff;
    } else if (diff > 180.0) {
      dhp = diff - 360.0;
    } else {
      dhp = diff + 360.0;
    }
  }
  final dHp =
      2.0 * math.sqrt(c1p * c2p) * math.sin((dhp * 0.5) * math.pi / 180.0);

  final avgLp = 0.5 * (l1 + l2);
  final avgCp = 0.5 * (c1p + c2p);

  double avgHp;
  if (c1p * c2p == 0.0) {
    avgHp = h1p + h2p;
  } else if ((h1p - h2p).abs() <= 180.0) {
    avgHp = 0.5 * (h1p + h2p);
  } else if (h1p + h2p < 360.0) {
    avgHp = 0.5 * (h1p + h2p + 360.0);
  } else {
    avgHp = 0.5 * (h1p + h2p - 360.0);
  }

  double cosDeg(double d) => math.cos(d * math.pi / 180.0);
  double sinDeg(double d) => math.sin(d * math.pi / 180.0);

  final t = 1.0 -
      0.17 * cosDeg(avgHp - 30.0) +
      0.24 * cosDeg(2.0 * avgHp) +
      0.32 * cosDeg(3.0 * avgHp + 6.0) -
      0.20 * cosDeg(4.0 * avgHp - 63.0);

  final dTheta = 30.0 * math.exp(-math.pow((avgHp - 275.0) / 25.0, 2));
  final avgCp7 = math.pow(avgCp, 7).toDouble();
  final rc = 2.0 * math.sqrt(avgCp7 / (avgCp7 + pow25_7));
  final lp50sq = (avgLp - 50.0) * (avgLp - 50.0);
  final sl = 1.0 + (0.015 * lp50sq) / math.sqrt(20.0 + lp50sq);
  final sc = 1.0 + 0.045 * avgCp;
  final sh = 1.0 + 0.015 * avgCp * t;
  final rt = -sinDeg(2.0 * dTheta) * rc;

  final dl = dLp / sl;
  final dc = dCp / sc;
  final dh = dHp / sh;

  final val = dl * dl + dc * dc + dh * dh + rt * dc * dh;
  return val <= 0.0 ? 0.0 : math.sqrt(val);
}

/// Commercial embroidery thread chart database with perceptual CIELAB
/// CIEDE2000 (ΔE00) nearest-swatch matching and cross-brand conversion.
class ThreadCharts {
  const ThreadCharts._();

  /// Computes CIEDE2000 perceptual color distance between two sRGB triples.
  static double deltaE(int r1, int g1, int b1, int r2, int g2, int b2) =>
      deltaE2000(rgbToLab(r1, g1, b1), rgbToLab(r2, g2, b2));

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

  /// Robison-Anton 40 Super Strength Rayon / Poly chart (44 core colors).
  static const List<ThreadSwatch> robisonAnton = [
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2297', name: 'Snow White', r: 248, g: 248, b: 245),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2296', name: 'Jet Black', r: 14, g: 14, b: 16),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2342', name: 'Silver Moon', r: 192, g: 194, b: 198),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2344', name: 'Steel Gray', r: 122, g: 126, b: 132),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2505', name: 'Charcoal', r: 54, g: 58, b: 64),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2200', name: 'Natural', r: 242, g: 232, b: 204),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2249', name: 'Lemon', r: 254, g: 242, b: 102),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2218', name: 'Yellow', r: 255, g: 218, b: 0),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2256', name: 'Gold', r: 236, g: 176, b: 22),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2408', name: 'Old Gold', r: 194, g: 144, b: 42),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2215', name: 'Orange', r: 252, g: 112, b: 24),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2364', name: 'Sienna', r: 236, g: 136, b: 46),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2281', name: 'Coral', r: 244, g: 98, b: 88),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2263', name: 'Scarlet', r: 226, g: 44, b: 36),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2240', name: 'Pro Red', r: 208, g: 22, b: 34),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2284', name: 'Cardinal', r: 168, g: 18, b: 38),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2295', name: 'Burgundy', r: 114, g: 20, b: 44),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2223', name: 'Pink', r: 246, g: 184, b: 200),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2274', name: 'Rose', r: 236, g: 118, b: 158),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2399', name: 'Hot Pink', r: 226, g: 48, b: 122),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2397', name: 'Fuchsia', r: 182, g: 30, b: 112),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2229', name: 'Lilac', r: 184, g: 156, b: 212),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2230', name: 'Purple', r: 108, g: 48, b: 152),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2406', name: 'Eggplant', r: 66, g: 22, b: 88),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2288', name: 'Baby Blue', r: 170, g: 216, b: 238),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2250', name: 'Sky Blue', r: 86, g: 168, b: 224),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2286', name: 'Columbia Blue', r: 44, g: 128, b: 204),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2227', name: 'Royal', r: 24, g: 72, b: 166),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2212', name: 'Navy', r: 18, g: 36, b: 92),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2309', name: 'Aqua', r: 52, g: 192, b: 200),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2252', name: 'Turquoise', r: 0, g: 150, b: 164),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2456', name: 'Teal', r: 0, g: 108, b: 112),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2251', name: 'Mint', r: 146, g: 214, b: 162),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2378', name: 'Lime', r: 124, g: 196, b: 42),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2217', name: 'Kelly Green', r: 34, g: 152, b: 68),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2270', name: 'Emerald', r: 0, g: 116, b: 66),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2279', name: 'Dark Green', r: 18, g: 74, b: 40),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2440', name: 'Olive', r: 106, g: 118, b: 44),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2335', name: 'Sand', r: 212, g: 190, b: 144),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2220', name: 'Tan', r: 190, g: 144, b: 92),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2357', name: 'Chestnut', r: 148, g: 88, b: 48),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2203', name: 'Chocolate', r: 88, g: 48, b: 26),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2409', name: 'Bronze', r: 178, g: 108, b: 56),
    ThreadSwatch(brand: ThreadBrand.robisonAnton, code: '2275', name: 'Peach', r: 248, g: 192, b: 160),
  ];

  /// Sulky Rayon 40 embroidery thread chart (44 core colors).
  static const List<ThreadSwatch> sulkyRayon40 = [
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1001', name: 'Bright White', r: 248, g: 248, b: 246),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1005', name: 'Black', r: 12, g: 12, b: 14),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1011', name: 'Silver Gray', r: 188, g: 190, b: 194),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1220', name: 'Slate Gray', r: 118, g: 122, b: 128),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1295', name: 'Charcoal', r: 58, g: 62, b: 68),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1082', name: 'Ecru', r: 240, g: 228, b: 198),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1061', name: 'Pale Yellow', r: 252, g: 240, b: 124),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1124', name: 'Sun Yellow', r: 255, g: 220, b: 12),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1024', name: 'Goldenrod', r: 238, g: 178, b: 18),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1171', name: 'Antique Gold', r: 198, g: 148, b: 38),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1078', name: 'Tangerine', r: 252, g: 122, b: 26),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1065', name: 'Orange', r: 254, g: 152, b: 44),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1158', name: 'Coral', r: 242, g: 98, b: 86),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1181', name: 'Tangerine Red', r: 224, g: 48, b: 34),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1147', name: 'Christmas Red', r: 210, g: 24, b: 34),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1039', name: 'True Red', r: 174, g: 18, b: 40),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1035', name: 'Dk Burgundy', r: 116, g: 22, b: 42),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1115', name: 'Lt Pink', r: 248, g: 188, b: 204),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1109', name: 'Rose Pink', r: 238, g: 122, b: 160),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1154', name: 'Deep Rose', r: 226, g: 52, b: 124),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1191', name: 'Magenta', r: 184, g: 30, b: 114),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1032', name: 'Med Lavender', r: 182, g: 154, b: 212),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1193', name: 'Purple', r: 112, g: 52, b: 156),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1294', name: 'Deep Plum', r: 64, g: 22, b: 86),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1043', name: 'Ice Blue', r: 172, g: 218, b: 240),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1074', name: 'Sky Blue', r: 88, g: 172, b: 226),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1076', name: 'Delft Blue', r: 34, g: 122, b: 200),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1029', name: 'Royal Blue', r: 22, g: 72, b: 166),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1044', name: 'Dk Navy', r: 16, g: 34, b: 90),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1198', name: 'Aqua', r: 54, g: 194, b: 202),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1045', name: 'Turquoise', r: 0, g: 152, b: 166),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1275', name: 'Deep Teal', r: 0, g: 110, b: 116),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1212', name: 'Mint', r: 148, g: 216, b: 162),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1103', name: 'Lime Green', r: 126, g: 198, b: 42),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1051', name: 'Christmas Green', r: 34, g: 152, b: 68),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1278', name: 'Emerald', r: 0, g: 116, b: 66),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1177', name: 'Forest Green', r: 18, g: 76, b: 42),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1175', name: 'Olive', r: 106, g: 118, b: 44),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1170', name: 'Beige', r: 214, g: 192, b: 148),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1172', name: 'Tan', r: 192, g: 146, b: 94),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1130', name: 'Chestnut', r: 152, g: 90, b: 48),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1059', name: 'Chocolate', r: 90, g: 48, b: 26),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1056', name: 'Copper', r: 182, g: 106, b: 56),
    ThreadSwatch(brand: ThreadBrand.sulkyRayon40, code: '1148', name: 'Peach', r: 248, g: 194, b: 162),
  ];

  /// DMC 6-strand Embroidery Floss chart (44 core colors).
  static const List<ThreadSwatch> dmcEmbroidery = [
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: 'B5200', name: 'Snow White', r: 252, g: 252, b: 250),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '310', name: 'Black', r: 10, g: 10, b: 12),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '318', name: 'Light Steel Gray', r: 171, g: 171, b: 171),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '414', name: 'Dark Steel Gray', r: 140, g: 140, b: 140),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '3799', name: 'Very Dark Pewter', r: 66, g: 66, b: 66),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: 'ECRU', name: 'Ecru', r: 240, g: 234, b: 218),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '3078', name: 'Very Light Yellow', r: 253, g: 249, b: 205),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '444', name: 'Dark Lemon', r: 255, g: 214, b: 0),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '972', name: 'Deep Canary', r: 255, g: 181, b: 21),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '729', name: 'Med Old Gold', r: 208, g: 165, b: 62),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '947', name: 'Burnt Orange', r: 255, g: 123, b: 77),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '740', name: 'Tangerine', r: 255, g: 139, b: 0),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '351', name: 'Coral', r: 233, g: 106, b: 103),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '666', name: 'Bright Red', r: 227, g: 29, b: 66),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '321', name: 'Red', r: 199, g: 43, b: 59),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '816', name: 'Garnet', r: 151, g: 11, b: 35),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '814', name: 'Dark Garnet', r: 123, g: 0, b: 27),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '818', name: 'Baby Pink', r: 255, g: 223, b: 217),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '603', name: 'Cranberry', r: 255, g: 164, b: 190),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '602', name: 'Med Cranberry', r: 226, g: 72, b: 116),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '718', name: 'Plum', r: 156, g: 36, b: 98),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '210', name: 'Med Lavender', r: 195, g: 159, b: 195),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '552', name: 'Med Violet', r: 128, g: 58, b: 107),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '550', name: 'Very Dark Violet', r: 92, g: 24, b: 78),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '3756', name: 'Ultra V Lt Baby Blue', r: 238, g: 252, b: 252),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '809', name: 'Delft Blue', r: 148, g: 168, b: 198),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '798', name: 'Dk Delft Blue', r: 70, g: 106, b: 138),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '820', name: 'Very Dark Royal', r: 14, g: 54, b: 92),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '311', name: 'Med Navy', r: 28, g: 80, b: 102),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '3846', name: 'Lt Bright Turquoise', r: 6, g: 227, b: 230),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '3844', name: 'Dk Bright Turquoise', r: 18, g: 174, b: 202),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '3808', name: 'Ultra V Dk Turquoise', r: 54, g: 105, b: 112),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '955', name: 'Light Nile Green', r: 162, g: 214, b: 173),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '906', name: 'Med Parrot Green', r: 127, g: 179, b: 53),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '700', name: 'Bright Green', r: 7, g: 115, b: 27),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '699', name: 'Green', r: 5, g: 101, b: 23),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '890', name: 'Ultra Dark Pistachio', r: 23, g: 73, b: 35),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '732', name: 'Olive Green', r: 148, g: 140, b: 54),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '842', name: 'Very Lt Beige Brown', r: 209, g: 186, b: 161),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '436', name: 'Tan', r: 203, g: 144, b: 81),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '434', name: 'Light Brown', r: 152, g: 94, b: 51),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '3371', name: 'Black Brown', r: 30, g: 17, b: 8),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '921', name: 'Copper', r: 198, g: 98, b: 24),
    ThreadSwatch(brand: ThreadBrand.dmcEmbroidery, code: '353', name: 'Peach', r: 254, g: 215, b: 204),
  ];

  static final List<LabColor> _brotherLabs = List<LabColor>.unmodifiable(
    BrotherPalette.colors.map((c) => rgbToLab(c.r, c.g, c.b)),
  );

  static final Map<ThreadBrand, List<LabColor>> _brandLabsCache = {
    ThreadBrand.brother: _brotherLabs,
    ThreadBrand.madeiraPolyneon: List<LabColor>.unmodifiable(
      madeiraPolyneon.map((s) => rgbToLab(s.r, s.g, s.b)),
    ),
    ThreadBrand.isacord40: List<LabColor>.unmodifiable(
      isacord40.map((s) => rgbToLab(s.r, s.g, s.b)),
    ),
    ThreadBrand.robisonAnton: List<LabColor>.unmodifiable(
      robisonAnton.map((s) => rgbToLab(s.r, s.g, s.b)),
    ),
    ThreadBrand.sulkyRayon40: List<LabColor>.unmodifiable(
      sulkyRayon40.map((s) => rgbToLab(s.r, s.g, s.b)),
    ),
    ThreadBrand.dmcEmbroidery: List<LabColor>.unmodifiable(
      dmcEmbroidery.map((s) => rgbToLab(s.r, s.g, s.b)),
    ),
  };

  /// Finds the nearest 1-based Brother PEC index using CIELAB ΔE00.
  static int findNearestBrotherIndexLab(int r, int g, int b) {
    final cr = r.clamp(0, 255);
    final cg = g.clamp(0, 255);
    final cb = b.clamp(0, 255);
    for (final c in BrotherPalette.colors) {
      if (c.r == cr && c.g == cg && c.b == cb) return c.index;
    }
    final target = rgbToLab(cr, cg, cb);
    var bestIdx = BrotherPalette.colors.first.index;
    var bestDist = double.infinity;
    for (var i = 0; i < BrotherPalette.colors.length; i++) {
      final d = deltaE2000(target, _brotherLabs[i]);
      if (d < bestDist) {
        bestDist = d;
        bestIdx = BrotherPalette.colors[i].index;
      }
    }
    return bestIdx;
  }

  static List<ThreadSwatch> swatchesFor(ThreadBrand brand) => switch (brand) {
        ThreadBrand.brother => brother,
        ThreadBrand.madeiraPolyneon => madeiraPolyneon,
        ThreadBrand.isacord40 => isacord40,
        ThreadBrand.robisonAnton => robisonAnton,
        ThreadBrand.sulkyRayon40 => sulkyRayon40,
        ThreadBrand.dmcEmbroidery => dmcEmbroidery,
      };

  static ThreadSwatch? findByCode(ThreadBrand brand, String code) {
    final normalized = code.trim();
    for (final s in swatchesFor(brand)) {
      if (s.code == normalized) return s;
    }
    return null;
  }

  /// Finds the perceptually nearest swatch in [brand] using CIELAB CIEDE2000 (ΔE00).
  static ThreadSwatch findNearest(ThreadBrand brand, int r, int g, int b) {
    final cr = r.clamp(0, 255);
    final cg = g.clamp(0, 255);
    final cb = b.clamp(0, 255);
    final list = swatchesFor(brand);

    for (final s in list) {
      if (s.r == cr && s.g == cg && s.b == cb) return s;
    }

    final labs = _brandLabsCache[brand]!;
    final target = rgbToLab(cr, cg, cb);
    var best = list.first;
    var bestDist = double.infinity;
    for (var i = 0; i < list.length; i++) {
      final dist = deltaE2000(target, labs[i]);
      if (dist < bestDist) {
        bestDist = dist;
        best = list[i];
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

import 'dart:math' as math;

import '../src/rust/model/geometry.dart';

/// Handle symmetry mode for a cubic Bézier anchor node.
enum BezierNodeMode {
  corner,
  smooth,
  symmetric,
}

/// Editable anchor point with optional incoming/outgoing cubic Bézier control
/// handles (stored in absolute millimeter coordinates).
class BezierAnchor {
  const BezierAnchor({
    required this.position,
    this.inHandle,
    this.outHandle,
    this.mode = BezierNodeMode.corner,
  });

  final Point2D position;
  final Point2D? inHandle;
  final Point2D? outHandle;
  final BezierNodeMode mode;

  static const Object _unset = Object();

  BezierAnchor copyWith({
    Point2D? position,
    Object? inHandle = _unset,
    Object? outHandle = _unset,
    BezierNodeMode? mode,
  }) {
    return BezierAnchor(
      position: position ?? this.position,
      inHandle: identical(inHandle, _unset) ? this.inHandle : inHandle as Point2D?,
      outHandle:
          identical(outHandle, _unset) ? this.outHandle : outHandle as Point2D?,
      mode: mode ?? this.mode,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'pos': <double>[position.x, position.y],
        if (inHandle != null) 'in': <double>[inHandle!.x, inHandle!.y],
        if (outHandle != null) 'out': <double>[outHandle!.x, outHandle!.y],
        'mode': mode.name,
      };

  static Point2D? _parsePoint(dynamic raw) {
    if (raw is List && raw.length >= 2) {
      final x = raw[0];
      final y = raw[1];
      if (x is num && y is num && x.isFinite && y.isFinite) {
        return Point2D(x: x.toDouble(), y: y.toDouble());
      }
    } else if (raw is Map) {
      final x = raw['x'];
      final y = raw['y'];
      if (x is num && y is num && x.isFinite && y.isFinite) {
        return Point2D(x: x.toDouble(), y: y.toDouble());
      }
    }
    return null;
  }

  factory BezierAnchor.fromJson(Map<String, dynamic> json) {
    final pos = _parsePoint(json['pos']);
    if (pos == null) {
      throw const FormatException('Invalid BezierAnchor position in JSON');
    }
    final modeName = json['mode'];
    var mode = BezierNodeMode.corner;
    if (modeName is String) {
      for (final m in BezierNodeMode.values) {
        if (m.name == modeName) {
          mode = m;
          break;
        }
      }
    }
    return BezierAnchor(
      position: pos,
      inHandle: json['in'] == null ? null : _parsePoint(json['in']),
      outHandle: json['out'] == null ? null : _parsePoint(json['out']),
      mode: mode,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BezierAnchor &&
          other.position.x == position.x &&
          other.position.y == position.y &&
          _samePoint(other.inHandle, inHandle) &&
          _samePoint(other.outHandle, outHandle) &&
          other.mode == mode);

  @override
  int get hashCode => Object.hash(
        position.x,
        position.y,
        inHandle?.x,
        inHandle?.y,
        outHandle?.x,
        outHandle?.y,
        mode,
      );
}

bool _samePoint(Point2D? a, Point2D? b) {
  if (a == null && b == null) return true;
  if (a == null || b == null) return false;
  return a.x == b.x && a.y == b.y;
}

/// Optional cubic Bézier metadata stored alongside a flattened [StudioObject]
/// polygon so curves remain editable and persist cleanly in `.ostitch` v2 JSON.
class StudioBezierPath {
  const StudioBezierPath({
    required this.anchors,
    required this.closed,
  });

  final List<BezierAnchor> anchors;
  final bool closed;

  StudioBezierPath copyWith({
    List<BezierAnchor>? anchors,
    bool? closed,
  }) {
    return StudioBezierPath(
      anchors: anchors ?? this.anchors,
      closed: closed ?? this.closed,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'closed': closed,
        'anchors': anchors.map((a) => a.toJson()).toList(growable: false),
      };

  factory StudioBezierPath.fromJson(Map<String, dynamic> json) {
    final rawAnchors = json['anchors'];
    if (rawAnchors is! List) {
      throw const FormatException('Invalid StudioBezierPath anchors list');
    }
    final anchors = rawAnchors.map((e) {
      if (e is! Map<String, dynamic>) {
        throw const FormatException('Invalid BezierAnchor entry');
      }
      return BezierAnchor.fromJson(e);
    }).toList(growable: false);
    final closed = json['closed'] is bool ? json['closed'] as bool : false;
    return StudioBezierPath(anchors: anchors, closed: closed);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! StudioBezierPath || other.closed != closed) return false;
    if (other.anchors.length != anchors.length) return false;
    for (var i = 0; i < anchors.length; i++) {
      if (other.anchors[i] != anchors[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(closed, Object.hashAll(anchors));
}

/// Evaluates a cubic Bézier curve at parameter [t] in `[0, 1]`.
Point2D evaluateCubicBezier(
  Point2D p0,
  Point2D p1,
  Point2D p2,
  Point2D p3,
  double t,
) {
  final u = 1.0 - t;
  final tt = t * t;
  final uu = u * u;
  final uuu = uu * u;
  final ttt = tt * t;
  final x = uuu * p0.x + 3.0 * uu * t * p1.x + 3.0 * u * tt * p2.x + ttt * p3.x;
  final y = uuu * p0.y + 3.0 * uu * t * p1.y + 3.0 * u * tt * p2.y + ttt * p3.y;
  return Point2D(x: x, y: y);
}

double _distSq(Point2D a, Point2D b) {
  final dx = b.x - a.x;
  final dy = b.y - a.y;
  return dx * dx + dy * dy;
}

double _pointToLineDist(Point2D p, Point2D a, Point2D b) {
  final dx = b.x - a.x;
  final dy = b.y - a.y;
  final lenSq = dx * dx + dy * dy;
  if (lenSq <= 1e-12) {
    return math.sqrt(_distSq(p, a));
  }
  return ((p.x - a.x) * dy - (p.y - a.y) * dx).abs() / math.sqrt(lenSq);
}

void _subdivideCubic(
  Point2D p0,
  Point2D p1,
  Point2D p2,
  Point2D p3,
  double tol,
  int depth,
  List<Point2D> out,
) {
  final d1 = _pointToLineDist(p1, p0, p3);
  final d2 = _pointToLineDist(p2, p0, p3);
  final chordDegenerate = _distSq(p0, p3) <= 1e-9;
  final maxErr = chordDegenerate
      ? math.max(math.sqrt(_distSq(p1, p0)), math.sqrt(_distSq(p2, p0)))
      : math.max(d1, d2);

  if (depth <= 0 || maxErr <= tol) {
    out.add(p3);
    return;
  }

  Point2D mid(Point2D a, Point2D b) =>
      Point2D(x: (a.x + b.x) * 0.5, y: (a.y + b.y) * 0.5);

  final p01 = mid(p0, p1);
  final p12 = mid(p1, p2);
  final p23 = mid(p2, p3);
  final p012 = mid(p01, p12);
  final p123 = mid(p12, p23);
  final p0123 = mid(p012, p123);

  _subdivideCubic(p0, p01, p012, p0123, tol, depth - 1, out);
  _subdivideCubic(p0123, p123, p23, p3, tol, depth - 1, out);
}

/// Flattens a single cubic Bézier segment `(p0, p1, p2, p3)` into polyline
/// vertices (including both [p0] and [p3]) using adaptive de Casteljau
/// subdivision bounded by [toleranceMm].
List<Point2D> flattenCubicSegment(
  Point2D p0,
  Point2D p1,
  Point2D p2,
  Point2D p3, {
  double toleranceMm = 0.08,
  int maxDepth = 10,
}) {
  final safeTol = math.max(0.005, toleranceMm);
  final isStraight = _distSq(p0, p1) <= 1e-9 && _distSq(p2, p3) <= 1e-9;
  if (isStraight) {
    return <Point2D>[p0, p3];
  }
  final out = <Point2D>[p0];
  _subdivideCubic(p0, p1, p2, p3, safeTol, maxDepth, out);
  return out;
}

/// Flattens an entire [StudioBezierPath] into millimeter polygon/polyline
/// vertices suitable for Rust stitch generation, Booleans, and SVG export.
List<Point2D> flattenBezierPath(
  StudioBezierPath path, {
  double toleranceMm = 0.08,
}) {
  final anchors = path.anchors;
  if (anchors.isEmpty) return const <Point2D>[];
  if (anchors.length == 1) return <Point2D>[anchors.first.position];

  final segCount = path.closed ? anchors.length : anchors.length - 1;
  final raw = <Point2D>[];

  for (var i = 0; i < segCount; i++) {
    final a = anchors[i];
    final b = anchors[(i + 1) % anchors.length];
    final p0 = a.position;
    final p1 = a.outHandle ?? p0;
    final p2 = b.inHandle ?? b.position;
    final p3 = b.position;
    final segPts = flattenCubicSegment(
      p0,
      p1,
      p2,
      p3,
      toleranceMm: toleranceMm,
    );
    if (i == 0) {
      raw.addAll(segPts);
    } else {
      raw.addAll(segPts.skip(1));
    }
  }

  // Deduplicate adjacent vertices closer than 1e-4 mm.
  final deduped = <Point2D>[];
  for (final pt in raw) {
    if (deduped.isEmpty || _distSq(deduped.last, pt) > 1e-8) {
      deduped.add(pt);
    }
  }
  if (path.closed &&
      deduped.length > 2 &&
      _distSq(deduped.first, deduped.last) <= 1e-6) {
    deduped.removeLast();
  }
  return deduped;
}

/// Updates either `outHandle` or `inHandle` on [anchor], enforcing handle
/// symmetry according to [anchor.mode] unless [breakSymmetry] is `true`.
BezierAnchor updateAnchorHandle(
  BezierAnchor anchor, {
  required bool isOutHandle,
  required Point2D newHandlePos,
  bool breakSymmetry = false,
}) {
  final pos = anchor.position;
  final dx = newHandlePos.x - pos.x;
  final dy = newHandlePos.y - pos.y;
  final len = math.sqrt(dx * dx + dy * dy);

  if (breakSymmetry || anchor.mode == BezierNodeMode.corner) {
    return anchor.copyWith(
      inHandle: isOutHandle ? anchor.inHandle : newHandlePos,
      outHandle: isOutHandle ? newHandlePos : anchor.outHandle,
      mode: breakSymmetry ? BezierNodeMode.corner : anchor.mode,
    );
  }

  if (anchor.mode == BezierNodeMode.symmetric) {
    final mirrored = Point2D(x: pos.x - dx, y: pos.y - dy);
    return anchor.copyWith(
      outHandle: isOutHandle ? newHandlePos : mirrored,
      inHandle: isOutHandle ? mirrored : newHandlePos,
    );
  }

  // BezierNodeMode.smooth: mirror direction, preserve opposite handle length.
  final opposite = isOutHandle ? anchor.inHandle : anchor.outHandle;
  Point2D? nextOpposite = opposite;
  if (len > 1e-6) {
    final oppLen = opposite == null
        ? len
        : math.sqrt(_distSq(opposite, pos));
    nextOpposite = Point2D(
      x: pos.x - (dx / len) * oppLen,
      y: pos.y - (dy / len) * oppLen,
    );
  }
  return anchor.copyWith(
    outHandle: isOutHandle ? newHandlePos : nextOpposite,
    inHandle: isOutHandle ? nextOpposite : newHandlePos,
  );
}

/// Converts [anchor] to [nextMode], realigning handles cleanly when switching
/// to `smooth` or `symmetric`.
BezierAnchor convertAnchorMode(BezierAnchor anchor, BezierNodeMode nextMode) {
  if (anchor.mode == nextMode) return anchor;
  final pos = anchor.position;
  if (nextMode == BezierNodeMode.corner) {
    return anchor.copyWith(mode: BezierNodeMode.corner);
  }

  final outH = anchor.outHandle;
  final inH = anchor.inHandle;
  if (outH == null && inH == null) {
    return anchor.copyWith(mode: nextMode);
  }

  double vx;
  double vy;
  double outLen;
  double inLen;
  if (outH != null && inH != null) {
    final ox = outH.x - pos.x;
    final oy = outH.y - pos.y;
    final ix = pos.x - inH.x;
    final iy = pos.y - inH.y;
    outLen = math.sqrt(ox * ox + oy * oy);
    inLen = math.sqrt(ix * ix + iy * iy);
    vx = ox + ix;
    vy = oy + iy;
    if (vx * vx + vy * vy <= 1e-9) {
      vx = ox;
      vy = oy;
    }
  } else if (outH != null) {
    vx = outH.x - pos.x;
    vy = outH.y - pos.y;
    outLen = math.sqrt(vx * vx + vy * vy);
    inLen = outLen;
  } else {
    vx = pos.x - inH!.x;
    vy = pos.y - inH.y;
    inLen = math.sqrt(vx * vx + vy * vy);
    outLen = inLen;
  }

  final vLen = math.sqrt(vx * vx + vy * vy);
  if (vLen <= 1e-6) {
    return anchor.copyWith(mode: nextMode);
  }
  final ux = vx / vLen;
  final uy = vy / vLen;

  final symLen = (outLen + inLen) * 0.5;
  final targetOutLen = nextMode == BezierNodeMode.symmetric ? symLen : outLen;
  final targetInLen = nextMode == BezierNodeMode.symmetric ? symLen : inLen;

  return BezierAnchor(
    position: pos,
    outHandle: Point2D(x: pos.x + ux * targetOutLen, y: pos.y + uy * targetOutLen),
    inHandle: Point2D(x: pos.x - ux * targetInLen, y: pos.y - uy * targetInLen),
    mode: nextMode,
  );
}

/// Applies the same scale/rotation transform as `transformStudioObject` to a
/// [StudioBezierPath].
StudioBezierPath transformBezierPath(
  StudioBezierPath path, {
  required double centerX,
  required double centerY,
  required double scaleX,
  required double scaleY,
  required double rotationDeg,
}) {
  final isIdentity = (scaleX - 1.0).abs() < 1e-6 &&
      (scaleY - 1.0).abs() < 1e-6 &&
      rotationDeg.abs() < 1e-6;
  if (isIdentity) return path;

  final rad = rotationDeg * math.pi / 180.0;
  final cosA = math.cos(rad);
  final sinA = math.sin(rad);

  Point2D xform(Point2D p) {
    final sx = (p.x - centerX) * scaleX;
    final sy = (p.y - centerY) * scaleY;
    final rx = sx * cosA - sy * sinA;
    final ry = sx * sinA + sy * cosA;
    return Point2D(x: centerX + rx, y: centerY + ry);
  }

  return path.copyWith(
    anchors: path.anchors
        .map(
          (a) => BezierAnchor(
            position: xform(a.position),
            inHandle: a.inHandle == null ? null : xform(a.inHandle!),
            outHandle: a.outHandle == null ? null : xform(a.outHandle!),
            mode: a.mode,
          ),
        )
        .toList(growable: false),
  );
}

/// Translates every anchor and handle in [path] by `(dx, dy)`.
StudioBezierPath translateBezierPath(
  StudioBezierPath path,
  double dx,
  double dy,
) {
  if (dx.abs() < 1e-9 && dy.abs() < 1e-9) return path;
  Point2D shift(Point2D p) => Point2D(x: p.x + dx, y: p.y + dy);
  return path.copyWith(
    anchors: path.anchors
        .map(
          (a) => BezierAnchor(
            position: shift(a.position),
            inHandle: a.inHandle == null ? null : shift(a.inHandle!),
            outHandle: a.outHandle == null ? null : shift(a.outHandle!),
            mode: a.mode,
          ),
        )
        .toList(growable: false),
  );
}

/// Mirrors every anchor and handle in [path] across `x = pivotX` or
/// `y = pivotY`.
StudioBezierPath flipBezierPath(
  StudioBezierPath path, {
  required double pivotX,
  required double pivotY,
  required bool horizontal,
}) {
  Point2D mirror(Point2D p) => horizontal
      ? Point2D(x: 2.0 * pivotX - p.x, y: p.y)
      : Point2D(x: p.x, y: 2.0 * pivotY - p.y);
  return path.copyWith(
    anchors: path.anchors
        .map(
          (a) => BezierAnchor(
            position: mirror(a.position),
            inHandle: a.inHandle == null ? null : mirror(a.inHandle!),
            outHandle: a.outHandle == null ? null : mirror(a.outHandle!),
            mode: a.mode,
          ),
        )
        .toList(growable: false),
  );
}

/// Scales every anchor and handle in [path] around `(pivotX, pivotY)`.
StudioBezierPath scaleBezierPath(
  StudioBezierPath path, {
  required double pivotX,
  required double pivotY,
  required double scaleX,
  required double scaleY,
}) {
  Point2D map(Point2D p) => Point2D(
        x: pivotX + (p.x - pivotX) * scaleX,
        y: pivotY + (p.y - pivotY) * scaleY,
      );
  return path.copyWith(
    anchors: path.anchors
        .map(
          (a) => BezierAnchor(
            position: map(a.position),
            inHandle: a.inHandle == null ? null : map(a.inHandle!),
            outHandle: a.outHandle == null ? null : map(a.outHandle!),
            mode: a.mode,
          ),
        )
        .toList(growable: false),
  );
}

/// Rotates every anchor and handle in [path] clockwise by [angleDeg] around
/// `(pivotX, pivotY)`.
StudioBezierPath rotateBezierPath(
  StudioBezierPath path, {
  required double pivotX,
  required double pivotY,
  required double angleDeg,
}) {
  if (angleDeg.abs() < 1e-6) return path;
  final rad = angleDeg * math.pi / 180.0;
  final cosA = math.cos(rad);
  final sinA = math.sin(rad);
  Point2D map(Point2D p) {
    final dx = p.x - pivotX;
    final dy = p.y - pivotY;
    return Point2D(
      x: pivotX + dx * cosA - dy * sinA,
      y: pivotY + dx * sinA + dy * cosA,
    );
  }

  return path.copyWith(
    anchors: path.anchors
        .map(
          (a) => BezierAnchor(
            position: map(a.position),
            inHandle: a.inHandle == null ? null : map(a.inHandle!),
            outHandle: a.outHandle == null ? null : map(a.outHandle!),
            mode: a.mode,
          ),
        )
        .toList(growable: false),
  );
}

/// Shears (skews) every anchor and handle in [path] around `(pivotX, pivotY)`.
StudioBezierPath shearBezierPath(
  StudioBezierPath path, {
  required double pivotX,
  required double pivotY,
  double shearXDeg = 0.0,
  double shearYDeg = 0.0,
}) {
  final kx = math.tan(shearXDeg.clamp(-60.0, 60.0) * math.pi / 180.0);
  final ky = math.tan(shearYDeg.clamp(-60.0, 60.0) * math.pi / 180.0);
  if (kx.abs() < 1e-6 && ky.abs() < 1e-6) return path;
  Point2D map(Point2D p) {
    final dx = p.x - pivotX;
    final dy = p.y - pivotY;
    return Point2D(
      x: pivotX + dx + kx * dy,
      y: pivotY + dy + ky * dx,
    );
  }

  return path.copyWith(
    anchors: path.anchors
        .map(
          (a) => BezierAnchor(
            position: map(a.position),
            inHandle: a.inHandle == null ? null : map(a.inHandle!),
            outHandle: a.outHandle == null ? null : map(a.outHandle!),
            mode: a.mode,
          ),
        )
        .toList(growable: false),
  );
}

/// Hit-tests cubic Bézier segments in [path], returning the nearest segment
/// index, parameter `t` in `[0.05, 0.95]`, and projected point within [toleranceMm].
({int segmentIndex, double t, Point2D projected})? hitTestBezierSegment(
  StudioBezierPath path,
  double xMm,
  double yMm, {
  required double toleranceMm,
  int samplesPerSegment = 20,
}) {
  final anchors = path.anchors;
  if (anchors.length < 2 || toleranceMm <= 0) return null;
  final segCount = path.closed ? anchors.length : anchors.length - 1;
  final tolSq = toleranceMm * toleranceMm;
  var bestDistSq = tolSq;
  ({int segmentIndex, double t, Point2D projected})? best;

  for (var si = 0; si < segCount; si++) {
    final a = anchors[si];
    final b = anchors[(si + 1) % anchors.length];
    final p0 = a.position;
    final p1 = a.outHandle ?? p0;
    final p2 = b.inHandle ?? b.position;
    final p3 = b.position;
    for (var k = 1; k < samplesPerSegment; k++) {
      final t = k / samplesPerSegment;
      final pt = evaluateCubicBezier(p0, p1, p2, p3, t);
      final dx = pt.x - xMm;
      final dy = pt.y - yMm;
      final dSq = dx * dx + dy * dy;
      if (dSq <= bestDistSq) {
        bestDistSq = dSq;
        best = (segmentIndex: si, t: t.clamp(0.05, 0.95), projected: pt);
      }
    }
  }
  return best;
}

/// Reshapes cubic Bézier segment [segmentIndex] by dragging the curve point at
/// parameter [t] by `(dx, dy)` using Bernstein basis weights so the curve bends
/// directly beneath the cursor. Straight segments initialize handles to 1/3 & 2/3.
StudioBezierPath dragBezierCurveSegment(
  StudioBezierPath path, {
  required int segmentIndex,
  required double t,
  required double dx,
  required double dy,
}) {
  final anchors = List<BezierAnchor>.from(path.anchors);
  final segCount = path.closed ? anchors.length : anchors.length - 1;
  if (segmentIndex < 0 || segmentIndex >= segCount) return path;

  final nextIdx = (segmentIndex + 1) % anchors.length;
  final a = anchors[segmentIndex];
  final b = anchors[nextIdx];
  final p0 = a.position;
  final p3 = b.position;

  final p1 = a.outHandle ??
      Point2D(
        x: p0.x + (p3.x - p0.x) / 3.0,
        y: p0.y + (p3.y - p0.y) / 3.0,
      );
  final p2 = b.inHandle ??
      Point2D(
        x: p0.x + (p3.x - p0.x) * (2.0 / 3.0),
        y: p0.y + (p3.y - p0.y) * (2.0 / 3.0),
      );

  final tc = t.clamp(0.1, 0.9);
  final u = 1.0 - tc;
  final b1 = 3.0 * u * u * tc;
  final b2 = 3.0 * u * tc * tc;
  final denom = b1 * b1 + b2 * b2;
  if (denom <= 1e-9) return path;

  // Minimum-norm shift for (p1, p2) satisfying b1*dp1 + b2*dp2 = (dx, dy)
  final k1 = b1 / denom;
  final k2 = b2 / denom;
  final newP1 = Point2D(x: p1.x + dx * k1, y: p1.y + dy * k1);
  final newP2 = Point2D(x: p2.x + dx * k2, y: p2.y + dy * k2);

  anchors[segmentIndex] = a.copyWith(outHandle: newP1);
  anchors[nextIdx] = b.copyWith(inHandle: newP2);
  return path.copyWith(anchors: anchors);
}

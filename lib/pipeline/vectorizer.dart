import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import '../models/stitch_object.dart';
import 'color_quantizer.dart';

/// Vectorized closed polygon regions belonging to a single quantized color.
class VectorizedLayer {
  const VectorizedLayer({
    required this.colorIndex,
    required this.colorArgb,
    required this.polygons,
  });

  final int colorIndex;
  final int colorArgb;
  final List<Polygon2D> polygons;
}

class _GridPoint {
  const _GridPoint(this.x, this.y);

  final int x;
  final int y;

  @override
  bool operator ==(Object other) =>
      other is _GridPoint && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);
}

class _DirectedEdge {
  const _DirectedEdge(this.from, this.to);

  final _GridPoint from;
  final _GridPoint to;
}

class _ComponentData {
  const _ComponentData(this.pixels, this.mask);

  final List<int> pixels;
  final HashSet<int> mask;
}

/// Pure-Dart raster-to-polygon boundary tracer with closed-ring RDP simplification.
class Vectorizer {
  const Vectorizer();

  /// Traces every quantized color region into simplified [Polygon2D] shapes in mm.
  ///
  /// Disconnected noise components smaller than `max(minAreaPixels, ceil(w * h * minAreaFraction))`
  /// pixels (default `0.05%` of total image area) are ignored along with matching
  /// tiny speck holes. When [preserveAllColors] is `true`, any quantized color
  /// whose regions all fall below that threshold still retains its components
  /// of at least 2 pixels so important tiny details (eye highlights, nose,
  /// tail base) are never dropped between Step 2 and Step 3/4.
  List<VectorizedLayer> vectorize(
    QuantizedImageResult quantized, {
    required double targetWidthMm,
    double simplifyTolerancePx = 1.4,
    int minAreaPixels = 4,
    double minAreaFraction = 0.0005,
    bool preserveAllColors = true,
    bool smoothCorners = true,
  }) {
    final w = quantized.width;
    final h = quantized.height;
    if (w <= 0 || h <= 0 || quantized.paletteArgb.isEmpty) {
      return const [];
    }

    final minAreaThreshold = minAreaFraction <= 0
        ? math.max(1, minAreaPixels)
        : math.max(minAreaPixels, (w * h * minAreaFraction).ceil());
    final mmScale = targetWidthMm / w;
    final layers = <VectorizedLayer>[];

    for (var colorIdx = 0; colorIdx < quantized.paletteArgb.length; colorIdx++) {
      final visited = Uint8List(w * h);
      final polygons = <Polygon2D>[];
      final fallbackComponents = <_ComponentData>[];

      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final startIdx = y * w + x;
          if (visited[startIdx] != 0 || quantized.labelMap[startIdx] != colorIdx) {
            continue;
          }

          // BFS for 4-connected component.
          final componentPixels = <int>[];
          final componentMask = HashSet<int>();
          final queue = Queue<int>()..add(startIdx);
          visited[startIdx] = 1;

          while (queue.isNotEmpty) {
            final idx = queue.removeFirst();
            componentPixels.add(idx);
            componentMask.add(idx);

            final px = idx % w;
            final py = idx ~/ w;

            void tryVisit(int nx, int ny) {
              if (nx < 0 || ny < 0 || nx >= w || ny >= h) return;
              final nIdx = ny * w + nx;
              if (visited[nIdx] == 0 && quantized.labelMap[nIdx] == colorIdx) {
                visited[nIdx] = 1;
                queue.add(nIdx);
              }
            }

            tryVisit(px + 1, py);
            tryVisit(px - 1, py);
            tryVisit(px, py + 1);
            tryVisit(px, py - 1);
          }

          final data = _ComponentData(componentPixels, componentMask);
          if (componentPixels.length < minAreaThreshold) {
            if (preserveAllColors && componentPixels.length >= 2) {
              fallbackComponents.add(data);
            }
            continue;
          }

          final polygon = _componentToPolygon(
            data,
            w: w,
            h: h,
            mmScale: mmScale,
            simplifyTolerancePx: simplifyTolerancePx,
            holeAreaThreshold: minAreaThreshold,
            smoothCorners: smoothCorners,
          );
          if (polygon != null) {
            polygons.add(polygon);
          }
        }
      }

      // Guarantee quantized colors with only small details survive Step 3/4.
      if (preserveAllColors && polygons.isEmpty && fallbackComponents.isNotEmpty) {
        for (final data in fallbackComponents) {
          final polygon = _componentToPolygon(
            data,
            w: w,
            h: h,
            mmScale: mmScale,
            simplifyTolerancePx: simplifyTolerancePx,
            holeAreaThreshold: 2,
            smoothCorners: smoothCorners,
          );
          if (polygon != null) {
            polygons.add(polygon);
          }
        }
      }

      if (polygons.isNotEmpty) {
        layers.add(
          VectorizedLayer(
            colorIndex: colorIdx,
            colorArgb: quantized.paletteArgb[colorIdx],
            polygons: polygons,
          ),
        );
      }
    }

    return layers;
  }

  Polygon2D? _componentToPolygon(
    _ComponentData data, {
    required int w,
    required int h,
    required double mmScale,
    required double simplifyTolerancePx,
    required int holeAreaThreshold,
    required bool smoothCorners,
  }) {
    final rings = _traceComponentRings(data.pixels, data.mask, w, h);
    if (rings.isEmpty) return null;

    List<Point2D>? outerRing;
    var bestOuterArea = 0.0;
    final holeRings = <List<Point2D>>[];

    for (final rawRing in rings) {
      final cleaned = _removeCollinear(rawRing);
      var simplifiedPx = _simplifyClosedRing(cleaned, simplifyTolerancePx);
      // Never allow RDP simplification to collapse a valid small polygon.
      if (simplifiedPx.length < 3 ||
          Polygon2D.signedAreaOfRing(simplifiedPx).abs() < 1e-6) {
        simplifiedPx = cleaned;
      }
      if (simplifiedPx.length < 3) continue;

      final pxSignedArea = Polygon2D.signedAreaOfRing(simplifiedPx);
      if (pxSignedArea < 0 && pxSignedArea.abs() < holeAreaThreshold) {
        continue;
      }

      final finalPx = (smoothCorners && simplifiedPx.length >= 4)
          ? smoothClosedRingPreservingCorners(simplifiedPx, passes: 2)
          : simplifiedPx;

      final scaled = [
        for (final p in finalPx) Point2D(p.x * mmScale, p.y * mmScale),
      ];
      final signedArea = Polygon2D.signedAreaOfRing(scaled);
      if (signedArea > 0) {
        if (signedArea > bestOuterArea) {
          bestOuterArea = signedArea;
          outerRing = scaled;
        }
      } else if (signedArea < 0) {
        holeRings.add(scaled);
      }
    }

    if (outerRing == null) return null;
    return Polygon2D(outer: outerRing, holes: holeRings);
  }

  List<List<Point2D>> _traceComponentRings(
    List<int> componentPixels,
    HashSet<int> mask,
    int w,
    int h,
  ) {
    bool isInside(int x, int y) {
      if (x < 0 || y < 0 || x >= w || y >= h) return false;
      return mask.contains(y * w + x);
    }

    // Build directed unit edges with inside pixels always on the RIGHT side
    // in Y-down coordinates.
    final outgoing = <int, List<_DirectedEdge>>{};
    final stride = w + 1;

    int cornerKey(_GridPoint p) => p.y * stride + p.x;

    void addEdge(int x0, int y0, int x1, int y1) {
      final from = _GridPoint(x0, y0);
      final to = _GridPoint(x1, y1);
      final key = cornerKey(from);
      (outgoing[key] ??= <_DirectedEdge>[]).add(_DirectedEdge(from, to));
    }

    for (final idx in componentPixels) {
      final x = idx % w;
      final y = idx ~/ w;
      if (!isInside(x, y - 1)) addEdge(x, y, x + 1, y); // Top (E)
      if (!isInside(x + 1, y)) addEdge(x + 1, y, x + 1, y + 1); // Right (S)
      if (!isInside(x, y + 1)) addEdge(x + 1, y + 1, x, y + 1); // Bottom (W)
      if (!isInside(x - 1, y)) addEdge(x, y + 1, x, y); // Left (N)
    }

    final rings = <List<Point2D>>[];

    while (outgoing.isNotEmpty) {
      final startKey = outgoing.keys.first;
      final startEdges = outgoing[startKey]!;
      var edge = startEdges.removeAt(0);
      if (startEdges.isEmpty) outgoing.remove(startKey);

      final startPoint = edge.from;
      final ring = <Point2D>[Point2D(startPoint.x.toDouble(), startPoint.y.toDouble())];

      while (edge.to != startPoint) {
        final cur = edge.to;
        final prevDx = cur.x - edge.from.x;
        final prevDy = cur.y - edge.from.y;
        ring.add(Point2D(cur.x.toDouble(), cur.y.toDouble()));

        final curKey = cornerKey(cur);
        final candidates = outgoing[curKey];
        if (candidates == null || candidates.isEmpty) break;

        _DirectedEdge nextEdge;
        if (candidates.length == 1) {
          nextEdge = candidates.removeAt(0);
        } else {
          // Saddle vertex: prefer sharpest RIGHT turn (-prevDy, prevDx) in Y-down
          // coordinates so diagonal pixels stay cleanly separated.
          final rightDx = -prevDy;
          final rightDy = prevDx;
          var bestIdx = 0;
          var bestScore = -1;
          for (var i = 0; i < candidates.length; i++) {
            final ndx = candidates[i].to.x - cur.x;
            final ndy = candidates[i].to.y - cur.y;
            final int score;
            if (ndx == rightDx && ndy == rightDy) {
              score = 3; // sharp right
            } else if (ndx == prevDx && ndy == prevDy) {
              score = 2; // straight
            } else {
              score = 1; // left
            }
            if (score > bestScore) {
              bestScore = score;
              bestIdx = i;
            }
          }
          nextEdge = candidates.removeAt(bestIdx);
        }

        if (candidates.isEmpty) outgoing.remove(curKey);
        edge = nextEdge;
      }

      if (ring.length >= 3) {
        rings.add(ring);
      }
    }

    return rings;
  }

  /// Applies [passes] iterations of corner-preserving Chaikin smoothing to a
  /// closed polygon ring.
  ///
  /// Vertices with a sharp turn (`dot(uIn, uOut) <= sharpTurnDotThreshold`,
  /// default `0.5` = deflection `>= 60°`) are pinned in place so features like
  /// ear tips, lightning-bolt tail zigzags, and square corners stay crisp,
  /// while gentle curves (`< 60°` turns) round smoothly.
  static List<Point2D> smoothClosedRingPreservingCorners(
    List<Point2D> ring, {
    int passes = 2,
    double sharpTurnDotThreshold = 0.5,
  }) {
    if (ring.length < 3 || passes <= 0) return ring;

    var current = ring;
    for (var pass = 0; pass < passes; pass++) {
      final n = current.length;
      if (n < 3) break;

      final nextRing = <Point2D>[];
      for (var i = 0; i < n; i++) {
        final prev = current[(i - 1 + n) % n];
        final curr = current[i];
        final next = current[(i + 1) % n];

        final inDx = curr.x - prev.x;
        final inDy = curr.y - prev.y;
        final outDx = next.x - curr.x;
        final outDy = next.y - curr.y;
        final inLen = math.sqrt(inDx * inDx + inDy * inDy);
        final outLen = math.sqrt(outDx * outDx + outDy * outDy);

        var isSharp = true;
        if (inLen > 1e-6 && outLen > 1e-6) {
          final dot = (inDx * outDx + inDy * outDy) / (inLen * outLen);
          isSharp = dot <= sharpTurnDotThreshold;
        }

        if (isSharp) {
          nextRing.add(curr);
        } else {
          nextRing.add(
            Point2D(0.25 * prev.x + 0.75 * curr.x, 0.25 * prev.y + 0.75 * curr.y),
          );
          nextRing.add(
            Point2D(0.75 * curr.x + 0.25 * next.x, 0.75 * curr.y + 0.25 * next.y),
          );
        }
      }

      if (nextRing.length < 3) break;
      current = nextRing;
    }

    return current;
  }

  List<Point2D> _removeCollinear(List<Point2D> ring) {
    if (ring.length <= 3) return ring;
    final result = <Point2D>[];
    final n = ring.length;
    for (var i = 0; i < n; i++) {
      final prev = ring[(i - 1 + n) % n];
      final curr = ring[i];
      final next = ring[(i + 1) % n];
      final cross = (curr.x - prev.x) * (next.y - curr.y) -
          (curr.y - prev.y) * (next.x - curr.x);
      if (cross.abs() > 1e-9) {
        result.add(curr);
      }
    }
    return result.length >= 3 ? result : ring;
  }

  List<Point2D> _simplifyClosedRing(List<Point2D> ring, double tolerance) {
    if (ring.length <= 4 || tolerance <= 0) return ring;

    // Split at the two farthest vertices to avoid arbitrary seam artifacts.
    var iA = 0;
    var iB = 1;
    var maxDistSq = -1.0;

    // Pick vertex farthest from index 0, then vertex farthest from iA.
    for (var i = 1; i < ring.length; i++) {
      final dx = ring[i].x - ring[0].x;
      final dy = ring[i].y - ring[0].y;
      final d2 = dx * dx + dy * dy;
      if (d2 > maxDistSq) {
        maxDistSq = d2;
        iA = i;
      }
    }
    maxDistSq = -1.0;
    for (var i = 0; i < ring.length; i++) {
      if (i == iA) continue;
      final dx = ring[i].x - ring[iA].x;
      final dy = ring[i].y - ring[iA].y;
      final d2 = dx * dx + dy * dy;
      if (d2 > maxDistSq) {
        maxDistSq = d2;
        iB = i;
      }
    }

    if (iA > iB) {
      final tmp = iA;
      iA = iB;
      iB = tmp;
    }

    final chain1 = ring.sublist(iA, iB + 1);
    final chain2 = <Point2D>[
      ...ring.sublist(iB),
      ...ring.sublist(0, iA + 1),
    ];

    final simp1 = _rdpOpenChain(chain1, tolerance);
    final simp2 = _rdpOpenChain(chain2, tolerance);

    return <Point2D>[
      ...simp1.sublist(0, simp1.length - 1),
      ...simp2.sublist(0, simp2.length - 1),
    ];
  }

  List<Point2D> _rdpOpenChain(List<Point2D> points, double tolerance) {
    if (points.length <= 2) return points;

    final start = points.first;
    final end = points.last;
    var maxDist = 0.0;
    var splitIndex = 0;

    for (var i = 1; i < points.length - 1; i++) {
      final d = _perpendicularDistance(points[i], start, end);
      if (d > maxDist) {
        maxDist = d;
        splitIndex = i;
      }
    }

    if (maxDist > tolerance) {
      final left = _rdpOpenChain(points.sublist(0, splitIndex + 1), tolerance);
      final right = _rdpOpenChain(points.sublist(splitIndex), tolerance);
      return <Point2D>[
        ...left.sublist(0, left.length - 1),
        ...right,
      ];
    } else {
      return <Point2D>[start, end];
    }
  }

  double _perpendicularDistance(Point2D p, Point2D a, Point2D b) {
    final dx = b.x - a.x;
    final dy = b.y - a.y;
    final lenSq = dx * dx + dy * dy;
    if (lenSq < 1e-12) {
      final px = p.x - a.x;
      final py = p.y - a.y;
      return math.sqrt(px * px + py * py);
    }
    return ((p.x - a.x) * dy - (p.y - a.y) * dx).abs() / math.sqrt(lenSq);
  }
}

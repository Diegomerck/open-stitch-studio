import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Output of the pure-Dart color quantization stage.
class QuantizedImageResult {
  const QuantizedImageResult({
    required this.width,
    required this.height,
    required this.originalWidth,
    required this.originalHeight,
    required this.paletteArgb,
    required this.labelMap,
    required this.previewPngBytes,
    required this.pixelCounts,
  });

  final int width;
  final int height;
  final int originalWidth;
  final int originalHeight;

  /// Quantized solid ARGB colors sorted by pixel count descending.
  final List<int> paletteArgb;

  /// Flattened [width * height] label map: `-1` for transparent, `0..k-1` for clusters.
  final Int32List labelMap;

  /// PNG-encoded preview image showing the quantized solid colors.
  final Uint8List previewPngBytes;

  /// Number of pixels assigned to each cluster in [paletteArgb].
  final List<int> pixelCounts;
}

/// Pure-Dart K-Means++ image color quantizer built on `package:image`.
class ColorQuantizer {
  const ColorQuantizer();

  static const double _darkLumaThreshold = 60.0;
  static const double _darkDownscaleLumaThreshold = 45.0;
  static const double _darkDownscaleMaxCellLuma = 155.0;
  static const double _darkEdgeLumaThreshold = 65.0;
  static const double _darkEdgeMaxChroma = 75.0;
  static const double _darkCentroidCeiling = 80.0;
  static const double _brightHighlightLumaThreshold = 195.0;

  static double _luma(double r, double g, double b) =>
      0.299 * r + 0.587 * g + 0.114 * b;

  static double _chroma(double r, double g, double b) {
    final maxC = math.max(r, math.max(g, b));
    final minC = math.min(r, math.min(g, b));
    return maxC - minC;
  }

  /// Decodes PNG/JPG [imageBytes] and reduces opaque pixels into at most
  /// [colorCount] (clamped to `2..8`) solid RGB colors while preserving
  /// high-contrast dark linework pixels (`luminance < 60`).
  ///
  /// When [snapDarkestToBlack] is `true`, dark outline pixels (and adjacent
  /// anti-aliased dark edge pixels) are snapped to a pinned pure-black cluster
  /// (`#000000` -> Brother `#20 Black`) instead of being averaged into dark
  /// brown or brass tones.
  ///
  /// When [outlineBoost] is `true`, thin dark strokes are preserved during
  /// downscaling and closed with a 1-px morphological closing + 4-connected
  /// diagonal bridge on the dark cluster mask so dashed outlines become solid
  /// continuous contours.
  QuantizedImageResult quantizeBytes(
    Uint8List imageBytes, {
    required int colorCount,
    int maxDimension = 200,
    bool despeckle = true,
    bool snapDarkestToBlack = true,
    bool outlineBoost = true,
  }) {
    final decoded = img.decodeImage(imageBytes);
    if (decoded == null) {
      throw const FormatException(
        'Could not decode image. Please select a valid PNG or JPG file.',
      );
    }

    final originalWidth = decoded.width;
    final originalHeight = decoded.height;
    final targetK = colorCount.clamp(2, 8);

    img.Image working = decoded;
    var wasDownscaled = false;
    final maxSide = math.max(working.width, working.height);
    if (maxSide > maxDimension && maxDimension > 0) {
      final scale = maxDimension / maxSide;
      final newW = math.max(1, (working.width * scale).round());
      final newH = math.max(1, (working.height * scale).round());
      working = img.copyResize(
        working,
        width: newW,
        height: newH,
        interpolation: img.Interpolation.average,
      );
      wasDownscaled = true;
    }

    final w = working.width;
    final h = working.height;
    final totalPixels = w * h;

    final rgbR = Float64List(totalPixels);
    final rgbG = Float64List(totalPixels);
    final rgbB = Float64List(totalPixels);
    final opaqueIndices = <int>[];

    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final px = working.getPixel(x, y);
        final idx = y * w + x;
        final a = px.a.toInt();
        if (a >= 128) {
          rgbR[idx] = px.r.toDouble();
          rgbG[idx] = px.g.toDouble();
          rgbB[idx] = px.b.toDouble();
          opaqueIndices.add(idx);
        }
      }
    }

    // Preserve thin dark linework that area-average downscaling can wash out
    // into brownish-yellow before quantization begins, without bloating lines
    // onto bright yellow or white highlight cells.
    Uint8List? downscaledDarkHits;
    if (outlineBoost && wasDownscaled && opaqueIndices.isNotEmpty) {
      downscaledDarkHits = Uint8List(totalPixels);
      final scaleX = originalWidth / w;
      final scaleY = originalHeight / h;
      for (final idx in opaqueIndices) {
        final cellLuma = _luma(rgbR[idx], rgbG[idx], rgbB[idx]);
        final cellChroma = _chroma(rgbR[idx], rgbG[idx], rgbB[idx]);
        // Never overwrite bright white highlights (e.g. eye sparkles).
        if (cellLuma >= _brightHighlightLumaThreshold && cellChroma < 45.0) {
          continue;
        }
        final x = idx % w;
        final y = idx ~/ w;
        final sx0 = (x * scaleX).floor().clamp(0, originalWidth - 1);
        final sx1 = math.max(
          sx0 + 1,
          ((x + 1) * scaleX).ceil().clamp(1, originalWidth),
        );
        final sy0 = (y * scaleY).floor().clamp(0, originalHeight - 1);
        final sy1 = math.max(
          sy0 + 1,
          ((y + 1) * scaleY).ceil().clamp(1, originalHeight),
        );

        var darkCount = 0;
        var opaqueCount = 0;
        for (var sy = sy0; sy < sy1; sy++) {
          for (var sx = sx0; sx < sx1; sx++) {
            final srcPx = decoded.getPixel(sx, sy);
            if (srcPx.a.toInt() < 128) continue;
            opaqueCount++;
            final luma = _luma(
              srcPx.r.toDouble(),
              srcPx.g.toDouble(),
              srcPx.b.toDouble(),
            );
            if (luma < _darkDownscaleLumaThreshold) {
              darkCount++;
            }
          }
        }
        if (opaqueCount > 0 &&
            darkCount > 0 &&
            (darkCount * 4 >= opaqueCount ||
                cellLuma < _darkDownscaleMaxCellLuma)) {
          downscaledDarkHits[idx] = 1;
        }
      }
    }

    final labels = Int32List(totalPixels)..fillRange(0, totalPixels, -1);

    if (opaqueIndices.isEmpty) {
      final emptyPreview = img.Image(width: w, height: h, numChannels: 4);
      return QuantizedImageResult(
        width: w,
        height: h,
        originalWidth: originalWidth,
        originalHeight: originalHeight,
        paletteArgb: const [],
        labelMap: labels,
        previewPngBytes: Uint8List.fromList(img.encodePng(emptyPreview)),
        pixelCounts: const [],
      );
    }

    final k = math.min(targetK, opaqueIndices.length);
    final rng = math.Random(42);

    // Deterministic K-Means++ initialization with dedicated dark outline seed.
    final centersR = Float64List(k);
    final centersG = Float64List(k);
    final centersB = Float64List(k);

    final darkIndices = <int>[
      for (final idx in opaqueIndices)
        if (_luma(rgbR[idx], rgbG[idx], rgbB[idx]) < _darkLumaThreshold ||
            (downscaledDarkHits != null && downscaledDarkHits[idx] != 0))
          idx,
    ];

    // Mark dark outline pixels plus 4-adjacent anti-aliased dark edge pixels
    // so thin strokes stay continuous instead of breaking into dots.
    final isDarkStrokeMask = Uint8List(totalPixels);
    for (final idx in darkIndices) {
      isDarkStrokeMask[idx] = 1;
    }
    if (snapDarkestToBlack && darkIndices.isNotEmpty) {
      for (final idx in darkIndices) {
        final x = idx % w;
        final y = idx ~/ w;
        void markEdge(int nx, int ny) {
          if (nx < 0 || ny < 0 || nx >= w || ny >= h) return;
          final nIdx = ny * w + nx;
          if (isDarkStrokeMask[nIdx] != 0) return;
          if (working.getPixel(nx, ny).a.toInt() < 128) return;
          if (_luma(rgbR[nIdx], rgbG[nIdx], rgbB[nIdx]) <
                  _darkEdgeLumaThreshold &&
              _chroma(rgbR[nIdx], rgbG[nIdx], rgbB[nIdx]) <
                  _darkEdgeMaxChroma) {
            isDarkStrokeMask[nIdx] = 1;
          }
        }

        markEdge(x + 1, y);
        markEdge(x - 1, y);
        markEdge(x, y + 1);
        markEdge(x, y - 1);
      }
    }

    int? darkClusterIdx;
    var initStart = 1;

    if (k >= 2 && darkIndices.isNotEmpty) {
      // Seed cluster 0 with a non-dark pixel when available.
      var firstIdx = opaqueIndices.first;
      for (final idx in opaqueIndices) {
        if (isDarkStrokeMask[idx] == 0) {
          firstIdx = idx;
          break;
        }
      }
      centersR[0] = rgbR[firstIdx];
      centersG[0] = rgbG[firstIdx];
      centersB[0] = rgbB[firstIdx];

      if (snapDarkestToBlack) {
        // Pin cluster 1 to pure black (#000000 -> Brother #20 Black) so true
        // black linework is never averaged into dark brown.
        centersR[1] = 0.0;
        centersG[1] = 0.0;
        centersB[1] = 0.0;
      } else {
        // Seed cluster 1 directly with the mean RGB of dark linework pixels.
        var drSum = 0.0;
        var dgSum = 0.0;
        var dbSum = 0.0;
        for (final idx in darkIndices) {
          drSum += rgbR[idx];
          dgSum += rgbG[idx];
          dbSum += rgbB[idx];
        }
        centersR[1] = drSum / darkIndices.length;
        centersG[1] = dgSum / darkIndices.length;
        centersB[1] = dbSum / darkIndices.length;
      }
      darkClusterIdx = 1;
      initStart = 2;
    } else {
      final firstIdx = opaqueIndices[0];
      centersR[0] = rgbR[firstIdx];
      centersG[0] = rgbG[firstIdx];
      centersB[0] = rgbB[firstIdx];
    }

    final minDistSq = Float64List(opaqueIndices.length);
    for (var c = initStart; c < k; c++) {
      var totalWeight = 0.0;
      for (var i = 0; i < opaqueIndices.length; i++) {
        final pIdx = opaqueIndices[i];
        // When the dark outline cluster is pinned to pure black, do not waste
        // additional K-Means++ color slots seeding dark stroke pixels.
        if (snapDarkestToBlack &&
            darkClusterIdx != null &&
            isDarkStrokeMask[pIdx] != 0) {
          minDistSq[i] = 0.0;
          continue;
        }
        var best = double.infinity;
        for (var j = 0; j < c; j++) {
          final dr = rgbR[pIdx] - centersR[j];
          final dg = rgbG[pIdx] - centersG[j];
          final db = rgbB[pIdx] - centersB[j];
          final d2 = dr * dr + dg * dg + db * db;
          if (d2 < best) best = d2;
        }
        minDistSq[i] = best;
        totalWeight += best;
      }

      if (totalWeight <= 0.0) {
        final fallback = opaqueIndices[c % opaqueIndices.length];
        centersR[c] = rgbR[fallback];
        centersG[c] = rgbG[fallback];
        centersB[c] = rgbB[fallback];
      } else {
        final threshold = rng.nextDouble() * totalWeight;
        var cumulative = 0.0;
        var chosen = opaqueIndices.last;
        for (var i = 0; i < opaqueIndices.length; i++) {
          cumulative += minDistSq[i];
          if (cumulative >= threshold) {
            chosen = opaqueIndices[i];
            break;
          }
        }
        centersR[c] = rgbR[chosen];
        centersG[c] = rgbG[chosen];
        centersB[c] = rgbB[chosen];
      }
    }

    // Lloyd iterations.
    const maxIterations = 25;
    final sumR = Float64List(k);
    final sumG = Float64List(k);
    final sumB = Float64List(k);
    final counts = Int32List(k);

    for (var iter = 0; iter < maxIterations; iter++) {
      sumR.fillRange(0, k, 0.0);
      sumG.fillRange(0, k, 0.0);
      sumB.fillRange(0, k, 0.0);
      counts.fillRange(0, k, 0);

      for (final pIdx in opaqueIndices) {
        final pr = rgbR[pIdx];
        final pg = rgbG[pIdx];
        final pb = rgbB[pIdx];
        final isDarkPixel =
            darkClusterIdx != null && isDarkStrokeMask[pIdx] != 0;

        var bestCluster = -1;
        var bestDist = double.infinity;

        if (isDarkPixel) {
          if (snapDarkestToBlack) {
            bestCluster = darkClusterIdx;
          } else {
            // Prefer matching dark pixels against dark centroids so thin black
            // outlines are never merged into light fills or background colors.
            for (var c = 0; c < k; c++) {
              if (_luma(centersR[c], centersG[c], centersB[c]) >=
                  _darkCentroidCeiling) {
                continue;
              }
              final dr = pr - centersR[c];
              final dg = pg - centersG[c];
              final db = pb - centersB[c];
              final d2 = dr * dr + dg * dg + db * db;
              if (d2 < bestDist) {
                bestDist = d2;
                bestCluster = c;
              }
            }
            if (bestCluster < 0) {
              bestCluster = darkClusterIdx;
            }
          }
        } else {
          for (var c = 0; c < k; c++) {
            final dr = pr - centersR[c];
            final dg = pg - centersG[c];
            final db = pb - centersB[c];
            final d2 = dr * dr + dg * dg + db * db;
            if (d2 < bestDist) {
              bestDist = d2;
              bestCluster = c;
            }
          }
        }

        labels[pIdx] = bestCluster;
        sumR[bestCluster] += pr;
        sumG[bestCluster] += pg;
        sumB[bestCluster] += pb;
        counts[bestCluster]++;
      }

      var maxShift = 0.0;
      for (var c = 0; c < k; c++) {
        if (counts[c] == 0) continue;
        // Keep the snapped dark outline centroid pinned to pure black.
        if (snapDarkestToBlack && c == darkClusterIdx) continue;
        final newR = sumR[c] / counts[c];
        final newG = sumG[c] / counts[c];
        final newB = sumB[c] / counts[c];
        final shift = math.sqrt(
          (newR - centersR[c]) * (newR - centersR[c]) +
              (newG - centersG[c]) * (newG - centersG[c]) +
              (newB - centersB[c]) * (newB - centersB[c]),
        );
        if (shift > maxShift) maxShift = shift;
        centersR[c] = newR;
        centersG[c] = newG;
        centersB[c] = newB;
      }

      if (maxShift < 0.5) break;
    }

    // Optional single-pass 3x3 majority filter to suppress 1-px noise.
    if (despeckle && w >= 3 && h >= 3) {
      final filtered = Int32List.fromList(labels);
      final votes = Int32List(k);
      for (var y = 1; y < h - 1; y++) {
        for (var x = 1; x < w - 1; x++) {
          final idx = y * w + x;
          final current = labels[idx];
          if (current < 0) continue;
          votes.fillRange(0, k, 0);
          var opaqueNeighbors = 0;
          for (var dy = -1; dy <= 1; dy++) {
            for (var dx = -1; dx <= 1; dx++) {
              final nLabel = labels[(y + dy) * w + (x + dx)];
              if (nLabel >= 0) {
                votes[nLabel]++;
                opaqueNeighbors++;
              }
            }
          }
          if (opaqueNeighbors < 5) continue;
          var winner = current;
          var maxVotes = votes[current];
          for (var c = 0; c < k; c++) {
            if (votes[c] > maxVotes) {
              maxVotes = votes[c];
              winner = c;
            }
          }
          if (maxVotes >= 5 && winner != current) {
            // Do not let adjacent light fill/background pixels erase thin dark
            // or black linework strokes.
            final pixelLuma = _luma(rgbR[idx], rgbG[idx], rgbB[idx]);
            final currentLuma =
                _luma(centersR[current], centersG[current], centersB[current]);
            final winnerLuma =
                _luma(centersR[winner], centersG[winner], centersB[winner]);
            final protectDark =
                (isDarkStrokeMask[idx] != 0 ||
                        pixelLuma < _darkLumaThreshold ||
                        currentLuma < _darkLumaThreshold) &&
                    winnerLuma >= _darkLumaThreshold;
            if (!protectDark) {
              filtered[idx] = winner;
            }
          }
        }
      }
      labels.setAll(0, filtered);
    }

    // Outline Boost: true 1-px morphological closing (3x3 dilate -> 3x3 erode)
    // + diagonal 4-connect bridging on the dark outline cluster only, while
    // strictly protecting bright/white clusters (e.g. #29 White eye highlights).
    if (outlineBoost && darkClusterIdx != null && w >= 3 && h >= 3) {
      bool isProtectedWhite(int idx) {
        final c = labels[idx];
        if (c < 0) return true;
        final pxLuma = _luma(rgbR[idx], rgbG[idx], rgbB[idx]);
        final pxChroma = _chroma(rgbR[idx], rgbG[idx], rgbB[idx]);
        if (pxLuma >= _brightHighlightLumaThreshold && pxChroma < 45.0) {
          return true;
        }
        final clusterLuma = _luma(centersR[c], centersG[c], centersB[c]);
        final clusterChroma = _chroma(centersR[c], centersG[c], centersB[c]);
        return clusterLuma >= 200.0 && clusterChroma < 45.0;
      }

      final darkMask = Uint8List(totalPixels);
      for (var i = 0; i < totalPixels; i++) {
        if (labels[i] == darkClusterIdx) {
          darkMask[i] = 1;
        }
      }

      // 1. 3x3 (8-connected) dilation onto opaque non-white pixels.
      final dilated = Uint8List.fromList(darkMask);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final idx = y * w + x;
          if (darkMask[idx] != 0 || isProtectedWhite(idx)) continue;
          var hasDarkNeighbor = false;
          for (var dy = -1; dy <= 1 && !hasDarkNeighbor; dy++) {
            final ny = y + dy;
            if (ny < 0 || ny >= h) continue;
            for (var dx = -1; dx <= 1; dx++) {
              final nx = x + dx;
              if (nx < 0 || nx >= w) continue;
              if (darkMask[ny * w + nx] != 0) {
                hasDarkNeighbor = true;
                break;
              }
            }
          }
          if (hasDarkNeighbor) {
            dilated[idx] = 1;
          }
        }
      }

      // 2. True 3x3 erosion (morphological closing): bridges 1-2 px gaps
      // without bloating line thickness or rounding out corners.
      final closed = Uint8List.fromList(darkMask);
      for (var y = 1; y < h - 1; y++) {
        for (var x = 1; x < w - 1; x++) {
          final idx = y * w + x;
          if (closed[idx] != 0 || dilated[idx] == 0 || isProtectedWhite(idx)) {
            continue;
          }
          var allNine = true;
          for (var dy = -1; dy <= 1 && allNine; dy++) {
            final rowOff = (y + dy) * w;
            for (var dx = -1; dx <= 1; dx++) {
              if (dilated[rowOff + (x + dx)] == 0) {
                allNine = false;
                break;
              }
            }
          }
          if (allNine) {
            closed[idx] = 1;
          }
        }
      }

      // 3. Bridge diagonal 2x2 corners so thin diagonal curves become single
      // 4-connected contours instead of shattering into 1-px islands.
      bool canBridge(int idx) => !isProtectedWhite(idx);

      void bridgePair(int aIdx, int bIdx) {
        final aOk = canBridge(aIdx);
        final bOk = canBridge(bIdx);
        if (!aOk && !bOk) return;
        if (aOk && !bOk) {
          closed[aIdx] = 1;
        } else if (bOk && !aOk) {
          closed[bIdx] = 1;
        } else {
          final lumaA = _luma(rgbR[aIdx], rgbG[aIdx], rgbB[aIdx]);
          final lumaB = _luma(rgbR[bIdx], rgbG[bIdx], rgbB[bIdx]);
          closed[lumaA <= lumaB ? aIdx : bIdx] = 1;
        }
      }

      for (var y = 0; y < h - 1; y++) {
        for (var x = 0; x < w - 1; x++) {
          final tl = y * w + x;
          final tr = tl + 1;
          final bl = tl + w;
          final br = bl + 1;
          if (closed[tl] != 0 &&
              closed[br] != 0 &&
              closed[tr] == 0 &&
              closed[bl] == 0) {
            bridgePair(tr, bl);
          } else if (closed[tr] != 0 &&
              closed[bl] != 0 &&
              closed[tl] == 0 &&
              closed[br] == 0) {
            bridgePair(tl, br);
          }
        }
      }

      for (var i = 0; i < totalPixels; i++) {
        if (closed[i] != 0 && !isProtectedWhite(i)) {
          labels[i] = darkClusterIdx;
        }
      }
    }

    // Recount clusters, drop empties, and sort largest first.
    final finalCounts = Int32List(k);
    for (final label in labels) {
      if (label >= 0) finalCounts[label]++;
    }

    final activeClusters = <int>[
      for (var c = 0; c < k; c++)
        if (finalCounts[c] > 0) c,
    ]..sort((a, b) => finalCounts[b].compareTo(finalCounts[a]));

    final remap = Int32List(k)..fillRange(0, k, -1);
    final paletteArgb = <int>[];
    final sortedCounts = <int>[];

    for (var newIdx = 0; newIdx < activeClusters.length; newIdx++) {
      final oldIdx = activeClusters[newIdx];
      remap[oldIdx] = newIdx;
      final r = centersR[oldIdx].round().clamp(0, 255);
      final g = centersG[oldIdx].round().clamp(0, 255);
      final b = centersB[oldIdx].round().clamp(0, 255);
      paletteArgb.add(0xFF000000 | (r << 16) | (g << 8) | b);
      sortedCounts.add(finalCounts[oldIdx]);
    }

    for (var i = 0; i < totalPixels; i++) {
      final oldLabel = labels[i];
      if (oldLabel >= 0) {
        labels[i] = remap[oldLabel];
      }
    }

    // Build quantized preview PNG.
    final preview = img.Image(width: w, height: h, numChannels: 4);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final label = labels[y * w + x];
        if (label < 0) {
          preview.setPixelRgba(x, y, 0, 0, 0, 0);
        } else {
          final argb = paletteArgb[label];
          preview.setPixelRgba(
            x,
            y,
            (argb >> 16) & 0xFF,
            (argb >> 8) & 0xFF,
            argb & 0xFF,
            255,
          );
        }
      }
    }

    return QuantizedImageResult(
      width: w,
      height: h,
      originalWidth: originalWidth,
      originalHeight: originalHeight,
      paletteArgb: paletteArgb,
      labelMap: labels,
      previewPngBytes: Uint8List.fromList(img.encodePng(preview)),
      pixelCounts: sortedCounts,
    );
  }
}

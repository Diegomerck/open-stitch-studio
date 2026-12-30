import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/design.dart';
import '../models/stitch_object.dart';
import '../models/stitch_point.dart';

/// Zoomable and pannable embroidery stitch preview canvas backed by [CustomPainter].
class StitchCanvas extends StatefulWidget {
  const StitchCanvas({
    super.key,
    required this.design,
    this.selectedRegionId,
    this.onRegionSelected,
  });

  final EmbroideryDesign? design;
  final String? selectedRegionId;
  final ValueChanged<String?>? onRegionSelected;

  @override
  State<StitchCanvas> createState() => _StitchCanvasState();
}

class _StitchCanvasState extends State<StitchCanvas> {
  final TransformationController _transformController =
      TransformationController();

  bool _lightBackground = true;
  bool _showGrid = true;
  bool _showHoop = true;
  bool _showJumps = false;
  bool _showPolygons = false;
  bool _showNeedlePoints = false;

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  void _zoomBy(double factor) {
    final current = _transformController.value.clone();
    final scale = current.getMaxScaleOnAxis();
    final nextScale = (scale * factor).clamp(0.25, 16.0);
    final appliedFactor = nextScale / scale;
    current.scaleByDouble(appliedFactor, appliedFactor, 1.0, 1.0);
    _transformController.value = current;
  }

  void _resetView() {
    _transformController.value = Matrix4.identity();
  }

  void _handleTapUp(TapUpDetails details, Size viewportSize) {
    final onSelected = widget.onRegionSelected;
    final design = widget.design;
    if (onSelected == null) return;
    if (design == null || design.visibleObjects.isEmpty || viewportSize.isEmpty) {
      onSelected(null);
      return;
    }

    final viewport = _CanvasViewport.compute(
      viewportSize,
      design: design,
      showHoop: _showHoop,
    );
    final pt = viewport.screenToMm(details.localPosition);
    final hitToleranceMm = math.max(1.5, 8.0 / viewport.pxPerMm);

    // Search top-most rendered layer first.
    final layers = design.visibleObjects;
    String? bestContainId;
    var bestContainArea = double.infinity;

    for (var i = layers.length - 1; i >= 0; i--) {
      final layer = layers[i];
      for (final region in layer.effectiveRegions) {
        if (region.polygon.containsPoint(pt.x, pt.y)) {
          final area = region.polygon.area;
          if (area < bestContainArea) {
            bestContainArea = area;
            bestContainId = region.id;
          }
        }
      }
      if (bestContainId != null) {
        onSelected(bestContainId);
        return;
      }
    }

    // Fallback: nearest polygon edge within hit tolerance (for thin outlines).
    String? nearestId;
    var nearestDist = hitToleranceMm;
    for (var i = layers.length - 1; i >= 0; i--) {
      final layer = layers[i];
      for (final region in layer.effectiveRegions) {
        final d = region.polygon.distanceToEdge(pt.x, pt.y);
        if (d <= nearestDist) {
          nearestDist = d;
          nearestId = region.id;
        }
      }
    }

    onSelected(nearestId);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final design = widget.design;

    return Container(
      decoration: BoxDecoration(
        color: _lightBackground
            ? const Color(0xFFF2F2EE)
            : const Color(0xFF0E1318),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.35),
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              transformationController: _transformController,
              minScale: 0.25,
              maxScale: 16.0,
              boundaryMargin: const EdgeInsets.all(600),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final size = Size(
                    constraints.maxWidth,
                    constraints.maxHeight,
                  );
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapUp: (details) => _handleTapUp(details, size),
                    child: SizedBox.expand(
                      child: CustomPaint(
                        painter: StitchCanvasPainter(
                          design: design,
                          selectedRegionId: widget.selectedRegionId,
                          lightBackground: _lightBackground,
                          showGrid: _showGrid,
                          showHoop: _showHoop,
                          showJumps: _showJumps,
                          showPolygons: _showPolygons,
                          showNeedlePoints: _showNeedlePoints,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),

          // Empty state overlay.
          if (design == null || design.objects.isEmpty)
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.gesture_rounded,
                    size: 48,
                    color: (_lightBackground
                            ? const Color(0xFF475569)
                            : colorScheme.onSurfaceVariant)
                        .withValues(alpha: 0.6),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'No stitches generated yet',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          color: _lightBackground
                              ? const Color(0xFF334155)
                              : colorScheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Complete Steps 1–3 to preview embroidery stitches.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: (_lightBackground
                                  ? const Color(0xFF475569)
                                  : colorScheme.onSurfaceVariant)
                              .withValues(alpha: 0.8),
                        ),
                  ),
                ],
              ),
            ),

          // View toggle chips (top-left).
          Positioned(
            top: 12,
            left: 12,
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _CanvasChip(
                  label: _lightBackground ? 'Light Fabric' : 'Dark Studio',
                  icon: _lightBackground
                      ? Icons.light_mode_rounded
                      : Icons.dark_mode_rounded,
                  selected: _lightBackground,
                  onTap: () =>
                      setState(() => _lightBackground = !_lightBackground),
                ),
                _CanvasChip(
                  label: 'Grid',
                  icon: Icons.grid_4x4_rounded,
                  selected: _showGrid,
                  onTap: () => setState(() => _showGrid = !_showGrid),
                ),
                _CanvasChip(
                  label: 'Hoop',
                  icon: Icons.crop_square_rounded,
                  selected: _showHoop,
                  onTap: () => setState(() => _showHoop = !_showHoop),
                ),
                _CanvasChip(
                  label: 'Jumps',
                  icon: Icons.timeline_rounded,
                  selected: _showJumps,
                  onTap: () => setState(() => _showJumps = !_showJumps),
                ),
                _CanvasChip(
                  label: 'Outlines',
                  icon: Icons.polyline_rounded,
                  selected: _showPolygons,
                  onTap: () => setState(() => _showPolygons = !_showPolygons),
                ),
                _CanvasChip(
                  label: 'Drops',
                  icon: Icons.scatter_plot_rounded,
                  selected: _showNeedlePoints,
                  onTap: () =>
                      setState(() => _showNeedlePoints = !_showNeedlePoints),
                ),
              ],
            ),
          ),

          // Zoom controls (bottom-right).
          Positioned(
            bottom: 12,
            right: 12,
            child: Card(
              color: const Color(0xD91A222B),
              margin: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(
                  color: colorScheme.outlineVariant.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Zoom Out',
                    icon: const Icon(Icons.remove_rounded, size: 18),
                    onPressed: () => _zoomBy(0.75),
                  ),
                  IconButton(
                    tooltip: 'Fit View',
                    icon: const Icon(Icons.fit_screen_rounded, size: 18),
                    onPressed: _resetView,
                  ),
                  IconButton(
                    tooltip: 'Zoom In',
                    icon: const Icon(Icons.add_rounded, size: 18),
                    onPressed: () => _zoomBy(1.33),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CanvasChip extends StatelessWidget {
  const _CanvasChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: selected ? const Color(0xEB153532) : const Color(0xD91A222B),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected
                  ? cs.primary.withValues(alpha: 0.75)
                  : cs.outlineVariant.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: selected ? cs.primary : cs.onSurfaceVariant,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: selected ? cs.onSurface : cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CanvasViewport {
  const _CanvasViewport({
    required this.pxPerMm,
    required this.centerMmX,
    required this.centerMmY,
    required this.originScreenX,
    required this.originScreenY,
    required this.hoopW,
    required this.hoopH,
  });

  final double pxPerMm;
  final double centerMmX;
  final double centerMmY;
  final double originScreenX;
  final double originScreenY;
  final double hoopW;
  final double hoopH;

  static _CanvasViewport compute(
    Size size, {
    required EmbroideryDesign? design,
    required bool showHoop,
  }) {
    final bounds = design?.bounds ?? DesignBounds.empty;
    final hasBounds = design != null && !bounds.isEmpty;
    final targetW = hasBounds ? math.max(bounds.width, 10.0) : 100.0;
    final targetH = hasBounds ? math.max(bounds.height, 10.0) : 100.0;
    final hoopW = (targetW <= 100.0 && targetH <= 100.0) ? 100.0 : 130.0;
    final hoopH = (targetW <= 100.0 && targetH <= 100.0) ? 100.0 : 180.0;

    final fitW = math.max(targetW, showHoop ? hoopW : targetW);
    final fitH = math.max(targetH, showHoop ? hoopH : targetH);
    const padding = 48.0;
    final availW = math.max(10.0, size.width - padding * 2);
    final availH = math.max(10.0, size.height - padding * 2);
    final pxPerMm = math.min(availW / fitW, availH / fitH);

    return _CanvasViewport(
      pxPerMm: pxPerMm,
      centerMmX: hasBounds ? bounds.centerX : 50.0,
      centerMmY: hasBounds ? bounds.centerY : 50.0,
      originScreenX: size.width * 0.5,
      originScreenY: size.height * 0.5,
      hoopW: hoopW,
      hoopH: hoopH,
    );
  }

  Offset mmToScreen(double mmX, double mmY) => Offset(
        originScreenX + (mmX - centerMmX) * pxPerMm,
        originScreenY + (mmY - centerMmY) * pxPerMm,
      );

  Point2D screenToMm(Offset screenPos) => Point2D(
        centerMmX + (screenPos.dx - originScreenX) / pxPerMm,
        centerMmY + (screenPos.dy - originScreenY) / pxPerMm,
      );
}

/// CustomPainter rendering millimeter grid, Brother hoop bounds, polygons,
/// jump connectors, thread stitch segments, and selected-object highlights.
class StitchCanvasPainter extends CustomPainter {
  const StitchCanvasPainter({
    required this.design,
    required this.selectedRegionId,
    required this.lightBackground,
    required this.showGrid,
    required this.showHoop,
    required this.showJumps,
    required this.showPolygons,
    required this.showNeedlePoints,
  });

  final EmbroideryDesign? design;
  final String? selectedRegionId;
  final bool lightBackground;
  final bool showGrid;
  final bool showHoop;
  final bool showJumps;
  final bool showPolygons;
  final bool showNeedlePoints;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final d = design;
    final viewport = _CanvasViewport.compute(
      size,
      design: d,
      showHoop: showHoop,
    );
    final pxPerMm = viewport.pxPerMm;
    final centerMmX = viewport.centerMmX;
    final centerMmY = viewport.centerMmY;
    final originScreenX = viewport.originScreenX;
    final originScreenY = viewport.originScreenY;
    final hoopW = viewport.hoopW;
    final hoopH = viewport.hoopH;
    final toScreen = viewport.mmToScreen;

    // 1. Studio 10 mm grid.
    if (showGrid && pxPerMm > 0.5) {
      final minorPaint = Paint()
        ..color = lightBackground
            ? const Color(0xFFE0E0D8)
            : const Color(0xFF1F2A35)
        ..strokeWidth = 0.8;
      final majorPaint = Paint()
        ..color = lightBackground
            ? const Color(0xFFCBCBC0)
            : const Color(0xFF2D3C4A)
        ..strokeWidth = 1.2;

      final halfMmW = (size.width / pxPerMm) * 0.6;
      final halfMmH = (size.height / pxPerMm) * 0.6;
      final startX = ((centerMmX - halfMmW) / 10.0).floor() * 10.0;
      final endX = ((centerMmX + halfMmW) / 10.0).ceil() * 10.0;
      final startY = ((centerMmY - halfMmH) / 10.0).floor() * 10.0;
      final endY = ((centerMmY + halfMmH) / 10.0).ceil() * 10.0;

      for (var x = startX; x <= endX; x += 10.0) {
        final sx = toScreen(x, centerMmY).dx;
        final isMajor = ((x - centerMmX).round() % 50 == 0);
        canvas.drawLine(
          Offset(sx, 0),
          Offset(sx, size.height),
          isMajor ? majorPaint : minorPaint,
        );
      }
      for (var y = startY; y <= endY; y += 10.0) {
        final sy = toScreen(centerMmX, y).dy;
        final isMajor = ((y - centerMmY).round() % 50 == 0);
        canvas.drawLine(
          Offset(0, sy),
          Offset(size.width, sy),
          isMajor ? majorPaint : minorPaint,
        );
      }
    }

    // 2. Centered Brother hoop guide.
    if (showHoop) {
      final hoopRect = Rect.fromCenter(
        center: Offset(originScreenX, originScreenY),
        width: hoopW * pxPerMm,
        height: hoopH * pxPerMm,
      );
      final hoopPaint = Paint()
        ..color = lightBackground
            ? const Color(0xFF94A0AA)
            : const Color(0xFF3E5668)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      canvas.drawRRect(
        RRect.fromRectAndRadius(hoopRect, Radius.circular(8 * pxPerMm * 0.4)),
        hoopPaint,
      );

      final textPainter = TextPainter(
        text: TextSpan(
          text: '${hoopW.toInt()}×${hoopH.toInt()} mm hoop',
          style: TextStyle(
            color: lightBackground
                ? const Color(0xFF64748B)
                : const Color(0xFF6B8599),
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      textPainter.paint(
        canvas,
        Offset(hoopRect.left + 8, hoopRect.top - 18),
      );
    }

    if (d == null) return;

    // 3. Optional vector polygon outlines.
    if (showPolygons) {
      for (final StitchObject obj in d.visibleObjects) {
        final polyPaint = Paint()
          ..color = Color(obj.color.argb).withValues(alpha: 0.45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2;

        for (final poly in obj.polygons) {
          _drawRing(canvas, poly.outer, toScreen, polyPaint);
          for (final hole in poly.holes) {
            _drawRing(canvas, hole, toScreen, polyPaint);
          }
        }
      }
    }

    // 4. Stitches layer by layer.
    final threadStroke = math.max(1.0, math.min(2.8, pxPerMm * 0.36));
    final jumpPaint = Paint()
      ..color = lightBackground
          ? const Color(0x9964748B)
          : const Color(0xAA94A3B8)
      ..strokeWidth = 0.9
      ..style = PaintingStyle.stroke;

    for (final StitchObject obj in d.visibleObjects) {
      if (obj.stitches.isEmpty) continue;

      final color = Color(obj.color.argb);
      final stitchPaint = Paint()
        ..color = color
        ..strokeWidth = threadStroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      final needlePaint = Paint()
        ..color = (lightBackground ? Colors.black : Colors.white)
            .withValues(alpha: 0.6)
        ..style = PaintingStyle.fill;

      Offset? prev;
      for (final StitchPoint pt in obj.stitches) {
        final current = toScreen(pt.x, pt.y);
        if (pt.type == StitchType.stitch) {
          if (prev != null) {
            canvas.drawLine(prev, current, stitchPaint);
          }
          if (showNeedlePoints) {
            canvas.drawCircle(current, math.max(1.0, threadStroke * 0.55), needlePaint);
          }
        } else if (showJumps && prev != null) {
          _drawDashedLine(canvas, prev, current, jumpPaint);
        }
        prev = current;
      }
    }

    // 5. Crisp cyan/teal selection outline for the active object.
    final selectedId = selectedRegionId;
    if (selectedId != null) {
      StitchRegion? selectedRegion;
      for (final layer in d.objects) {
        for (final region in layer.effectiveRegions) {
          if (region.id == selectedId) {
            selectedRegion = region;
            break;
          }
        }
        if (selectedRegion != null) break;
      }

      if (selectedRegion != null) {
        final haloPaint = Paint()
          ..color = const Color(0x6606B6D4)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5.5
          ..strokeJoin = StrokeJoin.round;
        final linePaint = Paint()
          ..color = const Color(0xFF06B6D4)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeJoin = StrokeJoin.round;

        _drawRing(canvas, selectedRegion.polygon.outer, toScreen, haloPaint);
        _drawRing(canvas, selectedRegion.polygon.outer, toScreen, linePaint);
        for (final hole in selectedRegion.polygon.holes) {
          _drawRing(canvas, hole, toScreen, haloPaint);
          _drawRing(canvas, hole, toScreen, linePaint);
        }
      }
    }
  }

  void _drawRing(
    Canvas canvas,
    List<Point2D> ring,
    Offset Function(double, double) toScreen,
    Paint paint,
  ) {
    if (ring.length < 3) return;
    final path = Path();
    final first = toScreen(ring.first.x, ring.first.y);
    path.moveTo(first.dx, first.dy);
    for (var i = 1; i < ring.length; i++) {
      final p = toScreen(ring[i].x, ring[i].y);
      path.lineTo(p.dx, p.dy);
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  void _drawDashedLine(Canvas canvas, Offset a, Offset b, Paint paint) {
    final total = (b - a).distance;
    if (total < 1.0) return;
    const dash = 4.0;
    const gap = 3.0;
    final dir = (b - a) / total;
    var dist = 0.0;
    while (dist < total) {
      final end = math.min(total, dist + dash);
      canvas.drawLine(a + dir * dist, a + dir * end, paint);
      dist += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant StitchCanvasPainter oldDelegate) {
    return oldDelegate.design != design ||
        oldDelegate.selectedRegionId != selectedRegionId ||
        oldDelegate.lightBackground != lightBackground ||
        oldDelegate.showGrid != showGrid ||
        oldDelegate.showHoop != showHoop ||
        oldDelegate.showJumps != showJumps ||
        oldDelegate.showPolygons != showPolygons ||
        oldDelegate.showNeedlePoints != showNeedlePoints;
  }
}

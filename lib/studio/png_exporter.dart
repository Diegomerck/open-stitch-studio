import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../exporters/brother_palette.dart';
import '../src/rust/model/element.dart';
import '../src/rust/model/stitch_plan.dart';
import 'studio_models.dart';

/// Renders either the vector design appearance or active [StitchPlan] into a
/// PNG byte buffer with selectable transparent/white background and DPI scale.
Future<Uint8List> exportDesignToPngBytes({
  required List<StudioItem> items,
  required List<StudioObject> transformedObjects,
  StitchPlan? stitchPlan,
  double scale = 2.0,
  bool transparentBackground = true,
  bool renderStitches = false,
  double paddingMm = 4.0,
}) async {
  final bounds = renderStitches && stitchPlan != null && stitchPlan.blocks.isNotEmpty
      ? stitchPlan.bounds
      : computeObjectsBounds(transformedObjects);

  final wMm = math.max(1.0, (bounds.maxX - bounds.minX) + paddingMm * 2.0);
  final hMm = math.max(1.0, (bounds.maxY - bounds.minY) + paddingMm * 2.0);
  final pxPerMm = (4.0 * scale.clamp(1.0, 6.0));
  final imgW = (wMm * pxPerMm).ceil().clamp(64, 4096);
  final imgH = (hMm * pxPerMm).ceil().clamp(64, 4096);
  final actualScale = math.min(imgW / wMm, imgH / hMm);

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);

  if (!transparentBackground) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, imgW.toDouble(), imgH.toDouble()),
      Paint()..color = const Color(0xFFFFFFFF),
    );
  }

  canvas.scale(actualScale, actualScale);
  canvas.translate(-bounds.minX + paddingMm, -bounds.minY + paddingMm);

  if (renderStitches && stitchPlan != null && stitchPlan.blocks.isNotEmpty) {
    for (final block in stitchPlan.blocks) {
      final coords = block.coordsMm;
      final cmds = block.commands;
      final count = math.min(cmds.length, coords.length ~/ 2);
      if (count == 0) continue;
      final path = Path();
      var hasPrev = false;
      for (var i = 0; i < count; i++) {
        final x = coords[2 * i];
        final y = coords[2 * i + 1];
        if ((cmds[i] == 0 || cmds[i] == 3) && hasPrev) {
          path.lineTo(x, y);
        } else {
          path.moveTo(x, y);
        }
        hasPrev = true;
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = Color.fromARGB(255, block.colorR, block.colorG, block.colorB)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.35
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
  } else {
    final itemById = {for (final i in items) i.id: i};
    for (final obj in transformedObjects) {
      final item = itemById[obj.id];
      final fillColor = Color.fromARGB(255, obj.colorR, obj.colorG, obj.colorB)
          .withValues(alpha: (item?.opacity ?? 1.0).clamp(0.0, 1.0));
      final closedPath = Path()..fillType = PathFillType.evenOdd;
      var hasClosed = false;
      final openPath = Path();
      var hasOpen = false;
      for (final poly in obj.polygons) {
        if (isOpenPolygon(poly)) {
          if (poly.outer.length >= 2) {
            openPath.moveTo(poly.outer.first.x, poly.outer.first.y);
            for (var i = 1; i < poly.outer.length; i++) {
              openPath.lineTo(poly.outer[i].x, poly.outer[i].y);
            }
            hasOpen = true;
          }
        } else {
          closedPath.moveTo(poly.outer.first.x, poly.outer.first.y);
          for (var i = 1; i < poly.outer.length; i++) {
            closedPath.lineTo(poly.outer[i].x, poly.outer[i].y);
          }
          closedPath.close();
          for (final h in poly.holes) {
            if (h.points.length < 3) continue;
            closedPath.moveTo(h.points.first.x, h.points.first.y);
            for (var i = 1; i < h.points.length; i++) {
              closedPath.lineTo(h.points[i].x, h.points[i].y);
            }
            closedPath.close();
          }
          hasClosed = true;
        }
      }
      if (hasClosed && obj.hasFill) {
        canvas.drawPath(
          closedPath,
          Paint()
            ..color = fillColor
            ..style = PaintingStyle.fill,
        );
      }
      final hasStroke = obj.strokeColorIndex != null && obj.strokeWidthMm > 0.0;
      if (hasStroke || hasOpen) {
        final sc = hasStroke
            ? Color(BrotherPalette.byIndex(obj.strokeColorIndex!).argb)
                .withValues(alpha: (item?.opacity ?? 1.0).clamp(0.0, 1.0))
            : fillColor;
        final sp = Paint()
          ..color = sc
          ..style = PaintingStyle.stroke
          ..strokeWidth = hasStroke ? obj.strokeWidthMm : 0.4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        if (hasClosed && hasStroke) canvas.drawPath(closedPath, sp);
        if (hasOpen) canvas.drawPath(openPath, sp);
      }
    }
  }

  final picture = recorder.endRecording();
  final img = await picture.toImage(imgW, imgH);
  picture.dispose();
  final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  if (byteData == null) {
    throw StateError('Failed to encode PNG bytes');
  }
  return byteData.buffer.asUint8List();
}

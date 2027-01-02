import 'dart:math' as math;

import '../exporters/brother_palette.dart';
import '../src/rust/model/element.dart';
import '../src/rust/model/geometry.dart';
import 'studio_models.dart';

String _xmlEsc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

String _hexRgb(int r, int g, int b) {
  String h(int v) => (v & 0xFF).toRadixString(16).padLeft(2, '0').toUpperCase();
  return '#${h(r)}${h(g)}${h(b)}';
}

String _hexArgb(int argb) =>
    _hexRgb((argb >> 16) & 0xFF, (argb >> 8) & 0xFF, argb & 0xFF);

/// Returns `true` when any visible item uses Group 1 advanced appearance
/// properties (gradients, caps/joins/dashes, opacity, blend modes, or stack).
bool hasAdvancedSvgAppearance(List<StudioItem> items) {
  for (final item in items) {
    if (item.excluded || !item.visible) continue;
    if (item.fillGradient != null ||
        item.appearanceStack.isNotEmpty ||
        item.opacity < 0.999 ||
        item.blendMode != VectorBlendMode.normal ||
        item.strokeDashPattern.isNotEmpty ||
        item.strokeCap != VectorStrokeCap.round ||
        item.strokeJoin != VectorStrokeJoin.round ||
        item.strokeAlign != VectorStrokeAlign.center) {
      return true;
    }
  }
  return false;
}

void _appendRing(
  StringBuffer buf,
  List<Point2D> ring,
  double minX,
  double minY, {
  required bool closed,
}) {
  if (ring.isEmpty) return;
  buf.write(
    'M ${(ring.first.x - minX).toStringAsFixed(3)} ${(ring.first.y - minY).toStringAsFixed(3)}',
  );
  for (var i = 1; i < ring.length; i++) {
    buf.write(
      ' L ${(ring[i].x - minX).toStringAsFixed(3)} ${(ring[i].y - minY).toStringAsFixed(3)}',
    );
  }
  if (closed) buf.write(' Z');
}

String _buildGradientDef(String id, VectorGradient grad) {
  final buf = StringBuffer();
  final stops = grad.sortedStops;
  if (grad.type == VectorGradientType.radial) {
    buf.write(
      '    <radialGradient id="${_xmlEsc(id)}" cx="${(grad.centerX * 100).toStringAsFixed(1)}%" cy="${(grad.centerY * 100).toStringAsFixed(1)}%" r="${(grad.radius * 100).toStringAsFixed(1)}%">\n',
    );
    for (final st in stops) {
      buf.write(
        '      <stop offset="${(st.offset * 100).toStringAsFixed(1)}%" stop-color="${st.hex}"/>\n',
      );
    }
    buf.write('    </radialGradient>\n');
  } else {
    final rad = grad.angleDeg * math.pi / 180.0;
    final dx = math.cos(rad) * 0.5;
    final dy = math.sin(rad) * 0.5;
    final x1 = ((0.5 - dx) * 100).toStringAsFixed(1);
    final y1 = ((0.5 - dy) * 100).toStringAsFixed(1);
    final x2 = ((0.5 + dx) * 100).toStringAsFixed(1);
    final y2 = ((0.5 + dy) * 100).toStringAsFixed(1);
    buf.write(
      '    <linearGradient id="${_xmlEsc(id)}" x1="$x1%" y1="$y1%" x2="$x2%" y2="$y2%">\n',
    );
    for (final st in stops) {
      buf.write(
        '      <stop offset="${(st.offset * 100).toStringAsFixed(1)}%" stop-color="${st.hex}"/>\n',
      );
    }
    buf.write('    </linearGradient>\n');
  }
  return buf.toString();
}

/// Serializes visible [items] paired with their transformed [objects] into a
/// millimeter `.SVG` preserving `<defs>` linear/radial gradients, stroke
/// cap/join/dash attributes, opacity, `mix-blend-mode`, and appearance stacks.
String exportAppearanceAwareSvg({
  required List<StudioItem> items,
  required List<StudioObject> transformedObjects,
  required String label,
  double? viewMinX,
  double? viewMinY,
  double? viewWidthMm,
  double? viewHeightMm,
}) {
  final objById = <String, StudioObject>{
    for (final o in transformedObjects) o.id: o,
  };
  final visiblePairs = <(StudioItem, StudioObject)>[];
  for (final item in items) {
    if (item.excluded || !item.visible) continue;
    final obj = objById[item.id];
    if (obj == null || !obj.visible) continue;
    if (obj.polygons.isEmpty &&
        (obj.satinRails == null ||
            (obj.satinRails!.railA.isEmpty && obj.satinRails!.railB.isEmpty))) {
      continue;
    }
    visiblePairs.add((item, obj));
  }
  if (visiblePairs.isEmpty) {
    throw StateError('No visible vector objects to export as SVG');
  }

  var minX = double.infinity;
  var minY = double.infinity;
  var maxX = double.negativeInfinity;
  var maxY = double.negativeInfinity;

  void include(Point2D p) {
    if (!p.x.isFinite || !p.y.isFinite) return;
    if (p.x < minX) minX = p.x;
    if (p.y < minY) minY = p.y;
    if (p.x > maxX) maxX = p.x;
    if (p.y > maxY) maxY = p.y;
  }

  for (final (_, obj) in visiblePairs) {
    for (final poly in obj.polygons) {
      for (final p in poly.outer) {
        include(p);
      }
      for (final h in poly.holes) {
        for (final p in h.points) {
          include(p);
        }
      }
    }
    if (obj.satinRails != null) {
      for (final p in obj.satinRails!.railA) {
        include(p);
      }
      for (final p in obj.satinRails!.railB) {
        include(p);
      }
    }
  }

  final originX = viewMinX ?? minX;
  final originY = viewMinY ?? minY;
  final width = math.max(0.1, viewWidthMm ?? (maxX - minX));
  final height = math.max(0.1, viewHeightMm ?? (maxY - minY));

  final defsBuf = StringBuffer();
  final bodyBuf = StringBuffer();
  var gradSeq = 0;

  String registerGrad(VectorGradient g) {
    final id = 'grad_${++gradSeq}';
    defsBuf.write(_buildGradientDef(id, g));
    return id;
  }

  for (final (item, obj) in visiblePairs) {
    final closedBuf = StringBuffer();
    final openBuf = StringBuffer();
    for (final poly in obj.polygons) {
      final isOpen = isOpenPolygon(poly);
      if (isOpen) {
        if (poly.outer.length >= 2) {
          if (openBuf.isNotEmpty) openBuf.write(' ');
          _appendRing(openBuf, poly.outer, originX, originY, closed: false);
        }
      } else {
        if (closedBuf.isNotEmpty) closedBuf.write(' ');
        _appendRing(closedBuf, poly.outer, originX, originY, closed: true);
        for (final h in poly.holes) {
          if (h.points.length >= 3) {
            closedBuf.write(' ');
            _appendRing(closedBuf, h.points, originX, originY, closed: true);
          }
        }
      }
    }
    final dClosed = closedBuf.toString();
    final dOpen = openBuf.toString();

    final groupAttrs = StringBuffer();
    if (item.opacity < 0.999) {
      groupAttrs.write(' opacity="${item.opacity.clamp(0.0, 1.0).toStringAsFixed(3)}"');
    }
    if (item.blendMode != VectorBlendMode.normal) {
      groupAttrs.write(' style="mix-blend-mode:${item.blendMode.svgCssName}"');
    }
    final useGroup = groupAttrs.isNotEmpty || item.appearanceStack.isNotEmpty;
    if (useGroup) {
      bodyBuf.write(
        '  <g id="${_xmlEsc(item.id)}"${groupAttrs.toString()}>\n',
      );
    }
    final indent = useGroup ? '    ' : '  ';

    void emitStrokeAttrs(
      StringBuffer attrs, {
      required String colorHex,
      required double widthMm,
      required VectorStrokeCap cap,
      required VectorStrokeJoin join,
      required List<double> dashMm,
    }) {
      attrs.write(
        ' stroke="$colorHex" stroke-width="${widthMm.toStringAsFixed(2)}" stroke-linecap="${cap.svgName}" stroke-linejoin="${join.svgName}"',
      );
      if (dashMm.isNotEmpty) {
        final ds = dashMm.map((v) => v.toStringAsFixed(2)).join(' ');
        attrs.write(' stroke-dasharray="$ds"');
      }
    }

    if (item.appearanceStack.isNotEmpty) {
      for (final entry in item.appearanceStack) {
        if (!entry.visible) continue;
        final dPath = dClosed.isNotEmpty ? dClosed : dOpen;
        if (dPath.isEmpty) continue;
        final attrs = StringBuffer();
        if (entry.opacity < 0.999) {
          attrs.write(' opacity="${entry.opacity.clamp(0.0, 1.0).toStringAsFixed(3)}"');
        }
        if (entry.blendMode != VectorBlendMode.normal) {
          attrs.write(' style="mix-blend-mode:${entry.blendMode.svgCssName}"');
        }
        if (entry.kind == AppearanceEntryKind.fill && dClosed.isNotEmpty) {
          final fillPaint = entry.gradient != null
              ? 'url(#${registerGrad(entry.gradient!)})'
              : _hexArgb(entry.colorArgb);
          attrs.write(' fill="$fillPaint" fill-rule="evenodd" stroke="none"');
        } else if (entry.kind == AppearanceEntryKind.stroke) {
          attrs.write(' fill="none"');
          emitStrokeAttrs(
            attrs,
            colorHex: _hexArgb(entry.colorArgb),
            widthMm: entry.strokeWidthMm,
            cap: entry.strokeCap,
            join: entry.strokeJoin,
            dashMm: entry.dashPattern,
          );
        } else {
          continue;
        }
        bodyBuf.write(
          '$indent<path d="$dPath"${attrs.toString()} data-appearance-id="${_xmlEsc(entry.id)}"/>\n',
        );
      }
    } else {
      final fillHex = _hexRgb(obj.colorR, obj.colorG, obj.colorB);
      final hasStroke = item.hasStroke;
      final strokeHex = item.strokeColorIndex != null
          ? _hexArgb(BrotherPalette.byIndex(item.strokeColorIndex!).argb)
          : fillHex;

      if (dClosed.isNotEmpty) {
        final attrs = StringBuffer();
        if (item.hasFill) {
          final fillVal = item.fillGradient != null
              ? 'url(#${registerGrad(item.fillGradient!)})'
              : fillHex;
          attrs.write(' fill="$fillVal" fill-rule="evenodd"');
        } else {
          attrs.write(' fill="none"');
        }
        if (hasStroke) {
          emitStrokeAttrs(
            attrs,
            colorHex: strokeHex,
            widthMm: item.strokeWidthMm,
            cap: item.strokeCap,
            join: item.strokeJoin,
            dashMm: item.strokeDashPattern,
          );
        } else if (item.hasFill &&
            obj.stitchType == StitchType.tatamiWithOutline) {
          attrs.write(' stroke="$fillHex" stroke-width="0.30"');
        } else {
          attrs.write(' stroke="none"');
        }
        final idAttr = useGroup ? '' : ' id="${_xmlEsc(item.id)}"';
        bodyBuf.write(
          '$indent<path$idAttr d="$dClosed"${attrs.toString()} data-brother-index="${obj.brotherIndex}" data-brother-name="${_xmlEsc(obj.brotherName)}"/>\n',
        );
      }

      if (dOpen.isNotEmpty) {
        final attrs = StringBuffer(' fill="none"');
        emitStrokeAttrs(
          attrs,
          colorHex: hasStroke ? strokeHex : fillHex,
          widthMm: hasStroke ? item.strokeWidthMm : 0.4,
          cap: item.strokeCap,
          join: item.strokeJoin,
          dashMm: item.strokeDashPattern,
        );
        final idAttr = useGroup ? '' : ' id="${_xmlEsc(item.id)}"';
        bodyBuf.write(
          '$indent<path$idAttr d="$dOpen"${attrs.toString()} data-brother-index="${obj.brotherIndex}" data-brother-name="${_xmlEsc(obj.brotherName)}"/>\n',
        );
      }
    }

    if (useGroup) {
      bodyBuf.write('  </g>\n');
    }
  }

  final safeLabel = label.trim().isEmpty ? 'OPEN_STITCH' : label.trim();
  final out = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln(
      '<svg xmlns="http://www.w3.org/2000/svg" width="${width.toStringAsFixed(3)}mm" height="${height.toStringAsFixed(3)}mm" viewBox="0 0 ${width.toStringAsFixed(3)} ${height.toStringAsFixed(3)}">',
    )
    ..writeln('  <title>${_xmlEsc(safeLabel)}</title>');
  if (defsBuf.isNotEmpty) {
    out
      ..writeln('  <defs>')
      ..write(defsBuf.toString())
      ..writeln('  </defs>');
  }
  out.write(bodyBuf.toString());
  out.writeln('</svg>');
  return out.toString();
}

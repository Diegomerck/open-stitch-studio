import 'stitch_object.dart';
import 'stitch_point.dart';

/// Axis-aligned bounding box of a design in millimeters.
class DesignBounds {
  const DesignBounds({
    required this.minX,
    required this.minY,
    required this.maxX,
    required this.maxY,
  });

  static const empty = DesignBounds(minX: 0, minY: 0, maxX: 0, maxY: 0);

  final double minX;
  final double minY;
  final double maxX;
  final double maxY;

  double get width => maxX - minX;
  double get height => maxY - minY;
  double get centerX => (minX + maxX) * 0.5;
  double get centerY => (minY + maxY) * 0.5;
  bool get isEmpty => width <= 0 && height <= 0;
}

/// Top-level immutable embroidery design model containing ordered color layers.
class EmbroideryDesign {
  const EmbroideryDesign({
    this.name = 'OPEN_STITCH',
    this.targetWidthMm = 100.0,
    required this.targetHeightMm,
    required this.objects,
  });

  final String name;
  final double targetWidthMm;
  final double targetHeightMm;
  final List<StitchObject> objects;

  /// Layers currently enabled for preview and export.
  List<StitchObject> get visibleObjects =>
      objects.where((obj) => obj.visible).toList(growable: false);

  /// Total needle penetration stitches across visible layers.
  int get totalStitchCount =>
      visibleObjects.fold<int>(0, (sum, obj) => sum + obj.stitchCount);

  /// Total jump and trim moves across visible layers.
  int get totalJumpCount =>
      visibleObjects.fold<int>(0, (sum, obj) => sum + obj.jumpCount);

  /// Number of visible layers containing at least one stitch point.
  int get activeColorCount =>
      visibleObjects.where((obj) => obj.stitches.isNotEmpty).length;

  /// Computes the bounding box of all stitches in visible layers.
  DesignBounds get bounds {
    var hasPoint = false;
    var minX = double.infinity;
    var minY = double.infinity;
    var maxX = double.negativeInfinity;
    var maxY = double.negativeInfinity;

    for (final obj in visibleObjects) {
      for (final StitchPoint pt in obj.stitches) {
        if (!hasPoint) {
          hasPoint = true;
          minX = maxX = pt.x;
          minY = maxY = pt.y;
        } else {
          if (pt.x < minX) minX = pt.x;
          if (pt.y < minY) minY = pt.y;
          if (pt.x > maxX) maxX = pt.x;
          if (pt.y > maxY) maxY = pt.y;
        }
      }
    }

    if (!hasPoint) return DesignBounds.empty;
    return DesignBounds(minX: minX, minY: minY, maxX: maxX, maxY: maxY);
  }

  EmbroideryDesign copyWith({
    String? name,
    double? targetWidthMm,
    double? targetHeightMm,
    List<StitchObject>? objects,
  }) {
    return EmbroideryDesign(
      name: name ?? this.name,
      targetWidthMm: targetWidthMm ?? this.targetWidthMm,
      targetHeightMm: targetHeightMm ?? this.targetHeightMm,
      objects: objects ?? this.objects,
    );
  }
}

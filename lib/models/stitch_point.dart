import 'dart:math' as math;

/// The machine operation associated with a coordinate in a stitch sequence.
enum StitchType {
  /// Normal needle penetration stitch.
  stitch,

  /// Movement without needle penetration (thread remains intact).
  jump,

  /// Movement accompanied by a thread trim command.
  trim,
}

/// An immutable stitch coordinate in millimeters relative to the design origin.
class StitchPoint {
  const StitchPoint(
    this.x,
    this.y, {
    this.type = StitchType.stitch,
  });

  /// Horizontal coordinate in millimeters.
  final double x;

  /// Vertical coordinate in millimeters.
  final double y;

  /// Machine instruction type for moving to this point.
  final StitchType type;

  /// Euclidean distance in millimeters to [other].
  double distanceTo(StitchPoint other) {
    final dx = other.x - x;
    final dy = other.y - y;
    return math.sqrt(dx * dx + dy * dy);
  }

  /// Returns a copy with optional field overrides.
  StitchPoint copyWith({
    double? x,
    double? y,
    StitchType? type,
  }) {
    return StitchPoint(
      x ?? this.x,
      y ?? this.y,
      type: type ?? this.type,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is StitchPoint &&
            other.x == x &&
            other.y == y &&
            other.type == type);
  }

  @override
  int get hashCode => Object.hash(x, y, type);

  @override
  String toString() =>
      'StitchPoint(${x.toStringAsFixed(2)}, ${y.toStringAsFixed(2)}, ${type.name})';
}

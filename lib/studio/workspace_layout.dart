import 'dart:convert';

import 'studio_models.dart';

/// Serializable workspace palette arrangement preset supporting docked and
/// floating panels plus custom user-saved named presets.
class WorkspaceLayoutPreset {
  const WorkspaceLayoutPreset({
    required this.id,
    required this.name,
    this.showSequencePanel = true,
    this.showPropertiesPanel = true,
    this.showToolRail = true,
    this.showNavigatorMinimap = false,
    this.floatingSequence = false,
    this.floatingProperties = false,
    this.sequenceFraction = 0.42,
    this.workspaceMode = StudioWorkspaceMode.stitch,
    this.isBuiltIn = false,
  });

  final String id;
  final String name;
  final bool showSequencePanel;
  final bool showPropertiesPanel;
  final bool showToolRail;
  final bool showNavigatorMinimap;
  final bool floatingSequence;
  final bool floatingProperties;
  final double sequenceFraction;
  final StudioWorkspaceMode workspaceMode;
  final bool isBuiltIn;

  WorkspaceLayoutPreset copyWith({
    String? id,
    String? name,
    bool? showSequencePanel,
    bool? showPropertiesPanel,
    bool? showToolRail,
    bool? showNavigatorMinimap,
    bool? floatingSequence,
    bool? floatingProperties,
    double? sequenceFraction,
    StudioWorkspaceMode? workspaceMode,
    bool? isBuiltIn,
  }) =>
      WorkspaceLayoutPreset(
        id: id ?? this.id,
        name: name ?? this.name,
        showSequencePanel: showSequencePanel ?? this.showSequencePanel,
        showPropertiesPanel: showPropertiesPanel ?? this.showPropertiesPanel,
        showToolRail: showToolRail ?? this.showToolRail,
        showNavigatorMinimap: showNavigatorMinimap ?? this.showNavigatorMinimap,
        floatingSequence: floatingSequence ?? this.floatingSequence,
        floatingProperties: floatingProperties ?? this.floatingProperties,
        sequenceFraction:
            (sequenceFraction ?? this.sequenceFraction).clamp(0.22, 0.72),
        workspaceMode: workspaceMode ?? this.workspaceMode,
        isBuiltIn: isBuiltIn ?? this.isBuiltIn,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'showSequencePanel': showSequencePanel,
        'showPropertiesPanel': showPropertiesPanel,
        'showToolRail': showToolRail,
        'showNavigatorMinimap': showNavigatorMinimap,
        'floatingSequence': floatingSequence,
        'floatingProperties': floatingProperties,
        'sequenceFraction': sequenceFraction,
        'workspaceMode': workspaceMode.name,
      };

  factory WorkspaceLayoutPreset.fromJson(Map<String, dynamic> json) {
    final modeName = json['workspaceMode'];
    final mode = modeName == StudioWorkspaceMode.vector.name
        ? StudioWorkspaceMode.vector
        : StudioWorkspaceMode.stitch;
    return WorkspaceLayoutPreset(
      id: json['id'] is String ? json['id'] as String : 'preset_custom',
      name: json['name'] is String ? json['name'] as String : 'Custom',
      showSequencePanel: json['showSequencePanel'] is bool
          ? json['showSequencePanel'] as bool
          : true,
      showPropertiesPanel: json['showPropertiesPanel'] is bool
          ? json['showPropertiesPanel'] as bool
          : true,
      showToolRail:
          json['showToolRail'] is bool ? json['showToolRail'] as bool : true,
      showNavigatorMinimap: json['showNavigatorMinimap'] is bool
          ? json['showNavigatorMinimap'] as bool
          : false,
      floatingSequence: json['floatingSequence'] is bool
          ? json['floatingSequence'] as bool
          : false,
      floatingProperties: json['floatingProperties'] is bool
          ? json['floatingProperties'] as bool
          : false,
      sequenceFraction: (json['sequenceFraction'] is num
              ? (json['sequenceFraction'] as num).toDouble()
              : 0.42)
          .clamp(0.22, 0.72),
      workspaceMode: mode,
      isBuiltIn: false,
    );
  }
}

/// Built-in workspace presets mirroring Wilcom / Illustrator workflows.
class WorkspacePresets {
  const WorkspacePresets._();

  static const WorkspaceLayoutPreset defaultStudio = WorkspaceLayoutPreset(
    id: 'default_studio',
    name: 'Default Studio',
    showSequencePanel: true,
    showPropertiesPanel: true,
    showToolRail: true,
    showNavigatorMinimap: false,
    floatingSequence: false,
    floatingProperties: false,
    sequenceFraction: 0.42,
    workspaceMode: StudioWorkspaceMode.stitch,
    isBuiltIn: true,
  );

  static const WorkspaceLayoutPreset vectorIllustration = WorkspaceLayoutPreset(
    id: 'vector_illustration',
    name: 'Vector Illustration',
    showSequencePanel: true,
    showPropertiesPanel: true,
    showToolRail: true,
    showNavigatorMinimap: true,
    floatingSequence: false,
    floatingProperties: false,
    sequenceFraction: 0.38,
    workspaceMode: StudioWorkspaceMode.vector,
    isBuiltIn: true,
  );

  static const WorkspaceLayoutPreset embroideryDigitizing =
      WorkspaceLayoutPreset(
    id: 'embroidery_digitizing',
    name: 'Embroidery Digitizing',
    showSequencePanel: true,
    showPropertiesPanel: true,
    showToolRail: true,
    showNavigatorMinimap: true,
    floatingSequence: false,
    floatingProperties: false,
    sequenceFraction: 0.48,
    workspaceMode: StudioWorkspaceMode.stitch,
    isBuiltIn: true,
  );

  static const WorkspaceLayoutPreset compactCanvas = WorkspaceLayoutPreset(
    id: 'compact_canvas',
    name: 'Compact Canvas',
    showSequencePanel: false,
    showPropertiesPanel: false,
    showToolRail: true,
    showNavigatorMinimap: true,
    floatingSequence: false,
    floatingProperties: false,
    sequenceFraction: 0.42,
    workspaceMode: StudioWorkspaceMode.stitch,
    isBuiltIn: true,
  );

  static const List<WorkspaceLayoutPreset> builtIns = [
    defaultStudio,
    vectorIllustration,
    embroideryDigitizing,
    compactCanvas,
  ];
}

String encodeWorkspacePresetsJson(List<WorkspaceLayoutPreset> presets) =>
    jsonEncode(presets.map((p) => p.toJson()).toList(growable: false));

List<WorkspaceLayoutPreset> decodeWorkspacePresetsJson(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map<String, dynamic>>()
        .map(WorkspaceLayoutPreset.fromJson)
        .toList(growable: false);
  } catch (_) {
    return const [];
  }
}

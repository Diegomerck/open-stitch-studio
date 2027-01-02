import 'dart:convert';

import 'package:flutter/services.dart';

/// All user-rebindable studio keyboard shortcut actions.
enum StudioShortcutAction {
  undo,
  redo,
  toggleWireframe,
  cut,
  copy,
  paste,
  pasteInPlace,
  duplicate,
  transformAgain,
  selectAll,
  group,
  ungroup,
  joinPaths,
  toolSelect,
  toolNodeEdit,
  toolText,
  toolEyedropper,
  toolBezier,
  toolPencil,
  toolEraser,
  toolPathEraser,
  toolKnife,
  toolRect,
  toolEllipse,
  toolPolygon,
  toolLine,
  toolArc,
  toolSpiral,
  toolPan,
  toolRunning,
  toolSatin,
  toolTatami;
}

/// Serializable key chord binding (`Ctrl` / `Shift` / `Alt` + [LogicalKeyboardKey]).
class ShortcutBinding {
  const ShortcutBinding({
    required this.keyId,
    this.ctrl = false,
    this.shift = false,
    this.alt = false,
  });

  final int keyId;
  final bool ctrl;
  final bool shift;
  final bool alt;

  LogicalKeyboardKey get key =>
      LogicalKeyboardKey.findKeyByKeyId(keyId) ?? LogicalKeyboardKey.space;

  bool matches(LogicalKeyboardKey pressed, {required bool ctrl, required bool shift, required bool alt}) {
    return pressed.keyId == keyId &&
        this.ctrl == ctrl &&
        this.shift == shift &&
        this.alt == alt;
  }

  String get displayLabel {
    final parts = <String>[
      if (ctrl) 'Ctrl',
      if (alt) 'Alt',
      if (shift) 'Shift',
      _shortKeyName(key),
    ];
    return parts.join('+');
  }

  static String _shortKeyName(LogicalKeyboardKey k) {
    final label = k.keyLabel;
    if (label.isNotEmpty && label != ' ') return label.toUpperCase();
    return k.debugName ?? 'Key';
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'keyId': keyId,
        if (ctrl) 'ctrl': ctrl,
        if (shift) 'shift': shift,
        if (alt) 'alt': alt,
      };

  factory ShortcutBinding.fromJson(Map<String, dynamic> json) =>
      ShortcutBinding(
        keyId: json['keyId'] is int
            ? json['keyId'] as int
            : LogicalKeyboardKey.keyV.keyId,
        ctrl: json['ctrl'] is bool ? json['ctrl'] as bool : false,
        shift: json['shift'] is bool ? json['shift'] as bool : false,
        alt: json['alt'] is bool ? json['alt'] as bool : false,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ShortcutBinding &&
          other.keyId == keyId &&
          other.ctrl == ctrl &&
          other.shift == shift &&
          other.alt == alt);

  @override
  int get hashCode => Object.hash(keyId, ctrl, shift, alt);
}

/// Immutable shortcut keymap with conflict detection and JSON profile import/export.
class ShortcutMap {
  const ShortcutMap(this._bindings);

  final Map<StudioShortcutAction, ShortcutBinding> _bindings;

  static final ShortcutMap defaults = ShortcutMap({
    StudioShortcutAction.undo: ShortcutBinding(
      keyId: LogicalKeyboardKey.keyZ.keyId,
      ctrl: true,
    ),
    StudioShortcutAction.redo: ShortcutBinding(
      keyId: LogicalKeyboardKey.keyZ.keyId,
      ctrl: true,
      shift: true,
    ),
    StudioShortcutAction.toggleWireframe: ShortcutBinding(
      keyId: LogicalKeyboardKey.keyY.keyId,
      ctrl: true,
    ),
    StudioShortcutAction.cut: ShortcutBinding(
      keyId: LogicalKeyboardKey.keyX.keyId,
      ctrl: true,
    ),
    StudioShortcutAction.copy: ShortcutBinding(
      keyId: LogicalKeyboardKey.keyC.keyId,
      ctrl: true,
    ),
    StudioShortcutAction.paste: ShortcutBinding(
      keyId: LogicalKeyboardKey.keyV.keyId,
      ctrl: true,
    ),
    StudioShortcutAction.pasteInPlace: ShortcutBinding(
      keyId: LogicalKeyboardKey.keyV.keyId,
      ctrl: true,
      shift: true,
    ),
    StudioShortcutAction.duplicate: ShortcutBinding(
      keyId: LogicalKeyboardKey.keyD.keyId,
      ctrl: true,
    ),
    StudioShortcutAction.transformAgain: ShortcutBinding(
      keyId: LogicalKeyboardKey.keyD.keyId,
      ctrl: true,
      alt: true,
    ),
    StudioShortcutAction.selectAll: ShortcutBinding(
      keyId: LogicalKeyboardKey.keyA.keyId,
      ctrl: true,
    ),
    StudioShortcutAction.group: ShortcutBinding(
      keyId: LogicalKeyboardKey.keyG.keyId,
      ctrl: true,
    ),
    StudioShortcutAction.ungroup: ShortcutBinding(
      keyId: LogicalKeyboardKey.keyG.keyId,
      ctrl: true,
      shift: true,
    ),
    StudioShortcutAction.joinPaths: ShortcutBinding(
      keyId: LogicalKeyboardKey.keyJ.keyId,
      ctrl: true,
    ),
    StudioShortcutAction.toolSelect:
        ShortcutBinding(keyId: LogicalKeyboardKey.keyV.keyId),
    StudioShortcutAction.toolNodeEdit:
        ShortcutBinding(keyId: LogicalKeyboardKey.keyN.keyId),
    StudioShortcutAction.toolText:
        ShortcutBinding(keyId: LogicalKeyboardKey.keyT.keyId),
    StudioShortcutAction.toolEyedropper:
        ShortcutBinding(keyId: LogicalKeyboardKey.keyI.keyId),
    StudioShortcutAction.toolBezier:
        ShortcutBinding(keyId: LogicalKeyboardKey.keyB.keyId),
    StudioShortcutAction.toolPencil:
        ShortcutBinding(keyId: LogicalKeyboardKey.keyD.keyId),
    StudioShortcutAction.toolEraser:
        ShortcutBinding(keyId: LogicalKeyboardKey.keyE.keyId),
    StudioShortcutAction.toolPathEraser:
        ShortcutBinding(keyId: LogicalKeyboardKey.keyX.keyId),
    StudioShortcutAction.toolKnife:
        ShortcutBinding(keyId: LogicalKeyboardKey.keyK.keyId),
    StudioShortcutAction.toolRect:
        ShortcutBinding(keyId: LogicalKeyboardKey.keyU.keyId),
    StudioShortcutAction.toolEllipse:
        ShortcutBinding(keyId: LogicalKeyboardKey.keyO.keyId),
    StudioShortcutAction.toolPolygon:
        ShortcutBinding(keyId: LogicalKeyboardKey.keyP.keyId),
    StudioShortcutAction.toolLine:
        ShortcutBinding(keyId: LogicalKeyboardKey.keyL.keyId),
    StudioShortcutAction.toolArc:
        ShortcutBinding(keyId: LogicalKeyboardKey.keyA.keyId),
    StudioShortcutAction.toolSpiral:
        ShortcutBinding(keyId: LogicalKeyboardKey.keyG.keyId),
    StudioShortcutAction.toolPan:
        ShortcutBinding(keyId: LogicalKeyboardKey.keyH.keyId),
    StudioShortcutAction.toolRunning:
        ShortcutBinding(keyId: LogicalKeyboardKey.keyR.keyId),
    StudioShortcutAction.toolSatin:
        ShortcutBinding(keyId: LogicalKeyboardKey.keyS.keyId),
    StudioShortcutAction.toolTatami:
        ShortcutBinding(keyId: LogicalKeyboardKey.keyF.keyId),
  });

  ShortcutBinding bindingFor(StudioShortcutAction action) =>
      _bindings[action] ?? defaults._bindings[action]!;

  String labelFor(StudioShortcutAction action) =>
      bindingFor(action).displayLabel;

  /// Returns other actions already bound to [candidate].
  List<StudioShortcutAction> findConflicts(
    ShortcutBinding candidate, {
    StudioShortcutAction? excludeAction,
  }) {
    final conflicts = <StudioShortcutAction>[];
    for (final entry in _bindings.entries) {
      if (entry.key == excludeAction) continue;
      if (entry.value == candidate) conflicts.add(entry.key);
    }
    return conflicts;
  }

  ShortcutMap rebind(StudioShortcutAction action, ShortcutBinding binding) {
    final next = Map<StudioShortcutAction, ShortcutBinding>.from(_bindings);
    next[action] = binding;
    return ShortcutMap(next);
  }

  String toJsonString() {
    final map = <String, dynamic>{
      for (final entry in _bindings.entries) entry.key.name: entry.value.toJson(),
    };
    return const JsonEncoder.withIndent('  ').convert(map);
  }

  static ShortcutMap fromJsonString(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Shortcuts JSON must be an object');
    }
    final next = Map<StudioShortcutAction, ShortcutBinding>.from(
      defaults._bindings,
    );
    for (final action in StudioShortcutAction.values) {
      final v = decoded[action.name];
      if (v is Map<String, dynamic>) {
        next[action] = ShortcutBinding.fromJson(v);
      }
    }
    return ShortcutMap(next);
  }

  /// Human-readable label for Settings UI.
  static String actionTitle(StudioShortcutAction action, {bool isEs = false}) =>
      switch (action) {
        StudioShortcutAction.undo => isEs ? 'Deshacer' : 'Undo',
        StudioShortcutAction.redo => isEs ? 'Rehacer' : 'Redo',
        StudioShortcutAction.toggleWireframe =>
          isEs ? 'Modo esquema / alambre' : 'Wireframe / Outline Mode',
        StudioShortcutAction.cut => isEs ? 'Cortar' : 'Cut',
        StudioShortcutAction.copy => isEs ? 'Copiar' : 'Copy',
        StudioShortcutAction.paste => isEs ? 'Pegar' : 'Paste',
        StudioShortcutAction.pasteInPlace =>
          isEs ? 'Pegar en su lugar' : 'Paste in Place',
        StudioShortcutAction.duplicate => isEs ? 'Duplicar' : 'Duplicate',
        StudioShortcutAction.transformAgain =>
          isEs ? 'Repetir transformación' : 'Transform Again',
        StudioShortcutAction.selectAll =>
          isEs ? 'Seleccionar todo' : 'Select All',
        StudioShortcutAction.group => isEs ? 'Agrupar' : 'Group',
        StudioShortcutAction.ungroup => isEs ? 'Desagrupar' : 'Ungroup',
        StudioShortcutAction.joinPaths => isEs ? 'Unir trazos' : 'Join Paths',
        StudioShortcutAction.toolSelect =>
          isEs ? 'Herramienta Seleccionar' : 'Select Tool',
        StudioShortcutAction.toolNodeEdit =>
          isEs ? 'Editar nodos' : 'Node Edit Tool',
        StudioShortcutAction.toolText => isEs ? 'Texto' : 'Text Tool',
        StudioShortcutAction.toolEyedropper =>
          isEs ? 'Cuentagotas' : 'Eyedropper Tool',
        StudioShortcutAction.toolBezier => isEs ? 'Pluma / Bézier' : 'Pen Tool',
        StudioShortcutAction.toolPencil => isEs ? 'Lápiz' : 'Pencil Tool',
        StudioShortcutAction.toolEraser => isEs ? 'Borrador' : 'Eraser Tool',
        StudioShortcutAction.toolPathEraser =>
          isEs ? 'Borrador de trazo' : 'Path Eraser Tool',
        StudioShortcutAction.toolKnife => isEs ? 'Cuchilla' : 'Knife Tool',
        StudioShortcutAction.toolRect => isEs ? 'Rectángulo' : 'Rectangle Tool',
        StudioShortcutAction.toolEllipse => isEs ? 'Elipse' : 'Ellipse Tool',
        StudioShortcutAction.toolPolygon => isEs ? 'Polígono' : 'Polygon Tool',
        StudioShortcutAction.toolLine => isEs ? 'Línea' : 'Line Tool',
        StudioShortcutAction.toolArc => isEs ? 'Arco' : 'Arc Tool',
        StudioShortcutAction.toolSpiral => isEs ? 'Espiral' : 'Spiral Tool',
        StudioShortcutAction.toolPan => isEs ? 'Mano / Desplazar' : 'Pan Tool',
        StudioShortcutAction.toolRunning =>
          isEs ? 'Pespunte' : 'Running Stitch Tool',
        StudioShortcutAction.toolSatin =>
          isEs ? 'Columna Satín' : 'Satin Column Tool',
        StudioShortcutAction.toolTatami =>
          isEs ? 'Relleno Tatami' : 'Tatami Fill Tool',
      };
}

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_strings.dart';
import '../models/machine_preset.dart';
import '../studio/recent_projects.dart';
import '../studio/shortcut_registry.dart';
import '../studio/snap_engine.dart';
import '../studio/workspace_layout.dart';

/// Supported background auto-save intervals in minutes.
const List<int> supportedAutoSaveIntervalsMin = [1, 2, 5, 10];

/// Supported maximum auto-save history snapshots retained per project.
const List<int> supportedMaxAutoSavesPerProject = [1, 3, 5, 10];

/// Clamps/normalizes max auto-saves per project to one of
/// [supportedMaxAutoSavesPerProject], defaulting to `3`.
int normalizeMaxAutoSavesPerProject(int raw) {
  if (supportedMaxAutoSavesPerProject.contains(raw)) return raw;
  var best = 3;
  var bestDiff = (raw - best).abs();
  for (final option in supportedMaxAutoSavesPerProject) {
    final diff = (raw - option).abs();
    if (diff < bestDiff) {
      bestDiff = diff;
      best = option;
    }
  }
  return best;
}

/// Clamps/normalizes an auto-save interval to one of
/// [supportedAutoSaveIntervalsMin], defaulting to `2` minutes.
int normalizeAutoSaveIntervalMin(int raw) {
  if (supportedAutoSaveIntervalsMin.contains(raw)) return raw;
  var best = 2;
  var bestDiff = (raw - best).abs();
  for (final option in supportedAutoSaveIntervalsMin) {
    final diff = (raw - option).abs();
    if (diff < bestDiff) {
      bestDiff = diff;
      best = option;
    }
  }
  return best;
}

/// Persists and broadcasts language, appearance, embroidery machine preset,
/// snapping, and auto-save recovery preferences for the app.
class AppSettingsController extends ChangeNotifier {
  AppSettingsController({
    AppLanguage initialLanguage = AppLanguage.es,
    ThemeMode initialThemeMode = ThemeMode.dark,
    String initialMachinePresetId = MachinePresets.brotherSe600Id,
    double initialCustomHoopWidthMm = 100.0,
    double initialCustomHoopHeightMm = 100.0,
    List<CustomHoopPreset> initialCustomHoops = const [],
    bool initialSnapToGrid = false,
    bool initialSnapToPoints = false,
    double initialGridSpacingMm = 5.0,
    bool initialAutoSaveEnabled = true,
    int initialAutoSaveIntervalMin = 2,
    int initialMaxAutoSavesPerProject = 3,
    String? initialCustomAutoSaveDir,
    List<RecentProjectEntry> initialRecentProjects = const [],
    List<WorkspaceLayoutPreset> initialWorkspacePresets = const [],
    ShortcutMap? initialShortcuts,
  })  : _language = initialLanguage,
        _themeMode = initialThemeMode,
        _machinePresetId = initialMachinePresetId,
        _customHoopWidthMm = initialCustomHoopWidthMm.clamp(40.0, 360.0),
        _customHoopHeightMm = initialCustomHoopHeightMm.clamp(40.0, 360.0),
        _customHoops = List<CustomHoopPreset>.from(initialCustomHoops),
        _snapToGrid = initialSnapToGrid,
        _snapToPoints = initialSnapToPoints,
        _gridSpacingMm = normalizeGridSpacingMm(initialGridSpacingMm),
        _autoSaveEnabled = initialAutoSaveEnabled,
        _autoSaveIntervalMin =
            normalizeAutoSaveIntervalMin(initialAutoSaveIntervalMin),
        _maxAutoSavesPerProject =
            normalizeMaxAutoSavesPerProject(initialMaxAutoSavesPerProject),
        _customAutoSaveDir = _normalizeOptionalDir(initialCustomAutoSaveDir),
        _recentProjects = List<RecentProjectEntry>.from(initialRecentProjects),
        _workspacePresets =
            List<WorkspaceLayoutPreset>.from(initialWorkspacePresets),
        _shortcuts = initialShortcuts ?? ShortcutMap.defaults;

  static String? _normalizeOptionalDir(String? raw) {
    final trimmed = raw?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  static const String languageKey = 'oss_language';
  static const String themeModeKey = 'oss_theme_mode';
  static const String machinePresetIdKey = 'oss_machine_preset_id';
  static const String customHoopWidthKey = 'oss_custom_hoop_width_mm';
  static const String customHoopHeightKey = 'oss_custom_hoop_height_mm';
  static const String customHoopsKey = 'oss_custom_hoops_v1';
  static const String snapToGridKey = 'oss_snap_to_grid';
  static const String snapToPointsKey = 'oss_snap_to_points';
  static const String gridSpacingMmKey = 'oss_grid_spacing_mm';
  static const String autoSaveEnabledKey = 'oss_autosave_enabled';
  static const String autoSaveIntervalMinKey = 'oss_autosave_interval_min';
  static const String maxAutoSavesPerProjectKey =
      'oss_max_autosaves_per_project';
  static const String customAutoSaveDirKey = 'oss_custom_autosave_dir';
  static const String recentProjectsKey = 'oss_recent_projects_v1';
  static const String workspacePresetsKey = 'oss_workspace_presets_v1';
  static const String customShortcutsKey = 'oss_custom_shortcuts_v1';

  AppLanguage _language;
  ThemeMode _themeMode;
  String _machinePresetId;
  double _customHoopWidthMm;
  double _customHoopHeightMm;
  List<CustomHoopPreset> _customHoops;
  bool _snapToGrid;
  bool _snapToPoints;
  double _gridSpacingMm;
  bool _autoSaveEnabled;
  int _autoSaveIntervalMin;
  int _maxAutoSavesPerProject;
  String? _customAutoSaveDir;
  List<RecentProjectEntry> _recentProjects;
  List<WorkspaceLayoutPreset> _workspacePresets;
  ShortcutMap _shortcuts;

  AppLanguage get language => _language;
  ThemeMode get themeMode => _themeMode;
  String get machinePresetId => _machinePresetId;
  double get customHoopWidthMm => _customHoopWidthMm;
  double get customHoopHeightMm => _customHoopHeightMm;
  List<CustomHoopPreset> get customHoops => List.unmodifiable(_customHoops);
  List<MachinePreset> get availableMachinePresets => [
        ...MachinePresets.all,
        ..._customHoops.map((h) => h.toMachinePreset()),
      ];
  bool get snapToGrid => _snapToGrid;
  bool get snapToPoints => _snapToPoints;
  double get gridSpacingMm => _gridSpacingMm;
  bool get autoSaveEnabled => _autoSaveEnabled;
  int get autoSaveIntervalMin => _autoSaveIntervalMin;
  int get maxAutoSavesPerProject => _maxAutoSavesPerProject;
  String? get customAutoSaveDir => _customAutoSaveDir;
  List<RecentProjectEntry> get recentProjects =>
      List.unmodifiable(_recentProjects);
  List<WorkspaceLayoutPreset> get customWorkspacePresets =>
      List.unmodifiable(_workspacePresets);
  List<WorkspaceLayoutPreset> get allWorkspacePresets => [
        ...WorkspacePresets.builtIns,
        ..._workspacePresets,
      ];
  ShortcutMap get shortcuts => _shortcuts;

  AppStrings get strings => AppStrings.forLanguage(_language);

  MachinePreset get machinePreset => MachinePresets.resolve(
        _machinePresetId,
        customWidthMm: _customHoopWidthMm,
        customHeightMm: _customHoopHeightMm,
        customHoops: _customHoops,
      );

  /// Loads persisted preferences from local storage, falling back silently to
  /// defaults if storage is unavailable (e.g., restricted web/test environments).
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedLang = prefs.getString(languageKey);
      final savedTheme = prefs.getString(themeModeKey);
      final savedPresetId = prefs.getString(machinePresetIdKey);
      final savedCustomW = prefs.getDouble(customHoopWidthKey);
      final savedCustomH = prefs.getDouble(customHoopHeightKey);
      final savedCustomHoopsRaw = prefs.getString(customHoopsKey);
      final savedSnapGrid = prefs.getBool(snapToGridKey);
      final savedSnapPoints = prefs.getBool(snapToPointsKey);
      final savedGridSpacing = prefs.getDouble(gridSpacingMmKey);
      final savedAutoSaveEnabled = prefs.getBool(autoSaveEnabledKey);
      final savedAutoSaveInterval = prefs.getInt(autoSaveIntervalMinKey);
      final savedMaxAutoSaves = prefs.getInt(maxAutoSavesPerProjectKey);
      final savedCustomAutoSaveDir = prefs.getString(customAutoSaveDirKey);
      final savedRecentRaw = prefs.getString(recentProjectsKey);
      final savedWsRaw = prefs.getString(workspacePresetsKey);
      final savedShortcutsRaw = prefs.getString(customShortcutsKey);

      final nextLang = savedLang == 'en' ? AppLanguage.en : AppLanguage.es;
      final nextTheme =
          savedTheme == 'light' ? ThemeMode.light : ThemeMode.dark;
      final nextCustomHoops =
          (savedCustomHoopsRaw != null && savedCustomHoopsRaw.isNotEmpty)
              ? decodeCustomHoopsJson(savedCustomHoopsRaw)
              : const <CustomHoopPreset>[];
      final nextPresetId = MachinePresets.resolve(
        savedPresetId,
        customHoops: nextCustomHoops,
      ).id;
      final nextCustomW = (savedCustomW ?? 100.0).clamp(40.0, 360.0);
      final nextCustomH = (savedCustomH ?? 100.0).clamp(40.0, 360.0);
      final nextSnapGrid = savedSnapGrid ?? false;
      final nextSnapPoints = savedSnapPoints ?? false;
      final nextGridSpacing = normalizeGridSpacingMm(savedGridSpacing ?? 5.0);
      final nextAutoSaveEnabled = savedAutoSaveEnabled ?? true;
      final nextAutoSaveInterval =
          normalizeAutoSaveIntervalMin(savedAutoSaveInterval ?? 2);
      final nextMaxAutoSaves =
          normalizeMaxAutoSavesPerProject(savedMaxAutoSaves ?? 3);
      final nextCustomAutoSaveDir =
          _normalizeOptionalDir(savedCustomAutoSaveDir);
      final nextRecentProjects =
          (savedRecentRaw != null && savedRecentRaw.isNotEmpty)
              ? decodeRecentProjectsJson(savedRecentRaw)
              : const <RecentProjectEntry>[];
      final nextWorkspacePresets =
          (savedWsRaw != null && savedWsRaw.isNotEmpty)
              ? decodeWorkspacePresetsJson(savedWsRaw)
              : const <WorkspaceLayoutPreset>[];
      ShortcutMap nextShortcuts = ShortcutMap.defaults;
      if (savedShortcutsRaw != null && savedShortcutsRaw.isNotEmpty) {
        try {
          nextShortcuts = ShortcutMap.fromJsonString(savedShortcutsRaw);
        } catch (_) {
          nextShortcuts = ShortcutMap.defaults;
        }
      }

      final changed = nextLang != _language ||
          nextTheme != _themeMode ||
          nextPresetId != _machinePresetId ||
          nextCustomW != _customHoopWidthMm ||
          nextCustomH != _customHoopHeightMm ||
          nextCustomHoops.length != _customHoops.length ||
          nextSnapGrid != _snapToGrid ||
          nextSnapPoints != _snapToPoints ||
          nextGridSpacing != _gridSpacingMm ||
          nextAutoSaveEnabled != _autoSaveEnabled ||
          nextAutoSaveInterval != _autoSaveIntervalMin ||
          nextMaxAutoSaves != _maxAutoSavesPerProject ||
          nextCustomAutoSaveDir != _customAutoSaveDir ||
          nextRecentProjects.length != _recentProjects.length;

      _language = nextLang;
      _themeMode = nextTheme;
      _machinePresetId = nextPresetId;
      _customHoopWidthMm = nextCustomW;
      _customHoopHeightMm = nextCustomH;
      _customHoops = List<CustomHoopPreset>.from(nextCustomHoops);
      _snapToGrid = nextSnapGrid;
      _snapToPoints = nextSnapPoints;
      _gridSpacingMm = nextGridSpacing;
      _autoSaveEnabled = nextAutoSaveEnabled;
      _autoSaveIntervalMin = nextAutoSaveInterval;
      _maxAutoSavesPerProject = nextMaxAutoSaves;
      _customAutoSaveDir = nextCustomAutoSaveDir;
      _recentProjects = List<RecentProjectEntry>.from(nextRecentProjects);
      _workspacePresets =
          List<WorkspaceLayoutPreset>.from(nextWorkspacePresets);
      _shortcuts = nextShortcuts;
      if (changed) notifyListeners();
    } catch (_) {
      // Safe fallback: keep current in-memory defaults.
    }
  }

  /// Updates and persists the active interface language.
  Future<void> setLanguage(AppLanguage lang) async {
    if (_language == lang) return;
    _language = lang;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(languageKey, lang.name);
    } catch (_) {
      // Ignore persistence errors so UI state remains responsive.
    }
  }

  /// Updates and persists the active theme mode (light or dark).
  Future<void> setThemeMode(ThemeMode mode) async {
    final normalized =
        mode == ThemeMode.light ? ThemeMode.light : ThemeMode.dark;
    if (_themeMode == normalized) return;
    _themeMode = normalized;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        themeModeKey,
        normalized == ThemeMode.light ? 'light' : 'dark',
      );
    } catch (_) {
      // Ignore persistence errors so UI state remains responsive.
    }
  }

  /// Updates and persists the active embroidery machine preset by [id].
  Future<void> setMachinePresetId(String id) async {
    final resolved = MachinePresets.resolve(
      id,
      customWidthMm: _customHoopWidthMm,
      customHeightMm: _customHoopHeightMm,
      customHoops: _customHoops,
    );
    if (_machinePresetId == resolved.id) return;
    _machinePresetId = resolved.id;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(machinePresetIdKey, resolved.id);
    } catch (_) {
      // Ignore persistence errors so UI state remains responsive.
    }
  }

  Future<void> _persistCustomHoops() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        customHoopsKey,
        encodeCustomHoopsJson(_customHoops),
      );
    } catch (_) {}
  }

  /// Creates and persists a new named custom hoop preset.
  Future<CustomHoopPreset> addCustomHoop({
    required String name,
    required double widthMm,
    required double heightMm,
    bool selectAfterAdd = true,
  }) async {
    var seq = _customHoops.length + 1;
    final existingIds = _customHoops.map((h) => h.id).toSet();
    while (existingIds.contains('custom_hoop_$seq')) {
      seq++;
    }
    final created = CustomHoopPreset(
      id: 'custom_hoop_$seq',
      name: name,
      widthMm: widthMm,
      heightMm: heightMm,
    );
    _customHoops = [..._customHoops, created];
    if (selectAfterAdd) {
      _machinePresetId = created.id;
    }
    notifyListeners();
    await _persistCustomHoops();
    if (selectAfterAdd) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(machinePresetIdKey, created.id);
      } catch (_) {}
    }
    return created;
  }

  /// Updates an existing custom hoop preset by [id] and persists the change.
  Future<void> updateCustomHoop(
    String id, {
    required String name,
    required double widthMm,
    required double heightMm,
  }) async {
    final idx = _customHoops.indexWhere((h) => h.id == id);
    if (idx < 0) return;
    final next = List<CustomHoopPreset>.from(_customHoops);
    next[idx] = next[idx].copyWith(
      name: name,
      widthMm: widthMm,
      heightMm: heightMm,
    );
    _customHoops = next;
    notifyListeners();
    await _persistCustomHoops();
  }

  /// Deletes a custom hoop preset by [id]. If it was active, falls back to
  /// Brother SE600 (`100 × 100 mm`) cleanly.
  Future<void> deleteCustomHoop(String id) async {
    final idx = _customHoops.indexWhere((h) => h.id == id);
    if (idx < 0) return;
    final next = List<CustomHoopPreset>.from(_customHoops)..removeAt(idx);
    _customHoops = next;
    final resetActive = _machinePresetId == id;
    if (resetActive) {
      _machinePresetId = MachinePresets.brotherSe600Id;
    }
    notifyListeners();
    await _persistCustomHoops();
    if (resetActive) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(machinePresetIdKey, _machinePresetId);
      } catch (_) {}
    }
  }

  /// Updates and persists custom hoop dimensions, automatically switching the
  /// active preset to [MachinePresets.customId].
  Future<void> setCustomHoopSize({
    double? widthMm,
    double? heightMm,
  }) async {
    final nextW = (widthMm ?? _customHoopWidthMm).clamp(40.0, 360.0);
    final nextH = (heightMm ?? _customHoopHeightMm).clamp(40.0, 360.0);
    if (_machinePresetId == MachinePresets.customId &&
        nextW == _customHoopWidthMm &&
        nextH == _customHoopHeightMm) {
      return;
    }
    _machinePresetId = MachinePresets.customId;
    _customHoopWidthMm = nextW;
    _customHoopHeightMm = nextH;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(machinePresetIdKey, MachinePresets.customId);
      await prefs.setDouble(customHoopWidthKey, nextW);
      await prefs.setDouble(customHoopHeightKey, nextH);
    } catch (_) {
      // Ignore persistence errors so UI state remains responsive.
    }
  }

  /// Updates and persists Snap to Grid.
  Future<void> setSnapToGrid(bool enabled) async {
    if (_snapToGrid == enabled) return;
    _snapToGrid = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(snapToGridKey, enabled);
    } catch (_) {}
  }

  /// Updates and persists Snap to Point/Node.
  Future<void> setSnapToPoints(bool enabled) async {
    if (_snapToPoints == enabled) return;
    _snapToPoints = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(snapToPointsKey, enabled);
    } catch (_) {}
  }

  /// Updates and persists Grid Spacing in mm (`1`, `2`, `5`, or `10`).
  Future<void> setGridSpacingMm(double spacingMm) async {
    final normalized = normalizeGridSpacingMm(spacingMm);
    if ((normalized - _gridSpacingMm).abs() < 1e-6) return;
    _gridSpacingMm = normalized;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(gridSpacingMmKey, normalized);
    } catch (_) {}
  }

  /// Updates and persists background auto-save enabled state.
  Future<void> setAutoSaveEnabled(bool enabled) async {
    if (_autoSaveEnabled == enabled) return;
    _autoSaveEnabled = enabled;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(autoSaveEnabledKey, enabled);
    } catch (_) {}
  }

  /// Updates and persists background auto-save interval (`1`, `2`, `5`, `10` min).
  Future<void> setAutoSaveIntervalMin(int minutes) async {
    final normalized = normalizeAutoSaveIntervalMin(minutes);
    if (_autoSaveIntervalMin == normalized) return;
    _autoSaveIntervalMin = normalized;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(autoSaveIntervalMinKey, normalized);
    } catch (_) {}
  }

  /// Updates and persists the maximum auto-save snapshots retained per project
  /// (`1`, `3`, `5`, `10`).
  Future<void> setMaxAutoSavesPerProject(int count) async {
    final normalized = normalizeMaxAutoSavesPerProject(count);
    if (_maxAutoSavesPerProject == normalized) return;
    _maxAutoSavesPerProject = normalized;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(maxAutoSavesPerProjectKey, normalized);
    } catch (_) {}
  }

  /// Updates and persists a custom auto-save directory path (`null` or empty
  /// resets back to the platform default app-data folder).
  Future<void> setCustomAutoSaveDir(String? dirPath) async {
    final normalized = _normalizeOptionalDir(dirPath);
    if (_customAutoSaveDir == normalized) return;
    _customAutoSaveDir = normalized;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (normalized == null) {
        await prefs.remove(customAutoSaveDirKey);
      } else {
        await prefs.setString(customAutoSaveDirKey, normalized);
      }
    } catch (_) {}
  }

  Future<void> _persistRecentProjects() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        recentProjectsKey,
        encodeRecentProjectsJson(_recentProjects),
      );
    } catch (_) {}
  }

  /// Inserts or replaces a project entry in `File → Open Recent`, strictly
  /// deduplicating to at most 1 entry per project.
  Future<void> recordRecentProject(
    RecentProjectEntry entry, {
    String? replaceProjectKey,
  }) async {
    _recentProjects = deduplicateRecentProjects(
      _recentProjects,
      entry,
      replaceProjectKey: replaceProjectKey,
    );
    notifyListeners();
    await _persistRecentProjects();
  }

  /// Removes any recent project entry pointing to a deleted auto-save snapshot.
  Future<void> removeRecentProjectsBySnapshotId(String snapshotId) async {
    final before = _recentProjects.length;
    _recentProjects = _recentProjects
        .where((e) => e.autoSaveSnapshotId != snapshotId)
        .toList();
    if (_recentProjects.length == before) return;
    notifyListeners();
    await _persistRecentProjects();
  }

  /// Clears all entries from `File → Open Recent`.
  Future<void> clearRecentProjects() async {
    if (_recentProjects.isEmpty) return;
    _recentProjects = const [];
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(recentProjectsKey);
    } catch (_) {}
  }

  /// Saves a user-defined workspace layout preset locally.
  Future<void> saveWorkspacePreset(WorkspaceLayoutPreset preset) async {
    final next = _workspacePresets.where((p) => p.id != preset.id).toList()
      ..add(preset.copyWith(isBuiltIn: false));
    _workspacePresets = next;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        workspacePresetsKey,
        encodeWorkspacePresetsJson(_workspacePresets),
      );
    } catch (_) {}
  }

  /// Deletes a user-defined workspace layout preset by [id].
  Future<void> deleteWorkspacePreset(String id) async {
    final next = _workspacePresets.where((p) => p.id != id).toList();
    if (next.length == _workspacePresets.length) return;
    _workspacePresets = next;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        workspacePresetsKey,
        encodeWorkspacePresetsJson(_workspacePresets),
      );
    } catch (_) {}
  }

  /// Rebinds [action] to [binding] and persists the custom keymap.
  Future<void> setShortcutBinding(
    StudioShortcutAction action,
    ShortcutBinding binding,
  ) async {
    _shortcuts = _shortcuts.rebind(action, binding);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(customShortcutsKey, _shortcuts.toJsonString());
    } catch (_) {}
  }

  /// Restores all keyboard shortcuts to built-in defaults.
  Future<void> resetShortcuts() async {
    _shortcuts = ShortcutMap.defaults;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(customShortcutsKey);
    } catch (_) {}
  }

  String exportShortcutsProfileJson() => _shortcuts.toJsonString();

  Future<void> importShortcutsProfileJson(String raw) async {
    _shortcuts = ShortcutMap.fromJsonString(raw);
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(customShortcutsKey, _shortcuts.toJsonString());
    } catch (_) {}
  }
}

/// Exposes [AppSettingsController] down the widget tree.
class AppSettingsScope extends InheritedNotifier<AppSettingsController> {
  const AppSettingsScope({
    super.key,
    required AppSettingsController controller,
    required super.child,
  }) : super(notifier: controller);

  static AppSettingsController of(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<AppSettingsScope>();
    assert(scope != null, 'AppSettingsScope not found in widget tree');
    return scope!.notifier!;
  }

  /// Returns localized strings from the nearest [AppSettingsScope], safely
  /// falling back to [AppStrings.es] in isolated widget tests.
  static AppStrings stringsOf(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<AppSettingsScope>();
    return scope?.notifier?.strings ?? AppStrings.es;
  }

  /// Returns the active [MachinePreset] from the nearest [AppSettingsScope],
  /// safely falling back to [MachinePresets.defaultPreset] in isolated tests.
  static MachinePreset machinePresetOf(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<AppSettingsScope>();
    return scope?.notifier?.machinePreset ?? MachinePresets.defaultPreset;
  }
}

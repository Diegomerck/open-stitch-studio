// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/app_strings.dart';
import '../models/machine_preset.dart';
import '../studio/snap_engine.dart';

/// Persists and broadcasts language, appearance, embroidery machine preset, and
/// snapping preferences for the app.
class AppSettingsController extends ChangeNotifier {
  AppSettingsController({
    AppLanguage initialLanguage = AppLanguage.es,
    ThemeMode initialThemeMode = ThemeMode.dark,
    String initialMachinePresetId = MachinePresets.brotherSe600Id,
    double initialCustomHoopWidthMm = 100.0,
    double initialCustomHoopHeightMm = 100.0,
    bool initialSnapToGrid = false,
    bool initialSnapToPoints = false,
    double initialGridSpacingMm = 5.0,
  })  : _language = initialLanguage,
        _themeMode = initialThemeMode,
        _machinePresetId = initialMachinePresetId,
        _customHoopWidthMm = initialCustomHoopWidthMm.clamp(40.0, 360.0),
        _customHoopHeightMm = initialCustomHoopHeightMm.clamp(40.0, 360.0),
        _snapToGrid = initialSnapToGrid,
        _snapToPoints = initialSnapToPoints,
        _gridSpacingMm = normalizeGridSpacingMm(initialGridSpacingMm);

  static const String languageKey = 'oss_language';
  static const String themeModeKey = 'oss_theme_mode';
  static const String machinePresetIdKey = 'oss_machine_preset_id';
  static const String customHoopWidthKey = 'oss_custom_hoop_width_mm';
  static const String customHoopHeightKey = 'oss_custom_hoop_height_mm';
  static const String snapToGridKey = 'oss_snap_to_grid';
  static const String snapToPointsKey = 'oss_snap_to_points';
  static const String gridSpacingMmKey = 'oss_grid_spacing_mm';

  AppLanguage _language;
  ThemeMode _themeMode;
  String _machinePresetId;
  double _customHoopWidthMm;
  double _customHoopHeightMm;
  bool _snapToGrid;
  bool _snapToPoints;
  double _gridSpacingMm;

  AppLanguage get language => _language;
  ThemeMode get themeMode => _themeMode;
  String get machinePresetId => _machinePresetId;
  double get customHoopWidthMm => _customHoopWidthMm;
  double get customHoopHeightMm => _customHoopHeightMm;
  bool get snapToGrid => _snapToGrid;
  bool get snapToPoints => _snapToPoints;
  double get gridSpacingMm => _gridSpacingMm;

  AppStrings get strings => AppStrings.forLanguage(_language);

  MachinePreset get machinePreset => MachinePresets.resolve(
        _machinePresetId,
        customWidthMm: _customHoopWidthMm,
        customHeightMm: _customHoopHeightMm,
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
      final savedSnapGrid = prefs.getBool(snapToGridKey);
      final savedSnapPoints = prefs.getBool(snapToPointsKey);
      final savedGridSpacing = prefs.getDouble(gridSpacingMmKey);

      final nextLang = savedLang == 'en' ? AppLanguage.en : AppLanguage.es;
      final nextTheme =
          savedTheme == 'light' ? ThemeMode.light : ThemeMode.dark;
      final nextPresetId = MachinePresets.resolve(savedPresetId).id;
      final nextCustomW = (savedCustomW ?? 100.0).clamp(40.0, 360.0);
      final nextCustomH = (savedCustomH ?? 100.0).clamp(40.0, 360.0);
      final nextSnapGrid = savedSnapGrid ?? false;
      final nextSnapPoints = savedSnapPoints ?? false;
      final nextGridSpacing = normalizeGridSpacingMm(savedGridSpacing ?? 5.0);

      final changed = nextLang != _language ||
          nextTheme != _themeMode ||
          nextPresetId != _machinePresetId ||
          nextCustomW != _customHoopWidthMm ||
          nextCustomH != _customHoopHeightMm ||
          nextSnapGrid != _snapToGrid ||
          nextSnapPoints != _snapToPoints ||
          nextGridSpacing != _gridSpacingMm;

      _language = nextLang;
      _themeMode = nextTheme;
      _machinePresetId = nextPresetId;
      _customHoopWidthMm = nextCustomW;
      _customHoopHeightMm = nextCustomH;
      _snapToGrid = nextSnapGrid;
      _snapToPoints = nextSnapPoints;
      _gridSpacingMm = nextGridSpacing;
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

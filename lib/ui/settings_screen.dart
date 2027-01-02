import 'dart:convert';

import 'package:file_picker/file_picker.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_strings.dart';
import '../studio/autosave_recovery.dart';
import '../studio/recent_projects.dart';
import '../studio/shortcut_registry.dart';
import 'app_settings.dart';
import 'machine_preset_selector.dart';

/// Settings screen allowing users to switch interface language, appearance
/// mode, embroidery machine preset, and expanded auto-save & recovery options
/// with automatic local persistence.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.onBack,
    this.recoveryStore,
    this.onRestoreAutoSave,
    this.onPickAutoSaveDirectory,
  });

  final VoidCallback onBack;
  final RecoveryStore? recoveryStore;
  final Future<void> Function(AutoSaveHistoryEntry entry)? onRestoreAutoSave;
  final Future<String?> Function()? onPickAutoSaveDirectory;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late RecoveryStore _store;
  List<AutoSaveHistoryEntry> _history = const [];
  String _resolvedFolderPath = '';
  bool _loadingHistory = true;
  bool _initializedStore = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = AppSettingsScope.of(context);
    if (!_initializedStore) {
      _initializedStore = true;
      _store = widget.recoveryStore ?? createDefaultRecoveryStore();
      _store.setCustomDirectoryPath(controller.customAutoSaveDir);
      _reloadHistory();
    }
  }

  Future<void> _reloadHistory() async {
    if (!mounted) return;
    setState(() => _loadingHistory = true);
    final controller = AppSettingsScope.of(context);
    _store.setCustomDirectoryPath(controller.customAutoSaveDir);
    final folder = await _store.resolveStorageDirectoryPath();
    final entries = await _store.listHistory();
    if (!mounted) return;
    setState(() {
      _resolvedFolderPath = folder;
      _history = entries;
      _loadingHistory = false;
    });
  }

  Future<void> _changeFolder(
    AppSettingsController controller,
    AppStrings s,
  ) async {
    String? picked;
    if (widget.onPickAutoSaveDirectory != null) {
      picked = await widget.onPickAutoSaveDirectory!();
    } else {
      final uri = await FilePicker.pickDirectory(
        dialogTitle: s.autoSavePickFolderTitle,
        initialDirectory:
            _resolvedFolderPath.isEmpty ? null : _resolvedFolderPath,
      );
      picked = uri == null ? null : normalizeProjectPath(uri.toString());
    }
    if (picked == null || picked.trim().isEmpty || !mounted) return;
    await controller.setCustomAutoSaveDir(picked);
    _store.setCustomDirectoryPath(picked);
    await _reloadHistory();
  }

  Future<void> _resetFolder(AppSettingsController controller) async {
    await controller.setCustomAutoSaveDir(null);
    _store.setCustomDirectoryPath(null);
    await _reloadHistory();
  }

  Future<void> _deleteSnapshot(
    AppSettingsController controller,
    AutoSaveHistoryEntry entry,
  ) async {
    await _store.deleteHistoryEntry(entry.id);
    await controller.removeRecentProjectsBySnapshotId(entry.id);
    await _reloadHistory();
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppSettingsScope.of(context);
    final s = controller.strings;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final isCustomFolder = controller.customAutoSaveDir != null &&
        controller.customAutoSaveDir!.trim().isNotEmpty;
    final canPickFolder =
        _store.supportsFileSystemFolder || widget.onPickAutoSaveDirectory != null;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.settings_rounded,
                      size: 22,
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.settingsTitle,
                          style: tt.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          s.settingsSubtitle,
                          style: tt.bodyMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    onPressed: widget.onBack,
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    label: Text(s.backToEditor),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // Language card
              _SettingsCard(
                icon: Icons.translate_rounded,
                title: s.languageTitle,
                subtitle: s.languageSubtitle,
                child: SegmentedButton<AppLanguage>(
                  showSelectedIcon: true,
                  segments: [
                    ButtonSegment<AppLanguage>(
                      value: AppLanguage.es,
                      label: Text(s.languageSpanish),
                      icon: const Icon(Icons.language_rounded, size: 18),
                    ),
                    ButtonSegment<AppLanguage>(
                      value: AppLanguage.en,
                      label: Text(s.languageEnglish),
                      icon: const Icon(Icons.language_rounded, size: 18),
                    ),
                  ],
                  selected: {controller.language},
                  onSelectionChanged: (set) {
                    controller.setLanguage(set.first);
                  },
                ),
              ),
              const SizedBox(height: 16),

              // Appearance card
              _SettingsCard(
                icon: Icons.contrast_rounded,
                title: s.appearanceTitle,
                subtitle: s.appearanceSubtitle,
                child: SegmentedButton<ThemeMode>(
                  showSelectedIcon: true,
                  segments: [
                    ButtonSegment<ThemeMode>(
                      value: ThemeMode.dark,
                      label: Text(s.themeDark),
                      icon: const Icon(Icons.dark_mode_rounded, size: 18),
                    ),
                    ButtonSegment<ThemeMode>(
                      value: ThemeMode.light,
                      label: Text(s.themeLight),
                      icon: const Icon(Icons.light_mode_rounded, size: 18),
                    ),
                  ],
                  selected: {controller.themeMode},
                  onSelectionChanged: (set) {
                    controller.setThemeMode(set.first);
                  },
                ),
              ),
              const SizedBox(height: 16),

              // Machine preset card
              _SettingsCard(
                icon: Icons.precision_manufacturing_rounded,
                title: s.machinePresetTitle,
                subtitle: s.machinePresetSubtitle,
                child: const MachinePresetSelector(),
              ),
              const SizedBox(height: 16),

              // Auto-Save & Crash Recovery card
              _SettingsCard(
                icon: Icons.autorenew_rounded,
                title: s.autoSaveTitle,
                subtitle: s.autoSaveSubtitle,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Material(
                      type: MaterialType.transparency,
                      child: SwitchListTile(
                        key: const ValueKey('settings_autosave_switch'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          s.autoSaveEnabledLabel,
                          style: tt.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        value: controller.autoSaveEnabled,
                        onChanged: controller.setAutoSaveEnabled,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      s.autoSaveIntervalLabel,
                      style: tt.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<int>(
                      key: const ValueKey('settings_autosave_interval'),
                      showSelectedIcon: false,
                      segments: [
                        for (final min in supportedAutoSaveIntervalsMin)
                          ButtonSegment<int>(
                            value: min,
                            label: Text(s.autoSaveMinutesOption(min)),
                          ),
                      ],
                      selected: {controller.autoSaveIntervalMin},
                      onSelectionChanged: controller.autoSaveEnabled
                          ? (set) => controller.setAutoSaveIntervalMin(set.first)
                          : null,
                    ),
                    const SizedBox(height: 16),

                    // Max Auto-Saves per Project
                    Text(
                      s.autoSaveMaxPerProjectLabel,
                      style: tt.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<int>(
                      key: const ValueKey('settings_autosave_max_per_project'),
                      showSelectedIcon: false,
                      segments: [
                        for (final count in supportedMaxAutoSavesPerProject)
                          ButtonSegment<int>(
                            value: count,
                            label: Text('$count'),
                          ),
                      ],
                      selected: {controller.maxAutoSavesPerProject},
                      onSelectionChanged: controller.autoSaveEnabled
                          ? (set) async {
                              final next = set.first;
                              await controller.setMaxAutoSavesPerProject(next);
                              await _store.pruneHistory(maxPerProject: next);
                              await _reloadHistory();
                            }
                          : null,
                    ),
                    const SizedBox(height: 16),

                    // Custom Auto-Save Folder Location
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.autoSaveFolderLabel,
                            style: tt.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: isCustomFolder
                                ? cs.primaryContainer
                                : cs.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            isCustomFolder
                                ? s.autoSaveFolderCustomBadge
                                : s.autoSaveFolderDefaultBadge,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: isCustomFolder
                                  ? cs.onPrimaryContainer
                                  : cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Tooltip(
                      message: _resolvedFolderPath.isEmpty
                          ? _store.defaultStorageDirectoryPath()
                          : _resolvedFolderPath,
                      child: Container(
                        key: const ValueKey('settings_autosave_folder_path'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainer,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: cs.outlineVariant),
                        ),
                        child: Text(
                          _resolvedFolderPath.isEmpty
                              ? _store.defaultStorageDirectoryPath()
                              : _resolvedFolderPath,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontFamily: 'monospace',
                            color: cs.onSurface,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          key: const ValueKey('settings_autosave_change_folder'),
                          onPressed: canPickFolder
                              ? () => _changeFolder(controller, s)
                              : null,
                          icon: const Icon(Icons.folder_outlined, size: 16),
                          label: Text(
                            s.autoSaveChangeFolderAction,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        TextButton.icon(
                          key: const ValueKey('settings_autosave_reset_folder'),
                          onPressed: isCustomFolder
                              ? () => _resetFolder(controller)
                              : null,
                          icon: const Icon(Icons.restart_alt_rounded, size: 16),
                          label: Text(
                            s.autoSaveResetFolderAction,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        if (_store.supportsFileSystemFolder)
                          TextButton.icon(
                            key: const ValueKey('settings_autosave_open_folder'),
                            onPressed: _store.openStorageFolder,
                            icon: const Icon(
                              Icons.open_in_new_rounded,
                              size: 16,
                            ),
                            label: Text(
                              s.autoSaveOpenFolderAction,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Auto-Save History List
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.autoSaveHistoryTitle,
                            style: tt.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '${_history.length}',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          tooltip: s.autoSaveRefreshTooltip,
                          onPressed: _reloadHistory,
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 28,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (_loadingHistory)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Center(
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      )
                    else if (_history.isEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainer,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: cs.outlineVariant),
                        ),
                        child: Text(
                          s.autoSaveHistoryEmpty,
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      )
                    else
                      Container(
                        key: const ValueKey('settings_autosave_history_list'),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainer,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: cs.outlineVariant),
                        ),
                        child: Column(
                          children: [
                            for (var i = 0; i < _history.length; i++) ...[
                              if (i > 0)
                                Divider(
                                  height: 1,
                                  color: cs.outlineVariant,
                                ),
                              _AutoSaveHistoryRow(
                                entry: _history[i],
                                strings: s,
                                onRestore: widget.onRestoreAutoSave == null
                                    ? null
                                    : () =>
                                        widget.onRestoreAutoSave!(_history[i]),
                                onDelete: () =>
                                    _deleteSnapshot(controller, _history[i]),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Keyboard Shortcuts Editor card
              _SettingsCard(
                icon: Icons.keyboard_outlined,
                title: s.shortcutsEditorTitle,
                subtitle: s.shortcutsEditorSubtitle,
                child: _ShortcutsEditorCardBody(
                  controller: controller,
                  strings: s,
                ),
              ),
              const SizedBox(height: 20),

              // Persistence footer note
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.save_outlined,
                    size: 16,
                    color: cs.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      s.settingsSavedNote,
                      style: tt.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AutoSaveHistoryRow extends StatelessWidget {
  const _AutoSaveHistoryRow({
    required this.entry,
    required this.strings,
    required this.onRestore,
    required this.onDelete,
  });

  final AutoSaveHistoryEntry entry;
  final AppStrings strings;
  final VoidCallback? onRestore;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final meta =
        '${formatCompactTimestamp(entry.savedAtIso)} · ${formatFileSizeBytes(entry.sizeBytes)}';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            Icons.history_rounded,
            size: 16,
            color: cs.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        entry.title,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurface,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      meta,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Tooltip(
                  message: entry.storagePath,
                  child: Text(
                    entry.storagePath,
                    style: TextStyle(
                      fontSize: 10,
                      fontFamily: 'monospace',
                      color: cs.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            key: ValueKey('autosave_restore_${entry.id}'),
            tooltip: strings.autoSaveRestoreTooltip,
            onPressed: onRestore,
            icon: const Icon(Icons.restore_page_outlined, size: 17),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          ),
          IconButton(
            key: ValueKey('autosave_delete_${entry.id}'),
            tooltip: strings.autoSaveDeleteTooltip,
            onPressed: onDelete,
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 17,
              color: cs.error,
            ),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          ),
        ],
      ),
    );
  }
}

class _ShortcutsEditorCardBody extends StatefulWidget {
  const _ShortcutsEditorCardBody({
    required this.controller,
    required this.strings,
  });

  final AppSettingsController controller;
  final AppStrings strings;

  @override
  State<_ShortcutsEditorCardBody> createState() =>
      _ShortcutsEditorCardBodyState();
}

class _ShortcutsEditorCardBodyState extends State<_ShortcutsEditorCardBody> {
  StudioShortcutAction? _capturingAction;
  final FocusNode _captureFocus = FocusNode();

  @override
  void dispose() {
    _captureFocus.dispose();
    super.dispose();
  }

  Future<void> _exportProfile() async {
    final json = widget.controller.exportShortcutsProfileJson();
    await FilePicker.saveFile(
      dialogTitle: widget.strings.shortcutsExportProfile,
      fileName: 'open_stitch_shortcuts.json',
      bytes: Uint8List.fromList(utf8.encode(json)),
    );
  }

  Future<void> _importProfile() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json'],
      dialogTitle: widget.strings.shortcutsImportProfile,
    );
    if (files.isEmpty) return;
    final bytes = await files.first.readAsBytes();
    await widget.controller.importShortcutsProfileJson(
      utf8.decode(bytes, allowMalformed: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final s = widget.strings;
    final map = widget.controller.shortcuts;

    return Focus(
      focusNode: _captureFocus,
      onKeyEvent: (_, event) {
        if (_capturingAction == null || event is! KeyDownEvent) {
          return KeyEventResult.ignored;
        }
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.controlLeft ||
            key == LogicalKeyboardKey.controlRight ||
            key == LogicalKeyboardKey.shiftLeft ||
            key == LogicalKeyboardKey.shiftRight ||
            key == LogicalKeyboardKey.altLeft ||
            key == LogicalKeyboardKey.altRight ||
            key == LogicalKeyboardKey.metaLeft ||
            key == LogicalKeyboardKey.metaRight) {
          return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.escape) {
          setState(() => _capturingAction = null);
          return KeyEventResult.handled;
        }
        final hw = HardwareKeyboard.instance;
        final binding = ShortcutBinding(
          keyId: key.keyId,
          ctrl: hw.isControlPressed || hw.isMetaPressed,
          shift: hw.isShiftPressed,
          alt: hw.isAltPressed,
        );
        final action = _capturingAction!;
        setState(() => _capturingAction = null);
        widget.controller.setShortcutBinding(action, binding);
        return KeyEventResult.handled;
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('shortcuts_reset_btn'),
                onPressed: widget.controller.resetShortcuts,
                icon: const Icon(Icons.restart_alt_rounded, size: 15),
                label: Text(
                  s.shortcutsResetDefaults,
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _exportProfile,
                icon: const Icon(Icons.upload_file_outlined, size: 15),
                label: Text(
                  s.shortcutsExportProfile,
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _importProfile,
                icon: const Icon(Icons.download_outlined, size: 15),
                label: Text(
                  s.shortcutsImportProfile,
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: StudioShortcutAction.values.length,
              separatorBuilder: (_, _) => Divider(height: 1, color: cs.outlineVariant),
              itemBuilder: (context, idx) {
                final action = StudioShortcutAction.values[idx];
                final binding = map.bindingFor(action);
                final conflicts = map.findConflicts(
                  binding,
                  excludeAction: action,
                );
                final isCapturing = _capturingAction == action;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          ShortcutMap.actionTitle(action, isEs: s.isEs),
                          style: const TextStyle(fontSize: 12),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (conflicts.isNotEmpty)
                        Tooltip(
                          message: s.shortcutsConflictWarning,
                          child: Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Icon(
                              Icons.warning_amber_rounded,
                              size: 16,
                              color: cs.error,
                            ),
                          ),
                        ),
                      OutlinedButton(
                        key: ValueKey('shortcut_btn_${action.name}'),
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          side: BorderSide(
                            color: isCapturing
                                ? cs.primary
                                : (conflicts.isNotEmpty
                                    ? cs.error
                                    : cs.outlineVariant),
                          ),
                        ),
                        onPressed: () {
                          setState(() => _capturingAction = action);
                          _captureFocus.requestFocus();
                        },
                        child: Text(
                          isCapturing
                              ? s.shortcutsPressKeysHint
                              : binding.displayLabel,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: isCapturing ? cs.primary : cs.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: cs.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: tt.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: tt.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}

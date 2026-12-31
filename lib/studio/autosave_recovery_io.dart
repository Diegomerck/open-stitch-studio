import 'dart:convert';
import 'dart:io';

import 'autosave_recovery.dart';

/// Atomic filesystem-backed [RecoveryStore] writing crash-recovery bundles and
/// Auto-Save History `.ostitch` snapshots to the OS local app-data directory
/// (or a user-configured custom folder with automatic fallback).
class FileSystemRecoveryStore implements RecoveryStore {
  FileSystemRecoveryStore({Directory? directory})
      : _overrideDirectory = directory;

  final Directory? _overrideDirectory;
  String? _customDirectoryPath;
  int _seq = 0;

  static const String _fileName = 'recovery_v1.json';
  static const String _historyIndexFileName = 'autosave_history_v1.json';

  @override
  String defaultStorageDirectoryPath() {
    if (_overrideDirectory != null) return _overrideDirectory.path;
    final sep = Platform.pathSeparator;
    if (Platform.isWindows) {
      final base = Platform.environment['LOCALAPPDATA'] ??
          Platform.environment['APPDATA'] ??
          Directory.systemTemp.path;
      return '$base${sep}OpenStitchStudio${sep}recovery';
    }
    if (Platform.isMacOS) {
      final home = Platform.environment['HOME'] ?? Directory.systemTemp.path;
      return '$home${sep}Library${sep}Application Support${sep}OpenStitchStudio${sep}recovery';
    }
    final xdg = Platform.environment['XDG_DATA_HOME'];
    final home = Platform.environment['HOME'] ?? Directory.systemTemp.path;
    final base =
        (xdg != null && xdg.isNotEmpty) ? xdg : '$home$sep.local${sep}share';
    return '$base${sep}open_stitch_studio${sep}recovery';
  }

  @override
  void setCustomDirectoryPath(String? path) {
    final trimmed = path?.trim();
    _customDirectoryPath = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  Future<Directory> _resolveWritableDirectory() async {
    if (_overrideDirectory != null) {
      if (!await _overrideDirectory.exists()) {
        await _overrideDirectory.create(recursive: true);
      }
      return _overrideDirectory;
    }

    final custom = _customDirectoryPath;
    if (custom != null && custom.isNotEmpty) {
      try {
        final dir = Directory(custom);
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        if (await dir.exists()) {
          return dir;
        }
      } catch (_) {
        // Invalid or unwritable custom folder: fall back cleanly to default.
      }
    }

    final fallback = Directory(defaultStorageDirectoryPath());
    if (!await fallback.exists()) {
      await fallback.create(recursive: true);
    }
    return fallback;
  }

  @override
  Future<String> resolveStorageDirectoryPath() async {
    final dir = await _resolveWritableDirectory();
    return dir.path;
  }

  File _bundleFile(Directory dir) =>
      File('${dir.path}${Platform.pathSeparator}$_fileName');

  File _historyIndexFile(Directory dir) =>
      File('${dir.path}${Platform.pathSeparator}$_historyIndexFileName');

  Future<void> _writeAtomicUtf8(File target, String content) async {
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsBytes(utf8.encode(content), flush: true);
    if (await target.exists()) {
      await target.delete();
    }
    await tmp.rename(target.path);
  }

  @override
  Future<void> save(RecoveryBundle bundle) async {
    try {
      final dir = await _resolveWritableDirectory();
      await _writeAtomicUtf8(_bundleFile(dir), bundle.toJsonString());
    } catch (_) {
      // Best-effort silent background persistence.
    }
  }

  @override
  Future<RecoveryBundle?> load() async {
    try {
      final dir = await _resolveWritableDirectory();
      final file = _bundleFile(dir);
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      if (raw.isEmpty) return null;
      final bundle = RecoveryBundle.fromJsonString(raw);
      return bundle.tabs.isEmpty ? null : bundle;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> clear() async {
    try {
      final dir = await _resolveWritableDirectory();
      final file = _bundleFile(dir);
      if (await file.exists()) {
        await file.delete();
      }
      final tmp = File('${file.path}.tmp');
      if (await tmp.exists()) {
        await tmp.delete();
      }
    } catch (_) {}
  }

  Future<List<AutoSaveHistoryEntry>> _readIndex(Directory dir) async {
    try {
      final file = _historyIndexFile(dir);
      if (!await file.exists()) return <AutoSaveHistoryEntry>[];
      final raw = await file.readAsString();
      if (raw.isEmpty) return <AutoSaveHistoryEntry>[];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <AutoSaveHistoryEntry>[];
      final entries = <AutoSaveHistoryEntry>[];
      for (final item in decoded) {
        if (item is Map<String, dynamic>) {
          try {
            entries.add(AutoSaveHistoryEntry.fromJson(item));
          } catch (_) {}
        }
      }
      return entries;
    } catch (_) {
      return <AutoSaveHistoryEntry>[];
    }
  }

  Future<void> _writeIndex(
    Directory dir,
    List<AutoSaveHistoryEntry> entries,
  ) async {
    final jsonText = jsonEncode(
      entries.map((e) => e.toJson()).toList(growable: false),
    );
    await _writeAtomicUtf8(_historyIndexFile(dir), jsonText);
  }

  String _sanitizeTitleForFile(String title) {
    final cleaned = title
        .replaceAll(RegExp(r'\.ostitch$', caseSensitive: false), '')
        .replaceAll(RegExp(r'[^A-Za-z0-9_\-]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    if (cleaned.isEmpty) return 'untitled';
    return cleaned.length > 36 ? cleaned.substring(0, 36) : cleaned;
  }

  String _compactIsoForFile(String iso) {
    final digits = iso.replaceAll(RegExp(r'[^0-9]'), '');
    return digits.length >= 14 ? digits.substring(0, 14) : digits;
  }

  @override
  Future<List<AutoSaveHistoryEntry>> saveHistorySnapshots(
    List<RecoveryTabSnapshot> tabs, {
    required String savedAtIso,
    required int maxPerProject,
  }) async {
    if (tabs.isEmpty) return const [];
    final created = <AutoSaveHistoryEntry>[];
    try {
      final dir = await _resolveWritableDirectory();
      final existing = await _readIndex(dir);
      final compactTs = _compactIsoForFile(savedAtIso);
      final sep = Platform.pathSeparator;

      for (final snap in tabs) {
        final seq = ++_seq;
        final id =
            '${compactTs}_${DateTime.now().microsecondsSinceEpoch}_${seq.toString().padLeft(3, '0')}';
        final safeTitle = _sanitizeTitleForFile(snap.title);
        final fileName = '${safeTitle}_$id.ostitch';
        final target = File('${dir.path}$sep$fileName');
        final bytes = utf8.encode(snap.projectJson);
        await target.writeAsBytes(bytes, flush: true);

        final entry = AutoSaveHistoryEntry(
          id: id,
          projectKey: resolveSnapshotProjectKey(snap),
          title: snap.title,
          fileName: snap.fileName,
          projectFilePath: snap.projectFilePath,
          savedAtIso: savedAtIso,
          sizeBytes: bytes.length,
          storagePath: target.path,
        );
        existing.add(entry);
        created.add(entry);
      }

      final pruned =
          pruneHistoryEntries(existing, maxPerProject: maxPerProject);
      for (final rem in pruned.removed) {
        try {
          final f = File(rem.storagePath);
          if (await f.exists()) {
            await f.delete();
          }
        } catch (_) {}
      }
      await _writeIndex(dir, pruned.kept);
    } catch (_) {
      // Best-effort silent background persistence.
    }
    return created;
  }

  @override
  Future<List<AutoSaveHistoryEntry>> listHistory() async {
    try {
      final dir = await _resolveWritableDirectory();
      final existing = await _readIndex(dir);
      final alive = <AutoSaveHistoryEntry>[];
      var droppedAny = false;
      for (final entry in existing) {
        if (entry.storagePath.isNotEmpty &&
            await File(entry.storagePath).exists()) {
          alive.add(entry);
        } else {
          droppedAny = true;
        }
      }
      if (droppedAny) {
        await _writeIndex(dir, alive);
      }
      final pruned = pruneHistoryEntries(alive, maxPerProject: 10000);
      return pruned.kept;
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<String?> loadHistoryProjectJson(String id) async {
    try {
      final dir = await _resolveWritableDirectory();
      final entries = await _readIndex(dir);
      for (final entry in entries) {
        if (entry.id == id) {
          final file = File(entry.storagePath);
          if (!await file.exists()) return null;
          return await file.readAsString();
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> deleteHistoryEntry(String id) async {
    try {
      final dir = await _resolveWritableDirectory();
      final entries = await _readIndex(dir);
      final next = <AutoSaveHistoryEntry>[];
      for (final entry in entries) {
        if (entry.id == id) {
          try {
            final f = File(entry.storagePath);
            if (await f.exists()) {
              await f.delete();
            }
          } catch (_) {}
        } else {
          next.add(entry);
        }
      }
      await _writeIndex(dir, next);
    } catch (_) {}
  }

  @override
  Future<void> pruneHistory({required int maxPerProject}) async {
    try {
      final dir = await _resolveWritableDirectory();
      final entries = await _readIndex(dir);
      final pruned = pruneHistoryEntries(entries, maxPerProject: maxPerProject);
      for (final rem in pruned.removed) {
        try {
          final f = File(rem.storagePath);
          if (await f.exists()) {
            await f.delete();
          }
        } catch (_) {}
      }
      await _writeIndex(dir, pruned.kept);
    } catch (_) {}
  }

  @override
  bool get supportsFileSystemFolder => true;

  @override
  Future<bool> openStorageFolder() async {
    try {
      final dir = await _resolveWritableDirectory();
      if (Platform.environment.containsKey('FLUTTER_TEST')) {
        return true;
      }
      if (Platform.isWindows) {
        await Process.start('explorer.exe', [dir.path]);
        return true;
      }
      if (Platform.isMacOS) {
        await Process.start('open', [dir.path]);
        return true;
      }
      await Process.start('xdg-open', [dir.path]);
      return true;
    } catch (_) {
      return false;
    }
  }
}

RecoveryStore createPlatformRecoveryStoreImpl() {
  // Never touch real user app-data directories while running Flutter tests.
  if (Platform.environment.containsKey('FLUTTER_TEST')) {
    return SharedPreferencesRecoveryStore();
  }
  return FileSystemRecoveryStore();
}

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'autosave_recovery_stub.dart'
    if (dart.library.io) 'autosave_recovery_io.dart' as platform_store;

/// Current recovery snapshot bundle schema version.
const int recoveryBundleVersion = 1;

/// Persisted snapshot of one dirty open tab for crash recovery.
class RecoveryTabSnapshot {
  const RecoveryTabSnapshot({
    this.projectKey,
    required this.title,
    this.fileName,
    this.projectFilePath,
    required this.projectJson,
  });

  final String? projectKey;
  final String title;
  final String? fileName;
  final String? projectFilePath;
  final String projectJson;

  Map<String, dynamic> toJson() => <String, dynamic>{
        if (projectKey != null) 'projectKey': projectKey,
        'title': title,
        if (fileName != null) 'fileName': fileName,
        if (projectFilePath != null) 'projectFilePath': projectFilePath,
        'projectJson': projectJson,
      };

  factory RecoveryTabSnapshot.fromJson(Map<String, dynamic> json) {
    final projectJson = json['projectJson'];
    if (projectJson is! String || projectJson.isEmpty) {
      throw const FormatException('Recovery snapshot missing projectJson');
    }
    return RecoveryTabSnapshot(
      projectKey:
          json['projectKey'] is String ? json['projectKey'] as String : null,
      title: json['title'] is String ? json['title'] as String : 'Recovered',
      fileName: json['fileName'] is String ? json['fileName'] as String : null,
      projectFilePath: json['projectFilePath'] is String
          ? json['projectFilePath'] as String
          : null,
      projectJson: projectJson,
    );
  }
}

/// Collection of dirty tab recovery snapshots captured in the background.
class RecoveryBundle {
  const RecoveryBundle({
    this.version = recoveryBundleVersion,
    required this.savedAtIso,
    required this.tabs,
  });

  final int version;
  final String savedAtIso;
  final List<RecoveryTabSnapshot> tabs;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'version': version,
        'savedAtIso': savedAtIso,
        'tabs': tabs.map((t) => t.toJson()).toList(growable: false),
      };

  String toJsonString() => jsonEncode(toJson());

  factory RecoveryBundle.fromJsonString(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Recovery bundle root must be an object');
    }
    final version = decoded['version'];
    if (version is! int || version != recoveryBundleVersion) {
      throw FormatException('Unsupported recovery bundle version: $version');
    }
    final rawTabs = decoded['tabs'];
    if (rawTabs is! List) {
      throw const FormatException('Recovery bundle missing tabs array');
    }
    final tabs = rawTabs
        .map((e) {
          if (e is! Map<String, dynamic>) {
            throw const FormatException('Invalid recovery tab entry');
          }
          return RecoveryTabSnapshot.fromJson(e);
        })
        .toList(growable: false);
    return RecoveryBundle(
      version: version,
      savedAtIso: decoded['savedAtIso'] is String
          ? decoded['savedAtIso'] as String
          : '',
      tabs: tabs,
    );
  }
}

/// Metadata record for one stored Auto-Save History snapshot.
class AutoSaveHistoryEntry {
  const AutoSaveHistoryEntry({
    required this.id,
    required this.projectKey,
    required this.title,
    this.fileName,
    this.projectFilePath,
    required this.savedAtIso,
    required this.sizeBytes,
    required this.storagePath,
  });

  final String id;
  final String projectKey;
  final String title;
  final String? fileName;
  final String? projectFilePath;
  final String savedAtIso;
  final int sizeBytes;
  final String storagePath;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'projectKey': projectKey,
        'title': title,
        if (fileName != null) 'fileName': fileName,
        if (projectFilePath != null) 'projectFilePath': projectFilePath,
        'savedAtIso': savedAtIso,
        'sizeBytes': sizeBytes,
        'storagePath': storagePath,
      };

  factory AutoSaveHistoryEntry.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final projectKey = json['projectKey'];
    if (id is! String || id.isEmpty) {
      throw const FormatException('AutoSaveHistoryEntry missing id');
    }
    if (projectKey is! String || projectKey.isEmpty) {
      throw const FormatException('AutoSaveHistoryEntry missing projectKey');
    }
    return AutoSaveHistoryEntry(
      id: id,
      projectKey: projectKey,
      title: json['title'] is String ? json['title'] as String : 'Untitled',
      fileName: json['fileName'] is String ? json['fileName'] as String : null,
      projectFilePath: json['projectFilePath'] is String
          ? json['projectFilePath'] as String
          : null,
      savedAtIso:
          json['savedAtIso'] is String ? json['savedAtIso'] as String : '',
      sizeBytes: json['sizeBytes'] is int
          ? json['sizeBytes'] as int
          : (json['sizeBytes'] is num
              ? (json['sizeBytes'] as num).round()
              : 0),
      storagePath:
          json['storagePath'] is String ? json['storagePath'] as String : '',
    );
  }
}

/// Groups [entries] by `projectKey`, keeps the newest [maxPerProject] per
/// project, and returns both `kept` (sorted newest-first globally) and
/// `removed` lists.
({List<AutoSaveHistoryEntry> kept, List<AutoSaveHistoryEntry> removed})
    pruneHistoryEntries(
  List<AutoSaveHistoryEntry> entries, {
  required int maxPerProject,
}) {
  final limit = maxPerProject < 1 ? 1 : maxPerProject;
  final indexed = <(int idx, AutoSaveHistoryEntry entry)>[
    for (var i = 0; i < entries.length; i++) (i, entries[i]),
  ];

  int compareNewestFirst(
    (int idx, AutoSaveHistoryEntry entry) a,
    (int idx, AutoSaveHistoryEntry entry) b,
  ) {
    final cmp = b.$2.savedAtIso.compareTo(a.$2.savedAtIso);
    if (cmp != 0) return cmp;
    final idCmp = b.$2.id.compareTo(a.$2.id);
    if (idCmp != 0) return idCmp;
    return b.$1.compareTo(a.$1);
  }

  final byProject = <String, List<(int idx, AutoSaveHistoryEntry entry)>>{};
  for (final pair in indexed) {
    byProject.putIfAbsent(pair.$2.projectKey, () => []).add(pair);
  }

  final kept = <(int idx, AutoSaveHistoryEntry entry)>[];
  final removed = <AutoSaveHistoryEntry>[];
  for (final group in byProject.values) {
    group.sort(compareNewestFirst);
    for (var i = 0; i < group.length; i++) {
      if (i < limit) {
        kept.add(group[i]);
      } else {
        removed.add(group[i].$2);
      }
    }
  }
  kept.sort(compareNewestFirst);
  return (
    kept: kept.map((p) => p.$2).toList(growable: false),
    removed: removed,
  );
}

/// Derives a stable fallback project key for a [RecoveryTabSnapshot] when
/// `projectKey` was not explicitly supplied.
String resolveSnapshotProjectKey(RecoveryTabSnapshot snap) {
  if (snap.projectKey != null && snap.projectKey!.trim().isNotEmpty) {
    return snap.projectKey!.trim();
  }
  if (snap.projectFilePath != null && snap.projectFilePath!.trim().isNotEmpty) {
    return 'path:${snap.projectFilePath!.trim().replaceAll('\\', '/').toLowerCase()}';
  }
  return 'title:${snap.title.trim().toLowerCase()}';
}

/// Abstraction for persisting and restoring background auto-save snapshots and
/// auto-save history records.
abstract class RecoveryStore {
  Future<void> save(RecoveryBundle bundle);
  Future<RecoveryBundle?> load();
  Future<void> clear();

  Future<List<AutoSaveHistoryEntry>> saveHistorySnapshots(
    List<RecoveryTabSnapshot> tabs, {
    required String savedAtIso,
    required int maxPerProject,
  });
  Future<List<AutoSaveHistoryEntry>> listHistory();
  Future<String?> loadHistoryProjectJson(String id);
  Future<void> deleteHistoryEntry(String id);
  Future<void> pruneHistory({required int maxPerProject});

  void setCustomDirectoryPath(String? path);
  Future<String> resolveStorageDirectoryPath();
  String defaultStorageDirectoryPath();
  bool get supportsFileSystemFolder;
  Future<bool> openStorageFolder();
}

/// In-memory [RecoveryStore] implementation useful in unit and widget tests.
class InMemoryRecoveryStore implements RecoveryStore {
  InMemoryRecoveryStore({
    this.supportsFileSystemFolder = false,
    this._defaultDir = '/memory/autosaves',
    this.onOpenFolder,
  });

  @override
  final bool supportsFileSystemFolder;
  final String _defaultDir;
  final Future<bool> Function()? onOpenFolder;

  RecoveryBundle? _bundle;
  final List<AutoSaveHistoryEntry> _history = [];
  final Map<String, String> _historyJson = {};
  String? _customDir;
  int _seq = 0;

  int saveCalls = 0;
  int clearCalls = 0;
  int openFolderCalls = 0;

  @override
  Future<void> save(RecoveryBundle bundle) async {
    saveCalls++;
    _bundle = bundle;
  }

  @override
  Future<RecoveryBundle?> load() async => _bundle;

  @override
  Future<void> clear() async {
    clearCalls++;
    _bundle = null;
  }

  @override
  Future<List<AutoSaveHistoryEntry>> saveHistorySnapshots(
    List<RecoveryTabSnapshot> tabs, {
    required String savedAtIso,
    required int maxPerProject,
  }) async {
    final created = <AutoSaveHistoryEntry>[];
    final dir = await resolveStorageDirectoryPath();
    for (final snap in tabs) {
      final seq = ++_seq;
      final id = 'snap_${seq.toString().padLeft(6, '0')}';
      final safeName = snap.title
          .replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_')
          .toLowerCase();
      final path = '$dir/${safeName}_$id.ostitch';
      final entry = AutoSaveHistoryEntry(
        id: id,
        projectKey: resolveSnapshotProjectKey(snap),
        title: snap.title,
        fileName: snap.fileName,
        projectFilePath: snap.projectFilePath,
        savedAtIso: savedAtIso,
        sizeBytes: utf8.encode(snap.projectJson).length,
        storagePath: path,
      );
      _history.add(entry);
      _historyJson[id] = snap.projectJson;
      created.add(entry);
    }
    final pruned = pruneHistoryEntries(_history, maxPerProject: maxPerProject);
    for (final rem in pruned.removed) {
      _historyJson.remove(rem.id);
    }
    _history
      ..clear()
      ..addAll(pruned.kept);
    return created;
  }

  @override
  Future<List<AutoSaveHistoryEntry>> listHistory() async {
    final pruned = pruneHistoryEntries(_history, maxPerProject: 10000);
    return List.unmodifiable(pruned.kept);
  }

  @override
  Future<String?> loadHistoryProjectJson(String id) async => _historyJson[id];

  @override
  Future<void> deleteHistoryEntry(String id) async {
    _history.removeWhere((e) => e.id == id);
    _historyJson.remove(id);
  }

  @override
  Future<void> pruneHistory({required int maxPerProject}) async {
    final pruned = pruneHistoryEntries(_history, maxPerProject: maxPerProject);
    for (final rem in pruned.removed) {
      _historyJson.remove(rem.id);
    }
    _history
      ..clear()
      ..addAll(pruned.kept);
  }

  @override
  void setCustomDirectoryPath(String? path) {
    final trimmed = path?.trim();
    _customDir = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  @override
  Future<String> resolveStorageDirectoryPath() async =>
      _customDir ?? _defaultDir;

  @override
  String defaultStorageDirectoryPath() => _defaultDir;

  @override
  Future<bool> openStorageFolder() async {
    openFolderCalls++;
    if (onOpenFolder != null) return onOpenFolder!();
    return supportsFileSystemFolder;
  }
}

/// `SharedPreferences`-backed [RecoveryStore] used on Web and inside
/// `FLUTTER_TEST` so tests never touch real user app-data directories.
class SharedPreferencesRecoveryStore implements RecoveryStore {
  static const String storageKey = 'oss_recovery_bundle_v1';
  static const String historyStorageKey = 'oss_autosave_history_v1';

  int _seq = 0;

  @override
  Future<void> save(RecoveryBundle bundle) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(storageKey, bundle.toJsonString());
    } catch (_) {
      // Best-effort silent background persistence.
    }
  }

  @override
  Future<RecoveryBundle?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) return null;
      final bundle = RecoveryBundle.fromJsonString(raw);
      return bundle.tabs.isEmpty ? null : bundle;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(storageKey);
    } catch (_) {}
  }

  Future<(List<AutoSaveHistoryEntry>, Map<String, String>)>
      _readHistoryRaw() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(historyStorageKey);
      if (raw == null || raw.isEmpty) {
        return (<AutoSaveHistoryEntry>[], <String, String>{});
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return (<AutoSaveHistoryEntry>[], <String, String>{});
      }
      final entries = <AutoSaveHistoryEntry>[];
      final rawEntries = decoded['entries'];
      if (rawEntries is List) {
        for (final item in rawEntries) {
          if (item is Map<String, dynamic>) {
            try {
              entries.add(AutoSaveHistoryEntry.fromJson(item));
            } catch (_) {}
          }
        }
      }
      final blobs = <String, String>{};
      final rawBlobs = decoded['blobs'];
      if (rawBlobs is Map) {
        rawBlobs.forEach((k, v) {
          if (k is String && v is String) {
            blobs[k] = v;
          }
        });
      }
      return (entries, blobs);
    } catch (_) {
      return (<AutoSaveHistoryEntry>[], <String, String>{});
    }
  }

  Future<void> _writeHistoryRaw(
    List<AutoSaveHistoryEntry> entries,
    Map<String, String> blobs,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        historyStorageKey,
        jsonEncode(<String, dynamic>{
          'entries': entries.map((e) => e.toJson()).toList(growable: false),
          'blobs': blobs,
        }),
      );
    } catch (_) {}
  }

  @override
  Future<List<AutoSaveHistoryEntry>> saveHistorySnapshots(
    List<RecoveryTabSnapshot> tabs, {
    required String savedAtIso,
    required int maxPerProject,
  }) async {
    final (entries, blobs) = await _readHistoryRaw();
    final created = <AutoSaveHistoryEntry>[];
    for (final snap in tabs) {
      final id =
          'sp_${DateTime.now().microsecondsSinceEpoch}_${(++_seq).toString().padLeft(4, '0')}';
      final entry = AutoSaveHistoryEntry(
        id: id,
        projectKey: resolveSnapshotProjectKey(snap),
        title: snap.title,
        fileName: snap.fileName,
        projectFilePath: snap.projectFilePath,
        savedAtIso: savedAtIso,
        sizeBytes: utf8.encode(snap.projectJson).length,
        storagePath: 'browser://autosaves/$id.ostitch',
      );
      entries.add(entry);
      blobs[id] = snap.projectJson;
      created.add(entry);
    }
    final pruned = pruneHistoryEntries(entries, maxPerProject: maxPerProject);
    for (final rem in pruned.removed) {
      blobs.remove(rem.id);
    }
    await _writeHistoryRaw(pruned.kept, blobs);
    return created;
  }

  @override
  Future<List<AutoSaveHistoryEntry>> listHistory() async {
    final (entries, _) = await _readHistoryRaw();
    final pruned = pruneHistoryEntries(entries, maxPerProject: 10000);
    return pruned.kept;
  }

  @override
  Future<String?> loadHistoryProjectJson(String id) async {
    final (_, blobs) = await _readHistoryRaw();
    return blobs[id];
  }

  @override
  Future<void> deleteHistoryEntry(String id) async {
    final (entries, blobs) = await _readHistoryRaw();
    entries.removeWhere((e) => e.id == id);
    blobs.remove(id);
    await _writeHistoryRaw(entries, blobs);
  }

  @override
  Future<void> pruneHistory({required int maxPerProject}) async {
    final (entries, blobs) = await _readHistoryRaw();
    final pruned = pruneHistoryEntries(entries, maxPerProject: maxPerProject);
    for (final rem in pruned.removed) {
      blobs.remove(rem.id);
    }
    await _writeHistoryRaw(pruned.kept, blobs);
  }

  @override
  void setCustomDirectoryPath(String? path) {}

  @override
  Future<String> resolveStorageDirectoryPath() async => 'Browser Local Storage';

  @override
  String defaultStorageDirectoryPath() => 'Browser Local Storage';

  @override
  bool get supportsFileSystemFolder => false;

  @override
  Future<bool> openStorageFolder() async => false;
}

/// Returns the platform-default [RecoveryStore].
///
/// Desktop uses atomic local app-data files via `autosave_recovery_io.dart`;
/// Web and `FLUTTER_TEST` use [SharedPreferencesRecoveryStore].
RecoveryStore createDefaultRecoveryStore() =>
    platform_store.createPlatformRecoveryStoreImpl();

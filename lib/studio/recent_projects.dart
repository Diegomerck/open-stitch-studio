import 'dart:convert';

/// Normalizes a raw filesystem path or `file://` URI string into a clean
/// platform path string (pure Dart, no `dart:io` dependency).
String normalizeProjectPath(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return trimmed;
  if (trimmed.toLowerCase().startsWith('file://')) {
    try {
      final uri = Uri.tryParse(trimmed);
      if (uri != null) {
        return uri.toFilePath();
      }
    } catch (_) {
      return trimmed;
    }
  }
  return trimmed;
}

/// Computes a canonical case-insensitive, slash-normalized deduplication key
/// for a filesystem project path.
String canonicalProjectPathKey(String raw) {
  var p = normalizeProjectPath(raw).replaceAll('\\', '/');
  while (p.length > 1 && p.endsWith('/')) {
    p = p.substring(0, p.length - 1);
  }
  return 'path:${p.toLowerCase()}';
}

/// Represents a single entry in the persisted `File → Open Recent` menu.
class RecentProjectEntry {
  const RecentProjectEntry({
    required this.projectKey,
    required this.title,
    this.fileName,
    this.filePath,
    this.autoSaveSnapshotId,
    this.autoSaveFilePath,
    required this.updatedAtIso,
    required this.isAutoSave,
  });

  final String projectKey;
  final String title;
  final String? fileName;
  final String? filePath;
  final String? autoSaveSnapshotId;
  final String? autoSaveFilePath;
  final String updatedAtIso;
  final bool isAutoSave;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'projectKey': projectKey,
        'title': title,
        if (fileName != null) 'fileName': fileName,
        if (filePath != null) 'filePath': filePath,
        if (autoSaveSnapshotId != null)
          'autoSaveSnapshotId': autoSaveSnapshotId,
        if (autoSaveFilePath != null) 'autoSaveFilePath': autoSaveFilePath,
        'updatedAtIso': updatedAtIso,
        'isAutoSave': isAutoSave,
      };

  factory RecentProjectEntry.fromJson(Map<String, dynamic> json) {
    final projectKey = json['projectKey'];
    final title = json['title'];
    if (projectKey is! String || projectKey.isEmpty) {
      throw const FormatException('RecentProjectEntry missing projectKey');
    }
    if (title is! String || title.isEmpty) {
      throw const FormatException('RecentProjectEntry missing title');
    }
    return RecentProjectEntry(
      projectKey: projectKey,
      title: title,
      fileName: json['fileName'] is String ? json['fileName'] as String : null,
      filePath: json['filePath'] is String ? json['filePath'] as String : null,
      autoSaveSnapshotId: json['autoSaveSnapshotId'] is String
          ? json['autoSaveSnapshotId'] as String
          : null,
      autoSaveFilePath: json['autoSaveFilePath'] is String
          ? json['autoSaveFilePath'] as String
          : null,
      updatedAtIso: json['updatedAtIso'] is String
          ? json['updatedAtIso'] as String
          : '',
      isAutoSave: json['isAutoSave'] is bool ? json['isAutoSave'] as bool : false,
    );
  }
}

/// Inserts [incoming] at the front of [existing] while strictly enforcing at
/// most 1 entry per project (matching `projectKey`, optional
/// [replaceProjectKey], or canonicalized `filePath`).
List<RecentProjectEntry> deduplicateRecentProjects(
  List<RecentProjectEntry> existing,
  RecentProjectEntry incoming, {
  String? replaceProjectKey,
  int maxEntries = 15,
}) {
  final incomingPathKey =
      (incoming.filePath != null && incoming.filePath!.trim().isNotEmpty)
          ? canonicalProjectPathKey(incoming.filePath!)
          : null;

  final result = <RecentProjectEntry>[incoming];
  for (final e in existing) {
    if (e.projectKey == incoming.projectKey) continue;
    if (replaceProjectKey != null && e.projectKey == replaceProjectKey) continue;
    if (incomingPathKey != null &&
        e.filePath != null &&
        e.filePath!.trim().isNotEmpty &&
        canonicalProjectPathKey(e.filePath!) == incomingPathKey) {
      continue;
    }
    result.add(e);
    if (result.length >= maxEntries) break;
  }
  if (result.length > maxEntries) {
    return result.sublist(0, maxEntries);
  }
  return result;
}

/// Encodes a list of [RecentProjectEntry] records to JSON.
String encodeRecentProjectsJson(List<RecentProjectEntry> entries) =>
    jsonEncode(entries.map((e) => e.toJson()).toList(growable: false));

/// Decodes a JSON array of [RecentProjectEntry] records, skipping malformed
/// items gracefully.
List<RecentProjectEntry> decodeRecentProjectsJson(String raw) {
  final decoded = jsonDecode(raw);
  if (decoded is! List) return const [];
  final out = <RecentProjectEntry>[];
  for (final item in decoded) {
    if (item is Map<String, dynamic>) {
      try {
        out.add(RecentProjectEntry.fromJson(item));
      } catch (_) {}
    }
  }
  return out;
}

/// Formats an ISO-8601 timestamp into a compact local `YYYY-MM-DD HH:mm` string.
String formatCompactTimestamp(String iso) {
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return iso;
  final l = parsed.toLocal();
  String p2(int n) => n.toString().padLeft(2, '0');
  return '${l.year}-${p2(l.month)}-${p2(l.day)} ${p2(l.hour)}:${p2(l.minute)}';
}

/// Formats a byte count concisely as `B`, `KB`, or `MB`.
String formatFileSizeBytes(int bytes) {
  final safe = bytes < 0 ? 0 : bytes;
  if (safe < 1024) return '$safe B';
  if (safe < 1024 * 1024) {
    return '${(safe / 1024).toStringAsFixed(1)} KB';
  }
  return '${(safe / (1024 * 1024)).toStringAsFixed(1)} MB';
}

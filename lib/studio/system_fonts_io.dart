import 'dart:io';
import 'dart:typed_data';

import 'system_fonts.dart';

Future<List<SystemFontEntry>> discoverSystemFonts() async {
  final dirs = <String>[
    if (Platform.isWindows) r'C:\Windows\Fonts',
    if (Platform.isMacOS) '/System/Library/Fonts',
    if (Platform.isMacOS) '/Library/Fonts',
    if (Platform.isLinux) '/usr/share/fonts',
    if (Platform.isLinux) '/usr/local/share/fonts',
  ];

  final seen = <String>{};
  final entries = <SystemFontEntry>[];
  for (final dirPath in dirs) {
    final dir = Directory(dirPath);
    if (!await dir.exists()) continue;
    try {
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        final lower = entity.path.toLowerCase();
        if (!lower.endsWith('.ttf') && !lower.endsWith('.otf')) continue;
        final fileName = entity.uri.pathSegments.last;
        final dot = fileName.lastIndexOf('.');
        final baseName = dot > 0 ? fileName.substring(0, dot) : fileName;
        if (seen.add(baseName.toLowerCase())) {
          entries.add(SystemFontEntry(name: baseName, path: entity.path));
        }
        if (entries.length >= 200) break;
      }
    } catch (_) {
      // Skip unreadable directories gracefully.
    }
    if (entries.length >= 200) break;
  }
  entries.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return entries;
}

Future<Uint8List?> readSystemFontBytes(String path) async {
  try {
    final file = File(path);
    if (!await file.exists()) return null;
    return await file.readAsBytes();
  } catch (_) {
    return null;
  }
}

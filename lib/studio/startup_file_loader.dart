import 'startup_file_loader_stub.dart'
    if (dart.library.io) 'startup_file_loader_io.dart' as loader;

/// Thrown when a CLI-provided `.ostitch` path does not exist on disk.
class StartupFileNotFoundException implements Exception {
  const StartupFileNotFoundException(this.path);

  final String path;

  @override
  String toString() => 'File not found: $path';
}

/// Extracts the first valid `.ostitch` project file path from CLI arguments
/// (such as Windows Explorer `"%1"` file-association launches).
///
/// Handles surrounding single or double quotes, internal spaces, Unicode
/// characters, and case-insensitive `.ostitch` extensions. Safely ignores CLI
/// flags and non-`.ostitch` arguments.
String? extractStartupProjectPath(List<String> args) {
  for (final rawArg in args) {
    var candidate = rawArg.trim();
    if (candidate.isEmpty) continue;

    while (candidate.length >= 2) {
      final first = candidate[0];
      final last = candidate[candidate.length - 1];
      if ((first == '"' && last == '"') || (first == "'" && last == "'")) {
        candidate = candidate.substring(1, candidate.length - 1).trim();
      } else {
        break;
      }
    }

    if (candidate.isEmpty) continue;
    final lower = candidate.toLowerCase();
    if (!lower.endsWith('.ostitch')) continue;
    if (candidate.startsWith('-') &&
        !candidate.contains('\\') &&
        !candidate.contains('/')) {
      continue;
    }
    return candidate;
  }
  return null;
}

/// Extracts the file basename across both Windows (`\`) and POSIX (`/`) paths.
String startupFileBasename(String path) {
  final normalized = path.replaceAll('\\', '/');
  final idx = normalized.lastIndexOf('/');
  if (idx < 0 || idx == normalized.length - 1) return normalized;
  return normalized.substring(idx + 1);
}

/// Reads UTF-8 text from a local `.ostitch` project file path.
Future<String> readStartupProjectFileText(String path) =>
    loader.readStartupProjectFileTextImpl(path);

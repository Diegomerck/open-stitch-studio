import 'dart:convert';
import 'dart:io';

import 'startup_file_loader.dart';

/// Desktop/VM implementation reading UTF-8 text (stripping any UTF-8 BOM) from
/// a `.ostitch` project path.
Future<String> readStartupProjectFileTextImpl(String path) async {
  final file = File(path);
  if (!await file.exists()) {
    throw StartupFileNotFoundException(path);
  }
  final bytes = await file.readAsBytes();
  var text = utf8.decode(bytes);
  if (text.startsWith('\uFEFF')) {
    text = text.substring(1);
  }
  return text;
}

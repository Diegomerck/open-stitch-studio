import 'dart:convert';
import 'dart:typed_data';

import '../exporters/thread_charts.dart';

/// Named document swatch supporting Global Linked Swatches (editing a global
/// swatch propagates live to every linked object and appearance stack entry)
/// plus `.GPL` (GIMP Palette) and `.ASE` (Adobe Swatch Exchange) import/export.
///
/// Pure Dart (zero `package:flutter`, `dart:ui`, or `dart:io` imports).
class DocumentSwatch {
  const DocumentSwatch({
    required this.id,
    required this.name,
    required this.r,
    required this.g,
    required this.b,
    this.isGlobal = true,
    this.brotherIndex,
  });

  final String id;
  final String name;
  final int r;
  final int g;
  final int b;
  final bool isGlobal;
  final int? brotherIndex;

  int get resolvedBrotherIndex =>
      (brotherIndex != null && brotherIndex! >= 1 && brotherIndex! <= 64)
          ? brotherIndex!
          : ThreadCharts.findNearestBrotherIndexLab(r, g, b);

  int get argb =>
      0xFF000000 | ((r & 0xFF) << 16) | ((g & 0xFF) << 8) | (b & 0xFF);

  String get hex {
    String h(int v) => (v & 0xFF).toRadixString(16).padLeft(2, '0').toUpperCase();
    return '#${h(r)}${h(g)}${h(b)}';
  }

  DocumentSwatch copyWith({
    String? id,
    String? name,
    int? r,
    int? g,
    int? b,
    bool? isGlobal,
    int? brotherIndex,
  }) {
    final nr = (r ?? this.r).clamp(0, 255);
    final ng = (g ?? this.g).clamp(0, 255);
    final nb = (b ?? this.b).clamp(0, 255);
    return DocumentSwatch(
      id: id ?? this.id,
      name: name ?? this.name,
      r: nr,
      g: ng,
      b: nb,
      isGlobal: isGlobal ?? this.isGlobal,
      brotherIndex: brotherIndex ??
          ((r != null || g != null || b != null)
              ? ThreadCharts.findNearestBrotherIndexLab(nr, ng, nb)
              : this.brotherIndex),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'r': r,
        'g': g,
        'b': b,
        'isGlobal': isGlobal,
        'brotherIndex': resolvedBrotherIndex,
      };

  factory DocumentSwatch.fromJson(Map<String, dynamic> json) {
    final r = (json['r'] is num ? (json['r'] as num).round() : 0).clamp(0, 255);
    final g = (json['g'] is num ? (json['g'] as num).round() : 0).clamp(0, 255);
    final b = (json['b'] is num ? (json['b'] as num).round() : 0).clamp(0, 255);
    final bi = json['brotherIndex'] is num
        ? (json['brotherIndex'] as num).round().clamp(1, 64)
        : ThreadCharts.findNearestBrotherIndexLab(r, g, b);
    return DocumentSwatch(
      id: json['id'] is String ? json['id'] as String : 'sw_0',
      name: json['name'] is String ? json['name'] as String : 'Swatch',
      r: r,
      g: g,
      b: b,
      isGlobal: json['isGlobal'] is bool ? json['isGlobal'] as bool : true,
      brotherIndex: bi,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DocumentSwatch &&
          other.id == id &&
          other.name == name &&
          other.r == r &&
          other.g == g &&
          other.b == b &&
          other.isGlobal == isGlobal);

  @override
  int get hashCode => Object.hash(id, name, r, g, b, isGlobal);
}

/// Parses a GIMP Palette (`.GPL`) text file into [DocumentSwatch] entries.
List<DocumentSwatch> parseGplPalette(String text, {String idPrefix = 'gpl'}) {
  final lines = text.split(RegExp(r'\r?\n'));
  final swatches = <DocumentSwatch>[];
  final entryPattern = RegExp(r'^\s*(\d{1,3})\s+(\d{1,3})\s+(\d{1,3})(?:\s+(.*))?$');
  var idx = 0;

  for (final raw in lines) {
    final line = raw.trim();
    if (line.isEmpty ||
        line.startsWith('#') ||
        line.startsWith('GIMP Palette') ||
        line.startsWith('Name:') ||
        line.startsWith('Columns:')) {
      continue;
    }
    final m = entryPattern.firstMatch(line);
    if (m == null) continue;
    final r = int.parse(m.group(1)!).clamp(0, 255);
    final g = int.parse(m.group(2)!).clamp(0, 255);
    final b = int.parse(m.group(3)!).clamp(0, 255);
    final rawName = m.group(4)?.trim() ?? '';
    final name = rawName.isEmpty ? 'Color ${idx + 1}' : rawName;
    swatches.add(
      DocumentSwatch(
        id: '${idPrefix}_${++idx}',
        name: name,
        r: r,
        g: g,
        b: b,
        isGlobal: true,
        brotherIndex: ThreadCharts.findNearestBrotherIndexLab(r, g, b),
      ),
    );
  }
  return swatches;
}

/// Serializes [swatches] to standard GIMP Palette (`.GPL`) format.
String exportGplPalette(
  List<DocumentSwatch> swatches, {
  String name = 'Open Stitch Studio Palette',
  int columns = 8,
}) {
  final buf = StringBuffer()
    ..writeln('GIMP Palette')
    ..writeln('Name: ${name.trim().isEmpty ? 'Palette' : name.trim()}')
    ..writeln('Columns: ${columns.clamp(1, 32)}')
    ..writeln('#');
  for (final s in swatches) {
    final r = s.r.toString().padLeft(3);
    final g = s.g.toString().padLeft(3);
    final b = s.b.toString().padLeft(3);
    final label = s.name.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
    buf.writeln('$r $g $b\t${label.isEmpty ? s.hex : label}');
  }
  return buf.toString();
}

/// Encodes [swatches] as a binary Adobe Swatch Exchange (`.ASE`) buffer
/// using UTF-16BE names, big-endian IEEE 754 `RGB ` floats, and Global/Normal flags.
Uint8List exportAsePalette(List<DocumentSwatch> swatches) {
  final blocks = <Uint8List>[];

  for (final s in swatches) {
    final nameStr = s.name.trim().isEmpty ? s.hex : s.name.trim();
    // UTF-16BE null-terminated string.
    final codeUnits = nameStr.codeUnits;
    final nameLenUnits = codeUnits.length + 1;
    final blockPayloadLen = 2 + (nameLenUnits * 2) + 4 + (3 * 4) + 2;
    final blockData = ByteData(6 + blockPayloadLen);
    var offset = 0;

    // Color entry block type = 0x0001
    blockData.setUint16(offset, 0x0001, Endian.big);
    offset += 2;
    blockData.setUint32(offset, blockPayloadLen, Endian.big);
    offset += 4;
    blockData.setUint16(offset, nameLenUnits, Endian.big);
    offset += 2;
    for (final cu in codeUnits) {
      blockData.setUint16(offset, cu, Endian.big);
      offset += 2;
    }
    blockData.setUint16(offset, 0, Endian.big); // null terminator
    offset += 2;

    // Color model 'RGB '
    for (final byte in const [0x52, 0x47, 0x42, 0x20]) {
      blockData.setUint8(offset++, byte);
    }
    blockData.setFloat32(offset, s.r.clamp(0, 255) / 255.0, Endian.big);
    offset += 4;
    blockData.setFloat32(offset, s.g.clamp(0, 255) / 255.0, Endian.big);
    offset += 4;
    blockData.setFloat32(offset, s.b.clamp(0, 255) / 255.0, Endian.big);
    offset += 4;

    // Swatch type: 0x0000 = Global, 0x0002 = Normal
    blockData.setUint16(offset, s.isGlobal ? 0x0000 : 0x0002, Endian.big);
    blocks.add(blockData.buffer.asUint8List());
  }

  final totalLen = 12 + blocks.fold<int>(0, (sum, b) => sum + b.length);
  final out = Uint8List(totalLen);
  final header = ByteData.sublistView(out, 0, 12);
  // Signature 'ASEF'
  out[0] = 0x41;
  out[1] = 0x53;
  out[2] = 0x45;
  out[3] = 0x46;
  header.setUint16(4, 1, Endian.big); // version major
  header.setUint16(6, 0, Endian.big); // version minor
  header.setUint32(8, blocks.length, Endian.big);

  var cursor = 12;
  for (final b in blocks) {
    out.setRange(cursor, cursor + b.length, b);
    cursor += b.length;
  }
  return out;
}

/// Parses a binary Adobe Swatch Exchange (`.ASE`) buffer into [DocumentSwatch]
/// entries. Supports `RGB ` and `Gray` color models; ignores unknown blocks safely.
List<DocumentSwatch> parseAsePalette(Uint8List bytes, {String idPrefix = 'ase'}) {
  if (bytes.length < 12) {
    throw const FormatException('ASE buffer too short');
  }
  if (bytes[0] != 0x41 ||
      bytes[1] != 0x53 ||
      bytes[2] != 0x45 ||
      bytes[3] != 0x46) {
    throw const FormatException('Invalid ASE signature (expected ASEF)');
  }
  final data = ByteData.sublistView(bytes);
  final blockCount = data.getUint32(8, Endian.big);
  var cursor = 12;
  final out = <DocumentSwatch>[];
  var idx = 0;

  for (var bi = 0; bi < blockCount && cursor + 6 <= bytes.length; bi++) {
    final blockType = data.getUint16(cursor, Endian.big);
    final blockLen = data.getUint32(cursor + 2, Endian.big);
    cursor += 6;
    final blockEnd = cursor + blockLen;
    if (blockEnd > bytes.length) break;

    if (blockType == 0x0001 && blockLen >= 8) {
      var pos = cursor;
      final nameLenUnits = data.getUint16(pos, Endian.big);
      pos += 2;
      final codeUnits = <int>[];
      for (var i = 0; i < nameLenUnits && pos + 2 <= blockEnd; i++) {
        final cu = data.getUint16(pos, Endian.big);
        pos += 2;
        if (cu != 0) codeUnits.add(cu);
      }
      final name = String.fromCharCodes(codeUnits).trim();
      if (pos + 4 <= blockEnd) {
        final model = ascii.decode(bytes.sublist(pos, pos + 4), allowInvalid: true);
        pos += 4;
        int? r, g, b;
        if (model == 'RGB ' && pos + 12 <= blockEnd) {
          r = (data.getFloat32(pos, Endian.big).clamp(0.0, 1.0) * 255.0).round();
          g = (data.getFloat32(pos + 4, Endian.big).clamp(0.0, 1.0) * 255.0).round();
          b = (data.getFloat32(pos + 8, Endian.big).clamp(0.0, 1.0) * 255.0).round();
          pos += 12;
        } else if (model == 'Gray' && pos + 4 <= blockEnd) {
          final v = (data.getFloat32(pos, Endian.big).clamp(0.0, 1.0) * 255.0).round();
          r = v;
          g = v;
          b = v;
          pos += 4;
        } else if (model == 'CMYK' && pos + 16 <= blockEnd) {
          final c = data.getFloat32(pos, Endian.big).clamp(0.0, 1.0);
          final m = data.getFloat32(pos + 4, Endian.big).clamp(0.0, 1.0);
          final y = data.getFloat32(pos + 8, Endian.big).clamp(0.0, 1.0);
          final k = data.getFloat32(pos + 12, Endian.big).clamp(0.0, 1.0);
          r = (255.0 * (1.0 - c) * (1.0 - k)).round().clamp(0, 255);
          g = (255.0 * (1.0 - m) * (1.0 - k)).round().clamp(0, 255);
          b = (255.0 * (1.0 - y) * (1.0 - k)).round().clamp(0, 255);
          pos += 16;
        }

        if (r != null && g != null && b != null) {
          final typeFlag = pos + 2 <= blockEnd
              ? data.getUint16(pos, Endian.big)
              : 0x0000;
          final isGlobal = typeFlag != 0x0002;
          idx++;
          out.add(
            DocumentSwatch(
              id: '${idPrefix}_$idx',
              name: name.isEmpty ? 'Swatch $idx' : name,
              r: r,
              g: g,
              b: b,
              isGlobal: isGlobal,
              brotherIndex: ThreadCharts.findNearestBrotherIndexLab(r, g, b),
            ),
          );
        }
      }
    }
    cursor = blockEnd;
  }

  return out;
}

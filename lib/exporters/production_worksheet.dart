import '../l10n/app_strings.dart';

/// Single ordered thread color block displayed on a printable Production Worksheet.
///
/// Pure Dart (zero `package:flutter`, `dart:ui`, or `dart:io` imports).
class WorksheetColorStop {
  const WorksheetColorStop({
    required this.stopNumber,
    required this.brandLabel,
    required this.threadCode,
    required this.threadName,
    required this.hexColor,
    required this.stitchCount,
    this.jumpCount = 0,
    this.trimCount = 0,
  });

  final int stopNumber;
  final String brandLabel;
  final String threadCode;
  final String threadName;
  final String hexColor;
  final int stitchCount;
  final int jumpCount;
  final int trimCount;
}

/// Snapshot of metadata, metrics, preview SVG, and thread sequence required to
/// render a standalone printable HTML Production Worksheet.
class ProductionWorksheetData {
  const ProductionWorksheetData({
    required this.designLabel,
    required this.fileName,
    required this.hoopName,
    required this.hoopWidthMm,
    required this.hoopHeightMm,
    required this.designWidthMm,
    required this.designHeightMm,
    required this.exceedsHoop,
    required this.totalStitches,
    required this.totalJumps,
    required this.totalTrims,
    this.stitchesPerMinute = 650,
    required this.colorStops,
    required this.previewSvg,
    required this.generatedAtIso,
    required this.strings,
  });

  final String designLabel;
  final String fileName;
  final String hoopName;
  final double hoopWidthMm;
  final double hoopHeightMm;
  final double designWidthMm;
  final double designHeightMm;
  final bool exceedsHoop;
  final int totalStitches;
  final int totalJumps;
  final int totalTrims;
  final int stitchesPerMinute;
  final List<WorksheetColorStop> colorStops;
  final String previewSvg;
  final String generatedAtIso;
  final AppStrings strings;
}

/// Estimates embroidery machine run time in human-readable minutes/seconds,
/// including modest allowances for color changes (`8 s`) and trims (`2 s`).
String estimateRunTimeFormatted(
  int totalStitches, {
  int colorChanges = 0,
  int trims = 0,
  int stitchesPerMinute = 650,
  required bool isEs,
}) {
  if (totalStitches <= 0) return '0 min 0 s';
  final safeSpm = stitchesPerMinute < 100 ? 650 : stitchesPerMinute;
  final totalSeconds =
      ((totalStitches / safeSpm) * 60.0 + colorChanges * 8.0 + trims * 2.0)
          .round();
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  if (hours > 0) {
    return '${hours}h $minutes min $seconds s';
  }
  return '$minutes min $seconds s';
}

String _escapeHtml(String raw) {
  return raw
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;');
}

String _stripXmlDeclaration(String svg) {
  final trimmed = svg.trim();
  if (trimmed.startsWith('<?xml')) {
    final endIdx = trimmed.indexOf('?>');
    if (endIdx >= 0) {
      return trimmed.substring(endIdx + 2).trim();
    }
  }
  return trimmed;
}

/// Builds a standalone, offline-friendly, printable PDF-ready HTML production
/// worksheet with inline SVG preview, machine & hoop metadata, run-time
/// estimate, and ordered thread sequence table.
String buildProductionWorksheetHtml(ProductionWorksheetData data) {
  final s = data.strings;
  final lang = s.isEs ? 'es' : 'en';
  final colorChanges = data.colorStops.length > 1
      ? data.colorStops.length - 1
      : 0;
  final runTime = estimateRunTimeFormatted(
    data.totalStitches,
    colorChanges: colorChanges,
    trims: data.totalTrims,
    stitchesPerMinute: data.stitchesPerMinute,
    isEs: s.isEs,
  );
  final hoopStatusBadge = data.exceedsHoop
      ? '<span class="badge badge-warn">${_escapeHtml(s.statusHoopOverflow)}</span>'
      : '<span class="badge badge-ok">${_escapeHtml(s.statusHoopOk)}</span>';

  final inlineSvg = data.previewSvg.trim().isEmpty
      ? '<div class="svg-empty">—</div>'
      : _stripXmlDeclaration(data.previewSvg);

  final safeLabel = _escapeHtml(data.designLabel);
  final safeFile = _escapeHtml(data.fileName);
  final safeHoop = _escapeHtml(
    '${data.hoopName} (${data.hoopWidthMm.toInt()} × ${data.hoopHeightMm.toInt()} mm)',
  );
  final dimsText =
      '${data.designWidthMm.toStringAsFixed(1)} × ${data.designHeightMm.toStringAsFixed(1)} mm';
  final jumpsTrimsText = '${data.totalJumps} / ${data.totalTrims}';

  final rowsBuffer = StringBuffer();
  for (final stop in data.colorStops) {
    final pct = data.totalStitches > 0
        ? (stop.stitchCount * 100.0 / data.totalStitches).toStringAsFixed(1)
        : '0.0';
    final hexSafe = _escapeHtml(stop.hexColor);
    rowsBuffer.writeln('''
        <tr>
          <td class="num">${stop.stopNumber}</td>
          <td class="swatch-cell">
            <span class="swatch-box" style="background-color: $hexSafe;"></span>
            <code>$hexSafe</code>
          </td>
          <td>${_escapeHtml(stop.brandLabel)}</td>
          <td><code>${_escapeHtml(stop.threadCode)}</code></td>
          <td>${_escapeHtml(stop.threadName)}</td>
          <td class="num">${stop.stitchCount} <span class="muted">($pct%)</span></td>
        </tr>''');
  }

  return '''<!DOCTYPE html>
<html lang="$lang">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>${_escapeHtml(s.worksheetTitle)} — $safeLabel</title>
  <style>
    @page {
      size: auto;
      margin: 14mm;
    }
    * {
      box-sizing: border-box;
    }
    body {
      font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
      color: #0f172a;
      background: #f8fafc;
      margin: 0;
      padding: 20px;
      line-height: 1.45;
      print-color-adjust: exact;
      -webkit-print-color-adjust: exact;
    }
    .sheet {
      max-width: 820px;
      margin: 0 auto;
      background: #ffffff;
      border: 1px solid #cbd5e1;
      border-radius: 10px;
      padding: 24px 28px;
      box-shadow: 0 2px 10px rgba(15, 23, 42, 0.06);
    }
    header {
      display: flex;
      justify-content: space-between;
      align-items: flex-start;
      gap: 16px;
      border-bottom: 2px solid #0f172a;
      padding-bottom: 12px;
      margin-bottom: 18px;
    }
    header h1 {
      font-size: 20px;
      margin: 0 0 4px 0;
    }
    .subtitle {
      font-size: 12px;
      color: #475569;
      margin: 0;
    }
    .print-btn {
      background: #0ea5e9;
      color: #ffffff;
      border: none;
      border-radius: 6px;
      padding: 8px 14px;
      font-size: 12.5px;
      font-weight: 600;
      cursor: pointer;
    }
    .print-btn:hover {
      background: #0284c7;
    }
    .preview-card {
      border: 1px solid #cbd5e1;
      border-radius: 8px;
      background: #fafaf9;
      padding: 16px;
      margin-bottom: 18px;
      text-align: center;
    }
    .preview-card svg {
      max-width: 100%;
      max-height: 280px;
      height: auto;
      width: auto;
      display: inline-block;
    }
    .preview-caption {
      font-size: 11px;
      color: #64748b;
      margin-top: 8px;
    }
    .meta-grid {
      display: grid;
      grid-template-columns: repeat(4, minmax(0, 1fr));
      gap: 10px;
      margin-bottom: 20px;
    }
    .meta-card {
      border: 1px solid #e2e8f0;
      border-radius: 6px;
      padding: 8px 10px;
      background: #f8fafc;
    }
    .meta-label {
      font-size: 10px;
      font-weight: 700;
      text-transform: uppercase;
      letter-spacing: 0.4px;
      color: #64748b;
      margin-bottom: 2px;
    }
    .meta-value {
      font-size: 13px;
      font-weight: 700;
      color: #0f172a;
      word-break: break-word;
    }
    .badge {
      display: inline-block;
      margin-left: 4px;
      padding: 1px 6px;
      border-radius: 4px;
      font-size: 10px;
      font-weight: 700;
      vertical-align: middle;
    }
    .badge-ok {
      background: #dcfce7;
      color: #166534;
    }
    .badge-warn {
      background: #fee2e2;
      color: #991b1b;
    }
    h2 {
      font-size: 14px;
      margin: 0 0 8px 0;
      color: #0f172a;
    }
    table {
      width: 100%;
      border-collapse: collapse;
      font-size: 12px;
      margin-bottom: 16px;
    }
    thead th {
      background: #f1f5f9;
      color: #334155;
      font-weight: 700;
      text-align: left;
      padding: 8px 10px;
      border-bottom: 2px solid #cbd5e1;
    }
    tbody td {
      padding: 7px 10px;
      border-bottom: 1px solid #e2e8f0;
      vertical-align: middle;
    }
    .num {
      text-align: right;
      font-variant-numeric: tabular-nums;
      white-space: nowrap;
    }
    .swatch-cell {
      white-space: nowrap;
    }
    .swatch-box {
      display: inline-block;
      width: 16px;
      height: 16px;
      border-radius: 3px;
      border: 1px solid rgba(15, 23, 42, 0.35);
      vertical-align: middle;
      margin-right: 6px;
      print-color-adjust: exact;
      -webkit-print-color-adjust: exact;
    }
    .muted {
      color: #64748b;
      font-size: 11px;
    }
    code {
      font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
      font-size: 11.5px;
    }
    footer {
      border-top: 1px solid #e2e8f0;
      padding-top: 10px;
      font-size: 10.5px;
      color: #64748b;
      display: flex;
      justify-content: space-between;
      gap: 12px;
    }
    @media print {
      body {
        background: #ffffff;
        padding: 0;
      }
      .sheet {
        max-width: none;
        border: none;
        box-shadow: none;
        padding: 0;
      }
      .no-print {
        display: none !important;
      }
    }
  </style>
</head>
<body>
  <div class="sheet">
    <header>
      <div>
        <h1>${_escapeHtml(s.worksheetTitle)}</h1>
        <p class="subtitle">Open Stitch Studio &middot; $safeLabel &middot; $safeFile</p>
      </div>
      <button type="button" class="print-btn no-print" onclick="window.print()">${_escapeHtml(s.worksheetPrintButton)}</button>
    </header>

    <div class="preview-card">
      $inlineSvg
      <div class="preview-caption">$dimsText &middot; $safeHoop $hoopStatusBadge</div>
    </div>

    <section class="meta-grid">
      <div class="meta-card">
        <div class="meta-label">${_escapeHtml(s.worksheetFileLabel)}</div>
        <div class="meta-value">$safeFile</div>
      </div>
      <div class="meta-card">
        <div class="meta-label">${_escapeHtml(s.worksheetDimensionsLabel)}</div>
        <div class="meta-value">$dimsText</div>
      </div>
      <div class="meta-card">
        <div class="meta-label">${_escapeHtml(s.worksheetHoopLabel)}</div>
        <div class="meta-value">$safeHoop</div>
      </div>
      <div class="meta-card">
        <div class="meta-label">${_escapeHtml(s.worksheetColorStopsLabel)}</div>
        <div class="meta-value">${data.colorStops.length}</div>
      </div>
      <div class="meta-card">
        <div class="meta-label">${_escapeHtml(s.worksheetTotalStitchesLabel)}</div>
        <div class="meta-value">${data.totalStitches}</div>
      </div>
      <div class="meta-card">
        <div class="meta-label">${_escapeHtml(s.worksheetJumpsTrimsLabel)}</div>
        <div class="meta-value">$jumpsTrimsText</div>
      </div>
      <div class="meta-card">
        <div class="meta-label">${_escapeHtml(s.worksheetEstTimeLabel)}</div>
        <div class="meta-value">${_escapeHtml(runTime)}</div>
        <div class="muted">${_escapeHtml(s.worksheetAtSpmNote(data.stitchesPerMinute))}</div>
      </div>
      <div class="meta-card">
        <div class="meta-label">${_escapeHtml(s.designLabelField)}</div>
        <div class="meta-value">$safeLabel</div>
      </div>
    </section>

    <h2>${_escapeHtml(s.worksheetSequenceTitle)}</h2>
    <table>
      <thead>
        <tr>
          <th class="num">${_escapeHtml(s.worksheetColStop)}</th>
          <th>${_escapeHtml(s.worksheetColSwatch)}</th>
          <th>${_escapeHtml(s.worksheetColBrand)}</th>
          <th>${_escapeHtml(s.worksheetColCode)}</th>
          <th>${_escapeHtml(s.worksheetColName)}</th>
          <th class="num">${_escapeHtml(s.worksheetColStitches)}</th>
        </tr>
      </thead>
      <tbody>
$rowsBuffer      </tbody>
    </table>

    <footer>
      <span>${_escapeHtml(s.worksheetGeneratedFooter)}</span>
      <span>${_escapeHtml(data.generatedAtIso)}</span>
    </footer>
  </div>
</body>
</html>
''';
}

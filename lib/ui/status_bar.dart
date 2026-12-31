// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../studio/studio_controller.dart';
import 'app_settings.dart';
import 'studio_canvas.dart';

/// Persistent 30 px Bottom Status Bar showing live metrics, dimensions,
/// hoop overflow badge, cursor mm coordinates, zoom %, and active machine.
class StatusBar extends StatelessWidget {
  const StatusBar({
    super.key,
    required this.controller,
    required this.canvasController,
    required this.onOpenSettings,
  });

  final StudioController controller;
  final StudioCanvasController canvasController;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final settings = AppSettingsScope.of(context);
    final s = settings.strings;
    final preset = settings.machinePreset;
    final cs = Theme.of(context).colorScheme;

    const tabular = [FontFeature.tabularFigures()];
    final plan = controller.stitchPlan;
    final totalStitches = plan?.totalStitches ?? 0;
    final totalJumpsTrims =
        (plan?.totalJumps ?? 0) + (plan?.totalTrims ?? 0);
    final widthMm = controller.effectiveWidthMm;
    final heightMm = controller.effectiveHeightMm;
    final overflow = controller.exceedsHoop;

    return Material(
      color: cs.surface,
      child: Container(
        height: 30,
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: cs.outlineVariant)),
        ),
        child: ListenableBuilder(
          listenable: Listenable.merge([
            canvasController,
            canvasController.cursorMmNotifier,
          ]),
          builder: (context, _) {
            final cursor = canvasController.cursorMm;
            final zoomPct = (canvasController.zoom * 100).round();

            return LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: constraints.maxWidth),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                s.statusStitches(totalStitches),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: cs.onSurface,
                                  fontFeatures: tabular,
                                ),
                              ),
                              _StatusDivider(color: cs.outlineVariant),
                              Tooltip(
                                message: s.jumpsTrimsTooltip,
                                child: Text(
                                  s.statusJumpsTrims(totalJumpsTrims),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: cs.onSurfaceVariant,
                                    fontFeatures: tabular,
                                  ),
                                ),
                              ),
                              _StatusDivider(color: cs.outlineVariant),
                              Text(
                                '${widthMm.toStringAsFixed(1)} × ${heightMm.toStringAsFixed(1)} mm',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: cs.onSurface,
                                  fontFeatures: tabular,
                                ),
                              ),
                              const SizedBox(width: 6),
                              if (widthMm > 0 || heightMm > 0)
                                Tooltip(
                                  message: overflow
                                      ? s.hoopStatusTooltipOverflow
                                      : s.hoopStatusTooltipOk,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: overflow
                                          ? cs.errorContainer
                                          : cs.primaryContainer,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      overflow
                                          ? s.statusHoopOverflow
                                          : s.statusHoopOk,
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                        color: overflow
                                            ? cs.onErrorContainer
                                            : cs.onPrimaryContainer,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(width: 16),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                cursor == null
                                    ? 'X: —  Y: — mm'
                                    : s.cursorLabel(cursor.dx, cursor.dy),
                                style: TextStyle(
                                  fontSize: 11,
                                  color: cs.onSurfaceVariant,
                                  fontFeatures: tabular,
                                ),
                              ),
                              _StatusDivider(color: cs.outlineVariant),
                              Tooltip(
                                message: s.zoomResetTooltip,
                                child: Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    onTap: canvasController.fitHoop,
                                    borderRadius: BorderRadius.circular(4),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 2,
                                      ),
                                      child: Text(
                                        '$zoomPct%',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: cs.primary,
                                          fontFeatures: tabular,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              _StatusDivider(color: cs.outlineVariant),
                              Tooltip(
                                message: s.customizeMachineOption,
                                child: Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    onTap: onOpenSettings,
                                    borderRadius: BorderRadius.circular(4),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 2,
                                      ),
                                      child: Text(
                                        '${s.machinePresetDisplayName(preset)} · ${preset.hoopWidthMm.toInt()}×${preset.hoopHeightMm.toInt()} mm',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w500,
                                          color: cs.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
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
              },
            );
          },
        ),
      ),
    );
  }
}

class _StatusDivider extends StatelessWidget {
  const _StatusDivider({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 14,
      margin: const EdgeInsets.symmetric(horizontal: 10),
      color: color,
    );
  }
}

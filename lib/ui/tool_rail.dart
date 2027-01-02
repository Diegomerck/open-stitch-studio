// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../studio/studio_controller.dart';
import '../studio/studio_models.dart';
import 'app_settings.dart';

/// Persistent 50 px Left Vertical Drawing & Digitizing Toolbar.
class ToolRail extends StatelessWidget {
  const ToolRail({
    super.key,
    required this.controller,
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onFitHoop,
    required this.onCenterInHoop,
  });

  final StudioController controller;
  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onFitHoop;
  final VoidCallback onCenterInHoop;

  @override
  Widget build(BuildContext context) {
    final s = AppSettingsScope.stringsOf(context);
    final cs = Theme.of(context).colorScheme;
    final isVector = controller.workspaceMode == StudioWorkspaceMode.vector;

    return Material(
      color: cs.surface,
      child: Container(
        width: 50,
        decoration: BoxDecoration(
          border: Border(right: BorderSide(color: cs.outlineVariant)),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            children: [
              // Shared selection & node editing tools
              _ToolButton(
                icon: Icons.near_me_outlined,
                badge: 'V',
                tooltip: s.toolSelectTooltip,
                selected: controller.activeTool == StudioTool.select,
                onTap: () => controller.setActiveTool(StudioTool.select),
              ),
              _ToolButton(
                icon: Icons.timeline_rounded,
                badge: 'N',
                tooltip: s.toolNodeEditTooltip,
                selected: controller.activeTool == StudioTool.nodeEdit,
                onTap: () => controller.setActiveTool(StudioTool.nodeEdit),
              ),
              _ToolButton(
                key: const ValueKey('tool_draw_text'),
                icon: Icons.text_fields_rounded,
                badge: 'T',
                tooltip: s.toolTextTooltip,
                selected: controller.activeTool == StudioTool.drawText,
                onTap: () => controller.setActiveTool(StudioTool.drawText),
              ),
              _ToolButton(
                key: const ValueKey('tool_eyedropper'),
                icon: Icons.colorize_rounded,
                badge: 'I',
                tooltip: s.toolEyedropperTooltip,
                selected: controller.activeTool == StudioTool.eyedropper,
                onTap: () => controller.setActiveTool(StudioTool.eyedropper),
              ),
              if (isVector) ...[
                // Vector cleanup & Pen/Bézier tools
                _ToolButton(
                  key: const ValueKey('tool_draw_bezier'),
                  icon: Icons.draw_outlined,
                  badge: 'B',
                  tooltip: s.toolBezierTooltip,
                  selected: controller.activeTool == StudioTool.drawBezier,
                  onTap: () => controller.setActiveTool(StudioTool.drawBezier),
                ),
                _ToolButton(
                  key: const ValueKey('tool_draw_pencil'),
                  icon: Icons.edit_outlined,
                  badge: 'D',
                  tooltip: s.toolPencilTooltip,
                  selected: controller.activeTool == StudioTool.drawPencil,
                  onTap: () => controller.setActiveTool(StudioTool.drawPencil),
                ),
                _ToolButton(
                  icon: Icons.select_all_rounded,
                  badge: 'M',
                  tooltip: s.toolBoxSelectTooltip,
                  selected: controller.activeTool == StudioTool.boxSelect,
                  onTap: () => controller.setActiveTool(StudioTool.boxSelect),
                ),
                _ToolButton(
                  icon: Icons.auto_fix_off_outlined,
                  badge: 'E',
                  tooltip: s.toolEraserTooltip,
                  selected: controller.activeTool == StudioTool.eraser,
                  onTap: () => controller.setActiveTool(StudioTool.eraser),
                ),
                _ToolButton(
                  key: const ValueKey('tool_path_eraser'),
                  icon: Icons.cleaning_services_outlined,
                  badge: 'X',
                  tooltip: s.toolPathEraserTooltip,
                  selected: controller.activeTool == StudioTool.pathEraser,
                  onTap: () => controller.setActiveTool(StudioTool.pathEraser),
                ),
                _ToolButton(
                  key: const ValueKey('tool_knife'),
                  icon: Icons.content_cut_rounded,
                  badge: 'K',
                  tooltip: s.toolKnifeTooltip,
                  selected: controller.activeTool == StudioTool.knife,
                  onTap: () => controller.setActiveTool(StudioTool.knife),
                ),
                _RailDivider(color: cs.outlineVariant),
                // Vector shape primitive creation tools
                _ToolButton(
                  key: const ValueKey('tool_draw_rect'),
                  icon: Icons.rectangle_outlined,
                  badge: 'U',
                  tooltip: s.toolRectTooltip,
                  selected: controller.activeTool == StudioTool.drawRect,
                  onTap: () => controller.setActiveTool(StudioTool.drawRect),
                ),
                _ToolButton(
                  key: const ValueKey('tool_draw_ellipse'),
                  icon: Icons.circle_outlined,
                  badge: 'O',
                  tooltip: s.toolEllipseTooltip,
                  selected: controller.activeTool == StudioTool.drawEllipse,
                  onTap: () => controller.setActiveTool(StudioTool.drawEllipse),
                ),
                _ToolButton(
                  key: const ValueKey('tool_draw_polygon'),
                  icon: controller.polygonStarMode
                      ? Icons.star_outline_rounded
                      : Icons.hexagon_outlined,
                  badge: 'P',
                  tooltip: s.toolPolygonTooltip,
                  selected: controller.activeTool == StudioTool.drawPolygon,
                  onTap: () => controller.setActiveTool(StudioTool.drawPolygon),
                ),
                _ToolButton(
                  key: const ValueKey('tool_draw_line'),
                  icon: Icons.north_east_rounded,
                  badge: 'L',
                  tooltip: s.toolLineTooltip,
                  selected: controller.activeTool == StudioTool.drawLine,
                  onTap: () => controller.setActiveTool(StudioTool.drawLine),
                ),
                _ToolButton(
                  key: const ValueKey('tool_draw_arc'),
                  icon: Icons.architecture_rounded,
                  badge: 'A',
                  tooltip: s.toolArcTooltip,
                  selected: controller.activeTool == StudioTool.drawArc,
                  onTap: () => controller.setActiveTool(StudioTool.drawArc),
                ),
                _ToolButton(
                  key: const ValueKey('tool_draw_spiral'),
                  icon: Icons.cyclone_rounded,
                  badge: 'G',
                  tooltip: s.toolSpiralTooltip,
                  selected: controller.activeTool == StudioTool.drawSpiral,
                  onTap: () => controller.setActiveTool(StudioTool.drawSpiral),
                ),
              ] else ...[
                _RailDivider(color: cs.outlineVariant),
                // Interactive manual digitizing tools
                _ToolButton(
                  icon: Icons.gesture_rounded,
                  badge: 'R',
                  tooltip: s.toolRunningTooltip,
                  selected: controller.activeTool == StudioTool.drawRunning,
                  onTap: () =>
                      controller.setActiveTool(StudioTool.drawRunning),
                ),
                _ToolButton(
                  icon: Icons.line_weight_rounded,
                  badge: 'S',
                  tooltip: s.toolSatinTooltip,
                  selected: controller.activeTool == StudioTool.drawSatin,
                  onTap: () => controller.setActiveTool(StudioTool.drawSatin),
                ),
                _ToolButton(
                  icon: Icons.pentagon_outlined,
                  badge: 'F',
                  tooltip: s.toolTatamiTooltip,
                  selected: controller.activeTool == StudioTool.drawTatami,
                  onTap: () => controller.setActiveTool(StudioTool.drawTatami),
                ),
              ],
              _RailDivider(color: cs.outlineVariant),

              // Viewport & Hoop navigation (shared across both modes)
              _ToolButton(
                icon: Icons.pan_tool_outlined,
                badge: 'H',
                tooltip: s.toolPanTooltip,
                selected: controller.activeTool == StudioTool.pan,
                onTap: () => controller.setActiveTool(StudioTool.pan),
              ),
              _ActionButton(
                icon: Icons.zoom_in_rounded,
                tooltip: s.zoomIn,
                onTap: onZoomIn,
              ),
              _ActionButton(
                icon: Icons.zoom_out_rounded,
                tooltip: s.zoomOut,
                onTap: onZoomOut,
              ),
              _ActionButton(
                icon: Icons.fit_screen_rounded,
                tooltip: s.fitView,
                onTap: onFitHoop,
              ),
              _ActionButton(
                icon: Icons.filter_center_focus_rounded,
                tooltip: s.centerInHoopTooltip,
                onTap: controller.activeItems.isEmpty ? null : onCenterInHoop,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RailDivider extends StatelessWidget {
  const _RailDivider({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 28,
      height: 1,
      margin: const EdgeInsets.symmetric(vertical: 6),
      color: color,
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    super.key,
    required this.icon,
    required this.badge,
    required this.tooltip,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String badge;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = selected ? cs.primaryContainer : Colors.transparent;
    final fg = selected ? cs.onPrimaryContainer : cs.onSurfaceVariant;
    final borderColor = selected ? cs.primary : Colors.transparent;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 5),
      child: Tooltip(
        message: tooltip,
        preferBelow: false,
        waitDuration: const Duration(milliseconds: 220),
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(8),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Container(
              width: 38,
              height: 36,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: borderColor),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Icon(icon, size: 19, color: fg),
                  Positioned(
                    right: 3,
                    bottom: 2,
                    child: Text(
                      badge,
                      style: TextStyle(
                        fontSize: 8,
                        fontWeight: FontWeight.w700,
                        color: fg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onTap,
        icon: Icon(
          icon,
          size: 18,
          color: onTap == null
              ? cs.onSurfaceVariant.withValues(alpha: 0.35)
              : cs.onSurfaceVariant,
        ),
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../exporters/brother_palette.dart';
import '../l10n/app_strings.dart';
import '../src/rust/model/element.dart';
import '../studio/studio_controller.dart';
import '../studio/studio_models.dart';
import 'app_settings.dart';

/// Opens a modal 64-color Brother PEC thread picker dialog.
Future<BrotherThreadColor?> showBrotherColorPickerDialog(
  BuildContext context, {
  required int currentIndex,
}) {
  final s = AppSettingsScope.stringsOf(context);
  final cs = Theme.of(context).colorScheme;

  return showDialog<BrotherThreadColor>(
    context: context,
    builder: (ctx) => Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 480),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      s.pickThreadColorTitle,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: s.closeButton,
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () => Navigator.of(ctx).pop(),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.all(12),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 8,
                  crossAxisSpacing: 6,
                  mainAxisSpacing: 6,
                ),
                itemCount: BrotherPalette.colors.length,
                itemBuilder: (context, i) {
                  final entry = BrotherPalette.colors[i];
                  final selected = entry.index == currentIndex;
                  return Tooltip(
                    message: '#${entry.index} ${entry.name}',
                    child: Material(
                      color: Color(entry.argb),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                        side: BorderSide(
                          color: selected ? cs.primary : cs.outlineVariant,
                          width: selected ? 2.5 : 1.0,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => Navigator.of(ctx).pop(entry),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Right-top Wilcom-style Color-Object Sequence List showing every object in
/// sew-out order with color swatch, stitch badge, stitch count, eye toggle,
/// delete, drag reorder, Up/Down buttons, and MST Auto-Route.
class SequencePanel extends StatelessWidget {
  const SequencePanel({
    super.key,
    required this.controller,
  });

  final StudioController controller;

  @override
  Widget build(BuildContext context) {
    final s = AppSettingsScope.stringsOf(context);
    final cs = Theme.of(context).colorScheme;
    final items = controller.activeItems;
    final isVector = controller.workspaceMode == StudioWorkspaceMode.vector;

    return Material(
      color: cs.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Container(
            height: 36,
            padding: const EdgeInsets.only(left: 12, right: 6),
            decoration: BoxDecoration(
              color: cs.surfaceContainer,
              border: Border(bottom: BorderSide(color: cs.outlineVariant)),
            ),
            child: Row(
              children: [
                Icon(
                  isVector ? Icons.polyline_rounded : Icons.layers_outlined,
                  size: 15,
                  color: cs.primary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${isVector ? s.vectorLayersHeader : s.sequenceHeader} (${items.length})',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                      color: cs.onSurface,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (!isVector)
                  Tooltip(
                    message: s.autorouteTooltip,
                    child: IconButton(
                      icon: const Icon(Icons.auto_fix_high_rounded, size: 16),
                      onPressed: items.length > 1
                          ? () => controller.autorouteSequence()
                          : null,
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 28,
                        minHeight: 28,
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // Persistent Restore Deleted banner
          if (controller.excludedCount > 0)
            Material(
              color: cs.primaryContainer,
              child: InkWell(
                onTap: controller.restoreAllExcluded,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: cs.primary.withValues(alpha: 0.35),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.restore_rounded,
                        size: 15,
                        color: cs.onPrimaryContainer,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          s.excludedObjectsSummary(controller.excludedCount),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: cs.onPrimaryContainer,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        flex: 0,
                        child: Text(
                          s.restoreDeleted,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: cs.primary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // Reorderable Object Sequence List
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        s.noObjectsYet,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  )
                : ReorderableListView.builder(
                    buildDefaultDragHandles: false,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 6,
                    ),
                    itemCount: items.length,
                    onReorderItem: (oldIndex, newIndex) =>
                        controller.reorderActiveObject(
                      oldIndex,
                      newIndex,
                      indexAdjusted: true,
                    ),
                    itemBuilder: (context, index) {
                      final item = items[index];
                      final isSelected =
                          controller.selectedObjectIds.contains(item.id);
                      final stitchCount = controller.stitchCountFor(item.id);

                      return Padding(
                        key: ValueKey(item.id),
                        padding: const EdgeInsets.only(bottom: 4),
                        child: _SequenceRow(
                          item: item,
                          index: index,
                          totalCount: items.length,
                          isSelected: isSelected,
                          isVectorMode: isVector,
                          stitchCount: stitchCount,
                          strings: s,
                          onSelect: () => controller.selectObject(item.id),
                          onPickColor: () async {
                            final chosen = await showBrotherColorPickerDialog(
                              context,
                              currentIndex: item.brotherIndex,
                            );
                            if (chosen != null) {
                              controller.updateObjectColor(item.id, chosen);
                            }
                          },
                          onMoveUp: index > 0
                              ? () => controller.moveObjectByDelta(item.id, -1)
                              : null,
                          onMoveDown: index < items.length - 1
                              ? () => controller.moveObjectByDelta(item.id, 1)
                              : null,
                          onToggleVisibility: () =>
                              controller.toggleObjectVisibility(item.id),
                          onDelete: () => controller.excludeObjects({item.id}),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _SequenceRow extends StatelessWidget {
  const _SequenceRow({
    required this.item,
    required this.index,
    required this.totalCount,
    required this.isSelected,
    required this.isVectorMode,
    required this.stitchCount,
    required this.strings,
    required this.onSelect,
    required this.onPickColor,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onToggleVisibility,
    required this.onDelete,
  });

  final StudioItem item;
  final int index;
  final int totalCount;
  final bool isSelected;
  final bool isVectorMode;
  final int stitchCount;
  final AppStrings strings;
  final VoidCallback onSelect;
  final VoidCallback onPickColor;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback onToggleVisibility;
  final VoidCallback onDelete;

  String _badgeForType(StitchType type) => switch (type) {
        StitchType.tatamiFill => strings.studioTatamiShort,
        StitchType.tatamiWithOutline => strings.studioTatamiOutlineShort,
        StitchType.satinColumn => strings.studioSatinShort,
        StitchType.runningStitch => strings.studioRunningShort,
      };

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final rowBg = isSelected
        ? cs.primaryContainer.withValues(alpha: 0.72)
        : cs.surface;
    final borderColor = isSelected ? cs.primary : cs.outlineVariant;

    return Material(
      color: rowBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(7),
        side: BorderSide(color: borderColor, width: isSelected ? 1.4 : 0.8),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onSelect,
        child: Opacity(
          opacity: item.visible ? 1.0 : 0.55,
          child: LayoutBuilder(
            builder: (context, rowConstraints) {
              final compact = rowConstraints.maxWidth < 260;
              final actionMinW = compact ? 18.0 : 22.0;
              return Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 2 : 4,
                  vertical: 5,
                ),
                child: Row(
                  children: [
                    ReorderableDragStartListener(
                      index: index,
                      child: Tooltip(
                        message: strings.dragToReorderTooltip,
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: compact ? 1 : 2,
                          ),
                          child: Icon(
                            Icons.drag_indicator_rounded,
                            size: compact ? 14 : 16,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                    // Clickable Brother thread color swatch
                    Tooltip(
                      message: '#${item.brotherIndex} ${item.brotherName}',
                      child: Material(
                        color: Color(item.argb),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4),
                          side: BorderSide(color: cs.outline),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: onPickColor,
                          child: SizedBox(
                            width: compact ? 15 : 18,
                            height: compact ? 15 : 18,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: compact ? 5 : 7),

                    // Name + badge + stitch/node count
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '#${item.brotherIndex} ${item.brotherName}',
                            style: TextStyle(
                              fontSize: compact ? 11 : 11.5,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurface,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 5,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: cs.surfaceContainerHigh,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    isVectorMode
                                        ? strings.vectorNodesCount(
                                            objectVertexCount(item.baseObject),
                                          )
                                        : _badgeForType(item.stitchType),
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w600,
                                      color: cs.onSurfaceVariant,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                              if (item.groupId != null) ...[
                                const SizedBox(width: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: cs.secondaryContainer,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    item.groupId!,
                                    style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w700,
                                      color: cs.onSecondaryContainer,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                              if (!isVectorMode) ...[
                                const SizedBox(width: 4),
                                Flexible(
                                  flex: 0,
                                  child: Text(
                                    '$stitchCount',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: cs.onSurfaceVariant,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ] else if (item.locked) ...[
                                const SizedBox(width: 4),
                                Tooltip(
                                  message: strings.objectLocked,
                                  child: Icon(
                                    Icons.lock_outline_rounded,
                                    size: 11,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),

                    // Compact Up / Down / Eye / Delete actions
                    _MiniIconBtn(
                      icon: Icons.arrow_upward_rounded,
                      tooltip: strings.moveUpTooltip,
                      minWidth: actionMinW,
                      onPressed: onMoveUp,
                    ),
                    _MiniIconBtn(
                      icon: Icons.arrow_downward_rounded,
                      tooltip: strings.moveDownTooltip,
                      minWidth: actionMinW,
                      onPressed: onMoveDown,
                    ),
                    _MiniIconBtn(
                      icon: item.visible
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      tooltip: item.visible
                          ? strings.hideObjectTooltip
                          : strings.showObjectTooltip,
                      minWidth: actionMinW,
                      onPressed: onToggleVisibility,
                    ),
                    _MiniIconBtn(
                      icon: Icons.delete_outline_rounded,
                      tooltip: strings.deleteObjectTooltip,
                      color: cs.error,
                      minWidth: actionMinW,
                      onPressed: onDelete,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _MiniIconBtn extends StatelessWidget {
  const _MiniIconBtn({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color,
    this.minWidth = 22.0,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(
        icon,
        size: 14,
        color: onPressed == null
            ? cs.onSurfaceVariant.withValues(alpha: 0.3)
            : (color ?? cs.onSurfaceVariant),
      ),
      padding: EdgeInsets.zero,
      constraints: BoxConstraints(minWidth: minWidth, minHeight: 24),
      visualDensity: VisualDensity.compact,
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../exporters/brother_palette.dart';
import '../exporters/thread_charts.dart';
import '../l10n/app_strings.dart';
import '../src/rust/model/element.dart';
import '../studio/studio_controller.dart';
import '../studio/studio_models.dart';
import 'app_settings.dart';

/// Opens a multi-brand thread color picker dialog supporting Brother (64),
/// Madeira Polyneon 40, and Isacord 40 with live code/name search.
Future<ThreadSwatch?> showThreadColorPickerDialog(
  BuildContext context, {
  ThreadBrand initialBrand = ThreadBrand.brother,
  String? currentCode,
  int currentBrotherIndex = 20,
}) {
  return showDialog<ThreadSwatch>(
    context: context,
    builder: (ctx) => _ThreadColorPickerDialog(
      initialBrand: initialBrand,
      currentCode: currentCode,
      currentBrotherIndex: currentBrotherIndex,
    ),
  );
}

class _ThreadColorPickerDialog extends StatefulWidget {
  const _ThreadColorPickerDialog({
    required this.initialBrand,
    required this.currentCode,
    required this.currentBrotherIndex,
  });

  final ThreadBrand initialBrand;
  final String? currentCode;
  final int currentBrotherIndex;

  @override
  State<_ThreadColorPickerDialog> createState() =>
      _ThreadColorPickerDialogState();
}

class _ThreadColorPickerDialogState extends State<_ThreadColorPickerDialog> {
  late ThreadBrand _brand;
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _brand = widget.initialBrand;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppSettingsScope.stringsOf(context);
    final cs = Theme.of(context).colorScheme;
    final all = ThreadCharts.swatchesFor(_brand);
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? all
        : all
            .where((sw) =>
                sw.code.toLowerCase().contains(q) ||
                sw.name.toLowerCase().contains(q) ||
                sw.hex.toLowerCase().contains(q))
            .toList(growable: false);

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480, maxHeight: 540),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 10, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      s.threadPickerTitle,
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
                    onPressed: () => Navigator.of(context).pop(),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final b in ThreadBrand.values) ...[
                      ChoiceChip(
                        key: ValueKey('thread_brand_${b.name}'),
                        showCheckmark: false,
                        label: Text(
                          switch (b) {
                            ThreadBrand.brother => s.threadBrandBrother,
                            ThreadBrand.madeiraPolyneon => s.threadBrandMadeira,
                            ThreadBrand.isacord40 => s.threadBrandIsacord,
                            ThreadBrand.robisonAnton => s.threadBrandRobisonAnton,
                            ThreadBrand.sulkyRayon40 => s.threadBrandSulky,
                            ThreadBrand.dmcEmbroidery => s.threadBrandDmc,
                          },
                          style: const TextStyle(fontSize: 10.5),
                        ),
                        selected: _brand == b,
                        visualDensity: VisualDensity.compact,
                        selectedColor: cs.primaryContainer,
                        onSelected: (v) {
                          if (v) setState(() => _brand = b);
                        },
                      ),
                      const SizedBox(width: 5),
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              child: TextField(
                key: const ValueKey('thread_picker_search'),
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _query = v),
                style: const TextStyle(fontSize: 12),
                decoration: InputDecoration(
                  hintText: s.threadSearchHint,
                  prefixIcon: const Icon(Icons.search_rounded, size: 16),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.clear_rounded, size: 15),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _query = '');
                          },
                        ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Text(
                        s.threadNoMatches,
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.all(12),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 8,
                        crossAxisSpacing: 6,
                        mainAxisSpacing: 6,
                      ),
                      itemCount: filtered.length,
                      itemBuilder: (context, i) {
                        final entry = filtered[i];
                        final selected = entry.brand == widget.initialBrand &&
                            (widget.currentCode != null
                                ? entry.code == widget.currentCode
                                : entry.brand == ThreadBrand.brother &&
                                    entry.code == '${widget.currentBrotherIndex}');
                        final prefix = entry.brand == ThreadBrand.brother
                            ? '#'
                            : '${entry.brand.shortLabel} ';
                        return Tooltip(
                          message:
                              '$prefix${entry.code} · ${entry.name}\n${entry.hex}',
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
                              key: ValueKey(
                                'thread_swatch_${entry.brand.name}_${entry.code}',
                              ),
                              onTap: () => Navigator.of(context).pop(entry),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            if (_brand != ThreadBrand.brother)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: cs.surfaceContainer,
                  border: Border(top: BorderSide(color: cs.outlineVariant)),
                ),
                child: Text(
                  s.threadPesFallbackNote,
                  style: TextStyle(fontSize: 10.5, color: cs.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Opens a modal 64-color Brother PEC thread picker dialog (legacy wrapper).
Future<BrotherThreadColor?> showBrotherColorPickerDialog(
  BuildContext context, {
  required int currentIndex,
}) async {
  final swatch = await showThreadColorPickerDialog(
    context,
    initialBrand: ThreadBrand.brother,
    currentBrotherIndex: currentIndex,
  );
  return swatch?.toBrotherFallback();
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

          // Nested Layers panel (Vector mode)
          if (isVector) _NestedLayersSection(controller: controller, strings: s),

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
                            final chosen = await showThreadColorPickerDialog(
                              context,
                              initialBrand: item.threadBrand,
                              currentCode: item.effectiveThreadCode,
                              currentBrotherIndex: item.brotherIndex,
                            );
                            if (chosen != null) {
                              controller.updateObjectThreadSwatch(
                                item.id,
                                chosen,
                              );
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

  String _displayThreadLabel(StudioItem item) =>
      item.threadBrand == ThreadBrand.brother
          ? '#${item.brotherIndex} ${item.brotherName}'
          : '${item.threadBrand.shortLabel} ${item.effectiveThreadCode} · ${item.effectiveThreadName}';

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
                    // Clickable multi-brand thread color swatch
                    Tooltip(
                      message: _displayThreadLabel(item),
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
                            _displayThreadLabel(item),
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
                              if (item.textMeta != null) ...[
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 1,
                                  ),
                                  decoration: BoxDecoration(
                                    color: cs.primaryContainer,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    'T',
                                    style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                      color: cs.onPrimaryContainer,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                              ],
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

/// Hierarchical Vector-mode nested layers tree with color tags, sublayer
/// indenting, eye/lock/delete toggles, assign selection, and double-click
/// Isolation Mode.
class _NestedLayersSection extends StatelessWidget {
  const _NestedLayersSection({
    required this.controller,
    required this.strings,
  });

  final StudioController controller;
  final AppStrings strings;

  List<(StudioLayer, int)> _flattenTree(
    List<StudioLayer> layers,
    String? parentId,
    int depth,
    Set<String> visited,
  ) {
    final out = <(StudioLayer, int)>[];
    for (final l in layers) {
      if (l.parentLayerId != parentId) continue;
      if (!visited.add(l.id)) continue;
      out.add((l, depth));
      if (l.expanded) {
        out.addAll(_flattenTree(layers, l.id, depth + 1, visited));
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final layers = controller.layers;
    final rows = _flattenTree(layers, null, 0, <String>{});

    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: 4,
            runSpacing: 2,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    key: const ValueKey('layers_add_btn'),
                    onPressed: () {
                      final created = controller.createLayer(
                        name: '${strings.layersDefaultName} ${layers.length + 1}',
                      );
                      if (controller.selectedObjectIds.isNotEmpty) {
                        controller.assignItemsToLayer(
                          controller.selectedObjectIds,
                          created.id,
                        );
                      }
                    },
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      minimumSize: Size.zero,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 2,
                      ),
                    ),
                    child: Text(
                      strings.layersAddButton,
                      style: const TextStyle(fontSize: 10),
                    ),
                  ),
                  if (layers.isNotEmpty)
                    TextButton(
                      key: const ValueKey('layers_add_sublayer_btn'),
                      onPressed: () {
                        final parent = layers.last;
                        controller.createLayer(
                          name: '${parent.name}.${layers.length + 1}',
                          parentLayerId: parent.id,
                        );
                      },
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        minimumSize: Size.zero,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                      ),
                      child: Text(
                        strings.layersAddSublayerButton,
                        style: const TextStyle(fontSize: 10),
                      ),
                    ),
                ],
              ),
              if (controller.isInIsolationMode)
                TextButton(
                  key: const ValueKey('layers_exit_isolation_btn'),
                  onPressed: controller.exitIsolationMode,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    minimumSize: Size.zero,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 2,
                    ),
                  ),
                  child: Text(
                    strings.isolationExitButton,
                    style: TextStyle(fontSize: 10, color: cs.primary),
                  ),
                ),
            ],
          ),
          if (rows.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 110),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: rows.length,
                itemBuilder: (context, idx) {
                  final (layer, depth) = rows[idx];
                  final hasChildren =
                      layers.any((l) => l.parentLayerId == layer.id);
                  final isIsolated = controller.isolatedLayerId == layer.id;
                  return InkWell(
                    key: ValueKey('layer_row_${layer.id}'),
                    onDoubleTap: () =>
                        controller.enterIsolationMode(layerId: layer.id),
                    child: Container(
                      padding: EdgeInsets.fromLTRB(
                        4.0 + depth * 12.0,
                        2,
                        2,
                        2,
                      ),
                      color: isIsolated
                          ? cs.primaryContainer.withValues(alpha: 0.6)
                          : Colors.transparent,
                      child: Row(
                        children: [
                          Container(
                            width: 3,
                            height: 16,
                            margin: const EdgeInsets.only(right: 4),
                            decoration: BoxDecoration(
                              color: Color(layer.colorTagArgb),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          if (hasChildren)
                            InkWell(
                              onTap: () =>
                                  controller.toggleLayerExpanded(layer.id),
                              child: Icon(
                                layer.expanded
                                    ? Icons.expand_more_rounded
                                    : Icons.chevron_right_rounded,
                                size: 14,
                              ),
                            )
                          else
                            const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              layer.name,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: isIsolated
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          _MiniIconBtn(
                            icon: layer.visible
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            tooltip: layer.visible
                                ? strings.hideObjectTooltip
                                : strings.showObjectTooltip,
                            minWidth: 18,
                            onPressed: () =>
                                controller.toggleLayerVisibility(layer.id),
                          ),
                          _MiniIconBtn(
                            icon: layer.locked
                                ? Icons.lock_rounded
                                : Icons.lock_open_rounded,
                            tooltip: layer.locked
                                ? strings.unlockObjectTooltip
                                : strings.lockObjectTooltip,
                            minWidth: 18,
                            onPressed: () =>
                                controller.toggleLayerLock(layer.id),
                          ),
                          _MiniIconBtn(
                            icon: Icons.delete_outline_rounded,
                            tooltip: strings.deleteObjectTooltip,
                            color: cs.error,
                            minWidth: 18,
                            onPressed: () => controller.deleteLayer(layer.id),
                          ),
                        ],
                      ),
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

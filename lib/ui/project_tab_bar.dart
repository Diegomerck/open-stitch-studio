// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../studio/project_tab_manager.dart';
import 'app_settings.dart';

/// Compact 32 px Project Tab Bar allowing multiple open projects simultaneously,
/// displaying a dirty `*` indicator on unsaved tabs, close buttons, and a `+`
/// new-tab button.
class ProjectTabBar extends StatelessWidget {
  const ProjectTabBar({
    super.key,
    required this.manager,
    required this.onSelectTab,
    required this.onCloseTab,
    required this.onNewTab,
  });

  final ProjectTabManager manager;
  final ValueChanged<int> onSelectTab;
  final ValueChanged<int> onCloseTab;
  final VoidCallback onNewTab;

  @override
  Widget build(BuildContext context) {
    final s = AppSettingsScope.stringsOf(context);
    final cs = Theme.of(context).colorScheme;

    return Material(
      color: cs.surfaceContainerLow,
      child: Container(
        key: const ValueKey('project_tab_bar'),
        height: 32,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: cs.outlineVariant)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: ListenableBuilder(
          listenable: manager,
          builder: (context, _) {
            final tabs = manager.tabs;
            final activeIdx = manager.activeIndex;

            return Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < tabs.length; i++) ...[
                          _TabPill(
                            tab: tabs[i],
                            title: tabs[i].displayTitle(s),
                            selected: i == activeIdx,
                            closeTooltip: s.closeTabTooltip,
                            onTap: () => onSelectTab(i),
                            onClose: () => onCloseTab(i),
                          ),
                          const SizedBox(width: 4),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  key: const ValueKey('new_tab_button'),
                  tooltip: s.newTabTooltip,
                  onPressed: onNewTab,
                  icon: const Icon(Icons.add_rounded, size: 17),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 26,
                    minHeight: 26,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    required this.tab,
    required this.title,
    required this.selected,
    required this.closeTooltip,
    required this.onTap,
    required this.onClose,
  });

  final ProjectTab tab;
  final String title;
  final bool selected;
  final String closeTooltip;
  final VoidCallback onTap;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final label = tab.isDirty ? '$title *' : title;
    final bg = selected ? cs.surface : Colors.transparent;
    final borderColor = selected ? cs.primary : cs.outlineVariant;
    final fg = selected ? cs.onSurface : cs.onSurfaceVariant;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(6),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: ValueKey('project_tab_${tab.id}'),
        onTap: onTap,
        child: Container(
          height: 26,
          constraints: const BoxConstraints(minWidth: 88, maxWidth: 210),
          padding: const EdgeInsets.only(left: 8, right: 2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: borderColor,
              width: selected ? 1.2 : 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                tab.isDirty
                    ? Icons.edit_note_rounded
                    : Icons.insert_drive_file_outlined,
                size: 13,
                color: selected ? cs.primary : cs.onSurfaceVariant,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: fg,
                  ),
                ),
              ),
              const SizedBox(width: 2),
              IconButton(
                key: ValueKey('close_tab_${tab.id}'),
                tooltip: closeTooltip,
                onPressed: onClose,
                icon: Icon(Icons.close_rounded, size: 13, color: fg),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(
                  minWidth: 20,
                  minHeight: 20,
                ),
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

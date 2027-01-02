// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import '../models/machine_preset.dart';
import 'app_settings.dart';

/// Reusable embroidery machine preset selector with an optional Custom Hoops
/// Manager used in Settings (`compact == false`).
class MachinePresetSelector extends StatelessWidget {
  const MachinePresetSelector({
    super.key,
    this.compact = false,
  });

  final bool compact;

  Future<void> _openHoopDialog(
    BuildContext context,
    AppSettingsController controller,
    AppStrings s, {
    CustomHoopPreset? editing,
  }) async {
    final result = await showDialog<({String name, double widthMm, double heightMm})>(
      context: context,
      builder: (_) => _CustomHoopDialog(strings: s, editing: editing),
    );
    if (result == null) return;
    if (editing == null) {
      await controller.addCustomHoop(
        name: result.name,
        widthMm: result.widthMm,
        heightMm: result.heightMm,
      );
    } else {
      await controller.updateCustomHoop(
        editing.id,
        name: result.name,
        widthMm: result.widthMm,
        heightMm: result.heightMm,
      );
    }
  }

  Future<void> _confirmDeleteHoop(
    BuildContext context,
    AppSettingsController controller,
    AppStrings s,
    CustomHoopPreset hoop,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.customHoopDeleteConfirmTitle),
        content: Text(s.customHoopDeleteConfirmBody(hoop.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.actionCancel),
          ),
          FilledButton(
            key: const ValueKey('custom_hoop_delete_confirm_button'),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.menuDelete),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await controller.deleteCustomHoop(hoop.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppSettingsScope.of(context);
    final s = controller.strings;
    final preset = controller.machinePreset;
    final available = controller.availableMachinePresets;
    final customHoops = controller.customHoops;
    final cs = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InputDecorator(
          decoration: InputDecoration(
            labelText: s.machineLabel,
            border: const OutlineInputBorder(),
            isDense: compact,
            contentPadding: EdgeInsets.symmetric(
              horizontal: 12,
              vertical: compact ? 8 : 12,
            ),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: preset.id,
              isExpanded: true,
              isDense: true,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: cs.onSurface,
                    fontWeight: FontWeight.w500,
                  ),
              items: [
                for (final option in available)
                  DropdownMenuItem<String>(
                    value: option.id,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            s.machinePresetDisplayName(option),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (option.id != MachinePresets.customId) ...[
                          const SizedBox(width: 8),
                          Text(
                            '${option.hoopWidthMm.toInt()} × ${option.hoopHeightMm.toInt()} mm',
                            style: TextStyle(
                              fontSize: 11,
                              color: cs.onSurfaceVariant,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
              onChanged: (nextId) {
                if (nextId != null) {
                  controller.setMachinePresetId(nextId);
                }
              },
            ),
          ),
        ),
        SizedBox(height: compact ? 8 : 12),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _SpecPill(
              icon: Icons.crop_square_rounded,
              label:
                  '${preset.hoopWidthMm.toInt()} × ${preset.hoopHeightMm.toInt()} mm',
            ),
            _SpecPill(
              icon: Icons.file_present_rounded,
              label:
                  '${preset.exportFormat.toUpperCase()} (${preset.exportFormatVersion})',
            ),
            _SpecPill(
              icon: Icons.palette_outlined,
              label: preset.paletteName,
            ),
            _SpecPill(
              icon: Icons.straighten_rounded,
              label:
                  '${s.maxStitchLimitLabel} ≤ ${preset.maxStitchLengthMm.toStringAsFixed(0)} mm',
            ),
          ],
        ),
        if (preset.id == MachinePresets.customId) ...[
          SizedBox(height: compact ? 10 : 14),
          _HoopSliderRow(
            label: s.hoopWidthLabel,
            valueMm: preset.hoopWidthMm,
            onChanged: (v) => controller.setCustomHoopSize(widthMm: v),
          ),
          const SizedBox(height: 6),
          _HoopSliderRow(
            label: s.hoopHeightLabel,
            valueMm: preset.hoopHeightMm,
            onChanged: (v) => controller.setCustomHoopSize(heightMm: v),
          ),
        ],
        if (!compact) ...[
          const SizedBox(height: 16),
          Divider(height: 1, color: cs.outlineVariant),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  s.customHoopsTitle,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
              OutlinedButton.icon(
                key: const ValueKey('add_custom_hoop_button'),
                onPressed: () => _openHoopDialog(context, controller, s),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: Text(
                  s.addCustomHoopButton,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (customHoops.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: cs.surfaceContainer,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: cs.outlineVariant),
              ),
              child: Text(
                s.customHoopsEmptyHint,
                style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
              ),
            )
          else
            Container(
              decoration: BoxDecoration(
                color: cs.surfaceContainer,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: cs.outlineVariant),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < customHoops.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: cs.outlineVariant),
                    InkWell(
                      onTap: () =>
                          controller.setMachinePresetId(customHoops[i].id),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              preset.id == customHoops[i].id
                                  ? Icons.check_circle_rounded
                                  : Icons.circle_outlined,
                              size: 17,
                              color: preset.id == customHoops[i].id
                                  ? cs.primary
                                  : cs.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                customHoops[i].name,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              '${customHoops[i].widthMm.toInt()} × ${customHoops[i].heightMm.toInt()} mm',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              key: ValueKey(
                                'edit_custom_hoop_${customHoops[i].id}',
                              ),
                              tooltip: s.editCustomHoopTooltip,
                              icon: const Icon(Icons.edit_outlined, size: 16),
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              onPressed: () => _openHoopDialog(
                                context,
                                controller,
                                s,
                                editing: customHoops[i],
                              ),
                            ),
                            IconButton(
                              key: ValueKey(
                                'delete_custom_hoop_${customHoops[i].id}',
                              ),
                              tooltip: s.deleteCustomHoopTooltip,
                              icon: Icon(
                                Icons.delete_outline_rounded,
                                size: 16,
                                color: cs.error,
                              ),
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              onPressed: () => _confirmDeleteHoop(
                                context,
                                controller,
                                s,
                                customHoops[i],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class _CustomHoopDialog extends StatefulWidget {
  const _CustomHoopDialog({
    required this.strings,
    this.editing,
  });

  final AppStrings strings;
  final CustomHoopPreset? editing;

  @override
  State<_CustomHoopDialog> createState() => _CustomHoopDialogState();
}

class _CustomHoopDialogState extends State<_CustomHoopDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _widthCtrl;
  late final TextEditingController _heightCtrl;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.editing?.name ?? '');
    _widthCtrl = TextEditingController(
      text: widget.editing != null
          ? widget.editing!.widthMm.toInt().toString()
          : '150',
    );
    _heightCtrl = TextEditingController(
      text: widget.editing != null
          ? widget.editing!.heightMm.toInt().toString()
          : '150',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _widthCtrl.dispose();
    _heightCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    return AlertDialog(
      key: const ValueKey('custom_hoop_dialog'),
      title: Text(
        widget.editing == null
            ? s.customHoopDialogAddTitle
            : s.customHoopDialogEditTitle,
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              key: const ValueKey('custom_hoop_name_field'),
              controller: _nameCtrl,
              decoration: InputDecoration(
                labelText: s.customHoopNameLabel,
                hintText: s.customHoopNameHint,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('custom_hoop_width_field'),
                    controller: _widthCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: s.customHoopWidthMmLabel,
                      suffixText: 'mm',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    key: const ValueKey('custom_hoop_height_field'),
                    controller: _heightCtrl,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: s.customHoopHeightMmLabel,
                      suffixText: 'mm',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            if (_errorText != null) ...[
              const SizedBox(height: 8),
              Text(
                _errorText!,
                style: TextStyle(
                  fontSize: 11.5,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.actionCancel),
        ),
        FilledButton(
          key: const ValueKey('custom_hoop_save_button'),
          onPressed: () {
            final name = _nameCtrl.text.trim();
            final w = double.tryParse(_widthCtrl.text.replaceAll(',', '.'));
            final h = double.tryParse(_heightCtrl.text.replaceAll(',', '.'));
            if (name.isEmpty ||
                w == null ||
                h == null ||
                w < 40.0 ||
                w > 360.0 ||
                h < 40.0 ||
                h > 360.0) {
              setState(() => _errorText = s.customHoopValidationError);
              return;
            }
            Navigator.of(context).pop((name: name, widthMm: w, heightMm: h));
          },
          child: Text(s.actionSave),
        ),
      ],
    );
  }
}

class _SpecPill extends StatelessWidget {
  const _SpecPill({
    required this.icon,
    required this.label,
  });

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.85),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: cs.primary),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _HoopSliderRow extends StatelessWidget {
  const _HoopSliderRow({
    required this.label,
    required this.valueMm,
    required this.onChanged,
  });

  final String label;
  final double valueMm;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
            ),
            Text(
              '${valueMm.toInt()} mm',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: cs.primary,
              ),
            ),
          ],
        ),
        Slider(
          value: valueMm.clamp(40.0, 360.0),
          min: 40.0,
          max: 360.0,
          divisions: 64,
          onChanged: onChanged,
        ),
      ],
    );
  }
}

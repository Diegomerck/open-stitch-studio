// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../models/machine_preset.dart';
import 'app_settings.dart';

/// Reusable embroidery machine preset selector used in both Step 1 (Import)
/// and Settings.
class MachinePresetSelector extends StatelessWidget {
  const MachinePresetSelector({
    super.key,
    this.compact = false,
  });

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final controller = AppSettingsScope.of(context);
    final s = controller.strings;
    final preset = controller.machinePreset;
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
                for (final option in MachinePresets.all)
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
                        if (!option.isCustom) ...[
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
        if (preset.isCustom) ...[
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

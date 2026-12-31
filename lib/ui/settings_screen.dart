// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import 'app_settings.dart';
import 'machine_preset_selector.dart';

/// Settings screen allowing users to switch interface language and appearance
/// mode with automatic local persistence.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.onBack,
  });

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final controller = AppSettingsScope.of(context);
    final s = controller.strings;
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.settings_rounded,
                      size: 22,
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.settingsTitle,
                          style: tt.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          s.settingsSubtitle,
                          style: tt.bodyMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  OutlinedButton.icon(
                    onPressed: onBack,
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    label: Text(s.backToEditor),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // Language card
              _SettingsCard(
                icon: Icons.translate_rounded,
                title: s.languageTitle,
                subtitle: s.languageSubtitle,
                child: SegmentedButton<AppLanguage>(
                  showSelectedIcon: true,
                  segments: [
                    ButtonSegment<AppLanguage>(
                      value: AppLanguage.es,
                      label: Text(s.languageSpanish),
                      icon: const Icon(Icons.language_rounded, size: 18),
                    ),
                    ButtonSegment<AppLanguage>(
                      value: AppLanguage.en,
                      label: Text(s.languageEnglish),
                      icon: const Icon(Icons.language_rounded, size: 18),
                    ),
                  ],
                  selected: {controller.language},
                  onSelectionChanged: (set) {
                    controller.setLanguage(set.first);
                  },
                ),
              ),
              const SizedBox(height: 16),

              // Appearance card
              _SettingsCard(
                icon: Icons.contrast_rounded,
                title: s.appearanceTitle,
                subtitle: s.appearanceSubtitle,
                child: SegmentedButton<ThemeMode>(
                  showSelectedIcon: true,
                  segments: [
                    ButtonSegment<ThemeMode>(
                      value: ThemeMode.dark,
                      label: Text(s.themeDark),
                      icon: const Icon(Icons.dark_mode_rounded, size: 18),
                    ),
                    ButtonSegment<ThemeMode>(
                      value: ThemeMode.light,
                      label: Text(s.themeLight),
                      icon: const Icon(Icons.light_mode_rounded, size: 18),
                    ),
                  ],
                  selected: {controller.themeMode},
                  onSelectionChanged: (set) {
                    controller.setThemeMode(set.first);
                  },
                ),
              ),
              const SizedBox(height: 16),

              // Machine preset card
              _SettingsCard(
                icon: Icons.precision_manufacturing_rounded,
                title: s.machinePresetTitle,
                subtitle: s.machinePresetSubtitle,
                child: const MachinePresetSelector(),
              ),
              const SizedBox(height: 20),

              // Persistence footer note
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.save_outlined,
                    size: 16,
                    color: cs.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      s.settingsSavedNote,
                      style: tt.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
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
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icon, size: 20, color: cs.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: tt.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: tt.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }
}

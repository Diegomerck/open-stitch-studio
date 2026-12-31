// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'studio/startup_file_loader.dart';
import 'studio/studio_engine.dart';
import 'ui/app_settings.dart';
import 'ui/studio_screen.dart';

void main(List<String> args) {
  final initialProjectPath = extractStartupProjectPath(args);
  runApp(OpenStitchStudioApp(initialProjectPath: initialProjectPath));
}

/// Builds the clean, high-contrast Light Mode theme for Open Stitch Studio.
ThemeData buildLightTheme() {
  final lightScheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF0D9488),
    brightness: Brightness.light,
  ).copyWith(
    primary: const Color(0xFF0D9488),
    onPrimary: Colors.white,
    primaryContainer: const Color(0xFFCCFBF1),
    onPrimaryContainer: const Color(0xFF115E59),
    surface: const Color(0xFFFFFFFF),
    surfaceContainerLow: const Color(0xFFFFFFFF),
    surfaceContainer: const Color(0xFFF8FAFC),
    surfaceContainerHigh: const Color(0xFFE2E8F0),
    onSurface: const Color(0xFF0F172A),
    onSurfaceVariant: const Color(0xFF475569),
    outline: const Color(0xFF94A3B8),
    outlineVariant: const Color(0xFFCBD5E1),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: lightScheme,
    scaffoldBackgroundColor: const Color(0xFFF1F5F9),
    appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xFFFFFFFF),
      foregroundColor: Color(0xFF0F172A),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    dividerTheme: const DividerThemeData(
      color: Color(0xFFE2E8F0),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: Color(0xFF0D9488),
      inactiveTrackColor: Color(0xFFCBD5E1),
      thumbColor: Color(0xFF0D9488),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return Colors.white;
        return const Color(0xFF64748B);
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return const Color(0xFF0D9488);
        }
        return const Color(0xFFE2E8F0);
      }),
      trackOutlineColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return Colors.transparent;
        return const Color(0xFF64748B);
      }),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: WidgetStateProperty.all(
          const BorderSide(color: Color(0xFF94A3B8)),
        ),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const Color(0xFFCCFBF1);
          }
          return const Color(0xFFFFFFFF);
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const Color(0xFF115E59);
          }
          return const Color(0xFF0F172A);
        }),
      ),
    ),
  );
}

/// Builds the lifted, higher-contrast Dark Mode theme for Open Stitch Studio.
ThemeData buildDarkTheme() {
  final darkScheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF14B8A6),
    brightness: Brightness.dark,
  ).copyWith(
    primary: const Color(0xFF2DD4BF),
    onPrimary: const Color(0xFF042F2E),
    primaryContainer: const Color(0xFF134E4A),
    onPrimaryContainer: const Color(0xFFCCFBF1),
    surface: const Color(0xFF141C24),
    surfaceContainerLow: const Color(0xFF18222C),
    surfaceContainer: const Color(0xFF1F2B37),
    surfaceContainerHigh: const Color(0xFF273545),
    surfaceContainerHighest: const Color(0xFF314256),
    onSurface: const Color(0xFFF1F5F9),
    onSurfaceVariant: const Color(0xFFB6C4D4),
    outline: const Color(0xFF647A91),
    outlineVariant: const Color(0xFF3B4D61),
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: darkScheme,
    scaffoldBackgroundColor: const Color(0xFF0D1218),
    appBarTheme: const AppBarTheme(
      backgroundColor: Color(0xFF141C24),
      foregroundColor: Color(0xFFF1F5F9),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),
    dividerTheme: const DividerThemeData(
      color: Color(0xFF334354),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: Color(0xFF2DD4BF),
      inactiveTrackColor: Color(0xFF3E5266),
      thumbColor: Color(0xFF2DD4BF),
      inactiveTickMarkColor: Color(0xFF647A91),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return const Color(0xFF042F2E);
        }
        return const Color(0xFFCBD5E1);
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return const Color(0xFF14B8A6);
        }
        return const Color(0xFF2A3948);
      }),
      trackOutlineColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return Colors.transparent;
        return const Color(0xFF6B8299);
      }),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: WidgetStateProperty.all(
          const BorderSide(color: Color(0xFF4B6075)),
        ),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const Color(0xFF134E4A);
          }
          return const Color(0xFF1F2B37);
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const Color(0xFFCCFBF1);
          }
          return const Color(0xFFD6E2EE);
        }),
      ),
    ),
  );
}

/// Root widget for Open Stitch Studio.
class OpenStitchStudioApp extends StatefulWidget {
  const OpenStitchStudioApp({
    super.key,
    this.controller,
    this.engine,
    this.initialProjectPath,
    this.startupFileReader,
  });

  final AppSettingsController? controller;
  final StudioEngine? engine;
  final String? initialProjectPath;
  final Future<String> Function(String path)? startupFileReader;

  @override
  State<OpenStitchStudioApp> createState() => _OpenStitchStudioAppState();
}

class _OpenStitchStudioAppState extends State<OpenStitchStudioApp> {
  late final AppSettingsController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? AppSettingsController();
    if (_ownsController) {
      _controller.load();
    }
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppSettingsScope(
      controller: _controller,
      child: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) {
          return MaterialApp(
            title: 'Open Stitch Studio',
            debugShowCheckedModeBanner: false,
            theme: buildLightTheme(),
            darkTheme: buildDarkTheme(),
            themeMode: _controller.themeMode,
            home: StudioScreen(
              engine: widget.engine,
              initialProjectPath: widget.initialProjectPath,
              startupFileReader: widget.startupFileReader,
            ),
          );
        },
      ),
    );
  }
}

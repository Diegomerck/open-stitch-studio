import 'package:flutter/material.dart';

import 'ui/home_screen.dart';

void main() {
  runApp(const OpenStitchStudioApp());
}

/// Root widget for Open Stitch Studio.
class OpenStitchStudioApp extends StatelessWidget {
  const OpenStitchStudioApp({super.key});

  @override
  Widget build(BuildContext context) {
    final darkScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF14B8A6),
      brightness: Brightness.dark,
    );

    return MaterialApp(
      title: 'Open Stitch Studio',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: darkScheme,
        scaffoldBackgroundColor: const Color(0xFF0B0F14),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF11171F),
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
      ),
      home: const HomeScreen(),
    );
  }
}

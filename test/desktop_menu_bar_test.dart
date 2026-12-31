// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_stitch_studio/l10n/app_strings.dart';
import 'package:open_stitch_studio/main.dart';
import 'package:open_stitch_studio/studio/studio_controller.dart';
import 'package:open_stitch_studio/studio/studio_models.dart';
import 'package:open_stitch_studio/ui/app_settings.dart';
import 'package:open_stitch_studio/ui/inspector_panel.dart';
import 'package:open_stitch_studio/ui/sequence_panel.dart';
import 'package:open_stitch_studio/ui/studio_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_studio_engine.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Future<({StudioController ctrl, AppSettingsController settings, FakeStudioEngine engine})>
      pumpStudio(
    WidgetTester tester, {
    AppLanguage language = AppLanguage.es,
    Size windowSize = const Size(1280, 720),
    VoidCallback? onExit,
  }) async {
    tester.view.physicalSize = windowSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final engine = FakeStudioEngine();
    final ctrl = StudioController(engine: engine);
    final settings = AppSettingsController(
      initialLanguage: language,
      initialThemeMode: ThemeMode.dark,
    );
    addTearDown(ctrl.dispose);
    addTearDown(settings.dispose);

    await tester.pumpWidget(
      AppSettingsScope(
        controller: settings,
        child: ListenableBuilder(
          listenable: settings,
          builder: (context, _) => MaterialApp(
            theme: buildLightTheme(),
            darkTheme: buildDarkTheme(),
            themeMode: settings.themeMode,
            home: StudioScreen(
              controller: ctrl,
              onExit: onExit,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (ctrl: ctrl, settings: settings, engine: engine);
  }

  for (final lang in AppLanguage.values) {
    testWidgets(
      'all top-level menus open cleanly in ${lang.name.toUpperCase()} with no overflow at 1024x680',
      (tester) async {
        final s = AppStrings.forLanguage(lang);
        await pumpStudio(
          tester,
          language: lang,
          windowSize: const Size(1024, 680),
        );
        expect(tester.takeException(), isNull);

        final menuChecks = <(String, String)>[
          ('menu_file', s.menuNewProject),
          ('menu_edit', s.menuUndo),
          ('menu_view', s.menuToggleGrid),
          ('menu_object', s.menuGroup),
          ('menu_stitch', s.menuAutoroute),
          ('menu_window', s.menuSequencePanel),
          ('menu_help', s.menuKeyboardShortcuts),
        ];

        for (final (keyName, expectedText) in menuChecks) {
          await tester.tap(find.byKey(ValueKey(keyName)));
          await tester.pumpAndSettle();
          expect(find.text(expectedText), findsOneWidget);
          expect(tester.takeException(), isNull);
          // Close menu by tapping the top-level menu again.
          await tester.tap(find.byKey(ValueKey(keyName)));
          await tester.pumpAndSettle();
        }
      },
    );

    testWidgets(
      'zero layout overflow at 900x650 in ${lang.name.toUpperCase()}',
      (tester) async {
        await pumpStudio(
          tester,
          language: lang,
          windowSize: const Size(900, 650),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('menu disabled states track document and selection state', (tester) async {
    final env = await pumpStudio(tester, language: AppLanguage.en);
    final ctrl = env.ctrl;

    // Empty state: Save, Undo, Redo, Duplicate, Delete disabled.
    await tester.tap(find.byKey(const ValueKey('menu_file')));
    await tester.pumpAndSettle();
    final saveBtn = tester.widget<MenuItemButton>(
      find.byKey(const ValueKey('menu_file_save')),
    );
    expect(saveBtn.onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('menu_file')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('menu_edit')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<MenuItemButton>(find.byKey(const ValueKey('menu_edit_undo')))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<MenuItemButton>(
            find.byKey(const ValueKey('menu_edit_duplicate')),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<MenuItemButton>(
            find.byKey(const ValueKey('menu_edit_delete')),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.byKey(const ValueKey('menu_edit')));
    await tester.pumpAndSettle();

    // Load sample (2 closed shapes). Select 1 -> Duplicate/Delete enabled, Booleans disabled.
    await ctrl.loadBuiltInSample();
    await tester.pumpAndSettle();
    ctrl.selectObject(ctrl.activeItems.first.id);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('menu_edit')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<MenuItemButton>(
            find.byKey(const ValueKey('menu_edit_duplicate')),
          )
          .onPressed,
      isNotNull,
    );
    expect(
      tester
          .widget<MenuItemButton>(
            find.byKey(const ValueKey('menu_edit_delete')),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.byKey(const ValueKey('menu_edit')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('menu_object')));
    await tester.pumpAndSettle();
    final boolSub1 = tester.widget<SubmenuButton>(
      find.byKey(const ValueKey('menu_object_booleans')),
    );
    expect(boolSub1.menuChildren, isEmpty);
    await tester.tap(find.byKey(const ValueKey('menu_object')));
    await tester.pumpAndSettle();

    // Select both closed shapes -> Booleans enabled.
    ctrl.selectAllActiveObjects();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu_object')));
    await tester.pumpAndSettle();
    final boolSub2 = tester.widget<SubmenuButton>(
      find.byKey(const ValueKey('menu_object_booleans')),
    );
    expect(boolSub2.menuChildren, isNotEmpty);
  });

  testWidgets('menu actions mutate Edit, View, Stitch, Window, and Help state', (tester) async {
    var exited = false;
    final env = await pumpStudio(
      tester,
      language: AppLanguage.en,
      onExit: () => exited = true,
    );
    final ctrl = env.ctrl;
    final s = AppStrings.en;

    await ctrl.loadBuiltInSample();
    await tester.pumpAndSettle();
    final initialCount = ctrl.activeItems.length;

    // Edit -> Select All
    await tester.tap(find.byKey(const ValueKey('menu_edit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu_edit_select_all')));
    await tester.pumpAndSettle();
    expect(ctrl.selectedObjectIds.length, initialCount);

    // Edit -> Duplicate
    await tester.tap(find.byKey(const ValueKey('menu_edit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu_edit_duplicate')));
    await tester.pumpAndSettle();
    expect(ctrl.activeItems.length, initialCount * 2);

    // Edit -> Undo restores count
    await tester.tap(find.byKey(const ValueKey('menu_edit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu_edit_undo')));
    await tester.pumpAndSettle();
    expect(ctrl.activeItems.length, initialCount);

    // View -> Toggle Rulers & Grid & Simulator
    expect(ctrl.showRulers, isTrue);
    await tester.tap(find.byKey(const ValueKey('menu_view')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu_view_rulers')));
    await tester.pumpAndSettle();
    expect(ctrl.showRulers, isFalse);

    await tester.tap(find.byKey(const ValueKey('menu_view')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu_view_simulator')));
    await tester.pumpAndSettle();
    expect(ctrl.simulatorVisible, isTrue);

    // Stitch -> Quick Angle 90° & Mode Switch to Vector
    ctrl.selectAllActiveObjects();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu_stitch')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu_stitch_angles')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu_stitch_angle_90')));
    await tester.pumpAndSettle();
    expect(
      ctrl.selectedItems.every((i) => (i.baseObject.params.angleDeg - 90.0).abs() < 1e-4),
      isTrue,
    );

    await tester.tap(find.byKey(const ValueKey('menu_stitch')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu_stitch_mode_vector')));
    await tester.pumpAndSettle();
    expect(ctrl.workspaceMode, StudioWorkspaceMode.vector);

    // Window -> Hide Sequence & Properties, then Reset Layout
    expect(find.byType(SequencePanel), findsOneWidget);
    expect(find.byType(InspectorPanel), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('menu_window')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu_window_sequence')));
    await tester.pumpAndSettle();
    expect(find.byType(SequencePanel), findsNothing);
    expect(find.byType(InspectorPanel), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('menu_window')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu_window_properties')));
    await tester.pumpAndSettle();
    expect(find.byType(InspectorPanel), findsNothing);

    await tester.tap(find.byKey(const ValueKey('menu_window')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu_window_reset_layout')));
    await tester.pumpAndSettle();
    expect(find.byType(SequencePanel), findsOneWidget);
    expect(find.byType(InspectorPanel), findsOneWidget);

    // Help -> Shortcuts dialog
    await tester.tap(find.byKey(const ValueKey('menu_help')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu_help_shortcuts')));
    await tester.pumpAndSettle();
    expect(find.text(s.shortcutsDialogTitle), findsOneWidget);
    await tester.tap(find.text(s.closeButton));
    await tester.pumpAndSettle();

    // Help -> About dialog displays v0.8.5
    await tester.tap(find.byKey(const ValueKey('menu_help')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu_help_about')));
    await tester.pumpAndSettle();
    expect(find.text(s.aboutVersionLabel), findsOneWidget);
    expect(find.textContaining('v0.8.5'), findsOneWidget);
    await tester.tap(find.text(s.closeButton));
    await tester.pumpAndSettle();

    // File -> Exit intercepts dirty document with Save / Don't Save / Cancel
    await tester.tap(find.byKey(const ValueKey('menu_file')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('menu_file_exit')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('confirm_unsaved_dialog')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirm_unsaved_dont_save')));
    await tester.pumpAndSettle();
    expect(exited, isTrue);
  });
}

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_stitch_studio/main.dart';
import 'package:open_stitch_studio/models/machine_preset.dart';
import 'package:open_stitch_studio/ui/app_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('CustomHoopPreset pure-Dart model & persistence', () {
    test('JSON round-trips and MachinePresets.resolve honors customHoops', () {
      final list = [
        CustomHoopPreset(
          id: 'custom_hoop_1',
          name: 'Gorra Pro',
          widthMm: 150,
          heightMm: 80,
        ),
        CustomHoopPreset(
          id: 'custom_hoop_2',
          name: 'Clamped',
          widthMm: 999,
          heightMm: 10,
        ),
      ];
      final encoded = encodeCustomHoopsJson(list);
      final decoded = decodeCustomHoopsJson(encoded);
      expect(decoded.length, 2);
      expect(decoded[0], list[0]);
      expect(decoded[1].widthMm, 360.0);
      expect(decoded[1].heightMm, 40.0);

      final resolved = MachinePresets.resolve(
        'custom_hoop_1',
        customHoops: decoded,
      );
      expect(resolved.id, 'custom_hoop_1');
      expect(resolved.name, 'Gorra Pro');
      expect(resolved.hoopWidthMm, 150.0);
      expect(resolved.hoopHeightMm, 80.0);
      expect(resolved.isCustom, isTrue);

      // Corrupt JSON fails gracefully.
      expect(decodeCustomHoopsJson('{not-json'), isEmpty);
    });

    test('AppSettingsController persists add/edit/delete and falls back on deleting active hoop', () async {
      final ctrl = AppSettingsController();
      await ctrl.load();
      expect(ctrl.customHoops, isEmpty);

      final created = await ctrl.addCustomHoop(
        name: 'Bolsillo',
        widthMm: 75,
        heightMm: 90,
      );
      expect(ctrl.machinePreset.id, created.id);
      expect(ctrl.machinePreset.name, 'Bolsillo');

      // Reload from SharedPreferences.
      final reloaded = AppSettingsController();
      await reloaded.load();
      expect(reloaded.customHoops.length, 1);
      expect(reloaded.machinePreset.id, created.id);
      expect(reloaded.machinePreset.hoopWidthMm, 75.0);

      await reloaded.updateCustomHoop(
        created.id,
        name: 'Bolsillo XL',
        widthMm: 110,
        heightMm: 120,
      );
      expect(reloaded.machinePreset.name, 'Bolsillo XL');
      expect(reloaded.machinePreset.hoopWidthMm, 110.0);

      await reloaded.deleteCustomHoop(created.id);
      expect(reloaded.customHoops, isEmpty);
      expect(reloaded.machinePreset, MachinePresets.brotherSe600);

      ctrl.dispose();
      reloaded.dispose();
    });
  });

  testWidgets('Settings modal supports adding, editing, and deleting named custom hoops', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final settings = AppSettingsController();
    addTearDown(settings.dispose);

    await tester.pumpWidget(OpenStitchStudioApp(controller: settings));
    await tester.pumpAndSettle();

    // Open Settings modal.
    await tester.tap(find.byTooltip('Configuración'));
    await tester.pumpAndSettle();

    // Add a custom hoop: "Gorra Pro" 150 x 80.
    final addBtn = find.byKey(const ValueKey('add_custom_hoop_button'));
    await tester.ensureVisible(addBtn);
    await tester.tap(addBtn);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('custom_hoop_name_field')),
      'Gorra Pro',
    );
    await tester.enterText(
      find.byKey(const ValueKey('custom_hoop_width_field')),
      '150',
    );
    await tester.enterText(
      find.byKey(const ValueKey('custom_hoop_height_field')),
      '80',
    );
    await tester.tap(find.byKey(const ValueKey('custom_hoop_save_button')));
    await tester.pumpAndSettle();

    expect(settings.customHoops.length, 1);
    final hoopId = settings.customHoops.first.id;
    expect(settings.machinePreset.name, 'Gorra Pro');
    expect(find.text('150 × 80 mm'), findsWidgets);

    // Edit it to "Gorra Ancha" 160 x 90.
    await tester.tap(find.byKey(ValueKey('edit_custom_hoop_$hoopId')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('custom_hoop_name_field')),
      'Gorra Ancha',
    );
    await tester.enterText(
      find.byKey(const ValueKey('custom_hoop_width_field')),
      '160',
    );
    await tester.enterText(
      find.byKey(const ValueKey('custom_hoop_height_field')),
      '90',
    );
    await tester.tap(find.byKey(const ValueKey('custom_hoop_save_button')));
    await tester.pumpAndSettle();

    expect(settings.machinePreset.name, 'Gorra Ancha');
    expect(settings.machinePreset.hoopWidthMm, 160.0);

    // Return to editor and confirm TopMenuBar & StatusBar reflect it.
    final backBtn = find.text('Volver al editor');
    await tester.ensureVisible(backBtn);
    await tester.pumpAndSettle();
    await tester.tap(backBtn);
    await tester.pumpAndSettle();
    expect(find.textContaining('Gorra Ancha'), findsWidgets);
    expect(find.textContaining('160×90 mm'), findsWidgets);

    // Re-open Settings and delete the custom hoop -> falls back to Brother SE600.
    await tester.tap(find.byTooltip('Configuración'));
    await tester.pumpAndSettle();
    final delBtn = find.byKey(ValueKey('delete_custom_hoop_$hoopId'));
    await tester.ensureVisible(delBtn);
    await tester.tap(delBtn);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('custom_hoop_delete_confirm_button')),
    );
    await tester.pumpAndSettle();

    expect(settings.customHoops, isEmpty);
    expect(settings.machinePreset, MachinePresets.brotherSe600);
  });
}

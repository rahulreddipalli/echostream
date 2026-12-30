import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:echostream/demo_settings.dart';
import 'package:echostream/demo_settings_inventory.dart';
import 'package:echostream/refresh_rate_control.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> row(List<Map<String, dynamic>> pages, String key) => [
      for (final page in pages) ...[
        ...(page['basic'] as List),
        ...(page['advanced'] as List)
      ],
    ].firstWhere((item) => item['key'] == key) as Map<String, dynamic>;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('demo inventory and sparse per-game values share the existing store',
      () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = DemoSettings();
    final global = DemoSettingsInventory(preferences);
    final a = DemoSettingsInventory(preferences, game: 'a');
    final b = DemoSettingsInventory(preferences, game: 'b');
    final globalPages = await global.snapshot();
    expect(globalPages.map((page) => page['id']), [
      'video',
      'performance',
      'audio',
      'controller',
      'input',
      'host',
      'interface',
      'diagnostics',
    ]);
    final gamePages = await a.snapshot();
    expect(gamePages.map((page) => page['id']),
        ['video', 'performance', 'audio', 'controller', 'input']);
    expect(() => row(globalPages, 'checkbox_show_onscreen_controls'),
        throwsStateError);
    expect(() => row(gamePages, 'checkbox_usb_driver'), throwsStateError);
    expect(() => row(globalPages, 'checkbox_flip_face_buttons'),
        throwsStateError);
    expect(() => row(gamePages, 'checkbox_flip_face_buttons'),
        throwsStateError);
    expect(() => row(globalPages, 'checkbox_gamepad_touchpad_as_mouse'),
        throwsStateError);
    expect(() => row(gamePages, 'checkbox_gamepad_touchpad_as_mouse'),
        throwsStateError);
    expect(() => row(globalPages, 'echo_button_0'), throwsStateError);
    expect(() => row(gamePages, 'echo_button_0'), throwsStateError);
    expect(() => row(gamePages, 'checkbox_host_audio'), throwsStateError);
    expect(
        row(gamePages, 'checkbox_mouse_local_cursor')['overridden'], isFalse);
    await a.change('checkbox_mouse_local_cursor', false);
    await global.change('checkbox_mouse_local_cursor', true);
    expect(row(await a.snapshot(), 'checkbox_mouse_local_cursor')['value'],
        isFalse);
    expect(row(await b.snapshot(), 'checkbox_mouse_local_cursor')['value'],
        isTrue);
    await a.change('list_audio_config', '51');
    await b.change('list_audio_config', '71');
    await a.change('custom_refresh_rate', '59.94');
    await global.change('custom_refresh_rate', '72');
    expect(row(await a.snapshot(), 'list_audio_config')['value'], '51');
    expect(row(await b.snapshot(), 'list_audio_config')['value'], '71');
    expect(row(await a.snapshot(), 'list_fps')['value'], '59.94');
    expect(row(await b.snapshot(), 'list_fps')['value'], '72');
    const rumble = 'checkbox_enable_rumble';
    expect(row(globalPages, rumble)['value'], 'controller');
    await global.change('checkbox_vibrate_fallback', true);
    expect(row(await a.snapshot(), rumble)['value'], 'device');
    await a.change(rumble, 'off');
    expect(row(await a.snapshot(), rumble)['value'], 'off');
    expect(row(await b.snapshot(), rumble)['value'], 'device');
    await global.change('list_audio_config', '2');
    final reset = await a.reset();
    expect(row(reset, rumble)['value'], 'device');
    expect(row(reset, rumble)['overridden'], isFalse);
    expect(row(reset, 'list_audio_config')['value'], '2');
    expect(row(reset, 'list_fps')['value'], '72');
    expect(row(reset, 'checkbox_mouse_local_cursor')['overridden'], isFalse);
    expect(await preferences.read('game.a.refreshRate'), isNull);
    expect(await preferences.read('game.b.list_audio_config'), '71');
  });

  testWidgets(
      'refresh-rate presets and manual decimals save with independent validation',
      (tester) async {
    final writes = <String>[];
    var saved = '144';
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: StatefulBuilder(
      builder: (context, setState) => RefreshRateControl(
        value: saved,
        enabled: true,
        onSave: (next) async {
          writes.add(next);
          setState(() => saved = next);
          return true;
        },
      ),
    ))));
    final slider = find.byKey(const ValueKey('refresh-rate-slider'));
    final field = find.byKey(const ValueKey('refresh-rate-entry'));
    expect(tester.widget<Slider>(slider).value, 3);
    expect(tester.widget<TextField>(field).controller!.text, '144');

    for (final rate in refreshRatePresets) {
      final rect = tester.getRect(slider);
      const gutter = 12.0;
      await tester.tapAt(Offset(
          rect.left + gutter + (rect.width - 2 * gutter) * (rate - 30) / 90,
          rect.center.dy));
      await tester.pumpAndSettle();
      expect(saved, '$rate');
    }

    for (final custom in ['45', '59.94', '72']) {
      await tester.enterText(field, custom);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(saved, custom);
      expect(tester.widget<Slider>(slider).value,
          closeTo((double.parse(custom) - 30) / 30, .001));
    }

    final count = writes.length;
    for (final invalid in ['', '29', '120.1', '59.9999']) {
      await tester.enterText(field, invalid);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.textContaining('Enter 30–120 Hz'), findsOneWidget);
      expect(saved, '72');
      expect(writes, hasLength(count));
    }
  });
}

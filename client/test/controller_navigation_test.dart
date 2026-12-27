import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nightshift/controller_navigation.dart';
import 'package:nightshift/demo_settings_inventory.dart';
import 'package:nightshift/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'catalog_fixture.dart';

Future<void> _button(WidgetTester tester, String button) async {
  final messenger = tester.binding.defaultBinaryMessenger;
  for (final down in [true, false]) {
    await messenger.handlePlatformMessage(
        'nightshift/controller',
        const StandardMethodCodec().encodeMethodCall(MethodCall('button', {
          'button': button,
          'source': 'test-pad',
          'down': down,
        })),
        (_) {});
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(DemoSettingsInventory.initialize);

  for (final size in [const Size(412, 900), const Size(900, 700)]) {
    testWidgets('controller shortcuts, artwork focus and modal Back at $size',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final stream = tester.binding.defaultBinaryMessenger;
      const channel = MethodChannel('nightshift/stream');
      stream.setMockMethodCallHandler(channel, (_) async => null);
      addTearDown(() => stream.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
      await tester.pumpAndSettle();

      final search = find.byType(TextField).first;
      final hint = find.byType(ControllerHint);
      expect(
          tester
              .widget<AnimatedOpacity>(find
                  .ancestor(of: hint, matching: find.byType(AnimatedOpacity))
                  .first)
              .opacity,
          0);
      await _button(tester, 'y');
      expect(tester.widget<TextField>(search).focusNode!.hasFocus, isTrue);
      expect(ControllerNavigation.activeOf(tester.element(search)), isTrue);

      final cards = find.byType(GameCard);
      final first = tester.widget<GameCard>(cards.first).focusNode!;
      final second = tester.widget<GameCard>(cards.at(1)).focusNode!;
      first.requestFocus();
      await tester.pumpAndSettle();
      await _button(tester, 'right');
      expect(second.hasFocus, isTrue);
      await _button(tester, 'x');
      await _button(tester, 'a');

      final portrait = find.byKey(const ValueKey('game-detail-favourite'));
      expect(portrait, findsOneWidget);
      final focus = tester.widget<InkWell>(portrait).focusNode!;
      focus.requestFocus();
      await tester.pumpAndSettle();
      expect(
          find.descendant(
              of: portrait, matching: find.byIcon(Icons.favorite_rounded)),
          findsOneWidget);
      await _button(tester, 'a');
      expect(
          find.descendant(
              of: portrait,
              matching: find.byIcon(Icons.favorite_border_rounded)),
          findsOneWidget);
      expect(focus.hasFocus, isTrue);
      await _button(tester, 'b');
      expect(portrait, findsNothing);
      expect(second.hasFocus, isTrue);

      await _button(tester, 'menu');
      expect(find.text('Video & display'), findsOneWidget);
      await _button(tester, 'down');
      await _button(tester, 'down');
      await _button(tester, 'a');
      expect(find.text('Video & display'), findsWidgets);
      expect(find.text('Resolution'), findsOneWidget);
      await _button(tester, 'b');
      expect(find.text('Resolution'), findsNothing);
      await _button(tester, 'b');
      expect(find.text('Video & display'), findsNothing);
      await tester.tap(search);
      await tester.pumpAndSettle();
      expect(ControllerNavigation.activeOf(tester.element(search)), isFalse);
    });
  }
}

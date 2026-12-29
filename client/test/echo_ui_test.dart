import 'catalog_fixture.dart';
// ignore: deprecated_member_use
import 'dart:ui' show DisplayFeature, DisplayFeatureState, DisplayFeatureType, ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:echostream/main.dart';
import 'package:echostream/artwork.dart';
import 'package:echostream/demo_session.dart';
import 'package:echostream/game_catalog.dart' show GameAsset;
import 'package:echostream/host_resume_transition.dart';
import 'package:echostream/demo_settings_inventory.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const stream = MethodChannel('echostream/stream');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUpAll(DemoSettingsInventory.initialize);
  setUp(() {
    SharedPreferences.setMockInitialValues({'echo.demo.defaults.resolution': '1440p'});
    messenger.setMockMethodCallHandler(stream, (call) async => null);
  });
  tearDown(() => messenger.setMockMethodCallHandler(stream, null));

  testWidgets('Echo supports offline testing without Origin', (tester) async {
    // Simulate fresh secure storage for native widget tests.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.flutter_secure_storage'),
      (call) async => null,
    );
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    expect(find.text('DEMO'), findsOneWidget);
    expect(find.text('Cyberpunk 2077'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Expedition 33');
    await tester.pump();
    expect(find.text('Clair Obscur: Expedition 33'), findsOneWidget);
    expect(find.text('Cyberpunk 2077'), findsNothing);
  });
  testWidgets('Light mode persists and updates the open glass settings in place', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 1230);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    final settings = find.byTooltip('Settings');
    final panel = find.byKey(const ValueKey('android-settings-panel'));
    await tester.tap(settings);
    await tester.pumpAndSettle();
    final interface = find.text('Interface');
    await tester.ensureVisible(interface);
    await tester.tap(interface);
    await tester.pumpAndSettle();
    final element = tester.element(panel);
    final bounds = tester.getRect(panel);
    expect(Theme.of(element).scaffoldBackgroundColor, Colors.black);
    final toggle = find.text('Light mode');
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.element(panel), same(element));
    expect(tester.getRect(panel), bounds);
    expect(Theme.of(element).brightness, Brightness.light);
    expect(find.text('SteamGridDB API key'), findsOneWidget);
    expect(find.descendant(of: panel, matching: find.byType(BackdropFilter)), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(find.byTooltip('Settings'))).brightness, Brightness.light);
  });

  Future<void> finishGamePageMotion(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 280));
    await tester.pump();
  }

  final launchCover = find.byKey(const ValueKey('initial-launch-cover'));

  Future<void> finishInitialLaunch(WidgetTester tester) async {
    await tester.pump();
    for (var i = 0; i < 40 && launchCover.evaluate().isNotEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(launchCover, findsNothing);
  }

  testWidgets('Switch games defaults to Cancel and shows close and launch progress',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1040, 800);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('steam-1091500')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Launch'));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 750));
    }
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.tap(find.text('Back to Library'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 360));
    await tester.tap(find.byKey(const ValueKey('steam-1245620')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 360));

    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pump();
    final dialog = find.byKey(const ValueKey('game-switch-dialog'));
    Future<void> openPrompt() async {
      final action = tester.widget<GameLaunchButton>(
          find.byKey(const ValueKey('game-launch-button')));
      final source = tester.getRect(find.byKey(action.surfaceKey!));
      await tester.tap(find.text('Switch game'));
      await tester.pump();
      expect(tester.getRect(dialog).center.dx, closeTo(source.center.dx, 1));
      expect(tester.getRect(dialog).width, closeTo(source.width, 1));
      await tester.pump(const Duration(milliseconds: 360));
      expect(dialog, findsOneWidget);
    }

    await openPrompt();
    expect(tester.getSize(dialog).width, lessThanOrEqualTo(440));
    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonA);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 360));
    expect(dialog, findsNothing);

    await openPrompt();
    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 360));
    expect(dialog, findsNothing);

    await openPrompt();
    for (final down in [true, false]) {
      await messenger.handlePlatformMessage(
          'echostream/controller',
          const StandardMethodCodec().encodeMethodCall(MethodCall('button', {
            'source': 'test-pad', 'button': 'right', 'down': down,
          })),
          (_) {});
      await tester.pump();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonA);
    await tester.pump();
    expect(find.text('Closing Cyberpunk 2077\u2026'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
    await tester.pump();
    expect(dialog, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 180));
    expect(dialog, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 180));
    await tester.pump();
    expect(dialog, findsNothing);
    expect(find.text('Connecting\u2026'), findsOneWidget);
    expect(find.text('Cancel'), findsNothing);

    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 750));
    }
    await finishInitialLaunch(tester);
    expect(dialog, findsNothing);
    expect(tester.widget<DemoScene>(find.byType(DemoScene)).game.id, 'steam-1245620');

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(InlineGamePlayer.transitionDuration);
    await tester.tap(find.text('Close game'));
    await tester.pump();
    final action = find.byKey(const ValueKey('game-launch-button'));
    expect(tester.widget<GameLaunchButton>(action).loading, isTrue);
    expect(tester.widget<GameLaunchButton>(action).closingAction, isTrue);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Launch'), findsOneWidget);
  });

  for (final (id, query, width, height, viewport) in [
    (1295510, 'DRAGON QUEST', 1440, 1080, const Size(936, 412)),
    (1999770, 'Atelier Ryza', 1920, 1200, const Size(936, 412)),
    (1295510, 'DRAGON QUEST', 1920, 1080, const Size(936, 412)),
    (1999770, 'Atelier Ryza', 2520, 1080, const Size(936, 412)),
    (1295510, 'DRAGON QUEST', 1440, 1080, const Size(1040, 800)),
  ]) {
    testWidgets('Demo $id keeps its panel geometry with ${width}x$height gameplay at $viewport', (tester) async {
      SharedPreferences.setMockInitialValues({'echo.demo.game.steam-$id.resolution': '${width}x$height'});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = viewport;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, query);
      await tester.pumpAndSettle();
      final tile = find.byKey(ValueKey('steam-$id'));
      await Scrollable.ensureVisible(tester.element(tile), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      final player = find.byKey(const ValueKey('game-player'));
      final launch = find.byKey(const ValueKey('game-launch-button'));
      final settings = find.byKey(const ValueKey('game-stream-settings'));
      final back = find.byKey(const ValueKey('game-back-to-library'));
      final targets = [player, launch, settings, back];
      final positions = [for (final target in targets) tester.getRect(target)];
      if (viewport.width == 1040) {
        expect(tester.widget<TextButton>(back), isA<TextButton>());
        expect(positions[1].bottom, positions[3].bottom);
      }
      expect(positions.first.size.aspectRatio, closeTo(16 / 9, .001));
      expect(find.text('$width × $height × 60Hz'), findsOneWidget);
      await tester.tap(launch);
      await tester.pump();
      for (var step = 0; step < 6; step++) {
        await tester.pump(const Duration(milliseconds: 750));
      }
      await finishInitialLaunch(tester);
      final spill = find.byKey(const ValueKey('ambient-spill'));
      expect(spill, findsNothing);
      final scene = find.byType(DemoScene);
      final session = tester.element(scene);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(InlineGamePlayer.transitionDuration);
      await tester.pump(const Duration(milliseconds: 500));
      expect(spill, findsOneWidget);
      expect([for (final target in targets) tester.getRect(target)], positions);
      final video = tester.getRect(scene);
      expect(video.size.aspectRatio, closeTo(width / height, .002));
      expect((video.center - positions.first.center).distance, lessThan(.01));
      expect(positions.first.inflate(.01).intersect(video), video);
      expect(find.byKey(const ValueKey('gameplay-pill')), findsNothing);
      await tester.tapAt(video.center);
      await tester.pump();
      await tester.pump(InlineGamePlayer.transitionDuration);
      expect(tester.element(scene), same(session));
      expect(spill, findsNothing);
      expect(launchCover, findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(InlineGamePlayer.transitionDuration);
      await tester.tap(launch);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(find.text('Launch'), findsOneWidget);
      expect(scene, findsNothing);
      expect(tester.getRect(player), positions.first);
    });
  }

  testWidgets('Landscape centres the complete identity without shifting any controls', (tester) async {
    tester.view.physicalSize = const Size(1180, 440);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture(
      firstGameMetadata: {'developers': ['CD PROJEKT RED']},
    )));
    await tester.pumpAndSettle();
    final key = (String name) => find.byKey(ValueKey(name));
    final fixed = [
      'game-player', 'game-detail-info', 'game-launch-button',
      'game-stream-settings', 'game-back-to-library', 'game-detail-identity-region',
    ];
    List<Rect> bounds() => [for (final id in fixed) tester.getRect(key(id))];
    Future<void> open(String query, int id) async {
      await tester.enterText(find.byType(TextField).first, query);
      await tester.pumpAndSettle();
      await tester.tap(key('steam-$id'));
      await tester.pumpAndSettle();
    }
    Rect expectCentred() {
      final region = tester.getRect(key('game-detail-identity-region'));
      final group = tester.getRect(key('game-detail-header'));
      final portrait = tester.getRect(key('game-detail-portrait'));
      final title = tester.getRect(key('game-detail-title'));
      expect(group.top - region.top, closeTo(region.bottom - group.bottom, 1));
      expect(group.center.dx, closeTo(region.center.dx, 1));
      expect(title.top - portrait.bottom, closeTo(12, 1));
      return portrait;
    }
    await open('Cyberpunk', 1091500);
    final shortBounds = bounds();
    final shortPortrait = expectCentred();
    await tester.tap(key('game-back-to-library'));
    await tester.pumpAndSettle();
    await open('Dragon Quest', 1295510);
    final longPortrait = expectCentred();
    expect(bounds(), shortBounds);
    expect(longPortrait.width, closeTo(shortPortrait.width, .01));
    expect(longPortrait.height, closeTo(shortPortrait.height, .01));
    expect(longPortrait.top, lessThan(shortPortrait.top));
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.view.physicalSize = const Size(750, 335);
    await tester.pumpAndSettle();
    await tester.ensureVisible(key('game-launch-button'));
    await tester.pumpAndSettle();
    expect(key('game-launch-button').hitTestable(), findsOneWidget);
    expect(key('game-back-to-library').hitTestable(), findsOneWidget);
  });

  testWidgets('Controller selector clears before the fullscreen cover fades in',
      (tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(GameCard).first);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonA);
    await tester.pump();

    final selector = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('controller-focus-indicator')));
    Future<bool?> selectorPaints() => tester.runAsync(() async {
          final image = await selector.toImage();
          try {
            final bytes = (await image.toByteData(format: ImageByteFormat.rawRgba))!;
            for (var alpha = 3; alpha < bytes.lengthInBytes; alpha += 4) {
              if (bytes.getUint8(alpha) != 0) return true;
            }
            return false;
          } finally {
            image.dispose();
          }
        });

    for (var i = 0; i < 2; i++) {
      await tester.pump(const Duration(milliseconds: 750));
    }
    expect(launchCover, findsNothing);
    expect(await selectorPaints(), isTrue);

    await tester.pump(const Duration(milliseconds: 750));
    await tester.pump();
    expect(tester.widget<ColoredBox>(launchCover).color.a, 0);
    expect(await selectorPaints(), isFalse);

    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.widget<ColoredBox>(launchCover).color.a, closeTo(.5, .02));
    expect(await selectorPaints(), isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Launch stays inline until ready and Back preserves the session', (tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const channel = MethodChannel('echostream/stream');
    final immersive = <bool>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setPlayerFullscreen') {
        immersive.add(call.arguments['fullscreen'] as bool);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('steam-1091500')));
    await tester.pumpAndSettle();
    final page = find.byType(InlineGamePlayer);
    final player = find.byKey(const ValueKey('game-player'));
    final button = find.byKey(const ValueKey('game-launch-button'));
    final originalPage = tester.element(page);
    final route = ModalRoute.of(originalPage);
    final inline = tester.getRect(player);
    final buttonSize = tester.getSize(button);
    expect(find.descendant(of: page, matching: find.text('Favourite')), findsNothing);
    expect(find.text('2560 × 1440 × 60Hz'), findsOneWidget);
    await tester.tap(find.text('Edit game settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Video & display'));
    await tester.pumpAndSettle();
    final lastStop = find.byKey(const ValueKey('resolution-dot-6'));
    await tester.ensureVisible(lastStop);
    await tester.tapAt(tester.getCenter(lastStop));
    await tester.pumpAndSettle();
    final hz = find.byKey(const ValueKey('refresh-rate-entry'));
    await tester.ensureVisible(hz);
    await tester.enterText(hz, '72');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('3840 × 2160 × 72Hz'), findsOneWidget);
    await tester.tap(find.text('Launch'));
    await tester.pump();
    expect(find.text('Waking PC…'), findsOneWidget);
    expect(find.descendant(of: player, matching: find.byType(GameArtwork)), findsOneWidget);
    expect(find.descendant(of: player, matching: find.byType(DemoScene)), findsNothing);
    expect(tester.getSize(button), buttonSize);
    expect(tester.getTopLeft(button).dy, greaterThanOrEqualTo(inline.bottom));
    expect(tester.getRect(player), inline);
    expect(find.descendant(of: player, matching: find.text('Waking PC…')), findsNothing);
    final waking = tester.widget<GameLaunchButton>(button);
    expect(waking.loading, isTrue);
    expect(waking.amber, isTrue);
    await tester.pump(const Duration(milliseconds: 750));
    expect(find.text('Connecting…'), findsOneWidget);
    expect(tester.widget<GameLaunchButton>(button).amber, isFalse);
    await tester.pump(const Duration(milliseconds: 750));
    expect(find.text('Launching…'), findsOneWidget);
    expect(tester.getSize(button), buttonSize);
    expect(tester.getRect(player), inline);
    expect(find.byType(DemoScene), findsNothing);
    expect(immersive, isEmpty);
    await tester.pump(const Duration(milliseconds: 750));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(tester.getRect(launchCover), inline);
    expect(tester.widget<ColoredBox>(launchCover).color.a, closeTo(.5, .02));
    expect(tester.getRect(player), inline);
    expect(immersive, isEmpty);
    expect(find.byType(DemoScene), findsNothing);
    await tester.pump(const Duration(milliseconds: 251));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final growingCover = tester.getRect(launchCover);
    expect(growingCover.height, greaterThan(inline.height));
    expect(growingCover.height, lessThan(900));
    expect(tester.widget<ColoredBox>(launchCover).color, Colors.black);
    expect(tester.getRect(player), inline);
    expect(immersive, isEmpty);
    await tester.pump(const Duration(milliseconds: 201));
    await tester.pump();
    await tester.pump();
    expect(tester.getRect(launchCover), const Rect.fromLTWH(0, 0, 430, 900));
    expect(immersive, [true]);
    expect(find.byType(DemoScene), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 501));
    await tester.pump();
    expect(launchCover, findsNothing);
    expect(tester.getRect(player), const Rect.fromLTWH(0, 0, 430, 900));
    expect(tester.element(page), same(originalPage));
    expect(ModalRoute.of(tester.element(page)), same(route));
    expect(find.descendant(of: player, matching: find.byKey(const ValueKey('preview-viewport-toggle'))), findsOneWidget);
    expect(find.byTooltip('Minimize'), findsNothing);
    final libraryBack = find.byKey(const ValueKey('game-back-to-library'));
    expect(libraryBack, findsNothing);
    expect(immersive, [true]);

    final scene = find.byType(DemoScene);
    final fullscreenVideo = tester.getRect(scene);
    final sceneElement = tester.element(scene);
    final motion = tester.widget<DemoScene>(scene).motion;
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(InlineGamePlayer.transitionDuration);
    expect(tester.getRect(player), inline);
    expect(tester.element(scene), same(sceneElement));
    expect(tester.element(page), same(originalPage));
    expect(tester.getSize(button), buttonSize);
    expect(find.text('Close game'), findsOneWidget);
    expect(find.text('3840 × 2160 × 72Hz'), findsOneWidget);
    expect(immersive, [true, false]);

    expect(find.byTooltip('Demo session controls'), findsNothing);
    expect(libraryBack.hitTestable(), findsOneWidget);

    Future<void> simulateInHostSettings(String action) async {
      await tester.tap(libraryBack);
      await finishGamePageMotion(tester);
      await tester.tap(find.byTooltip('Settings'));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.ensureVisible(find.text('Demo Host controls'));
      await tester.pump();
      await tester.tap(find.text('Demo Host controls'));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(find.text(action));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 350));
      final host = find.byKey(const ValueKey('origin-bubble'));
      final game = find.descendant(of: host, matching: find.text('Cyberpunk 2077'));
      await tester.tap(game);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.tap(game);
      await finishGamePageMotion(tester);
    }

    await simulateInHostSettings('Simulate disconnect');
    expect(find.text('Connection interrupted'), findsOneWidget);
    expect(find.descendant(of: player, matching: find.text('Reconnect')), findsNothing);
    await tester.tap(find.text('Reconnect'));
    await tester.pump();
    expect(find.text('Connection interrupted'), findsNothing);
    expect(tester.widget<DemoScene>(scene).motion, same(motion));

    final progress = motion.value;
    await tester.binding.handlePopRoute();
    await finishGamePageMotion(tester);
    expect(page, findsNothing);
    expect(scene, findsNothing);
    expect(motion.value, isNot(progress));
    await tester.tap(find.byKey(const ValueKey('steam-1245620')));
    await finishGamePageMotion(tester);
    await tester.tap(find.text('Switch game'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 360));
    final switchDialog = find.byKey(const ValueKey('game-switch-dialog'));
    expect(find.text('Switch games?'), findsOneWidget);
    expect(find.text('Close & launch'), findsOneWidget);
    expect(find.text('Currently running'), findsOneWidget);
    expect(find.text('Launch next'), findsOneWidget);
    final switchArrow = find.descendant(
        of: switchDialog, matching: find.byIcon(Icons.arrow_forward_rounded));
    final currentLabel = tester.getCenter(find.text('Currently running'));
    final nextLabel = tester.getCenter(find.text('Launch next'));
    expect(tester.getCenter(switchArrow).dx, inExclusiveRange(currentLabel.dx, nextLabel.dx));
    expect(currentLabel.dy, closeTo(nextLabel.dy, 1));
    expect(find.text('Unsaved progress in Cyberpunk 2077 may be lost.'), findsOneWidget);
    expect(find.descendant(of: switchDialog, matching: find.byType(GameCover)), findsNWidgets(2));
    expect(find.textContaining('Steam app'), findsNothing);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 360));
    await tester.binding.handlePopRoute();
    await finishGamePageMotion(tester);
    final runningCard = find.byKey(const ValueKey('origin-bubble'));
    expect(find.descendant(of: runningCard, matching: find.text('Cyberpunk 2077')), findsOneWidget);
    expect(find.text('Resume'), findsOneWidget);
    expect(find.descendant(of: runningCard, matching: find.text('Close game')), findsNothing);
    final portrait = find.descendant(of: runningCard, matching: find.byType(GameCover));
    final resumeButton = find.descendant(of: runningCard, matching: find.byTooltip('Resume'));
    void expectOriginAlignment(Finder resume) {
      final center = tester.getCenter(runningCard).dy;
      final portraitCenter = tester.getCenter(portrait).dy;
      final resumeCenter = tester.getCenter(resume).dy;
      expect(portraitCenter, closeTo(center, .5));
      expect(resumeCenter, closeTo(center, .5));
      expect(portraitCenter, closeTo(resumeCenter, .1));
    }

    expectOriginAlignment(resumeButton);
    final phoneBounds = tester.getRect(runningCard);
    expect(phoneBounds, const Rect.fromLTWH(20, 818, 390, 72));
    tester.view.physicalSize = const Size(1024, 700);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(tester.getRect(runningCard), const Rect.fromLTWH(544, 618, 460, 72));
    expectOriginAlignment(resumeButton);
    tester.view.physicalSize = const Size(320, 760);
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expectOriginAlignment(find.byTooltip('Resume'));
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    tester.view.physicalSize = const Size(430, 900);
    await tester.pump();
    await tester.tap(portrait);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(portrait);
    await finishGamePageMotion(tester);
    expect(tester.getRect(player), inline);
    expect(tester.widget<DemoScene>(scene).motion, same(motion));

    await tester.binding.handlePopRoute();
    await finishGamePageMotion(tester);
    Future<void> expectHostResume({bool rotate = false}) async {
      final surface = find.byKey(const ValueKey('host-resume-surface'));
      final source = tester.getRect(runningCard);
      final resume = tester.getCenter(find.text('Resume'));
      await tester.tapAt(resume);
      await tester.pump();
      expect(tester.getRect(surface), source);
      expect(page, findsNothing);
      await tester.tapAt(resume);
      await tester.pump(const Duration(milliseconds: 120));
      final expanding = tester.getRect(surface);
      expect(expanding.height, greaterThan(source.height));
      expect(expanding.height, lessThan(900));
      expect(page, findsNothing);
      if (rotate) {
        tester.view.physicalSize = const Size(900, 430);
        await tester.pump();
        expect(tester.getRect(surface), expanding);
        await tester.pump(const Duration(milliseconds: 90));
        tester.view.physicalSize = const Size(430, 900);
        await tester.pump();
      }
      await tester.pump(hostResumeDuration);
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }
      expect(surface, findsNothing);
      expect(tester.widget<InlineGamePlayer>(page).fullscreen, isTrue);
      expect(tester.getRect(player), const Rect.fromLTWH(0, 0, 430, 900));
      expect(tester.getRect(scene), fullscreenVideo);
      expect(find.descendant(of: player, matching: find.byKey(const ValueKey('preview-viewport-toggle'))), findsOneWidget);
      expect(find.text('Cyberpunk 2077 · Demo session'), findsNothing);
      expect(libraryBack, findsNothing);
      expect(launchCover, findsNothing);
      expect(tester.widget<DemoScene>(scene).motion, same(motion));
    }

    Future<void> expectReturnToDetails({required bool useMinimizeControl}) async {
      final fullscreenPage = tester.element(page);
      final fullscreenScene = tester.element(scene);
      if (useMinimizeControl) {
        await tester.tapAt(tester.getCenter(player));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('preview-viewport-toggle')));
      } else {
        await tester.binding.handlePopRoute();
      }
      await tester.pump();
      await tester.pump(InlineGamePlayer.transitionDuration ~/ 2);
      expect(tester.getRect(player).height, inExclusiveRange(inline.height, 900));
      await tester.pump(InlineGamePlayer.transitionDuration);
      expect(tester.getRect(player), inline);
      expect(tester.element(page), same(fullscreenPage));
      expect(tester.element(scene), same(fullscreenScene));
      expect(libraryBack.hitTestable(), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('game-detail-title'))).data,
        'Cyberpunk 2077');
      expect(find.text('Close game'), findsOneWidget);
    }

    await expectHostResume();
    await expectReturnToDetails(useMinimizeControl: true);
    await tester.binding.handlePopRoute();
    await finishGamePageMotion(tester);
    expect(page, findsNothing);
    expect(runningCard.hitTestable(), findsOneWidget);

    await tester.tap(portrait);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Close game'), findsOneWidget);
    await expectHostResume(rotate: true);
    await expectReturnToDetails(useMinimizeControl: false);

    expect(find.byKey(const ValueKey('gameplay-pill')), findsNothing);
    await tester.tapAt(tester.getCenter(player));
    await tester.pump();
    expect(tester.widget<InlineGamePlayer>(find.byType(InlineGamePlayer)).fullscreen, isTrue);
    await tester.pump(InlineGamePlayer.transitionDuration);
    expect(tester.getRect(player), const Rect.fromLTWH(0, 0, 430, 900));
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(InlineGamePlayer.transitionDuration);
    expect(immersive, [true, false, true, false, true, false, true, false]);

    await simulateInHostSettings('Simulate close failure');
    await tester.tap(find.text('Close game'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    expect(find.text('Could not confirm the game closed. Try again.'), findsOneWidget);
    expect(scene, findsOneWidget);
    await tester.tap(find.text('Close game'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    await tester.pumpAndSettle();
    expect(scene, findsNothing);
    expect(tester.getRect(player), inline);
    expect(find.text('Launch'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await finishGamePageMotion(tester);
    expect(find.textContaining('Running '), findsNothing);
    expect(find.text('Resume'), findsNothing);
    expect(tester.getRect(runningCard), phoneBounds);
    tester.view.physicalSize = const Size(1024, 700);
    await tester.pumpAndSettle();
    expect(tester.getRect(runningCard), const Rect.fromLTWH(664, 618, 340, 72));
  });

  testWidgets('Detail page keeps credits and omits storefront metadata', (tester) async {
    tester.view.physicalSize = const Size(380, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const description = 'Explore the city and choose your own path.';
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture(
      firstGameMetadata: {
        'short_description': description,
        'detailed_description': 'Long storefront text',
        'developers': ['Studio'],
        'release_date': {'date': 'December 2020'},
        'genres': [{'description': 'RPG'}],
        'controller_support': 'full',
      },
    )));
    await tester.pumpAndSettle();
    final game = find.byKey(const ValueKey('steam-1091500'));
    await tester.ensureVisible(game);
    await tester.pumpAndSettle();
    await tester.tap(game);
    await tester.pumpAndSettle();

    final player = find.byKey(const ValueKey('game-player'));
    final metadata = find.text(description);
    final bounds = tester.getRect(player);
    expect(bounds.size.aspectRatio, closeTo(16 / 9, .001));
    expect(find.text('Studio\u00a0·\u00a02020'), findsOneWidget);
    expect(find.text('About this game'), findsNothing);
    expect(find.text('Long storefront text'), findsNothing);
    expect(metadata, findsNothing);
    expect(find.textContaining('controller support'), findsNothing);
    expect(find.text('Edit game settings'), findsOneWidget);
    expect(tester.getRect(player), bounds);
  });

  testWidgets('Game details use a stable portrait layout and pinned navigation', (tester) async {
    tester.view.physicalSize = const Size(430, 840);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    final search = find.byType(TextField);
    final portrait = find.byKey(const ValueKey('game-detail-portrait'));
    final origin = find.byKey(const ValueKey('game-detail-origin-row'));
    final settings = find.text('Edit game settings');
    final back = find.byKey(const ValueKey('game-back-to-library'));

    Future<void> openGame(String title, String id) async {
      await tester.enterText(search, title);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('steam-$id')));
      await tester.pumpAndSettle();
      expect(tester.getSize(portrait).aspectRatio, closeTo(2 / 3, .001));
      expect(tester.widget<Text>(find.byKey(const ValueKey('game-detail-title'))).maxLines, 3);
      expect(find.descendant(of: origin, matching: find.byTooltip('Add favourite')), findsNothing);
      final favourite = find.byKey(const ValueKey('game-detail-favourite'));
      expect(tester.getRect(favourite), tester.getRect(portrait));
      expect((tester.getTopRight(favourite) - tester.getTopRight(portrait)).distance, lessThan(.01));
      expect(tester.getSize(portrait).width, lessThan(66));
    }

    await openGame('Hades', '1145360');
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text, 'Hades');
    await openGame('Sekiro', '814380');

    tester.view.physicalSize = const Size(860, 360);
    await tester.pumpAndSettle();
    final hero = tester.getRect(find.byKey(const ValueKey('game-player')));
    expect(hero.size.aspectRatio, closeTo(16 / 9, .001));
    expect(hero.width, greaterThanOrEqualTo(430));
    expect(tester.getSize(portrait).aspectRatio, closeTo(2 / 3, .001));
    final footer = tester.getRect(back);
    expect(footer.left, greaterThan(hero.right));
    expect(footer.bottom, greaterThan(340));
    await tester.ensureVisible(settings);
    await tester.pumpAndSettle();
    expect(tester.getRect(back), footer);
    expect(back.hitTestable(), findsOneWidget);
    tester.view.padding = const FakeViewPadding(left: 24, right: 12, top: 8, bottom: 16);
    addTearDown(tester.view.resetPadding);
    await tester.pumpAndSettle();
    expect(tester.getRect(back).bottom, lessThanOrEqualTo(344));
    expect(tester.getRect(find.byKey(const ValueKey('game-player'))).left, greaterThanOrEqualTo(24));

    await tester.tap(back);
    await tester.pumpAndSettle();
    tester.view.resetPadding();
    tester.view.physicalSize = const Size(430, 840);
    await tester.pumpAndSettle();
    await tester.enterText(search, '');
    await tester.pumpAndSettle();
    final library = find.byKey(const PageStorageKey('android-library'));
    final scroll = tester.widget<CustomScrollView>(library).controller!;
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey('steam-1145360'));
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    final savedOffset = scroll.offset;
    expect(savedOffset, greaterThan(0));
    await tester.tap(card);
    await tester.pumpAndSettle();
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(scroll.offset, savedOffset);
  });

  testWidgets('Desktop detail sheet keeps Back to Library visible on resize', (tester) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    final game = find.byKey(const ValueKey('steam-1999770'));
    await tester.ensureVisible(game);
    await tester.tap(game);
    await tester.pumpAndSettle();

    final back = find.byKey(const ValueKey('game-back-to-library'));
    expect(back.hitTestable(), findsOneWidget);
    tester.view.physicalSize = const Size(520, 380);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(back.hitTestable(), findsOneWidget);
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(back, findsNothing);
    expect(game, findsOneWidget);
  }, variant: const TargetPlatformVariant({TargetPlatform.windows}));

  testWidgets('Inline player obeys the stacked and side-by-side limits without cropping', (tester) async {
    final player = find.byKey(const ValueKey('game-player'));
    final video = find.byKey(const ValueKey('video'));
    final details = find.text('Game details');
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final (size, format, sideBySide) in [
      (const Size(1160, 1164), const StreamFormat(3840, 2160, 60, 80), false),
      (const Size(430, 900), const StreamFormat(1600, 1200, 60, 25), false),
      (const Size(820, 300), const StreamFormat(3440, 1440, 60, 50), true),
      (const Size(820, 300), const StreamFormat(1080, 2160, 60, 50), true),
      (const Size(500, 500), const StreamFormat(1080, 2160, 60, 50), false),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      Future<void> showPlayer(bool fullscreen) => tester.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: InlineGamePlayer(
          aspectRatio: format.aspectRatio,
          fullscreen: fullscreen,
          video: const SizedBox.expand(key: ValueKey('video')),
          details: const SizedBox(height: 140,
            child: Align(alignment: Alignment.topLeft, child: Text('Game details'))),
        ),
      ));

      await showPlayer(false);
      await tester.pumpAndSettle();
      final inline = tester.getRect(player);
      final label = tester.getRect(details);
      if (sideBySide) {
        expect(inline.width, closeTo(size.width * .7, .001));
        expect(label.left, greaterThanOrEqualTo(inline.right));
      } else {
        expect(inline.width, size.width);
        expect(inline.height, lessThanOrEqualTo(size.height * .7 + .001));
        expect(label.top, greaterThanOrEqualTo(inline.bottom));
      }
      final inlineVideo = tester.getRect(video);
      expect(inlineVideo.width / inlineVideo.height, closeTo(format.aspectRatio, .001));
      expect(inlineVideo.width, lessThanOrEqualTo(inline.width + .001));
      expect(inlineVideo.height, lessThanOrEqualTo(inline.height + .001));
      if (size.width == 1160) expect(inlineVideo.width, closeTo(size.width, .001));
      await showPlayer(true);
      await tester.pump(const Duration(milliseconds: 160));
      expect(tester.getRect(details), label);
      await tester.pumpAndSettle();
      expect(tester.getRect(player), Offset.zero & size);
      final fullscreenVideo = tester.getRect(video);
      expect(fullscreenVideo.width / fullscreenVideo.height, closeTo(format.aspectRatio, .001));
      expect(fullscreenVideo.width, lessThanOrEqualTo(size.width));
      expect(fullscreenVideo.height, lessThanOrEqualTo(size.height));
    }
  });

  testWidgets('Game controls stay visible through rotation and launch', (tester) async {
    tester.view.physicalSize = const Size(430, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('steam-1091500')));
    await tester.pumpAndSettle();
    final page = find.byType(InlineGamePlayer);
    final footer = find.byKey(const ValueKey('game-back-to-library'));
    final controls = [
      find.descendant(of: page, matching: find.text('Cyberpunk 2077')),
      find.text('2560 × 1440 × 60Hz'),
      find.byKey(const ValueKey('game-launch-button')),
      find.text('Edit game settings'),
    ];

    Future<void> expectReachable() async {
      for (final control in controls) {
        await tester.ensureVisible(control);
        await tester.pump();
        expect(control.hitTestable(), findsOneWidget);
      }
    }

    for (final size in [
      const Size(1160, 1164),
      const Size(340, 620),
      const Size(820, 300),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      await expectReachable();
    }
    expect(tester.getTopLeft(footer).dx, greaterThan(0));
    await tester.ensureVisible(find.text('Launch'));
    await tester.pump();
    await tester.tap(find.text('Launch'));
    await tester.pump();
    expect(find.text('Waking PC…'), findsOneWidget);
    await expectReachable();
    for (var i = 0; i < 2; i++) {
      await tester.pump(const Duration(milliseconds: 750));
    }
    expect(find.text('Launching…'), findsOneWidget);
    await expectReachable();
    await tester.pump(const Duration(milliseconds: 750));
    await finishInitialLaunch(tester);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(InlineGamePlayer.transitionDuration);
    expect(find.text('Close game'), findsOneWidget);
    await expectReachable();
  });

  testWidgets('Android opens Settings and Origins from the library and filters favourites', (tester) async {
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsNothing);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('Demo mode'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    final library = find.byKey(const PageStorageKey('android-library'));
    final card = find.byKey(const ValueKey('origin-bubble'));
    expect(tester.getRect(library).bottom, greaterThan(tester.getRect(card).bottom));
    expect(find.text('ECHOSTREAM'), findsNothing);
    final searchPosition = tester.getTopLeft(find.byType(TextField));
    final cog = find.byTooltip('Settings');
    expect(tester.getCenter(cog).dy, closeTo(tester.getCenter(find.byType(TextField)).dy, 1));
    expect(tester.getRect(cog).left, greaterThan(tester.getRect(find.byType(TextField)).right));
    final libraryState = tester.element(library);
    await tester.tap(card);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final origin = find.byKey(const ValueKey('origin-bubble'));
    final expandingHeight = tester.getSize(origin).height;
    await tester.pumpAndSettle();
    expect(find.text('Switch PC'), findsOneWidget);
    expect(tester.getSize(origin).height, greaterThan(expandingHeight));
    final tabletBounds = tester.getRect(origin);
    expect(tabletBounds.top, greaterThan(0));
    expect(tabletBounds.bottom, lessThan(600));
    expect(tabletBounds.width, lessThan(800));
    expect(tester.element(library), same(libraryState));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.element(library), same(libraryState));

    await tester.tap(find.widgetWithText(FilterChip, 'Favourites'));
    await tester.pumpAndSettle();
    expect(find.text('Cyberpunk 2077'), findsNothing);
    expect(find.text('Save your favourites'), findsOneWidget);
    await tester.tap(find.text('Browse library'));
    await tester.pumpAndSettle();
    expect(find.text('Cyberpunk 2077'), findsOneWidget);
    final scroll = tester.widget<CustomScrollView>(library).controller!.position;
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(card.hitTestable(), findsOneWidget);
    expect(tester.getRect(origin), const Rect.fromLTWH(440, 518, 340, 72));
    expect(tester.getRect(find.byType(GameCard).last).bottom, lessThanOrEqualTo(tester.getRect(origin).top));
    expect(find.text('ECHOSTREAM'), findsNothing);
    expect(tester.getTopLeft(find.byType(TextField)).dy, closeTo(searchPosition.dy, 1));
    expect(find.byType(TextField).hitTestable(), findsOneWidget);
    expect(cog.hitTestable(), findsOneWidget);
    expect(tester.getCenter(cog).dy, closeTo(tester.getCenter(find.byType(TextField)).dy, 1));
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.text('ECHOSTREAM'), findsNothing);
    expect(card.hitTestable(), findsOneWidget);
  });

  testWidgets('Pull refresh is resisted, triggers at the threshold and works in an empty filtered demo library', (tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    final library = find.byKey(const PageStorageKey('android-library'));
    final scroll = tester.widget<CustomScrollView>(library).controller!.position;
    final start = tester.getTopLeft(library) + const Offset(8, 180);

    final short = await tester.startGesture(start);
    await short.moveBy(const Offset(0, 60));
    await tester.pump();
    expect(find.text('Refresh library'), findsOneWidget);
    expect(find.text('Refreshing library'), findsNothing);
    await short.moveBy(const Offset(0, -25));
    await tester.pump();
    expect(scroll.pixels, 0);
    expect(find.text('Refresh library'), findsOneWidget);
    await short.up();
    await tester.pumpAndSettle();
    expect(find.text('Refresh library'), findsNothing);

    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.text('Hollow Knight'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'No matching games');
    await tester.pumpAndSettle();
    final drag = await tester.startGesture(start);
    await drag.moveBy(const Offset(0, 60));
    await tester.pump();
    await drag.moveBy(const Offset(0, 140));
    await tester.pump();
    expect(find.text('Refreshing library'), findsOneWidget);
    await drag.moveBy(const Offset(0, 40));
    await drag.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Refreshing library'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    final complete = find.text('Refresh complete · 0 games removed, 0 games added');
    expect(complete, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 850));
    expect(complete, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text('Refreshing library'), findsNothing);
    expect(complete, findsNothing);
    expect(find.text('No games found'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'No matching games');
  });

  testWidgets('Short landscape puts search and favourites above the game grid', (tester) async {
    tester.view.physicalSize = const Size(820, 380);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();

    expect(find.text('FEATURED IN YOUR LIBRARY'), findsNothing);
    expect(find.widgetWithText(FilterChip, 'Favourites'), findsOneWidget);
    expect(find.text('ECHOSTREAM'), findsNothing);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(AppBar)), const Rect.fromLTWH(16, 12, 788, 56));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final game = find.widgetWithText(GameCard, 'Cyberpunk 2077');
    await tester.ensureVisible(game);
    await tester.pumpAndSettle();
    await tester.tap(game);
    await tester.pumpAndSettle();
    expect(find.text('Edit game settings'), findsOneWidget);
    expect(tester.getTopLeft(find.byKey(const ValueKey('game-player'))).dx, lessThan(80));
    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 320));
    expect(find.text('Edit game settings'), findsNothing);
  });

  testWidgets('Tablet game details and settings adapt to portrait without losing selection', (tester) async {
    tester.view.physicalSize = const Size(1024, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();

    final settingsGear = find.byTooltip('Settings');
    final gearPosition = tester.getCenter(settingsGear);
    expect(gearPosition.dx, greaterThan(960));
    await tester.tap(find.widgetWithText(GameCard, 'Cyberpunk 2077'));
    await tester.pumpAndSettle();
    final details = find.byType(InlineGamePlayer);
    expect(tester.getRect(details), const Rect.fromLTRB(0, 0, 1024, 700));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.getCenter(settingsGear), gearPosition);
    await tester.tap(find.widgetWithText(GameCard, 'Cyberpunk 2077'));
    await tester.pumpAndSettle();
    final gameOptions = find.text('Edit game settings');
    await tester.tap(gameOptions);
    await tester.pumpAndSettle();
    final toolbar = find.widgetWithText(AppBar, 'Cyberpunk 2077');
    expect(tester.getSize(toolbar).width, lessThan(520));
    expect(tester.getTopRight(toolbar).dx, greaterThan(900));

    tester.view.physicalSize = const Size(430, 800);
    await tester.pumpAndSettle();
    expect(tester.getRect(toolbar).left, 16);
    expect(tester.getRect(toolbar).right, 414);

    tester.view.physicalSize = const Size(820, 380);
    await tester.pumpAndSettle();
    expect(tester.getRect(toolbar), const Rect.fromLTWH(16, 12, 788, 56));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(gameOptions, findsOneWidget);
    expect(find.text('2560 × 1440 × 60Hz'), findsOneWidget);
  });

  testWidgets('Reset affects only the selected demo game profile', (tester) async {
    SharedPreferences.setMockInitialValues({
      'echo.demo.defaults.resolution': '1440p',
      'echo.demo.game.steam-1091500.resolution': '2160p',
      'echo.demo.game.steam-1245620.resolution': '1080p',
    });
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(GameCard, 'Cyberpunk 2077'));
    await tester.pumpAndSettle();
    expect(find.text('3840 × 2160 × 60Hz'), findsOneWidget);
    await tester.tap(find.text('Edit game settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset game settings to defaults'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('2560 × 1440 × 60Hz'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(GameCard, 'ELDEN RING'));
    await tester.pumpAndSettle();
    expect(find.text('1920 × 1080 × 60Hz'), findsOneWidget);
  });

  testWidgets('Portrait Settings and Origins keep rounded bounds inside the library viewport', (tester) async {
    tester.view.physicalSize = const Size(430, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();

    final gear = find.byTooltip('Settings');
    final gearBounds = tester.getRect(gear);
    expect(gearBounds.size, const Size(48, 48));
    await tester.tap(gear);
    await tester.pump();
    await tester.pump();
    final panel = find.byKey(const ValueKey('android-settings-panel'));
    expect(tester.getRect(panel), gearBounds);
    await tester.pumpAndSettle();
    final settingsToolbar = find.widgetWithText(AppBar, 'Settings');
    expect(tester.getRect(settingsToolbar).left, 16);
    expect(tester.getRect(settingsToolbar).right, 414);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(settingsToolbar, findsNothing);

    final origin = find.byKey(const ValueKey('origin-bubble'));
    final cardMaterial = find.ancestor(
      of: find.descendant(of: find.byKey(const ValueKey('origin-bubble')), matching: find.text('Demo Host')), matching: find.byType(Material),
    ).first;
    expect(tester.getRect(origin), const Rect.fromLTWH(20, 718, 390, 72));
    final collapsed = tester.widget<Material>(cardMaterial).shape! as RoundedRectangleBorder;
    expect(collapsed.borderRadius, BorderRadius.circular(22));
    expect(collapsed.side, BorderSide.none);
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('origin-bubble')), matching: find.text('Demo Host')));
    await tester.pumpAndSettle();
    expect(tester.getRect(origin), const Rect.fromLTRB(20, 667, 410, 790));
    final shape = tester.widget<Material>(origin).shape! as RoundedRectangleBorder;
    expect(shape.borderRadius, BorderRadius.circular(22));
    expect(shape.side, BorderSide.none);
  });

  testWidgets('Game cards open the selected edge-to-edge page and return to the grid', (tester) async {
    tester.view.physicalSize = const Size(430, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    final details = find.byType(InlineGamePlayer);
    final cards = find.byType(GameCard);
    for (var index = 0; index < 2; index++) {
      final card = cards.at(index);
      final game = tester.widget<GameCard>(card).game;
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(tester.getRect(details), const Rect.fromLTWH(0, 0, 430, 800));
      expect(find.descendant(of: details, matching: find.text(steamFixtureTitles[game.steamAppId]!)), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(details, findsNothing);
    }
  });

  for (final viewport in [const Size(820, 350), const Size(820, 462)]) {
    testWidgets('Wide library artwork travels to the banner and back at ${viewport.height} dp',
        (tester) async {
      tester.view.physicalSize = viewport;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
      await tester.pumpAndSettle();

      final covers = find.descendant(of: find.byType(GameCard), matching: find.byType(GameCover));
      final tile = covers.first;
      final source = tester.getRect(tile);
      expect(tester.widget<GameCover>(tile).asset, GameAsset.landscape);
      final title = find.descendant(of: find.byType(GameCard).first, matching: find.byType(Text));
      expect(tester.widget<Text>(title).maxLines, 2);
      expect(tester.getSize(title).height, greaterThanOrEqualTo(2 * 14 * 1.2));
      expect(source.width / source.height, closeTo(16 / 9, .001));
      expect(source.width, closeTo((820 - 40 - 3 * 14) / 4, .001));
      expect(tester.getTopLeft(covers.at(3)).dy, source.top);
      expect(tester.getTopRight(covers.at(3)).dx, closeTo(800, .001));
      expect(tester.getTopLeft(covers.at(4)).dy, greaterThan(source.bottom));
      await tester.tap(tile);
      await tester.pump();
      await tester.pump();

      final flight = find.byKey(const ValueKey('travelling-game-cover'));
      expect(tester.widget<GameCover>(flight).asset, GameAsset.landscape);
      expect(tester.getRect(flight), source);
      await tester.pumpAndSettle();
      final banner = tester.getRect(find.byKey(const ValueKey('game-player')));
      final header = find.descendant(of: find.byType(InlineGamePlayer), matching: find.byType(GameCover));
      expect(tester.widget<GameCover>(header).asset, GameAsset.portrait);

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 8));
      expect((tester.getCenter(flight) - banner.center).distance, lessThan(1));
      await tester.pump(const Duration(milliseconds: 122));
      final width = tester.getSize(flight).width;
      expect((width - source.width) * (width - banner.width), lessThan(0));
      await tester.pumpAndSettle();
      expect(tester.getRect(tile), source);
    });
  }

  testWidgets('Portrait cover travels to the header and favourites are managed on the game page', (tester) async {
    tester.view.physicalSize = const Size(430, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    final tile = find.widgetWithText(GameCard, 'Cyberpunk 2077');
    final tileCover = find.descendant(of: tile, matching: find.byType(GameCover));
    final source = tester.getRect(tileCover);
    final label = find.descendant(of: tile, matching: find.text('Cyberpunk 2077'));
    expect(source.width / source.height, closeTo(2 / 3, .001));
    expect(tester.getTopLeft(label).dy, greaterThan(source.bottom));
    expect(find.descendant(of: tile, matching: find.byType(IconButton)), findsNothing);

    await tester.tap(tileCover);
    await tester.pump();
    await tester.pump();
    final travellingCover = find.byKey(const ValueKey('travelling-game-cover'));
    expect(tester.getRect(travellingCover), source);
    await tester.pumpAndSettle();
    final page = find.byType(InlineGamePlayer);
    final headerCover = find.descendant(of: page, matching: find.byType(GameCover));
    final destination = tester.getRect(headerCover);
    expect(destination.width / destination.height, closeTo(2 / 3, .001));
    final title = tester.getRect(find.descendant(of: page, matching: find.text('Cyberpunk 2077')));
    expect(title.intersect(destination).isEmpty, isTrue);
    expect((tester.getTopRight(find.byTooltip('Add favourite')) - destination.topRight).distance, lessThan(.01));
    expect(find.text('Launch'), findsOneWidget);
    expect(find.byType(DemoScene), findsNothing);
    await tester.tap(find.byTooltip('Add favourite'));
    await tester.pump();
    expect(find.byTooltip('Remove favourite'), findsOneWidget);
    expect(tester.widget<Icon>(find.byIcon(Icons.favorite_rounded)).color,
        const Color(0xffff5252));

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 8));
    expect((tester.getCenter(travellingCover) - destination.center).distance, lessThan(1));
    await tester.pump(const Duration(milliseconds: 122));
    final flight = tester.getRect(travellingCover);
    expect((flight.width - source.width) * (flight.width - destination.width), lessThan(0));
    await tester.pumpAndSettle();
    expect(tester.getRect(tileCover), source);
    await tester.tap(find.byKey(const ValueKey('compact-library-favourites')));
    await tester.pumpAndSettle();
    expect(find.byType(GameCard), findsOneWidget);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.favorite_rounded));
    await tester.pump();
    expect(find.byTooltip('Add favourite'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(travellingCover, findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Save your favourites'), findsOneWidget);
  });

  testWidgets('A wake timeout can be retried or cancelled inside the same game', (tester) async {
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Demo Host controls'));
    await tester.pump();
    await tester.tap(find.text('Demo Host controls'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simulate a wake timeout'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.byType(GameCard).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Launch'));
    await tester.pump();
    expect(find.text('Waking PC…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    expect(find.text('Demo Host did not wake.'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(find.text('Waking PC…'), findsOneWidget);
    expect(find.text('Cancel'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    expect(find.text('Launch'), findsOneWidget);
    expect(find.byType(InlineGamePlayer), findsOneWidget);
  });

  testWidgets('The first launch sorts A–Z and remembers a change to Recent', (tester) async {
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ActionChip, 'A–Z'), findsOneWidget);
    expect(tester.widget<GameCard>(find.byType(GameCard).first).game.steamAppId, 1999770);
    await tester.tap(find.byTooltip('Sort games'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ActionChip, 'Recent'), findsOneWidget);
  });

  testWidgets('A completed launch keeps grid order until Recently played is reapplied', (tester) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString('echo.librarySort', 'recent');
    tester.view.physicalSize = const Size(1024, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    final cards = find.byType(GameCard);
    final original = tester.widgetList<GameCard>(cards).map((card) => card.game.id).toList();
    await tester.tap(cards.at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Launch'));
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 750));
    }
    await finishInitialLaunch(tester);
    expect(tester.widget<InlineGamePlayer>(find.byType(InlineGamePlayer)).fullscreen, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(InlineGamePlayer.transitionDuration);
    await tester.binding.handlePopRoute();
    await finishGamePageMotion(tester);
    expect(tester.widgetList<GameCard>(cards).map((card) => card.game.id).toList(), original);
    await tester.tap(find.byTooltip('Sort games'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('Sort games'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<GameCard>(cards.first).game.id, original[1]);
  });

  testWidgets('Book hinge separates the library and details; tabletop keeps a single pane', (tester) async {
    tester.view.physicalSize = const Size(840, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fold = ValueNotifier(const DisplayFeature(
      bounds: Rect.fromLTWH(410, 0, 20, 720),
      type: DisplayFeatureType.hinge, state: DisplayFeatureState.unknown,
    ));
    addTearDown(fold.dispose);
    await tester.pumpWidget(MaterialApp(builder: (context, child) => ValueListenableBuilder(
      valueListenable: fold,
      builder: (context, feature, _) => MediaQuery(
        data: MediaQuery.of(context).copyWith(displayFeatures: [feature]),
        child: child!,
      ),
    ), home: EchoScreen(catalog: demoCatalogFixture())));
    await tester.pumpAndSettle();

    final library = find.byKey(const PageStorageKey('android-library'));
    final details = find.text('Edit game settings');
    expect(tester.getRect(library).right, lessThanOrEqualTo(410));
    expect(details, findsNothing);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(AppBar)).left, greaterThan(430));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.byType(GameCard).first);
    await tester.pumpAndSettle();
    final bubble = find.byType(InlineGamePlayer);
    expect(tester.getRect(find.byKey(const ValueKey('game-player'))).right, 410);
    expect(bubble, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    fold.value = const DisplayFeature(
      bounds: Rect.fromLTWH(0, 350, 840, 20),
      type: DisplayFeatureType.fold, state: DisplayFeatureState.postureHalfOpened,
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(library).bottom, lessThanOrEqualTo(350));
    expect(find.text('Edit game settings'), findsNothing);
  });

  testWidgets('Reduced motion opens details, Settings and the demo player immediately', (tester) async {
    tester.view.physicalSize = const Size(820, 380);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: true),
      child: child!,
    ), home: EchoScreen(catalog: demoCatalogFixture())));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pump();
    expect(tester.getRect(find.byType(AppBar)), const Rect.fromLTWH(16, 12, 788, 56));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final card = find.byType(GameCard).first;
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    await tester.tap(card);
    await tester.pump();
    expect(tester.getRect(find.byType(InlineGamePlayer)),
        const Rect.fromLTRB(0, 0, 820, 380));
    final launch = find.text('Launch');
    await tester.ensureVisible(launch);
    await tester.tap(launch);
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 750));
    }
    await tester.pump();
    final player = find.byKey(const ValueKey('game-player'));
    expect(tester.getRect(player), const Rect.fromLTWH(0, 0, 820, 380));
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(tester.getSize(player).width, lessThan(820));
    expect(find.byKey(const ValueKey('gameplay-pill')), findsNothing);
    await tester.tapAt(tester.getCenter(player));
    await tester.pump();
    expect(tester.widget<InlineGamePlayer>(find.byType(InlineGamePlayer)).fullscreen, isTrue);
    expect(tester.getRect(player), const Rect.fromLTWH(0, 0, 820, 380));
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.ensureVisible(find.text('Close game'));
    await tester.tap(find.text('Close game'));
    await tester.pump(const Duration(milliseconds: 240));
    await tester.pumpAndSettle();
    expect(find.byType(DemoScene), findsNothing);
  });

  testWidgets('Large text fits a narrow split-screen window', (tester) async {
    tester.view.physicalSize = const Size(340, 620);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.8)),
        child: child!,
      ),
      home: EchoScreen(catalog: demoCatalogFixture()),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byTooltip('Settings'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('origin-bubble')), matching: find.text('Demo Host')), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('steam-1091500')), 90,
      scrollable: find.descendant(of: find.byKey(const PageStorageKey('android-library')), matching: find.byType(Scrollable)).first,
    );
    final card = find.byType(GameCard).first;
    await tester.ensureVisible(card);
    await tester.pumpAndSettle();
    await tester.tap(card);
    await tester.pumpAndSettle();
    final launch = find.text('Launch');
    final settings = find.text('Edit game settings');
    await tester.ensureVisible(launch);
    await tester.pumpAndSettle();
    expect(launch.hitTestable(), findsOneWidget);
    await tester.ensureVisible(settings);
    await tester.pumpAndSettle();
    expect(settings.hitTestable(), findsOneWidget);
    expect(tester.getBottomLeft(settings).dy, lessThanOrEqualTo(620));

  });

}

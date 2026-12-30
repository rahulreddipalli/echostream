import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:echostream/main.dart';
import 'package:echostream/core.dart';
import 'package:echostream/demo_session.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'catalog_fixture.dart';

const stream = MethodChannel('echostream/stream');

Map<String, dynamic> library(String title) => {
      'host_uuid': 'pc',
      'host_name': 'Gaming PC',
      'host_address': '192.168.1.20',
      'echo_synced_at': '2026-12-27T18:00:00Z',
      'games': [
        {'id': 'pc:1', 'name': title, 'app_id': 1},
      ],
    };

Map<String, Object?> snapshot({bool online = false}) => {
      'ready': true,
      'scanning': false,
      'hosts': [
        {
          'uuid': 'pc',
          'name': 'Gaming PC',
          'address': '192.168.1.20',
          'state': online ? 'online' : 'offline',
          'saved': true,
          'paired': online,
          'canWake': true,
        },
      ],
    };

class TestStorage extends Storage {
  Map<String, dynamic>? cached = library('Cached game');

  String? selected = 'pc';

  @override
  Future<String?> selectedOrigin() async => selected;
  @override
  Future<void> saveSelectedOrigin(String? uuid) async => selected = uuid;
  @override
  Future<bool?> liveHostsEnabled() async => true;

  @override
  Future<Library?> readOriginCache(String uuid) async =>
      cached == null ? null : Library.fromJson(cached!);

  @override
  Future<void> writeOriginCache(String uuid, Map<String, dynamic> data,
      {bool Function()? isCurrent}) async {
    if (isCurrent?.call() != false) cached = data;
  }
}

TestStorage setup(WidgetTester tester) {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({
    'live-hosts-v1': 'true',
    'selected-origin-v1': 'pc',
  });
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(420, 840);
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
      const MethodChannel('echostream/playback'), (_) async => null);
  messenger.setMockMethodCallHandler(
      const MethodChannel('echostream/resolution-display'), (_) async => null);
  return TestStorage();
}

Future<void> flush(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump();
  }
}

void main() {
  testWidgets('Game details share the selected PC wake cooldown and launch only when connected',
      (tester) async {
    final storage = setup(tester)..selected = null;
    final commands = <String>[];
    var online = false;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(stream,
        (call) async {
      switch (call.method) {
        case 'originSnapshot':
          return snapshot(online: online);
        case 'originWake':
          commands.add(call.method);
          return null;
        case 'originProbe':
        case 'launch':
          commands.add(call.method);
          return null;
        case 'originLibrary':
          commands.add(call.method);
          return library('Cached game');
        default:
          return null;
      }
    });

    await tester.pumpWidget(EchoApp(
        catalog: demoCatalogFixture(),
        embeddedHostOverride: true,
        hostStorage: storage));
    await flush(tester);
    await tester.tap(find.byKey(const ValueKey('origin-bubble')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gaming PC'));
    await flush(tester);
    await tester.pumpAndSettle();
    expect(storage.selected, 'pc');
    expect(find.text('Cached game'), findsOneWidget);
    expect(find.text('Switch PC'), findsOneWidget);
    expect(commands, isEmpty);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await flush(tester);
    expect(find.text('Switch PC'), findsOneWidget);
    expect(commands, isEmpty);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cached game'));
    await tester.pumpAndSettle();
    expect(find.text('Launch'), findsNothing);
    await tester.tap(find.text('Wake up PC'));
    await tester.pump();
    expect(find.text('Waking PC · 10s'), findsOneWidget);
    expect(tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Waking PC · 10s')).onPressed, isNull);
    expect(commands, ['originWake']);

    await tester.tap(find.byKey(const ValueKey('game-back-to-library')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('origin-bubble')));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Waking PC · 10s'), findsOneWidget);
    expect(find.byTooltip('Wake PC'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cached game'));
    await tester.pumpAndSettle();
    expect(commands, ['originWake']);
    expect(find.text('Wake up PC'), findsNothing);

    online = true;
    await tester.pump(const Duration(seconds: 2));
    await flush(tester);
    await tester.pumpAndSettle();
    expect(find.text('Launch'), findsOneWidget);
    expect(commands, ['originWake', 'originProbe', 'originLibrary']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Pull refresh reports changes to the full published library',
      (tester) async {
    final storage = setup(tester);
    final refreshed = Completer<Map<String, dynamic>>();
    var requests = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(stream,
        (call) async {
      switch (call.method) {
        case 'originSnapshot':
          return snapshot(online: true);
        case 'originLibrary':
          if (++requests == 1) {
            expect(call.arguments['rescan'], isFalse);
            return library('Old game');
          }
          expect(call.arguments['rescan'], isTrue);
          return refreshed.future;
        default:
          return null;
      }
    });
    await tester.pumpWidget(EchoApp(
        catalog: demoCatalogFixture(),
        embeddedHostOverride: true,
        hostStorage: storage));
    await flush(tester);
    expect(find.text('Old game'), findsOneWidget);

    final grid = find.byKey(const PageStorageKey('android-library'));
    final drag =
        await tester.startGesture(tester.getTopLeft(grid) + const Offset(8, 180));
    await drag.moveBy(const Offset(0, 60));
    await tester.pump();
    await drag.moveBy(const Offset(0, 155));
    await tester.pump();
    await drag.up();
    await tester.pump();
    expect(requests, 2);
    expect(find.text('Refreshing library'), findsOneWidget);

    refreshed.complete({
      ...library('Old game'),
      'games': [
        {'id': 'pc:2', 'name': 'New game', 'app_id': 2},
      ],
    });
    await flush(tester);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    final complete =
        find.text('Refresh complete · 1 game removed, 1 game added');
    expect(complete, findsOneWidget);
    expect(find.text('Old game'), findsNothing);
    expect(find.text('New game'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(complete, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  for (final outcome in ['Echo close', 'in-game exit', 'dropped stream', 'refocus']) {
    testWidgets('Live startup waits for the game and handles $outcome',
        (tester) async {
      final storage = setup(tester);
      final messenger = tester.binding.defaultBinaryMessenger;
      const player = MethodChannel('echostream/embedded_player');
      final close = Completer<void>();
      var started = false;
      var hostReady = false;
      var closeCovered = false;
      var streamEnded = false;
      var gameExited = false;
      var gameFocused = true;
      var endProbes = 0;
      var refocusAttempts = 0;
      final inputModes = <String>[];
      messenger.setMockMethodCallHandler(player, (call) async {
        switch (call.method) {
          case 'available':
            return true;
          case 'start':
            started = true;
            return 41;
          case 'gameReady':
            return hostReady;
          case 'gameFocus':
            return gameFocused
                ? {'state': 'ready'}
                : {'state': 'lost', 'foregroundApp': 'Steam'};
          case 'refocusGame':
            refocusAttempts++;
            if (refocusAttempts == 1) return false;
            gameFocused = true;
            return true;
          case 'inputMode':
            inputModes.add(call.arguments['mode'] as String);
            return null;
          default:
            return null;
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(player, null));
      messenger.setMockMethodCallHandler(stream, (call) async {
        switch (call.method) {
          case 'originSnapshot':
            return snapshot(online: true);
          case 'originLibrary':
            return library('Live game');
          case 'settingsLaunchQuality':
            return {'width': 1920, 'height': 1080, 'fps': 60, 'bitrate': 10000};
          case 'originProbe':
            if (!streamEnded) return null;
            endProbes++;
            if (gameExited || (outcome == 'in-game exit' && endProbes > 1)) return null;
            return {'hostUuid': 'pc', 'appId': 1};
          case 'originCloseGame':
            final inline = tester.widget<InlineGamePlayer>(find.byType(InlineGamePlayer));
            closeCovered = inline.videoCurtain?.value == 1;
            await close.future;
            return null;
          default:
            return null;
        }
      });
      await tester.pumpWidget(EchoApp(
          catalog: demoCatalogFixture(),
          embeddedHostOverride: true,
          hostStorage: storage));
      await flush(tester);
      await tester.tap(find.text('Live game'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Launch'));
      await flush(tester);
      expect(started, isTrue);
      await messenger.handlePlatformMessage(
        player.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('playerEvent', {'texture': 41, 'type': 'frame'}),
        ),
        (_) {},
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(find.text('Interact with PC'), findsNothing);
      expect(find.byType(Texture), findsNothing);

      hostReady = true;
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(tester.widget<InlineGamePlayer>(find.byType(InlineGamePlayer)).fullscreen, isTrue);
      if (outcome == 'refocus') {
        gameFocused = false;
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
        expect(find.text('Active window changed on PC'), findsNothing);
        expect(inputModes.last, 'blocked');
        for (var i = 0; i < 2; i++) {
          await tester.pump(const Duration(milliseconds: 450));
          await tester.pumpAndSettle();
        }
        expect(find.text('Active window changed on PC'), findsOneWidget);
        expect(find.text('Active window'), findsOneWidget);
        expect(find.text('Steam'), findsOneWidget);
        expect(find.byIcon(Icons.arrow_forward_rounded), findsOneWidget);
        expect(tester.widget<Texture>(find.byType(Texture)).freeze, isTrue);
        expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Return to game'))
            .focusNode!.hasPrimaryFocus, isTrue);
        expect(inputModes.last, 'blocked');
        await tester.tap(find.text('Return to game'));
        await tester.pumpAndSettle();
        expect(find.text('Select the game on your PC'), findsOneWidget);
        await tester.tap(find.text('Return to game'));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
        expect(find.text('Active window changed on PC'), findsNothing);
        expect(tester.widget<Texture>(find.byType(Texture)).freeze, isFalse);
        expect(inputModes.last, 'gameplay');
        expect(refocusAttempts, 2);
        await tester.pumpWidget(const SizedBox());
        return;
      }
      if (outcome != 'Echo close') {
        if (outcome == 'in-game exit') {
          gameFocused = false;
          await tester.pump(const Duration(milliseconds: 450));
          await tester.pump();
          expect(inputModes.last, 'blocked');
          expect(find.text('Active window changed on PC'), findsNothing);
          expect(tester.widget<Texture>(find.byType(Texture)).freeze, isFalse);
        }
        streamEnded = true;
        await messenger.handlePlatformMessage(
          player.name,
          const StandardMethodCodec().encodeMethodCall(const MethodCall('playerEvent', {
            'texture': 41,
            'type': 'ended',
            'value': 'The stream disconnected (-1).',
          })),
          (_) {},
        );
        await tester.pump();
        expect(find.text('Active window changed on PC'), findsNothing);
        expect(find.text('The stream disconnected (-1).'), findsNothing);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(milliseconds: 1600));
        await tester.pump(const Duration(seconds: 2));
        await tester.pumpAndSettle();
        expect(find.byType(Texture), findsNothing);
        if (outcome == 'in-game exit') {
          expect(find.text('Launch'), findsOneWidget);
          expect(find.text('The stream disconnected (-1).'), findsNothing);
          expect(endProbes, 2);
        } else {
          expect(find.text('Close game'), findsOneWidget);
          expect(find.text('The stream disconnected (-1).'), findsOneWidget);
          expect(endProbes, 5);
          gameExited = true;
          tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          await tester.pumpAndSettle();
          expect(find.text('Launch'), findsOneWidget);
          expect(find.text('The stream disconnected (-1).'), findsNothing);
        }
        await tester.pumpWidget(const SizedBox());
        return;
      }
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      final preview = find.byKey(const ValueKey('inline-player-fullscreen'));
      expect(tester.getRect(preview),
          tester.getRect(find.byKey(const ValueKey('game-player'))));
      expect(find.byKey(const ValueKey('gameplay-pill')), findsNothing);
      await tester.tap(preview);
      await tester.pumpAndSettle();
      expect(tester.widget<InlineGamePlayer>(find.byType(InlineGamePlayer)).fullscreen, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Close game'));
      await tester.pumpAndSettle();
      expect(closeCovered, isTrue);
      expect(find.byType(Texture), findsOneWidget);

      close.complete();
      await tester.pumpAndSettle();
      expect(find.text('Launch'), findsOneWidget);
      expect(find.byType(Texture), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
      'Startup restores cache without waking, then commits a fresh library only on success',
      (tester) async {
    final storage = setup(tester);
    final probe = Completer<Map<String, Object?>?>();
    final refresh = Completer<Map<String, dynamic>>();
    var woke = 0, requests = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(stream,
        (call) async {
      switch (call.method) {
        case 'originSnapshot':
          return snapshot();
        case 'originProbe':
          return probe.future;
        case 'originWake':
          woke++;
          return null;
        case 'originLibrary':
          requests++;
          return refresh.future;
        default:
          return null;
      }
    });
    await tester.pumpWidget(EchoApp(
        catalog: demoCatalogFixture(),
        embeddedHostOverride: true,
        hostStorage: storage));
    await flush(tester);
    expect(find.text('Cached game'), findsOneWidget,
        reason:
            'Visible labels: ${tester.widgetList<Text>(find.byType(Text)).map((text) => text.data).toList()}');
    expect(woke, 0);
    expect(requests, 0);
    probe.complete(null);
    await flush(tester);
    expect(requests, 1);
    expect(find.text('Cached game'), findsOneWidget,
        reason:
            'Visible labels: ${tester.widgetList<Text>(find.byType(Text)).map((text) => text.data).toList()}');
    refresh.completeError(PlatformException(code: 'library'));
    await flush(tester);
    expect(find.text("Couldn't load games"), findsOneWidget);
    expect(find.text('Online'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is Text && (w.data?.toLowerCase().contains('synced') ?? false)), findsOneWidget);
    expect(find.text('Cached game'), findsOneWidget,
        reason:
            'Visible labels: ${tester.widgetList<Text>(find.byType(Text)).map((text) => text.data).toList()}');
    final preserved =
        await tester.runAsync(() => storage.readOriginCache('pc'));
    expect(preserved?.syncedAt, DateTime.utc(2026, 12, 27, 18));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Manual Wake is inline and discovery connects only the selected PC',
      (tester) async {
    final storage = setup(tester)..selected = null;
    var online = true;
    var wakes = 0, probes = 0, refreshes = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(stream,
        (call) async {
      switch (call.method) {
        case 'originSnapshot':
          return snapshot(online: online);
        case 'originWake':
          wakes++;
          expect(call.arguments['uuid'], 'pc');
          return null;
        case 'originProbe':
          probes++;
          expect(call.arguments['uuid'], 'pc');
          return null;
        case 'originLibrary':
          refreshes++;
          return library('Fresh game');
        default:
          return null;
      }
    });
    await tester.pumpWidget(EchoApp(
        catalog: demoCatalogFixture(),
        embeddedHostOverride: true,
        hostStorage: storage));
    await flush(tester);
    expect(probes, 0);
    online = false;
    await tester.pump(const Duration(seconds: 2));
    await flush(tester);
    await tester.tap(find.byKey(const ValueKey('origin-bubble')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gaming PC'));
    await flush(tester);
    await tester.pumpAndSettle();
    expect(find.text('Cached game'), findsOneWidget);
    expect(find.text('Switch PC'), findsOneWidget);
    expect(find.byTooltip('Connect'), findsNothing);

    await tester.tap(find.byTooltip('Wake PC'));
    await tester.pump();
    expect(wakes, 1);
    expect(probes, 0);
    expect(find.text('Waking PC · 10s'), findsOneWidget);
    expect(find.byTooltip('Cancel'), findsNothing);
    expect(find.text('Switch PC'), findsOneWidget);
    final disabled = find.ancestor(
        of: find.byTooltip('Waking PC · 10s'), matching: find.byType(InkWell));
    expect(tester.widget<InkWell>(disabled.first).onTap, isNull);
    await tester.pump(const Duration(seconds: 3));
    await tester.tap(find.byTooltip('Switch PC'));
    await flush(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gaming PC'));
    await flush(tester);
    await tester.pumpAndSettle();
    expect(find.text('Waking PC · 7s'), findsOneWidget);
    expect(find.byTooltip('Wake PC'), findsNothing);
    expect(wakes, 1);
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Waking PC · 1s'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byTooltip('Wake PC'), findsOneWidget);
    expect(probes, 0);

    online = true;
    await tester.pump(const Duration(seconds: 2));
    await flush(tester);
    await tester.pumpAndSettle();
    expect(wakes, 1);
    expect(probes, 1);
    expect(refreshes, 1);
    expect(find.text('Fresh game'), findsOneWidget);
    expect(find.text('Disconnect'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'Intentional Disconnect persists without deleting the cached library',
      (tester) async {
    final storage = setup(tester);
    var probes = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(stream,
        (call) async {
      switch (call.method) {
        case 'originSnapshot':
          return snapshot(online: true);
        case 'originProbe':
          probes++;
          return null;
        case 'originLibrary':
          return library('Fresh game');
        default:
          return null;
      }
    });
    Widget app() => EchoApp(
        catalog: demoCatalogFixture(),
        embeddedHostOverride: true,
        hostStorage: storage);
    await tester.pumpWidget(app());
    await flush(tester);
    expect(find.text('Fresh game'), findsOneWidget,
        reason:
            'Visible labels: ${tester.widgetList<Text>(find.byType(Text)).map((text) => text.data).toList()}');
    expect(probes, 1);
    final card = find.byKey(const ValueKey('origin-bubble'));
    await tester
        .tap(find.descendant(of: card, matching: find.text('Gaming PC')));
    await tester.pump();
    final sleep = find.byTooltip('Sleep PC');
    expect(sleep, findsOneWidget);
    final sleepButton = find.ancestor(of: sleep, matching: find.byType(InkWell));
    expect(tester.widget<InkWell>(sleepButton.first).onTap, isNull);
    await tester.tap(find.byTooltip('Disconnect'));
    await flush(tester);
    expect(find.text('Your PCs'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app());
    await flush(tester);
    expect(find.text('Select a PC'), findsOneWidget);
    expect(probes, 1);
    final cache = await tester.runAsync(() => storage.readOriginCache('pc'));
    expect(cache?.games.single.name, 'Fresh game');
    expect(cache?.syncedAt?.isAfter(DateTime.utc(2026, 12, 27)), isTrue);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
      'Running game resumes through the native channel and blocks disconnection until close succeeds',
      (tester) async {
    final storage = setup(tester);
    final close = Completer<void>();
    var resumeRequests = 0, closeRequests = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(stream,
        (call) async {
      switch (call.method) {
        case 'originSnapshot':
          return snapshot(online: true);
        case 'originProbe':
          return {'hostUuid': 'pc', 'appId': 1};
        case 'originLibrary':
          return library('Fresh game');
        case 'resumeActiveStream':
          if (call.arguments['checkOnly'] != true) {
            expect(call.arguments['seamlessHandoff'], true);
            resumeRequests++;
          }
          return true;
        case 'originCloseGame':
          closeRequests++;
          await close.future;
          return null;
        default:
          return null;
      }
    });
    await tester.pumpWidget(EchoApp(
        catalog: demoCatalogFixture(),
        embeddedHostOverride: true,
        hostStorage: storage));
    await flush(tester);
    final card = find.byKey(const ValueKey('origin-bubble'));
    await tester.tap(find.byTooltip('Resume'));
    await flush(tester);
    expect(resumeRequests, 1);
    final back = find.byKey(const ValueKey('game-back-to-library'));
    expect(back.hitTestable(), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('game-detail-title'))).data, 'Fresh game');
    await tester.tap(back);
    await tester.pump();
    await tester
        .tap(find.descendant(of: card, matching: find.text('Fresh game')));
    await tester.pump();
    expect(find.byTooltip('Disconnect'), findsNothing);
    await tester.tap(find.byTooltip('Close game'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(closeRequests, 1);
    expect(find.text('Closing game…'), findsOneWidget);
    expect(find.byTooltip('Disconnect'), findsNothing);
    close.complete();
    await tester.pumpAndSettle();
    expect(find.byTooltip('Resume'), findsNothing);
    expect(find.byTooltip('Disconnect'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('Switch games waits for the live host to close the running game',
      (tester) async {
    final storage = setup(tester);
    final close = Completer<void>();
    var closeRequests = 0;
    final launches = <int>[];
    final liveLibrary = library('Running game');
    (liveLibrary['games'] as List).add(
        {'id': 'pc:2', 'name': 'Next game', 'app_id': 2});
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(stream,
        (call) async {
      switch (call.method) {
        case 'originSnapshot':
          return snapshot(online: true);
        case 'originProbe':
          return {'hostUuid': 'pc', 'appId': 1};
        case 'originLibrary':
          return liveLibrary;
        case 'originCloseGame':
          closeRequests++;
          expect(call.arguments['appId'], 1);
          if (closeRequests == 1) throw PlatformException(code: 'close_failed');
          await close.future;
          return null;
        case 'settingsLaunchQuality':
          return {'width': 1280, 'height': 720, 'fps': 60, 'bitrate': 10000};
        case 'launch':
          launches.add(call.arguments['gameId'] as int);
          return 'connected';
        default:
          return null;
      }
    });
    await tester.pumpWidget(EchoApp(
        catalog: demoCatalogFixture(),
        embeddedHostOverride: true,
        hostStorage: storage));
    await flush(tester);
    await tester.tap(find.text('Next game'));
    await tester.pumpAndSettle();

    final dialog = find.byKey(const ValueKey('game-switch-dialog'));
    await tester.tap(find.text('Switch game'));
    await tester.pumpAndSettle();
    expect(dialog, findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonA);
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(closeRequests, 0);
    expect(launches, isEmpty);

    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonA);
    await tester.pumpAndSettle();
    expect(dialog, findsOneWidget);
    await tester.tap(find.text('Close & launch'));
    await tester.pumpAndSettle();
    expect(closeRequests, 1);
    expect(dialog, findsOneWidget);
    expect(find.text("Couldn't close game"), findsOneWidget);
    expect(launches, isEmpty);

    await tester.tap(find.text('Close & launch'));
    await tester.pump();
    expect(closeRequests, 2);
    expect(find.text('Closing Running game\u2026'), findsOneWidget);
    expect(launches, isEmpty);
    close.complete();
    await flush(tester);
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(launches, [2]);
  });

  testWidgets('Host Resume holds the fullscreen cover until native readiness and restores the panel on failure',
      (tester) async {
    final storage = setup(tester);
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    var requests = 0;
    final ready = Completer<String>();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(stream, (call) async {
      switch (call.method) {
        case 'originSnapshot':
          return snapshot(online: true);
        case 'originProbe':
          return {'hostUuid': 'pc', 'appId': 1};
        case 'originLibrary':
          return library('Fresh game');
        case 'resumeActiveStream':
          return false;
        case 'settingsLaunchQuality':
          return {'width': 1280, 'height': 720, 'fps': 60, 'bitrate': 10000};
        case 'launch':
          expect(call.arguments['resumeOnly'], true);
          expect(call.arguments['hostResume'], true);
          requests++;
          return ready.future;
        default:
          return null;
      }
    });
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture(),
      embeddedHostOverride: true, hostStorage: storage));
    await flush(tester);
    final card = find.byKey(const ValueKey('origin-bubble'));
    await tester.tap(find.descendant(of: card, matching: find.text('Fresh game')));
    await tester.pumpAndSettle();
    final start = tester.getRect(card);
    final resume = tester.getCenter(find.byTooltip('Resume'));
    await tester.tapAt(resume);
    await tester.pump();
    await tester.tapAt(resume);
    await tester.pump(const Duration(milliseconds: 460));
    await flush(tester);
    final surface = find.byKey(const ValueKey('host-resume-surface'));
    expect(tester.getRect(surface), const Rect.fromLTWH(0, 0, 420, 840));
    expect(requests, 1);
    expect(find.bySemanticsLabel('Resuming…'), findsOneWidget);
    ready.completeError(PlatformException(code: 'launch_failed'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));
    expect(tester.getRect(surface).height, lessThan(840));
    await tester.pump(const Duration(milliseconds: 280));
    await tester.pumpAndSettle();
    expect(surface, findsNothing);
    expect(find.byTooltip('Resume').hitTestable(), findsOneWidget);
    expect(find.byTooltip('Close game').hitTestable(), findsOneWidget);
    expect(find.text("Couldn't resume"), findsOneWidget);
    expect(tester.getRect(card).height, greaterThanOrEqualTo(start.height));
    await tester.pumpWidget(const SizedBox());
  });

  for (final activePlayer in [true, false]) {
    testWidgets('Native Host Resume returns to the matching detail page (active player: $activePlayer)',
        (tester) async {
      final storage = setup(tester);
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(stream, (call) async {
        return switch (call.method) {
          'originSnapshot' => snapshot(online: true),
          'originProbe' => {'hostUuid': 'pc', 'appId': 1},
          'originLibrary' => library('Fresh game'),
          'resumeActiveStream' => activePlayer,
          'launch' => 'connected',
          'settingsLaunchQuality' => {'width': 1280, 'height': 720, 'fps': 60, 'bitrate': 10000},
          _ => null,
        };
      });
      await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture(),
        embeddedHostOverride: true, hostStorage: storage));
      await flush(tester);
      await tester.tap(find.byTooltip('Resume'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 460));
      await flush(tester);
      final player = find.byKey(const ValueKey('game-player'));
      final page = find.byType(InlineGamePlayer);
      final fullscreen = tester.getRect(player);
      expect(fullscreen.size, const Size(420, 840));
      expect(tester.widget<InlineGamePlayer>(page).fullscreen, isTrue);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      await tester.pump(InlineGamePlayer.transitionDuration ~/ 2);
      final shrinking = tester.getRect(player);
      expect(shrinking.height, lessThan(fullscreen.height));
      await tester.pump(InlineGamePlayer.transitionDuration);
      expect(tester.getRect(player).height, lessThan(shrinking.height));
      expect(tester.widget<Text>(find.byKey(const ValueKey('game-detail-title'))).data, 'Fresh game');
      expect(find.byKey(const ValueKey('game-back-to-library')).hitTestable(), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(page, findsNothing);
      expect(find.byTooltip('Resume').hitTestable(), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

}

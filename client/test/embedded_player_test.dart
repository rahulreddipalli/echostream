import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:echostream/demo_session.dart';
import 'package:echostream/embedded_player.dart';
import 'package:echostream/models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('echostream/embedded_player');

  test('Only an accepted benchmark can collect its report once', () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var stops = 0;
    var reject = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'start') {
        if (reject) throw PlatformException(code: 'benchmark_options');
        return 15;
      }
      if (call.method == 'stop') {
        stops++;
        return {'presentationRunId': 'accepted'};
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final player = EmbeddedPlayer();
    addTearDown(player.dispose);
    await player.startBenchmark('pc', 1920, 1080);
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('playerEvent', {'texture': 15, 'type': 'ended'}),
      ),
      (_) {},
    );
    expect(player.texture, isNull);
    expect((await player.finishBenchmark())?['presentationRunId'], 'accepted');
    expect(await player.finishBenchmark(), isNull);
    reject = true;
    await expectLater(player.startBenchmark('pc', 1920, 1080),
        throwsA(isA<PlatformException>()));
    expect(await player.finishBenchmark(), isNull);
    expect(stops, 1);
  });

  test('Cancellation during benchmark startup closes a late session once',
      () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final sent = Completer<void>();
    final response = Completer<int>();
    var stops = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'start') {
        sent.complete();
        return response.future;
      }
      if (call.method == 'stop') stops++;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final player = EmbeddedPlayer();
    addTearDown(player.dispose);
    final cancelled = player.startBenchmark('pc', 1920, 1080);
    expect(await player.finishBenchmark(), isNull);
    await cancelled;
    expect(sent.isCompleted, isFalse);
    final pending = player.startBenchmark('pc', 1920, 1080);
    await sent.future;
    expect(await player.finishBenchmark(), isNull);
    expect(stops, 0);
    response.complete(17);
    await pending;
    expect(player.texture, isNull);
    expect(stops, 1);
  });

  test('Gameplay benchmark sends the profile without cached test controls',
      () async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final starts = <Map<Object?, Object?>>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'start') {
        starts.add(Map<Object?, Object?>.from(call.arguments as Map));
        return 41;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final player = EmbeddedPlayer();
    addTearDown(player.dispose);
    for (final mode in ['custom', 'gameplay', 'experimental']) {
      await player.startBenchmark('pc', 1920, 1080,
          profile: 'title',
          settingsMode: mode,
          rates: const {'fps': 120, 'mbps': 80},
          pacing: BenchmarkPacing.adaptive,
          ultraLowLatency: true,
          adaptiveVariant: mode == 'experimental' ? null : 'budget_only',
          adaptiveLeadHundredths: mode == 'custom' ? null : 75,
          adaptiveDeadlineFloor: false);
    }
    expect(starts.first['benchmarkAdaptiveVariant'], 'budget_only');
    expect(starts.first.containsKey('profile'), isFalse);
    expect(starts.last['benchmarkAdaptiveLeadHundredths'], 75);
    expect(starts.last['benchmarkDeadlineFloor'], isFalse);
    expect(starts[1]['profile'], 'title');
    expect(starts[1]['benchmarkMode'], 'gameplay');
    for (final key in [
      'benchmarkCapture',
      'benchmarkPacing',
      'benchmarkRates',
      'benchmarkUltraLowLatency',
      'benchmarkAdaptiveLeadHundredths',
      'benchmarkAdaptiveVariant',
      'benchmarkDeadlineFloor',
    ]) {
      expect(starts[1].containsKey(key), isFalse, reason: key);
    }
    await player.stop();
  });

  testWidgets('The player shows Lite and Full metrics without intercepting input',
      (tester) async {
    final metrics = ValueNotifier<String?>(null);
    var taps = 0;
    await tester.pumpWidget(MaterialApp(
      home: InlineGamePlayer(
        aspectRatio: 16 / 9,
        fullscreen: true,
        instantFullscreen: true,
        video: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => taps++,
          child: const SizedBox.expand(),
        ),
        details: const SizedBox.shrink(),
        metrics: metrics,
      ),
    ));

    metrics.value = 'FPS 120';
    await tester.pump();
    expect(find.text('FPS 120'), findsOneWidget);
    await tester.tapAt(tester.getCenter(find.text('FPS 120')));
    expect(taps, 1);

    metrics.value = 'FPS 120\nDecode: 1 ms';
    await tester.pump();
    expect(find.text('FPS 120\nDecode: 1 ms'), findsOneWidget);

    metrics.value = null;
    await tester.pump();
    expect(find.textContaining('FPS 120'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    metrics.dispose();
  });

  test('Embedded player requires a frame and host confirmation before launch',
      () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var probes = 0;
    var hostReady = false;
    final modes = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'start':
          if (call.arguments['benchmark'] != true) {
            expect(call.arguments['emulateDualShock4'], isTrue);
          }
          return 41;
        case 'gameReady':
          probes++;
          return hostReady;
        case 'inputMode':
          expect(call.arguments['texture'], 41);
          modes.add(call.arguments['mode'] as String);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final player = EmbeddedPlayer();
    addTearDown(player.dispose);
    var mouseExits = 0;
    player.onControllerMouseExit = () => mouseExits++;
    await player.start(
      const Game('fez', 'FEZ', null, null, nativeId: 224760),
      'pc', 'profile', 1920, 1080, resumeOnly: false, emulateDualShock4: true,
    );
    expect(await player.finishBenchmark(), isNull);
    expect(player.texture, 41);
    expect(await player.gameReady(), isFalse);
    expect(probes, 0);

    Future<void> event(int texture, String type, [Object? value]) => messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('playerEvent', {'texture': texture, 'type': type, 'value': value}),
      ),
      (_) {},
    );
    await event(40, 'frame');
    expect(await player.gameReady(), isFalse);
    expect(probes, 0);
    await event(41, 'frame');
    expect(await player.gameReady(), isFalse);
    hostReady = true;
    expect(await player.gameReady(), isTrue);
    expect(probes, 2);
    await event(40, 'exitControllerMouse');
    expect(mouseExits, 0);
    await event(41, 'exitControllerMouse');
    expect(mouseExits, 1);
    expect(player.controllerMouseExitRevision, 1);
    player.inputMode('gameplay');
    player.inputMode('preview');
    await Future<void>.delayed(Duration.zero);
    expect(modes, ['gameplay', 'preview']);
    expect(player.texture, 41);

    var playerRebuilds = 0;
    player.addListener(() => playerRebuilds++);
    await event(40, 'metrics', 'Old session');
    expect(player.metrics.value, isNull);
    await event(41, 'metrics', 'FPS 120');
    expect(player.metrics.value, 'FPS 120');
    await event(41, 'metrics', 'Rendering frame rate: 120.00 FPS\nDecode: 1 ms');
    expect(player.metrics.value, contains('\nDecode: 1 ms'));
    expect(playerRebuilds, 0);
    await player.stop();
    expect(player.metrics.value, isNull);

    await player.startBenchmark('pc', 1920, 1080);
    await event(40, 'benchmarkMetrics', {'receivedFps': 10.0});
    expect(player.benchmarkMetrics.value, isNull);
    await event(41, 'benchmarkMetrics', {'receivedFps': 119.5});
    expect(player.benchmarkMetrics.value?['receivedFps'], 119.5);
    await player.finishBenchmark();
    expect(player.benchmarkMetrics.value, isNull);
  });
}

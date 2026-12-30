import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:echostream/demo_session.dart';
import 'package:echostream/embedded_player.dart';
import 'package:echostream/models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('echostream/embedded_player');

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

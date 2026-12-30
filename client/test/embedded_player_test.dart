import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:echostream/embedded_player.dart';
import 'package:echostream/models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('echostream/embedded_player');

  test('Embedded player requires a frame and host confirmation before launch',
      () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var probes = 0;
    var hostReady = false;
    final modes = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'start':
          expect(call.arguments['emulateDualShock4'], isTrue);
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

    Future<void> event(int texture, String type) => messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('playerEvent', {'texture': texture, 'type': type}),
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
    await player.stop();
  });
}

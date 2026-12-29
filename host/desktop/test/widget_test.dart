// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:echostream_host/host_backend.dart';
import 'package:echostream_host/main.dart';
import 'package:echostream_host/steam_library.dart';
import 'package:echostream_host/windows_gamepad.dart';

class _FakeHost implements HostBackend {
  static const game = SteamGame('1091500', 'Cyberpunk 2077');

  @override
  final name = 'Gaming PC';
  @override
  final engineAvailable = true;
  @override
  bool isRunning = false;
  String? pin;
  String password = '';
  bool published = false;
  bool hidden = false;
  bool installed = true;
  GamepadSupport gamepads = GamepadSupport.ready;
  int gamepadInstalls = 0;
  final devices = <PairedDevice>[];

  @override
  Future<void> start() async {
    isRunning = true;
    if (installed && !hidden) published = true;
  }

  @override
  Future<void> stop() async => isRunning = false;
  @override
  Future<GamepadSupport> gamepadSupport() async => gamepads;
  @override
  Future<bool> installGamepadSupport() async {
    gamepadInstalls++;
    gamepads = GamepadSupport.ready;
    return false;
  }

  @override
  Future<bool> hasPairingPassword() async => password.isNotEmpty;
  @override
  Future<void> setPairingPassword(String value) async => password = value;

  @override
  Future<void> pair(String pin) async {
    this.pin = pin;
    devices.add(const PairedDevice(uuid: 'phone', name: 'Echo phone'));
  }

  @override
  Future<void> removeDevice(String uuid) async =>
      devices.removeWhere((device) => device.uuid == uuid);

  @override
  Future<void> setStreamingPermission(String uuid, bool allowed) async {
    final index = devices.indexWhere((device) => device.uuid == uuid);
    final device = devices[index];
    devices[index] =
        PairedDevice(uuid: uuid, name: device.name, streamingAllowed: allowed);
  }

  @override
  Future<void> publish(SteamGame game, bool publish) async {
    expect(game.uuid, _FakeHost.game.uuid);
    published = publish;
    hidden = !publish;
  }

  @override
  Future<HostSnapshot> snapshot() async => (
        devices: List.of(devices),
        published: {if (published) game.uuid},
        managed: [if (published) game]
      );

  @override
  Future<SteamGame> setGameExecutable(SteamGame game, String? path) async =>
      game.withExecutable(path);

  @override
  Future<List<SteamGame>> installedGames() async {
    if (isRunning && installed && !hidden) published = true;
    return [if (installed) game];
  }
}

void main() {
  Future<void> mountHost(WidgetTester tester, HostBackend backend) async {
    tester.view.physicalSize = const Size(1024, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(HostApp(backend: backend));
    await tester.pumpAndSettle();
  }

  testWidgets('The host starts, pairs a phone, and revokes its access',
      (tester) async {
    final backend = _FakeHost();
    await mountHost(tester, backend);
    expect(find.text('EchoStream Host'), findsOneWidget);
    await tester.tap(find.text('Start host'));
    await tester.pumpAndSettle();
    expect(find.text('Stop host'), findsOneWidget);
    await tester.tap(find.text('Devices'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'EchoStream PIN'), '0123');
    await tester.tap(find.text('Pair'));
    await tester.pumpAndSettle();
    expect(backend.pin, '0123');
    expect(find.text('Echo phone'), findsOneWidget);
    await tester.tap(find.text('Allow streaming'));
    await tester.pumpAndSettle();
    expect(backend.devices.single.streamingAllowed, isTrue);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Remove Echo phone?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(backend.devices, isEmpty);
    expect(find.text('No paired devices.'), findsOneWidget);
  });

  testWidgets('Gamepad setup is available with the host stopped',
      (tester) async {
    final backend = _FakeHost()..gamepads = GamepadSupport.missing;
    await mountHost(tester, backend);
    final setup = find.widgetWithText(FilledButton, 'Set up');
    expect(tester.widget<FilledButton>(setup).onPressed, isNotNull);
    await tester.tap(find.text('Start host'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(setup).onPressed, isNull);
    await tester.tap(find.text('Stop host'));
    await tester.pumpAndSettle();
    await tester.tap(setup);
    await tester.pumpAndSettle();
    expect(backend.gamepadInstalls, 1);
    expect(find.text('Ready for streaming'), findsOneWidget);
    expect(setup, findsNothing);
  });

  testWidgets('Paired devices show the controller names reported for streaming',
      (tester) async {
    final backend = _FakeHost()
      ..devices.add(const PairedDevice(
        uuid: 'phone',
        name: 'Echo phone',
        controllers: [
          'EchoController (Xbox)',
          'EchoController (PS)',
          'EchoController (Generic)',
        ],
      ));
    await mountHost(tester, backend);
    await tester.tap(find.text('Start host'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Devices'));
    await tester.pumpAndSettle();
    expect(find.text('EchoController (Xbox)\nEchoController (PS)\nEchoController (Generic)'),
        findsOneWidget);
  });

  testWidgets('Installed games are shared by default and can be hidden',
      (tester) async {
    final backend = _FakeHost();
    await mountHost(tester, backend);
    await tester.tap(find.text('Start host'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Library'));
    await tester.pumpAndSettle();

    final publish = find.byKey(const ValueKey('publish-1091500'));
    expect(tester.widget<SwitchListTile>(publish).value, isTrue);
    expect(find.text('Published'), findsOneWidget);

    backend.installed = false;
    await tester.tap(find.text('Scan Steam'));
    await tester.pumpAndSettle();
    expect(find.text('Published (no longer installed)'), findsOneWidget);
    await tester.tap(publish);
    await tester.pumpAndSettle();
    expect(backend.published, isFalse);
    expect(publish, findsNothing);

    backend.installed = true;
    await tester.tap(find.text('Scan Steam'));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(publish).value, isFalse);
  });
}

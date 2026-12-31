import 'dart:convert';
import 'dart:io';

import 'package:echostream_host/host_backend.dart';
import 'package:echostream_host/steam_library.dart';
import 'package:echostream_host/windows_credential.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory sandbox;

  setUp(() async {
    sandbox = await Directory.systemTemp.createTemp('echostream-host-test-');
  });

  tearDown(() async => sandbox.delete(recursive: true));

  test('Scans installed games across Steam libraries and keeps stable IDs',
      () async {
    final root = Directory(p.join(sandbox.path, 'Steam'));
    final secondary = Directory(p.join(sandbox.path, 'Second Library'));
    Future<void> manifest(Directory library, int id, String title,
        {bool installed = true, int flags = 4}) async {
      final steamapps = Directory(p.join(library.path, 'steamapps'));
      await steamapps.create(recursive: true);
      if (installed) {
        await Directory(p.join(steamapps.path, 'common', 'game-$id'))
            .create(recursive: true);
      }
      await File(p.join(steamapps.path, 'appmanifest_$id.acf')).writeAsString(
          '"AppState" { "appid" "$id" "name" ${jsonEncode(title)} '
          '"StateFlags" "$flags" "installdir" "game-$id" }');
    }

    await manifest(root, 1245620, 'Elden Ring');
    await manifest(secondary, 1091500, 'Cyberpunk 2077');
    await manifest(secondary, 1245620, 'Duplicate');
    await manifest(secondary, 1174180, 'Missing files', installed: false);
    await manifest(secondary, 1086940, 'Partially installed', flags: 2);
    await manifest(root, 228980, 'Steamworks Common Redistributables');
    await File(p.join(secondary.path, 'steamapps', 'appmanifest_42.acf'))
        .writeAsString('"AppState" { "name"');
    await File(p.join(root.path, 'steamapps', 'libraryfolders.vdf'))
        .writeAsString('"libraryfolders" {'
            '"0" { "path" ${jsonEncode(root.path)} }'
            '"1" { "path" ${jsonEncode(secondary.path)} } }');

    final library = SteamLibrary();
    final games = await library.scan(root.path);
    expect(games.map((game) => game.name), ['Cyberpunk 2077', 'Elden Ring']);
    final before = games.first.uuid;
    await manifest(secondary, 1091500, 'Cyberpunk 2077 Ultimate Edition');
    expect((await library.scan(root.path)).first.uuid, before);
  });

  test('Engine configuration isolates local files and disables port forwarding',
      () {
    final config = engineConfiguration('Gaming PC\nport = 5 # comment');
    expect(config, contains('\nport = 48189\n'));
    expect(config, contains('origin_web_ui_allowed = pc'));
    expect(config, contains('upnp = disabled'));
    expect(config, contains('install_steam_audio_drivers = disabled'));
    expect(config, isNot(contains('\nport = 5')));
  });

  test(
      'Steam reconciliation adds installs, removes uninstalls and respects hidden games',
      () {
    const removed = SteamGame('1', 'Uninstalled');
    const hidden = SteamGame('2', 'Hidden');
    const unreadable = SteamGame('3', 'Unreadable manifest');
    const existing = SteamGame('4', 'Still installed');
    const added = SteamGame('5', 'New install');
    final changes = steamCatalogChanges(
      current: [removed, hidden, unreadable, existing],
      installed: [hidden, existing, added],
      hidden: {'2'},
      unreadableAppIds: {'3'},
    );
    expect(changes.remove, [removed.uuid, hidden.uuid]);
    expect(changes.upsert, [added]);
  });

  test('Steam discovery rejects a scan with a disconnected registered library',
      () async {
    final apps = await Directory(p.join(sandbox.path, 'steamapps')).create();
    final missing = p.join(sandbox.path, 'Disconnected drive');
    await File(p.join(apps.path, 'libraryfolders.vdf')).writeAsString(
        '"libraryfolders" { "1" { "path" ${jsonEncode(missing)} } }');
    await expectLater(SteamLibrary().discover(sandbox.path), throwsStateError);
  });

  test('Direct launch accepts only executables inside the game folder',
      () async {
    final install = await Directory(p.join(sandbox.path, 'Game')).create();
    final executable =
        await File(p.join(install.path, 'Game.exe')).writeAsString('');
    final outside =
        await File(p.join(sandbox.path, 'Other.exe')).writeAsString('');
    await File(p.join(install.path, 'readme.txt')).writeAsString('');
    final game = SteamGame('42', 'Game', installDirectory: install.path);

    final path = await game.resolveExecutable('Game.exe');
    expect(path, await executable.resolveSymbolicLinks());
    expect(game.withExecutable(path).relativeExecutable, 'Game.exe');
    expect(game.withExecutable(path).engineCommand, '"$path"');
    await expectLater(
        game.resolveExecutable(outside.path), throwsFormatException);
    await expectLater(
        game.resolveExecutable('readme.txt'), throwsFormatException);
    await expectLater(
        game.resolveExecutable('Missing.exe'), throwsFormatException);
  });

  test('Engine credential round-trips through current-user Windows DPAPI',
      () async {
    final file = File(p.join(sandbox.path, 'engine.dpapi'));
    final credential = WindowsCredential(file);
    expect(await credential.read(), isNull);
    await credential.write('test-only local engine password');
    expect(await credential.read(), 'test-only local engine password');
    expect(latin1.decode(await file.readAsBytes()),
        isNot(contains('test-only local engine password')));
  }, skip: !Platform.isWindows);
}

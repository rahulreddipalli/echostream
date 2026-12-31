import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data' show BytesBuilder;

import 'package:path/path.dart' as p;

import 'steam_library.dart';
import 'windows_credential.dart';
import 'windows_gamepad.dart';

// GameStream derives the remaining service ports from this HTTP base port.
const _engineBasePort = 48189;
const _engineAdminPort = _engineBasePort + 1;

typedef Json = Map<String, dynamic>;
typedef HostSnapshot = ({
  List<PairedDevice> devices,
  Set<String> published,
  List<SteamGame> managed
});

class PairedDevice {
  const PairedDevice(
      {required this.uuid, required this.name, this.streamingAllowed = false,
      this.controllers = const []});

  final String uuid;
  final String name;
  final bool streamingAllowed;
  final List<String> controllers;
}

abstract interface class HostBackend {
  String get name;
  bool get isRunning;
  bool get engineAvailable;
  Future<void> start();
  Future<void> stop();
  Future<GamepadSupport> gamepadSupport();
  Future<bool> installGamepadSupport();
  Future<bool> hasPairingPassword();
  Future<void> setPairingPassword(String password);
  Future<HostSnapshot> snapshot();
  Future<void> pair(String pin);
  Future<void> setStreamingPermission(String uuid, bool allowed);
  Future<void> removeDevice(String uuid);
  Future<void> publish(SteamGame game, bool publish);
  Future<SteamGame> setGameExecutable(SteamGame game, String? path);
  Future<List<SteamGame>> installedGames();
}

/// Operates the app's bundled GameStream engine over a pinned loopback connection.
class LocalHostBackend implements HostBackend {
  LocalHostBackend()
      : _engine = File(p.join(
            p.dirname(Platform.resolvedExecutable),
            'engine',
            'echostream_host_engine.exe')),
        _data = Directory(p.join(
            Platform.environment['LOCALAPPDATA'] ??
                p.dirname(Platform.resolvedExecutable),
            'EchoStream Host'));

  static const _username = 'echostream-host';

  final File _engine;
  final Directory _data;
  final _steam = SteamLibrary();
  Process? _process;
  _LocalEngineApi? _api;
  Future<void> _catalogWork = Future.value();
  Directory? _scanDirectory;
  StreamSubscription<FileSystemEvent>? _scanRequests;
  List<SteamGame>? lastScan;

  Future<T> _catalogOperation<T>(Future<T> Function() action) {
    final next = _catalogWork.then((_) => action());
    _catalogWork =
        next.then<void>((_) {}, onError: (Object _, StackTrace __) {});
    return next;
  }

  void _watchCatalogScans(Directory directory) {
    _scanDirectory = directory;
    _scanRequests =
        directory.watch(events: FileSystemEvent.create).listen((event) {
      final ticket = RegExp(r'^([a-fA-F0-9-]{36})\.request$')
          .firstMatch(p.basename(event.path))
          ?.group(1);
      if (ticket != null) unawaited(_answerCatalogScan(directory, ticket));
    });
  }

  Future<void> _answerCatalogScan(Directory directory, String ticket) async {
    var answer = 'failed';
    try {
      await _catalogOperation(() async {
        if (_scanDirectory != directory || _api == null) {
          throw StateError('The catalog engine is unavailable.');
        }
        await _scanInstalledGames();
      });
      answer = 'complete';
    } catch (_) {
      // The client keeps its last complete library when discovery fails.
    }
    if (_scanDirectory != directory) return;
    final temp = File(p.join(directory.path, '$ticket.tmp'));
    try {
      await temp.writeAsString(answer, flush: true);
      await temp.rename(p.join(directory.path, '$ticket.result'));
    } on FileSystemException {
      // The engine may have stopped while the scan was pending.
    }
  }

  Future<void> _stopCatalogScans() async {
    final directory = _scanDirectory;
    _scanDirectory = null;
    final requests = _scanRequests;
    _scanRequests = null;
    await requests?.cancel();
    if (directory == null) return;
    try {
      await for (final entry in directory.list(followLinks: false)) {
        if (entry is File &&
            RegExp(r'^[a-fA-F0-9-]{36}\.(request|result|tmp)$')
                .hasMatch(p.basename(entry.path))) {
          await entry.delete();
        }
      }
      await directory.delete();
    } on FileSystemException {
      // A late response or an engine stop can overlap directory cleanup.
    }
  }

  @override
  String get name => Platform.localHostname;
  @override
  bool get isRunning => _process != null && _api != null;
  @override
  bool get engineAvailable => Platform.isWindows && _engine.existsSync();

  @override
  Future<GamepadSupport> gamepadSupport() => WindowsGamepad.status();
  @override
  Future<bool> installGamepadSupport() => WindowsGamepad.install();

  File _file(String basename) => File(p.join(_data.path, basename));
  Map<String, String> get _engineEnvironment =>
      {'ECHOSTREAM_HOST_DATA': _data.path};

  @override
  Future<void> start() async {
    if (_process != null) return;
    if (!engineAvailable) {
      throw StateError(
          'The EchoStream Host engine is missing from this build.');
    }
    for (final port in [
      _engineBasePort - 5,
      _engineBasePort,
      _engineAdminPort,
      _engineBasePort + 21,
    ]) {
      if (await _portInUse(port)) {
        throw StateError(
            'EchoStream Host needs TCP port $port, which is already in use.');
      }
    }

    await _data.create(recursive: true);
    final apps = _file('apps.json');
    if (!await apps.exists()) {
      await apps.writeAsString('{"version":2,"apps":[]}', flush: true);
    }
    final config = _file('echostream.conf');
    // Relative paths are anchored at the engine's private appdata directory.
    await config.writeAsString(engineConfiguration(name), flush: true);

    final credentials = _file('engine-credentials.json');
    final savedPassword = WindowsCredential(_file('controller.dpapi'));
    var password = await savedPassword.read();
    if (password == null) {
      if (await credentials.exists()) {
        throw StateError('This host’s local engine credential is unavailable.');
      }
      final random = Random.secure();
      password = base64UrlEncode(List.generate(32, (_) => random.nextInt(256)));
      await savedPassword.write(password);
    }
    if (!await credentials.exists()) {
      final result = await Process.run(
        _engine.path,
        [config.path, '--creds', _username, password],
        environment: _engineEnvironment,
        workingDirectory: _engine.parent.path,
      );
      if (result.exitCode != 0 || !await credentials.exists()) {
        throw StateError('Could not set up local engine authentication.');
      }
    }

    final scanDirectory = await _data.createTemp('catalog-scan-');
    _watchCatalogScans(scanDirectory);
    final Process process;
    try {
      process = await Process.start(
        _engine.path,
        [config.path, '--managed-host'],
        environment: {
          ..._engineEnvironment,
          'ECHOSTREAM_PAIRING_PASSWORD': await _pairingPassword.read() ?? '',
          'ECHOSTREAM_CATALOG_IPC': scanDirectory.path,
        },
        workingDirectory: _engine.parent.path,
      );
    } catch (_) {
      await _stopCatalogScans();
      rethrow;
    }
    _process = process;
    unawaited(process.stdout.drain<void>());
    unawaited(process.stderr.drain<void>());
    unawaited(process.exitCode.then((_) {
      if (identical(_process, process)) {
        _process = null;
        _api = null;
        unawaited(_stopCatalogScans());
      }
    }));
    final local =
        _LocalEngineApi(_file('engine-cert.pem'), _username, password);
    final deadline = Stopwatch()..start();
    while (identical(_process, process) &&
        deadline.elapsed < const Duration(seconds: 25)) {
      try {
        await local.get('/api/apps');
        if (!identical(_process, process)) break;
        _api = local;
        break;
      } on SocketException {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      } on TimeoutException {
        break;
      } catch (_) {
        await stop();
        rethrow;
      }
    }
    if (identical(_process, process) && identical(_api, local)) {
      try {
        await installedGames();
      } catch (_) {
        throw StateError('Host started. Scan Steam to retry publishing games.');
      }
      return;
    }
    await stop();
    throw StateError(
        'The engine did not start. See engine.log in the EchoStream Host data folder.');
  }

  @override
  Future<void> stop() async {
    final process = _process;
    _api = null;
    if (process == null) return;
    await process.stdin.close();
    try {
      await process.exitCode.timeout(const Duration(seconds: 3));
    } on TimeoutException {
      process.kill();
      await process.exitCode;
    }
    if (identical(_process, process)) _process = null;
    await _stopCatalogScans();
  }

  Future<bool> _portInUse(int port) async {
    try {
      final socket = await Socket.connect(InternetAddress.loopbackIPv4, port,
          timeout: const Duration(milliseconds: 250));
      socket.destroy();
      return true;
    } on SocketException {
      return false;
    } on TimeoutException {
      return false;
    }
  }

  _LocalEngineApi get _ready =>
      _api ?? (throw StateError('Start EchoStream Host first.'));

  WindowsCredential get _pairingPassword =>
      WindowsCredential(_file('pairing-password.dpapi'));

  @override
  Future<bool> hasPairingPassword() async =>
      (await _pairingPassword.read())?.isNotEmpty ?? false;

  @override
  Future<void> setPairingPassword(String password) async {
    if (password.length > 64 ||
        password.codeUnits.any((unit) => unit < 32 || unit > 126)) {
      throw const FormatException('Use up to 64 printable ASCII characters.');
    }
    await _data.create(recursive: true);
    final restart = isRunning;
    if (password.isNotEmpty) {
      await _pairingPassword.write(password);
    } else if (await _pairingPassword.file.exists()) {
      await _pairingPassword.file.delete();
    }
    if (restart) {
      await stop();
      await start();
    }
  }

  @override
  Future<HostSnapshot> snapshot() async {
    final api = _ready;
    final devices = await api.get('/api/clients/list');
    final apps = _rows(await api.get('/api/apps'), 'apps');
    return (
      devices: [
        for (final device in _rows(devices, 'named_certs'))
          if (device
              case {'uuid': final String uuid, 'name': final String name})
            PairedDevice(
                uuid: uuid,
                name: name.isEmpty ? 'Paired device' : name,
                controllers: [
                  for (final profile
                      in (device['echo_controllers'] as String? ?? '').split(''))
                    if (profile == 'p') 'EchoController (PS)'
                    else if (profile == 'x') 'EchoController (Xbox)'
                    else if (profile == 'g') 'EchoController (Generic)',
                ],
                streamingAllowed: (device as Map)['streaming_allowed'] == true),
      ],
      published: {
        for (final app in apps)
          if (app case {'uuid': final String uuid}) uuid,
      },
      managed: [
        for (final app in apps)
          if (app
              case {
                'uuid': final String uuid,
                'echostream-steam-id': final String id,
                'name': final String name
              })
            if (SteamGame(id, name).uuid == uuid)
              SteamGame(id, name,
                  launchCommand: (app as Map)['cmd'] as String? ?? '',
                  installDirectory:
                      app['echostream-install-dir'] as String? ?? '',
                  executable: app['echostream-executable'] as String?),
      ],
    );
  }

  List<dynamic> _rows(Json response, String field) {
    final rows = response[field];
    if (rows is! List) {
      throw const FormatException('The engine returned an invalid list.');
    }
    return rows;
  }

  @override
  Future<void> pair(String pin) {
    if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
      throw const FormatException('Enter the four-digit PIN from EchoStream.');
    }
    return _ready.post('/api/pin', {'pin': pin},
        rejected:
            'No pending pairing accepted that PIN. Start pairing again in EchoStream.');
  }

  @override
  Future<void> removeDevice(String uuid) =>
      _ready.post('/api/clients/unpair', {'uuid': uuid});

  @override
  Future<void> setStreamingPermission(String uuid, bool allowed) =>
      _ready.post('/api/clients/streaming', {'uuid': uuid, 'allowed': allowed});

  @override
  Future<void> publish(SteamGame game, bool publish) =>
      _catalogOperation(() async {
        final api = _ready;
        final hidden = await _readHiddenGames();
        if (publish) {
          hidden.remove(game.appId);
        } else {
          hidden.add(game.appId);
        }
        await _saveHiddenGames(hidden);
        if (!publish) {
          await api.post('/api/apps/delete', {'uuid': game.uuid});
          return;
        }
        await _publishGame(api, game);
      });

  Future<void> _publishGame(_LocalEngineApi api, SteamGame game) =>
      api.post('/api/apps', _gameRow(game));

  Json _gameRow(SteamGame game) => {
        'uuid': game.uuid,
        'name': game.name,
        'echostream-steam-id': game.appId,
        'echostream-install-dir': game.installDirectory,
        if (game.executable case final executable?) ...{
          'echostream-executable': executable,
          'working-dir': SteamGame.escapeEnginePath(p.dirname(executable)),
        } else ...{
          'echostream-executable': '',
          'working-dir': '',
        },
        'cmd': game.engineCommand,
        'auto-detach': true,
        'wait-all': true,
      };

  Future<Set<String>> _readHiddenGames() async {
    final file = _file('hidden-steam-games.json');
    if (!await file.exists()) return {};
    return (jsonDecode(await file.readAsString()) as List)
        .cast<String>()
        .toSet();
  }

  Future<void> _saveHiddenGames(Set<String> hidden) async {
    final temp = _file('hidden-steam-games.json.tmp');
    await temp.writeAsString(jsonEncode(hidden.toList()..sort()), flush: true);
    await temp.rename(_file('hidden-steam-games.json').path);
  }

  Future<Map<String, String>> _readGameExecutables() async {
    final file = _file('steam-launch-overrides.json');
    if (!await file.exists()) return {};
    return (jsonDecode(await file.readAsString()) as Map)
        .cast<String, String>();
  }

  Future<void> _saveGameExecutables(Map<String, String> overrides) async {
    await _data.create(recursive: true);
    final temp = _file('steam-launch-overrides.json.tmp');
    await temp.writeAsString(jsonEncode(overrides), flush: true);
    await temp.rename(_file('steam-launch-overrides.json').path);
  }

  @override
  Future<SteamGame> setGameExecutable(SteamGame game, String? path) =>
      _catalogOperation(() async {
        final updated = game.withExecutable(
            path == null ? null : await game.resolveExecutable(path));
        final previous = await _readGameExecutables();
        final overrides = {...previous};
        if (updated.relativeExecutable case final relative?) {
          overrides[game.appId] = relative;
        } else {
          overrides.remove(game.appId);
        }
        final api = _api;
        final published =
            api != null && (await snapshot()).published.contains(game.uuid);
        await _saveGameExecutables(overrides);
        try {
          if (published) await _publishGame(api, updated);
        } catch (_) {
          await _saveGameExecutables(previous);
          rethrow;
        }
        return updated;
      });

  @override
  Future<List<SteamGame>> installedGames() =>
      _catalogOperation(_scanInstalledGames);

  Future<List<SteamGame>> _scanInstalledGames() async {
    final api = _api;
    final overrides = await _readGameExecutables();
    final scan = await _steam.discover();
    final games = await Future.wait(scan.games.map((game) async {
      final override = overrides[game.appId];
      if (override == null) return game;
      try {
        return game.withExecutable(await game.resolveExecutable(override));
      } on FormatException {
        return game;
      }
    }));
    if (api == null) return lastScan = games;
    final hidden = await _readHiddenGames();
    final current = await snapshot();
    final changes = steamCatalogChanges(
      current: current.managed,
      installed: games,
      hidden: hidden,
      unreadableAppIds: scan.unreadableAppIds,
    );
    if (!identical(api, _api))
      throw StateError('The host changed during the scan.');
    if (changes.remove.isNotEmpty || changes.upsert.isNotEmpty) {
      await api.post('/api/apps/steam-sync', {
        'remove': changes.remove,
        'upsert': changes.upsert.map(_gameRow).toList(),
      });
    }
    return lastScan = games;
  }
}

({List<String> remove, List<SteamGame> upsert}) steamCatalogChanges({
  required List<SteamGame> current,
  required List<SteamGame> installed,
  required Set<String> hidden,
  required Set<String> unreadableAppIds,
}) {
  final found = {for (final game in installed) game.uuid};
  final existing = {for (final game in current) game.uuid: game};
  return (
    remove: [
      for (final game in current)
        if (hidden.contains(game.appId) ||
            !found.contains(game.uuid) &&
                !unreadableAppIds.contains(game.appId))
          game.uuid,
    ],
    upsert: [
      for (final game in installed)
        if (!hidden.contains(game.appId))
          if (!_samePublishedGame(existing[game.uuid], game)) game,
    ],
  );
}

bool _samePublishedGame(SteamGame? published, SteamGame game) =>
    published != null &&
    published.name == game.name &&
    published.installDirectory == game.installDirectory &&
    (published.executable ?? '') == (game.executable ?? '') &&
    published.launchCommand == game.engineCommand;

String engineConfiguration(String name) {
  final safeName = name.replaceAll(RegExp(r'[\r\n#]'), ' ').trim();
  return '''
sunshine_name = ${safeName.isEmpty ? 'EchoStream Host' : safeName}
port = $_engineBasePort
origin_web_ui_allowed = pc
upnp = disabled
install_steam_audio_drivers = disabled
headless_mode = disabled
dd_configuration_option = disabled
enable_input_only_mode = disabled
file_apps = apps.json
file_state = engine-state.json
credentials_file = engine-credentials.json
cert = engine-cert.pem
pkey = engine-key.pem
log_path = engine.log
min_log_level = info
''';
}

class _LocalEngineApi {
  _LocalEngineApi(this.certificate, this.username, this.password);

  final File certificate;
  final String username, password;

  Future<Json> get(String path) => _request('GET', path);

  Future<void> post(String path, Json body, {String? rejected}) async {
    final response = await _request('POST', path, body);
    if (response['status'] != true) {
      throw StateError(rejected ?? 'The engine rejected this change.');
    }
  }

  String? _session;

  Future<HttpClientResponse> _send(
      HttpClient client, String method, String path,
      {Json? body, String? session}) async {
    final uri = Uri(
        scheme: 'https',
        host: '127.0.0.1',
        port: _engineAdminPort,
        path: path);
    final request =
        await client.openUrl(method, uri).timeout(const Duration(seconds: 3));
    request.followRedirects = false;
    if (session != null) request.cookies.add(Cookie('auth', session));
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
    }
    return request
        .close()
        .timeout(Duration(seconds: method == 'POST' ? 20 : 5));
  }

  Future<String> _login(HttpClient client) async {
    final response = await _send(client, 'POST', '/api/login',
        body: {'username': username, 'password': password});
    final session =
        response.cookies.where((cookie) => cookie.name == 'auth').firstOrNull;
    await response.drain<void>().timeout(const Duration(seconds: 5));
    if (response.statusCode != 200 ||
        session == null ||
        session.value.isEmpty) {
      throw StateError('The local engine did not authorize EchoStream Host.');
    }
    return session.value;
  }

  Future<Json> _request(String method, String path, [Json? body]) async {
    final pem = await certificate.readAsString();
    final der = base64Decode(pem.replaceAll(RegExp(r'-----[^-]+-----|\s'), ''));
    final client = HttpClient(context: SecurityContext(withTrustedRoots: false))
      ..connectionTimeout = const Duration(seconds: 2)
      ..findProxy = ((_) => 'DIRECT')
      ..badCertificateCallback = (peer, host, _) =>
          host == '127.0.0.1' &&
          _equal(peer.der, der) &&
          DateTime.now().isAfter(peer.startValidity) &&
          DateTime.now().isBefore(peer.endValidity);
    try {
      _session ??= await _login(client);
      var response =
          await _send(client, method, path, body: body, session: _session);
      if (response.statusCode == HttpStatus.unauthorized) {
        await response.drain<void>().timeout(const Duration(seconds: 5));
        _session = await _login(client);
        response =
            await _send(client, method, path, body: body, session: _session);
      }
      if (response.statusCode != 200) {
        throw StateError(
            'The local engine returned HTTP ${response.statusCode}.');
      }
      final buffer = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 5))) {
        if (buffer.length + chunk.length > 2 * 1024 * 1024) {
          throw const FormatException('The engine response is too large.');
        }
        buffer.add(chunk);
      }
      return Map<String, dynamic>.from(
          jsonDecode(utf8.decode(buffer.takeBytes())) as Map);
    } finally {
      client.close(force: true);
    }
  }

  bool _equal(List<int> first, List<int> second) {
    if (first.length != second.length) return false;
    var different = 0;
    for (var i = 0; i < first.length; i++) {
      different |= first[i] ^ second[i];
    }
    return different == 0;
  }
}

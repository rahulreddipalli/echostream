import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'models.dart';

bool get supportsLiveHost => Platform.isAndroid || Platform.isWindows;
bool get isDesktopClient => Platform.isWindows;

Future<bool> hasEmbeddedStreaming() async {
  if (!Platform.isAndroid) return false;
  try {
    return await const MethodChannel('echostream/stream').invokeMethod<bool>('isEmbedded') ?? false;
  } on MissingPluginException {
    return false;
  } on PlatformException {
    return false;
  }
}

const _originChannel = MethodChannel('echostream/stream');
Future<void> startOriginDiscovery() => _originChannel.invokeMethod<void>('originStart');
Future<void> stopOriginDiscovery() => _originChannel.invokeMethod<void>('originStop');
Future<OriginSnapshot> originSnapshot() async => OriginSnapshot.fromJson(
    Map<String,dynamic>.from((await _originChannel.invokeMethod<Map>('originSnapshot'))!));
Future<String> originPin() async => (await _originChannel.invokeMethod<String>('originPin'))!;
Future<OriginHost> pairOrigin(String uuid, String pin) async => OriginHost.fromJson(
    Map<String,dynamic>.from((await _originChannel.invokeMethod<Map>('originPair', {'uuid': uuid, 'pin': pin}))!));
Future<OriginHost> pairOriginWithPassword(String uuid, String password) async => OriginHost.fromJson(
    Map<String,dynamic>.from((await _originChannel.invokeMethod<Map>('originPairWithPassword', {'uuid': uuid, 'password': password}))!));
Future<void> cancelOriginPair() => _originChannel.invokeMethod<void>('originCancelPair');
Future<OriginHost> addOrigin(String address) async {
  final a = parseOriginAddress(address);
  return OriginHost.fromJson(Map<String,dynamic>.from((await _originChannel.invokeMethod<Map>(
      'originAdd', {'address': a.host, 'port': a.port}))!));
}
Future<void> wakeSavedOrigin(String uuid) => _originChannel.invokeMethod<void>('originWake', {'uuid': uuid});
Future<void> forgetOrigin(String uuid) => _originChannel.invokeMethod<void>('originForget', {'uuid': uuid});
Future<NativeOriginSession?> probeOrigin(String uuid) async {
  final result = await _originChannel.invokeMapMethod<String, Object?>('originProbe', {'uuid': uuid});
  return result == null ? null : NativeOriginSession.fromJson(result);
}

Future<void> closeOriginGame(NativeOriginSession session) =>
    _originChannel.invokeMethod<void>('originCloseGame', {
      'uuid': session.hostUuid, 'appId': session.appId, 'appUuid': session.appUuid,
    });

Future<Map<String,dynamic>> nativeLibrary(String uuid, {bool rescan = false}) async => Map<String,dynamic>.from(
    (await _originChannel.invokeMethod<Map>('originLibrary', {'uuid': uuid, 'rescan': rescan}))!);

Future<void> openStreamingClient(HostSettings settings) async {
  if (Platform.isAndroid) {
    await const MethodChannel('echostream/stream').invokeMethod('openClient');
  } else if (Platform.isWindows) {
    if (!await File(settings.desktopExe).exists()) {
      throw const FileSystemException('Desktop streaming client not found. Check Settings.');
    }
    await Process.start(settings.desktopExe, [], runInShell: false,
        mode: ProcessStartMode.detached);
  } else {
    throw UnsupportedError('Use Android or Windows.');
  }
}

Future<void> wake(HostSettings settings) async {
  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  try {
    socket.broadcastEnabled = true;
    final packet = magicPacket(settings.mac);
    for (var i = 0; i < 3; i++) {
      socket.send(packet, InternetAddress(settings.broadcast), 9);
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
  } finally {
    socket.close();
  }
}

class Storage {
  final FlutterSecureStorage _secure = const FlutterSecureStorage();
  Future<Map<String, List<String>>> readPreferences() async {
    try {
      final raw = await _secure.read(key: 'echo-prefs-v1');
      if (raw == null) return {};
      final data = jsonDecode(raw) as Map;
      return data.map((key, value) => MapEntry(key.toString(), List<String>.from(value as List)));
    } catch (_) { return {}; }
  }
  Future<void> savePreferences(Map<String,List<String>> prefs) =>
    _secure.write(key: 'echo-prefs-v1', value: jsonEncode(prefs));
  Future<HostSettings> settings() async {
    final s = await _secure.read(key: 'host-v1');
    return s == null ? const HostSettings() :
      HostSettings.fromJson(Map<String, dynamic>.from(jsonDecode(s) as Map));
  }
  Future<void> saveSettings(HostSettings s) =>
      _secure.write(key: 'host-v1', value: jsonEncode(s.toJson()));
  Future<String?> selectedOrigin() => _secure.read(key: 'selected-origin-v1');
  Future<void> saveSelectedOrigin(String? uuid) => uuid == null
      ? _secure.delete(key: 'selected-origin-v1')
      : _secure.write(key: 'selected-origin-v1', value: uuid);
  Future<bool> companionDisconnected() async =>
      await _secure.read(key: 'companion-disconnected-v1') == 'true';
  Future<void> setCompanionDisconnected(bool value) =>
      _secure.write(key: 'companion-disconnected-v1', value: value.toString());
  Future<bool?> liveHostsEnabled() async {
    final stored = await _secure.read(key: 'live-hosts-v1');
    return stored == null ? null : stored == 'true';
  }
  Future<void> setLiveHostsEnabled(bool value) =>
      _secure.write(key: 'live-hosts-v1', value: value.toString());
  Future<String?> focusedHost() => _secure.read(key: 'focused-host-v1');
  Future<void> saveFocusedHost(String uuid) => _secure.write(key: 'focused-host-v1', value: uuid);
  Future<NativeOriginSession?> runningHostGame(String uuid) async {
    final raw = await _secure.read(key: 'running-host-game-v1');
    if (raw == null) return null;
    final session = NativeOriginSession.fromJson(jsonDecode(raw) as Map);
    return session.hostUuid == uuid ? session : null;
  }
  Future<void> saveRunningHostGame(NativeOriginSession? session) => session == null
      ? _secure.delete(key: 'running-host-game-v1')
      : _secure.write(key: 'running-host-game-v1', value: jsonEncode({
          'hostUuid': session.hostUuid, 'appId': session.appId, 'appUuid': session.appUuid,
        }));
  Future<List<OriginHost>> savedHosts() async {
    final raw = await _secure.read(key: 'saved-hosts-v1');
    if (raw == null) return [];
    return (jsonDecode(raw) as List)
        .map((item) => OriginHost.fromJson(Map<String, dynamic>.from(item as Map)))
        .where((host) => host.echoStreamHost == true)
        .map((host) => host.lastKnown)
        .toList();
  }
  Future<void> saveHosts(List<OriginHost> hosts) =>
      _secure.write(key: 'saved-hosts-v1', value: jsonEncode(hosts.map((pc) => pc.lastKnown.toJson()).toList()));
  Future<void> rememberConnectedHost(String uuid) =>
      _secure.write(key: 'last-connected-host-v1', value: uuid);
  Future<void> clearConnectedHost(String uuid) async {
    if (await _secure.read(key: 'last-connected-host-v1') == uuid) {
      await _secure.delete(key: 'last-connected-host-v1');
    }
  }

  Future<File> _originCache(String uuid) async {
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    final key = sha256.convert(utf8.encode(uuid)).toString();
    return File('${dir.path}/origin-$key.json');
  }
  Future<Library?> readOriginCache(String uuid) async {
    try {
      final file = await _originCache(uuid);
      final lib = Library.fromJson(Map<String,dynamic>.from(jsonDecode(await file.readAsString()) as Map));
      return lib.hostUuid == uuid ? lib : null;
    } catch (_) { return null; }
  }
  Future<void> writeOriginCache(String uuid, Map<String,dynamic> data, {bool Function()? isCurrent}) async {
    if (data['host_uuid'] != uuid) throw const FormatException('Host identity changed.');
    final file = await _originCache(uuid);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(data), flush: true);
    if (isCurrent?.call() == false) {
      await temp.delete();
      return;
    }
    await temp.rename(file.path);
  }
  Future<void> clearOriginCache(String uuid) async {
    final file = await _originCache(uuid);
    if (await file.exists()) await file.delete();
  }

  Future<File> _cache(HostSettings s) async {
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return File('${dir.path}/library-${s.cacheKey}.json');
  }
  Future<Library?> readCache(HostSettings s) async {
    try {
      final f = await _cache(s);
      return Library.fromJson(Map<String, dynamic>.from(jsonDecode(await f.readAsString()) as Map));
    } catch (_) {
      return null;
    }
  }
  Future<void> forgetCompanion(HostSettings settings) async {
    final file = await _cache(settings);
    if (await file.exists()) await file.delete();
    await _secure.delete(key: 'host-v1');
    await _secure.delete(key: 'companion-disconnected-v1');
  }
  Future<void> writeCache(HostSettings s, Map<String, dynamic> data) async {
    final f = await _cache(s);
    final temp = File('${f.path}.tmp');
    await temp.writeAsString(jsonEncode(data), flush: true);
    await temp.rename(f.path);
  }
}

class HostApi {
  final HostSettings settings;
  HostApi(this.settings);
  Future<Map<String, dynamic>> get(String path) async {
    // Empty trust store: the locally copied SHA-256 certificate is the trust anchor.
    final client = HttpClient(context: SecurityContext(withTrustedRoots: false));
    client.connectionTimeout = const Duration(seconds: 4);
    client.badCertificateCallback = (cert, host, port) =>
        sha256.convert(cert.der).toString() == settings.pin &&
        DateTime.now().isBefore(cert.endValidity) &&
        DateTime.now().isAfter(cert.startValidity);
    try {
      final request = await client.getUrl(Uri.parse(settings.url).resolve(path))
          .timeout(const Duration(seconds: 5));
      request.followRedirects = false;
      request.headers.set('Authorization', 'Bearer ${settings.token}');
      final response = await request.close().timeout(const Duration(seconds: 8));
      if (response.statusCode != 200) {
        throw HttpException('Host returned HTTP ${response.statusCode}');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(const Duration(seconds: 10))) {
        bytes.add(chunk);
        if (bytes.length > 40 * 1024 * 1024) throw const FormatException('Library is too large');
      }
      final value = Map<String, dynamic>.from(jsonDecode(utf8.decode(bytes.takeBytes())) as Map);
      if (value['version'] != 1) throw const FormatException('Host API version not supported');
      return value;
    } finally {
      client.close(force: true);
    }
  }
}

Future<bool> launchStream(HostSettings s, Library lib, Game game, {
  String? artworkPath,
  bool reduceMotion = false,
  bool cinematicLaunch = false,
  bool hostResume = false,
  bool resumeOnly = false,
  bool embeddedClient = false,
  (int, int)? resolution,
  bool useCameraCutout = false,
  (bool, bool)? cameraCutoutProfiles,
}) async {
  if (Platform.isAndroid || embeddedClient) {
    final outcome = await const MethodChannel('echostream/stream').invokeMethod<String>('launch', {
      'hostName': lib.hostName, 'hostUuid': lib.hostUuid,
      'gameName': game.name, 'gameUuid': game.uuid, 'gameId': game.nativeId, 'hdr': game.hdr,
      'profile': gameProfileId(lib.hostUuid, game.id),
      if (artworkPath != null) 'artworkPath': artworkPath,
      'reduceMotion': reduceMotion,
      'cinematicLaunch': cinematicLaunch,
      if (hostResume) 'hostResume': true,
      'resumeOnly': resumeOnly,
      if (useCameraCutout) 'useCameraCutout': true,
      if (cameraCutoutProfiles case (final folded, final unfolded)) ...{
        'useCameraCutoutFolded': folded,
        'useCameraCutoutUnfolded': unfolded,
      },
      if (resolution != null) 'streamWidth': resolution.$1,
      if (resolution != null) 'streamHeight': resolution.$2,
    });
    return outcome == 'connected';
  }
  if (Platform.isWindows) {
    if (game.name.startsWith('-') || lib.hostAddress.startsWith('-')) {
      throw const FormatException('Invalid streaming argument.');
    }
    if (!await File(s.desktopExe).exists()) {
      throw const FileSystemException('Desktop streaming client not found. Check Settings.');
    }
    await Process.start(s.desktopExe, ['stream', lib.hostAddress, game.name],
        runInShell: false, mode: ProcessStartMode.detached);
    return true;
  }
  throw UnsupportedError('Use the Android or Windows build.');
}

List<Map<String,dynamic>> _settingsResult(List? raw) => (raw ?? const [])
    .map((row) => Map<String,dynamic>.from(row as Map)).toList();
Future<List<Map<String,dynamic>>> streamSettingsSnapshot({String? profile}) async =>
    _settingsResult(await _originChannel.invokeMethod<List>('settingsSnapshot', {'profile': profile}));
Future<List<Map<String,dynamic>>> changeStreamSetting(String key, Object value, {String? profile}) async =>
    _settingsResult(await _originChannel.invokeMethod<List>('settingsChange',
      {'key': key, 'value': value, 'profile': profile}));
Future<List<Map<String,dynamic>>> resetStreamProfile(String profile) async =>
    _settingsResult(await _originChannel.invokeMethod<List>('settingsResetProfile', {'profile': profile}));
Future<List<Map<String,dynamic>>> invokeStreamSetting(String key) async =>
    _settingsResult(await _originChannel.invokeMethod<List>('settingsAction', {'key': key}));

Future<Map<String, Object?>> streamLaunchQuality(String? profile) async =>
    await _originChannel.invokeMapMethod<String, Object?>(
      'settingsLaunchQuality', {'profile': profile},
    ) ?? (throw StateError('Stream quality is unavailable'));

Stream<NativeOriginSession?> watchNativeOriginSession() =>
    const EventChannel('echostream/playback').receiveBroadcastStream().map(
      (event) => event == null ? null : NativeOriginSession.fromJson(event as Map),
    );

Future<bool> resumeNativeOriginSession(NativeOriginSession session, {
  bool checkOnly = false,
  bool seamlessHandoff = false,
}) async =>
    await _originChannel.invokeMethod<bool>('resumeActiveStream', {
      'hostUuid': session.hostUuid,
      'appId': session.appId,
      'appUuid': session.appUuid,
      if (checkOnly) 'checkOnly': true,
      if (seamlessHandoff) 'seamlessHandoff': true,
    }) ?? false;

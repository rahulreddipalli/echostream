import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

class Game {
  final String id, name;
  final String? uuid, cover;
  final int? nativeId, steamAppId;
  final bool hdr;
  const Game(this.id, this.name, this.uuid, this.cover, {this.nativeId, this.steamAppId, this.hdr = false});
  factory Game.fromJson(Map<String, dynamic> j) =>
      Game(j['id'] as String, j['name'] as String, j['app_uuid'] as String?,
          j['cover'] as String?, nativeId: j['app_id'] as int?, steamAppId: (j['steam_app_id'] as num?)?.toInt(), hdr: j['hdr'] == true);
  Uint8List? get art {
    try {
      return cover == null ? null : base64Decode(cover!);
    } on FormatException {
      return null;
    }
  }
}

String gameProfileId(String hostId, String gameId) =>
    sha256.convert(utf8.encode(jsonEncode([hostId, gameId]))).toString();

class Library {
  final String hostName, hostUuid, hostAddress;
  final List<Game> games;
  final DateTime? syncedAt;
  Library.fromJson(Map<String, dynamic> j)
      : hostName = j['host_name'] as String,
        hostUuid = j['host_uuid'] as String,
        hostAddress = j['host_address'] as String,
        syncedAt = DateTime.tryParse(j['echo_synced_at'] as String? ?? ''),
        games = (j['games'] as List)
            .map((v) => Game.fromJson(Map<String, dynamic>.from(v as Map)))
            .toList();
}

class HostSettings {
  final String url, token, fingerprint, mac, broadcast, desktopExe;
  const HostSettings({
    this.url = '', this.token = '', this.fingerprint = '',
    this.mac = '', this.broadcast = '255.255.255.255',
    this.desktopExe = r'C:\Program Files\Moonlight Game Streaming\Moonlight.exe',
  });

  factory HostSettings.fromJson(Map<String, dynamic> j) => HostSettings(
    url: j['url'] ?? '', token: j['token'] ?? '',
    fingerprint: j['fingerprint'] ?? '', mac: j['mac'] ?? '',
    broadcast: j['broadcast'] ?? '255.255.255.255',
    desktopExe: j['desktopExe'] ??
        r'C:\Program Files\Moonlight Game Streaming\Moonlight.exe',
  );
  Map<String, String> toJson() => {
    'url': url, 'token': token, 'fingerprint': fingerprint,
    'mac': mac, 'broadcast': broadcast, 'desktopExe': desktopExe,
  };
  String get pin => fingerprint.replaceAll(':', '').toLowerCase().trim();
  String get cacheKey => sha256.convert(utf8.encode('$url|$pin')).toString();
  bool get configured => url.isNotEmpty && token.isNotEmpty && pin.length == 64;
  void validate() {
    final uri = Uri.parse(url);
    if (uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty ||
        uri.query.isNotEmpty || uri.fragment.isNotEmpty ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      throw const FormatException('Enter an HTTPS host URL, e.g. https://192.168.1.50:8765');
    }
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(pin)) {
      throw const FormatException('Enter the 64-character certificate fingerprint.');
    }
    if (token.length < 32) throw const FormatException('Enter the host access token.');
    magicPacket(mac);
    if (!validIPv4(broadcast)) {
      throw const FormatException('Enter a valid IPv4 broadcast address.');
    }
  }
}

Uint8List magicPacket(String mac) {
  final compact = mac.replaceAll(RegExp(r'[:-]'), '');
  if (!RegExp(r'^[0-9a-fA-F]{12}$').hasMatch(compact)) {
    throw const FormatException('Enter the Ethernet MAC as six hexadecimal pairs.');
  }
  final bytes = List.generate(6, (i) =>
      int.parse(compact.substring(i * 2, i * 2 + 2), radix: 16));
  return Uint8List.fromList([
    ...List.filled(6, 255), for (int i = 0; i < 16; i++) ...bytes
  ]);
}


bool validIPv4(String input) {
  final parts = input.split('.');
  return parts.length == 4 && parts.every((p) {
    final n = int.tryParse(p);
    return RegExp(r'^[0-9]{1,3}$').hasMatch(p) && n != null && n >= 0 && n <= 255;
  });
}


class OriginHost {
  final String uuid, name, address, state;
  final bool saved, paired, canWake;
  final bool? echoStreamHost;
  const OriginHost({required this.uuid, required this.name, required this.address,
    required this.state, required this.saved, required this.paired, required this.canWake,
    this.echoStreamHost});
  factory OriginHost.fromJson(Map<String, dynamic> j) => OriginHost(
    uuid: j['uuid'] as String, name: j['name'] as String,
    address: j['address'] as String? ?? '', state: j['state'] as String? ?? 'unknown',
    saved: j['saved'] == true, paired: j['paired'] == true, canWake: j['canWake'] == true,
    echoStreamHost: j['echoStreamHost'] as bool?);
  bool get online => state == 'online';
  String get connectionLabel => online ? 'Online'
    : state == 'offline' ? 'Offline' : 'Checking…';
  OriginHost get lastKnown => OriginHost(uuid: uuid, name: name, address: address,
    state: 'unknown', saved: saved, paired: false, canWake: canWake,
    echoStreamHost: echoStreamHost);
  Map<String, dynamic> toJson() => {
    'uuid': uuid, 'name': name, 'address': address, 'state': state,
    'saved': saved, 'paired': paired, 'canWake': canWake,
    if (echoStreamHost != null) 'echoStreamHost': echoStreamHost,
  };
}

class OriginSnapshot {
  final List<OriginHost> hosts;
  final bool ready, scanning;
  final String? error;
  const OriginSnapshot({this.hosts = const [], this.ready = false, this.scanning = false, this.error});
  factory OriginSnapshot.fromJson(Map<String,dynamic> j) => OriginSnapshot(
    hosts: (j['hosts'] as List).map((h) => OriginHost.fromJson(Map<String,dynamic>.from(h as Map))).toList(),
    ready: j['ready'] == true, scanning: j['scanning'] == true, error: j['error'] as String?);
  List<OriginHost> get saved => {for (final pc in hosts.where((h) => h.saved)) pc.uuid: pc}.values.toList();
  List<OriginHost> get discovered {
    final paired = saved.map((h) => h.uuid).toSet();
    return {for (final pc in hosts.where((h) => !h.saved && h.online && !paired.contains(h.uuid)))
      pc.uuid: pc}.values.toList();
  }
  (String, String) get discoveryMessage {
    final savedCount = saved.length, nearbyCount = discovered.length;
    if (savedCount > 0) {
      if (nearbyCount > 0) return ('Select a PC', '$savedCount saved · $nearbyCount nearby');
      final count = saved.where((pc) => pc.online).length;
      final availability = saved.any((pc) => pc.state == 'unknown') ? 'Checking…'
        : count == 0 ? 'All offline' : savedCount == 1 ? 'Online' : '$count online';
      return ('Select a PC', '$savedCount saved ${savedCount == 1 ? 'PC' : 'PCs'} · $availability');
    }
    if (nearbyCount > 0) return ('Pair a PC', '$nearbyCount nearby ${nearbyCount == 1 ? 'PC' : 'PCs'} found');
    return ('Find a PC', error ?? (scanning ? 'Searching your network…' : ready ? 'No PCs found' : 'Checking your network…'));
  }

}

({String host, int port}) parseOriginAddress(String input) {
  final s = input.trim();
  final uri = Uri.tryParse('http://$s');
  if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty ||
      uri.hasQuery || uri.hasFragment || uri.path.isNotEmpty ||
      uri.port < 1 || uri.port > 65535 || s.contains(RegExp(r'\s'))) {
    throw const FormatException('Enter a host name or IP, optionally with :port.');
  }
  return (host: uri.host, port: uri.hasPort ? uri.port : 48189);
}

/// Identity reported by the embedded player while its streaming session is live.
class NativeOriginSession {
  const NativeOriginSession(this.hostUuid, this.appId, this.appUuid);

  factory NativeOriginSession.fromJson(Map<Object?, Object?> json) =>
      NativeOriginSession(
        json['hostUuid'] as String,
        json['appId'] as int,
        json['appUuid'] as String?,
      );

  final String hostUuid;
  final int appId;
  final String? appUuid;

  bool matches(Game game) {
    final uuid = appUuid;
    final gameUuid = game.uuid;
    if (uuid != null && uuid.isNotEmpty && gameUuid != null && gameUuid.isNotEmpty) {
      return uuid == gameUuid;
    }
    return appId > 0 && appId == game.nativeId;
  }
}

String lastLibrarySync(DateTime? timestamp, DateTime now, {bool compact = false}) {
  if (timestamp == null) return compact ? 'Not synced yet' : 'Library not synced yet';
  final local = timestamp.toLocal(), today = now.toLocal();
  final elapsed = today.difference(local);
  final calendarDays = DateTime.utc(today.year, today.month, today.day)
      .difference(DateTime.utc(local.year, local.month, local.day)).inDays;
  final prefix = compact ? 'Synced' : 'Last synced';
  if (elapsed.inMinutes < 1) return '$prefix just now';
  if (calendarDays == 1 && elapsed.inHours >= 6) return '$prefix yesterday';
  if (elapsed.inHours < 1) return '$prefix ${elapsed.inMinutes}${compact ? 'm' : ' min'} ago';
  if (elapsed.inDays < 1) {
    final hours = elapsed.inHours;
    return '$prefix $hours${compact ? 'h' : hours == 1 ? ' hour' : ' hours'} ago';
  }
  if (calendarDays < 7) return '$prefix $calendarDays days ago';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '$prefix ${local.day} ${months[local.month - 1]}${local.year == today.year ? '' : ' ${local.year}'}';
}

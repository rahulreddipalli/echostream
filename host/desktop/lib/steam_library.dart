import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

class SteamGame {
  const SteamGame(
    this.appId,
    this.name, {
    this.launchCommand = '',
    this.installDirectory = '',
    this.executable,
  });

  final String appId;
  final String name;
  final String launchCommand;
  final String installDirectory;
  final String? executable;

  String get engineCommand =>
      executable == null ? launchCommand : '"${escapeEnginePath(executable!)}"';

  String? get relativeExecutable => executable == null
      ? null
      : p.relative(executable!, from: installDirectory);

  static String escapeEnginePath(String path) => path.replaceAll(r'$', r'$$');

  SteamGame withExecutable(String? path) => SteamGame(appId, name,
      launchCommand: launchCommand,
      installDirectory: installDirectory,
      executable: path);

  Future<String> resolveExecutable(String value) async {
    final path = p.normalize(value.trim());
    if (installDirectory.isNotEmpty &&
        p.extension(path).toLowerCase() == '.exe' &&
        !RegExp(r'["\x00-\x1f]').hasMatch(path)) {
      try {
        final file =
            File(p.isAbsolute(path) ? path : p.join(installDirectory, path));
        final resolved = await file.resolveSymbolicLinks();
        final root = await Directory(installDirectory).resolveSymbolicLinks();
        if (await file.exists() &&
            p.isWithin(root, resolved) &&
            p.extension(resolved).toLowerCase() == '.exe') {
          return resolved;
        }
      } on FileSystemException {
        // A file or its library can disappear between scans.
      }
    }
    throw const FormatException(
        'Choose an .exe inside the installed game folder.');
  }

  String get uuid => const Uuid().v5(
        Namespace.url.value,
        'https://store.steampowered.com/app/$appId',
      );
}

typedef SteamScan = ({List<SteamGame> games, Set<String> unreadableAppIds});

class SteamLibrary {
  Future<String?> installedRoot() async {
    if (!Platform.isWindows) return null;
    final result = await Process.run('reg.exe', [
      'query',
      r'HKCU\Software\Valve\Steam',
      '/v',
      'SteamPath',
    ]);
    final match = RegExp(
      r'^\s*SteamPath\s+REG_SZ\s+(.+)$',
      multiLine: true,
    ).firstMatch(result.stdout.toString());
    if (match != null) return p.normalize(match.group(1)!.trim());
    final programFiles = Platform.environment['ProgramFiles(x86)'];
    return programFiles == null ? null : p.join(programFiles, 'Steam');
  }

  Future<List<SteamGame>> scan([String? root]) async =>
      (await discover(root)).games;

  Future<SteamScan> discover([String? root]) async {
    final steamRoot = root ?? await installedRoot();
    if (steamRoot == null) throw StateError('Steam could not be found.');

    final steam = File(p.join(steamRoot, 'steam.exe'));
    final canLaunch = await steam.exists() && !steam.path.contains('"');
    final libraries = {p.normalize(steamRoot)};
    final folders = File(p.join(steamRoot, 'steamapps', 'libraryfolders.vdf'));
    final configuration = await _read(folders);
    final entries = configuration?['libraryfolders'];
    if (entries is! Map<String, Object> && await folders.exists()) {
      throw const FormatException('Steam library folders could not be read.');
    }
    if (entries is Map<String, Object>) {
      for (final entry in entries.entries) {
        if (int.tryParse(entry.key) == null) continue;
        final path = switch (entry.value) {
          final String path => path,
          {'path': final String path} => path,
          _ => '',
        };
        if (p.isAbsolute(path)) libraries.add(p.normalize(path));
      }
    }

    final games = <String, SteamGame>{};
    final unreadableAppIds = <String>{};
    for (final library in libraries) {
      final apps = Directory(p.join(library, 'steamapps'));
      if (!await apps.exists()) {
        throw StateError('A registered Steam library is unavailable.');
      }
      await for (final entry in apps.list(followLinks: false)) {
        if (entry is! File) continue;
        final match = _manifestName.firstMatch(p.basename(entry.path));
        if (match == null) continue;
        final appId = match.group(1)!;
        if (appId == '228980') continue; // Steamworks Common Redistributables.
        final metadata = (await _read(entry))?['appstate'];
        if (metadata is! Map<String, Object> || metadata['appid'] != appId) {
          unreadableAppIds.add(appId);
          continue;
        }
        final name = metadata['name'];
        final installDir = metadata['installdir'];
        final flags = int.tryParse(metadata['stateflags'].toString());
        if (name is! String ||
            name.trim().isEmpty ||
            flags == null ||
            installDir is! String ||
            installDir.isEmpty ||
            p.basename(installDir) != installDir ||
            installDir == '..' ||
            installDir == '.') {
          unreadableAppIds.add(appId);
          continue;
        }
        if (flags & 4 == 0) continue;
        final directory = Directory(p.join(apps.path, 'common', installDir));
        if (!await directory.exists()) continue;
        String canonical;
        try {
          canonical = await directory.resolveSymbolicLinks();
        } on FileSystemException {
          unreadableAppIds.add(appId);
          continue;
        }
        games.putIfAbsent(
            appId,
            () => SteamGame(appId, name.trim(),
                installDirectory: canonical,
                launchCommand: canLaunch
                    ? '"${SteamGame.escapeEnginePath(steam.path)}" -applaunch $appId'
                    : ''));
      }
    }
    return (
      games: games.values.toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
      unreadableAppIds: unreadableAppIds,
    );
  }

  static final _manifestName = RegExp(
    r'^appmanifest_([1-9][0-9]{0,9})\.acf$',
    caseSensitive: false,
  );

  Future<Map<String, Object>?> _read(File file) async {
    try {
      if (await file.length() > 4 * 1024 * 1024) return null;
      return _ValveKeyValues(await file.readAsString()).read();
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }
}

/// Steam's installed-app manifests and library folders use Valve KeyValues 1.
class _ValveKeyValues {
  _ValveKeyValues(String source) : _tokens = _token.allMatches(source).iterator;

  static final _token = RegExp(
    r'//[^\r\n]*|"((?:[^"\\]|\\.)*)"|([{}])|([^\s{}"]+)',
  );
  final Iterator<RegExpMatch> _tokens;

  Map<String, Object> read([int depth = 0]) {
    if (depth > 32) {
      throw const FormatException('Steam metadata nesting is too deep');
    }
    final output = <String, Object>{};
    while (_tokens.moveNext()) {
      final key = _tokens.current;
      if (key.group(0)!.startsWith('//')) continue;
      if (key.group(2) == '}' && depth > 0) return output;
      final name = _text(key).toLowerCase();
      do {
        if (!_tokens.moveNext()) {
          throw const FormatException('Missing Steam metadata value');
        }
      } while (_tokens.current.group(0)!.startsWith('//'));
      final value = _tokens.current;
      output[name] = value.group(2) == '{' ? read(depth + 1) : _text(value);
    }
    if (depth != 0) {
      throw const FormatException('Unterminated Steam metadata block');
    }
    return output;
  }

  String _text(RegExpMatch token) =>
      token
          .group(1)
          ?.replaceAllMapped(RegExp(r'\\([\\"])'), (m) => m.group(1)!) ??
      token.group(3) ??
      (throw const FormatException('Invalid Steam metadata token'));
}

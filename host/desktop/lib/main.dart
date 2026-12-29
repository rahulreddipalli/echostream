import 'dart:async';

// Keep the same Flutter Material widgets as the Android client.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'host_backend.dart';
import 'steam_library.dart';
import 'windows_gamepad.dart';

void main() => runApp(HostApp(backend: LocalHostBackend()));

class HostApp extends StatelessWidget {
  const HostApp({super.key, required this.backend});

  final HostBackend backend;

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'EchoStream Host',
        debugShowCheckedModeBanner: false,
        themeMode: ThemeMode.system,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        home: _HostHome(backend: backend),
      );

  // Match the Android library's ink, panel and action colours.
  ThemeData _theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final ink = dark ? const Color(0xff000000) : const Color(0xffe9eaef);
    final primary = dark ? const Color(0xffb7c4e7) : const Color(0xff394e8c);
    final green = dark ? const Color(0xff98e7bd) : const Color(0xff23694f);
    final panel = dark ? const Color(0xff14161c) : const Color(0xfff5f6fa);
    final edge = dark ? const Color(0xff3a4355) : const Color(0xffbec6da);
    final scheme = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: brightness,
    ).copyWith(
      surface: ink,
      primary: primary,
      secondary: green,
      surfaceContainer: panel,
      outlineVariant: edge,
    );
    return ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor: ink,
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(110, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
    );
  }
}

class _HostHome extends StatefulWidget {
  const _HostHome({required this.backend});
  final HostBackend backend;

  @override
  State<_HostHome> createState() => _HostHomeState();
}

class _HostHomeState extends State<_HostHome> {
  static const _titles = ['Overview', 'Devices', 'Library'];
  static const _icons = [
    Icons.desktop_windows_outlined,
    Icons.devices_outlined,
    Icons.grid_view_rounded,
  ];

  final _pin = TextEditingController();
  final _password = TextEditingController();
  HostSnapshot _snapshot =
      (devices: const [], published: const {}, managed: const []);
  List<SteamGame> _games = const [];
  Timer? _poll;
  int _page = 0;
  bool _busy = false, _polling = false, _wasRunning = false;
  bool _passwordEnabled = false;
  GamepadSupport? _gamepadSupport;
  String? _error, _notice;

  HostBackend get _host => widget.backend;

  @override
  void initState() {
    super.initState();
    unawaited(_run(() async {
      _games = await _host.installedGames();
      _passwordEnabled = await _host.hasPairingPassword();
      _gamepadSupport = await _host.gamepadSupport();
    }));
    _poll = Timer.periodic(
      const Duration(seconds: 3),
      (_) => unawaited(_refresh()),
    );
  }

  @override
  void dispose() {
    _poll?.cancel();
    _pin.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_busy || _polling) return;
    if (!_host.isRunning) {
      if (_wasRunning) {
        setState(() {
          _wasRunning = false;
          _snapshot =
              (devices: const [], published: const {}, managed: const []);
        });
      }
      return;
    }
    _polling = true;
    try {
      final snapshot = await _host.snapshot();
      if (mounted && !_busy && _host.isRunning) {
        setState(() {
          _snapshot = snapshot;
          if (_host case LocalHostBackend(:final lastScan?)) _games = lastScan;
        });
      }
    } catch (_) {
      // Keep the last successful lists if the engine is restarting or unavailable.
    } finally {
      _polling = false;
    }
  }

  Future<void> _run(
    Future<void> Function() action, {
    bool refresh = false,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await action();
      if (refresh && _host.isRunning) _snapshot = await _host.snapshot();
    } on StateError catch (error) {
      _error = error.message;
    } on FormatException catch (error) {
      _error = error.message;
    } catch (_) {
      _error = 'EchoStream Host could not complete the request.';
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _wasRunning = _host.isRunning;
        });
      }
    }
  }

  void _select(int index) => setState(() => _page = index);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxWidth < 660;
        return Scaffold(
          appBar: AppBar(title: const Text('EchoStream Host')),
          bottomNavigationBar: compact
              ? NavigationBar(
                  selectedIndex: _page,
                  onDestinationSelected: _select,
                  destinations: [
                    for (var i = 0; i < _titles.length; i++)
                      NavigationDestination(
                        icon: Icon(_icons[i]),
                        label: _titles[i],
                      ),
                  ],
                )
              : null,
          body: Row(
            children: [
              if (!compact) ...[
                NavigationRail(
                  extended: box.maxWidth >= 900,
                  selectedIndex: _page,
                  onDestinationSelected: _select,
                  destinations: [
                    for (var i = 0; i < _titles.length; i++)
                      NavigationRailDestination(
                        icon: Icon(_icons[i]),
                        label: Text(_titles[i]),
                      ),
                  ],
                ),
                const VerticalDivider(width: 1),
              ],
              Expanded(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 860),
                    child: ListView(
                      key: PageStorageKey(_titles[_page]),
                      padding: EdgeInsets.all(compact ? 18 : 32),
                      children: [
                        Text(
                          _titles[_page],
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        if (_error != null) ...[
                          const SizedBox(height: 12),
                          Semantics(
                            liveRegion: true,
                            child: Text(
                              _error!,
                              style: TextStyle(color: scheme.error),
                            ),
                          ),
                        ],
                        if (_notice != null) ...[
                          const SizedBox(height: 12),
                          Semantics(liveRegion: true, child: Text(_notice!)),
                        ],
                        const SizedBox(height: 20),
                        ...switch (_page) {
                          1 => _devices(),
                          2 => _library(),
                          _ => _overview(),
                        },
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _overview() => [
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.desktop_windows_outlined, size: 26),
                title: Text(_host.name),
                subtitle: Text(
                  _host.isRunning
                      ? 'Available on your local network'
                      : _host.engineAvailable
                          ? 'Host stopped'
                          : 'Native engine unavailable in this build',
                ),
                trailing: Icon(
                  Icons.circle,
                  size: 10,
                  color: _host.isRunning
                      ? Theme.of(context).colorScheme.secondary
                      : Theme.of(context).disabledColor,
                ),
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _busy || !_host.engineAvailable
                    ? null
                    : () => unawaited(
                          _run(() async {
                            if (_host.isRunning) {
                              await _host.stop();
                              _snapshot = (
                                devices: const [],
                                published: const {},
                                managed: const []
                              );
                            } else {
                              _gamepadSupport = await _host.gamepadSupport();
                              await _host.start();
                            }
                          }, refresh: true),
                        ),
                icon: Icon(
                  _host.isRunning
                      ? Icons.stop_rounded
                      : Icons.play_arrow_rounded,
                ),
                label: Text(_host.isRunning ? 'Stop host' : 'Start host'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _Panel(
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              Icons.sports_esports_outlined,
              color: _gamepadSupport == GamepadSupport.ready
                  ? Theme.of(context).colorScheme.secondary
                  : null,
            ),
            title: const Text('Gamepad support'),
            subtitle: Text(switch (_gamepadSupport) {
              GamepadSupport.ready => 'Ready for streaming',
              GamepadSupport.missing => _host.isRunning
                  ? 'Stop the host to set up gamepad support'
                  : 'Set up virtual gamepads for streamed games',
              GamepadSupport.inactive => 'Restart Windows to activate the driver',
              GamepadSupport.unknown => 'Driver status unavailable',
              null => 'Checking driver status…',
            }),
            trailing: _gamepadSupport == GamepadSupport.missing
                ? FilledButton(
                    onPressed: _busy || _host.isRunning
                        ? null
                        : () => unawaited(_run(_installGamepadSupport)),
                    child: const Text('Set up'),
                  )
                : null,
          ),
        ),
        const SizedBox(height: 16),
        _Panel(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.devices_outlined),
                title: const Text('Paired devices'),
                trailing: Text(_snapshot.devices.length.toString()),
                onTap: () => _select(1),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.grid_view_rounded),
                title: const Text('Published games'),
                trailing: Text(_snapshot.published.length.toString()),
                onTap: () => _select(2),
              ),
            ],
          ),
        ),
      ];

  Future<void> _installGamepadSupport() async {
    final restart = await _host.installGamepadSupport();
    _gamepadSupport = await _host.gamepadSupport();
    if (restart) {
      _notice = 'Restart Windows to finish gamepad setup.';
    } else if (_gamepadSupport == GamepadSupport.ready) {
      _notice = 'Gamepad support is ready.';
    } else {
      throw StateError('Windows has yet to activate the gamepad driver.');
    }
  }

  List<Widget> _devices() => [
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Pair a device',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(
                _host.isRunning
                    ? 'Select this PC in EchoStream and enter the PIN shown there.'
                    : 'Start the host to pair a device.',
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: 210,
                child: TextField(
                  controller: _pin,
                  enabled: _host.isRunning && !_busy,
                  decoration: const InputDecoration(
                    labelText: 'EchoStream PIN',
                    counterText: '',
                  ),
                  keyboardType: TextInputType.number,
                  maxLength: 4,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onSubmitted:
                      _host.isRunning && !_busy ? (_) => _pair() : null,
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _host.isRunning && !_busy ? _pair : null,
                child: const Text('Pair'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Paired devices',
                  style: Theme.of(context).textTheme.titleLarge),
              if (_snapshot.devices.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text('No paired devices.'),
                ),
              for (final device in _snapshot.devices)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.devices_outlined),
                  title: Text(device.name),
                  subtitle: device.controllers.isEmpty
                      ? null
                      : Text(device.controllers.join('\n')),
                  trailing: Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: _busy ? null : () => _setStreaming(device),
                        child: Text(device.streamingAllowed
                            ? 'Disable streaming'
                            : 'Allow streaming'),
                      ),
                      TextButton(
                        onPressed: _busy ? null : () => _remove(device),
                        child: const Text('Remove'),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Pairing password',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(_passwordEnabled
                  ? 'Password pairing is enabled on the local network.'
                  : 'Enable password pairing for devices on the local network.'),
              const SizedBox(height: 12),
              SizedBox(
                width: 320,
                child: TextField(
                  controller: _password,
                  enabled: !_busy,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: 'Pairing password',
                    hintText:
                        _passwordEnabled ? 'Enter a new password' : 'pairing',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                children: [
                  FilledButton(
                    onPressed: _busy
                        ? null
                        : () {
                            final value = _password.text;
                            if (value.isNotEmpty || !_passwordEnabled) {
                              _savePairingPassword(
                                  value.isEmpty ? 'pairing' : value);
                            }
                          },
                    child: Text(
                        _passwordEnabled ? 'Save password' : 'Enable password'),
                  ),
                  if (_passwordEnabled)
                    TextButton(
                      onPressed: _busy ? null : () => _savePairingPassword(''),
                      child: const Text('Disable password'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ];

  void _pair() => unawaited(
        _run(() async {
          final pin = _pin.text.trim();
          await _host.pair(pin);
          if (!mounted) return;
          _pin.clear();
          _notice = 'PIN accepted. Finish pairing in EchoStream.';
        }, refresh: true),
      );

  void _setStreaming(PairedDevice device) => unawaited(
        _run(
            () => _host.setStreamingPermission(
                device.uuid, !device.streamingAllowed),
            refresh: true),
      );

  void _savePairingPassword(String value) => unawaited(
        _run(() async {
          await _host.setPairingPassword(value);
          if (!mounted) return;
          _password.clear();
          _passwordEnabled = value.isNotEmpty;
          _notice = _passwordEnabled
              ? 'Pairing password saved.'
              : 'Password pairing disabled.';
        }, refresh: true),
      );

  Future<void> _remove(PairedDevice device) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Remove ${device.name}?'),
        content: const Text(
          'This device will need to pair again to access the library.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (mounted && accepted == true) {
      await _run(() => _host.removeDevice(device.uuid), refresh: true);
    }
  }

  Future<void> _editGameLaunch(SteamGame game) async {
    final value = await showDialog<({String? executable})>(
      context: context,
      builder: (context) => _GameLaunchDialog(game: game),
    );
    if (!mounted || value == null) return;
    await _run(() async {
      final updated = await _host.setGameExecutable(game, value.executable);
      _games = [
        for (final entry in _games)
          entry.appId == updated.appId ? updated : entry,
      ];
    }, refresh: true);
  }

  List<Widget> _library() {
    final installed = _games.map((game) => game.appId).toSet();
    final entries = [
      ..._games,
      ..._snapshot.managed.where((game) => !installed.contains(game.appId))
    ];
    return [
      Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('${_games.length} installed Steam games'),
          OutlinedButton.icon(
            onPressed: _busy
                ? null
                : () => unawaited(
                      _run(() async => _games = await _host.installedGames(),
                          refresh: true),
                    ),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Scan Steam'),
          ),
        ],
      ),
      const SizedBox(height: 12),
      if (!_host.isRunning)
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text(
              'Start the host to share installed games with paired devices.'),
        ),
      if (entries.isEmpty)
        const _Panel(child: Text('No installed Steam games found.')),
      if (entries.isNotEmpty)
        _Panel(
          child: Column(
            children: [
              for (final game in entries)
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Launch options for ${game.name} ? '
                          '${game.executable == null ? 'Steam' : 'Game executable'}',
                      onPressed: _busy || !installed.contains(game.appId)
                          ? null
                          : () => _editGameLaunch(game),
                      icon: const Icon(Icons.settings_outlined),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: SwitchListTile(
                        key: ValueKey('publish-${game.appId}'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(game.name),
                        subtitle: Text(
                          _snapshot.published.contains(game.uuid)
                              ? (installed.contains(game.appId)
                                  ? 'Published'
                                  : 'Published (no longer installed)')
                              : 'Installed',
                        ),
                        value: _snapshot.published.contains(game.uuid),
                        onChanged: !_host.isRunning || _busy
                            ? null
                            : (publish) => unawaited(
                                  _run(() => _host.publish(game, publish),
                                      refresh: true),
                                ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
    ];
  }
}

class _GameLaunchDialog extends StatefulWidget {
  const _GameLaunchDialog({required this.game});
  final SteamGame game;

  @override
  State<_GameLaunchDialog> createState() => _GameLaunchDialogState();
}

class _GameLaunchDialogState extends State<_GameLaunchDialog> {
  late final _path =
      TextEditingController(text: widget.game.relativeExecutable);
  late bool _direct = widget.game.executable != null;
  String? _error;
  bool _validating = false;

  @override
  void dispose() {
    _path.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_direct) {
      Navigator.pop(context, (executable: null as String?));
      return;
    }
    setState(() {
      _validating = true;
      _error = null;
    });
    try {
      final path = await widget.game.resolveExecutable(_path.text);
      if (mounted) Navigator.pop(context, (executable: path as String?));
    } on FormatException catch (error) {
      if (mounted)
        setState(() {
          _error = error.message;
          _validating = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Launch options for ${widget.game.name}'),
        content: SizedBox(
          width: 430,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<bool>(
                initialValue: _direct,
                decoration: const InputDecoration(labelText: 'Launch with'),
                items: const [
                  DropdownMenuItem(value: false, child: Text('Steam')),
                  DropdownMenuItem(value: true, child: Text('Game executable')),
                ],
                onChanged: _validating
                    ? null
                    : (value) => setState(() => _direct = value!),
              ),
              if (_direct) ...[
                const SizedBox(height: 16),
                TextField(
                  controller: _path,
                  enabled: !_validating,
                  decoration: InputDecoration(
                    labelText: 'Executable path',
                    hintText: 'Game.exe',
                    errorText: _error,
                  ),
                  onSubmitted: (_) => _save(),
                ),
                const SizedBox(height: 8),
                SelectableText(widget.game.installDirectory),
                const SizedBox(height: 8),
                const Text(
                    'Some games still require Steam or first-run setup.'),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: _validating ? null : _save, child: const Text('Save')),
        ],
      );
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: const EdgeInsets.all(20), child: child),
    );
  }
}

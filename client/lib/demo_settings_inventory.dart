import 'dart:convert';

import 'package:flutter/services.dart';

import 'demo_settings.dart';
import 'refresh_rate_control.dart';
import 'settings_view.dart' show SettingsRows;

/// Presentation metadata is shared with the embedded preference bridge.
/// Values use the existing demo namespace, including legacy quality keys.
class DemoSettingsInventory {
  DemoSettingsInventory(this.store, {this.game});

  final DemoSettings store;
  final String? game;
  static SettingsRows? _inventory;

  static Future<void> initialize() async {
    if (_inventory != null) return;
    final json = await rootBundle.loadString('embedded/settings_pages.json');
    _inventory = _maps(jsonDecode(json) as List);
  }

  static const _buttons = [
    'A',
    'B',
    'X',
    'Y',
    'Left bumper',
    'Right bumper',
    'Left stick',
    'Right stick',
  ];

  static SettingsRows _maps(List raw) =>
      raw.map((row) => Map<String, dynamic>.from(row as Map)).toList();

  static String _storageKey(String key, String? game) {
    final name = switch (key) {
      'list_resolution' => 'resolution',
      'list_fps' => 'refreshRate',
      'seekbar_bitrate_kbps' => 'bitrate',
      _ => key,
    };
    return game == null ? 'defaults.$name' : 'game.$game.$name';
  }

  Future<String?> _read(String key, String? game) =>
      store.read(_storageKey(key, game));

  Future<String?> effective(String key) async =>
      (game == null ? null : await _read(key, game)) ?? await _read(key, null);

  Future<Map<String, dynamic>> _row(Map<String, dynamic> seed) async {
    final key = seed['key'] as String;
    final override = game == null ? null : await _read(key, game);
    final global = await _read(key, null);
    final raw = override ?? global;
    final Object? value = raw == null
        ? seed['value']
        : switch (key) {
            'list_fps' => raw.split(' ').first,
            'list_resolution' => switch (raw) {
                '1080p' => '1920x1080',
                '1440p' => '2560x1440',
                '2160p' => '3840x2160',
                _ => raw,
              },
            'seekbar_bitrate_kbps' =>
              ((num.tryParse(raw.split(' ').first) ?? 50) * 1000).round(),
            _ => seed['kind'] == 'toggle'
                ? raw == 'true'
                : seed['kind'] == 'slider'
                    ? int.tryParse(raw) ?? seed['value']
                    : raw,
          };
    return {
      ...seed,
      'value': value,
      'overridden': override != null,
      'configured': global != null,
      if (seed['kind'] == 'action') 'enabled': false,
    };
  }

  Future<Map<int, int>> _mapping(String? scope) async {
    final free = {for (var i = 0; i < _buttons.length; i++) i};
    final result = <int, int>{};
    final defaults = scope == null ? null : await _mapping(null);
    for (var i = 0; i < _buttons.length; i++) {
      final assigned = int.tryParse(await _read('echo_button_$i', scope) ?? '');
      if (assigned != null && free.remove(assigned)) result[i] = assigned;
    }
    for (var i = 0; i < _buttons.length; i++) {
      final inherited = defaults?[i] ?? i;
      if (!result.containsKey(i) && free.remove(inherited))
        result[i] = inherited;
    }
    for (var i = 0; i < _buttons.length; i++) {
      if (result.containsKey(i)) continue;
      result[i] = free.first;
      free.remove(free.first);
    }
    return result;
  }

  Future<SettingsRows> snapshot() async {
    final pages = <Map<String, dynamic>>[];
    if (_inventory == null) await initialize();
    for (final page in _inventory!) {
      final allowed = (page['game'] as List).cast<String>();
      if (game != null && allowed.isEmpty) continue;
      final basic = <Map<String, dynamic>>[];
      final advanced = <Map<String, dynamic>>[];
      for (final seed in _maps(page['demo'] as List)) {
        final key = seed['key'] == 'echo_perf_overlay'
            ? 'checkbox_enable_perf_overlay'
            : seed['key'];
        if (game != null && !allowed.contains(key)) continue;
        if (key == 'checkbox_enable_fullexdisplay') continue;
        final list =
            (page['advanced'] as List).contains(key) ? advanced : basic;
        list.add(await _row(seed));
      }
      if (page['id'] == 'controller') {
        final mapped = await _mapping(game);
        for (var i = 0; i < _buttons.length; i++) {
          basic.add({
            'key': 'echo_button_$i',
            'title': _buttons[i],
            'kind': 'compactChoice',
            'value': '${mapped[i]}',
            'options': [
              for (var j = 0; j < _buttons.length; j++)
                {'label': _buttons[j], 'value': '$j'},
            ],
          });
        }
      }
      pages.add({
        'id': page['id'],
        'title': page['title'],
        'summary': page['summary'],
        'basic': basic,
        'advanced': advanced
      });
    }
    return pages;
  }

  Future<SettingsRows> change(String key, Object value) async {
    if (key == 'custom_refresh_rate') {
      final rate = validRefreshRate('$value');
      if (rate == null)
        throw const FormatException('Enter a refresh rate from 30 to 120 Hz.');
      await store.save(_storageKey('list_fps', game), '$rate Hz');
    } else if (key.startsWith('echo_button_')) {
      final source = int.parse(key.substring('echo_button_'.length));
      final target = int.parse('$value');
      final mapping = await _mapping(game);
      final old = mapping[source];
      if (old == null || !mapping.containsKey(target))
        throw const FormatException('Invalid mapping.');
      if (old != target) {
        final displaced =
            mapping.entries.firstWhere((entry) => entry.value == target).key;
        await store.save(_storageKey(key, game), '$target');
        await store.save(_storageKey('echo_button_$displaced', game), '$old');
      }
    } else {
      final raw = key == 'seekbar_bitrate_kbps'
          ? '${(value as num) / 1000} Mbps'
          : '$value';
      await store.save(_storageKey(key, game), raw);
    }
    return snapshot();
  }

  Future<SettingsRows> reset() async {
    if (game == null) return snapshot();
    if (_inventory == null) await initialize();
    for (final page in _inventory!) {
      for (final key in (page['game'] as List).cast<String>()) {
        await store.save(_storageKey(key, game), null);
      }
    }
    for (var i = 0; i < _buttons.length; i++) {
      await store.save(_storageKey('echo_button_$i', game), null);
    }
    return snapshot();
  }
}

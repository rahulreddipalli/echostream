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
    if (seed['kind'] == 'rumbleMode') {
      final value = switch (raw) {
        'off' || 'controller' || 'device' => raw!,
        'false' => 'off',
        _ => global == 'device' || await effective('checkbox_vibrate_fallback') == 'true' ||
              await effective('checkbox_enable_device_rumble') == 'true'
            ? 'device' : 'controller',
      };
      return {...seed, 'value': value, 'overridden': override != null};
    }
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
    return snapshot();
  }
}

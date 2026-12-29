import 'dart:convert';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'stream_resolution.dart';

typedef TouchControlPlacement = ({Offset center, double scale});
typedef TouchControllerLayout = Map<String, TouchControlPlacement>;

/// The controller layout uses normalized centers so it can fit different
/// viewport sizes while keeping each control's shape and hit area together.
class TouchControllerSettings extends ChangeNotifier {
  TouchControllerSettings() {
    ready = _load();
  }

  static const _opacityKey = 'echo.touchController.opacity';
  static const _vibrationKey = 'echo.touchController.vibration';
  static const _layoutsKey = 'echo.touchController.layouts';
  static const minScale = .5;
  static const maxScale = 2.5;

  late final Future<void> ready;
  late SharedPreferences _prefs;
  bool _disposed = false;
  bool loaded = false;
  bool vibration = true;
  double opacity = 1;
  final _layouts = <DisplayPosture?, TouchControllerLayout>{};

  TouchControllerLayout layoutFor(DisplayPosture? posture) =>
      _layouts[posture] ?? const {};

  Future<void> _load() async {
    _prefs = await SharedPreferences.getInstance();
    vibration = _prefs.getBool(_vibrationKey) ?? true;
    opacity = (_prefs.getDouble(_opacityKey) ?? 1).clamp(0.0, 1.0);
    try {
      final saved = jsonDecode(_prefs.getString(_layoutsKey) ?? '{}');
      if (saved is Map) {
        if (saved['opacity'] case final num value when value.isFinite) {
          opacity = value.clamp(0.0, 1.0).toDouble();
        }
        for (final posture in [null, ...DisplayPosture.values]) {
          final profile = saved[posture?.name ?? 'default'];
          if (profile is! Map) continue;
          _layouts[posture] = Map.unmodifiable({
            for (final entry in profile.entries)
              if (entry.value case [final num x, final num y, final num scale]
                  when entry.key is String &&
                      x.isFinite &&
                      y.isFinite &&
                      scale.isFinite)
                entry.key as String: (
                  center: Offset(
                      x.clamp(0, 1).toDouble(), y.clamp(0, 1).toDouble()),
                  scale: scale.clamp(minScale, maxScale).toDouble(),
                ),
          });
        }
      }
    } on FormatException {
      // A malformed saved layout falls back to the built-in placement.
    }
    loaded = true;
    if (!_disposed) notifyListeners();
  }

  Future<void> setVibration(bool value) async {
    await ready;
    if (!await _prefs.setBool(_vibrationKey, value)) {
      throw StateError('Could not save controller vibration.');
    }
    vibration = value;
    if (!_disposed) notifyListeners();
  }

  Future<void> saveLayouts(Map<DisplayPosture?, TouchControllerLayout> changes,
      {double? newOpacity}) async {
    await ready;
    final savedOpacity = newOpacity ?? opacity;
    final layouts = {
      ..._layouts,
      ...changes.map(
        (posture, layout) => MapEntry(
            posture, Map<String, TouchControlPlacement>.unmodifiable(layout)),
      )
    };
    layouts.removeWhere((_, layout) => layout.isEmpty);
    final encoded = jsonEncode({
      'opacity': savedOpacity,
      for (final entry in layouts.entries)
        entry.key?.name ?? 'default': {
          for (final control in entry.value.entries)
            control.key: [
              control.value.center.dx,
              control.value.center.dy,
              control.value.scale
            ],
        },
    });
    if (!await _prefs.setString(_layoutsKey, encoded)) {
      throw StateError('Could not save controller layout.');
    }
    _layouts
      ..clear()
      ..addAll(layouts);
    opacity = savedOpacity;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

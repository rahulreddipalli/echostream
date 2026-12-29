import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'models.dart';

class EmbeddedPlayer extends ChangeNotifier {
  static const _channel = MethodChannel('nightshift/embedded_player');

  int? texture;
  bool firstFrame = false;
  double? aspectRatio;
  String? failure;
  String? foregroundApp;
  bool get focusLost => foregroundApp != null;
  Timer? _focusTimer;
  bool _checkingFocus = false;
  VoidCallback? onOverlayShortcut;
  VoidCallback? onKeyboardShortcut;
  VoidCallback? onDisconnected;
  bool _listening = false;
  bool _disposed = false;
  int _revision = 0;
  int get revision => _revision;

  Future<bool> isAvailable() async {
    try {
      return await _channel.invokeMethod<bool>('available') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> start(Game game, String hostUuid, String profile, int width,
      int height, {required bool resumeOnly, bool invertFaceButtons = false}) async {
    await stop();
    if (_disposed) return;
    if (!_listening) {
      _channel.setMethodCallHandler(_onEvent);
      _listening = true;
    }
    final revision = ++_revision;
    failure = null;
    final id = await _channel.invokeMethod<int>('start', {
      'hostUuid': hostUuid,
      'profile': profile,
      'name': game.name,
      'appId': game.nativeId,
      'appUuid': game.uuid,
      'width': width,
      'height': height,
      'resumeOnly': resumeOnly,
      if (invertFaceButtons) 'invertFaceButtons': true,
    });
    if (id == null) throw StateError('Echo did not create the stream.');
    if (_disposed || revision != _revision) {
      await _channel.invokeMethod<void>('stop');
      return;
    }
    texture = id;
    aspectRatio ??= width / height;
    notifyListeners();
  }

  Future<void> _onEvent(MethodCall call) async {
    if (_disposed || call.method != 'playerEvent') return;
    final event = call.arguments as Map;
    if (event['texture'] != texture) return;
    switch (event['type']) {
      case 'frame':
        firstFrame = true;
        _focusTimer ??= Timer.periodic(const Duration(milliseconds: 450),
            (_) => unawaited(_checkFocus()));
      case 'format':
        final size = event['value'] as Map;
        final width = size['width'] as num;
        final height = size['height'] as num;
        if (width > 0 && height > 0) aspectRatio = width / height;
      case 'toggleOverlay':
        onOverlayShortcut?.call();
        return;
      case 'keyboard':
        onKeyboardShortcut?.call();
        return;
      case 'ended':
        failure = event['value'] as String? ?? 'The stream disconnected.';
        texture = null;
        firstFrame = false;
        _clearFocus();
        onDisconnected?.call();
    }
    notifyListeners();
  }

  Future<bool> gameReady() async {
    final id = texture;
    if (id == null || !firstFrame) return false;
    return await _channel.invokeMethod<bool>('gameReady', {'texture': id}) ??
        false;
  }

  Future<void> _checkFocus() async {
    final id = texture;
    final revision = _revision;
    if (id == null || _checkingFocus) return;
    _checkingFocus = true;
    try {
      final result = await _channel.invokeMapMethod<String, Object?>(
          'gameFocus', {'texture': id});
      if (_disposed || revision != _revision || texture != id || result == null) return;
      final app = switch (result['state']) {
        'lost' => result['foregroundApp'] as String? ?? 'Windows',
        'ready' => null,
        _ => foregroundApp,
      };
      if (app != foregroundApp) {
        foregroundApp = app;
        notifyListeners();
      }
    } on PlatformException {
      // The previous confirmed state still applies during a transient request failure.
    } on MissingPluginException {
      _focusTimer?.cancel();
      _focusTimer = null;
    } finally {
      _checkingFocus = false;
    }
  }

  Future<bool> refocusGame() async {
    final id = texture;
    if (id == null || !focusLost) return false;
    return await _channel.invokeMethod<bool>('refocusGame', {'texture': id}) ?? false;
  }

  void _clearFocus() {
    _focusTimer?.cancel();
    _focusTimer = null;
    foregroundApp = null;
  }

  void inputMode(String mode) => _send('inputMode', {'mode': mode});

  void input(String type, [Map<String, Object> values = const {}]) =>
      _send('input', {'type': type, ...values});

  void _send(String method, Map<String, Object> arguments) {
    final id = texture;
    if (id != null) {
      unawaited(_channel
          .invokeMethod<void>(method, {'texture': id, ...arguments})
          .catchError((Object _) {}));
    }
  }

  Future<void> stop() async {
    ++_revision;
    final wasRunning = texture != null;
    texture = null;
    _clearFocus();
    firstFrame = false;
    aspectRatio = null;
    if (wasRunning && !_disposed) notifyListeners();
    if (wasRunning) await _channel.invokeMethod<void>('stop');
  }

  @override
  void dispose() {
    _disposed = true;
    if (_listening) _channel.setMethodCallHandler(null);
    unawaited(stop().catchError((Object _) {}));
    super.dispose();
  }
}

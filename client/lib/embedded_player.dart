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
      int height, {required bool resumeOnly}) async {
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

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'models.dart';

enum BenchmarkPacing { latest, balanced, adaptive, smoothest }

class EmbeddedPlayer extends ChangeNotifier {
  static const _channel = MethodChannel('echostream/embedded_player');

  int? texture;
  bool dualShock4 = false;
  bool firstFrame = false;
  double? aspectRatio;
  String? failure;
  String? _foregroundApp;
  Timer? _focusTimer;
  bool _checkingFocus = false;
  VoidCallback? onOverlayShortcut;
  VoidCallback? onControllerMouseExit;
  VoidCallback? onKeyboardShortcut;
  VoidCallback? onDisconnected;
  ValueChanged<String?>? onActiveWindowChanged;
  bool _listening = false;
  bool _disposed = false;
  bool _benchmark = false;
  bool benchmarkComplete = false;
  final _metrics = ValueNotifier<String?>(null);
  ValueListenable<String?> get metrics => _metrics;
  final _benchmarkMetrics = ValueNotifier<Map<String, Object?>?>(null);
  ValueListenable<Map<String, Object?>?> get benchmarkMetrics =>
      _benchmarkMetrics;
  int _revision = 0;
  int get revision => _revision;
  int _controllerMouseExitRevision = 0;
  int get controllerMouseExitRevision => _controllerMouseExitRevision;

  Future<bool> isAvailable() async {
    try {
      return await _channel.invokeMethod<bool>('available') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> supportsLiveSurface() async {
    try {
      return await _channel.invokeMethod<bool>('supportsLiveSurface') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> start(
          Game game, String hostUuid, String profile, int width, int height,
          {required bool resumeOnly,
          bool invertFaceButtons = false,
          bool emulateDualShock4 = false,
          int? surfaceViewId}) =>
      _start({
        'hostUuid': hostUuid,
        'profile': profile,
        'name': game.name,
        'appId': game.nativeId,
        'appUuid': game.uuid,
        'width': width,
        'height': height,
        'resumeOnly': resumeOnly,
        if (invertFaceButtons) 'invertFaceButtons': true,
        if (emulateDualShock4) 'emulateDualShock4': true,
        if (surfaceViewId != null) 'surfaceViewId': surfaceViewId,
      }, width, height, emulateDualShock4: emulateDualShock4);

  Future<void> startBenchmark(String hostUuid, int width, int height,
          {int? surfaceViewId,
          BenchmarkPacing pacing = BenchmarkPacing.latest,
          bool fullscreen = false,
          bool ultraLowLatency = false,
          int? adaptiveLeadHundredths,
          String? adaptiveVariant,
          bool adaptiveDeadlineFloor = true,
          int durationSeconds = 300,
          Map<String, int> rates = const {},
          String settingsMode = 'custom',
          String? profile,
          String capture = 'source',
          String workload = 'dynamic'}) =>
      _start({
        'hostUuid': hostUuid,
        'name': 'Stream Benchmark',
        'appId': 1,
        'width': width,
        'height': height,
        'benchmark': true,
        'benchmarkMode': settingsMode,
        if (settingsMode == 'gameplay' && profile != null) 'profile': profile,
        'benchmarkFullscreen': fullscreen,
        if (settingsMode != 'gameplay') ...{
          'benchmarkCapture': capture,
          'benchmarkRates': rates,
          'benchmarkPacing': pacing.name,
          'benchmarkUltraLowLatency': ultraLowLatency,
          if (adaptiveVariant != null)
            'benchmarkAdaptiveVariant': adaptiveVariant,
          if (adaptiveLeadHundredths != null) ...{
            'benchmarkAdaptiveLeadHundredths': adaptiveLeadHundredths,
            'benchmarkDeadlineFloor': adaptiveDeadlineFloor,
          },
        },
        'benchmarkDurationSeconds': durationSeconds,
        'benchmarkWorkload': workload,
        if (surfaceViewId != null) 'surfaceViewId': surfaceViewId,
      }, width, height, benchmark: true);

  Future<void> _start(Map<String, Object?> arguments, int width, int height,
      {bool emulateDualShock4 = false, bool benchmark = false}) async {
    final previous = stop();
    final stoppingRevision = _revision;
    await previous;
    if (_disposed || stoppingRevision != _revision) return;
    if (!_listening) {
      _channel.setMethodCallHandler(_onEvent);
      _listening = true;
    }
    final revision = ++_revision;
    failure = null;
    benchmarkComplete = false;
    final id = await _channel.invokeMethod<int>('start', arguments);
    if (id == null) throw StateError('EchoStream did not create the stream.');
    if (_disposed || revision != _revision) {
      await _channel.invokeMethod<void>('stop');
      return;
    }
    _benchmark = benchmark;
    texture = id;
    dualShock4 = emulateDualShock4;
    aspectRatio ??= width / height;
    notifyListeners();
  }

  Future<void> _onEvent(MethodCall call) async {
    if (_disposed || call.method != 'playerEvent') return;
    final event = call.arguments as Map;
    if (event['texture'] != texture) return;
    switch (event['type']) {
      case 'metrics':
        final text = event['value'];
        if (!_benchmark && text is String) _metrics.value = text;
        return;
      case 'benchmarkMetrics':
        final values = event['value'];
        if (_benchmark && values is Map) {
          _benchmarkMetrics.value = Map<String, Object?>.from(values);
        }
        return;
      case 'benchmarkComplete':
        benchmarkComplete = true;
      case 'frame':
        firstFrame = true;
        if (!_benchmark) {
          _focusTimer ??= Timer.periodic(const Duration(milliseconds: 450),
              (_) => unawaited(_checkFocus()));
        }
      case 'format':
        final size = event['value'] as Map;
        final width = size['width'] as num;
        final height = size['height'] as num;
        if (width > 0 && height > 0) aspectRatio = width / height;
      case 'toggleOverlay':
        onOverlayShortcut?.call();
        return;
      case 'exitControllerMouse':
        _controllerMouseExitRevision++;
        onControllerMouseExit?.call();
      case 'keyboard':
        onKeyboardShortcut?.call();
        return;
      case 'ended':
        failure = event['value'] as String? ?? 'The stream disconnected.';
        texture = null;
        dualShock4 = false;
        firstFrame = false;
        _metrics.value = null;
        _benchmarkMetrics.value = null;
        _clearFocus();
        if (!_benchmark) onDisconnected?.call();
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
      final result = await _channel
          .invokeMapMethod<String, Object?>('gameFocus', {'texture': id});
      if (_disposed || revision != _revision || texture != id) return;
      final state = result?['state'];
      final app = switch (state) {
        'lost' => result?['foregroundApp'] as String? ?? 'Windows',
        'ready' => null,
        _ => _foregroundApp,
      };
      if (app != _foregroundApp) {
        _foregroundApp = app;
        onActiveWindowChanged?.call(app);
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

  void _clearFocus() {
    _focusTimer?.cancel();
    _focusTimer = null;
    _foregroundApp = null;
  }

  void inputMode(String mode) => _send('inputMode', {'mode': mode});

  void input(String type, [Map<String, Object> values = const {}]) =>
      _send('input', {'type': type, ...values});

  void _send(String method, Map<String, Object> arguments) {
    final id = texture;
    if (id != null) {
      unawaited(_channel.invokeMethod<void>(
          method, {'texture': id, ...arguments}).catchError((Object _) {}));
    }
  }

  Future<void> stop() async {
    await _stop();
  }

  Future<Map<String, Object?>?> finishBenchmark() {
    // An accepted run can end natively before Flutter requests its report.
    // A rejected start owns neither a run nor the previous cached report.
    if (texture != null && !_benchmark) return Future.value(null);
    return _stop(force: _benchmark);
  }

  Future<void> exportBenchmark(Map<String, Object?> report,
          {required bool raw}) =>
      _channel.invokeMethod<void>('exportBenchmark', {
        'runId': report['presentationRunId'],
        'json': raw ? null : jsonEncode(report),
      });

  Future<Map<String, Object?>?> loadBenchmarkPresentation(String runId) async {
    try {
      return await _channel.invokeMapMethod<String, Object?>(
          'benchmarkPresentation', {'runId': runId});
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<Map<String, Object?>?> _stop({bool force = false}) async {
    ++_revision;
    final wasRunning = texture != null;
    texture = null;
    dualShock4 = false;
    _clearFocus();
    firstFrame = false;
    if (!_disposed) {
      _metrics.value = null;
      _benchmarkMetrics.value = null;
    }
    aspectRatio = null;
    _benchmark = false;
    if (wasRunning && !_disposed) notifyListeners();
    if (!wasRunning && !force) return null;
    return _channel.invokeMapMethod<String, Object?>('stop');
  }

  @override
  void dispose() {
    _disposed = true;
    if (_listening) _channel.setMethodCallHandler(null);
    unawaited(stop().catchError((Object _) {}));
    _metrics.dispose();
    _benchmarkMetrics.dispose();
    super.dispose();
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';

import 'embedded_player.dart';
import 'android_video_surface.dart';
import 'benchmark_timeline.dart';
import 'demo_session.dart' show StreamFormat;

class StreamBenchmarkPage extends StatefulWidget {
  final String hostUuid;
  final EmbeddedPlayer player;
  final Future<StreamFormat> Function() loadFormat;

  const StreamBenchmarkPage({
    super.key,
    required this.hostUuid,
    required this.player,
    required this.loadFormat,
  });

  @override
  State<StreamBenchmarkPage> createState() => _StreamBenchmarkPageState();
}

class _StreamBenchmarkPageState extends State<StreamBenchmarkPage> {
  static const _warmupSeconds = 2;
  static const _measurementSeconds = 24;
  Timer? _timer;
  Timer? _presentationTimer;
  int _elapsedSeconds = 0;
  bool _running = false, _measuring = false, _finishing = false;
  String? _error;
  Map<String, Object?>? _report;
  StreamFormat? _runFormat;
  int _run = 0;
  bool _useSurfaceView = false;
  BenchmarkPacing _pacing = BenchmarkPacing.latest;
  bool _ultraLowLatency = false;
  bool _capturePending = false;
  Completer<int?>? _viewReady;

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_onPlayer);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _presentationTimer?.cancel();
    _cancelPendingView();
    widget.player.removeListener(_onPlayer);
    if (_running && !_finishing) {
      unawaited(
          Future<void>.microtask(widget.player.stop).catchError((Object _) {}));
    }
    super.dispose();
  }

  void _cancelPendingView() {
    final ready = _viewReady;
    if (ready != null && !ready.isCompleted) ready.complete(null);
  }

  void _onPlayer() {
    if (!_running || _finishing) return;
    final failure = widget.player.failure;
    if (failure != null) {
      _timer?.cancel();
      setState(() {
        _running = false;
        _error = failure;
      });
    } else if (widget.player.firstFrame && !_measuring) {
      _timer?.cancel();
      setState(() => _measuring = true);
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        setState(() => _elapsedSeconds = timer.tick);
        if (timer.tick >= _warmupSeconds + _measurementSeconds) {
          unawaited(_finish());
        }
      });
    } else {
      setState(() {});
    }
  }

  Future<void> _start() async {
    _presentationTimer?.cancel();
    final run = ++_run;
    setState(() {
      _running = true;
      _measuring = false;
      _elapsedSeconds = 0;
      _error = null;
      _report = null;
      _capturePending = false;
      _runFormat = null;
      _viewReady = null;
    });
    _timer = Timer(const Duration(seconds: 45), () {
      unawaited(_finish(error: 'The test did not receive a video frame.'));
    });
    try {
      final format = await widget.loadFormat();
      if (!mounted || run != _run || !_running || _finishing) return;
      final ready = _useSurfaceView ? Completer<int?>() : null;
      setState(() {
        _runFormat = format;
        _viewReady = ready;
      });
      final viewId = await ready?.future;
      if (!mounted ||
          run != _run ||
          !_running ||
          _finishing ||
          (ready != null && viewId == null)) return;
      await widget.player.startBenchmark(
          widget.hostUuid, format.width, format.height,
          surfaceViewId: viewId,
          pacing: _pacing,
          ultraLowLatency: _ultraLowLatency);
    } on Object catch (error) {
      if (mounted && run == _run && _running && !_finishing) {
        await _finish(
            error: error is PlatformException
                ? error.message ?? 'Could not start the test.'
                : 'Could not start the test.');
      }
    }
  }

  Future<void> _finish({String? error, bool cancelled = false}) async {
    if (_finishing || !_running) return;
    ++_run;
    _timer?.cancel();
    _cancelPendingView();
    setState(() => _finishing = true);
    Map<String, Object?>? result;
    try {
      result = await widget.player.finishBenchmark();
    } on Object {
      error ??= 'Could not finish the test.';
    }
    if (!mounted) return;
    setState(() {
      _running = false;
      _finishing = false;
      _viewReady = null;
      _report = cancelled ? null : result;
      _capturePending = _report?['presentationRunId'] is String;
      _error = error ??
          (!cancelled && result == null ? 'No results were collected.' : null);
    });
    if (_report?['presentationRunId'] case final String runId) {
      unawaited(_loadPresentation(runId, 30));
    }
  }

  Future<void> _loadPresentation(String runId, int attempts) async {
    if (!mounted || _report?['presentationRunId'] != runId) return;
    final presentation = await widget.player.loadBenchmarkPresentation(runId);
    if (!mounted || _report?['presentationRunId'] != runId) return;
    if (presentation != null) {
      setState(() {
        _report = {..._report!, ...presentation};
        _capturePending = false;
      });
    } else if (attempts > 1) {
      _presentationTimer = Timer(const Duration(seconds: 2),
          () => unawaited(_loadPresentation(runId, attempts - 1)));
    } else {
      setState(() => _capturePending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final texture = widget.player.texture;
    final report = _report;
    final format = _runFormat;
    final surfaceReady = _viewReady;
    final measuredSeconds =
        (_elapsedSeconds - _warmupSeconds).clamp(0, _measurementSeconds);
    final warmingUp = _measuring && _elapsedSeconds < _warmupSeconds;
    return Scaffold(
      appBar: AppBar(title: const Text('Stream Benchmark')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_running) ...[
                    Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                            maxHeight: MediaQuery.sizeOf(context).height * .48),
                        child: AspectRatio(
                          aspectRatio: widget.player.aspectRatio ??
                              format?.aspectRatio ??
                              16 / 9,
                          child: ColoredBox(
                            color: Colors.black,
                            child: surfaceReady != null
                                ? AndroidVideoSurface(
                                    key: ValueKey(surfaceReady),
                                    onCreated: (id) {
                                      if (!surfaceReady.isCompleted)
                                        surfaceReady.complete(id);
                                    },
                                  )
                                : texture != null && widget.player.firstFrame
                                    ? Texture(textureId: texture)
                                    : const Center(
                                        child: CircularProgressIndicator()),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(_finishing
                        ? 'Preparing report…'
                        : !_measuring
                            ? 'Connecting to the PC…'
                            : warmingUp
                                ? 'Warming up…'
                                : 'Measuring · $measuredSeconds / $_measurementSeconds s'),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      semanticsLabel: 'Benchmark progress',
                      value: _measuring
                          ? measuredSeconds / _measurementSeconds
                          : null,
                    ),
                    if (_measuring && !warmingUp && !_finishing) ...[
                      const SizedBox(height: 16),
                      ValueListenableBuilder<Map<String, Object?>?>(
                        valueListenable: widget.player.benchmarkMetrics,
                        builder: (context, metrics, _) => metrics == null
                            ? const Text('Collecting live metrics…')
                            : _LiveMetrics(metrics),
                      ),
                    ],
                  ] else if (report != null) ...[
                    _Metric(
                        label: 'Video output',
                        value: _useSurfaceView
                            ? 'SurfaceView'
                            : 'Flutter texture'),
                    _Metric(
                        label: 'Video pacing',
                        value: switch (report['pacing']) {
                          'balanced' => 'Balanced',
                          'adaptive' => 'Adaptive',
                          _ => 'Latest',
                        }),
                    _Metric(
                        label: 'Ultra Low Latency',
                        value: switch (report['ultraLowLatency']) {
                          true => 'On',
                          false => 'Off (control)',
                          _ => 'Unavailable',
                        }),
                    if (format != null)
                      _Metric(
                          label: 'Stream request', value: format.dimensions),
                    if (format != null)
                      _Metric(
                          label: 'Client bitrate setting',
                          value: _format(format.bitrateMbps, 'Mbps')),
                    _Metric(
                        label: 'First packet to actual presentation · P95',
                        value:
                            _format(report['firstPacketToPresentP95'], 'ms')),
                    _Metric(
                        label: 'Received frames never shown',
                        value: _presentationRange(report)),
                    if (report['timelineJson'] case final String timeline)
                      BenchmarkTimeline(
                          key: ValueKey(report['presentationRunId']),
                          json: timeline)
                    else
                      Text(_capturePending
                          ? 'Waiting for the combined benchmark capture…'
                          : 'No combined timeline was received for this run.'),
                    const SizedBox(height: 12),
                    _Metric(
                        label: 'Average encoded video',
                        value: _format(report['videoMbps'], 'Mbps')),
                    _Metric(
                        label: 'Host encoder target',
                        value: _format(report['encoderMbps'], 'Mbps')),
                    _Metric(
                        label: 'Received FPS',
                        value: _format(report['receivedFps'], 'fps')),
                    _Metric(
                        label: 'Decoded FPS',
                        value: _format(report['decodedFps'], 'fps')),
                    _Metric(
                        label: 'Submitted FPS',
                        value: _format(report['submittedFps'], 'fps')),
                    _Metric(
                        label: 'Pre-FEC packet loss',
                        value: _percent(report['preFecPacketLossPct'])),
                    _Metric(
                        label: 'Host-to-client frame loss',
                        value: _percent(report['hostToClientFrameLossPct'])),
                    _Metric(
                        label: 'Lost data packets recovered by FEC',
                        value: report['fecRecoveredDataPct'] == null &&
                                report['networkSampleSeconds'] != null
                            ? 'No data loss'
                            : _percent(report['fecRecoveredDataPct'])),
                    if (report['networkSampleSeconds'] != null)
                      _Metric(
                          label: 'Network sample window',
                          value: _format(report['networkSampleSeconds'], 's')),
                    _Metric(
                        label: 'Surface feedback rate',
                        value: _format(report['surfaceFps'], 'fps')),
                    _Metric(
                        label: 'Decoder input to output · P95',
                        value: _format(report['decodeP95'], 'ms')),
                    _Metric(
                        label: 'First packet to surface feedback · P95',
                        value: _format(report['receiveToSurfaceP95'], 'ms')),
                    _Metric(
                        label: 'Surface feedback interval · P99',
                        value: _format(report['surfaceIntervalP99'], 'ms')),
                    _Metric(
                        label: 'Renderer discards',
                        value: report['rendererDrops'].toString()),
                    _Metric(
                        label: 'Trace events dropped',
                        value: report['telemetryDrops'].toString()),
                    const SizedBox(height: 12),
                    const Text(
                        'Encoded video excludes audio and network overhead. Surface feedback measures the decoder’s output surface.'),
                  ] else
                    const Text(
                        'Stream a test scene for about 25 seconds using this device’s current streaming settings.'),
                  if (_error case final String error) ...[
                    const SizedBox(height: 12),
                    Text(error,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                  ],
                  const SizedBox(height: 20),
                  if (!_running &&
                      defaultTargetPlatform == TargetPlatform.android) ...[
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(
                            value: false, label: Text('Flutter texture')),
                        ButtonSegment(value: true, label: Text('SurfaceView')),
                      ],
                      selected: {_useSurfaceView},
                      onSelectionChanged: (selection) => setState(() {
                        _useSurfaceView = selection.single;
                        _report = null;
                      }),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (!_running) ...[
                    SegmentedButton<BenchmarkPacing>(
                      segments: const [
                        ButtonSegment(
                            value: BenchmarkPacing.latest,
                            label: Text('Latest')),
                        ButtonSegment(
                            value: BenchmarkPacing.balanced,
                            label: Text('Balanced')),
                        ButtonSegment(
                            value: BenchmarkPacing.adaptive,
                            label: Text('Adaptive')),
                      ],
                      selected: {_pacing},
                      onSelectionChanged: (selection) => setState(() {
                        _pacing = selection.single;
                        _report = null;
                      }),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Ultra Low Latency'),
                      value: _ultraLowLatency,
                      onChanged: (enabled) => setState(() {
                        _ultraLowLatency = enabled;
                        _report = null;
                      }),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (_running)
                    OutlinedButton(
                        onPressed:
                            _finishing ? null : () => _finish(cancelled: true),
                        child: const Text('Cancel test'))
                  else
                    FilledButton(
                        onPressed: _start,
                        child:
                            Text(report == null ? 'Start test' : 'Run again')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _format(Object? value, String unit) =>
    value is num ? '${value.toStringAsFixed(2)} $unit' : 'Unavailable';

String _percent(Object? value) =>
    value is num ? '${value.toStringAsFixed(2)}%' : 'Unavailable';

String _presentationRange(Map<String, Object?> report) {
  final lower = report['receivedNeverShownLowerPct'];
  final upper = report['receivedNeverShownUpperPct'];
  if (lower is num && upper is num) {
    return lower == upper
        ? _percent(lower)
        : '${_percent(lower)}–${_percent(upper)}';
  }
  return 'Unavailable';
}

class _LiveMetrics extends StatelessWidget {
  final Map<String, Object?> metrics;
  const _LiveMetrics(this.metrics);

  @override
  Widget build(BuildContext context) {
    final fields = [
      ('Received FPS', _format(metrics['receivedFps'], 'fps')),
      ('Decoded FPS', _format(metrics['decodedFps'], 'fps')),
      ('Submitted FPS', _format(metrics['submittedFps'], 'fps')),
      ('Surface feedback', _format(metrics['surfaceFps'], 'fps')),
      ('Encoded video', _format(metrics['videoMbps'], 'Mbps')),
      ('Decode P95', _format(metrics['decodeP95'], 'ms')),
      ('Packet to surface P95', _format(metrics['receiveToSurfaceP95'], 'ms')),
      (
        'Renderer discards',
        metrics['rendererDrops']?.toString() ?? 'Unavailable'
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Live metrics · last 3 seconds',
            style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          children: [
            for (final (label, value) in fields)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label, style: Theme.of(context).textTheme.bodySmall),
                  Text(value, style: Theme.of(context).textTheme.titleSmall),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  final String label, value;
  const _Metric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        trailing: Text(value),
      );
}

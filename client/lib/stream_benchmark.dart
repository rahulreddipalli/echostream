import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'android_video_surface.dart';
import 'benchmark_dashboard.dart';
import 'benchmark_reports.dart';
import 'benchmark_timeline.dart';
import 'demo_session.dart' show StreamFormat;
import 'embedded_player.dart';

class StreamBenchmarkPage extends StatefulWidget {
  const StreamBenchmarkPage(
      {super.key,
      required this.hostUuid,
      required this.player,
      required this.loadFormat,
      this.setFullscreen,
      this.gameProfiles = const {},
      this.loadProfileFormat,
      this.loadProfileSettings,
      this.hostName});

  final Map<String, String> gameProfiles;
  final Future<StreamFormat> Function(String?)? loadProfileFormat;
  final Future<Map<String, Object?>> Function(String?)? loadProfileSettings;

  final String hostUuid;
  final Future<void> Function(bool)? setFullscreen;
  final String? hostName;
  final EmbeddedPlayer player;
  final Future<StreamFormat> Function() loadFormat;

  @override
  State<StreamBenchmarkPage> createState() => _StreamBenchmarkPageState();
}

class _StreamBenchmarkPageState extends State<StreamBenchmarkPage> {
  static const _warmupSeconds = 5;
  final _customMinutes = TextEditingController(text: '10');
  int _minutes = 5;
  String _workload = 'dynamic';
  String _mode = 'custom';
  bool _customSurface = defaultTargetPlatform == TargetPlatform.android;
  String _capture = 'source';
  String _profile = '';
  bool get _gameplay => _mode == 'gameplay';
  String? get _selectedProfile =>
      _gameplay && _profile.isNotEmpty ? _profile : null;
  int _loadId = 0;
  Map<String, Object?>? _profileSettings;

  Future<StreamFormat> _readFormat() =>
      _gameplay && widget.loadProfileFormat != null
          ? widget.loadProfileFormat!(_selectedProfile)
          : widget.loadFormat();

  void _selectSettings(String mode, String profile) {
    setState(() {
      if (!_gameplay) _customSurface = _useSurfaceView;
      _mode = mode;
      if (!_gameplay) _useSurfaceView = _customSurface;
      _profile = profile;
      _profileSettings = null;
      _savedFormat = _format = null;
      if (_mode == 'custom' && !_customLeads.contains(_adaptiveLead.$1)) {
        _adaptiveLead = (110, true);
      }
    });
    unawaited(_loadSetup());
  }

  bool _showGraphs = true;
  Map<String, int> _rates = {};
  StreamFormat? _savedFormat;

  StreamFormat _effective(StreamFormat base) => _gameplay
      ? base
      : StreamFormat(
          base.width,
          base.height,
          _rates['fps'] ?? (_cyberpunk ? 60 : base.fps),
          _rates['mbps'] ?? base.bitrateMbps,
          encoding: base.encoding,
          hdr: base.hdr);

  Future<void> _editRates() async {
    final draft = {..._rates};
    final result = await showDialog<Map<String, int>>(
        context: context,
        builder: (context) => StatefulBuilder(builder: (context, update) {
              Widget choices(String key, String label, List<int> values) =>
                  Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label),
                        Wrap(spacing: 4, children: [
                          for (final value in [0, ...values])
                            ChoiceChip(
                                label: Text(value == 0 ? 'Auto' : '$value'),
                                selected: (draft[key] ?? 0) == value,
                                onSelected: (_) => update(() {
                                      if (value == 0) {
                                        draft.remove(key);
                                      } else {
                                        draft[key] = value;
                                      }
                                    }))
                        ])
                      ]);
              return AlertDialog(
                  title: const Text('Benchmark rates'),
                  content: SingleChildScrollView(
                      child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        choices('fps', 'Stream FPS', [30, 60, 90, 120]),
                        choices('host', 'Virtual display Hz',
                            [60, 90, 120, 144, 180, 240]),
                        choices('phone', 'Phone Hz', [60, 90, 120, 144]),
                        choices(
                            'mbps', 'Video Mbps', [10, 20, 35, 50, 75, 100]),
                        const Text(
                            'Requests apply to this test only. Verify actual rates in the trace. Set the game cap separately.')
                      ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel')),
                    FilledButton(
                        onPressed: () => Navigator.pop(context, draft),
                        child: const Text('Apply'))
                  ]);
            }));
    if (mounted && result != null)
      setState(() {
        _rates = result;
        if (_savedFormat case final base?) _format = _effective(base);
      });
  }

  late bool _useSurfaceView = defaultTargetPlatform == TargetPlatform.android;
  BenchmarkPacing _pacing = BenchmarkPacing.latest;
  static const _variants = {
    -2: ('stay', 'A · Keep new phase'),
    -3: ('small_budget', 'B · Up to 1/8 refresh'),
    -4: ('budget_only', 'C · Up to 1/4 refresh'),
  };
  static const _customLeads = {-1, 100, 110, 120, -4};
  static const _leads = [
    (-1, true),
    (110, true),
    (-2, true),
    (-3, true),
    (-4, true),
    (0, false),
    (50, false),
    (60, false),
    (75, false),
    (90, false),
    (100, true),
    (120, true),
    (50, true),
  ];
  (int, bool) _adaptiveLead = (-1, true);

  String _leadLabel(int lead, bool floor) {
    if (_variants[lead] case final variant?) return variant.$2;
    if (lead == -1) return 'Auto (device-aware)';
    if (lead == 0) return 'Immediate release';
    final value = (lead / 100).toStringAsFixed(lead % 10 == 0 ? 1 : 2);
    return '$value display periods${floor && lead < 100 ? ' (deadline floor)' : ''}';
  }

  bool _ultraLowLatency = false;
  bool _fullscreen = true;
  bool _showControls = false;
  bool get _immersive =>
      (_gameplay || _fullscreen) && widget.setFullscreen != null;
  bool _running = false, _measuring = false, _finishing = false;
  bool _capturePending = false;
  Timer? _timer, _presentationTimer;
  int _elapsedSeconds = 0, _generation = 0;
  StreamFormat? _format;
  String? _error;
  Completer<int?>? _viewReady;
  Map<String, Object?>? _report, _baseline;
  late Future<List<Map<String, Object?>>> _saved = BenchmarkReports.loadSaved();

  bool get _cyberpunk => _workload == 'cyberpunk';
  int get _warmup => _cyberpunk ? 0 : _warmupSeconds;
  int get _duration => _cyberpunk
      ? 180
      : 60 *
          (_minutes == 0 ? int.tryParse(_customMinutes.text) ?? 0 : _minutes);
  bool get _validDuration => _duration >= 60 && _duration <= 3600;

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_onPlayer);
    unawaited(_loadSetup());
  }

  Future<void> _loadSetup() async {
    final loadId = ++_loadId;
    StreamFormat? format;
    Map<String, Object?>? profile;
    try {
      format = await _readFormat();
      if (_gameplay)
        profile = await widget.loadProfileSettings?.call(_selectedProfile);
    } on Object {
      // The start action will report settings errors with the benchmark context.
    }
    if (mounted && loadId == _loadId && !_running && _report == null) {
      setState(() {
        _profileSettings = profile;
        _savedFormat = format;
        _format = format == null ? null : _effective(format);
      });
    }
    final baseline = await BenchmarkReports.loadBaseline();
    if (mounted && loadId == _loadId && !_running && _report == null) {
      setState(() => _baseline = baseline);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _presentationTimer?.cancel();
    _releaseViewWait();
    _customMinutes.dispose();
    if (_running && _immersive) unawaited(widget.setFullscreen!(false));
    widget.player.removeListener(_onPlayer);
    if (_running && !_finishing)
      unawaited(widget.player.stop().catchError((Object _) {}));
    super.dispose();
  }

  void _releaseViewWait() {
    final ready = _viewReady;
    if (ready != null && !ready.isCompleted) ready.complete(null);
  }

  void _onPlayer() {
    if (!_running || _finishing) return;
    final player = widget.player;
    if (player.benchmarkComplete) {
      unawaited(_finish());
    } else if (player.failure case final String failure) {
      unawaited(_finish(error: failure, interrupted: true));
    } else if (player.firstFrame && !_measuring) {
      _timer?.cancel();
      setState(() => _measuring = true);
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        _elapsedSeconds = timer.tick;
        if (!_immersive) setState(() {});
        if (timer.tick >= _warmup + _duration) {
          unawaited(_finish(
              error: _cyberpunk ? 'Cyberpunk did not finish in time.' : null,
              interrupted: _cyberpunk));
        }
      });
    } else {
      setState(() {});
    }
  }

  Future<void> _start() async {
    if (_running || !_validDuration) return;
    final generation = ++_generation;
    _presentationTimer?.cancel();
    setState(() {
      _running = true;
      _showControls = false;
      _measuring = false;
      _elapsedSeconds = 0;
      _error = null;
      _report = null;
      _capturePending = false;
    });
    _timer = Timer(
        Duration(seconds: _cyberpunk ? 120 : 45),
        () => unawaited(
            _finish(error: 'The test did not receive a video frame.')));
    try {
      if (_immersive) await widget.setFullscreen!(true);
      if (!mounted || generation != _generation) return;
      final saved = await _readFormat();
      if (_gameplay) {
        _useSurfaceView = defaultTargetPlatform == TargetPlatform.android &&
            await widget.player.supportsLiveSurface();
      }
      final format = _effective(saved);
      if (!mounted || generation != _generation) return;
      final ready = _useSurfaceView ? Completer<int?>() : null;
      setState(() {
        _format = format;
        _viewReady = ready;
      });
      final viewId = await ready?.future;
      if (!mounted ||
          generation != _generation ||
          (ready != null && viewId == null)) return;
      await widget.player.startBenchmark(
          widget.hostUuid, format.width, format.height,
          surfaceViewId: viewId,
          fullscreen: _immersive,
          pacing: _pacing,
          adaptiveLeadHundredths:
              _pacing == BenchmarkPacing.adaptive && _adaptiveLead.$1 >= 0
                  ? _adaptiveLead.$1
                  : null,
          adaptiveVariant: _pacing == BenchmarkPacing.adaptive
              ? _variants[_adaptiveLead.$1]?.$1
              : null,
          adaptiveDeadlineFloor: _adaptiveLead.$2,
          ultraLowLatency: _ultraLowLatency,
          durationSeconds: _duration,
          rates: _gameplay ? const {} : _rates,
          settingsMode: _mode,
          capture: _capture,
          profile: _selectedProfile,
          workload: _workload);
    } on Object catch (error) {
      if (mounted && generation == _generation) {
        await _finish(
            error: error is PlatformException
                ? error.message
                : 'Could not start the test.');
      }
    }
  }

  Future<void> _finish({String? error, bool interrupted = false}) async {
    if (!_running || _finishing) return;
    ++_generation;
    _timer?.cancel();
    _releaseViewWait();
    setState(() => _finishing = true);
    Map<String, Object?>? result;
    try {
      result = await widget.player.finishBenchmark();
    } on Object {
      error ??= 'Could not finish the test.';
    } finally {
      if (mounted && _immersive) await widget.setFullscreen!(false);
    }
    if (!mounted) return;
    setState(() {
      _running = false;
      _finishing = false;
      _viewReady = null;
      _report = result == null
          ? null
          : {
              ...result,
              if (_format case final StreamFormat format) ...{
                'format': format.dimensions,
                'targetFps': format.fps,
                'bitrateMbps': format.bitrateMbps,
                'codecRequest': format.encoding,
                'hdrRequested': format.hdr,
              },
              'renderer': _useSurfaceView ? 'SurfaceView' : 'Flutter texture',
              'fullscreen': _immersive,
              'requestedWorkload': _workload,
              'benchmarkRates': _gameplay ? <String, int>{} : _rates,
              'settingsMode': _mode,
              'requestedDurationSeconds': _duration,
              'schema': 2,
              'status':
                  interrupted || error != null ? 'Interrupted' : 'Completed',
            };
      _capturePending = _report?['presentationRunId'] is String &&
          _report?['frameTracePublished'] != false;
      _error = error ?? (result == null ? 'No results were collected.' : null);
    });
    if (_report?['presentationRunId'] case final String runId when _capturePending) {
      unawaited(_loadPresentation(runId, 60 + _duration ~/ 6));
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

  Future<void> _save({bool baseline = false}) async {
    final report = _report;
    if (report == null) return;
    try {
      await BenchmarkReports.save(report, baseline: baseline);
      if (!mounted) return;
      setState(() {
        if (baseline) _baseline = report;
        _saved = BenchmarkReports.loadSaved();
      });
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(baseline ? 'Baseline saved' : 'Report saved')));
    } on Object {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Could not save report')));
    }
  }

  Future<void> _export(bool raw) async {
    final report = _report;
    if (report == null) return;
    try {
      await widget.player.exportBenchmark(report, raw: raw);
    } on Object {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Benchmark export is unavailable')));
    }
  }

  void _compare(Map<String, Object?> baseline, Map<String, Object?> current) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) =>
          BenchmarkComparison(baseline: baseline, current: current),
    );
  }

  String _profileSummary(Map<String, Object?> s) {
    final lead = switch (s['adaptive']) {
      'budget_only' => 'C',
      'device' => 'Device-aware',
      final String value =>
        ((int.tryParse(value) ?? 11) / 10).toStringAsFixed(1),
      _ => '1.1',
    };
    return [
      benchmarkTitle(s['pacing']?.toString() ?? 'latest'),
      if (s['pacing'] == 'adaptive') lead,
      if (s['pacing'] == 'adaptive' && s['adaptiveLeadNotice'] is String)
        s['adaptiveLeadNotice'] as String,
      s['capture'] == 'source' ? 'M3.1' : 'M2',
      s['ull'] == true ? 'ULL on' : 'ULL off',
      "Host ${s['hostHz']}",
      "Phone ${s['phoneHz']}",
    ].join(' · ');
  }

  Widget _setup() => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.hostName case final String host)
            Text(host, style: Theme.of(context).textTheme.titleMedium),
          if (_format case final StreamFormat format)
            Text('${format.dimensions} · ${format.videoQuality}'),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _mode,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Stream settings'),
            items: const [
              DropdownMenuItem(
                  value: 'gameplay', child: Text('Use gameplay settings')),
              DropdownMenuItem(value: 'custom', child: Text('Custom')),
              DropdownMenuItem(
                  value: 'experimental', child: Text('Experimental')),
            ],
            onChanged: (mode) {
              if (mode != null) _selectSettings(mode, _profile);
            },
          ),
          if (_gameplay) ...[
            DropdownButtonFormField<String>(
              initialValue: _profile,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Settings profile'),
              items: [
                const DropdownMenuItem(
                    value: '', child: Text('Global settings')),
                for (final game in widget.gameProfiles.entries)
                  DropdownMenuItem(
                      value: game.key,
                      child: Text(game.value, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (profile) {
                if (profile != null) _selectSettings(_mode, profile);
              },
            ),
            if (_profileSettings case final settings?)
              Text(_profileSummary(settings)),
            const Text(
                'Uses fullscreen gameplay rendering. The profile changes stream settings only.'),
          ],
          if (!_cyberpunk)
            Text('Duration', style: Theme.of(context).textTheme.titleSmall),
          if (!_cyberpunk)
            Wrap(spacing: 8, children: [
              for (final minutes in [1, 3, 5, 0])
                ChoiceChip(
                    label: Text(minutes == 0 ? 'Other' : '$minutes min'),
                    selected: _minutes == minutes,
                    onSelected: (_) => setState(() => _minutes = minutes)),
            ]),
          if (!_cyberpunk && _minutes == 0)
            TextField(
              controller: _customMinutes,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(2)
              ],
              decoration: InputDecoration(
                  labelText: 'Minutes',
                  errorText: _validDuration
                      ? null
                      : 'Enter a whole number from 1 to 60'),
              onChanged: (_) => setState(() {}),
            ),
          DropdownButtonFormField<String>(
            initialValue: _workload,
            decoration: const InputDecoration(labelText: 'Workload'),
            items: [
              for (final value in ['steady', 'dynamic', 'extreme', 'cyberpunk'])
                DropdownMenuItem(
                    value: value, child: Text(benchmarkTitle(value))),
            ],
            onChanged: (value) {
              if (value != null)
                setState(() {
                  _workload = value;
                  if (_savedFormat case final base?) _format = _effective(base);
                });
            },
          ),
          if (_cyberpunk)
            const Text(
                'One built-in benchmark pass. Uses the game’s saved graphics settings.'),
          const SizedBox(height: 12),
          if (!_gameplay) ...[
            DropdownButtonFormField<String>(
              initialValue: _capture,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Host capture'),
              items: const [
                DropdownMenuItem(value: 'legacy', child: Text('Standard (M2)')),
                DropdownMenuItem(
                    value: 'source', child: Text('Source-aware (M3.1)')),
              ],
              onChanged: (value) {
                if (value != null) setState(() => _capture = value);
              },
            ),
            if (defaultTargetPlatform == TargetPlatform.android)
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Flutter texture')),
                  ButtonSegment(value: true, label: Text('SurfaceView')),
                ],
                selected: {_useSurfaceView},
                onSelectionChanged: (value) =>
                    setState(() => _useSurfaceView = value.single),
              ),
            const SizedBox(height: 8),
            SegmentedButton<BenchmarkPacing>(
              segments: [
                for (final pace in BenchmarkPacing.values)
                  ButtonSegment(
                      value: pace, label: Text(benchmarkTitle(pace.name))),
              ],
              selected: {_pacing},
              onSelectionChanged: (value) =>
                  setState(() => _pacing = value.single),
            ),
            if (_pacing == BenchmarkPacing.adaptive)
              DropdownButtonFormField<(int, bool)>(
                key: ValueKey(_mode),
                initialValue: _adaptiveLead,
                isExpanded: true,
                decoration: const InputDecoration(
                    labelText: 'Adaptive presentation lead'),
                items: [
                  for (final lead in _leads)
                    if (_mode == 'experimental' ||
                        _customLeads.contains(lead.$1))
                      DropdownMenuItem(
                          value: lead,
                          child: Text(_leadLabel(lead.$1, lead.$2))),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _adaptiveLead = value);
                },
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Ultra Low Latency'),
              value: _ultraLowLatency,
              onChanged: (value) => setState(() => _ultraLowLatency = value),
            ),
            if (widget.setFullscreen != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Fullscreen'),
                value: _fullscreen,
                onChanged: (value) => setState(() => _fullscreen = value),
              ),
          ],
          if (!_immersive)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Live graphs'),
              value: _showGraphs,
              onChanged: (value) => setState(() => _showGraphs = value),
            ),
          FutureBuilder<List<Map<String, Object?>>>(
            future: _saved,
            builder: (context, snapshot) {
              final reports = snapshot.data ?? const [];
              if (reports.isEmpty) return const SizedBox.shrink();
              return ExpansionTile(
                  title: const Text('Saved reports'),
                  children: [
                    for (final report in reports)
                      ListTile(
                          title:
                              Text(report['format']?.toString() ?? 'Benchmark'),
                          subtitle: Text(
                              '${report['status'] ?? ''} · ${report['requestedWorkload'] ?? ''}'),
                          onTap: () => showModalBottomSheet<void>(
                                context: context,
                                isScrollControlled: true,
                                builder: (context) => SafeArea(
                                    child: SizedBox(
                                  height:
                                      MediaQuery.sizeOf(context).height * .8,
                                  child: ListView(
                                      padding: const EdgeInsets.all(20),
                                      children: [
                                        BenchmarkSummaryCards(report: report),
                                        if (report['timelineJson']
                                            case final String json)
                                          BenchmarkTimeline(json: json),
                                        BenchmarkReportDetails(report: report),
                                      ]),
                                )),
                              )),
                  ]);
            },
          ),
        ],
      );

  Widget _preview(double maxHeight) {
    final player = widget.player;
    final view = _viewReady;
    return Center(
        child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: AspectRatio(
        aspectRatio: player.aspectRatio ?? _format?.aspectRatio ?? 16 / 9,
        child: ColoredBox(
            color: Colors.black,
            child: view != null
                ? AndroidVideoSurface(
                    key: ValueKey(view),
                    onCreated: (id) {
                      if (!view.isCompleted) view.complete(id);
                    })
                : player.texture != null && player.firstFrame
                    ? Texture(textureId: player.texture!)
                    : const Center(child: CircularProgressIndicator())),
      ),
    ));
  }

  List<Widget> _results(Map<String, Object?> report, int seconds) => [
        Text('Benchmark results',
            style: Theme.of(context).textTheme.headlineSmall),
        Text(
            '${report['status']} · ${benchmarkTime((report['measuredSeconds'] as num?)?.round() ?? seconds)}'),
        if (report['benchmarkCleanup'] == 'unconfirmed')
          const Text('Could not confirm Cyberpunk closed. Check the PC before repeating the test.')
        else if (report['benchmarkCleanup'] == 'different_app')
          const Text('A different game is active. EchoStream left it running.'),
        if (report['frameSummaryStatus'] == 'unavailable')
          const Text('Frame measurements are unavailable for this run.')
        else if (report['frameTracePublished'] == false)
          const Text('The frame summary is available, but the raw trace could not be saved.'),
        if (report['receiptTraceWritten'] == false)
          const Text('The packet trace could not be saved.'),
        if (report['cleanupFailures'] case final List failures when failures.isNotEmpty)
          Text('Incomplete cleanup · ${failures.join(', ')}'),
        if (report['format'] != null)
          Text(
              'Setup · ${report['format']} · ${report['bitrateMbps']} Mbps'),
        if (report['configuredBitrateKbps'] case final num kbps)
          Text([
            'Client configuration',
            if (report['configuredFps'] case final num fps)
              benchmarkValue(fps, 'FPS', 3),
            benchmarkValue(kbps / 1000, 'Mbps', 3),
          ].join(' · ')),
        Text([
          benchmarkCodec(
              report['codec'], report['codecRequest']?.toString() ?? 'Auto'),
          report['hostName'],
          report['clientDevice'],
          if (report['launchTransport'] case final String launch)
            '$launch launch'
          else if (report['networkHint'] case final String hint)
            '$hint hint'
          else
            report['transport'],
          benchmarkTitle(_workload),
          benchmarkTitle(report['pacing']?.toString() ?? _pacing.name),
          for (final variant in _variants.values)
            if (report['adaptiveLeadPolicy'] == variant.$1) variant.$2,
          if (report['adaptiveLeadPolicy'] == 'device')
            _leadLabel(-1, true)
          else if (report['adaptiveLeadHundredths'] case final num lead)
            _leadLabel(lead.toInt(), report['adaptiveLeadPolicy'] == 'floor')
          else if (report['adaptiveLeadTenths'] case final num lead)
            '${(lead / 10).toStringAsFixed(1)} display periods',
          report['renderer'],
          if (report['fullscreen'] == true) 'Fullscreen',
        ].whereType<String>().join(' · ')),
        if (report['requestedWorkload'] == 'cyberpunk')
          Text(report['sceneAligned'] == true
              ? 'Estimated scene window · ${benchmarkValue(report['gameSceneSeconds'], 's', 1)} · ${benchmarkValue(report['gameAverageFps'], 'game FPS', 1)}'
              : 'Full stream window · Connect the PC companion to estimate the Cyberpunk scene timing.'),
        const SizedBox(height: 12),
        BenchmarkSummaryCards(report: report),
        if (report['timelineJson'] case final String json) ...[
          const SizedBox(height: 16),
          BenchmarkTimeline(
              key: ValueKey(report['presentationRunId']), json: json),
          BenchmarkPipeline(json: json),
        ] else if (report['frameTracePublished'] != false)
          Text(_capturePending
              ? 'Waiting for the combined benchmark capture…'
              : 'Compositor and host graphs require the companion.'),
        BenchmarkReportDetails(report: report),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton(
              onPressed: () => setState(() => _report = null),
              child: const Text('Edit setup')),
          OutlinedButton(onPressed: _save, child: const Text('Save report')),
          OutlinedButton(
              onPressed: () => _save(baseline: true),
              child: const Text('Set as baseline')),
          if (_baseline case final currentBaseline?)
            OutlinedButton(
                onPressed: () => _compare(currentBaseline, report),
                child: const Text('Compare')),
          OutlinedButton(
              onPressed: () => _export(false),
              child: const Text('Export summary')),
          OutlinedButton(
              onPressed: report['presentationRunId'] is String &&
                      report['frameTracePublished'] != false
                  ? () => _export(true)
                  : null,
              child: const Text('Export raw traces')),
        ]),
      ];

  Widget _runningView(int measured, bool warming) {
    return LayoutBuilder(builder: (context, bounds) {
      final videoHeight =
          bounds.maxHeight * (bounds.maxWidth > bounds.maxHeight ? .39 : .35);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _preview(videoHeight),
                const SizedBox(height: 8),
                if (_format case final StreamFormat format)
                  Text('${format.dimensions} / ${format.videoQuality}',
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(_finishing
                    ? 'Preparing report'
                    : !_measuring
                        ? 'Connecting to the PC'
                        : warming
                            ? 'Warming up'
                            : _cyberpunk
                                ? '${benchmarkTime(measured)} · Waiting for Cyberpunk to finish'
                                : '${benchmarkTime(measured)} / ${benchmarkTime(_duration)} / ${benchmarkTime(_duration - measured)} remaining'),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  semanticsLabel: 'Benchmark progress',
                  value:
                      _measuring && !_cyberpunk ? measured / _duration : null,
                ),
                if (_measuring && !_finishing)
                  Text(workloadPhaseHint(_workload, _elapsedSeconds, _duration),
                      maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          const Divider(height: 12),
          Expanded(
              child: SingleChildScrollView(
            key: const ValueKey('benchmark-stats-pane'),
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
            child: _measuring && !warming && !_finishing
                ? BenchmarkLiveDashboard(
                    metrics: widget.player.benchmarkMetrics,
                    seconds: measured.toDouble(),
                    showGraphs: _showGraphs,
                    fps: _format?.fps.toDouble())
                : const SizedBox.shrink(),
          )),
        ],
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_running && _immersive) {
      return PopScope<void>(
        canPop: false,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) unawaited(_finish(interrupted: true));
        },
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(fit: StackFit.expand, children: [
            _preview(double.infinity),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _showControls = !_showControls),
            ),
            if (_showControls)
              SafeArea(
                child: Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: FilledButton(
                      onPressed:
                          _finishing ? null : () => _finish(interrupted: true),
                      child: const Text('End test'),
                    ),
                  ),
                ),
              ),
          ]),
        ),
      );
    }
    final measured = (_elapsedSeconds - _warmup).clamp(0, _duration);
    final warming = _measuring && _elapsedSeconds < _warmup;
    return Scaffold(
      appBar: AppBar(title: const Text('Stream Benchmark'), actions: [
        if (!_running && _report == null && !_gameplay)
          IconButton(
              tooltip: 'Benchmark rates',
              onPressed: _editRates,
              icon: Icon(_rates.isEmpty ? Icons.tune : Icons.tune_rounded,
                  color: _rates.isEmpty
                      ? null
                      : Theme.of(context).colorScheme.primary))
      ]),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: _running
            ? OutlinedButton(
                onPressed: _finishing ? null : () => _finish(interrupted: true),
                child: const Text('End test'))
            : FilledButton(
                onPressed: _validDuration ? _start : null,
                child: Text(_report == null ? 'Start test' : 'Run again')),
      ),
      body: SafeArea(
          child: Center(
              child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: _running
            ? _runningView(measured, warming)
            : SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_report case final report?)
                      ..._results(report, measured)
                    else
                      _setup(),
                    if (_error case final String error)
                      Text(error,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error)),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
      ))),
    );
  }
}

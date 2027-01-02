import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'benchmark_timeline.dart';

String benchmarkTime(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

String benchmarkTitle(String value) => value == 'cyberpunk'
    ? 'Cyberpunk 2077'
    : value.isEmpty
        ? value
        : '${value[0].toUpperCase()}${value.substring(1)}';

String benchmarkValue(Object? value, [String unit = '', int digits = 2]) => value
        is num
    ? '${value.toStringAsFixed(digits)}${unit.isEmpty || unit == '%' ? unit : ' $unit'}'
    : 'Unavailable';

String benchmarkCodec(Object? format, String fallback) => switch (format) {
      1 => 'H.264',
      256 => 'HEVC',
      512 => 'HEVC Main10',
      4096 => 'AV1',
      8192 => 'AV1 Main10',
      _ => fallback,
    };

String workloadPhaseHint(String mode, int seconds, int duration) {
  if (mode != 'dynamic') return benchmarkTitle(mode);
  const phases = [
    'Static fine detail',
    'Steady motion',
    'Independent object motion',
    'Rapid camera movement',
    'Variable contrast and detail',
    'Abrupt scene transitions',
    'Extreme complexity',
    'Idle and activity transitions',
    'Mixed gameplay simulation',
  ];
  final cycle = math.min(duration, 300);
  final phase = math.min(8, (seconds % cycle) * 10 ~/ cycle);
  return 'Expected phase: ${phases[phase]}';
}

class BenchmarkSummaryCards extends StatelessWidget {
  const BenchmarkSummaryCards(
      {super.key, required this.report, this.live = false});

  final Map<String, Object?> report;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final truePresentation = report['presentedFps'] is num;
    final trueFreezes = report['freezeCount'] is num;
    final observedFreezes = report['observedFreezes'] is num;
    final cards = [
      (
        truePresentation ? 'Presented FPS' : 'Surface feedback FPS',
        benchmarkValue(
            report[truePresentation ? 'presentedFps' : 'surfaceFps'], '', 1),
        truePresentation ? 'Compositor' : 'Decoder surface'
      ),
      (
        'Packet loss',
        benchmarkValue(report['preFecPacketLossPct'], '%', 3),
        'Pre-FEC'
      ),
      if (!live)
        (
          'P99 frame interval',
          benchmarkValue(report['presentationIntervalP99'], 'ms'),
          'Compositor'
        ),
      (
        trueFreezes
            ? 'Freezes'
            : observedFreezes
                ? 'Observed freezes'
                : 'Suspected freezes',
        benchmarkValue(
            report[trueFreezes
                ? 'freezeCount'
                : observedFreezes
                    ? 'observedFreezes'
                    : 'suspectedFreezes'],
            '',
            0),
        benchmarkValue(
            report[trueFreezes ? 'worstFreezeMs' : 'suspectedWorstGapMs'],
            'ms',
            0)
      ),
      if (!live)
        (
          'Decoder P95',
          benchmarkValue(report['decodeP95'], 'ms'),
          'Input to output'
        ),
      if (!live)
        (
          'Presentation P95',
          benchmarkValue(report['firstPacketToPresentP95'], 'ms'),
          'From first packet'
        ),
    ];
    final theme = Theme.of(context);
    return LayoutBuilder(builder: (context, size) {
      final columns =
          size.maxWidth >= 245 ? (live && size.maxWidth >= 310 ? 3 : 2) : 1;
      const spacing = 8.0;
      final width = (size.maxWidth - (columns - 1) * spacing) / columns;
      return Wrap(
        spacing: spacing,
        runSpacing: spacing,
        children: [
          for (final (label, value, detail) in cards)
            SizedBox(
              width: width,
              child: Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: theme.textTheme.labelMedium),
                      Text(value,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          )),
                      Text(detail, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    });
  }
}

class BenchmarkLiveDashboard extends StatefulWidget {
  const BenchmarkLiveDashboard({
    super.key,
    required this.metrics,
    required this.seconds,
    required this.showGraphs,
    required this.fps,
  });

  final ValueListenable<Map<String, Object?>?> metrics;
  final double seconds;
  final bool showGraphs;
  final double? fps;

  @override
  State<BenchmarkLiveDashboard> createState() => _BenchmarkLiveDashboardState();
}

class _BenchmarkLiveDashboardState extends State<BenchmarkLiveDashboard> {
  static const _series = [
    ('Network', 'Encoded video payload', 'Mbps', 'videoMbps'),
    ('Network', 'Pre-FEC packet loss', '%', 'preFecPacketLossPct'),
    ('Client', 'Received frames', 'fps', 'receivedFps'),
    ('Client', 'Decoder input to output P95', 'ms', 'decodeP95'),
    ('Display', 'Surface feedback FPS', 'fps', 'surfaceFps'),
    (
      'Display',
      'Compositor updates (unmatched)',
      'fps',
      'compositorUpdatesFps'
    ),
    ('Display', 'Surface feedback interval P99', 'ms', 'surfaceIntervalP99'),
  ];
  final _data = <String, List<List<num>>>{};
  Map<String, Object?>? _current;
  String? _timeline;

  @override
  void initState() {
    super.initState();
    widget.metrics.addListener(_onMetrics);
    _onMetrics();
  }

  @override
  void dispose() {
    widget.metrics.removeListener(_onMetrics);
    super.dispose();
  }

  void _onMetrics() {
    final metrics = widget.metrics.value;
    if (metrics == null) return;
    final time =
        (metrics['sampleTimeSeconds'] as num?)?.toDouble() ?? widget.seconds;
    if (widget.showGraphs) {
      for (final (_, _, _, key) in _series) {
        final value = metrics[key];
        if (value is! num) continue;
        final points = _data.putIfAbsent(key, () => []);
        if (points.length < 7300) points.add([time, value]);
      }

      final groups = <String, List<Map<String, Object>>>{};
      for (final (group, label, unit, key) in _series) {
        final points = _data[key];
        if (points == null || points.isEmpty) continue;
        // Preserve extrema over the full session while keeping live messages small.
        final bucket = math.max(1, (points.length / 360).ceil());
        final displayed = <List<num>>[];
        for (var start = 0; start < points.length; start += bucket) {
          final end = math.min(start + bucket, points.length);
          var low = start;
          var high = start;
          for (var i = start + 1; i < end; i++) {
            if (points[i][1] < points[low][1]) low = i;
            if (points[i][1] > points[high][1]) high = i;
          }
          displayed.add(points[math.min(low, high)]);
          if (low != high) displayed.add(points[math.max(low, high)]);
        }
        (groups[group] ??= []).add(
            {'label': label, 'unit': unit, 'stats': {}, 'points': displayed});
      }
      _timeline = jsonEncode({
        'duration': math.max(time, .1),
        'targetFps': metrics['configuredFps'] ?? widget.fps,
        'groups': groups
      });
    }
    setState(() => _current = metrics);
  }

  @override
  Widget build(BuildContext context) {
    final report = _current;
    if (report == null) return const Text('Collecting live metrics…');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BenchmarkSummaryCards(report: report, live: true),
        if (report['workloadPhase'] case final String phase) Text(phase),
        if (widget.showGraphs && _timeline != null) ...[
          const SizedBox(height: 12),
          RepaintBoundary(
              child: BenchmarkTimeline(json: _timeline!, live: true)),
        ],
      ],
    );
  }
}

class BenchmarkReportDetails extends StatelessWidget {
  const BenchmarkReportDetails({super.key, required this.report});
  final Map<String, Object?> report;

  @override
  Widget build(BuildContext context) {
    final data = <(String, String)>[
      (
        'Video pacing',
        benchmarkTitle((report['pacing'] ?? 'latest').toString())
      ),
      (
        'Ultra Low Latency',
        switch (report['ultraLowLatency']) {
          true => 'On',
          false => 'Off (control)',
          _ => 'Unavailable',
        }
      ),
      if (report['settingsMode'] case final String mode)
        (
          'Settings',
          [mode, report['profileScope']].whereType<String>().join(' · ')
        ),
      if (report['meteredBitrateSelected'] case final bool metered)
        ('Bitrate selection', metered ? 'Metered profile' : 'Unmetered profile'),
      if (report['networkHint'] case final String network)
        ('Android network hint', network),
      if (report['launchTransport'] case final String launch)
        ('HTTPS launch interface', launch),
      if (report['videoIngressStatus'] case final String status)
        (
          'Video UDP ingress · whole session',
          [
            switch (status) {
              'single' => report['videoIngressTransport'] ?? 'Unresolved',
              'mixed' => 'Multiple interfaces',
              'partial' => 'Incomplete coverage',
              'unresolved' => 'Unresolved interface',
              'empty' => 'No positive reads',
              _ => 'Unavailable',
            },
            if (report['videoSocketReads'] case final num reads when reads > 0)
              '${report['videoIngressReads']} of $reads reads identified',
            if (report['videoIngressChanges'] case final num changes
                when changes > 0)
              '$changes transitions',
          ].join(' · ')
        ),
      if (report['networkHintChanges'] case final num count when count > 0)
        ('Network hint changes since startup', count.toString()),
      if (report['launchHintConflictSeen'] == true)
        (
          'Network discrepancy',
          'Android and the launch connection indicated different transports.'
        ),
      if (report['capturePolicy'] case final String policy)
        (
          'Host capture',
          [
            policy == 'source'
                ? 'M3.1'
                : policy == 'legacy'
                    ? 'M2'
                    : 'Unconfirmed',
            if (report['captureOverride'] == true) 'host override',
            if (report['captureRequest'] != policy)
              report['captureRequest'] == 'source'
                  ? 'requested M3.1'
                  : 'requested M2',
          ].join(' · ')
        ),
      if (report['requestedHostHz'] case final num host when host > 0)
        (
          'Virtual display request',
          report['sessionOptionsSupported'] == false &&
                  report['settingsMode'] == 'gameplay'
              ? 'Older host, verify display'
              : '$host Hz'
        ),
      if (report['reportedRefreshHz'] case final num refresh)
        (
          'Phone refresh reported by Android',
          [
            '${refresh.toStringAsFixed(2)} Hz',
            if (report['requestedPhoneHz'] case final num target
                when target > 0)
              '$target Hz requested',
            if (report['requestedPhoneHighest'] == true) 'highest requested',
            if (report['phoneRateFallback'] == true) 'fallback',
          ].join(' / ')
        ),
      if (report['displayOrRateChanges'] case final num count when count > 0)
        ('Display or refresh changes since startup', count.toString()),
      if (report['phoneRateSelection'] case final String selection)
        (
          'Selected display hint',
          selection == 'no_preference'
              ? 'No preference'
              : [
                  benchmarkValue(report['requestedSurfaceHz'], 'Hz'),
                  if (selection == 'listed') 'listed mode',
                  if (selection == 'intermediate') 'intermediate rate',
                ].join(' · ')
        ),
      if (report['surfaceRateHint'] case final String hint)
        (
          'Video surface hint',
          switch (hint) {
            'texture' => 'Flutter texture uses the window hint only',
            'submitted' => 'Submitted to Android',
            'cleared' => 'Cleared',
            'invalid_surface' => 'Surface unavailable',
            'unsupported' => 'Unsupported on this Android version',
            'failed' => 'Request failed',
            _ => 'Unconfirmed',
          }
        ),
      if (report['decoder'] case final String codec) ('Decoder', codec),
      if (report['qtiLowLatencyHint'] case final bool qti)
        (
          'Qualcomm low-latency hint',
          qti ? 'Requested in successful configuration' : 'Off'
        ),
      if (report['missingPackets'] case final num count)
        ('Missing UDP packets', '$count of ${report['sentPackets']}'),
      if (report['missingFrames'] case final num count)
        ('Unrecovered frames', '$count of ${report['sentFrames']}'),
      if (report['presentationCoverage'] case final num coverage)
        (
          'Compositor evidence coverage',
          benchmarkValue(coverage * 100, '%', 1)
        ),
      if (report['repeatedRefreshesLow'] case final num low)
        (
          'Estimated repeated refreshes',
          '${low.round()} to ${(report['repeatedRefreshesHigh'] as num).round()}'
        ),
      if (report['interruptionMs'] case final num total)
        ('Observed interruption time', benchmarkValue(total, 'ms', 1)),
      ('Average encoded video', benchmarkValue(report['videoMbps'], 'Mbps')),
      ('Host encoder target', benchmarkValue(report['encoderMbps'], 'Mbps')),
      ('Received FPS', benchmarkValue(report['receivedFps'], 'fps')),
      ('Decoded FPS', benchmarkValue(report['decodedFps'], 'fps')),
      ('Received frames never shown', _range(report)),
      (
        'Host-to-client frame loss',
        benchmarkValue(report['hostToClientFrameLossPct'], '%')
      ),
      (
        'Lost data packets recovered by FEC',
        report['fecRecoveredDataPct'] == null &&
                report['networkSampleSeconds'] != null
            ? 'No data loss'
            : benchmarkValue(report['fecRecoveredDataPct'], '%')
      ),
      ('Renderer discards', benchmarkValue(report['rendererDrops'], '', 0)),
      ('Trace events dropped', benchmarkValue(report['telemetryDrops'], '', 0)),
      if (report['arrSupported'] case final bool arr)
        ('Android ARR', arr ? 'Supported' : 'Unavailable on this display'),
    ];
    return ExpansionTile(
      initiallyExpanded: true,
      title: const Text('Pipeline details'),
      children: [
        for (final (label, value) in data)
          ListTile(dense: true, title: Text(label), subtitle: Text(value)),
      ],
    );
  }

  String _range(Map<String, Object?> report) {
    final low = report['receivedNeverShownLowerPct'];
    final high = report['receivedNeverShownUpperPct'];
    if (low is! num || high is! num) return 'Unavailable';
    return '${low.toStringAsFixed(2)}%–${high.toStringAsFixed(2)}%';
  }
}

class BenchmarkPipeline extends StatelessWidget {
  const BenchmarkPipeline({super.key, required this.json});
  final String json;

  @override
  Widget build(BuildContext context) {
    final series = <String, num>{};
    try {
      final groups = (jsonDecode(json) as Map)['groups'] as Map;
      for (final group in groups.values) {
        for (final item in group as List) {
          final p95 = (item['stats'] as Map)['p95'];
          if (p95 is num) series[item['label'] as String] = p95;
        }
      }
    } on Object {
      return const SizedBox.shrink();
    }
    final values = [
      (
        'Encoding',
        series['Encoder call to bitstream'],
        const Color(0xff759bf0)
      ),
      (
        'Host transmission',
        series['First to last send'],
        const Color(0xff65c2da)
      ),
      (
        'Network transit estimate',
        series['Host send to first packet (estimated)'],
        const Color(0xffd79c42)
      ),
      ('Decoding', series['Decoder input to output'], const Color(0xffaa8df0)),
      (
        'Presentation wait',
        series['Surface submission to presentation'],
        const Color(0xff6bc5a4)
      ),
    ];
    final scale = values.fold<num>(1, (max, row) => math.max(max, row.$2 ?? 0));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Divider(),
      Text('Pipeline latency P95',
          style: Theme.of(context).textTheme.titleMedium),
      for (final (label, value, color) in values)
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(child: Text(label)),
                  Text(benchmarkValue(value, 'ms', 1))
                ]),
                if (value != null)
                  LinearProgressIndicator(
                    value: (value / scale).clamp(0, 1).toDouble(),
                    backgroundColor:
                        Theme.of(context).colorScheme.surfaceContainerHighest,
                    color: color,
                    borderRadius: BorderRadius.circular(5),
                  ),
              ],
            )),
      Text('Stage percentiles describe separate distributions.',
          style: Theme.of(context).textTheme.bodySmall),
    ]);
  }
}

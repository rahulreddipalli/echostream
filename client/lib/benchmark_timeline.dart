import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

class BenchmarkTimeline extends StatefulWidget {
  const BenchmarkTimeline(
      {super.key, required this.json, this.live = false, this.baselineJson});

  final String json;
  final bool live;
  final String? baselineJson;

  @override
  State<BenchmarkTimeline> createState() => _BenchmarkTimelineState();
}

class _TimelineMetric {
  _TimelineMetric(Map<String, dynamic> value)
      : label = value['label'] as String,
        unit = value['unit'] as String,
        stats = Map<String, num?>.from(value['stats'] as Map),
        phaseStats = (value['phaseStats'] as Map? ?? {}).map(
          (key, stats) =>
              MapEntry(key.toString(), Map<String, num?>.from(stats as Map)),
        ),
        points = (value['points'] as List).map((point) {
          final values = point as List;
          return Offset(
              (values[0] as num).toDouble(), (values[1] as num).toDouble());
        }).toList(growable: false);

  final String label;
  final String unit;
  final Map<String, num?> stats;
  final Map<String, Map<String, num?>> phaseStats;
  final List<Offset> points;

  String format(num? value) =>
      value == null ? '—' : '${value.toStringAsFixed(2)} $unit';
}

class _BenchmarkTimelineState extends State<BenchmarkTimeline> {
  final _selected = <String, int>{};
  final _groups = <String, List<_TimelineMetric>>{};
  double _duration = 0;
  RangeValues _range = const RangeValues(0, 0);
  double? _cursor;
  int _window = 30;
  String? _phaseIndex;
  Map<String, dynamic>? _incident;
  final _rangeAnchor = GlobalKey();
  bool _following = true;
  double? _reference;
  List<Map<String, dynamic>> _incidents = [];
  List<Map<String, dynamic>> _phases = [];
  final _baseline = <String, _TimelineMetric>{};

  @override
  void initState() {
    super.initState();
    _read(reset: true);
    try {
      if (widget.baselineJson case final String json) {
        final groups = (jsonDecode(json) as Map)['groups'] as Map;
        for (final group in groups.values) {
          for (final item in group as List) {
            final metric = _TimelineMetric(item as Map<String, dynamic>);
            _baseline[metric.label] = metric;
          }
        }
      }
    } on Object {
      _baseline.clear();
    }
  }

  @override
  void didUpdateWidget(covariant BenchmarkTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.json != oldWidget.json) _read();
  }

  void _read({bool reset = false}) {
    try {
      final decoded = jsonDecode(widget.json) as Map;
      _duration = (decoded['duration'] as num).toDouble();
      final fps = decoded['targetFps'];
      _reference = fps is num && fps > 0 ? 1000 / fps : null;
      _incidents =
          (decoded['incidents'] as List? ?? []).cast<Map<String, dynamic>>();
      _phases = (decoded['phases'] as List? ?? []).cast<Map<String, dynamic>>();
      if (widget.live && _following)
        _follow();
      else if (reset) _range = RangeValues(0, _duration);
      _groups.clear();
      for (final MapEntry(:key, :value) in (decoded['groups'] as Map).entries) {
        final list = (value as List)
            .map((item) => _TimelineMetric(item as Map<String, dynamic>))
            .toList();
        _groups[key as String] = list;
        if (reset && key == 'Display') {
          final preferred = list
              .indexWhere((m) => m.label == 'Actual presentation intervals');
          if (preferred >= 0) _selected[key] = preferred;
        }
      }
    } on Object {
      _groups.clear();
    }
  }

  void _follow() => _range = RangeValues(
      _window == 0 ? 0 : math.max(0, _duration - _window), _duration);

  void _inspect(double time) {
    _following = false;
    _cursor = time;
  }

  void _zoomAround(double time) {
    _inspect(time);
    _phaseIndex = null;
    _range = RangeValues(math.max(0, time - 2), math.min(_duration, time + 2));
  }

  @override
  Widget build(BuildContext context) {
    if (_groups.isEmpty || !_duration.isFinite || _duration <= 0) {
      return const Text('No timeline samples were captured.');
    }
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Benchmark timeline',
            key: _rangeAnchor, style: theme.textTheme.titleLarge),
        const SizedBox(height: 6),
        if (widget.live)
          Wrap(spacing: 8, children: [
            for (final seconds in [10, 30, 60, 0])
              ChoiceChip(
                label: Text(seconds == 0 ? 'Full session' : 'Last $seconds s'),
                selected: _following && _window == seconds,
                onSelected: (_) => setState(() {
                  _window = seconds;
                  _following = true;
                  _follow();
                }),
              ),
            TextButton(
                onPressed: () => setState(() {
                      _following = !_following;
                      if (_following) {
                        _cursor = null;
                        _follow();
                      }
                    }),
                child: Text(_following ? 'Pause graph' : 'Return to live')),
          ]),
        if (_phases.isNotEmpty)
          DropdownButton<double>(
            isExpanded: true,
            hint: const Text('Jump to workload phase'),
            items: [
              for (final phase in _phases)
                DropdownMenuItem(
                    value: (phase['start'] as num).toDouble(),
                    child: Text('${phase['label']} / ${phase['cycle']}')),
            ],
            onChanged: (selected) {
              if (selected == null) return;
              final phase = _phases.firstWhere((p) => p['start'] == selected);
              setState(() {
                _following = false;
                _phaseIndex = phase['index']?.toString();
                _range = RangeValues(selected,
                    math.min(_duration, (phase['end'] as num).toDouble()));
              });
            },
          ),
        RangeSlider(
          values: _range,
          max: _duration,
          labels: RangeLabels('${_range.start.toStringAsFixed(1)} s',
              '${_range.end.toStringAsFixed(1)} s'),
          onChanged: (range) {
            if (range.end - range.start < math.min(.25, _duration)) return;
            setState(() {
              _following = false;
              _phaseIndex = null;
              _range = range;
              _cursor = _cursor?.clamp(range.start, range.end).toDouble();
            });
          },
        ),
        if (_cursor != null)
          Text('Selected time ${_cursor!.toStringAsFixed(3)} s after warm-up'),
        if (_incident case final incident?)
          ExpansionTile(
            key: ValueKey(incident['time']),
            title: Text('${incident['durationMs']} ms · ${incident['cause']}'),
            subtitle: Text(
                '${incident['severity']} · ${incident['confidence']} confidence'),
            children: [
              for (final entry
                  in (incident['evidenceMs'] as Map? ?? const {}).entries)
                ListTile(
                    dense: true,
                    title: Text(entry.key.toString()),
                    trailing: Text(entry.value == null
                        ? 'Unavailable'
                        : '${entry.value} ms')),
            ],
          ),
        for (final group in [
          'Display',
          'Host',
          'Network',
          'Client',
          'Cadence',
          'Transmission',
          'Connection'
        ])
          if (_groups.containsKey(group)) _group(context, group),
        if (_incidents.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Detected interruptions', style: theme.textTheme.titleMedium),
          for (final incident in _incidents)
            ListTile(
              dense: true,
              leading:
                  Icon(Icons.error_outline, color: theme.colorScheme.error),
              title: Text(
                  '${(incident['time'] as num).toStringAsFixed(2)} s / ${(incident['durationMs'] as num).toStringAsFixed(0)} ms'),
              subtitle: Text(
                  '${incident['cause']} / ${incident['confidence']} confidence'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                setState(() {
                  _incident = incident;
                  _zoomAround((incident['time'] as num).toDouble());
                });
                if (_rangeAnchor.currentContext case final anchor?) {
                  Scrollable.ensureVisible(anchor,
                      duration: const Duration(milliseconds: 160));
                }
              },
            ),
        ],
      ],
    );
  }

  Widget _group(BuildContext context, String group) {
    final choices = _groups[group];
    final theme = Theme.of(context);
    if (choices == null || choices.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(group == 'Display'
            ? 'No frame-matched compositor timing was captured.'
            : 'No ${group.toLowerCase()} timeline samples were available.'),
      );
    }
    final index = math.min(_selected[group] ?? 0, choices.length - 1);
    final metric = choices[index];
    final phaseStats = metric.phaseStats[_phaseIndex];
    final stats = phaseStats ?? metric.stats;
    final points = metric.points
        .where((p) => p.dx >= _range.start && p.dx <= _range.end)
        .toList(growable: false);
    final cursor = _cursor;
    Offset? nearest;
    if (cursor != null && points.isNotEmpty) {
      nearest = points.reduce(
          (a, b) => (a.dx - cursor).abs() < (b.dx - cursor).abs() ? a : b);
    }
    final baseline = (_baseline[metric.label]?.points ?? const <Offset>[])
        .where((p) => p.dx >= _range.start && p.dx <= _range.end)
        .toList(growable: false);
    final reference = metric.unit == 'ms' &&
            (group == 'Cadence' || metric.label.contains('interval'))
        ? _reference
        : null;
    final values = [
      for (final point in [...points, ...baseline]) point.dy,
      if (reference != null) reference
    ];
    final low = values.isEmpty ? 0.0 : values.reduce(math.min);
    final high = values.isEmpty ? 1.0 : values.reduce(math.max);
    final color = switch (group) {
      'Host' => const Color(0xff759bf0),
      'Transmission' => const Color(0xff65c2da),
      'Network' => const Color(0xffd79c42),
      'Client' => const Color(0xffaa8df0),
      'Display' => const Color(0xff6bc5a4),
      _ => theme.colorScheme.primary,
    };
    final markers = [
      for (final incident in _incidents)
        if ((incident['time'] as num) >= _range.start &&
            (incident['time'] as num) <= _range.end)
          (incident['time'] as num).toDouble(),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(group, style: theme.textTheme.titleMedium),
            DropdownButton<int>(
              value: index,
              isExpanded: true,
              items: [
                for (var i = 0; i < choices.length; i++)
                  DropdownMenuItem(value: i, child: Text(choices[i].label)),
              ],
              onChanged: (i) {
                if (i != null) setState(() => _selected[group] = i);
              },
            ),
            if (points.isEmpty)
              const SizedBox(
                  height: 130,
                  child: Center(child: Text('No samples in this interval')))
            else ...[
              Text(metric.format(high), style: theme.textTheme.bodySmall),
              SizedBox(
                height: 120,
                child: LayoutBuilder(
                  builder: (context, bounds) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (event) => setState(() {
                      final fraction =
                          (event.localPosition.dx / bounds.maxWidth)
                              .clamp(0.0, 1.0);
                      _inspect(_range.start +
                          fraction * (_range.end - _range.start));
                    }),
                    onHorizontalDragUpdate: (event) => setState(() {
                      final fraction =
                          (event.localPosition.dx / bounds.maxWidth)
                              .clamp(0.0, 1.0);
                      _inspect(_range.start +
                          fraction * (_range.end - _range.start));
                    }),
                    child: RepaintBoundary(
                        child: CustomPaint(
                      painter: _TimelinePainter(
                          points,
                          _range,
                          low,
                          high,
                          cursor,
                          color,
                          theme.colorScheme.outlineVariant,
                          baseline,
                          reference,
                          markers,
                          theme.colorScheme.error),
                      child: const SizedBox.expand(),
                    )),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('${_range.start.toStringAsFixed(2)} s',
                      style: theme.textTheme.bodySmall),
                  Text(metric.format(low), style: theme.textTheme.bodySmall),
                  Text('${_range.end.toStringAsFixed(2)} s',
                      style: theme.textTheme.bodySmall),
                ],
              ),
            ],
            if (nearest != null)
              Text(
                  'Nearest sample ${metric.format(nearest.dy)} at ${nearest.dx.toStringAsFixed(3)} s'),
            const SizedBox(height: 8),
            if (baseline.isNotEmpty)
              const Text('Solid / Current    Dashed / Baseline'),
            if (reference != null) Text('Ideal ${metric.format(reference)}'),
            if (stats.isNotEmpty)
              Text(phaseStats == null ? 'Whole run' : 'Selected phase',
                  style: theme.textTheme.bodySmall),
            Wrap(
              spacing: 18,
              runSpacing: 6,
              children: [
                for (final (key, label) in const [
                  ('avg', 'Avg'),
                  ('min', 'Min'),
                  ('max', 'Max'),
                  ('p50', 'P50'),
                  ('p95', 'P95'),
                  ('p99', 'P99'),
                  ('p999', 'P99.9'),
                  ('p9999', 'P99.99'),
                ])
                  if (stats.containsKey(key))
                    Text('$label ${metric.format(stats[key])}'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TimelinePainter extends CustomPainter {
  const _TimelinePainter(
      this.points,
      this.range,
      this.low,
      this.high,
      this.cursor,
      this.lineColor,
      this.gridColor,
      this.baseline,
      this.reference,
      this.markers,
      this.markerColor);

  final List<Offset> points;
  final RangeValues range;
  final double low, high;
  final double? cursor;
  final Color lineColor, gridColor, markerColor;
  final List<Offset> baseline;
  final List<double> markers;
  final double? reference;

  @override
  void paint(Canvas canvas, Size size) {
    double x(double time) =>
        (time - range.start) * size.width / (range.end - range.start);
    double y(double value) => high == low
        ? size.height / 2
        : size.height - (value - low) * size.height / (high - low);
    final grid = Paint()..color = gridColor;
    for (var i = 0; i <= 4; i++) {
      final row = size.height * i / 4;
      canvas.drawLine(Offset(0, row), Offset(size.width, row), grid);
    }
    if (cursor case final time?) {
      canvas.drawLine(Offset(x(time), 0), Offset(x(time), size.height),
          grid..strokeWidth = 2);
    }
    for (final marker in markers) {
      canvas.drawLine(
          Offset(x(marker), 0),
          Offset(x(marker), size.height),
          Paint()
            ..color = markerColor.withValues(alpha: .45)
            ..strokeWidth = 2);
    }
    if (reference case final ideal?) {
      canvas.drawLine(
          Offset(0, y(ideal)),
          Offset(size.width, y(ideal)),
          Paint()
            ..color = gridColor
            ..strokeWidth = 2);
    }
    final baselinePaint = Paint()
      ..color = lineColor.withValues(alpha: .55)
      ..strokeWidth = 1.25;
    for (var i = 1; i < baseline.length; i++) {
      final from = Offset(x(baseline[i - 1].dx), y(baseline[i - 1].dy));
      final to = Offset(x(baseline[i].dx), y(baseline[i].dy));
      final distance = (to - from).distance;
      for (double start = 0; start < distance; start += 7) {
        canvas.drawLine(
            Offset.lerp(from, to, start / distance)!,
            Offset.lerp(from, to, math.min(start + 4, distance) / distance)!,
            baselinePaint);
      }
    }
    final line = Paint()
      ..color = lineColor
      ..strokeWidth = 1.25
      ..style = PaintingStyle.stroke;
    final path = Path()..moveTo(x(points.first.dx), y(points.first.dy));
    for (final point in points.skip(1)) {
      path.lineTo(x(point.dx), y(point.dy));
    }
    if (points.length == 1) {
      canvas.drawCircle(
          Offset(x(points.first.dx), y(points.first.dy)), 2, line);
    } else {
      canvas.drawPath(path, line);
    }
  }

  @override
  bool shouldRepaint(covariant _TimelinePainter oldDelegate) =>
      points != oldDelegate.points ||
      range != oldDelegate.range ||
      low != oldDelegate.low ||
      high != oldDelegate.high ||
      cursor != oldDelegate.cursor ||
      lineColor != oldDelegate.lineColor ||
      gridColor != oldDelegate.gridColor ||
      baseline != oldDelegate.baseline ||
      reference != oldDelegate.reference ||
      markers != oldDelegate.markers ||
      markerColor != oldDelegate.markerColor;
}

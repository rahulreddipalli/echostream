import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

class BenchmarkTimeline extends StatefulWidget {
  const BenchmarkTimeline({super.key, required this.json});

  final String json;

  @override
  State<BenchmarkTimeline> createState() => _BenchmarkTimelineState();
}

class _TimelineMetric {
  _TimelineMetric(Map<String, dynamic> value)
      : label = value['label'] as String,
        unit = value['unit'] as String,
        stats = Map<String, num?>.from(value['stats'] as Map),
        points = (value['points'] as List).map((point) {
          final values = point as List;
          return Offset((values[0] as num).toDouble(), (values[1] as num).toDouble());
        }).toList(growable: false);

  final String label;
  final String unit;
  final Map<String, num?> stats;
  final List<Offset> points;

  String format(num? value) => value == null ? '—' : '${value.toStringAsFixed(2)} $unit';
}

class _BenchmarkTimelineState extends State<BenchmarkTimeline> {
  final _selected = <String, int>{};
  final _groups = <String, List<_TimelineMetric>>{};
  double _duration = 0;
  RangeValues _range = const RangeValues(0, 0);
  double? _cursor;

  @override
  void initState() {
    super.initState();
    try {
      final decoded = jsonDecode(widget.json) as Map;
      _duration = (decoded['duration'] as num).toDouble();
      _range = RangeValues(0, _duration);
      for (final MapEntry(:key, :value) in (decoded['groups'] as Map).entries) {
        _groups[key as String] = (value as List)
            .map((item) => _TimelineMetric(item as Map<String, dynamic>))
            .toList(growable: false);
      }
    } on Object {
      _groups.clear();
    }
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
        Text('Benchmark timeline', style: theme.textTheme.titleLarge),
        const SizedBox(height: 6),
        const Text('Drag the range handles to zoom. Tap any chart to inspect the same time across all charts.'),
        RangeSlider(
          values: _range,
          max: _duration,
          labels: RangeLabels('${_range.start.toStringAsFixed(1)} s', '${_range.end.toStringAsFixed(1)} s'),
          onChanged: (range) {
            if (range.end - range.start < math.min(.25, _duration)) return;
            setState(() {
              _range = range;
              _cursor = _cursor?.clamp(range.start, range.end).toDouble();
            });
          },
        ),
        if (_cursor != null)
          Text('Selected time ${_cursor!.toStringAsFixed(3)} s after warm-up'),
        for (final group in const ['Host', 'Network', 'Client', 'Display']) _group(context, group),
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
    final index = _selected[group] ?? 0;
    final metric = choices[index];
    final points = metric.points
        .where((p) => p.dx >= _range.start && p.dx <= _range.end)
        .toList(growable: false);
    final cursor = _cursor;
    Offset? nearest;
    if (cursor != null && points.isNotEmpty) {
      nearest = points.reduce(
          (a, b) => (a.dx - cursor).abs() < (b.dx - cursor).abs() ? a : b);
    }
    final low = points.isEmpty ? 0.0 : points.map((p) => p.dy).reduce(math.min);
    final high = points.isEmpty ? 1.0 : points.map((p) => p.dy).reduce(math.max);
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
              const SizedBox(height: 130, child: Center(child: Text('No samples in this interval')))
            else ...[
              Text(metric.format(high), style: theme.textTheme.bodySmall),
              SizedBox(
                height: 120,
                child: LayoutBuilder(
                  builder: (context, bounds) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (event) => setState(() {
                      final fraction = (event.localPosition.dx / bounds.maxWidth).clamp(0.0, 1.0);
                      _cursor = _range.start + fraction * (_range.end - _range.start);
                    }),
                    child: CustomPaint(
                      painter: _TimelinePainter(points, _range, low, high, cursor,
                          theme.colorScheme.primary, theme.colorScheme.outlineVariant),
                      child: const SizedBox.expand(),
                    ),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('${_range.start.toStringAsFixed(2)} s', style: theme.textTheme.bodySmall),
                  Text(metric.format(low), style: theme.textTheme.bodySmall),
                  Text('${_range.end.toStringAsFixed(2)} s', style: theme.textTheme.bodySmall),
                ],
              ),
            ],
            if (nearest != null) Text('Nearest sample ${metric.format(nearest.dy)} at ${nearest.dx.toStringAsFixed(3)} s'),
            const SizedBox(height: 8),
            Text('Whole run', style: theme.textTheme.bodySmall),
            Wrap(
              spacing: 18,
              runSpacing: 6,
              children: [
                for (final (key, label) in const [
                  ('avg', 'Avg'), ('min', 'Min'), ('max', 'Max'), ('p95', 'P95'), ('p99', 'P99'),
                ])
                  Text('$label ${metric.format(metric.stats[key])}'),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TimelinePainter extends CustomPainter {
  const _TimelinePainter(this.points, this.range, this.low, this.high,
      this.cursor, this.lineColor, this.gridColor);

  final List<Offset> points;
  final RangeValues range;
  final double low, high;
  final double? cursor;
  final Color lineColor, gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    double x(double time) => (time - range.start) * size.width / (range.end - range.start);
    double y(double value) => high == low
        ? size.height / 2
        : size.height - (value - low) * size.height / (high - low);
    final grid = Paint()..color = gridColor;
    for (var i = 0; i <= 4; i++) {
      final row = size.height * i / 4;
      canvas.drawLine(Offset(0, row), Offset(size.width, row), grid);
    }
    if (cursor case final time?) {
      canvas.drawLine(Offset(x(time), 0), Offset(x(time), size.height), grid..strokeWidth = 2);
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
      canvas.drawCircle(Offset(x(points.first.dx), y(points.first.dy)), 2, line);
    } else {
      canvas.drawPath(path, line);
    }
  }

  @override
  bool shouldRepaint(covariant _TimelinePainter oldDelegate) =>
      points != oldDelegate.points || range != oldDelegate.range ||
      low != oldDelegate.low || high != oldDelegate.high ||
      cursor != oldDelegate.cursor || lineColor != oldDelegate.lineColor ||
      gridColor != oldDelegate.gridColor;
}

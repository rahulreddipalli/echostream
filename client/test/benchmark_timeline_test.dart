import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/benchmark_timeline.dart';

String _timeline(int duration) => jsonEncode({
      'duration': duration,
      'groups': {
        'Display': [
          {
            'label': 'Actual presentation intervals',
            'unit': 'ms',
            'stats': {'p95': 16.7},
            'points': [
              [0, 16.7],
              [40, 16.7],
              [49, 140],
            ],
          },
        ],
      },
    });

void main() {
  testWidgets('Pause retains the historical range while live data continues',
      (tester) async {
    Future<void> show(int duration) => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: BenchmarkTimeline(json: _timeline(duration), live: true),
            ),
          ),
        ));
    RangeValues range() => tester.widget<RangeSlider>(find.byType(RangeSlider)).values;

    await show(50);
    expect(range(), const RangeValues(20, 50));
    await tester.tap(find.text('Pause graph'));
    await tester.pump();
    await show(60);
    expect(range(), const RangeValues(20, 50));
    await tester.tap(find.text('Return to live'));
    await tester.pump();
    expect(range(), const RangeValues(30, 60));
  });
}

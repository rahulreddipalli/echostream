import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/embedded_player.dart';
import '../lib/demo_session.dart' show StreamFormat;
import '../lib/stream_benchmark.dart';

class _BenchmarkPlayer extends EmbeddedPlayer {
  int finishes = 0;
  BenchmarkPacing? requestedPacing;
  bool? requestedUltraLowLatency;
  Map<String, Object?>? presentationCapture;
  final live = ValueNotifier<Map<String, Object?>?>(null);

  @override
  ValueListenable<Map<String, Object?>?> get benchmarkMetrics => live;

  @override
  Future<Map<String, Object?>?> loadBenchmarkPresentation(String runId) async {
    expect(runId, '42');
    return presentationCapture;
  }

  @override
  void dispose() {
    live.dispose();
    super.dispose();
  }

  @override
  Future<void> startBenchmark(String hostUuid, int width, int height,
      {int? surfaceViewId,
      BenchmarkPacing pacing = BenchmarkPacing.latest,
      bool ultraLowLatency = false}) async {
    expect(hostUuid, 'paired-pc');
    expect((width, height), (1280, 720));
    requestedPacing = pacing;
    requestedUltraLowLatency = ultraLowLatency;
    texture = 1;
    firstFrame = true;
    notifyListeners();
  }

  @override
  Future<Map<String, Object?>?> finishBenchmark() async {
    finishes++;
    texture = null;
    firstFrame = false;
    notifyListeners();
    return {
      'videoMbps': 24.25,
      'ultraLowLatency': requestedUltraLowLatency,
      'encoderMbps': 24.59,
      'rendererDrops': 2,
      'preFecPacketLossPct': 1.25,
      'hostToClientFrameLossPct': .5,
      'fecRecoveredDataPct': 80.0,
      'networkSampleSeconds': 22.0,
      'presentationRunId': '42',
      'telemetryDrops': 0
    };
  }
}

Future<StreamFormat> _format() async => const StreamFormat(1280, 720, 60, 12);

void main() {
  testWidgets(
      'The visible benchmark replaces the video with its measured report',
      (tester) async {
    final player = _BenchmarkPlayer();
    await tester.pumpWidget(MaterialApp(
        home: StreamBenchmarkPage(
      hostUuid: 'paired-pc',
      player: player,
      loadFormat: _format,
    )));
    await tester.tap(find.text('Start test'));
    await tester.pump();
    expect(player.requestedPacing, BenchmarkPacing.latest);
    expect(player.requestedUltraLowLatency, isFalse);
    expect(find.byType(Texture), findsOneWidget);
    expect(find.text('Warming up…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 14));
    expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        .5);
    player.live.value = {
      'receivedFps': 60.0,
      'submittedFps': 58.0,
      'videoMbps': 23.5,
    };
    await tester.pump();
    expect(find.text('60.00 fps'), findsOneWidget);
    expect(find.text('58.00 fps'), findsOneWidget);
    expect(find.text('23.50 Mbps'), findsOneWidget);
    expect(find.byType(Texture), findsOneWidget);
    await tester.pump(const Duration(seconds: 13));
    await tester.pumpAndSettle();
    expect(player.finishes, 1);
    expect(find.byType(Texture), findsNothing);
    expect(find.text('Off (control)'), findsOneWidget);
    expect(find.text('24.25 Mbps'), findsOneWidget);
    expect(find.text('24.59 Mbps'), findsOneWidget);
    expect(find.text('1.25%'), findsOneWidget);
    expect(find.text('0.50%'), findsOneWidget);
    expect(find.text('80.00%'), findsOneWidget);
    expect(find.text('Waiting for the combined benchmark capture…'),
        findsOneWidget);
    player.presentationCapture = {
      'firstPacketToPresentP95': 22.75,
      'presentationSamples': 100,
      'receivedNeverShownLowerPct': 2.0,
      'receivedNeverShownUpperPct': 3.0,
      'timelineJson': '{"duration":24,"groups":{"Display":['
          '{"label":"Presentation intervals","unit":"ms",'
          '"stats":{"avg":8.3,"min":8.2,"max":8.4,"p95":8.4,"p99":8.4},'
          '"points":[[0.2,8.2],[0.3,8.4]]}]}}',
    };
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.text('22.75 ms'), findsOneWidget);
    expect(find.text('2.00%–3.00%'), findsOneWidget);
    expect(find.text('Benchmark timeline'), findsOneWidget);
    expect(find.text('P95 8.40 ms'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    player.dispose();
  });

  testWidgets('Ultra Low Latency can be enabled and appears in the report',
      (tester) async {
    final player = _BenchmarkPlayer();
    await tester.pumpWidget(MaterialApp(
        home: StreamBenchmarkPage(
      hostUuid: 'paired-pc',
      player: player,
      loadFormat: _format,
    )));
    await tester.tap(find.text('Ultra Low Latency'));
    await tester.pump();
    await tester.tap(find.text('Start test'));
    await tester.pump();
    expect(player.requestedUltraLowLatency, isTrue);
    await tester.pump(const Duration(seconds: 27));
    await tester.pumpAndSettle();
    expect(find.text('On'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    player.dispose();
  });

  for (final (label, pacing) in [
    ('Balanced', BenchmarkPacing.balanced),
    ('Adaptive', BenchmarkPacing.adaptive),
  ]) {
    testWidgets('Cancelling $label discards the partial report',
        (tester) async {
      final player = _BenchmarkPlayer();
      await tester.pumpWidget(MaterialApp(
          home: StreamBenchmarkPage(
        hostUuid: 'paired-pc',
        player: player,
        loadFormat: _format,
      )));
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.tap(find.text('Start test'));
      await tester.pump();
      expect(player.requestedPacing, pacing);
      await tester.tap(find.text('Cancel test'));
      await tester.pumpAndSettle();
      expect(player.finishes, 1);
      expect(find.text('Start test'), findsOneWidget);
      expect(find.text('24.25 Mbps'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      player.dispose();
    });
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/benchmark_reports.dart';
import '../lib/benchmark_dashboard.dart';
import '../lib/embedded_player.dart';
import '../lib/demo_session.dart' show StreamFormat;
import '../lib/stream_benchmark.dart';

class _BenchmarkPlayer extends EmbeddedPlayer {
  @override
  Future<bool> supportsLiveSurface() async => false;

  int finishes = 0;
  String? mode;
  String? requestedProfile;
  String? requestedCapture;
  int? duration;
  Map<String, int>? overrides;
  String? workloadMode;
  BenchmarkPacing? requestedPacing;
  String? requestedVariant;
  int? requestedLead;
  bool? requestedFloor;
  bool? requestedUltraLowLatency;
  Map<String, Object?>? presentationCapture;
  int captureRequests = 0;
  Map<String, Object?> extraReport = {};
  final live = ValueNotifier<Map<String, Object?>?>(null);

  void finishGame() {
    benchmarkComplete = true;
    notifyListeners();
  }

  @override
  ValueListenable<Map<String, Object?>?> get benchmarkMetrics => live;

  @override
  Future<Map<String, Object?>?> loadBenchmarkPresentation(String runId) async {
    captureRequests++;
    expectSync(runId, '42');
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
      String workload = 'dynamic'}) async {
    mode = settingsMode;
    requestedProfile = profile;
    requestedCapture = capture;
    overrides = rates;
    duration = durationSeconds;
    workloadMode = workload;
    expect(hostUuid, 'paired-pc');
    expect((width, height), (1280, 720));
    requestedPacing = pacing;
    requestedVariant = adaptiveVariant;
    requestedLead = adaptiveLeadHundredths;
    requestedFloor = adaptiveDeadlineFloor;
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
      if (workloadMode == 'cyberpunk') 'benchmarkCleanup': 'unconfirmed',
      'configuredFps': 59.94005966,
      'configuredBitrateKbps': 10500,
      'ultraLowLatency': requestedUltraLowLatency,
      'encoderMbps': 24.59,
      'rendererDrops': 2,
      'preFecPacketLossPct': 1.25,
      'hostToClientFrameLossPct': .5,
      'fecRecoveredDataPct': 80.0,
      'networkSampleSeconds': 22.0,
      'presentationRunId': '42',
      'telemetryDrops': 0,
      ...extraReport,
    };
  }
}

Future<StreamFormat> _format() async => const StreamFormat(1280, 720, 60, 12);

Future<void> _open(WidgetTester tester, _BenchmarkPlayer player,
    {Future<void> Function(bool)? fullscreen}) async {
  await tester.binding.setSurfaceSize(const Size(800, 1400));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(MaterialApp(
      home: StreamBenchmarkPage(
    hostUuid: 'paired-pc',
    player: player,
    loadFormat: _format,
    setFullscreen: fullscreen,
  )));
  await tester.pump();
  if (find.text('Flutter texture').evaluate().isNotEmpty) {
    await tester.tap(find.text('Flutter texture'));
    await tester.pump();
  }
}

void main() {
  testWidgets('Gameplay uses a title profile and skips benchmark overrides',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final player = _BenchmarkPlayer();
    await tester.pumpWidget(MaterialApp(
        home: StreamBenchmarkPage(
      hostUuid: 'paired-pc',
      player: player,
      loadFormat: _format,
      gameProfiles: const {'abc': 'Test game'},
      loadProfileFormat: (key) async =>
          StreamFormat(1280, 720, key == 'abc' ? 120 : 60, 24),
      loadProfileSettings: (key) async => {
        'pacing': 'adaptive',
        'adaptive': '11',
        'adaptiveLeadNotice': 'Adaptive C is benchmark-only.',
        'capture': 'legacy',
        'ull': true
      },
    )));
    await tester.pumpAndSettle();
    for (final label in [
      'Custom',
      'Use gameplay settings',
      'Global settings',
      'Test game'
    ]) {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('120Hz'), findsOneWidget);
    expect(find.textContaining('ULL on'), findsOneWidget);
    expect(find.textContaining('Adaptive C is benchmark-only.'), findsOneWidget);
    expect(find.byTooltip('Benchmark rates'), findsNothing);
    await tester.tap(find.text('Start test'));
    await tester.pump();
    expect(player.mode, 'gameplay');
    expect(player.requestedProfile, 'abc');
    expect(player.overrides, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    player.dispose();
  });
  testWidgets('Custom selects M2 and Adaptive C without lab-only leads',
      (tester) async {
    final player = _BenchmarkPlayer();
    await _open(tester, player);
    for (final label in [
      'Source-aware (M3.1)',
      'Standard (M2)',
      'Adaptive',
      'Auto (device-aware)',
      'C · Up to 1/4 refresh'
    ]) {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }
    expect(find.text('Immediate release'), findsNothing);
    await tester.tap(find.text('Start test'));
    await tester.pump();
    expect(player.mode, 'custom');
    expect(player.requestedCapture, 'legacy');
    expect(player.requestedVariant, 'budget_only');
    await tester.pumpWidget(const SizedBox.shrink());
    player.dispose();
  });

  for (final variant in {
    'A · Keep new phase': 'stay',
    'B · Up to 1/8 refresh': 'small_budget',
    'C · Up to 1/4 refresh': 'budget_only',
  }.entries) {
    testWidgets('Adaptive benchmark passes ${variant.value}', (tester) async {
      final player = _BenchmarkPlayer();
      await _open(tester, player);
      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Experimental').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Adaptive'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Auto (device-aware)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(variant.key).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start test'));
      await tester.pump();
      expect(player.requestedVariant, variant.value);
      expect(player.requestedLead, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      player.dispose();
    });
  }

  testWidgets(
      'fullscreen leaves only the video until tapped and restores the window',
      (tester) async {
    final modes = <bool>[];
    final player = _BenchmarkPlayer();
    await _open(tester, player, fullscreen: (enabled) async {
      modes.add(enabled);
    });
    await tester.tap(find.text('Start test'));
    await tester.pump();
    await tester.pump();
    expect(modes, [true]);
    expect(find.byType(Texture), findsOneWidget);
    expect(find.text('Stream Benchmark'), findsNothing);
    expect(find.text('End test'), findsNothing);
    await tester.tapAt(const Offset(400, 700));
    await tester.pump();
    await tester.tap(find.text('End test'));
    await tester.pumpAndSettle();
    expect(modes, [true, false]);
    expect(find.text('Benchmark results'), findsOneWidget);
  });

  test('saved reports separate lead policies and accept older tenths', () {
    const old = {'adaptiveLeadTenths': 11};
    const floor = {'adaptiveLeadHundredths': 50, 'adaptiveLeadPolicy': 'floor'};
    const direct = {
      'adaptiveLeadHundredths': 50,
      'adaptiveLeadPolicy': 'direct'
    };
    expect(BenchmarkReports.differences(old, {'adaptiveLeadHundredths': 110}),
        isEmpty);
    expect(BenchmarkReports.differences(floor, direct),
        ['Adaptive presentation lead']);
    expect(BenchmarkReports.differences(old, {'adaptiveLeadHundredths': 0}),
        ['Adaptive presentation lead']);
  });

  test('comparison separates preview rates from client configuration', () {
    const setup = {'format': '1280 × 720 × 60Hz', 'bitrateMbps': 12};
    const client = {
      ...setup,
      'configuredFps': 60,
      'configuredRateToken': 60,
      'configuredBitrateKbps': 12000,
    };
    expect(BenchmarkReports.differences(setup, setup), isEmpty);
    expect(
        BenchmarkReports.differences(client, {...client, 'configuredFps': 60.0}),
        isEmpty);
    expect(BenchmarkReports.differences(client, {
      ...client,
      'configuredFps': 59.999996,
      'configuredRateToken': 59999,
      'configuredBitrateKbps': 10500,
    }), ['client bitrate', 'client stream FPS', 'stream rate field']);
    expect(BenchmarkReports.differences(client, setup),
        contains('stream rate field'));
    expect(
        BenchmarkReports.differences(client, {...client, 'targetFps': 59.94}),
        ['requested stream FPS']);
  });

  testWidgets('display details separate the hint from Android observations',
      (tester) async {
    const base = {
      'requestedPhoneHz': 90,
      'requestedSurfaceHz': 90,
      'reportedRefreshHz': 120,
      'phoneRateSelection': 'intermediate',
      'surfaceRateHint': 'submitted',
      'displayOrRateChanges': 2,
    };
    final fallback = {
      ...base,
      'requestedSurfaceHz': 0,
      'phoneRateSelection': 'no_preference',
      'phoneRateFallback': true,
      'surfaceRateHint': 'texture',
    };
    Future<void> show(Map<String, Object?> report) async {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
                  child: BenchmarkReportDetails(report: report)))));
    }

    await show(base);
    expect(find.text('120.00 Hz / 90 Hz requested'), findsOneWidget);
    expect(find.text('90.00 Hz · intermediate rate'), findsOneWidget);
    expect(find.text('Submitted to Android'), findsOneWidget);
    expect(find.text('Display or refresh changes since startup'), findsOneWidget);
    await show(fallback);
    expect(find.text('120.00 Hz / 90 Hz requested / fallback'), findsOneWidget);
    expect(find.text('No preference'), findsOneWidget);
    expect(find.textContaining('window hint only'), findsOneWidget);
    expect(BenchmarkReports.differences(base, fallback), [
      'selected display hint',
      'display mode availability',
      'display fallback',
      'video surface hint',
    ]);
  });

  testWidgets('network hint, bitrate choice and launch route stay separate',
      (tester) async {
    const result = {
      'meteredBitrateSelected': true,
      'networkHint': 'Wi-Fi',
      'launchTransport': 'Ethernet',
      'videoIngressStatus': 'mixed',
      'videoIngressChanges': 2,
      'videoSocketReads': 1421,
      'videoIngressReads': 1420,
      'launchHintConflictSeen': true,
      'networkHintChanges': 1,
    };
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: BenchmarkReportDetails(report: result)))));
    expect(find.text('Metered profile'), findsOneWidget);
    expect(find.text('Wi-Fi'), findsOneWidget);
    expect(find.text('Ethernet'), findsOneWidget);
    expect(find.text('Multiple interfaces · 1420 of 1421 reads identified · 2 transitions'),
        findsOneWidget);
    expect(find.text('Network discrepancy'), findsOneWidget);
    expect(find.text('Network hint changes since startup'), findsOneWidget);
    expect(BenchmarkReports.differences(result, {
      ...result,
      'meteredBitrateSelected': false,
    }), ['bitrate profile']);
  });

  testWidgets('Default five minute run shows matching compositor results',
      (tester) async {
    final player = _BenchmarkPlayer();
    await _open(tester, player);
    expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '5 min'))
            .selected,
        isTrue);
    await tester.tap(find.text('Start test'));
    await tester.pump();
    expect(player.duration, 300);
    expect(player.workloadMode, 'dynamic');
    expect(player.requestedUltraLowLatency, isFalse);
    expect(find.byType(Texture), findsOneWidget);
    expect(find.textContaining('Warming up'), findsOneWidget);
    await tester.pump(const Duration(seconds: 155));
    expect(
        tester
            .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator))
            .value,
        .5);
    player.live.value = {'surfaceFps': 59.9, 'decodeP95': 2.4};
    await tester.pump();
    expect(find.text('59.9'), findsOneWidget);
    await tester.pump(const Duration(seconds: 150));
    await tester.pump();
    expect(player.finishes, 1);
    expect(find.text('Benchmark results'), findsOneWidget);
    expect(find.text('Setup · 1280 × 720 × 60Hz · 12 Mbps'), findsOneWidget);
    expect(find.text('Client configuration · 59.940 FPS · 10.500 Mbps'),
        findsOneWidget);
    expect(find.text('Off (control)'), findsOneWidget);
    expect(find.text('24.25 Mbps'), findsOneWidget);

    player.presentationCapture = {
      'firstPacketToPresentP95': 22.75,
      'presentedFps': 59.8,
      'timelineJson': '{"duration":300,"groups":{"Display":['
          '{"label":"Actual presentation intervals","unit":"ms",'
          '"stats":{"p95":16.8},"points":[[0.2,16.7],[0.3,16.8]]}]}}',
    };
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.text('22.75 ms'), findsOneWidget);
    expect(find.text('59.8'), findsOneWidget);
    expect(find.text('Benchmark timeline'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    player.dispose();
  });

  testWidgets('Ending an Adaptive run preserves an interrupted ULL report',
      (tester) async {
    final player = _BenchmarkPlayer()
      ..extraReport = {
        'frameTracePublished': false,
        'frameSummaryStatus': 'recovered',
        'cleanupFailures': ['trace_write'],
      };
    await _open(tester, player);
    await tester.tap(find.text('1 min'));
    await tester.tap(find.text('Adaptive'));
    await tester.tap(find.text('Ultra Low Latency'));
    await tester.pump();
    await tester.tap(find.text('Start test'));
    await tester.pump();
    expect(player.duration, 60);
    expect(player.requestedPacing, BenchmarkPacing.adaptive);
    expect(player.requestedUltraLowLatency, isTrue);
    await tester.tap(find.text('End test'));
    await tester.pump();
    expect(player.finishes, 1);
    expect(find.textContaining('Interrupted'), findsOneWidget);
    expect(find.textContaining('raw trace could not be saved'), findsOneWidget);
    expect(find.textContaining('Incomplete cleanup'), findsOneWidget);
    expect(player.captureRequests, 0);
    expect(tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Export raw traces')).onPressed, isNull);
    expect(find.text('On'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    player.dispose();
  });

  testWidgets('Cyberpunk passes the lead and finishes on the host event',
      (tester) async {
    final player = _BenchmarkPlayer();
    await _open(tester, player);
    await tester.tap(find.text('Custom'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Experimental').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dynamic'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cyberpunk 2077').last);
    await tester.pumpAndSettle();
    expect(find.text('5 min'), findsNothing);
    await tester.tap(find.byTooltip('Benchmark rates'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('90').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('180'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('120').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('35'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Adaptive'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Auto (device-aware)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('0.75 display periods').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start test'));
    await tester.pump();
    expect(player.workloadMode, 'cyberpunk');
    expect(
        player.overrides, {'fps': 90, 'host': 180, 'phone': 120, 'mbps': 35});
    expect(player.requestedLead, 75);
    expect(player.requestedFloor, isFalse);
    expect(find.text('Warming up'), findsNothing);
    await tester.pump(const Duration(seconds: 70));
    expect(player.finishes, 0);
    player.finishGame();
    await tester.pump();
    expect(player.finishes, 1);
    expect(find.textContaining('Completed'), findsOneWidget);
    expect(find.textContaining('Could not confirm Cyberpunk closed'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    player.dispose();
  });

  testWidgets('Custom duration accepts whole minutes up to 60', (tester) async {
    final player = _BenchmarkPlayer();
    await _open(tester, player);
    await tester.tap(find.text('Other'));
    await tester.pump();
    final input = find.byType(TextField);
    for (final invalid in ['0', '61', '']) {
      await tester.enterText(input, invalid);
      await tester.pump();
      expect(
          tester
              .widget<FilledButton>(
                  find.widgetWithText(FilledButton, 'Start test'))
              .onPressed,
          isNull);
    }
    await tester.enterText(input, '60');
    await tester.pump();
    await tester.tap(find.text('Start test'));
    await tester.pump();
    expect(player.duration, 3600);
    await tester.pumpWidget(const SizedBox.shrink());
    player.dispose();
  });
  testWidgets('Scrolling live stats keeps the stream preview mounted',
      (tester) async {
    final player = _BenchmarkPlayer();
    await _open(tester, player);
    await tester.tap(find.text('Start test'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 7));
    await tester.binding.setSurfaceSize(const Size(380, 670));
    await tester.pump();
    player.live.value = {
      'surfaceFps': 59.8,
      'receivedFps': 59.9,
      'decodeP95': 2.4
    };
    await tester.pump();
    final video = find.byType(Texture);
    final before = tester.getTopLeft(video);
    await tester.drag(find.byKey(const ValueKey('benchmark-stats-pane')),
        const Offset(0, -360));
    await tester.pump();
    expect(tester.getTopLeft(video), before);
    expect(player.finishes, 0);
    expect(find.text('End test'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    player.dispose();
  });
}

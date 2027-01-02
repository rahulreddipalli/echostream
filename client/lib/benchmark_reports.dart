import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'benchmark_dashboard.dart';
import 'benchmark_timeline.dart';

class BenchmarkReports {
  static Future<Directory> _directory() async {
    final root = await getApplicationSupportDirectory();
    return Directory('${root.path}/benchmark-reports').create(recursive: true);
  }

  static Future<List<Map<String, Object?>>> loadSaved() async {
    try {
      final folder = await _directory();
      final files = await folder
          .list()
          .where((file) => RegExp(r'run-\d+\.json$').hasMatch(file.path))
          .toList();
      files.sort((a, b) => b.path.compareTo(a.path));
      return [
        for (final file in files.take(8))
          Map<String, Object?>.from(
              jsonDecode(await File(file.path).readAsString()) as Map),
      ];
    } on Object {
      return [];
    }
  }

  static Future<Map<String, Object?>?> loadBaseline() async {
    try {
      final folder = await _directory();
      final file = File('${folder.path}/baseline.json');
      if (!await file.exists()) return null;
      return Map<String, Object?>.from(
          jsonDecode(await file.readAsString()) as Map);
    } on Object {
      return null;
    }
  }

  static Future<void> save(Map<String, Object?> report,
      {bool baseline = false}) async {
    final folder = await _directory();
    final runId = report['presentationRunId']?.toString();
    final id = runId != null && RegExp(r'^\d{1,19}$').hasMatch(runId)
        ? runId
        : DateTime.now().microsecondsSinceEpoch.toString();
    final name = baseline ? 'baseline' : 'run-$id';
    final output = File('${folder.path}/$name.json.tmp');
    await output.writeAsString(jsonEncode(report), flush: true);
    await output.rename('${folder.path}/$name.json');
    final runs = await folder
        .list()
        .where((f) => RegExp(r'[/\\]run-\d+\.json$').hasMatch(f.path))
        .toList();
    runs.sort((a, b) => b.path.compareTo(a.path));
    for (final old in runs.skip(8)) {
      await old.delete();
    }
  }

  static List<String> differences(
      Map<String, Object?> baseline, Map<String, Object?> current) {
    num? lead(Map<String, Object?> report) =>
        (report['adaptiveLeadHundredths'] as num?) ??
        ((report['adaptiveLeadTenths'] as num?) == null
            ? null
            : (report['adaptiveLeadTenths'] as num) * 10);
    return [
      if ((baseline['fullscreen'] ?? false) != (current['fullscreen'] ?? false))
        'fullscreen',
      if (lead(baseline) != lead(current) ||
          (baseline['adaptiveLeadPolicy'] ?? 'floor') !=
              (current['adaptiveLeadPolicy'] ?? 'floor'))
        'Adaptive presentation lead',
      for (final (key, label) in const [
        ('format', 'resolution or refresh request'),
        ('codec', 'codec'),
        ('targetFps', 'requested stream FPS'),
        ('bitrateMbps', 'requested bitrate'),
        ('configuredBitrateKbps', 'client bitrate'),
        ('configuredFps', 'client stream FPS'),
        ('configuredRateToken', 'stream rate field'),
        ('codecRequest', 'requested codec'),
        ('hdrRequested', 'requested HDR'),
        ('clientDevice', 'client device'),
        ('decoder', 'decoder'),
        ('settingsMode', 'settings mode'),
        ('profileScope', 'profile scope'),
        ('captureRequest', 'requested capture'),
        ('captureOverride', 'host override'),
        ('requestedWorkload', 'workload'),
        ('workloadVersion', 'workload version'),
        ('requestedDurationSeconds', 'duration'),
        ('hostName', 'host'),
        ('displayId', 'display'),
        ('displayWidthDp', 'display width or fold posture'),
        ('renderer', 'renderer'),
        ('nativeRenderer', 'native renderer'),
        ('capturePolicy', 'host capture'),
        ('requestedHostHz', 'host display request'),
        ('requestedPhoneHz', 'phone display request'),
        ('requestedPhoneHighest', 'highest phone rate preference'),
        ('requestedSurfaceHz', 'selected display hint'),
        ('phoneRateSelection', 'display mode availability'),
        ('phoneRateFallback', 'display fallback'),
        ('surfaceRateHint', 'video surface hint'),
        ('displayOrRateChanges', 'display or refresh changes'),
        ('reportedRefreshHz', 'observed phone refresh'),
        ('transport', 'transport'),
        ('transportSource', 'transport evidence'),
        ('networkHint', 'Android network hint'),
        ('networkHintSource', 'network hint source'),
        ('launchTransport', 'launch transport'),
        ('videoIngressStatus', 'UDP ingress evidence'),
        ('videoIngressTransport', 'video ingress interface'),
        ('networkHintChanges', 'network hint changes'),
        ('launchHintConflictSeen', 'network discrepancy'),
        ('meteredBitrateSelected', 'bitrate profile'),
        ('wifiMHz', 'Wi-Fi frequency'),
        ('ultraLowLatency', 'Ultra Low Latency'),
        ('pacing', 'frame pacing'),
      ])
        if (baseline[key] != current[key]) label,
    ];
  }
}

class BenchmarkComparison extends StatelessWidget {
  const BenchmarkComparison(
      {super.key, required this.baseline, required this.current});
  final Map<String, Object?> baseline;
  final Map<String, Object?> current;

  @override
  Widget build(BuildContext context) {
    final differences = BenchmarkReports.differences(baseline, current);
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .8,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Compare with baseline',
                style: Theme.of(context).textTheme.titleLarge),
            if (differences.isNotEmpty)
              Text('Different or missing settings · ${differences.join(', ')}'),
            const SizedBox(height: 12),
            for (final (key, label, unit) in const [
              ('presentedFps', 'Presented FPS', 'fps'),
              ('presentationIntervalP99', 'P99 frame interval', 'ms'),
              ('preFecPacketLossPct', 'Pre-FEC packet loss', '%'),
              ('decodeP95', 'Decoder P95', 'ms'),
              ('firstPacketToPresentP95', 'Presentation P95', 'ms'),
              ('freezeCount', 'Freezes', ''),
            ])
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(label),
                subtitle: Text(
                    '${benchmarkValue(baseline[key], unit)} · ${benchmarkValue(current[key], unit)}'),
                trailing: baseline[key] is num && current[key] is num
                    ? Text(benchmarkValue(
                        (current[key] as num) - (baseline[key] as num), unit))
                    : null,
              ),
            if (current['timelineJson'] case final String timeline)
              BenchmarkTimeline(
                  json: timeline,
                  baselineJson: baseline['timelineJson'] as String?),
          ],
        ),
      ),
    );
  }
}

import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:echostream/stream_resolution.dart';
import 'package:shared_preferences/shared_preferences.dart';

Rect bounds(String value) {
  final values = value.split(':').map(double.parse).toList();
  return Rect.fromLTRB(values[0], values[1], values[2], values[3]);
}

void main() {
  test('Flutter placement agrees with the native geometry fixtures', () {
    final lines = File('test/fixtures/cutout_fit.csv').readAsLinesSync();
    for (final line in lines.where((value) => !value.startsWith('#'))) {
      final cells = line.split(',');
      final display = Size(double.parse(cells[0]), double.parse(cells[1]));
      final geometry = DisplayGeometry(
        identity: 'fixture', rotation: 1, physical: display, full: display,
        safeInsets: bounds(cells[5]),
        cutouts: cells[6] == '-' ? [] : cells[6].split('/').map(bounds).toList(),
        edgeToEdgeCutoutFit: cells[4] == '0',
      );
      final result = geometry.fit(double.parse(cells[2]), includeCutout: cells[3] == '1');
      final expected = bounds(cells[7]);
      expect(result.left, closeTo(expected.left, .001), reason: line);
      expect(result.top, closeTo(expected.top, .001), reason: line);
      expect(result.right, closeTo(expected.right, .001), reason: line);
      expect(result.bottom, closeTo(expected.bottom, .001), reason: line);
    }
  });

  test('unfolded 4:3 keeps full width, coverage and manual settings', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = StreamResolutionSettings();
    await settings.ready;
    const size = Size(2480, 2248);
    const geometry = DisplayGeometry(
      identity: 'unfolded', rotation: 1, physical: size, full: size,
      safeInsets: Rect.fromLTRB(112, 0, 0, 0),
      cutouts: [Rect.fromLTWH(0, 0, 112, 112)],
    );
    await settings.recordDisplay(size, DisplayPosture.unfolded, geometry: geometry);
    const choice = ResolutionChoice(ratio: StreamRatio.classic);
    final off = settings.fittedVideo(DisplayPosture.unfolded, choice.ratio.aspect)!;
    expect(settings.effectiveChoice(choice), (2480, 1860));
    expect((100 * off.width * off.height / size.width / size.height).round(), 83);
    await settings.setUseCameraCutout(true);
    expect(settings.fittedVideo(DisplayPosture.unfolded, choice.ratio.aspect), off);
    expect(settings.effectiveChoice(choice), (2480, 1860));
    expect(settings.effectiveChoice(choice.withNative(false).withManual((1600, 1200))), (1600, 1200));
    settings.dispose();
  });
}

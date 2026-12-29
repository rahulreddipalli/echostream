import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:echostream/main.dart' show echoTheme;
import 'package:flutter_test/flutter_test.dart';
import 'package:echostream/stream_resolution.dart';
import 'package:echostream/settings_components.dart';
import 'package:echostream/refresh_rate_control.dart';
import 'package:echostream/stream_resolution_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('unconfigured profiles default to the third 16:9 notch and use the cutout',
      () async {
    final settings = StreamResolutionSettings();
    addTearDown(settings.dispose);
    await settings.ready;
    for (final game in [null, 'game']) {
      final choice = settings.choice(game, null);
      expect(choice.ratio, StreamRatio.wide);
      expect(choice.ratio.position(choice.manual), 2);
      expect(settings.effectiveChoice(choice), (1920, 1080));
    }
    expect(settings.useCameraCutout, isTrue);
    expect(settings.cameraCutoutFor(DisplayPosture.folded), isTrue);
    expect(settings.cameraCutoutFor(DisplayPosture.unfolded), isTrue);
  });

  test('native limits, manual alignment, exact presets and quality tiers', () {
    expect(
        StreamRatio.extended
            .aligned(2480, fit: true, display: const Size(2480, 2248)),
        (2480, 1550));
    for (final ratio in StreamRatio.values) {
      expect(ratio.presets, hasLength(7));
      expect(ratio.aligned(100000), ratio.presets.last);
      expect(ratio.position(ratio.aligned(640)), 0);
      for (var index = 0; index < 7; index++) {
        final preset = ratio.presets[index];
        expect(ratio.position(preset), index);
        final choice =
            ResolutionChoice(ratio: ratio, manual: preset, native: false);
        expect(ResolutionChoice.fromJson(choice.toJson()).manual, preset);
      }
    }
    expect(StreamRatio.ultra.presets[3], (3008, 1260));
    expect(StreamRatio.extended.position((2480, 1550)),
        allOf(greaterThan(3), lessThan(4)));
  });

  test('each aspect starts at the third notch and remembers its own size', () {
    var choice = const ResolutionChoice(native: false).withManual((2560, 1440));
    for (final ratio in StreamRatio.values.skip(1)) {
      choice = choice.select(ratio);
      expect(choice.manual, ratio.presets[2]);
      choice = choice.withManual(ratio.presets[4]);
    }
    final reopened = ResolutionChoice.fromJson(choice.toJson());
    expect(reopened.select(StreamRatio.wide).manual, (2560, 1440));
    for (final ratio in StreamRatio.values.skip(1)) {
      expect(reopened.select(ratio).manual, ratio.presets[4]);
    }
  });

  test('folded and unfolded choices and measured dimensions survive restart',
      () async {
    final initial = StreamResolutionSettings();
    await initial.ready;
    await initial.recordDisplay(const Size(1140, 2616), DisplayPosture.folded);
    await initial.enableProfiles();
    expect(initial.sizeFor(DisplayPosture.unfolded), isNull);
    await initial.setChoice(
        null, DisplayPosture.folded, const ResolutionChoice(native: false));
    await initial.recordDisplay(
        const Size(2480, 2248), DisplayPosture.unfolded);
    await initial.setChoice(null, DisplayPosture.unfolded,
        const ResolutionChoice(ratio: StreamRatio.extended));
    initial.dispose();

    final reopened = StreamResolutionSettings();
    await reopened.ready;
    expect(reopened.separate, isTrue);
    expect(reopened.choice(null, DisplayPosture.folded).manual, (1920, 1080));
    expect(reopened.choice(null, DisplayPosture.folded).native, isFalse);
    expect(
        reopened
            .choice(null, DisplayPosture.unfolded)
            .effective(reopened.sizeFor(DisplayPosture.unfolded)),
        (2480, 1550));
    reopened.dispose();
  });

  test('cutout geometry survives restart and updates both measured profiles',
      () async {
    const folded = DisplayGeometry(
      identity: 'cover',
      rotation: 1,
      physical: Size(1080, 2480),
      full: Size(2480, 1080),
      safeInsets: Rect.fromLTRB(96, 0, 0, 0),
      cutouts: [Rect.fromLTWH(0, 470, 96, 140)],
    );
    const unfolded = DisplayGeometry(
      identity: 'inner',
      rotation: 3,
      physical: Size(1550, 2480),
      full: Size(2480, 1550),
      safeInsets: Rect.fromLTRB(0, 0, 128, 0),
      cutouts: [Rect.fromLTWH(2352, 1400, 128, 100)],
    );
    const manual = ResolutionChoice(
        ratio: StreamRatio.extended, native: false, manual: (2016, 1260));
    final initial = StreamResolutionSettings();
    await initial.ready;
    expect(initial.useCameraCutout, isTrue);
    await initial.recordDisplay(folded.full, DisplayPosture.folded,
        geometry: folded);
    expect(initial.sizeFor(DisplayPosture.unfolded), isNull);
    await initial.recordDisplay(unfolded.full, DisplayPosture.unfolded,
        geometry: unfolded);
    await initial.setChoice('game', DisplayPosture.unfolded, manual);
    initial.dispose();

    final settings = StreamResolutionSettings();
    await settings.ready;
    await settings.recordDisplay(folded.full, DisplayPosture.folded,
        geometry: folded);
    expect(settings.sizeFor(DisplayPosture.folded), folded.full);
    expect(settings.sizeFor(DisplayPosture.unfolded), unfolded.full);
    for (final ratio in StreamRatio.values) {
      final choice = ResolutionChoice(ratio: ratio);
      for (final posture in DisplayPosture.values) {
        await settings.setUseCameraCutout(false, posture: posture);
        final safe = settings.effectiveChoice(choice, posture)!;
        await settings.setUseCameraCutout(true, posture: posture);
        final full = settings.effectiveChoice(choice, posture)!;
        expect(full.$1, greaterThanOrEqualTo(safe.$1));
        expect(full.$2, greaterThanOrEqualTo(safe.$2));
      }
    }
    expect(settings.sizeFor(DisplayPosture.folded), folded.full);
    expect(settings.sizeFor(DisplayPosture.unfolded), unfolded.full);
    expect(
        settings
            .choice('game', DisplayPosture.unfolded)
            .effective(settings.sizeFor(DisplayPosture.unfolded)),
        manual.manual);
    settings.dispose();

    final reopened = StreamResolutionSettings();
    await reopened.ready;
    expect(reopened.cameraCutoutFor(DisplayPosture.unfolded), isTrue);
    expect(reopened.sizeFor(DisplayPosture.unfolded), unfolded.full);
    reopened.dispose();
  });

  test('legacy cutout preference seeds both folds and each persists separately',
      () async {
    SharedPreferences.setMockInitialValues({
      'echo.streamResolution': '{"useCameraCutout":true}',
    });
    final settings = StreamResolutionSettings();
    await settings.ready;
    const size = Size(2480, 2248);
    await settings.recordDisplay(size, DisplayPosture.folded);
    expect(settings.useCameraCutout, isTrue);
    expect(settings.cameraCutoutFor(DisplayPosture.unfolded), isTrue);
    await settings.setUseCameraCutout(false, posture: DisplayPosture.unfolded);
    expect(settings.useCameraCutout, isTrue);
    await settings.recordDisplay(size, DisplayPosture.unfolded);
    expect(settings.useCameraCutout, isFalse);
    settings.dispose();

    final reopened = StreamResolutionSettings();
    await reopened.ready;
    expect(reopened.useCameraCutout, isTrue);
    expect(reopened.cameraCutoutFor(DisplayPosture.folded), isTrue);
    expect(reopened.cameraCutoutFor(DisplayPosture.unfolded), isFalse);
    reopened.dispose();
  });

  testWidgets('refresh and resolution use the same visible track endpoints',
      (tester) async {
    for (final width in [320.0, 390.0, 690.0]) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Center(child: SizedBox(
          width: width,
          child: Column(children: [
            ResolutionPresetSlider(
              ratio: StreamRatio.wide, resolution: (1920, 1080),
              enabled: true, onSelected: (_) {},
            ),
            RefreshRateControl(value: '60', enabled: true, onSave: (_) async => true),
          ]),
        ))),
      ));
      for (final (res, hz) in [(0, 0), (6, 3)]) {
        expect(
          tester.getCenter(find.byKey(ValueKey('refresh-rate-dot-$hz'))).dx,
          tester.getCenter(find.byKey(ValueKey('resolution-dot-$res'))).dx,
        );
      }
    }
  });

  testWidgets('track, painted thumb, dots and labels share coordinates',
      (tester) async {
    final boundary = GlobalKey();
    final accent = const Color(0xff9e5aff);
    for (final usable in [350.0, 390.0, 412.0, 800.0]) {
      for (final ratio in StreamRatio.values) {
        for (var stop = 0; stop < 7; stop++) {
          Dimensions? selected;
          await tester.pumpWidget(MaterialApp(
            theme: ThemeData(colorScheme: ColorScheme.dark(primary: accent)),
            home: Scaffold(
                body: Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                  key: boundary,
                  child: SizedBox(
                    width: usable - 40,
                    child: ResolutionPresetSlider(
                        ratio: ratio,
                        resolution: ratio.presets[stop],
                        enabled: true,
                        onSelected: (value) => selected = value),
                  )),
            )),
          ));
          await tester.pumpAndSettle();
          final slider = find.byType(Slider);
          final dot = find.byKey(ValueKey('resolution-dot-$stop'));
          final position = tester.getCenter(dot);
          final first =
              tester.getCenter(find.byKey(const ValueKey('resolution-dot-0')));
          final last =
              tester.getCenter(find.byKey(const ValueKey('resolution-dot-6')));
          expect(position.dx,
              closeTo(first.dx + (last.dx - first.dx) * stop / 6, .01));
          if (stop.isEven) {
            final label = find.byKey(ValueKey('resolution-label-$stop'));
            expect(tester.getCenter(label).dx, closeTo(position.dx, 1));
            expect(tester.getRect(label).left, greaterThanOrEqualTo(0));
            expect(tester.getRect(label).right, lessThanOrEqualTo(usable - 40));
          }
          // Check the painted thumb, a few pixels above the dot and track.
          if (ratio == StreamRatio.extended) {
            final colorSpan = await tester.runAsync(() async {
              final render = boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
              final image = await render.toImage();
              try {
                final bytes = (await image.toByteData(
                    format: ui.ImageByteFormat.rawRgba))!;
                final y = position.dy.round() - 5;
                return [
                  for (var x = 0; x < image.width; x++)
                    if (bytes.getUint32((y * image.width + x) * 4) ==
                        0x9e5affff)
                      x
                ];
              } finally {
                image.dispose();
              }
            });
            expect(colorSpan, isNotEmpty);
            expect((colorSpan!.first + colorSpan.last) / 2 + .5,
                closeTo(position.dx, 1));
          }
          final other = (stop + 1) % 7;
          final target = find.byKey(ValueKey('resolution-dot-$other'));
          await tester.tapAt(
              Offset(tester.getCenter(target).dx, tester.getCenter(slider).dy));
          await tester.pumpAndSettle();
          expect(selected, ratio.presets[other]);
          expect(tester.takeException(), isNull);
        }
      }
    }
  });

  testWidgets('native, manual editing and posture update the preview',
      (tester) async {
    const output = String.fromEnvironment('ECHO_RESOLUTION_CAPTURE');
    const artwork = String.fromEnvironment('ECHO_RESOLUTION_ARTWORK');
    const fonts = String.fromEnvironment('ECHO_RESOLUTION_FONTS');
    final bitmap = artwork.isEmpty
        ? null
        : await tester.runAsync(() async {
            final codec = await ui
                .instantiateImageCodec(await File(artwork).readAsBytes());
            try {
              return (await codec.getNextFrame()).image;
            } finally {
              codec.dispose();
            }
          });
    if (bitmap != null) addTearDown(bitmap.dispose);
    if (fonts.isNotEmpty) {
      await tester.runAsync(() async {
        for (final (family, file) in [
          ('Roboto', 'Roboto-Regular.ttf'),
          ('MaterialIcons', 'MaterialIcons-Regular.otf')
        ]) {
          final bytes = await File('$fonts/$file').readAsBytes();
          await (FontLoader(family)
                ..addFont(Future.value(ByteData.sublistView(bytes))))
              .load();
        }
      });
    }
    final boundary = GlobalKey();
    final settings = StreamResolutionSettings();
    await settings.ready;
    await settings.setChoice(null, null, const ResolutionChoice());
    await settings.recordDisplay(const Size(2616, 1140), DisplayPosture.folded);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 1000);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(RepaintBoundary(
        key: boundary,
        child: Builder(
            builder: (context) => MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: echoTheme(),
                  home: Scaffold(
                      appBar: AppBar(title: const Text('Resolution')),
                      body: ListView(
                          padding: const EdgeInsets.all(20),
                          children: [
                            StreamResolutionView(
                                settings: settings,
                                artwork: bitmap == null
                                    ? const ColoredBox(color: Colors.indigo)
                                    : RawImage(
                                        image: bitmap, fit: BoxFit.cover)),
                          ])),
                ))));
    Future<void> capture(String name) async {
      if (output.isEmpty) return;
      await tester.runAsync(
          () async => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump();
      await tester.runAsync(() async {
        final render = boundary.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
        final image = await render.toImage();
        try {
          final data =
              (await image.toByteData(format: ui.ImageByteFormat.png))!;
          await File('$output/$name.png')
              .writeAsBytes(data.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
    }

    final native = find.widgetWithText(SettingsSwitch, 'Native resolution');
    final width = find.byKey(const ValueKey('stream-resolution-Width'));
    final height = find.byKey(const ValueKey('stream-resolution-Height'));
    final preview = find.byKey(const ValueKey('resolution-preview-image'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(width).enabled, isFalse);
    expect(tester.getSize(preview).aspectRatio, closeTo(16 / 9, .01));
    final originalPreview = tester.getSize(preview);
    final savedWidth = tester.widget<TextField>(width).controller!.text;
    final savedHeight = tester.widget<TextField>(height).controller!.text;
    await tester.tap(find.text('Portrait'));
    await tester.pumpAndSettle();
    expect(tester.getSize(preview).width, lessThan(originalPreview.width));
    expect(tester.widget<TextField>(width).controller!.text, savedWidth);
    expect(tester.widget<TextField>(height).controller!.text, savedHeight);
    expect(tester.getSize(preview).aspectRatio, closeTo(16 / 9, .01));
    await tester.tap(find.text('Landscape'));
    await tester.pumpAndSettle();
    expect(tester.getSize(preview), originalPreview);
    expect(tester.getSize(width).width, tester.getSize(height).width);
    final segments = find.byType(SegmentedButton<StreamRatio>);
    expect(segments, findsOneWidget);
    expect(tester.getSize(segments).height, greaterThanOrEqualTo(48));
    final centres = [for (final ratio in StreamRatio.values)
        tester.getCenter(find.byKey(ValueKey(ratio.label)))];
    expect(centres.map((point) => point.dy).toSet(), hasLength(1));
    for (var i = 2; i < centres.length; i++) {
      expect(centres[i].dx - centres[i - 1].dx, closeTo(centres[1].dx - centres[0].dx, 1));
    }
    await tester.tap(find.text('Configure foldable display resolutions'));
    await tester.pumpAndSettle();
    await capture('folded-native');
    await tester.tap(find.text('Unfolded'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Physically unfold'), findsOneWidget);
    await settings.recordDisplay(
        const Size(2480, 2248), DisplayPosture.unfolded);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('16:10')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(width).controller!.text, '2480');
    expect(tester.widget<TextField>(height).controller!.text, '1550');
    expect(tester.getSize(preview).aspectRatio, closeTo(1.6, .01));
    if (output.isNotEmpty) {
      tester.view.physicalSize = const Size(760, 900);
      await tester.pumpAndSettle();
    }
    await capture('unfolded-native');
    final geometry = tester.getSize(preview);
    await tester.ensureVisible(native);
    await tester.tap(native);
    await tester.pumpAndSettle();
    await tester.enterText(width, '2480');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(height).controller!.text, '1550');
    await tester.enterText(height, '1000');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(width).controller!.text, '1600');
    expect(tester.getSize(preview), geometry);
    await tester.ensureVisible(preview);
    await tester.pumpAndSettle();
    await capture('unfolded-manual');
    await tester.ensureVisible(native);
    await tester.tap(native);
    await tester.pumpAndSettle();
    await tester.tap(native);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(width).controller!.text, '1600');
    await settings.recordDisplay(const Size(2616, 1140), DisplayPosture.folded);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(width).enabled, isFalse);
    await tester.pumpWidget(const SizedBox());
    settings.dispose();
  });
}

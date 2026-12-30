import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:echostream/controller_navigation.dart';
import 'package:echostream/preview_controls.dart';
import 'package:echostream/stream_resolution.dart';
import 'package:echostream/touch_controller_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('The PS profile fits a centered DS4 touchpad and distinguishes swipes from clicks',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 500);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final events = <Map<String, Object>>[];
    await tester.pumpWidget(MaterialApp(home: PreviewControls(
      aspectRatio: 16 / 9,
      onMinimise: () {},
      dualShock4: true,
      sendInput: (type, [values = const {}]) {
        if (type == 'ds4Touch') events.add(values);
      },
    )));
    await tester.tapAt(const Offset(450, 250));
    await tester.pumpAndSettle();
    for (final label in ['Touchpad', 'Touchscreen', 'Touch mouse disabled']) {
      await tester.tap(find.byTooltip(label));
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('Swipe inside the outline'), findsOneWidget);
    final pad = find.byKey(const ValueKey('player-ds4-touchpad'));
    final rect = tester.getRect(pad);
    expect((rect.center - const Offset(450, 250)).distance, lessThan(.001));
    expect(rect.width, 900);
    expect(rect.width / rect.height, closeTo(1920 / 943, .0001));
    await tester.tapAt(const Offset(450, 5));
    expect(events, isEmpty);
    await tester.tapAt(rect.center);
    expect(events.map((event) => event['phase']), ['down', 'up']);
    expect(events.first, containsPair('x', .5));
    expect(events.first['y'] as double, closeTo(.5, .0001));
    expect(events.last, containsPair('click', true));
    events.clear();
    await tester.dragFrom(rect.center, const Offset(120, 24));
    expect(events.map((event) => event['phase']), containsAllInOrder(['down', 'move', 'up']));
    expect(events.last.containsKey('click'), isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('With a physical pad, the overlay slot toggles controller mouse and shows its bindings',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 450);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final toggles = <bool>[];
    var closes = 0;
    var overlay = true;
    var mouseExitRevision = 0;
    late VoidCallback exitToOverlay;
    await tester.pumpWidget(MaterialApp(home: StatefulBuilder(builder: (context, update) {
      exitToOverlay = () => update(() {
        mouseExitRevision++;
        overlay = true;
      });
      return PreviewControls(
        aspectRatio: 16 / 9,
        physicalController: true,
        controllerOpen: overlay,
        controllerMouseExitRevision: mouseExitRevision,
        onMinimise: () {},
        onCloseControllerOverlay: () => update(() { overlay = false; closes++; }),
        sendInput: (type, [values = const {}]) {
          if (type == 'controllerMouse') toggles.add(values['enabled'] as bool);
        },
      );
    })));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Virtual gamepad'), findsNothing);
    await tester.tap(find.byTooltip('Controller mouse'));
    await tester.pumpAndSettle();
    expect(toggles, [true]);
    expect(closes, 1);
    expect(find.text('Move pointer'), findsOneWidget);
    expect(find.text('Forward'), findsOneWidget);
    expect(find.text('Return to overlay'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Return to overlay')).dy,
        greaterThan(tester.getTopLeft(find.text('Forward')).dy));
    final hintLayout = find.byKey(const ValueKey('player-hint-layout'));
    await tester.pump(const Duration(seconds: 11));
    expect(hintLayout, isNot(paintsNothing));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 200));
    expect(hintLayout, paintsNothing);
    exitToOverlay();
    await tester.pumpAndSettle();
    expect(find.byTooltip('Controller mouse'), findsOneWidget);
    expect(find.byTooltip('Turn off controller mouse'), findsNothing);
    expect(toggles, [true]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Controller mouse uses PS profile glyphs and keeps hints in free letterboxing',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(960, 900);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(home: PreviewControls(
      aspectRatio: 2,
      dualShock4: true,
      physicalController: true,
      onMinimise: () {},
      sendInput: (_, [values = const {}]) {},
    )));
    await tester.tapAt(const Offset(480, 450));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Controller mouse'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 20));
    await tester.pumpAndSettle();
    expect(find.text('Left-click'), findsOneWidget);
    expect(find.byKey(const ValueKey('player-hint-layout')), isNot(paintsNothing));
    final glyphs = tester.widgetList<ControllerPromptGlyph>(find.byType(ControllerPromptGlyph));
    expect(glyphs, isNotEmpty);
    expect(glyphs.every((glyph) => glyph.family == ControllerFamily.playStation), isTrue);
    expect(glyphs.where((glyph) => glyph.assetName.endsWith('ps_cross.svg')), hasLength(2));
    expect(glyphs.where((glyph) => glyph.button == 'lt' || glyph.button == 'rt'), isEmpty);
    expect(find.text('hold'), findsOneWidget);
    final hint = tester.getRect(find.text('Move pointer'));
    expect(hint.top >= 690 || hint.bottom <= 210, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Touch layout editor saves and resets each fold posture independently', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    const viewport = Size(944, 620);
    tester.view.physicalSize = viewport;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final settings = TouchControllerSettings();
    final display = StreamResolutionSettings();
    addTearDown(settings.dispose);
    addTearDown(display.dispose);
    await settings.ready;
    await display.ready;
    await settings.saveLayouts({
      DisplayPosture.unfolded: {
        'a': (center: const Offset(.89, .87), scale: 1.2),
      },
    });
    await display.recordDisplay(const Size(790, 370), DisplayPosture.folded);
    await display.recordDisplay(const Size(800, 620), DisplayPosture.unfolded);

    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => TouchControllerLayoutEditor(settings: settings, display: display),
      )), child: const Text('Open editor')),
    ))));
    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();
    final dpad = find.byKey(const ValueKey('edit-touch-control-dpad'));
    final toolbar = find.byKey(const ValueKey('touch-layout-toolbar'));
    final handle = find.byKey(const ValueKey('touch-layout-toolbar-handle'));
    expect(tester.getCenter(toolbar), const Offset(472, 310));
    expect(tester.getTopLeft(handle).dy, tester.getTopLeft(toolbar).dy);
    expect(tester.getCenter(find.text('Back')).dy, lessThan(tester.getCenter(find.text('Folded')).dy));
    expect(tester.getCenter(find.text('Reset to default')).dy, tester.getCenter(find.text('Save layout')).dy);
    await tester.drag(handle, const Offset(130, -100));
    await tester.pumpAndSettle();
    expect(tester.getCenter(toolbar).dx, greaterThan(472));
    expect(tester.getCenter(toolbar).dy, lessThan(260));
    final initial = tester.getRect(dpad);
    await tester.drag(dpad, const Offset(55, -45), kind: ui.PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(tester.getRect(dpad), initial);
    await tester.drag(dpad, const Offset(55, -45));
    await tester.pumpAndSettle();
    expect(tester.getCenter(dpad).dx, greaterThan(initial.center.dx));
    await tester.drag(find.byKey(const ValueKey('resize-touch-control-dpad')), const Offset(35, 35));
    await tester.pumpAndSettle();
    expect(tester.getSize(dpad).width, greaterThan(initial.width));

    final group = find.byKey(const ValueKey('edit-touch-control-face-buttons'));
    final grid = find.byKey(const ValueKey('touch-layout-grid'));
    final toggleGrid = find.byKey(const ValueKey('touch-layout-grid-mode'));
    final a = find.byKey(const ValueKey('virtual-pad-a'));
    final y = find.byKey(const ValueKey('virtual-pad-y'));
    final groupBefore = tester.getRect(group);
    final aBefore = tester.getRect(a);
    final yBefore = tester.getRect(y);
    expect(aBefore.center.dx, closeTo(viewport.width * .89, .001));
    expect(aBefore.center.dy, closeTo(539.4, .001));
    expect(grid, findsNothing);
    for (final (mode, columns) in [('Small', 118), ('Medium', 60), ('Large', 30)]) {
      await tester.tap(toggleGrid);
      await tester.pumpAndSettle();
      expect(find.text('Grid: $mode'), findsOneWidget);
      final lines = paints;
      final step = viewport.width / columns;
      for (var column = 1; column < columns; column++) {
        final x = column * step;
        lines.line(p1: Offset(x, 0), p2: Offset(x, viewport.height));
      }
      expect(grid, lines);
      expect(tester.getRect(group), groupBefore);
      expect(tester.getRect(dpad).width, greaterThan(initial.width));
    }
    await tester.drag(group, const Offset(-115, -25));
    await tester.pumpAndSettle();
    final moved = tester.getRect(group);
    final gridStep = viewport.width / 30;
    expect(moved.center.dx, lessThan(groupBefore.center.dx));
    expect(moved.center.dx, closeTo((moved.center.dx / gridStep).round() * gridStep, .001));
    expect(moved.center.dy, closeTo((moved.center.dy / gridStep).round() * gridStep, .001));
    expect(((tester.getCenter(a) - moved.center) - (aBefore.center - groupBefore.center)).distance,
        lessThan(.001));
    await tester.drag(find.byKey(const ValueKey('resize-touch-control-face-buttons')), const Offset(40, 30));
    await tester.pumpAndSettle();
    final resized = tester.getRect(group);
    final factor = tester.getSize(a).width / aBefore.width;
    expect(resized.longestSide, closeTo((resized.longestSide / gridStep).round() * gridStep, .001));
    expect(factor, greaterThan(1));
    expect(tester.getSize(y).width / yBefore.width, closeTo(factor, .001));
    expect((tester.getCenter(a) - tester.getCenter(y)).distance,
        closeTo((aBefore.center - yBefore.center).distance * factor, .001));
    await tester.tap(toggleGrid);
    await tester.pumpAndSettle();
    expect(find.text('Grid: None'), findsOneWidget);
    expect(grid, findsNothing);
    expect(tester.getRect(group), resized);

    double surfaceAlpha() => (tester.widget<Container>(
      find.descendant(of: a, matching: find.byType(Container)).first,
    ).decoration! as BoxDecoration).color!.a;
    final originalAlpha = surfaceAlpha();
    final opacity = find.byKey(const ValueKey('touch-layout-opacity'));
    await tester.tapAt(tester.getCenter(opacity));
    await tester.pumpAndSettle();
    expect(surfaceAlpha(), lessThan(originalAlpha));
    expect(settings.opacity, 1);
    await tester.tap(find.text('Folded'));
    await tester.pumpAndSettle();
    await tester.drag(dpad, const Offset(48, -35));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save layout'));
    await tester.pumpAndSettle();

    final restored = TouchControllerSettings();
    addTearDown(restored.dispose);
    await restored.ready;
    expect(restored.opacity, closeTo(.5, .02));
    expect(restored.layoutFor(DisplayPosture.unfolded)['face-buttons']!.scale, closeTo(factor, .001));
    final unfolded = restored.layoutFor(DisplayPosture.unfolded)['dpad']!;
    expect(unfolded.scale, greaterThan(1));
    expect(restored.layoutFor(DisplayPosture.folded)['dpad']!.scale, 1);

    await tester.tap(find.text('Open editor'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reset to default'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save layout'));
    await tester.pumpAndSettle();
    expect(settings.layoutFor(DisplayPosture.unfolded), isEmpty);
    expect(settings.layoutFor(DisplayPosture.folded), isNotEmpty);
  });

  testWidgets('Virtual pad mirrors analog triggers, moves sticks and opens the menu',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(780, 420);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final reports = <Map<String, Object>>[];
    var hapticCount = 0;
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') hapticCount++;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final settings = TouchControllerSettings();
    addTearDown(settings.dispose);
    await settings.setVibration(false);
    await settings.saveLayouts({}, newOpacity: .5);
    await tester.pumpWidget(MaterialApp(home: PreviewControls(
      aspectRatio: 16 / 9,
      onMinimise: () {},
      touchController: settings,
      sendInput: (type, [values = const {}]) {
        if (type == 'gamepad') reports.add(values);
      },
    )));
    await tester.tapAt(const Offset(390, 210));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Virtual gamepad'));
    await tester.pumpAndSettle();

    Finder control(String name) => find.byKey(ValueKey('virtual-pad-$name'));
    final bumperSurface = tester.widget<Container>(
      find.descendant(of: control('lb'), matching: find.byType(Container)).first,
    );
    expect((bumperSurface.decoration! as BoxDecoration).color!.a,
        closeTo(const Color(0x93181c22).a * .5, .001));
    final aHeld = await tester.startGesture(tester.getCenter(control('a')), pointer: 8);
    final bHeld = await tester.startGesture(tester.getCenter(control('b')), pointer: 9);
    expect(reports.last['buttons'], 0x3000);
    await aHeld.up();
    expect(reports.last['buttons'], 0x2000);
    await bHeld.up();
    final lt = tester.getRect(control('lt'));
    final rt = tester.getRect(control('rt'));
    expect(lt.bottom, lessThan(tester.getTopLeft(control('lb')).dy));
    expect(rt.bottom, lessThan(tester.getTopLeft(control('rb')).dy));
    final left = await tester.startGesture(lt.center, pointer: 1);
    expect(reports.last['lt'], inInclusiveRange(100, 160));
    final right = await tester.startGesture(rt.center, pointer: 2);
    expect(reports.last['rt'], inInclusiveRange(100, 160));
    await left.moveTo(Offset(lt.left + 1, lt.center.dy));
    await right.moveTo(Offset(rt.right - 1, rt.center.dy));
    expect(reports.last['lt'], 255);
    expect(reports.last['rt'], 255);

    final stick = tester.getRect(control('left-stick'));
    final drag = await tester.startGesture(stick.center, pointer: 3);
    await drag.moveBy(Offset(stick.width / 4, 0));
    await tester.pump();
    expect(reports.last['x'], greaterThan(20000));
    final cap = tester.widget<Transform>(control('left-cap'));
    expect(cap.transform.getTranslation().x, greaterThan(0));
    final press = await tester.startGesture(
      tester.getCenter(control('stick_l_press')), pointer: 4,
    );
    expect(reports.last['buttons'], 0x40);
    expect(reports.last['lt'], 255);
    expect(reports.last['rt'], 255);
    await press.up();
    await drag.up();
    await left.up();
    await right.up();
    expect(reports.last, containsPair('lt', 0));
    expect(reports.last, containsPair('rt', 0));

    final dpad = tester.getRect(control('dpad'));
    final up = control('dpad-highlight-up');
    final down = control('dpad-highlight-down');
    final leftHighlight = control('dpad-highlight-left');
    final rightHighlight = control('dpad-highlight-right');
    final dpadPress = await tester.startGesture(
      dpad.center - Offset(0, dpad.height / 4),
    );
    await tester.pump();
    expect(reports.last['buttons'], 1);
    expect(up, findsOneWidget);
    expect(rightHighlight, findsNothing);

    await dpadPress.moveBy(Offset(dpad.width / 4, 0));
    await tester.pump();
    expect(reports.last['buttons'], 9);
    expect(up, findsOneWidget);
    expect(rightHighlight, findsOneWidget);
    expect(down, findsNothing);
    expect(leftHighlight, findsNothing);
    expect(tester.getRect(control('dpad')), dpad);
    await dpadPress.up();
    await tester.pump();
    expect(reports.last['buttons'], 0);
    expect(up, findsNothing);
    expect(rightHighlight, findsNothing);
    expect(hapticCount, 0);
    await settings.setVibration(true);
    await tester.pump();

    await tester.tap(control('home'));
    await tester.pumpAndSettle();
    expect(control('left-stick'), findsNothing);
    expect(find.byTooltip('Virtual gamepad').hitTestable(), findsOneWidget);
    expect(reports.last, isEmpty);
    expect(hapticCount, 1);
    await tester.pumpWidget(const SizedBox());
  });

  for (final physical in [false, true]) {
    for (final vertical in [false, true]) {
      testWidgets('72dp pill physical=$physical vertical=$vertical',
          (tester) async {
        SharedPreferences.setMockInitialValues({});
        const fonts = String.fromEnvironment('ECHO_PILL_FONT');
        const output = String.fromEnvironment('ECHO_PILL_OUTPUT');
        if (fonts.isNotEmpty) {
          await tester.runAsync(() async {
            final data = File(fonts).readAsBytesSync();
            await (FontLoader('MaterialIcons')
                  ..addFont(Future.value(ByteData.sublistView(data))))
                .load();
          });
        }
        final viewport = vertical ? const Size(660, 400) : const Size(420, 540);
        final aspect = vertical ? 1.0 : 2.5;
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = viewport;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final capture = GlobalKey();
        await tester.pumpWidget(MaterialApp(
            home: RepaintBoundary(
          key: capture,
          child: ColoredBox(
              color: Colors.black,
              child: Stack(fit: StackFit.expand, children: [
                Center(
                    child: AspectRatio(
                        aspectRatio: aspect,
                        child: const ColoredBox(color: Color(0xff344961)))),
                PreviewControls(
                    aspectRatio: aspect,
                    physicalController: physical,
                    onMinimise: () {}),
              ])),
        )));
        await tester.tapAt(viewport.center(Offset.zero));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
        final pill = find.byKey(const ValueKey('gameplay-pill'));
        const length = 288.0;
        expect(tester.getSize(pill),
            vertical ? Size(72, length) : Size(length, 72));
        final buttons =
            find.descendant(of: pill, matching: find.byType(IconButton));
        expect(buttons, findsNWidgets(4));
        expect(find.byTooltip(physical ? 'Controller mouse' : 'Virtual gamepad'),
            findsOneWidget);
        expect(find.text(' for player controls'),
            physical ? findsOneWidget : findsNothing);
        for (final button in buttons.evaluate()) {
          final widget = button.widget as IconButton;
          expect(
              tester.getSize(find.byWidget(widget.icon)), const Size(36, 36));
          expect((button.findRenderObject() as RenderBox).size,
              const Size(72, 72));
        }
        expect(
            tester
                .widget<AnimatedOpacity>(find.ancestor(
                    of: pill, matching: find.byType(AnimatedOpacity)))
                .opacity,
            .5);
        final rect = tester.getRect(pill);
        if (vertical) {
          expect(rect.left, greaterThanOrEqualTo(534));
          expect(rect.right, lessThanOrEqualTo(656));
        } else {
          expect(rect.top, greaterThanOrEqualTo(358));
          expect(rect.bottom, lessThanOrEqualTo(536));
        }
        if (output.isNotEmpty)
          await tester.runAsync(() async {
            final image = await (capture.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage();
            final png =
                (await image.toByteData(format: ui.ImageByteFormat.png))!;
            await File(
                    '$output/pill-${physical ? 'controller' : 'touch'}-${vertical ? 'vertical' : 'horizontal'}.png')
                .writeAsBytes(png.buffer.asUint8List());
            image.dispose();
          });
        await tester.tap(find.byTooltip('Touchpad'));
        await tester.pump();
        await tester.tap(find.byTooltip('Touchscreen'));
        await tester.pump();
        expect(find.byTooltip('Touch mouse disabled'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}

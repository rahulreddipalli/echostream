import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:echostream/controller_navigation.dart';
import 'package:echostream/echo_material.dart';
import 'package:echostream/host_panel.dart';
import 'package:echostream/main.dart';
import 'package:echostream/models.dart';

OriginHost pc(String id, String name,
        {bool saved = true, String state = 'online'}) =>
    OriginHost(
      uuid: id,
      name: name,
      address: '',
      state: state,
      saved: saved,
      paired: saved,
      canWake: false,
    );

final saved = [
  pc('game', 'Gaming PC'),
  pc('desk', 'Desktop', state: 'offline'),
  pc('book', 'Galaxy Book', state: 'offline'),
];
final nearby = [
  pc('near-1', 'Living Room', saved: false),
  pc('near-2', 'Studio PC', saved: false)
];
const captureDir = String.fromEnvironment('HOST_CAPTURE_DIR');
const captureFont = String.fromEnvironment('HOST_CAPTURE_FONT');
const captureIcons = String.fromEnvironment('HOST_CAPTURE_ICONS');
const captureCover = String.fromEnvironment('HOST_CAPTURE_COVER');
ui.Image? capturePortrait;

Future<void> controller(WidgetTester tester, String button,
    {String family = 'xbox'}) async {
  for (final down in [true, false]) {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'echostream/controller',
      const StandardMethodCodec().encodeMethodCall(MethodCall('button', {
        'button': button,
        'source': 'test-controller',
        'down': down,
        'family': family,
      })),
      (_) {},
    );
    await tester.pump();
  }
}

class _Fixture extends StatefulWidget {
  const _Fixture(
      {super.key, required this.snapshot, this.dark = true, this.scale = 1});
  final OriginSnapshot snapshot;
  final bool dark;
  final double scale;
  @override
  State<_Fixture> createState() => _FixtureState();
}

class _FixtureState extends State<_Fixture> {
  final navigator = GlobalKey<NavigatorState>();
  final host = GlobalKey<HostPanelState>();
  final focus = FocusNode();
  var devices = <OriginHost>[];
  bool expanded = false, online = false, pending = false, amber = false;
  bool running = false, closing = false, resumed = false, opened = false;
  int manual = 0;
  OriginHost? selection;
  bool manageKeptAfterModal = false;

  void configure(void Function() change) => setState(change);

  @override
  void initState() {
    super.initState();
    devices = widget.snapshot.hosts;
  }

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        theme: echoTheme(light: !widget.dark),
        debugShowCheckedModeBanner: false,
        navigatorKey: navigator,
        builder: (context, child) => ControllerNavigation(
            navigator: navigator,
            child: MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(widget.scale)),
                child: child!)),
        home: Scaffold(
            body: LayoutBuilder(
                builder: (context, bounds) => Actions(
                      actions: {
                        ControllerCommandIntent:
                            CallbackAction<ControllerCommandIntent>(
                                onInvoke: (intent) {
                          if (intent.command == ControllerCommand.hostPanel) host.currentState!.shortcut();
                          if (intent.command == ControllerCommand.search) host.currentState!.forgetShortcut();
                          return null;
                        }),
                      },
                      child: HostPanel(
                        key: host,
                        surfaceKey: const ValueKey('surface'),
                        collapsedFocus: focus,
                        expanded: expanded,
                        viewport: Offset.zero & bounds.biggest,
                        cardHeight: widget.scale > 1.5 ? 94 : 72,
                        snapshot: OriginSnapshot(
                            hosts: devices,
                            ready: true,
                            scanning: widget.snapshot.scanning,
                            error: widget.snapshot.error),
                        hostName: running ? selection?.name : null,
                        title: running
                            ? 'The long title of a running game'
                            : selection?.name,
                        subtitle: pending
                            ? amber
                                ? 'Waking PC…'
                                : 'Connecting…'
                            : running
                                ? 'Gaming PC'
                                : online
                                    ? 'Online'
                                    : 'Offline · Synced 2h ago',
                        portrait: running
                            ? capturePortrait == null
                                ? const ColoredBox(color: Colors.indigo)
                                : RawImage(
                                    image: capturePortrait, fit: BoxFit.cover)
                            : null,
                        online: online,
                        pending: pending,
                        amber: amber,
                        closing: closing,
                        primary: pending
                            ? HostPanelAction('Cancel', Icons.close,
                                () => setState(() => pending = false))
                            : running
                                ? HostPanelAction('Resume', Icons.play_arrow,
                                    () => resumed = true,
                                    neutralWhenExpanded: true)
                                : selection == null || online
                                    ? null
                                    : HostPanelAction(
                                        'Wake',
                                        Icons.power_settings_new,
                                        () => setState(() {
                                              pending = true;
                                              amber = true;
                                            })),
                        secondary: !expanded || selection == null && !running
                            ? null
                            : running
                                ? HostPanelAction('Close game', Icons.stop,
                                    () => setState(() => closing = true),
                                    destructive: true)
                                : HostPanelAction('Disconnect', Icons.link_off,
                                    () => setState(() => selection = null)),
                        onToggle: () => setState(() => expanded = !expanded),
                        onDetails: running ? () => opened = true : null,
                        onAdd: () => manual++,
                        onSelect: (pc) => setState(() => selection = pc),
                        onForget: (pc) async {
                          final confirmed = await showDialog<bool>(
                              context: context,
                              builder: (dialog) => AlertDialog(
                                    title: Text('Forget ${pc.name}?'),
                                    actions: [
                                      TextButton(
                                          autofocus: true,
                                          onPressed: () =>
                                              Navigator.pop(dialog, false),
                                          child: const Text('Cancel')),
                                      TextButton(
                                          onPressed: () =>
                                              Navigator.pop(dialog, true),
                                          child: const Text('Forget PC')),
                                    ],
                                  ));
                          if (confirmed == true && mounted)
                            setState(() => devices = devices
                                .where((item) => item.uuid != pc.uuid)
                                .toList());
                        },
                        onOrder: (ids) => setState(() => devices = [
                              for (final id in ids)
                                devices.firstWhere((pc) => pc.uuid == id),
                              ...devices.where((pc) => !pc.saved),
                            ]),
                      ),
                    ))),
      );
}

void main() {
  test('Discovery counts keep paired identity and manual ordering', () {
    expect(const OriginSnapshot(scanning: true).discoveryMessage,
        ('Find a PC', 'Searching your network…'));
    expect(OriginSnapshot(hosts: saved).discoveryMessage,
        ('Select a PC', '3 saved PCs · 1 online'));
    expect(OriginSnapshot(hosts: [saved.first.lastKnown]).discoveryMessage.$2,
        '1 saved PC · Checking…');
    expect(OriginSnapshot(hosts: [saved[1]]).discoveryMessage.$2,
        '1 saved PC · All offline');
    expect(OriginSnapshot(hosts: [saved.first]).discoveryMessage.$2,
        '1 saved PC · Online');
    expect(OriginSnapshot(hosts: nearby).discoveryMessage,
        ('Pair a PC', '2 nearby PCs found'));
    final duplicate = pc('game', 'Gaming PC at a new address', saved: false);
    final both = OriginSnapshot(
        hosts: [saved[2], saved[0], saved[1], duplicate, ...nearby]);
    expect(both.discoveryMessage, ('Select a PC', '3 saved · 2 nearby'));
    expect(both.saved.map((item) => item.uuid), ['book', 'game', 'desk']);
    expect(both.discovered.map((item) => item.uuid), ['near-1', 'near-2']);
  });

  test('Offline sync wording reflects successful sync time', () {
    final now = DateTime(2026, 12, 28, 14);
    expect(lastLibrarySync(null, now), 'Library not synced yet');
    expect(lastLibrarySync(now, now), 'Last synced just now');
    expect(lastLibrarySync(now.subtract(const Duration(minutes: 1)), now),
        'Last synced 1 min ago');
    expect(
        lastLibrarySync(now.subtract(const Duration(hours: 3)), now,
            compact: true),
        'Synced 3h ago');
    expect(lastLibrarySync(DateTime(2026, 12, 27, 14), now),
        'Last synced yesterday');
    expect(
        lastLibrarySync(DateTime(2026, 12, 24), now), 'Last synced 4 days ago');
    expect(lastLibrarySync(DateTime(2025, 12, 12), now),
        'Last synced 12 Dec 2025');
  });

  for (final viewport in [const Size(460, 950), const Size(760, 560)]) {
    testWidgets('Select a PC keeps both edges while expanding at $viewport',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = viewport;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester
          .pumpWidget(_Fixture(snapshot: OriginSnapshot(hosts: [saved.first])));
      final surface = find.byKey(const ValueKey('surface'));
      final collapsed = tester.getRect(surface);
      await tester.tap(find.text('Select a PC'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final moving = tester.getRect(surface);
      await tester.pumpAndSettle();
      final expanded = tester.getRect(surface);
      for (final bounds in [moving, expanded]) {
        expect(bounds.left, collapsed.left);
        expect(bounds.right, collapsed.right);
        expect(bounds.bottom, collapsed.bottom);
      }
      expect(expanded.height, greaterThan(collapsed.height));
    });
  }

  testWidgets('Expanded Resume uses green text without a filled background',
      (tester) async {
    final key = GlobalKey<_FixtureState>();
    await tester
        .pumpWidget(_Fixture(key: key, snapshot: const OriginSnapshot()));
    final state = key.currentState!;
    state.configure(() {
      state.running = true;
      state.online = true;
      state.selection = saved.first;
    });
    await tester.pumpAndSettle();
    final resume = find.text('Resume');
    final palette = EchoColors.of(tester.element(resume));
    expect(tester.widget<Text>(resume).style?.color, palette.green);
    await tester.tap(find.text('The long title of a running game'));
    await tester.pumpAndSettle();

    void expectNeutralResume() {
      expect(tester.widget<Text>(resume).style?.color, palette.green);
      final action = find.byKey(const ValueKey('host-moving-primary'));
      final background = tester.widget<DecoratedBox>(find
          .descendant(of: action, matching: find.byType(DecoratedBox))
          .first);
      expect(
          (background.decoration as BoxDecoration).color, Colors.transparent);
      final touchTarget = tester.widget<InkWell>(
          find.ancestor(of: resume, matching: find.byType(InkWell)).first);
      expect(touchTarget.focusColor, Colors.transparent);
      expect(touchTarget.hoverColor, Colors.transparent);
    }

    expectNeutralResume();
    await tester.tap(resume);
    expect(state.resumed, isTrue);
    await controller(tester, 'x');
    expect(key.currentState!.expanded, isFalse);
  });

  for (final (name, devices, headings) in [
    ('empty', <OriginHost>[], <String>[]),
    ('saved', saved, ['Your PCs']),
    ('nearby', nearby, ['Nearby PCs']),
    ('both', [...saved, ...nearby], ['Your PCs', 'Nearby PCs']),
  ]) {
    testWidgets('Shows $name discovery in a compact floating panel',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final key = GlobalKey<_FixtureState>();
      await tester.pumpWidget(_Fixture(
          key: key, snapshot: OriginSnapshot(hosts: devices, scanning: true)));
      await tester.pump();
      expect(tester.getSize(find.byKey(const ValueKey('surface'))).height, 72);
      key.currentState!.configure(() => key.currentState!.expanded = true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 390));
      expect(find.text('Your PCs'),
          headings.contains('Your PCs') ? findsOneWidget : findsNothing);
      expect(find.text('Nearby PCs'),
          headings.contains('Nearby PCs') ? findsOneWidget : findsNothing);
      expect(find.text('Finding PCs'),
          devices.isEmpty ? findsOneWidget : findsNothing);
      expect(tester.getSize(find.byKey(const ValueKey('surface'))).height,
          lessThan(844 * .7));
      await tester.tap(find.text('Add manually'));
      expect(key.currentState!.manual, 1);
      if (headings.contains('Your PCs')) {
        await tester.tap(find.text('Desktop'));
        await tester.pump();
        expect(key.currentState!.selection?.uuid, 'desk');
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
      'Controller reorder cancels or commits and Forget confirms safely',
      (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final key = GlobalKey<_FixtureState>();
    await tester.pumpWidget(_Fixture(
        key: key, snapshot: OriginSnapshot(hosts: [...saved, ...nearby])));
    key.currentState!.focus.requestFocus();
    await tester.pump();
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'echostream/controller',
      const StandardMethodCodec()
          .encodeMethodCall(const MethodCall('physicalController', 'nintendo')),
      (_) {},
    );
    await controller(tester, 'x', family: 'nintendo');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Host game');
    await controller(tester, 'up', family: 'nintendo');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Host manage');
    await controller(tester, 'b', family: 'nintendo');
    expect(find.text('Move'), findsOneWidget);
    expect(find.text('Forget'), findsOneWidget);
    final forgetHint = find.byWidgetPredicate(
        (widget) => widget is ControllerHint && widget.letter == 'Y');
    final forgetGlyph = find.descendant(
        of: forgetHint, matching: find.byType(ControllerPromptGlyph));
    expect(tester.widget<ControllerPromptGlyph>(forgetGlyph).assetName,
        'assets/controller_prompts/switch_x.svg');
    String promptAsset(String button) => tester.widget<ControllerPromptGlyph>(
        find.descendant(
          of: find.byWidgetPredicate(
              (widget) => widget is ControllerHint && widget.letter == button),
          matching: find.byType(ControllerPromptGlyph),
        )).assetName;
    expect(promptAsset('A'), 'assets/controller_prompts/switch_a.svg');
    expect(promptAsset('B'), 'assets/controller_prompts/switch_b.svg');
    await controller(tester, 'b', family: 'nintendo');
    await controller(tester, 'right', family: 'nintendo');
    await controller(tester, 'y', family: 'nintendo');
    expect(find.text('Forget Gaming PC?'), findsNothing);
    await controller(tester, 'a', family: 'nintendo');
    expect(key.currentState!.devices.take(3).map((pc) => pc.uuid),
        ['game', 'desk', 'book']);
    await controller(tester, 'b', family: 'nintendo');
    await controller(tester, 'right', family: 'nintendo');
    await controller(tester, 'b', family: 'nintendo');
    expect(key.currentState!.devices.take(3).map((pc) => pc.uuid),
        ['desk', 'game', 'book']);
    await controller(tester, 'y', family: 'playStation');
    await tester.pumpAndSettle();
    expect(find.text('Forget Gaming PC?'), findsOneWidget);
    await controller(tester, 'a', family: 'playStation');
    await tester.pumpAndSettle();
    expect(
        key.currentState!.devices.any((item) => item.uuid == 'game'), isTrue);
    await controller(tester, 'y', family: 'playStation');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forget PC'));
    await tester.pumpAndSettle();
    expect(
        key.currentState!.devices.any((item) => item.uuid == 'game'), isFalse);
    expect(find.text('Nearby PCs'), findsOneWidget);
  });

  testWidgets('Vertical discovery navigation restores the preferred column',
      (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final key = GlobalKey<_FixtureState>();
    await tester.pumpWidget(_Fixture(
        key: key, snapshot: OriginSnapshot(hosts: [...saved, ...nearby])));
    key.currentState!.focus.requestFocus();
    await tester.pump();
    await controller(tester, 'x');
    await controller(tester, 'right');
    await controller(tester, 'right');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Host book');
    await controller(tester, 'down');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Host near-2');
    await controller(tester, 'up');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Host book');
    await controller(tester, 'down');
    await controller(tester, 'down');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Host add');
    await controller(tester, 'up');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Host near-2');
  });

  testWidgets('Touch drag reorders a saved PC without selecting it',
      (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final key = GlobalKey<_FixtureState>();
    await tester
        .pumpWidget(_Fixture(key: key, snapshot: OriginSnapshot(hosts: saved)));
    final fixture = key.currentState!;
    fixture.configure(() => fixture.expanded = true);
    await tester.pump();
    await tester.tap(find.text('Manage'));
    await tester.pump();
    final start = tester.getCenter(find.text('Gaming PC'));
    final target = tester.getCenter(find.text('Desktop'));
    final drag = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 600));
    await drag.moveTo(target);
    await tester.pump();
    await drag.up();
    await tester.pump();
    expect(fixture.devices.map((pc) => pc.uuid), ['desk', 'game', 'book']);
    expect(fixture.selection, isNull);
    expect(find.text('Drag to reorder · Tap minus to forget'), findsOneWidget);
  });

  testWidgets(
      'Expanded running card defaults to Resume and never offers Disconnect',
      (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final key = GlobalKey<_FixtureState>();
    await tester
        .pumpWidget(_Fixture(key: key, snapshot: const OriginSnapshot()));
    final state = key.currentState!;
    state.configure(() {
      state.running = true;
      state.online = true;
      state.selection = saved.first;
    });
    state.focus.requestFocus();
    await tester.pump();
    await controller(tester, 'x');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Host primary');
    await controller(tester, 'a');
    expect(state.resumed, isTrue);
    await controller(tester, 'up');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Host row');
    await controller(tester, 'a');
    expect(state.opened, isTrue);
    await controller(tester, 'down');
    await controller(tester, 'left');
    await controller(tester, 'a');
    expect(find.text('Closing game…'), findsOneWidget);
    expect(find.text('Disconnect'), findsNothing);
    state.configure(() {
      state.running = false;
      state.closing = false;
    });
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Host secondary');
    expect(find.text('Disconnect'), findsOneWidget);
  });

  testWidgets('Capture Host panels and transitions', skip: captureDir.isEmpty,
      (tester) async {
    await tester.runAsync(() async {
      if (captureCover.isNotEmpty) {
        final codec = await ui
            .instantiateImageCodec(File(captureCover).readAsBytesSync());
        capturePortrait = (await codec.getNextFrame()).image;
        codec.dispose();
      }
      for (final (family, path) in [
        ('Roboto', captureFont),
        ('MaterialIcons', captureIcons)
      ]) {
        if (path.isEmpty) continue;
        final bytes = ByteData.sublistView(File(path).readAsBytesSync());
        await (FontLoader(family)..addFont(Future.value(bytes))).load();
      }
    });
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final boundary = GlobalKey();
    Future<void> capture(String name) async {
      await tester.runAsync(() async {
        final rendered = boundary.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
        final image = await rendered.toImage();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory(captureDir).create(recursive: true);
        await File('$captureDir/host-$name.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    for (final (name, viewport, light, scale, devices) in [
      ('empty', const Size(390, 844), false, 1.0, <OriginHost>[]),
      ('nearby', const Size(330, 720), false, 1.0, nearby),
      ('saved', const Size(390, 844), false, 1.0, saved),
      ('both', const Size(390, 844), false, 1.0, [...saved, ...nearby]),
      (
        'foldable-light',
        const Size(690, 750),
        true,
        1.3,
        [...saved, ...nearby]
      ),
      (
        'landscape-large-text',
        const Size(820, 340),
        true,
        1.8,
        [...saved, ...nearby]
      ),
    ]) {
      tester.view.physicalSize = viewport;
      final key = GlobalKey<_FixtureState>();
      await tester.pumpWidget(RepaintBoundary(
          key: boundary,
          child: _Fixture(
              key: key,
              dark: !light,
              scale: scale,
              snapshot: OriginSnapshot(hosts: devices, scanning: true))));
      await tester.pump();
      if (name == 'both') await capture('discovery-minimised');
      final state = key.currentState!;
      state.configure(() => state.expanded = true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 380));
      await capture(name);
      if (name == 'both') {
        await tester.tap(find.text('Manage'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 320));
        await capture('manage-touch');
        state.focus.requestFocus();
        await controller(tester, 'down', family: 'playStation');
        await tester.pump(const Duration(milliseconds: 200));
        await capture('manage-controller');
      }
    }
    tester.view.physicalSize = const Size(390, 844);
    final key = GlobalKey<_FixtureState>();
    await tester.pumpWidget(RepaintBoundary(
        key: boundary,
        child: _Fixture(key: key, snapshot: const OriginSnapshot())));
    final state = key.currentState!;
    state.configure(() => state.selection = saved.first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 340));
    await capture('offline-minimised');
    state.configure(() => state.expanded = true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 140));
    await capture('wake-morph-140ms');
    await tester.pump(const Duration(milliseconds: 200));
    await capture('offline-expanded');
    state.configure(() {
      state.pending = true;
      state.amber = true;
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 420));
    await capture('waking');
    state.configure(() => state.amber = false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    await capture('waking-to-connecting-90ms');
    await tester.pump(const Duration(milliseconds: 180));
    await capture('connecting');
    state.configure(() {
      state.pending = false;
      state.running = true;
      state.online = true;
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 340));
    await capture('running-expanded');
    state.configure(() => state.closing = true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    await capture('closing');
    state.configure(() {
      state.running = false;
      state.closing = false;
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 340));
    await capture('online-expanded');
    await tester.pumpWidget(const SizedBox());
    capturePortrait?.dispose();
    capturePortrait = null;
  });
}

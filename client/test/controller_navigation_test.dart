import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:echostream/artwork.dart' show GameCover;
import 'package:echostream/controller_navigation.dart';
import 'package:echostream/demo_settings_inventory.dart';
import 'package:echostream/main.dart';
import 'package:echostream/demo_session.dart';
import 'package:echostream/refresh_rate_control.dart';
import 'package:echostream/settings_view.dart';
import 'package:echostream/stream_resolution.dart';
import 'package:echostream/stream_resolution_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'catalog_fixture.dart';

Future<void> _controllerEvent(WidgetTester tester, String button, bool down,
    {String source = 'test-pad'}) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'echostream/controller',
      const StandardMethodCodec().encodeMethodCall(MethodCall('button', {
        'button': button,
        'source': source,
        'down': down,
      })),
      (_) {});
  await tester.pump();
}

Future<void> _button(WidgetTester tester, String button, {bool settle = true}) async {
  await _controllerEvent(tester, button, true);
  await _controllerEvent(tester, button, false);
  if (settle) await tester.pumpAndSettle();
}

Future<void> _overlayShortcut(WidgetTester tester) async {
  await _controllerEvent(tester, 'view', true);
  await _controllerEvent(tester, 'menu', true);
  await tester.pump(const Duration(milliseconds: 350));
  await _controllerEvent(tester, 'menu', false);
  await _controllerEvent(tester, 'view', false);
}

Finder findControllerHint(String binding) => find.byWidgetPredicate(
    (widget) => widget is ControllerHint && widget.letter == binding);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(DemoSettingsInventory.initialize);

  testWidgets('Prompt artwork fits the existing slots in both themes',
      (tester) async {
    for (final light in [false, true]) {
      final theme = echoTheme(light: light);
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: const Scaffold(body: Row(children: [
          ControllerHint('X'),
          ControllerHint('LB'),
        ])),
      ));
      await tester.pumpAndSettle();

      expect(tester.getSize(findControllerHint('X')), const Size(16, 16));
      expect(tester.getSize(findControllerHint('LB')), const Size(24, 16));
      for (final prompt in tester.widgetList<ControllerPromptGlyph>(
          find.byType(ControllerPromptGlyph))) {
        expect(prompt.color, theme.colorScheme.onSurfaceVariant);
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('Controller layout and inversion are independent of hardware',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(440, 900);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'echostream/controller',
      const StandardMethodCodec()
          .encodeMethodCall(const MethodCall('physicalController', 'generic')),
      (_) {},
    );
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final controller = find.text('Controller');
    await tester.ensureVisible(controller);
    await tester.tap(controller);
    await tester.pumpAndSettle();
    expect(find.text('Physical controller'), findsOneWidget);
    expect(find.text('On-screen controller'), findsOneWidget);
    expect(find.text('Adjust analog stick deadzone'), findsOneWidget);
    expect(find.text('Controller profile'), findsOneWidget);

    final profile = find.byType(SegmentedButton<ControllerLayout>);
    final toggle = find.descendant(
      of: find.ancestor(
        of: find.text('Swap face buttons'),
        matching: find.byType(InkWell),
      ),
      matching: find.byType(Switch),
    );
    expect(profile, findsOneWidget);
    expect(find.text('EchoController (Generic) Connected'), findsOneWidget);
    expect(tester.widget<SegmentedButton<ControllerLayout>>(profile).selected,
        {ControllerLayout.auto});
    expect(ControllerNavigation.effectiveLayoutOf(tester.element(profile)),
        ControllerLayout.xbox);
    expect(tester.widget<Switch>(toggle).value, isTrue);
    expect(tester.widget<Switch>(toggle).onChanged, isNull);

    await tester.tap(find.text('Switch'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(toggle).onChanged, isNotNull);
    expect(find.text('EchoController (Generic) Connected'), findsOneWidget);
    await tester.tap(find.text('Swap face buttons'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(toggle).value, isFalse);

    await tester.tap(find.text('PS'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(toggle).onChanged, isNull);
    expect(find.text('EchoController (PS) Connected'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('echo.controllerLayout'), 'playStation');
    expect(prefs.getBool('echo.invertSwitchButtons'), isFalse);

    await tester.tap(find.text('Auto'));
    await tester.pumpAndSettle();
    for (final (family, expected, label) in [
      ('nintendo', ControllerLayout.nintendo, 'Generic'),
      ('playStation', ControllerLayout.playStation, 'PS'),
      ('generic', ControllerLayout.xbox, 'Generic'),
      ('xbox', ControllerLayout.xbox, 'Xbox'),
    ]) {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'echostream/controller',
        const StandardMethodCodec().encodeMethodCall(MethodCall('physicalController', family)),
        (_) {},
      );
      await tester.pumpAndSettle();
      expect(tester.widget<SegmentedButton<ControllerLayout>>(profile).selected,
          {ControllerLayout.auto});
      expect(ControllerNavigation.effectiveLayoutOf(tester.element(profile)), expected);
      expect(tester.widget<Switch>(toggle).onChanged != null,
          expected == ControllerLayout.nintendo);
      expect(find.text('EchoController ($label) Connected'), findsOneWidget);
    }
    expect(prefs.getString('echo.controllerLayout'), 'auto');
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'echostream/controller',
      const StandardMethodCodec().encodeMethodCall(
          const MethodCall('physicalController', false)),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(find.text('No controller connected. Using the on-screen controller.'),
        findsOneWidget);
    expect(tester.widget<SegmentedButton<ControllerLayout>>(profile).selected,
        {ControllerLayout.auto});
    expect(tester.widget<SegmentedButton<ControllerLayout>>(profile)
        .onSelectionChanged, isNull);
    expect(ControllerNavigation.effectiveLayoutOf(tester.element(profile)),
        ControllerLayout.xbox);

    expect(find.byTooltip('Back to settings'), findsOneWidget);
    expect(find.text('Advanced settings'), findsNothing);
    expect(find.text('Emulate gamepad motion sensor support'), findsOneWidget);
    expect(find.text('Change opacity'), findsNothing);
    expect(find.text('Enable vibration'), findsOneWidget);
    expect(find.text('Show Guide Button'), findsNothing);

    final rumble = find.byKey(const ValueKey('rumble-mode-selector'));
    await tester.ensureVisible(rumble);
    expect(find.text('Gamepad rumble enabled'), findsOneWidget);
    for (final (mode, description) in [
      ('Off', 'Rumble disabled'),
      ('Device', 'Using device vibration for rumble'),
      ('Controller', 'Gamepad rumble enabled'),
    ]) {
      await tester.tap(find.descendant(of: rumble, matching: find.text(mode)));
      await tester.pumpAndSettle();
      expect(find.text(description), findsOneWidget);
      expect(tester.widget<SegmentedButton<String>>(rumble).selected,
          {mode.toLowerCase()});
    }
    const streamChannel = MethodChannel('echostream/stream');
    final fullscreen = <bool>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(streamChannel, (call) async {
      if (call.method == 'setPlayerFullscreen') {
        fullscreen.add(call.arguments['fullscreen'] as bool);
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(streamChannel, null));
    final editor = find.text('Controller layout editor');
    await tester.ensureVisible(editor);
    await tester.tap(editor);
    await tester.pumpAndSettle();
    expect(find.text('Reset to default'), findsOneWidget);
    expect(find.text('Save layout'), findsOneWidget);
    expect(find.byKey(const ValueKey('touch-layout-opacity')), findsOneWidget);
    expect(fullscreen, [true]);
    final dpad = find.byKey(const ValueKey('edit-touch-control-dpad'));
    final position = tester.getRect(dpad);
    await _button(tester, 'down');
    await _button(tester, 'a');
    expect(find.text('Grid: Small'), findsOneWidget);
    expect(tester.getRect(dpad), position);
    expect(find.byKey(const ValueKey('resize-touch-control-dpad')), findsNothing);
    await _button(tester, 'b');
    expect(find.text('Enable vibration'), findsOneWidget);
    expect(fullscreen, [true, false]);
  });

  testWidgets('A saved PS profile is locked to Auto until a controller connects',
      (tester) async {
    SharedPreferences.setMockInitialValues({'echo.controllerLayout': 'playStation'});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(440, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final controller = find.text('Controller');
    await tester.ensureVisible(controller);
    await tester.tap(controller);
    await tester.pumpAndSettle();

    final profile = find.byType(SegmentedButton<ControllerLayout>);
    SegmentedButton<ControllerLayout> selector() => tester.widget(profile);
    expect(selector().selected, {ControllerLayout.auto});
    expect(selector().onSelectionChanged, isNull);
    expect(ControllerNavigation.effectiveLayoutOf(tester.element(profile)),
        ControllerLayout.xbox);

    Future<void> setConnection(Object state) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'echostream/controller',
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('physicalController', state),
        ),
        (_) {},
      );
      await tester.pumpAndSettle();
    }

    await setConnection('playStation');
    expect(selector().selected, {ControllerLayout.playStation});
    expect(selector().onSelectionChanged, isNotNull);
    await setConnection(false);
    expect(selector().selected, {ControllerLayout.auto});
    expect(selector().onSelectionChanged, isNull);
  });

  testWidgets('Library shortcuts fit beside Sort only in controller mode',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(520, 900);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();

    final allGames = find.widgetWithText(ChoiceChip, 'All Games');
    final favourites = find.widgetWithText(FilterChip, 'Favourites');
    final sort = find.widgetWithText(ActionChip, 'A–Z');
    final sortChip = sort;
    final host = find.byKey(const ValueKey('origin-bubble'));
    final pc = find.descendant(
        of: host, matching: find.byIcon(Icons.desktop_windows_outlined));
    final touchPcLeft = tester.getTopLeft(pc).dx;
    final touchWidths = [
      for (final chip in [allGames, favourites]) tester.getSize(chip).width
    ];

    expect(sort, findsOneWidget);
    expect(
        tester.getCenter(sort).dy, closeTo(tester.getCenter(allGames).dy, 1));
    expect(find.byType(ControllerHint), findsNothing);

    await _button(tester, 'lb');
    expect(findControllerHint('LB'), findsNothing);
    expect(tester.getSize(allGames).width, touchWidths[0]);
    tester.widget<GameCard>(find.byType(GameCard).first).focusNode!.requestFocus();
    await tester.pumpAndSettle();
    expect(tester.getSize(allGames).width, touchWidths[0]);
    expect(findControllerHint('LB'), findsNothing);
    expect(tester.getSize(favourites).width, greaterThan(touchWidths[1]));
    expect(tester.getCenter(sortChip).dy,
        closeTo(tester.getCenter(allGames).dy, 1));
    expect(findControllerHint('RB'), findsOneWidget);
    expect(tester.getTopRight(favourites).dx,
        lessThan(tester.getTopLeft(sortChip).dx));
    final hostShortcut = find.descendant(
      of: host,
      matching: findControllerHint('X'),
    );
    expect(hostShortcut, findsOneWidget);
    expect(tester.getTopRight(hostShortcut).dx,
        lessThan(tester.getTopLeft(pc).dx));
    expect(tester.getTopLeft(pc).dx, greaterThan(touchPcLeft));

    await _button(tester, 'rb');
    tester.widget<ActionChip>(sortChip).focusNode!.requestFocus();
    await tester.pumpAndSettle();
    expect(tester.widget<FilterChip>(favourites).selected, isTrue);
    expect(findControllerHint('RB'), findsNothing);
    expect(findControllerHint('LB'), findsOneWidget);

    await tester.tap(allGames);
    await tester.pumpAndSettle();
    expect(find.byType(ControllerHint), findsNothing);
    expect(tester.getTopLeft(pc).dx, touchPcLeft);
    expect([
      for (final chip in [allGames, favourites]) tester.getSize(chip).width
    ], touchWidths);
  });

  testWidgets('Face shortcut hints follow hardware while menu bindings stay fixed',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'echo.controllerLayout': 'nintendo',
      'echo.invertSwitchButtons': true,
    });
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(440, 900);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();

    Future<void> connect(String family) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'echostream/controller',
        const StandardMethodCodec()
            .encodeMethodCall(MethodCall('physicalController', family)),
        (_) {},
      );
      await tester.pumpAndSettle();
    }

    void expectGlyph(String binding, String asset) {
      final glyph = find.descendant(
          of: findControllerHint(binding),
          matching: find.byType(ControllerPromptGlyph));
      expect(tester.widget<ControllerPromptGlyph>(glyph).assetName,
          'assets/controller_prompts/$asset.svg');
    }

    await connect('xbox');
    await _button(tester, 'lb');
    expectGlyph('X', 'xbox_x');
    expectGlyph('Y', 'xbox_y');
    expect(ControllerNavigation.layoutOf(tester.element(findControllerHint('X'))),
        ControllerLayout.nintendo);

    await connect('playStation');
    expectGlyph('X', 'ps_square');
    expectGlyph('Y', 'ps_triangle');

    await connect('nintendo');
    expectGlyph('X', 'switch_y');
    expectGlyph('Y', 'switch_x');
    ControllerNavigation.setInvertSwitchButtons(tester.element(findControllerHint('X')), false);
    await tester.pumpAndSettle();
    expectGlyph('X', 'switch_y');
    expectGlyph('Y', 'switch_x');
    await _button(tester, 'y');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Text field navigation');
    // The right face button selects and the bottom face button goes back.
    await _button(tester, 'b');
    expect(tester.testTextInput.isVisible, isTrue);
    await _button(tester, 'a');
    expect(tester.testTextInput.isVisible, isFalse);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Text field navigation');
    await _button(tester, 'a');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'All Games');
    await _button(tester, 'x');
    expect(find.text('Switch PC'), findsOneWidget);
    await _button(tester, 'a');
    expect(find.text('Switch PC'), findsNothing);
  });

  testWidgets('Library hints move into place before fading and hide on focus',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(520, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();

    final favourites = find.widgetWithText(FilterChip, 'Favourites');
    final rb = findControllerHint('RB');
    final host = find.byKey(const ValueKey('origin-bubble'));
    final pc = find.descendant(
        of: host, matching: find.byIcon(Icons.desktop_windows_outlined));
    final x = find.descendant(of: host, matching: findControllerHint('X'));
    final settings = find.widgetWithIcon(IconButton, Icons.settings_outlined);
    final menu = find.descendant(
        of: find.ancestor(of: settings, matching: find.byType(ControllerHintTarget)),
        matching: find.byWidgetPredicate(
            (widget) => widget is ControllerHint && widget.letter == 'Menu'));
    final initialWidth = tester.getSize(favourites).width;
    final initialPc = tester.getTopLeft(pc).dx;

    await _button(tester, 'lb', settle: false);
    await tester.pump(const Duration(milliseconds: 75));
    final midWidth = tester.getSize(favourites).width;
    final midPc = tester.getTopLeft(pc).dx;
    expect(midWidth, greaterThan(initialWidth));
    expect(midPc, greaterThan(initialPc));
    expect(rb, findsNothing);
    expect(x, findsNothing);
    await tester.pump(const Duration(milliseconds: 100));
    final expandedWidth = tester.getSize(favourites).width;
    expect(expandedWidth, greaterThan(midWidth));
    expect(tester.getTopLeft(pc).dx, greaterThan(midPc));
    expect(rb, findsOneWidget);
    expect(x, findsOneWidget);
    expect(tester.widget<Opacity>(
        find.ancestor(of: rb, matching: find.byType(Opacity)).first).opacity,
        inExclusiveRange(0, 1));
    await tester.pump(const Duration(milliseconds: 100));

    tester.widget<FilterChip>(favourites).focusNode!.requestFocus();
    await tester.pump();
    await tester.pump();
    expect(rb, findsNothing);
    expect(tester.getSize(favourites).width, expandedWidth);
    await tester.pump(const Duration(milliseconds: 75));
    expect(tester.getSize(favourites).width, inExclusiveRange(initialWidth, expandedWidth));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getSize(favourites).width, initialWidth);
    expect(menu, findsOneWidget);

    tester.widget<IconButton>(settings).focusNode!.requestFocus();
    await tester.pump();
    await tester.pump();
    expect(menu, findsNothing);
    expect(rb, findsNothing);
    await tester.pump(const Duration(milliseconds: 250));
    expect(rb, findsOneWidget);

    tester.widget<FilterChip>(favourites).focusNode!.requestFocus();
    await tester.pump();
    await tester.pump();
    expect(menu, findsNothing);
    await tester.pump(const Duration(milliseconds: 45));
    expect(tester.widget<Opacity>(
        find.ancestor(of: menu, matching: find.byType(Opacity)).first).opacity,
        closeTo(.5, .01));
  });

  testWidgets('Wide library Refresh is a chip beside Sort with no View shortcut',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(520, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();

    final refresh = find.byWidgetPredicate((widget) =>
        widget is ActionChip && widget.tooltip == 'Refresh library');
    final sort = find.byWidgetPredicate((widget) =>
        widget is ActionChip && widget.tooltip == 'Sort games');
    expect(refresh, findsOneWidget);
    expect(tester.getTopRight(refresh).dx, lessThan(tester.getTopLeft(sort).dx));
    expect(tester.getCenter(refresh).dy, tester.getCenter(sort).dy);

    await _button(tester, 'lb', settle: false);
    await tester.pump(const Duration(milliseconds: 300));
    await _button(tester, 'view', settle: false);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Refreshing library'), findsNothing);
    await _button(tester, 'right', settle: false);
    await tester.pump(const Duration(milliseconds: 300));
    await _button(tester, 'right', settle: false);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widget<ActionChip>(refresh).focusNode!.hasPrimaryFocus, isTrue);
    await _button(tester, 'a', settle: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    await tester.pump();
    expect(find.text('Refreshing library'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 460));
    await tester.pump();
    expect(find.textContaining('Refresh complete'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 240));

    await tester.tap(refresh);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    await tester.pump();
    expect(find.text('Refreshing library'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 460));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 240));
  });

  testWidgets('Compact library navigation stays in its row and uses the nearest column',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();

    Finder control(String id) => find.byKey(ValueKey('compact-library-$id'));
    FocusNode focus(Finder finder) => switch (tester.widget(finder)) {
      ChoiceChip(:final focusNode) => focusNode!,
      FilterChip(:final focusNode) => focusNode!,
      ActionChip(:final focusNode) => focusNode!,
      _ => throw StateError('Expected a library chip'),
    };
    Finder nearest(List<Finder> options, double from) => options.reduce((a, b) =>
        (tester.getCenter(a).dx - from).abs() <= (tester.getCenter(b).dx - from).abs() ? a : b);
    final allGames = control('all-games');
    final favourites = control('favourites');
    final refresh = control('refresh');
    final sort = control('sort');
    final controls = [allGames, favourites, refresh, sort];
    expect(tester.widget(allGames), isA<ChoiceChip>());
    expect(tester.widget(favourites), isA<FilterChip>());
    expect(tester.widget(refresh), isA<ActionChip>());
    expect(tester.widget(sort), isA<ActionChip>());
    void expectChipsFillRow() {
      final bounds = controls.map((control) => tester.getRect(find.descendant(
            of: control, matching: find.byType(InkWell),
          ))).toList();
      expect(bounds.first.left, closeTo(20, .01));
      expect(bounds.last.right, closeTo(370, .01));
      for (var index = 1; index < bounds.length; index++) {
        expect(bounds[index].left - bounds[index - 1].right, closeTo(6, .01));
      }
    }
    expectChipsFillRow();
    final firstGame = find.byType(GameCard).first;
    final initialGameTop = tester.getTopLeft(firstGame).dy;

    Finder hintIn(Finder chip, String binding) =>
        find.descendant(of: chip, matching: findControllerHint(binding));
    expect(hintIn(favourites, 'RB'), findsNothing);
    await _button(tester, 'lb');
    expect(focus(allGames).hasPrimaryFocus, isTrue);
    expect(hintIn(allGames, 'LB'), findsNothing);
    expect(hintIn(favourites, 'RB'), findsOneWidget);
    expect(tester.getCenter(hintIn(favourites, 'RB')).dx,
        greaterThan(tester.getCenter(find.descendant(
          of: favourites, matching: find.byIcon(Icons.favorite_border),
        )).dx));
    expect(tester.getSize(allGames).width, greaterThan(tester.getSize(sort).width));
    await _button(tester, 'left');
    expect(focus(allGames).hasPrimaryFocus, isTrue);
    for (final target in [favourites, refresh, sort]) {
      await _button(tester, 'right');
      expect(focus(target).hasPrimaryFocus, isTrue);
      expect(tester.getSize(target).width, greaterThan(tester.getSize(allGames).width));
      expectChipsFillRow();
    }
    await _button(tester, 'right');
    expect(focus(sort).hasPrimaryFocus, isTrue);
    expect(hintIn(allGames, 'LB'), findsNothing);
    expect(hintIn(favourites, 'RB'), findsOneWidget);
    expect(tester.getTopLeft(firstGame).dy, initialGameTop);

    await _button(tester, 'up');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Library Settings');
    final settings = find.byTooltip('Settings');
    final belowSettings = nearest(controls, tester.getCenter(settings).dx);
    await _button(tester, 'down');
    expect(focus(belowSettings).hasPrimaryFocus, isTrue);
    await _button(tester, 'up');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Library Settings');
    await _button(tester, 'left');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Text field navigation');
    final belowSearch = nearest(controls, tester.getCenter(find.byType(TextField)).dx);
    await _button(tester, 'down');
    expect(focus(belowSearch).hasPrimaryFocus, isTrue);

    await _button(tester, 'lb');
    // The test viewport has three cards in its first game row.
    final topGames = [for (var i = 0; i < 3; i++) find.byType(GameCard).at(i)];
    final expectedGame = nearest(topGames, tester.getCenter(allGames).dx);
    await _button(tester, 'down');
    expect(tester.widget<GameCard>(expectedGame).focusNode!.hasPrimaryFocus, isTrue);
    final aboveGame = nearest(controls, tester.getCenter(expectedGame).dx);
    await _button(tester, 'up');
    expect(focus(aboveGame).hasPrimaryFocus, isTrue);

    await _button(tester, 'rb');
    expect(focus(favourites).hasPrimaryFocus, isTrue);
    expect(hintIn(favourites, 'RB'), findsNothing);
    expect(hintIn(allGames, 'LB'), findsOneWidget);
    expect(find.text('Save your favourites'), findsOneWidget);
    await _button(tester, 'right');
    expect(focus(refresh).hasPrimaryFocus, isTrue);
    expect(hintIn(favourites, 'RB'), findsNothing);
    expect(hintIn(allGames, 'LB'), findsOneWidget);
    await _button(tester, 'lb');
    await _button(tester, 'view');
    expect(find.text('Refreshing library'), findsNothing);
    await _button(tester, 'right');
    await _button(tester, 'right');
    expect(focus(refresh).hasPrimaryFocus, isTrue);
    await _button(tester, 'a', settle: false);
    await tester.pump();
    expect(find.text('Refreshing library'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(focus(refresh).hasPrimaryFocus, isTrue);
  });

  testWidgets('Touch briefly expands compact Sort and Refresh as they activate',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();

    final allGames = find.byKey(const ValueKey('compact-library-all-games'));
    final sort = find.byKey(const ValueKey('compact-library-sort'));
    final refresh = find.byKey(const ValueKey('compact-library-refresh'));
    final collapsed = tester.getSize(sort).width;
    await tester.tap(sort);
    await tester.pump();
    expect(find.descendant(of: sort, matching: find.text('Recent')), findsOneWidget);
    expect(tester.getSize(sort).width, greaterThan(collapsed));
    await tester.pump(const Duration(milliseconds: 1500));
    expect(tester.getSize(sort).width, collapsed);
    expect(tester.getSize(allGames).width, greaterThan(collapsed));

    await tester.tap(refresh);
    await tester.pump();
    expect(find.text('Refreshing library'), findsOneWidget);
    expect(find.descendant(of: refresh, matching: find.text('Refresh')), findsOneWidget);
    expect(tester.getSize(refresh).width, greaterThan(collapsed));
    await tester.pump(const Duration(milliseconds: 460));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1050));
    await tester.pumpAndSettle();
    expect(tester.getSize(refresh).width, collapsed);
    expect(tester.getSize(allGames).width, greaterThan(collapsed));
  });

  testWidgets('Returning after unfavouriting a game stays in Favourites',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();

    final cards = find.byType(GameCard);
    final favourite = find.byKey(const ValueKey('game-detail-favourite'));
    final first = tester.widget<GameCard>(cards.first).game.id;
    final second = tester.widget<GameCard>(cards.at(1)).game.id;
    Finder card(String id) => find.byKey(ValueKey(id));
    for (final id in [first, second]) {
      await tester.tap(card(id));
      await tester.pumpAndSettle();
      await tester.tap(favourite);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back to Library'));
      await tester.pumpAndSettle();
    }

    await _button(tester, 'rb');
    expect(cards, findsNWidgets(2));
    tester.widget<GameCard>(card(first)).focusNode!.requestFocus();
    await tester.pumpAndSettle();
    for (final id in [first, second]) {
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Game $id');
      await _button(tester, 'a');
      tester.widget<InkWell>(favourite).focusNode!.requestFocus();
      await tester.pumpAndSettle();
      await _button(tester, 'a');
      await _button(tester, 'b');
      expect(card(id), findsNothing);
      expect(tester.widget<FilterChip>(
        find.byKey(const ValueKey('compact-library-favourites')),
      ).selected, isTrue);
    }
    expect(cards, findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Favourites');
  });

  testWidgets('Controller Host shortcut resumes directly with reduced motion', (tester) async {
    SharedPreferences.setMockInitialValues({});
    const stream = MethodChannel('echostream/stream');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(stream, (_) async => null);
    addTearDown(() => messenger.setMockMethodCallHandler(stream, null));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(GameCard).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Launch'));
    await tester.pump();
    for (var step = 0; step < 4; step++) {
      await tester.pump(const Duration(milliseconds: 750));
    }
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump();

    await _button(tester, 'x', settle: false);
    await tester.pump(const Duration(milliseconds: 30));
    expect(find.byTooltip('Close game'), findsOneWidget);
    final resume = find.ancestor(of: find.byTooltip('Resume'), matching: find.byType(InkWell)).first;
    expect(tester.widget<InkWell>(resume).focusNode!.hasPrimaryFocus, isTrue,
      reason: 'Actual focus: ${FocusManager.instance.primaryFocus}');
    await _button(tester, 'a', settle: false);
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.byType(InlineGamePlayer), findsOneWidget,
      reason: 'Transition pending: ${find.byKey(const ValueKey('host-resume-surface')).evaluate().isNotEmpty}');
    expect(tester.widget<InlineGamePlayer>(find.byType(InlineGamePlayer)).fullscreen, isTrue);
    expect(find.byKey(const ValueKey('host-resume-surface')), findsNothing);
    final back = find.byKey(const ValueKey('game-back-to-library'));
    expect(back, findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump();
    expect(back.hitTestable(), findsOneWidget);
    expect(tester.widget<InlineGamePlayer>(find.byType(InlineGamePlayer)).fullscreen, isFalse);
    await _button(tester, 'b', settle: false);
    await tester.pump();
    expect(find.byTooltip('Resume').hitTestable(), findsOneWidget);
  });

  for (final size in [const Size(412, 900), const Size(900, 700)]) {
    testWidgets('controller shortcuts, artwork focus and modal Back at $size',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      final stream = tester.binding.defaultBinaryMessenger;
      const channel = MethodChannel('echostream/stream');
      stream.setMockMethodCallHandler(channel, (_) async => null);
      addTearDown(() => stream.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
      await tester.pumpAndSettle();

      final search = find.byType(TextField).first;
      expect(find.byType(ControllerHint).hitTestable(), findsNothing);
      await _button(tester, 'lt');
      await _button(tester, 'rt');
      expect(ControllerNavigation.activeOf(tester.element(search)), isFalse);
      final compactFilter = find.byKey(const ValueKey('compact-library-all-games'));
      final filterFocus = compactFilter.evaluate().isNotEmpty
          ? tester.widget<InkWell>(compactFilter).focusNode!
          : tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'All Games')).focusNode!;
      filterFocus.requestFocus();
      await tester.pumpAndSettle();
      await _button(tester, 'y');
      expect(tester.widget<TextField>(search).focusNode!.hasFocus, isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(FocusManager.instance.primaryFocus?.debugLabel,
          'Text field navigation');
      expect(ControllerNavigation.activeOf(tester.element(search)), isTrue);
      expect(findControllerHint('Y').hitTestable(), findsNothing);
      await _button(tester, 'a');
      expect(tester.widget<TextField>(search).focusNode!.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
      await _button(tester, 'b');
      expect(tester.testTextInput.isVisible, isFalse);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Text field navigation');
      await _button(tester, 'b');
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'All Games');

      final cards = find.byType(GameCard);
      final first = tester.widget<GameCard>(cards.first).focusNode!;
      final second = tester.widget<GameCard>(cards.at(1)).focusNode!;
      first.requestFocus();
      await tester.pumpAndSettle();
      await _button(tester, 'right');
      expect(second.hasFocus, isTrue);
      expect(
          second.enclosingScope!.traversalDescendants
              .any((node) => node.debugLabel == 'Floating host'),
          isFalse);
      await _button(tester, 'x');
      expect(find.text('Switch PC'), findsOneWidget);
      expect(find.text('Disconnect'), findsNothing);
      expect(find.byWidgetPredicate((w) => w is Text && (w.data?.toLowerCase().contains('not synced yet') ?? false)), findsOneWidget);
      await _button(tester, 'up');
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Host row');
      await _button(tester, 'a');
      expect(find.text('Library sync'), findsOneWidget);
      final detailsFocus = FocusManager.instance.primaryFocus;
      await _button(tester, 'lt');
      await _button(tester, 'rt');
      expect(FocusManager.instance.primaryFocus, same(detailsFocus));
      await _button(tester, 'b');
      expect(find.text('Library sync'), findsNothing);
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'Host row');
      await _button(tester, 'x');
      expect(second.hasFocus, isTrue);
      await _button(tester, 'x');
      expect(find.text('Switch PC'), findsOneWidget);
      await _button(tester, 'b');
      expect(second.hasFocus, isTrue);
      second.requestFocus();
      await tester.pump();
      await _button(tester, 'a');

      final portrait = find.byKey(const ValueKey('game-detail-favourite'));
      expect(portrait, findsOneWidget);
      final focus = tester.widget<InkWell>(portrait).focusNode!;
      focus.requestFocus();
      await tester.pumpAndSettle();
      for (final shortcut in ['x', 'y', 'menu', 'lb', 'rb']) {
        await _button(tester, shortcut);
        expect(focus.hasFocus, isTrue);
        expect(find.byKey(const ValueKey('android-settings-panel')), findsNothing);
      }
      expect(
          find.descendant(
              of: portrait,
              matching: find.byIcon(Icons.favorite_border_rounded)),
          findsOneWidget);
      await _button(tester, 'a');
      expect(
          find.descendant(
              of: portrait, matching: find.byIcon(Icons.favorite_rounded)),
          findsOneWidget);
      expect(focus.hasFocus, isTrue);
      await _button(tester, 'b');
      expect(portrait, findsNothing);
      expect(second.hasFocus, isTrue);

      await _button(tester, 'menu');
      expect(find.text('Video & display'), findsOneWidget);
      final video = Focus.of(tester.element(find.text('Video & display')));
      expect(video.hasPrimaryFocus, isTrue, reason: '${FocusManager.instance.primaryFocus}');
      await _button(tester, 'a');
      expect(find.text('Video & display'), findsWidgets);
      expect(find.text('Resolution'), findsOneWidget);
      final previewOrientation = find.text('Landscape');
      final previewScroll =
          Scrollable.of(tester.element(previewOrientation)).position;
      expect(previewScroll.pixels, previewScroll.minScrollExtent);
      previewScroll.jumpTo(previewScroll.maxScrollExtent);
      await tester.pumpAndSettle();
      await _button(tester, 'up');
      expect(previewScroll.pixels, previewScroll.minScrollExtent);

      final advanced = find.text('Advanced settings');
      await tester.ensureVisible(advanced);
      final advancedFocus = Focus.of(tester.element(advanced));
      advancedFocus.requestFocus();
      await tester.pumpAndSettle();
      final settingsScroll = Scrollable.of(tester.element(advanced)).position;
      final offset = settingsScroll.pixels;
      await _button(tester, 'a');
      expect(
          find.text('Force full range video (Experimental)'), findsOneWidget);
      await _button(tester, 'b');
      expect(Focus.of(tester.element(advanced)).hasPrimaryFocus, isTrue);
      expect(Scrollable.of(tester.element(advanced)).position.pixels,
          closeTo(offset, 1));
      await _button(tester, 'b');
      expect(find.text('Resolution'), findsNothing);
      expect(
          Focus.of(tester.element(find.text('Video & display')))
              .hasPrimaryFocus,
          isTrue);
      await _button(tester, 'b');
      expect(find.text('Video & display'), findsNothing);
      await _button(tester, 'menu');
      await _button(tester, 'a');
      final reopened = Scrollable.of(tester.element(find.text('Landscape'))).position;
      expect(reopened.pixels, reopened.minScrollExtent);
      expect(Focus.of(tester.element(find.text('Advanced settings'))).hasPrimaryFocus, isFalse);
      await _button(tester, 'b');
      await _button(tester, 'b');
      await tester.tap(search);
      await tester.pumpAndSettle();
      expect(ControllerNavigation.activeOf(tester.element(search)), isFalse);
      expect(tester.testTextInput.isVisible, isTrue);
    });
  }
  for (final height in [320.0, 462.0]) {
    testWidgets('Wide library centers artwork and keeps titles above the Host pill at $height dp',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(820, height);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
      await tester.pumpAndSettle();

      final cards = find.byType(GameCard);
      final secondRow = [
        for (var index = 4; index < 8; index++)
          find.byKey(ValueKey(tester.widget<GameCard>(cards.at(index)).game.id)),
      ];
      final library = find.byKey(const PageStorageKey('android-library'));
      final hostPill = find.byKey(const ValueKey('origin-bubble'));
      await _button(tester, 'lb');
      tester.widget<GameCard>(cards.first).focusNode!.requestFocus();
      await tester.pumpAndSettle();
      await _button(tester, 'down');

      for (var column = 0; column < secondRow.length; column++) {
        if (column > 0) await _button(tester, 'right');
        final card = secondRow[column];
        final artwork = find.descendant(of: card, matching: find.byType(GameCover));
        final hostTop = tester.getTopLeft(hostPill).dy;
        final midpoint = (tester.getTopLeft(library).dy + 62 + hostTop) / 2;
        expect(tester.widget<GameCard>(card).focusNode!.hasPrimaryFocus, isTrue);
        expect(tester.getBottomLeft(card).dy, lessThanOrEqualTo(hostTop + .01));
        if (height == 320) {
          expect(tester.getCenter(artwork).dy, lessThan(midpoint));
          expect(tester.getBottomLeft(card).dy, closeTo(hostTop, .01));
        } else {
          expect(tester.getCenter(artwork).dy, closeTo(midpoint, .01));
        }
      }
    });
  }

  testWidgets('library Up selects the previous grid row above the fold',
      (tester) async {
    SharedPreferences.setMockInitialValues({'echo.librarySort': 'recent'});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 420);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    final library = find.byKey(const PageStorageKey('android-library'));
    final scroll = tester.widget<CustomScrollView>(library).controller!;
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    final bottom = find.widgetWithText(
        GameCard, 'Atelier Ryza 3: Alchemist of the End & the Secret Key');
    final card = tester.widget<GameCard>(bottom);
    card.focusNode!.requestFocus();
    await tester.pumpAndSettle();
    final before = scroll.offset;
    await _button(tester, 'up');
    expect(
        FocusManager.instance.primaryFocus?.debugLabel, 'Game steam-1551360');
    expect(scroll.offset, lessThan(before));
    await _button(tester, 'down');
    expect(card.focusNode!.hasPrimaryFocus, isTrue);
    final host = find.byKey(const ValueKey('origin-bubble'));
    expect(
        tester.getBottomLeft(bottom).dy, lessThan(tester.getTopLeft(host).dy));
  });

  testWidgets('Shoulders focus their filters and Guide does not open settings', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 840);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    final first = tester.widget<GameCard>(find.byType(GameCard).first).focusNode!;
    first.requestFocus();
    await tester.pump();
    final library = find.byKey(const PageStorageKey('android-library'));
    final scroll = tester.state<ScrollableState>(
        find.descendant(of: library, matching: find.byType(Scrollable)).first);
    scroll.position.jumpTo(scroll.position.maxScrollExtent);
    await tester.pump();
    await _button(tester, 'rb');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Favourites');
    expect(find.byType(GameCard), findsNothing);
    expect(scroll.position.pixels, scroll.position.minScrollExtent);
    await _button(tester, 'lb');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'All Games');
    expect(scroll.position.pixels, scroll.position.minScrollExtent);
    await _button(tester, 'down');
    expect(FocusManager.instance.primaryFocus?.debugLabel, startsWith('Game '));
    await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonMode);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('android-settings-panel')), findsNothing);
    await _button(tester, 'x');
    await _button(tester, 'rb');
    expect(find.text('Switch PC'), findsOneWidget);
    expect(find.byType(GameCard), findsWidgets);
  });

  testWidgets('Controller launch holds focus while the game starts',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(GameCard).first);
    await tester.pumpAndSettle();

    final button = find.byKey(const ValueKey('game-launch-button'));
    final label = find.descendant(of: button, matching: find.text('Launch'));
    final launchFocus = Focus.of(tester.element(label));
    launchFocus.requestFocus();
    await tester.pump();
    await _button(tester, 'a', settle: false);
    expect(find.descendant(of: button, matching: find.textContaining('Waking PC')),
        findsOneWidget);

    for (final key in ['up', 'right', 'menu', 'x', 'a']) {
      await _button(tester, key, settle: false);
      expect(launchFocus.hasPrimaryFocus, isTrue);
    }

    await _button(tester, 'b', settle: false);
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    expect(label, findsOneWidget);
  });

  testWidgets('Controller enters fullscreen from the preview and returns focus there',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(GameCard).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Launch'));
    await tester.pump();
    for (var step = 0; step < 3; step++) {
      await tester.pump(const Duration(milliseconds: 750));
    }
    await tester.pump();

    final pill = find.byKey(const ValueKey('gameplay-pill'));
    final preview = find.byKey(const ValueKey('inline-player-fullscreen'));
    expect(pill, findsOneWidget);
    expect(preview, findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(pill, findsNothing);
    final ring = find.ancestor(of: preview, matching: find.byType(ControllerFocusTarget));
    expect(tester.widget<ControllerFocusTarget>(ring).radius, 0);
    final focus = tester.widget<InkWell>(preview).focusNode!;
    focus.requestFocus();
    await tester.pump();
    await _button(tester, 'a', settle: false);
    expect(pill, findsOneWidget);
    expect(preview, findsNothing);
    final fade = find.ancestor(of: pill, matching: find.byType(AnimatedOpacity));
    double opacity() => tester.widget<AnimatedOpacity>(fade).opacity;
    expect(opacity(), 0);
    await _button(tester, 'menu', settle: false);
    await _button(tester, 'b', settle: false);
    await _button(tester, 'down', settle: false);
    expect(opacity(), 0);
    expect(preview, findsNothing);

    final keyboard = find.widgetWithIcon(IconButton, Icons.keyboard_outlined);
    await tester.tapAt(tester.getCenter(pill));
    await tester.pump();
    await tester.tap(keyboard);
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
    await _button(tester, 'b', settle: false);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(preview, findsNothing);
    await tester.pump(const Duration(seconds: 4));
    expect(opacity(), 0);

    await _controllerEvent(tester, 'view', true);
    await _controllerEvent(tester, 'menu', true, source: 'second-pad');
    await tester.pump(const Duration(milliseconds: 350));
    expect(opacity(), 0);
    await _controllerEvent(tester, 'view', false);
    await _controllerEvent(tester, 'menu', false, source: 'second-pad');

    await _overlayShortcut(tester);
    expect(opacity(), .5);
    final minimise = find.byKey(const ValueKey('preview-viewport-toggle'));
    expect(tester.widget<IconButton>(minimise).focusNode!.hasPrimaryFocus, isTrue);
    final keyboardFocus = tester.widget<IconButton>(keyboard).focusNode!;
    keyboardFocus.requestFocus();
    await tester.pump();
    await _button(tester, 'a', settle: false);
    expect(tester.testTextInput.isVisible, isTrue);
    await _button(tester, 'b', settle: false);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(keyboardFocus.hasPrimaryFocus, isTrue);
    expect(opacity(), .5);
    await tester.pump(const Duration(seconds: 4));
    expect(opacity(), .5);
    await _overlayShortcut(tester);
    expect(opacity(), 0);
    await _overlayShortcut(tester);
    await _button(tester, 'b', settle: false);
    expect(opacity(), 0);

    await _overlayShortcut(tester);
    await _button(tester, 'a', settle: false);
    await tester.pump();
    expect(pill, findsNothing);
    expect(focus.hasPrimaryFocus, isTrue);
  });

  testWidgets('Reopening the player overlay accepts the first activation after a lost key-up',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final navigator = GlobalKey<NavigatorState>();
    var open = true;
    var activations = 0;
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigator,
      builder: (_, child) => ControllerNavigation(navigator: navigator, child: child!),
      home: Scaffold(body: StatefulBuilder(builder: (context, refresh) {
        void toggle() => refresh(() => open = !open);
        ControllerNavigation.fullscreenPlayer(context, active: true, controlsOpen: open, toggle: toggle);
        return TextButton(
          autofocus: true,
          onPressed: () {
            activations++;
            toggle();
          },
          child: Text(open ? 'Open' : 'Closed'),
        );
      })),
    ));
    await tester.pumpAndSettle();
    await _controllerEvent(tester, 'a', true);
    expect(activations, 1);
    // Native gameplay can consume this key-up once the button closes the overlay.
    await _overlayShortcut(tester);
    expect(find.text('Open'), findsOneWidget);
    await _button(tester, 'a', settle: false);
    expect(activations, 2);
    expect(find.text('Closed'), findsOneWidget);
  });

  testWidgets('Selecting Demo Host stays expanded and X restores library focus',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(430, 900);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();
    final panel = find.byKey(const ValueKey('origin-bubble'));
    Finder inPanel(String label) =>
        find.descendant(of: panel, matching: find.text(label));

    await tester.tap(inPanel('Demo Host'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Wake'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();
    expect(inPanel('Disconnect'), findsOneWidget);
    expect(inPanel('Sleep PC'), findsOneWidget);
    await tester.tap(inPanel('Disconnect'));
    await tester.pumpAndSettle();
    expect(inPanel('Your PCs'), findsNothing);
    expect(find.byType(GameCard), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Select a PC to browse games'), findsOneWidget);
    await _button(tester, 'rb');
    expect(find.byType(GameCard), findsNothing);
    await _button(tester, 'lb');
    expect(find.byType(GameCard), findsNothing);
    await tester.tap(find.text('Choose Host'));
    await tester.pumpAndSettle();
    await tester.tap(inPanel('Demo Host'));
    await tester.pumpAndSettle();
    expect(inPanel('Disconnect'), findsOneWidget);
    expect(inPanel('Sleep PC'), findsOneWidget);

    await _button(tester, 'x');
    expect(inPanel('Disconnect'), findsNothing);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'All Games');
    await _button(tester, 'down');
    expect(FocusManager.instance.primaryFocus?.debugLabel, startsWith('Game '));
  });

  testWidgets('Sort keeps focus and Down from Sort or Search enters the grid',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(520, 620);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(EchoApp(catalog: demoCatalogFixture()));
    await tester.pumpAndSettle();

    final sort = find.byWidgetPredicate((widget) =>
        widget is ActionChip && widget.tooltip == 'Sort games');
    final initialBounds = tester.getRect(sort);
    expect((tester.widget<ActionChip>(sort).label as IndexedStack).index, 1);
    final sortFocus = tester.widget<ActionChip>(sort).focusNode!;
    sortFocus.requestFocus();
    await tester.pumpAndSettle();
    await _button(tester, 'a');
    expect(sortFocus.hasPrimaryFocus, isTrue);
    expect(find.byType(PopupMenuItem), findsNothing);
    expect((tester.widget<ActionChip>(sort).label as IndexedStack).index, 0);
    expect(tester.getRect(sort), initialBounds);
    await _button(tester, 'down');
    final selected = FocusManager.instance.primaryFocus!;
    expect(selected.debugLabel, startsWith('Game '));
    await _button(tester, 'up');
    expect(sortFocus.hasPrimaryFocus, isTrue);
    await _button(tester, 'left');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Library refresh');
    await _button(tester, 'left');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Favourites');
    await _button(tester, 'left');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'All Games');
    await _button(tester, 'right');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Favourites');
    await _button(tester, 'right');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Library refresh');
    await _button(tester, 'right');
    expect(sortFocus.hasPrimaryFocus, isTrue);

    final library = find.byKey(const PageStorageKey('android-library'));
    final scroll = tester.widget<CustomScrollView>(library).controller!;
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    final lastGame = tester.widget<GameCard>(find.byType(GameCard).last);
    lastGame.focusNode!.requestFocus();
    await tester.pumpAndSettle();
    final savedScroll = scroll.offset;
    await _button(tester, 'y');
    await tester.pump(const Duration(seconds: 1));
    expect(FocusManager.instance.primaryFocus?.debugLabel,
        'Text field navigation');
    expect(scroll.offset, savedScroll);
    await _button(tester, 'a');
    expect(tester.testTextInput.isVisible, isTrue);
    await _button(tester, 'b');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Text field navigation');
    await _button(tester, 'b');
    expect(lastGame.focusNode!.hasPrimaryFocus, isTrue);
    expect(scroll.offset, savedScroll);
    expect(tester.testTextInput.isVisible, isFalse);
    await _button(tester, 'y');
    await _button(tester, 'down');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'All Games');
    await _button(tester, 'up');
    expect(FocusManager.instance.primaryFocus?.debugLabel,
        'Text field navigation');
    await _button(tester, 'down');
    await _button(tester, 'right');
    await _button(tester, 'up');
    expect(FocusManager.instance.primaryFocus?.debugLabel,
        'Text field navigation');
    await _button(tester, 'right');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'Library Settings');
    await _button(tester, 'left');
    expect(FocusManager.instance.primaryFocus?.debugLabel,
        'Text field navigation');
    await _button(tester, 'right');
    await _button(tester, 'down');
    expect(sortFocus.hasPrimaryFocus, isTrue);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  test('segment contour follows the pill ends and keeps the same gap on all sides', () {
    const group = Rect.fromLTWH(10, 14, 270, 40);
    for (var slot = 0; slot < 3; slot++) {
      final target = Rect.fromLTWH(group.left + 90 * slot, 10, 90, 48);
      final contour = controllerSegmentContour(target, group, 2);
      expect(contour.outerRect, Rect.fromLTWH(target.left - 2, 12, 94, 44));
      expect(contour.tlRadiusX, slot == 0 ? 22 : 0);
      expect(contour.blRadiusY, slot == 0 ? 22 : 0);
      expect(contour.trRadiusX, slot == 2 ? 22 : 0);
      expect(contour.brRadiusY, slot == 2 ? 22 : 0);
    }
  });

  testWidgets('controller focus stays on the chosen display posture', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final settings = StreamResolutionSettings();
    await settings.ready;
    await settings.recordDisplay(const Size(2616, 1140), DisplayPosture.folded);
    await settings.enableProfiles();
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigator,
      builder: (_, child) => ControllerNavigation(navigator: navigator, child: child!),
      home: Scaffold(body: ListView(children: [
        StreamResolutionView(settings: settings, artwork: const ColoredBox(color: Colors.blue)),
      ])),
    ));
    await tester.pumpAndSettle();

    final posture = find.byType(SegmentedButton<DisplayPosture>);
    final unfolded = find.text('Unfolded');
    final folded = find.text('Folded');
    expect(find.descendant(of: posture, matching: find.byIcon(Icons.check)), findsNothing);
    final unfoldFocus = Focus.of(tester.element(unfolded));
    unfoldFocus.requestFocus();
    await tester.pumpAndSettle();
    await _button(tester, 'a');
    expect(unfoldFocus.hasPrimaryFocus, isTrue);
    expect(tester.widget<SegmentedButton<DisplayPosture>>(posture).selected,
        {DisplayPosture.unfolded});

    await _button(tester, 'left');
    final foldFocus = Focus.of(tester.element(folded));
    expect(foldFocus.hasPrimaryFocus, isTrue);
    await _button(tester, 'a');
    expect(foldFocus.hasPrimaryFocus, isTrue);
    expect(tester.widget<SegmentedButton<DisplayPosture>>(posture).selected,
        {DisplayPosture.folded});
    expect(find.descendant(of: posture, matching: find.byIcon(Icons.check)), findsNothing);
  });

  test('focus contour keeps stadium, circle and asymmetric rounded geometry',
      () {
    const rect = Rect.fromLTWH(0, 0, 120, 40);
    final stadium = controllerComponentContour(
            rect, const StadiumBorder(), TextDirection.ltr)
        .inflate(2);
    expect(stadium.outerRect, rect.inflate(2));
    expect(stadium.tlRadiusX, 22);
    expect(stadium.brRadiusY, 22);
    final circle = controllerComponentContour(
            rect, const CircleBorder(), TextDirection.ltr)
        .inflate(2);
    expect(circle.outerRect, const Rect.fromLTWH(38, -2, 44, 44));
    final rounded = controllerComponentContour(
            rect,
            const RoundedRectangleBorder(
              borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(8),
                  bottomRight: Radius.circular(12)),
            ),
            TextDirection.ltr)
        .inflate(2);
    expect(rounded.tlRadiusX, 10);
    expect(rounded.brRadiusY, 14);
  });

  testWidgets(
      'slider row, adjustment and numeric editing consume one Back each',
      (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final navigator = GlobalKey<NavigatorState>();
    var rate = '60';
    var bitrate = 10;
    var resolution = (1280, 720);
    final width = FocusNode();
    final height = FocusNode();
    final widthText = TextEditingController(text: '1280');
    final heightText = TextEditingController(text: '720');
    addTearDown(width.dispose);
    addTearDown(height.dispose);
    addTearDown(widthText.dispose);
    addTearDown(heightText.dispose);
    const entry = ValueKey('refresh-rate-entry');
    const rateSlider = ValueKey('refresh-rate-slider');
    const resolutionSlider = ValueKey('resolution-preset-track');
    const bitrateEntry = ValueKey('slider-entry-bitrate');
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigator,
      builder: (_, child) =>
          ControllerNavigation(navigator: navigator, child: child!),
      home: Scaffold(
          body: Padding(
        padding: const EdgeInsets.all(16),
        child: StatefulBuilder(
            builder: (context, update) => ListView(children: [
                  RefreshRateControl(
                      value: rate,
                      enabled: true,
                      onSave: (value) async {
                        update(() => rate = value);
                        return true;
                      }),
                  InlineSettingSlider(
                    setting: {
                      'key': 'bitrate',
                      'title': 'Bitrate',
                      'min': 5,
                      'max': 15,
                      'step': 1,
                      'value': bitrate
                    },
                    enabled: true,
                    write: (key, value) async {
                      update(() => bitrate = value as int);
                      return true;
                    },
                  ),
                  ResolutionPresetSlider(
                      ratio: StreamRatio.wide,
                      manualField: width,
                      secondaryManualField: height,
                      fields: Row(children: [
                        Expanded(child: ControllerTextField(fieldKey: const ValueKey('width'),
                          shortcut: 'X', controller: widthText, focusNode: width)),
                        Expanded(child: ControllerTextField(fieldKey: const ValueKey('height'),
                          shortcut: 'Y', controller: heightText, focusNode: height)),
                      ]),
                      resolution: resolution,
                      enabled: true,
                      onSelected: (value) => update(() => resolution = value)),
                ])),
      )),
    ));
    await tester.pumpAndSettle();
    FocusNode row(Finder descendant) => tester
        .widget<Focus>(find
            .ancestor(
              of: descendant,
              matching: find.byWidgetPredicate((widget) =>
                  widget is Focus &&
                  widget.focusNode?.debugLabel == 'Slider navigation'),
            )
            .first)
        .focusNode!;
    final refresh = row(find.byKey(rateSlider));
    refresh.requestFocus();
    await tester.pump();
    await _button(tester, 'a');
    expect(rate, '60');
    await _button(tester, 'right');
    expect(rate, '90');
    await _button(tester, 'b');
    expect(refresh.hasPrimaryFocus, isTrue);
    await _button(tester, 'right');
    expect(rate, '90');

    refresh.requestFocus();
    await tester.pump();
    await _button(tester, 'x');
    expect(tester.widget<TextField>(find.byKey(entry)).focusNode!.hasFocus,
        isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
    await _button(tester, 'a');
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.enterText(find.byKey(entry), '72');
    await _button(tester, 'b');
    expect(rate, '72');
    expect(tester.testTextInput.isVisible, isFalse);
    expect(refresh.hasPrimaryFocus, isTrue);

    await _button(tester, 'x');
    await _button(tester, 'a');
    expect(tester.testTextInput.isVisible, isTrue);
    final dialog = showDialog<void>(
        context: tester.element(find.byKey(entry)),
        builder: (context) =>
            const AlertDialog(title: Text('Controller modal')));
    await tester.pumpAndSettle();
    await _button(tester, 'b');
    await dialog;
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.text('Controller modal'), findsNothing);
    refresh.requestFocus();
    await tester.pump();

    await _button(tester, 'x');
    await _button(tester, 'a');
    await tester.enterText(find.byKey(entry), '200');
    await _button(tester, 'b');
    expect(rate, '72');
    expect(find.textContaining('Enter 30'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(entry)).controller!.text, '72');
    expect(refresh.hasPrimaryFocus, isTrue);

    final bitrateRow = row(find.byKey(bitrateEntry));
    bitrateRow.requestFocus();
    await tester.pump();
    await _button(tester, 'a');
    await _button(tester, 'right');
    expect(bitrate, 11);
    expect(bitrateRow.hasPrimaryFocus, isTrue);
    await _button(tester, 'up');
    final before = bitrate;
    await _button(tester, 'right');
    expect(bitrate, before);

    final presets = row(find.byKey(resolutionSlider));
    presets.requestFocus();
    await tester.pump();
    await _button(tester, 'a');
    await _button(tester, 'right');
    expect(resolution, (1600, 900));
    await _button(tester, 'b');
    expect(findControllerHint('Y'), findsOneWidget);
    expect(presets.enclosingScope!.traversalDescendants.where((node) =>
      node.debugLabel == 'Text field navigation'), isEmpty);

    await _button(tester, 'y');
    expect(ControllerTextField.hasNavigationFocus(height), isTrue);
    expect(tester.testTextInput.isVisible, isFalse);
    await _button(tester, 'a');
    expect(height.hasPrimaryFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(presets.hasPrimaryFocus, isTrue);
    await _button(tester, 'x');
    expect(ControllerTextField.hasNavigationFocus(width), isTrue);
    await _button(tester, 'b');
    expect(presets.hasPrimaryFocus, isTrue);
  });
}

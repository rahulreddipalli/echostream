import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ClipOp;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'perimeter_light.dart';

enum _InputKind { pointer, keyboard, controller }

enum ControllerFamily {
  xbox('EchoController (Xbox)'),
  playStation('EchoController (PS)'),
  nintendo('EchoController (Generic)'),
  generic('EchoController (Generic)');

  const ControllerFamily(this.label);
  final String label;
}

enum ControllerLayout {
  auto('Auto', null),
  xbox('Xbox', ControllerFamily.xbox),
  playStation('PS', ControllerFamily.playStation),
  nintendo('Switch', ControllerFamily.nintendo);

  const ControllerLayout(this.label, this.family);
  final String label;
  final ControllerFamily? family;

  String menuFaceButton(String button) => switch ((this, button)) {
    (nintendo, 'a') => 'b',
    (nintendo, 'b') => 'a',
    _ => button,
  };
}

enum ControllerCommand {
  search,
  hostPanel,
  previousSection,
  nextSection,
  settings,
}

class ControllerCommandIntent extends Intent {
  const ControllerCommandIntent(this.command);
  final ControllerCommand command;
}

class DismissPlayerKeyboardIntent extends Intent {
  const DismissPlayerKeyboardIntent();
}

class ControllerSearchReturnIntent extends Intent {
  const ControllerSearchReturnIntent();
}

/// Marks controls whose focus should reveal the start of their settings page.
class ControllerRevealStart extends InheritedWidget {
  const ControllerRevealStart({super.key, required super.child});

  static bool contains(BuildContext? context) =>
      context?.getInheritedWidgetOfExactType<ControllerRevealStart>() != null;

  @override
  bool updateShouldNotify(ControllerRevealStart oldWidget) => false;
}

class ControllerGridMoveIntent extends Intent {
  const ControllerGridMoveIntent(this.direction);
  final TraversalDirection direction;
}

/// Reuses the focused control's own actions. Only native gamepad signals and
/// Flutter logical game buttons enter this path, leaving keyboard arrows alone.
class ControllerNavigation extends StatefulWidget {
  const ControllerNavigation(
      {super.key, required this.navigator, required this.child});
  final GlobalKey<NavigatorState> navigator;
  final Widget child;

  static bool activeOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_ControllerState>()
          ?.notifier
          ?.value ==
      true;

  static ControllerFamily familyOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ControllerState>()?.family ?? ControllerFamily.xbox;

  static ControllerFamily faceShortcutFamilyOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ControllerState>()?.faceShortcutFamily ??
      ControllerFamily.xbox;

  static ControllerFamily? connectedFamilyOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ControllerState>()?.connectedFamily;

  static ControllerLayout layoutOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ControllerState>()?.layout ??
      ControllerLayout.auto;

  static ControllerLayout effectiveLayoutOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ControllerState>()?.effectiveLayout ??
      ControllerLayout.xbox;

  static bool invertSwitchButtonsOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ControllerState>()?.invertSwitchButtons ?? true;

  static void setLayout(BuildContext context, ControllerLayout layout) =>
      context.getInheritedWidgetOfExactType<_ControllerState>()?.setLayout(layout);

  static void setInvertSwitchButtons(BuildContext context, bool invert) =>
      context.getInheritedWidgetOfExactType<_ControllerState>()?.setInvertSwitchButtons(invert);

  static bool physicalControllerOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ControllerState>()?.physicalController ?? false;

  static void lockNavigation(BuildContext context, bool locked) {
    context.getInheritedWidgetOfExactType<_ControllerState>()?.setNavigationLocked(locked);
  }

  static void fullscreenPlayer(BuildContext context, {required bool active,
      required bool controlsOpen, required VoidCallback toggle}) {
    context.getInheritedWidgetOfExactType<_ControllerState>()
        ?.setFullscreenPlayer(active, controlsOpen, toggle);
  }

  static const focusMoveDuration = Duration(milliseconds: 115);

  static void hideIndicator(BuildContext context, bool hidden) => context
      .getInheritedWidgetOfExactType<_ControllerState>()
      ?.hideIndicator(hidden);

  static void suspend(BuildContext context, bool value) {
    final scope = context.getInheritedWidgetOfExactType<_ControllerState>();
    scope?.setSuspended(value);
  }

  @override
  State<ControllerNavigation> createState() => _ControllerNavigationState();
}

class _ControllerState extends InheritedNotifier<ValueNotifier<bool>> {
  const _ControllerState({
    required ValueNotifier<bool> active,
    required this.family,
    required this.faceShortcutFamily,
    required this.connectedFamily,
    required this.layout,
    required this.effectiveLayout,
    required this.invertSwitchButtons,
    required this.setLayout,
    required this.setInvertSwitchButtons,
    required this.physicalController,
    required this.setNavigationLocked,
    required this.setFullscreenPlayer,
    required this.setSuspended,
    required this.hideIndicator,
    required super.child,
  }) : super(notifier: active);

  final ControllerFamily family;
  final ControllerFamily faceShortcutFamily;
  final ControllerFamily? connectedFamily;
  final ControllerLayout layout;
  final ControllerLayout effectiveLayout;
  final bool invertSwitchButtons;
  final ValueChanged<ControllerLayout> setLayout;
  final ValueChanged<bool> setInvertSwitchButtons;
  final bool physicalController;
  final ValueChanged<bool> setNavigationLocked;
  final void Function(bool, bool, VoidCallback) setFullscreenPlayer;

  @override
  bool updateShouldNotify(_ControllerState oldWidget) =>
      family != oldWidget.family ||
      faceShortcutFamily != oldWidget.faceShortcutFamily ||
      connectedFamily != oldWidget.connectedFamily ||
      layout != oldWidget.layout ||
      effectiveLayout != oldWidget.effectiveLayout ||
      invertSwitchButtons != oldWidget.invertSwitchButtons ||
      physicalController != oldWidget.physicalController ||
      super.updateShouldNotify(oldWidget);

  final ValueChanged<bool> setSuspended;
  final ValueChanged<bool> hideIndicator;
}

class _ControllerNavigationState extends State<ControllerNavigation>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _channel = MethodChannel('echostream/controller');
  static final _logical = {
    LogicalKeyboardKey.gameButtonA: 'a',
    LogicalKeyboardKey.gameButtonB: 'b',
    LogicalKeyboardKey.gameButtonX: 'x',
    LogicalKeyboardKey.gameButtonY: 'y',
    LogicalKeyboardKey.gameButtonLeft1: 'lb',
    LogicalKeyboardKey.gameButtonRight1: 'rb',
    LogicalKeyboardKey.gameButtonLeft2: 'lt',
    LogicalKeyboardKey.gameButtonRight2: 'rt',
    LogicalKeyboardKey.gameButtonStart: 'menu',
    LogicalKeyboardKey.gameButtonSelect: 'view',
  };
  static const _directions = {
    'up': TraversalDirection.up,
    'down': TraversalDirection.down,
    'left': TraversalDirection.left,
    'right': TraversalDirection.right,
  };
  static const _commands = {
    'y': ControllerCommand.search,
    'x': ControllerCommand.hostPanel,
    'lb': ControllerCommand.previousSection,
    'rb': ControllerCommand.nextSection,
    'menu': ControllerCommand.settings,
  };

  final active = ValueNotifier(false);
  var _family = ControllerFamily.xbox;
  ControllerFamily? _connectedFamily;
  ControllerLayout? _layout;
  bool? _invertSwitchButtons;
  final _repaint = ValueNotifier(0);
  final _surface = GlobalKey();
  final _ring = _FocusRing();
  final _held = <String, String>{};
  late final _clock = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2800));
  Timer? _repeat, _overlayHold;
  VoidCallback? _toggleOverlay;
  bool _controlsOpen = false, _chordFired = false;
  _ControllerSliderState? _adjusting;
  int _repeatCount = 0;
  bool _keyboardVisible = false;
  _InputKind _input = _InputKind.pointer;
  bool _indicatorHidden = false;
  bool _physicalController = false, _navigationLocked = false;
  bool _foreground = true, _suspended = false, _retargetPending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_key);
    FocusManager.instance.addListener(_focusChanged);
    _channel.setMethodCallHandler(_nativeMessage);
    unawaited(_readPhysicalController());
    unawaited(_restoreLayout());
  }

  Future<void> _restoreLayout() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _layout ??= ControllerLayout.values.asNameMap()[prefs.getString('echo.controllerLayout')];
      _invertSwitchButtons ??= prefs.getBool('echo.invertSwitchButtons');
    });
  }

  Future<void> _setLayout(ControllerLayout layout) async {
    if (!_physicalController) return;
    setState(() => _layout = layout);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('echo.controllerLayout', layout.name);
  }

  Future<void> _setInvertSwitchButtons(bool invert) async {
    if (!_physicalController || _effectiveLayout != ControllerLayout.nintendo) return;
    setState(() => _invertSwitchButtons = invert);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('echo.invertSwitchButtons', invert);
  }

  ControllerLayout get _selectedLayout =>
      _physicalController ? _layout ?? ControllerLayout.auto : ControllerLayout.auto;

  ControllerLayout get _effectiveLayout => _selectedLayout != ControllerLayout.auto
      ? _selectedLayout
      : switch (_physicalController ? _family : ControllerFamily.xbox) {
    ControllerFamily.playStation => ControllerLayout.playStation,
    ControllerFamily.nintendo => ControllerLayout.nintendo,
    _ => ControllerLayout.xbox,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ring.reduced = MediaQuery.disableAnimationsOf(context);
    _syncTicker();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) {
      _releaseAll();
      _adjusting = null;
      final field =
          _ControllerFieldScope.of(FocusManager.instance.primaryFocus?.context);
      if (field?.editing.hasPrimaryFocus == true) field!.finishEditing();
    }
    _updateVisibility();
  }

  @override
  void didChangeMetrics() {
    final view = View.maybeOf(context);
    if (view == null) return;
    final visible = view.viewInsets.bottom > 0;
    if (_keyboardVisible && !visible) {
      final field =
          _ControllerFieldScope.of(FocusManager.instance.primaryFocus?.context);
      if (field?.editing.hasPrimaryFocus == true) {
        if (active.value) {
          field!.finishEditing();
        } else if (field!.widget.unfocusOnKeyboardDismiss) {
          field.editing.unfocus();
        }
      }
    }
    _keyboardVisible = visible;
  }

  @override
  void dispose() {
    _releaseAll();
    _channel.setMethodCallHandler(null);
    HardwareKeyboard.instance.removeHandler(_key);
    FocusManager.instance.removeListener(_focusChanged);
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic;
    WidgetsBinding.instance.removeObserver(this);
    _clock.dispose();
    _repaint.dispose();
    active.dispose();
    super.dispose();
  }

  void _hideIndicator(bool hidden) {
    if (_indicatorHidden == hidden) return;
    _indicatorHidden = hidden;
    if (hidden) _ring.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncTicker();
      if (!_indicatorHidden) _focusChanged();
      _repaint.value++;
    });
  }

  void _setSuspended(bool value) {
    if (_suspended == value) return;
    _suspended = value;
    if (value) {
      _releaseAll();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateVisibility();
    });
  }

  void _setInput(_InputKind kind) {
    if (_input == kind) return;
    _input = kind;
    if (kind != _InputKind.controller) {
      _releaseAll();
      _adjusting = null;
    }
    _updateVisibility();
  }

  void _setFullscreenPlayer(bool fullscreen, bool controlsOpen, VoidCallback toggle) {
    // A key-up can go to the stream if its key-down closed the overlay.
    if ((_toggleOverlay != null) != fullscreen || _controlsOpen != controlsOpen) _releaseAll();
    _toggleOverlay = fullscreen ? toggle : null;
    _controlsOpen = controlsOpen;
  }

  void _releaseAll() {
    _overlayHold?.cancel();
    _overlayHold = null;
    _chordFired = false;
    _repeat?.cancel();
    _repeat = null;
    _held.clear();
  }

  void _updateVisibility() {
    final visible =
        !_suspended && _foreground && _input == _InputKind.controller;
    if (active.value != visible) {
      active.value = visible;
      FocusManager.instance.highlightStrategy = visible
          ? FocusHighlightStrategy.alwaysTouch
          : FocusHighlightStrategy.automatic;
    }
    if (!visible) _ring.clear();
    if (visible) _focusChanged();
    _syncTicker();
    _repaint.value++;
  }

  void _syncTicker() {
    if (active.value &&
        !_indicatorHidden &&
        _ring.target != null &&
        !MediaQuery.disableAnimationsOf(context)) {
      if (!_clock.isAnimating) _clock.repeat();
    } else {
      _clock.stop();
    }
  }

  bool _key(KeyEvent event) {
    if (event.logicalKey == LogicalKeyboardKey.gameButtonMode) return true;
    final button = _logical[event.logicalKey];
    if (button == null) {
      if (event is KeyDownEvent) {
        _setInput(_InputKind.keyboard);
        if (event.logicalKey == LogicalKeyboardKey.tab) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _input == _InputKind.keyboard)
              _ControllerFieldScope.editFocusedField();
          });
        }
      }
      return false;
    }
    if (_suspended || !_foreground) return false;
    if (event is! KeyRepeatEvent)
      _button('logical:$button', button, event is KeyDownEvent);
    return true;
  }

  Future<void> _readPhysicalController() async {
    try {
      final connected = await _channel.invokeMethod<bool>('hasPhysicalController');
      if (connected != null) _setPhysicalController(connected);
      if (connected == true) {
        final family = await _channel.invokeMethod<String>('physicalControllerFamily');
        if (family != null) _readFamily(family, connected: true);
      }
    } on MissingPluginException {
      // Only the Android controller bridge reports physical devices.
    } on PlatformException {
      // Keep the last known value if the platform is unavailable.
    }
  }

  void _setPhysicalController(bool connected) {
    if (mounted && connected != _physicalController) {
      setState(() {
        _physicalController = connected;
        if (!connected) {
          _family = ControllerFamily.xbox;
          _connectedFamily = null;
        }
      });
    }
  }

  void _readFamily(Object? name, {bool connected = false}) {
    final family = switch (name) {
      'playStation' => ControllerFamily.playStation,
      'nintendo' => ControllerFamily.nintendo,
      'generic' => ControllerFamily.generic,
      _ => ControllerFamily.xbox,
    };
    if (mounted && (family != _family || (connected && _connectedFamily != family))) {
      setState(() {
        _family = family;
        if (connected) _connectedFamily = family;
      });
    }
  }

  Future<void> _nativeMessage(MethodCall call) async {
    if (call.method == 'physicalController') {
      final family = call.arguments;
      _setPhysicalController(family == true || family is String);
      if (family is String) _readFamily(family, connected: true);
      return;
    }
    if (call.method == 'reset') {
      _releaseAll();
      return;
    }
    if (call.method != 'button' || _suspended || !_foreground) return;
    final arguments = call.arguments;
    if (arguments is! Map || arguments['button'] is! String) return;
    final button = arguments['button'] as String;
    if (arguments['down'] == true && arguments['family'] is String) {
      _readFamily(arguments['family'], connected: _physicalController);
    }
    _button(
        '${arguments['source']}:$button', button, arguments['down'] == true);
  }

  void _button(String source, String physicalButton, bool down) {
    if (!down) {
      final released = _held.remove(source);
      if (released == 'view' || released == 'menu') {
        _overlayHold?.cancel();
        _overlayHold = null;
        if (!_held.containsValue('view') && !_held.containsValue('menu')) {
          _chordFired = false;
        }
      }
      if (released != null &&
          _repeats(released) &&
          !_held.containsValue(released)) {
        _repeat?.cancel();
        _repeat = null;
      }
      return;
    }
    final button = physicalButton == 'select'
        ? 'a'
        : _effectiveLayout.menuFaceButton(physicalButton);
    if (button == 'lt' || button == 'rt' || _held.containsKey(source)) return;
    _setInput(_InputKind.controller);
    final alreadyHeld = _held.containsValue(button);
    _held[source] = button;
    if (_toggleOverlay != null && (button == 'view' || button == 'menu')) {
      final device = source.substring(0, source.lastIndexOf(':') + 1);
      final other = button == 'view' ? 'menu' : 'view';
      if (!_chordFired && _held.containsKey('$device$other')) {
        _overlayHold = Timer(const Duration(milliseconds: 320), () {
          _overlayHold = null;
          _chordFired = true;
          _toggleOverlay?.call();
        });
      }
      return;
    }
    if (alreadyHeld) return;
    _repeatCount = 0;
    _press(button);
    if (!_repeats(button)) return;
    _repeat?.cancel();
    final sliderRepeat =
        _adjusting != null && (button == 'left' || button == 'right');
    _repeat = Timer(const Duration(milliseconds: 330), () {
      if (!_held.containsValue(button)) return;
      if (sliderRepeat && _adjusting == null) return;
      _repeatCount++;
      _press(button);
      _repeat = Timer.periodic(const Duration(milliseconds: 88), (_) {
        if (sliderRepeat && _adjusting == null) return;
        if (active.value && _held.containsValue(button)) {
          _repeatCount++;
          _press(button);
        }
      });
    });
  }

  bool _repeats(String button) =>
      _directions.containsKey(button);

  bool _invoke<T extends Intent>(BuildContext? focus, T intent) {
    if (focus == null || !focus.mounted) return false;
    final action = Actions.maybeFind<T>(focus, intent: intent);
    if (action == null || !action.isEnabled(intent)) return false;
    Actions.of(focus).invokeAction(action, intent, focus);
    return true;
  }

  void _press(String button) {
    if (_suspended || !_foreground || (_navigationLocked && button != 'b')) return;
    if (_toggleOverlay != null) {
      if (button == 'b' &&
          _invoke(FocusManager.instance.primaryFocus?.context,
              const DismissPlayerKeyboardIntent())) return;
      if (!_controlsOpen) return;
      if (button == 'b') {
        _toggleOverlay?.call();
        return;
      }
      if (button != 'a' && !_directions.containsKey(button)) return;
    }
    final node = FocusManager.instance.primaryFocus;
    final focus = node is FocusScopeNode
        ? node.traversalDescendants.firstOrNull?.context ?? node.context
        : node?.context;
    final field = _ControllerFieldScope.of(node?.context);
    final slider = _ControllerSliderScope.of(node?.context);
    if (field?.editing.hasPrimaryFocus == true) {
      if (button == 'b') field!.finishEditing();
      return;
    }
    if (button == 'b' && field?.navigation.hasPrimaryFocus == true) {
      final parent = _ControllerSliderState._byEditor[field!.editing];
      if (parent?.restoreRow() == true) return;
    }
    if (button == 'b' &&
        focus != null &&
        Actions.maybeFind<ControllerSearchReturnIntent>(focus) != null &&
        Actions.invoke(focus, const ControllerSearchReturnIntent()) == true) {
      return;
    }
    if (_adjusting case final adjusting?) {
      if (!adjusting.mounted || !adjusting.row.hasPrimaryFocus) {
        _endAdjustment();
      } else {
        switch (button) {
          case 'left':
          case 'right':
            final delta = button == 'left' ? -1 : 1;
            final multiplier = adjusting.widget.discrete
                ? 1
                : (1 + _repeatCount ~/ 4).clamp(1, 8);
            if (adjusting.widget.enabled)
              adjusting.widget.onAdjust(delta * multiplier);
            return;
          case 'a':
          case 'b':
            _endAdjustment();
            return;
          case 'x':
          case 'y':
            if (adjusting.focusManualField(button)) _endAdjustment();
            return;
          case 'up':
          case 'down':
            _endAdjustment();
          default:
            return;
        }
      }
    }
    if (slider != null && slider.row.hasPrimaryFocus && slider.widget.enabled) {
      if (button == 'a') {
        _adjusting = slider;
        _focusChanged();
        return;
      }
      if ((button == 'x' || button == 'y') && slider.focusManualField(button)) return;
    }
    if (_directions[button] case final direction?) {
      final move = ControllerGridMoveIntent(direction);
      if (focus != null &&
          Actions.maybeFind<ControllerGridMoveIntent>(focus, intent: move) !=
              null &&
          Actions.invoke(focus, move) == true) return;
      if (node == null) return;
      if (node is FocusScopeNode) {
        final first = node.traversalDescendants.firstOrNull;
        first?.requestFocus();
      } else {
        final moved = node.focusInDirection(direction);
        // Lazy grids only attach visible cells. Reach the next row at the edge.
        if (!moved &&
            (direction == TraversalDirection.up ||
                direction == TraversalDirection.down)) {
          _scroll(node, direction == TraversalDirection.up ? -.22 : .22);
        }
      }
      return;
    }
    if (_commands[button] case final command?) {
      _invoke(focus, ControllerCommandIntent(command));
      return;
    }
    switch (button) {
      case 'a':
        if (field?.navigation.hasPrimaryFocus == true) {
          field!.startEditing();
        } else {
          _invoke(focus, const ActivateIntent());
        }
      case 'b':
        if (!_invoke(focus, const DismissIntent())) {
          unawaited(widget.navigator.currentState?.maybePop());
        }
    }
  }

  void _endAdjustment() {
    _adjusting = null;
    _focusChanged();
  }

  void _scroll(FocusNode node, double fraction) {
    final focus = node.context;
    if (focus == null) return;
    final position = Scrollable.maybeOf(focus, axis: Axis.vertical)?.position;
    if (position == null || !position.hasContentDimensions) return;
    final next = (position.pixels + position.viewportDimension * fraction)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if (next == position.pixels) return;
    position.jumpTo(next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !active.value ||
          node.context == null ||
          !node.hasPrimaryFocus ||
          _suspended) return;
      node.focusInDirection(
          fraction < 0 ? TraversalDirection.up : TraversalDirection.down);
    });
  }

  void _focusChanged() {
    if (!active.value || _indicatorHidden || _retargetPending) return;
    _retargetPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _retargetPending = false;
      if (!mounted || !active.value || _indicatorHidden) return;
      final node = FocusManager.instance.primaryFocus;
      final surface = _surface.currentContext?.findRenderObject();
      final editing =
          _ControllerFieldScope.of(node?.context)?.editing.hasPrimaryFocus ==
              true;
      final adjusting = _adjusting;
      if (adjusting != null && (!adjusting.mounted || adjusting.row != node))
        _adjusting = null;
      final next = node == null || node is FocusScopeNode || editing
          ? null
          : _FocusTarget.of(node, track: _adjusting?.track);
      _ring.retarget(next, surface is RenderBox ? surface : null,
          reduced: MediaQuery.disableAnimationsOf(context),
          now: _clock.lastElapsedDuration ?? Duration.zero);
      _syncTicker();
      _repaint.value++;
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) => _ControllerState(
        active: active,
        family: _effectiveLayout.family!,
        faceShortcutFamily: _physicalController
            ? (_family == ControllerFamily.generic ? _layout?.family ?? _family : _family)
            : ControllerFamily.xbox,
        connectedFamily: _physicalController ? _connectedFamily : null,
        layout: _selectedLayout,
        effectiveLayout: _effectiveLayout,
        invertSwitchButtons: _invertSwitchButtons ?? true,
        setLayout: _setLayout,
        setInvertSwitchButtons: _setInvertSwitchButtons,
        physicalController: _physicalController,
        setFullscreenPlayer: _setFullscreenPlayer,
        setNavigationLocked: (locked) => _navigationLocked = locked,
        setSuspended: _setSuspended,
        hideIndicator: _hideIndicator,
        child: Listener(
          onPointerDown: (_) {
            if (!_controlsOpen) _setInput(_InputKind.pointer);
          },
          onPointerHover: (_) {
            if (!_controlsOpen) _setInput(_InputKind.pointer);
          },
          child: Stack(fit: StackFit.expand, children: [
            widget.child,
            IgnorePointer(
                child: RepaintBoundary(
                    key: const ValueKey('controller-focus-indicator'),
                    child: CustomPaint(
              key: _surface,
              painter: _FocusPainter(
                _ring,
                _clock,
                _repaint,
                light: Theme.of(context).brightness == Brightness.light,
                surface: () =>
                    _surface.currentContext?.findRenderObject() as RenderBox?,
              ),
            ))),
          ]),
        ),
      );
}

/// Defines the visible perimeter of a control without adding another focus node.
class ControllerFocusTarget extends StatefulWidget {
  const ControllerFocusTarget(
      {super.key,
      required this.child,
      this.radius = 8,
      this.color,
      this.inset = 0,
      this.shape,
      this.encloseRow = false,
      this.anchor,
      this.occluder,
      this.viewportInsets = EdgeInsets.zero});
  final Widget child;
  final GlobalKey? anchor;
  final EdgeInsets viewportInsets;
  final GlobalKey? occluder;
  final double radius;
  final double inset;
  final OutlinedBorder? shape;
  final Color? color;
  final bool encloseRow;
  @override
  State<ControllerFocusTarget> createState() => _ControllerFocusTargetState();
}

class _ControllerFocusTargetState extends State<ControllerFocusTarget> {
  final bounds = GlobalKey();

  @override
  Widget build(BuildContext context) => _FocusGeometry(
        bounds: widget.anchor ?? bounds,
        viewportInsets: widget.viewportInsets,
        occluder: widget.occluder,
        radius: widget.radius,
        color: widget.color,
        inset: widget.inset,
        shape: widget.shape,
        encloseRow: widget.encloseRow,
        child: KeyedSubtree(key: bounds, child: widget.child),
      );
}

class _FocusGeometry extends InheritedWidget {
  const _FocusGeometry(
      {required this.bounds,
      required this.viewportInsets,
      required this.occluder,
      required this.radius,
      required this.color,
      required this.inset,
      required this.shape,
      required this.encloseRow,
      required super.child});
  final GlobalKey bounds;
  final EdgeInsets viewportInsets;
  final GlobalKey? occluder;
  final double radius, inset;
  final OutlinedBorder? shape;
  final Color? color;
  final bool encloseRow;

  @override
  bool updateShouldNotify(_FocusGeometry oldWidget) =>
      viewportInsets != oldWidget.viewportInsets ||
      occluder != oldWidget.occluder ||
      radius != oldWidget.radius ||
      color != oldWidget.color ||
      inset != oldWidget.inset ||
      shape != oldWidget.shape ||
      encloseRow != oldWidget.encloseRow;
}

@visibleForTesting
RRect controllerComponentContour(
    Rect bounds, OutlinedBorder shape, TextDirection direction) {
  if (shape is CircleBorder) {
    bounds =
        Rect.fromCircle(center: bounds.center, radius: bounds.shortestSide / 2);
  }
  final radius = switch (shape) {
    final RoundedRectangleBorder border =>
      border.borderRadius.resolve(direction),
    _ => BorderRadius.circular(bounds.shortestSide / 2),
  };
  return radius.toRRect(bounds).scaleRadii();
}

@visibleForTesting
RRect controllerSegmentContour(Rect segment, Rect group, double gap) {
  final radius = Radius.circular(math.max(0, group.height / 2 + gap));
  final left = (segment.left - group.left).abs() < .5 ? radius : Radius.zero;
  final right = (segment.right - group.right).abs() < .5 ? radius : Radius.zero;
  final visible = Rect.fromLTRB(segment.left, group.top, segment.right, group.bottom);
  return RRect.fromRectAndCorners(visible.inflate(gap),
    topLeft: left, bottomLeft: left, topRight: right, bottomRight: right,
  ).scaleRadii();
}

class _SegmentedFocusGeometry {
  const _SegmentedFocusGeometry(this.group, this.padding);
  final RenderBox group;
  final EdgeInsets padding;

  static _SegmentedFocusGeometry? maybeOf(BuildContext context) {
    if (context.findAncestorWidgetOfExactType<TextButton>() == null) return null;
    _SegmentedFocusGeometry? result;
    context.visitAncestorElements((element) {
      final control = element.widget;
      if (control is! SegmentedButton) return true;
      if (control.direction != Axis.horizontal) return false;
      final render = element.findRenderObject();
      if (render is! RenderBox) return false;

      final theme = Theme.of(element);
      final style = SegmentedButtonTheme.of(element).style?.merge(control.style)
          ?? control.style;
      if ((style?.shape?.resolve({}) ?? const StadiumBorder()) is! StadiumBorder) {
        return false;
      }
      final tapTarget = style?.tapTargetSize ?? theme.materialTapTargetSize;
      final density = (style?.visualDensity ?? theme.visualDensity).baseSizeAdjustment.dy;
      final text = style?.textStyle?.resolve({}) ?? theme.textTheme.labelLarge;
      final contentPadding = style?.padding?.resolve({})?.vertical ?? 0;
      // Material's horizontal SegmentedButton paints inside its padded tap target.
      final buttonHeight = math.max(40 + density, (text?.fontSize ?? 20) + contentPadding + density * 2);
      final tapPadding = tapTarget == MaterialTapTargetSize.padded
          ? math.max(0.0, kMinInteractiveDimension + density - buttonHeight) / 2
          : 0.0;
      final exterior = control.expandedInsets ?? EdgeInsets.zero;
      result = _SegmentedFocusGeometry(
        render,
        exterior + EdgeInsets.symmetric(vertical: tapPadding),
      );
      return false;
    });
    return result;
  }

  Rect? bounds(RenderBox overlay) {
    if (!group.attached || !group.hasSize) return null;
    return padding.deflateRect(overlay.globalToLocal(group.localToGlobal(Offset.zero)) & group.size);
  }
}

class _FocusTarget {
  const _FocusTarget(this.node, this.geometry, this.shape, this.route,
      this.region, this.viewport, this.scrollPosition, this.direction, this.isTrack, this.segment);
  final FocusNode node;
  final _FocusGeometry? geometry;
  final OutlinedBorder shape;
  final ModalRoute<dynamic>? route;
  final RenderBox region;
  final RenderBox? viewport;
  final ScrollPosition? scrollPosition;
  final TextDirection direction;
  final bool isTrack;
  final _SegmentedFocusGeometry? segment;

  static _FocusTarget? of(FocusNode node, {GlobalKey? track}) {
    final context = node.context;
    if (context == null || !context.mounted || !node.canRequestFocus)
      return null;
    final geometry = context.getInheritedWidgetOfExactType<_FocusGeometry>();
    RenderBox? surface;
    OutlinedBorder? materialShape;
    if (geometry == null && track == null) {
      context.visitAncestorElements((element) {
        final material = element.widget;
        if (material is Material) {
          if (material.shape is OutlinedBorder ||
              material.borderRadius != null ||
              material.type == MaterialType.circle) {
            materialShape = switch (material.shape) {
              final OutlinedBorder border => border,
              _ when material.type == MaterialType.circle =>
                const CircleBorder(),
              _ => RoundedRectangleBorder(
                  borderRadius: material.borderRadius ?? BorderRadius.zero),
            };
            final render = element.findRenderObject();
            if (render is RenderBox) surface = render;
          }
          return false;
        }
        return true;
      });
    }
    final icon = context.findAncestorWidgetOfExactType<IconButton>();
    final shape = track != null
        ? const StadiumBorder()
        : geometry?.shape ??
            materialShape ??
            icon?.style?.shape?.resolve({}) ??
            (icon != null
                ? const CircleBorder()
                : RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(geometry?.radius ?? 10),
                  ));
    final region = surface ??
        (track?.currentContext ?? geometry?.bounds.currentContext ?? context)
            .findRenderObject();
    final scrollable = Scrollable.maybeOf(context, axis: Axis.vertical);
    final viewport = scrollable?.context.findRenderObject();
    return region is RenderBox
        ? _FocusTarget(
            node,
            geometry,
            shape,
            ModalRoute.of(context),
            region,
            viewport is RenderBox ? viewport : null,
            scrollable?.position,
            Directionality.of(context),
            track != null,
            track == null ? _SegmentedFocusGeometry.maybeOf(context) : null)
        : null;
  }

  ({RRect contour, Rect clip})? bounds(RenderBox overlay) {
    if (!node.canRequestFocus ||
        !region.attached ||
        !region.hasSize ||
        region.size.isEmpty) return null;
    final rect =
        overlay.globalToLocal(region.localToGlobal(Offset.zero)) & region.size;
    var clip = Offset.zero & overlay.size;
    final scroll = viewport;
    if (scroll != null && scroll.attached && scroll.hasSize) {
      clip = clip.intersect((geometry?.viewportInsets ?? EdgeInsets.zero)
          .deflateRect(
              overlay.globalToLocal(scroll.localToGlobal(Offset.zero)) &
                  scroll.size));
    }
    if (!clip.overlaps(rect)) return null;
    final inset = geometry?.inset ?? 0;
    var contour = controllerComponentContour(rect, shape, direction);
    final segmentGroup = segment?.bounds(overlay);
    if (segmentGroup != null && !segmentGroup.isEmpty) {
      final visible = Rect.fromLTRB(rect.left, segmentGroup.top, rect.right, segmentGroup.bottom);
      final clearance = math.min(
        math.min(visible.left - clip.left, clip.right - visible.right),
        math.min(visible.top - clip.top, clip.bottom - visible.bottom),
      );
      contour = controllerSegmentContour(rect, segmentGroup, (clearance - 1).clamp(-2.0, 2.0));
    } else if (isTrack) {
      final track = Rect.fromCenter(
          center: rect.center,
          width: rect.width - 8,
          height: math.min(28, rect.height));
      if (track.isEmpty) return null;
      contour = RRect.fromRectAndRadius(
          track, Radius.circular(track.shortestSide / 2));
    } else if (geometry?.encloseRow == true) {
      final row = Rect.fromLTRB(
          rect.left - 4, rect.top + inset, rect.right + 4, rect.bottom - inset);
      if (row.isEmpty) return null;
      contour = controllerComponentContour(row, shape, direction);
      clip = clip.intersect(
          Rect.fromLTRB(row.left - 4, rect.top, row.right + 4, rect.bottom));
    } else if (inset > 0) {
      if (rect.shortestSide <= inset * 2) return null;
      contour = contour.deflate(inset);
      clip = clip.intersect(rect);
    } else {
      final clearance = [
        rect.left - clip.left,
        clip.right - rect.right,
        rect.top - clip.top,
        clip.bottom - rect.bottom
      ].reduce(math.min);
      final offset = (clearance - 1).clamp(-2.0, 2.0);
      contour = contour.isRect
          ? RRect.fromRectAndRadius(contour.outerRect.inflate(offset), Radius.zero)
          : contour.inflate(offset);
    }
    return (contour: contour, clip: clip);
  }
}

class _FocusRing {
  _FocusTarget? target;
  RRect? last, from;
  double? lastScrollOffset, fromScrollOffset;
  bool fade = false, reduced = false;
  Duration transitionStart = Duration.zero;

  void clear() {
    target = null;
    last = null;
    from = null;
  }

  void retarget(_FocusTarget? next, RenderBox? surface,
      {required bool reduced, required Duration now}) {
    this.reduced = reduced;
    if (next?.node == target?.node && next?.region == target?.region) return;
    final previous = target;
    final bounds =
        surface != null && surface.hasSize ? next?.bounds(surface) : null;
    from = last;
    fromScrollOffset = previous?.scrollPosition == next?.scrollPosition
        ? lastScrollOffset : null;
    fade = previous?.route != next?.route ||
        from == null ||
        bounds == null ||
        (previous?.viewport != next?.viewport &&
            (from!.center - bounds.contour.center).distance > 220);
    target = next;
    if (next == null) last = null;
    transitionStart = now;
  }
}

class _FocusPainter extends CustomPainter {
  _FocusPainter(this.ring, this.clock, Listenable changes,
      {required this.light, required this.surface})
      : super(repaint: Listenable.merge([clock, changes]));
  final _FocusRing ring;
  final AnimationController clock;
  final bool light;
  final RenderBox? Function() surface;

  @override
  void paint(Canvas canvas, Size size) {
    final overlay = surface();
    if (overlay == null || !overlay.attached) return;
    final focused = ring.target;
    final target = focused?.bounds(overlay);
    if (focused == null || target == null) return;
    final scrollOffset = focused.scrollPosition?.pixels;
    var contour = target.contour;
    var alpha = 1.0;
    if (!ring.reduced) {
      final now = clock.lastElapsedDuration ?? ring.transitionStart;
      final t = ((now - ring.transitionStart).inMicroseconds /
              ControllerNavigation.focusMoveDuration.inMicroseconds)
          .clamp(0.0, 1.0)
          .toDouble();
      if (ring.fade) {
        if (ring.from != null && t < .35) {
          contour = ring.from!;
          alpha = 1 - t / .35;
        } else {
          alpha = ((t - (ring.from == null ? 0 : .35)) /
                  (ring.from == null ? 1 : .65))
              .clamp(0.0, 1.0);
        }
      } else {
        final move = Curves.easeOutCubic.transform(t);
        var from = ring.from!;
        if (scrollOffset != null && ring.fromScrollOffset != null) {
          // Interpolate in scroll content coordinates, then paint in the viewport.
          from = from.shift(Offset(0, ring.fromScrollOffset! - scrollOffset));
        }
        contour = RRect.lerp(from, contour, move)!;
      }
    }
    ring.last = contour;
    ring.lastScrollOffset = scrollOffset;
    final line = Path()..addRRect(contour);
    final color = focused.node.context?.getInheritedWidgetOfExactType<_FocusGeometry>()?.color ??
        (light ? const Color(0xff273142) : const Color(0xffe9eef9));
    final inset = focused.geometry?.inset ?? 0;
    canvas.save();
    canvas.clipRect(target.clip);
    final block = focused.geometry?.occluder?.currentContext?.findRenderObject();
    if (block is RenderBox && block.attached && block.hasSize) {
      canvas.clipRect(
        overlay.globalToLocal(block.localToGlobal(Offset.zero)) & block.size,
        clipOp: ClipOp.difference,
      );
    }
    if (inset > 0)
      canvas.drawPath(
          line, Paint()..color = color.withValues(alpha: alpha * .06));
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    if (!ring.reduced) {
      canvas.drawPath(
          line,
          pen
            ..strokeWidth = 10
            ..color = color.withValues(alpha: alpha * (light ? .025 : .04)));
      canvas.drawPath(
          line,
          pen
            ..strokeWidth = 6
            ..color = color.withValues(alpha: alpha * (light ? .04 : .07)));
    }
    canvas.drawPath(
        line,
        pen
          ..strokeWidth = 2
          ..color = color.withValues(alpha: alpha * .7));
    if (!ring.reduced) {
      final perimeter = line.computeMetrics().first;
      final length = perimeter.length;
      paintPerimeterLight(canvas, perimeter, color,
        start: (clock.value - .04) * length, span: .28 * length,
        fadeLength: .04 * length, alpha: alpha, light: light);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FocusPainter oldDelegate) => light != oldDelegate.light;
}

/// Monochrome shortcut annotation. It does not consume pointer or focus input.
class ControllerPromptGlyph extends StatelessWidget {
  const ControllerPromptGlyph({
    super.key,
    required this.family,
    required this.button,
    required this.width,
    required this.height,
    required this.color,
  });

  final ControllerFamily family;
  final String button;
  final double width, height;
  final Color color;

  String get assetName {
    final key = button.toLowerCase();
    final (prefix, glyph) = switch (family) {
      ControllerFamily.playStation => ('ps', switch (key) {
        'a' => 'cross',
        'b' => 'circle',
        'x' => 'square',
        'y' => 'triangle',
        _ => key,
      }),
      ControllerFamily.nintendo => ('switch', switch (key) {
        'a' => 'b',
        'b' => 'a',
        'x' => 'y',
        'y' => 'x',
        _ => key,
      }),
      _ => ('xbox', key),
    };
    return 'assets/controller_prompts/${prefix}_$glyph.svg';
  }

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    assetName,
    width: width,
    height: height,
    colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    excludeFromSemantics: true,
  );
}

class ControllerHint extends StatelessWidget {
  const ControllerHint(this.letter, {super.key});
  final String letter;

  static double widthOf(String letter) => letter == 'LB' || letter == 'RB' ? 24 : 16;

  @override
  Widget build(BuildContext context) {
    // Search and Hosts keep their face-button positions when gameplay is remapped.
    final family = switch (letter) {
      'A' || 'B' || 'X' || 'Y' => ControllerNavigation.faceShortcutFamilyOf(context),
      _ => ControllerNavigation.familyOf(context),
    };
    final button = ControllerNavigation.effectiveLayoutOf(context)
        .menuFaceButton(letter.toLowerCase());
    return ControllerPromptGlyph(
      family: family,
      button: button,
      width: widthOf(letter),
      height: 16,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
  }
}

/// Reserves the badge's space before revealing it and hides it before shrinking.
class ControllerHintReveal extends StatefulWidget {
  const ControllerHintReveal(this.shortcut, {
    super.key,
    required this.visible,
    this.expand = true,
    this.padding = EdgeInsets.zero,
  });

  final String shortcut;
  final bool visible, expand;
  final EdgeInsetsGeometry padding;

  @override
  State<ControllerHintReveal> createState() => _ControllerHintRevealState();
}

class _ControllerHintRevealState extends State<ControllerHintReveal>
    with SingleTickerProviderStateMixin {
  static const _move = 150;
  static const _fade = 90;
  late final _progress = AnimationController(vsync: this);
  bool _reduceMotion = false;

  double get _fadeStart => widget.expand ? _move / (_move + _fade) : 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _update();
  }

  @override
  void didUpdateWidget(ControllerHintReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible != widget.visible || oldWidget.expand != widget.expand) {
      _update();
    }
  }

  void _update() {
    if (_reduceMotion) {
      _progress.value = widget.visible ? 1 : 0;
    } else if (widget.visible) {
      _progress.duration = Duration(milliseconds: (widget.expand ? _move : 0) + _fade);
      _progress.forward();
    } else if (widget.expand && _progress.value > 0) {
      final start = _progress.value.clamp(0.0, _fadeStart);
      _progress.value = start;
      _progress.animateBack(0,
          duration: Duration(milliseconds: (_move * start / _fadeStart).round()));
    } else {
      _progress.value = 0;
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _progress,
    builder: (context, _) {
      final progress = _progress.value;
      final width = widget.expand
          ? Curves.easeOutCubic.transform((progress / _fadeStart).clamp(0.0, 1.0))
          : 1.0;
      final opacity = widget.visible
          ? ((progress - _fadeStart) / (1 - _fadeStart)).clamp(0.0, 1.0)
          : 0.0;
      return SizedBox(
        width: (ControllerHint.widthOf(widget.shortcut) + widget.padding.horizontal) * width,
        height: 16 + widget.padding.vertical,
        child: opacity > 0
            ? Padding(
                padding: widget.padding,
                child: Opacity(opacity: opacity, child: ControllerHint(widget.shortcut)),
              )
            : null,
      );
    },
  );
}

/// Tracks pointer hover alongside controller focus for a shortcut's control.
class ControllerHintTarget extends StatefulWidget {
  const ControllerHintTarget({super.key, this.focusNode, required this.builder});

  final FocusNode? focusNode;
  final Widget Function(BuildContext context, bool highlighted) builder;

  @override
  State<ControllerHintTarget> createState() => _ControllerHintTargetState();
}

class _ControllerHintTargetState extends State<ControllerHintTarget> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onHover: (_) {
      if (!_hovered) setState(() => _hovered = true);
    },
    onExit: (_) {
      if (_hovered) setState(() => _hovered = false);
    },
    child: switch (widget.focusNode) {
      final focus? => ListenableBuilder(
            listenable: focus,
            builder: (context, _) => widget.builder(context, _hovered || focus.hasFocus),
          ),
      null => widget.builder(context, _hovered),
    },
  );
}

/// The navigable field and the editable are separate focus targets.
class ControllerTextField extends StatefulWidget {
  const ControllerTextField({
    super.key,
    this.fieldKey,
    required this.controller,
    this.focusNode,
    this.enabled = true,
    this.autofocus = false,
    this.obscureText = false,
    this.autocorrect = true,
    this.enableSuggestions = true,
    this.style,
    this.keyboardType,
    this.inputFormatters,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
    this.onControllerDismiss,
    this.unfocusOnKeyboardDismiss = false,
    this.decoration = const InputDecoration(),
    this.scrollPadding = const EdgeInsets.all(20),
    this.shortcut,
    this.shortcutEnabled = true,
  });

  final Key? fieldKey;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final bool enabled, autofocus, obscureText, autocorrect, enableSuggestions;
  final bool unfocusOnKeyboardDismiss;
  final TextStyle? style;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged, onSubmitted;
  final VoidCallback? onControllerDismiss;
  final InputDecoration decoration;
  final EdgeInsets scrollPadding;
  final String? shortcut;
  final bool shortcutEnabled;

  static final _fields = Expando<_ControllerTextFieldState>();

  static bool hasNavigationFocus(FocusNode editor) =>
      _fields[editor]?.navigation.hasFocus ?? false;

  static bool focusForNavigation(FocusNode editor, {bool reveal = true}) {
    final field = _fields[editor];
    if (field == null || !field.mounted || !field.widget.enabled) return false;
    if (!editor.hasPrimaryFocus) {
      field.navigation.requestFocus();
      if (reveal)
        Scrollable.ensureVisible(field.context,
            alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
    }
    return true;
  }

  @override
  State<ControllerTextField> createState() => _ControllerTextFieldState();
}

class _ControllerTextFieldState extends State<ControllerTextField> {
  final navigation = FocusNode(debugLabel: 'Text field navigation');
  final _ownedEditor = FocusNode(debugLabel: 'Text editor');
  bool _wasEditing = false;
  bool _controllerEditing = false;
  bool _needsActivation = false;
  FocusNode get editing => widget.focusNode ?? _ownedEditor;

  @override
  void initState() {
    super.initState();
    _register();
  }

  @override
  void didUpdateWidget(ControllerTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.focusNode ?? _ownedEditor;
    if (previous != editing) {
      _unregister(previous);
      _register();
    }
  }

  void _register() {
    ControllerTextField._fields[editing] = this;
    editing.skipTraversal = true;
    editing.addListener(_editChanged);
  }

  void _unregister(FocusNode editor) {
    if (ControllerTextField._fields[editor] == this)
      ControllerTextField._fields[editor] = null;
    editor.removeListener(_editChanged);
  }

  void _update() {
    if (mounted) setState(() {});
  }

  void _editChanged() {
    final focused = editing.hasPrimaryFocus;
    if (!focused && _wasEditing && _controllerEditing) {
      // A route can remember its last editor. Prevent restoration from reattaching the IME.
      _needsActivation = true;
      _controllerEditing = false;
      editing.canRequestFocus = false;
    }
    _wasEditing = focused;
    _update();
  }

  void _allowEditing() {
    if (_needsActivation && widget.enabled) {
      _needsActivation = false;
      editing.canRequestFocus = true;
      _update();
    }
  }

  void startEditing() {
    if (!widget.enabled) return;
    _allowEditing();
    _controllerEditing = context
            .getInheritedWidgetOfExactType<_ControllerState>()
            ?.notifier
            ?.value ==
        true;
    editing.requestFocus();
  }

  void _editNext() {
    widget.controller.clearComposing();
    navigation.nextFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _ControllerFieldScope.editFocusedField();
    });
  }

  void finishEditing() {
    widget.onControllerDismiss?.call();
    editing.unfocus();
    if (_ControllerSliderState._byEditor[editing]?.restoreRow() != true &&
        navigation.canRequestFocus) navigation.requestFocus();
    unawaited(SystemChannels.textInput.invokeMethod<void>('TextInput.hide'));
  }

  @override
  void dispose() {
    _unregister(editing);
    navigation.dispose();
    _ownedEditor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = ControllerNavigation.activeOf(context);
    final shortcut = widget.shortcut;
    final showHint =
        active && !navigation.hasFocus && !editing.hasFocus && widget.enabled;
    final slider = _ControllerSliderState._byEditor[editing];
    final sliderRow = slider?.row;
    final decoration = widget.decoration;
    final border = decoration.enabledBorder ??
        decoration.border ??
        Theme.of(context).inputDecorationTheme.enabledBorder ??
        Theme.of(context).inputDecorationTheme.border;
    final hasInlineHint = slider == null && shortcut == 'Y';
    Widget buildInput(bool hovered) => Listener(
        onPointerDown: (_) => _allowEditing(),
        child: TextField(
          key: widget.fieldKey,
          controller: widget.controller,
          focusNode: editing,
          enabled: widget.enabled,
          canRequestFocus: !_needsActivation,
          autofocus: widget.autofocus && !active,
          obscureText: widget.obscureText,
          autocorrect: widget.autocorrect,
          enableSuggestions: widget.enableSuggestions,
          style: widget.style,
          keyboardType: widget.keyboardType,
          inputFormatters: widget.inputFormatters,
          textInputAction: widget.textInputAction,
          onChanged: widget.onChanged,
          onSubmitted: (value) {
            widget.onSubmitted?.call(value);
            if (active && (_controllerEditing || _needsActivation) &&
                slider?.restoreRow() == true) {
              unawaited(SystemChannels.textInput.invokeMethod<void>('TextInput.hide'));
            }
          },
          onEditingComplete:
              widget.textInputAction == TextInputAction.next ? _editNext : null,
          scrollPadding: widget.scrollPadding,
          decoration: hasInlineHint && decoration.suffixIcon == null
              ? decoration.copyWith(
                  suffixIconConstraints: const BoxConstraints.tightFor(height: 36),
                  suffixIcon: ControllerHintReveal('Y',
                    visible: showHint && widget.shortcutEnabled && !hovered,
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
                  ),
                )
              : decoration,
        ));
    final input = hasInlineHint
        ? ControllerHintTarget(builder: (_, hovered) => buildInput(hovered))
        : buildInput(false);
    return _ControllerFieldScope(
      field: this,
      child: ControllerFocusTarget(
        shape: border is OutlineInputBorder
            ? RoundedRectangleBorder(borderRadius: border.borderRadius)
            : null,
        radius: 12,
        child: Actions(
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
              startEditing();
              return null;
            }),
          },
          child: Focus(
            focusNode: navigation,
            canRequestFocus: widget.enabled ||
                (slider?.widget.enabled == true && navigation.hasPrimaryFocus),
            skipTraversal: active && slider != null,
            onFocusChange: (_) => _update(),
            child: slider != null && shortcut != null
                ? LayoutBuilder(builder: (context, limits) {
                    return ListenableBuilder(
                      listenable:
                          Listenable.merge([widget.controller, sliderRow]),
                      child: input,
                      builder: (context, child) {
                        final painter = TextPainter(
                          text: TextSpan(
                              text: widget.controller.text,
                              style: widget.style ??
                                  DefaultTextStyle.of(context).style),
                          textDirection: Directionality.of(context),
                          textScaler: MediaQuery.textScalerOf(context),
                        )..layout();
                        final fits = painter.width + 46 <= limits.maxWidth;
                        painter.dispose();
                        return Stack(
                            alignment: AlignmentDirectional.centerEnd,
                            children: [
                              child!,
                              if (fits &&
                                  showHint &&
                                  widget.shortcutEnabled &&
                                  sliderRow?.hasPrimaryFocus == true)
                                PositionedDirectional(
                                    end: 8,
                                    child: IgnorePointer(
                                        child: ExcludeSemantics(
                                            child: ControllerHint(shortcut)))),
                            ]);
                      },
                    );
                  })
                : input,
          ),
        ),
      ),
    );
  }
}

class _ControllerFieldScope extends InheritedWidget {
  const _ControllerFieldScope({required this.field, required super.child});
  final _ControllerTextFieldState field;

  static _ControllerTextFieldState? of(BuildContext? context) =>
      context?.getInheritedWidgetOfExactType<_ControllerFieldScope>()?.field;

  static void editFocusedField() {
    final node = FocusManager.instance.primaryFocus;
    final field = of(node?.context);
    if (field?.navigation == node) field?.startEditing();
  }

  @override
  bool updateShouldNotify(_ControllerFieldScope oldWidget) =>
      field != oldWidget.field;
}

/// Gives a slider one navigation row, with a separate painted adjustment target.
class ControllerSlider extends StatefulWidget {
  const ControllerSlider(
      {super.key,
      required this.enabled,
      required this.onAdjust,
      required this.builder,
      this.manualField,
      this.secondaryManualField,
      this.discrete = false});
  final bool enabled, discrete;
  final ValueChanged<int> onAdjust;
  final Widget Function(BuildContext context, GlobalKey track) builder;
  final FocusNode? manualField, secondaryManualField;

  @override
  State<ControllerSlider> createState() => _ControllerSliderState();
}

class _ControllerSliderState extends State<ControllerSlider> {
  final row = FocusNode(debugLabel: 'Slider navigation');
  final track = GlobalKey();

  static final _byEditor = Expando<_ControllerSliderState>();

  @override
  void initState() {
    super.initState();
    _registerEditors();
  }

  @override
  void didUpdateWidget(ControllerSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    _removeEditor(oldWidget.manualField);
    _removeEditor(oldWidget.secondaryManualField);
    _registerEditors();
  }

  void _registerEditors() {
    if (widget.manualField case final field?) _byEditor[field] = this;
    if (widget.secondaryManualField case final field?) _byEditor[field] = this;
  }

  void _removeEditor(FocusNode? field) {
    if (field != null && _byEditor[field] == this) _byEditor[field] = null;
  }

  bool restoreRow() {
    if (!mounted || !row.canRequestFocus) return false;
    row.requestFocus();
    return true;
  }

  bool focusManualField(String button) {
    final field = button == 'y' ? widget.secondaryManualField : widget.manualField;
    return field != null && ControllerTextField.focusForNavigation(field);
  }

  @override
  void dispose() {
    _removeEditor(widget.manualField);
    _removeEditor(widget.secondaryManualField);
    row.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ControllerSliderScope(
        slider: this,
        child: ControllerFocusTarget(
            inset: 4,
            encloseRow: true,
            child: Focus(
                focusNode: row,
                canRequestFocus: widget.enabled,
                skipTraversal: !ControllerNavigation.activeOf(context),
                includeSemantics: false,
                child: widget.builder(context, track))),
      );
}

class _ControllerSliderScope extends InheritedWidget {
  const _ControllerSliderScope({required this.slider, required super.child});
  final _ControllerSliderState slider;

  static _ControllerSliderState? of(BuildContext? context) =>
      context?.getInheritedWidgetOfExactType<_ControllerSliderScope>()?.slider;

  @override
  bool updateShouldNotify(_ControllerSliderScope oldWidget) =>
      slider != oldWidget.slider;
}

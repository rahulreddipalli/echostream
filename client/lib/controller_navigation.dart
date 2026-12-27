import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum _InputKind { pointer, keyboard, controller }

enum ControllerCommand {
  search,
  favourite,
  previousSection,
  nextSection,
  settings
}

class ControllerCommandIntent extends Intent {
  const ControllerCommandIntent(this.command);
  final ControllerCommand command;
}

class ControllerAdjustIntent extends Intent {
  const ControllerAdjustIntent(this.delta);
  final int delta;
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
    required this.setSuspended,
    required super.child,
  }) : super(notifier: active);

  final ValueChanged<bool> setSuspended;
}

class _ControllerNavigationState extends State<ControllerNavigation>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _channel = MethodChannel('nightshift/controller');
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
    LogicalKeyboardKey.gameButtonMode: 'menu',
  };
  static const _directions = {
    'up': TraversalDirection.up,
    'down': TraversalDirection.down,
    'left': TraversalDirection.left,
    'right': TraversalDirection.right,
  };
  static const _commands = {
    'y': ControllerCommand.search,
    'x': ControllerCommand.favourite,
    'lb': ControllerCommand.previousSection,
    'rb': ControllerCommand.nextSection,
    'menu': ControllerCommand.settings,
  };

  final active = ValueNotifier(false);
  final _repaint = ValueNotifier(0);
  final _surface = GlobalKey();
  final _ring = _FocusRing();
  final _held = <String, String>{};
  late final _clock = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2800));
  Timer? _repeat;
  _InputKind _input = _InputKind.pointer;
  bool _foreground = true, _suspended = false, _retargetPending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_key);
    FocusManager.instance.addListener(_focusChanged);
    _channel.setMethodCallHandler(_nativeMessage);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _ring.reduced = MediaQuery.disableAnimationsOf(context);
    _syncTicker();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground) _releaseAll();
    _updateVisibility();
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

  void _setSuspended(bool value) {
    if (_suspended == value) return;
    _suspended = value;
    if (value) {
      _releaseAll();
      // Clear controller mode when returning from a separate playback surface.
      _input = _InputKind.pointer;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateVisibility();
    });
  }

  void _setInput(_InputKind kind) {
    if (_input == kind) return;
    _input = kind;
    if (kind != _InputKind.controller) _releaseAll();
    _updateVisibility();
  }

  void _releaseAll() {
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
        _ring.target != null &&
        !MediaQuery.disableAnimationsOf(context)) {
      if (!_clock.isAnimating) _clock.repeat();
    } else {
      _clock.stop();
    }
  }

  bool _key(KeyEvent event) {
    final button = _logical[event.logicalKey];
    if (button == null) {
      if (event is KeyDownEvent) _setInput(_InputKind.keyboard);
      return false;
    }
    if (_suspended || !_foreground) return false;
    if (event is! KeyRepeatEvent)
      _button('logical:$button', button, event is KeyDownEvent);
    return true;
  }

  Future<void> _nativeMessage(MethodCall call) async {
    if (call.method == 'reset') {
      _releaseAll();
      return;
    }
    if (call.method != 'button' || _suspended || !_foreground) return;
    final arguments = call.arguments;
    if (arguments is! Map || arguments['button'] is! String) return;
    final button = arguments['button'] as String;
    _button(
        '${arguments['source']}:$button', button, arguments['down'] == true);
  }

  void _button(String source, String button, bool down) {
    if (!down) {
      final released = _held.remove(source);
      if (released != null &&
          _repeats(released) &&
          !_held.containsValue(released)) {
        _repeat?.cancel();
        _repeat = null;
      }
      return;
    }
    if (_held.containsKey(source)) return;
    _setInput(_InputKind.controller);
    final alreadyHeld = _held.containsValue(button);
    _held[source] = button;
    if (alreadyHeld) return;
    _press(button);
    if (!_repeats(button)) return;
    _repeat?.cancel();
    _repeat = Timer(const Duration(milliseconds: 330), () {
      if (!_held.containsValue(button)) return;
      _press(button);
      _repeat = Timer.periodic(const Duration(milliseconds: 88), (_) {
        if (active.value && _held.containsValue(button)) _press(button);
      });
    });
  }

  bool _repeats(String button) =>
      _directions.containsKey(button) || button == 'lt' || button == 'rt';

  bool _invoke<T extends Intent>(BuildContext? focus, T intent) {
    if (focus == null || !focus.mounted) return false;
    final action = Actions.maybeFind<T>(focus, intent: intent);
    if (action == null || !action.isEnabled(intent)) return false;
    Actions.of(focus).invokeAction(action, intent, focus);
    return true;
  }

  void _press(String button) {
    if (_suspended || !_foreground) return;
    final node = FocusManager.instance.primaryFocus;
    final focus = node is FocusScopeNode
        ? node.traversalDescendants.firstOrNull?.context ?? node.context
        : node?.context;
    if (_directions[button] case final direction?) {
      if (direction == TraversalDirection.left ||
          direction == TraversalDirection.right) {
        if (_invoke(
            focus,
            ControllerAdjustIntent(
                direction == TraversalDirection.left ? -1 : 1))) return;
      }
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
        _invoke(focus, const ActivateIntent());
      case 'b':
        if (!_invoke(focus, const DismissIntent())) {
          unawaited(widget.navigator.currentState?.maybePop());
        }
      case 'lt':
      case 'rt':
        if (node != null) _scroll(node, button == 'lt' ? -.5 : .5);
    }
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
      if (!mounted || !active.value || node.context == null) return;
      node.focusInDirection(
          fraction < 0 ? TraversalDirection.up : TraversalDirection.down);
    });
  }

  void _focusChanged() {
    if (!active.value || _retargetPending) return;
    _retargetPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _retargetPending = false;
      if (!mounted || !active.value) return;
      final node = FocusManager.instance.primaryFocus;
      final surface = _surface.currentContext?.findRenderObject();
      final next =
          node == null || node is FocusScopeNode ? null : _FocusTarget.of(node);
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
        setSuspended: _setSuspended,
        child: Listener(
          onPointerDown: (_) => _setInput(_InputKind.pointer),
          onPointerHover: (_) => _setInput(_InputKind.pointer),
          child: Stack(fit: StackFit.expand, children: [
            widget.child,
            IgnorePointer(
                child: RepaintBoundary(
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
      this.inset = 0,
      this.anchor});
  final Widget child;
  final GlobalKey? anchor;
  final double radius;
  final double inset;
  @override
  State<ControllerFocusTarget> createState() => _ControllerFocusTargetState();
}

class _ControllerFocusTargetState extends State<ControllerFocusTarget> {
  final bounds = GlobalKey();

  @override
  Widget build(BuildContext context) => _FocusGeometry(
        bounds: widget.anchor ?? bounds,
        radius: widget.radius,
        inset: widget.inset,
        child: KeyedSubtree(key: bounds, child: widget.child),
      );
}

class _FocusGeometry extends InheritedWidget {
  const _FocusGeometry(
      {required this.bounds,
      required this.radius,
      required this.inset,
      required super.child});
  final GlobalKey bounds;
  final double radius, inset;

  @override
  bool updateShouldNotify(_FocusGeometry oldWidget) =>
      radius != oldWidget.radius || inset != oldWidget.inset;
}

class _FocusTarget {
  const _FocusTarget(
      this.node, this.geometry, this.radius, this.route, this.region);
  final FocusNode node;
  final _FocusGeometry? geometry;
  final double radius;
  final ModalRoute<dynamic>? route;
  final RenderBox region;

  static _FocusTarget? of(FocusNode node) {
    final context = node.context;
    if (context == null || !context.mounted || !node.canRequestFocus)
      return null;
    final geometry = context.getInheritedWidgetOfExactType<_FocusGeometry>();
    final radius = geometry?.radius ??
        switch ((
          context.findAncestorWidgetOfExactType<IconButton>(),
          context.findAncestorWidgetOfExactType<TextField>(),
        )) {
          (final IconButton _, _) => 24.0,
          (_, final TextField _) => 12.0,
          _ => 10.0,
        };
    final region =
        (geometry?.bounds.currentContext ?? context).findRenderObject();
    return region is RenderBox
        ? _FocusTarget(node, geometry, radius, ModalRoute.of(context), region)
        : null;
  }

  ({Rect rect, Rect clip, double radius})? bounds(RenderBox overlay) {
    if (!node.canRequestFocus ||
        !region.attached ||
        !region.hasSize ||
        region.size.isEmpty) return null;
    final offset = region.localToGlobal(Offset.zero, ancestor: null);
    final clip = overlay.globalToLocal(offset) & region.size;
    final inset = geometry?.inset ?? 0;
    final rect = inset > 0 ? clip.deflate(inset) : clip.inflate(2);
    final view = Offset.zero & overlay.size;
    if (!view.overlaps(clip) || rect.isEmpty) return null;
    return (
      rect: rect,
      clip: inset > 0 ? clip : view,
      radius: radius + (inset == 0 ? 2 : 0)
    );
  }
}

class _FocusRing {
  _FocusTarget? target;
  Rect? last, from;
  double previousRadius = 8, fromRadius = 8;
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
    if (next?.node == target?.node) return;
    final previous = target;
    final bounds =
        surface != null && surface.hasSize ? next?.bounds(surface) : null;
    from = last;
    fromRadius = previousRadius;
    fade = previous?.route != next?.route ||
        from == null ||
        bounds == null ||
        (from!.center - bounds.rect.center).distance > 220;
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
    final target = ring.target?.bounds(overlay);
    if (target == null) return;
    var rect = target.rect;
    var radius = target.radius;
    var alpha = 1.0;
    if (!ring.reduced) {
      final now = clock.lastElapsedDuration ?? ring.transitionStart;
      final t = ((now - ring.transitionStart).inMicroseconds / 115000)
          .clamp(0.0, 1.0)
          .toDouble();
      if (ring.fade) {
        if (ring.from != null && t < .35) {
          rect = ring.from!;
          radius = ring.fromRadius;
          alpha = 1 - t / .35;
        } else {
          alpha = ((t - (ring.from == null ? 0 : .35)) /
                  (ring.from == null ? 1 : .65))
              .clamp(0.0, 1.0);
        }
      } else {
        final move = Curves.easeOutCubic.transform(t);
        rect = Rect.lerp(ring.from, rect, move)!;
        radius = ring.fromRadius + (radius - ring.fromRadius) * move;
      }
    }
    ring.last = rect;
    ring.previousRadius = radius;
    final line = Path()
      ..addRRect(RRect.fromRectAndRadius(
          rect, Radius.circular(math.min(radius, rect.shortestSide / 2))));
    final color = light ? const Color(0xff273142) : const Color(0xffe9eef9);
    final inset = ring.target!.geometry?.inset ?? 0;
    canvas.save();
    canvas.clipRect(target.clip);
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
      final start = perimeter.length * clock.value;
      final end = start + perimeter.length * .2;
      final highlight =
          perimeter.extractPath(start, math.min(end, perimeter.length));
      if (end > perimeter.length) {
        highlight.addPath(
            perimeter.extractPath(0, end - perimeter.length), Offset.zero);
      }
      canvas.drawPath(
          highlight,
          pen
            ..strokeWidth = 4
            ..color = color.withValues(alpha: alpha * (light ? .13 : .18)));
      canvas.drawPath(
          highlight,
          pen
            ..strokeWidth = 2
            ..color = color.withValues(alpha: alpha));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FocusPainter oldDelegate) => light != oldDelegate.light;
}

/// Monochrome shortcut annotation. It does not consume pointer or focus input.
class ControllerHint extends StatelessWidget {
  const ControllerHint(this.letter, {super.key});
  final String letter;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return SizedBox.square(
        dimension: 16,
        child: DecoratedBox(
          decoration: BoxDecoration(
              shape: BoxShape.circle, border: Border.all(color: color)),
          child: Center(
              child: Text(letter,
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                      color: color,
                      fontSize: 10,
                      height: 1,
                      fontWeight: FontWeight.w600))),
        ));
  }
}

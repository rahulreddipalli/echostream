import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart'
    show BoxParentData, PaintingContext, RenderObjectVisitor, RenderShiftedBox;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'controller_navigation.dart';
import 'echo_material.dart';
import 'settings_components.dart';
import 'stream_resolution.dart';
import 'touch_controller_settings.dart';

typedef PlayerInput = void Function(String type, [Map<String, Object> values]);

enum _TouchMode {
  mouseTouchpad('Touchpad', Icons.laptop_outlined,
      'Mouse touchpad', 'Swipe to move the pointer. Tap to click.'),
  directTouch('Touchscreen', Icons.pan_tool_alt_outlined,
      'Direct touch', 'Tap to click. Hold to right-click.'),
  disabled('Touch mouse disabled', Icons.mouse_outlined, 'Touch mouse off', ''),
  ds4Touchpad('DS4 touchpad', Icons.touch_app_outlined,
      'DS4 touchpad', 'Swipe inside the outline. Tap to click.');

  const _TouchMode(this.tooltip, this.icon, this.title, this.hint);
  final String tooltip, title, hint;
  final IconData icon;
}

/// Input and playback controls shared by the demo and the embedded player.
class PreviewControls extends StatefulWidget {
  const PreviewControls({
    super.key,
    required this.aspectRatio,
    required this.onMinimise,
    this.physicalController = false,
    this.controllerOpen = false,
    this.safeInsets = EdgeInsets.zero,
    this.videoBounds,
    this.showMinimise = true,
    this.showShortcutHint = true,
    this.sendInput,
    this.keyboardRequests,
    this.onKeyboardFocus,
    this.touchController,
    this.controllerPosture,
    this.dualShock4 = false,
    this.onCloseControllerOverlay,
    this.controllerMouseExitRevision = 0,
    this.activeWindowHint,
  });

  static const cell = 72.0;
  static const clearance = 4.0;
  final double aspectRatio;
  final VoidCallback onMinimise;
  final bool physicalController, controllerOpen;
  final EdgeInsets safeInsets;
  final Rect Function(Size)? videoBounds;
  final bool showMinimise, showShortcutHint;
  final PlayerInput? sendInput;
  final ValueListenable<int>? keyboardRequests;
  final ValueChanged<bool>? onKeyboardFocus;
  final TouchControllerSettings? touchController;
  final DisplayPosture? controllerPosture;
  final bool dualShock4;
  final VoidCallback? onCloseControllerOverlay;
  final int controllerMouseExitRevision;
  final (int, String)? activeWindowHint;

  @override
  State<PreviewControls> createState() => _PreviewControlsState();
}

class _PreviewControlsState extends State<PreviewControls> {
  final _pointers = <int>{};
  final _keyboard = FocusNode(skipTraversal: true);
  final _keyboardButton = FocusNode();
  final _text = TextEditingController();
  final _minimise = FocusNode();
  Timer? _hide, _hideHint;
  bool _visible = false, _gamepad = false, _controllerMouse = false, _hintVisible = false;
  bool _hintControllerMouse = false;
  _TouchMode? _hintTouchMode;
  String? _windowHint;
  Offset? _dragCenter;
  _TouchMode _mode = _TouchMode.mouseTouchpad;
  Offset _preferred = const Offset(1, 1);
  static const _keyMarker = '\u200b';

  @override
  void initState() {
    super.initState();
    if (widget.sendInput != null) _text.text = _keyMarker;
    _keyboard.addListener(_reportKeyboard);
    widget.keyboardRequests?.addListener(_openKeyboard);
    _restore();
    if (widget.activeWindowHint case (_, final text)) {
      _showHint(windowHint: text);
    } else if (widget.physicalController) {
      _showHint();
    }
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted || _pointers.isNotEmpty) return;
    setState(() {
      final index = prefs.getInt('demo.pill.mode') ?? 0;
      final mode = _TouchMode.values[index.clamp(0, _TouchMode.values.length - 1)];
      _mode = !widget.dualShock4 && mode == _TouchMode.ds4Touchpad
          ? _TouchMode.mouseTouchpad : mode;
      _preferred = Offset(prefs.getDouble('demo.pill.x') ?? 1,
          prefs.getDouble('demo.pill.y') ?? 1);
    });
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('demo.pill.mode', _mode.index);
    await prefs.setDouble('demo.pill.x', _preferred.dx);
    await prefs.setDouble('demo.pill.y', _preferred.dy);
  }

  @override
  void didUpdateWidget(PreviewControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controllerMouseExitRevision != oldWidget.controllerMouseExitRevision) {
      _controllerMouse = false;
      if (_hintControllerMouse) _hintVisible = false;
    }
    if (!widget.dualShock4 && _mode == _TouchMode.ds4Touchpad) {
      _mode = _TouchMode.mouseTouchpad;
      _hintVisible = false;
    }
    if (!widget.physicalController && _controllerMouse) {
      _controllerMouse = false;
      widget.sendInput?.call('controllerMouse', {'enabled': false});
    }
    if (widget.physicalController && _gamepad) {
      widget.sendInput?.call('gamepad');
      _gamepad = false;
    }
    if (widget.keyboardRequests != oldWidget.keyboardRequests) {
      oldWidget.keyboardRequests?.removeListener(_openKeyboard);
      widget.keyboardRequests?.addListener(_openKeyboard);
    }
    if (widget.physicalController != oldWidget.physicalController ||
        widget.showShortcutHint != oldWidget.showShortcutHint) {
      if (widget.physicalController) {
        _showHint();
      } else {
        _hideHint?.cancel();
        _hintVisible = false;
      }
    }
    if (widget.activeWindowHint != oldWidget.activeWindowHint) {
      if (widget.activeWindowHint case (_, final text)) _showHint(windowHint: text);
    }
    if (widget.controllerOpen == oldWidget.controllerOpen) return;
    if (widget.controllerOpen) {
      if (_windowHint == null) _hintVisible = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.controllerOpen) _minimise.requestFocus();
      });
    } else {
      _visible = false;
    }
  }

  void _showHint({_TouchMode? touchMode, bool controllerMouse = false, String? windowHint}) {
    if (touchMode == null && !controllerMouse && windowHint == null && !widget.showShortcutHint) return;
    _hintTouchMode = touchMode;
    _hintControllerMouse = controllerMouse;
    _windowHint = windowHint;
    _hintVisible = true;
    _hideHint?.cancel();
    _hideHint = Timer(Duration(seconds: windowHint != null ? 5 : controllerMouse ? 12 : 8), () {
      if (mounted) setState(() => _hintVisible = false);
    });
  }

  void _scheduleHide() {
    _hide?.cancel();
    if (_pointers.isNotEmpty) return;
    _hide = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _visible = false);
    });
  }

  void _release(PointerEvent event) {
    _pointers.remove(event.pointer);
    _scheduleHide();
  }

  @override
  void dispose() {
    _hide?.cancel();
    _hideHint?.cancel();
    _minimise.dispose();
    _keyboardButton.dispose();
    widget.keyboardRequests?.removeListener(_openKeyboard);
    if (_controllerMouse) widget.sendInput?.call('controllerMouse', {'enabled': false});
    _keyboard.removeListener(_reportKeyboard);
    _keyboard.dispose();
    _text.dispose();
    super.dispose();
  }

  void _reportKeyboard() => widget.onKeyboardFocus?.call(_keyboard.hasFocus);

  void _openKeyboard() => _keyboard.requestFocus();

  void _openMenuFromGamepad() {
    _hide?.cancel();
    setState(() {
      _gamepad = false;
      _visible = true;
    });
  }

  void _nextTouchMode() {
    final count = widget.dualShock4 ? _TouchMode.values.length : _TouchMode.ds4Touchpad.index;
    setState(() {
      _mode = _TouchMode.values[(_mode.index + 1) % count];
      _showHint(touchMode: _mode);
    });
    unawaited(_save());
  }

  void _toggleControllerMouse() {
    setState(() {
      _controllerMouse = !_controllerMouse;
      if (_controllerMouse) {
        _showHint(controllerMouse: true);
      } else if (_hintControllerMouse) {
        _hintVisible = false;
      }
    });
    widget.sendInput?.call('controllerMouse', {'enabled': _controllerMouse});
    if (widget.controllerOpen) widget.onCloseControllerOverlay?.call();
  }

  void _sendKeyboardText(String value) {
    if (widget.sendInput case final send?) {
      final text = value.replaceAll(_keyMarker, '');
      if (text.isNotEmpty) {
        send('text', {'text': text});
      } else if (value.isEmpty) {
        send('key', {'code': 67});
      }
      _text.value = const TextEditingValue(
        text: _keyMarker,
        selection: TextSelection.collapsed(offset: 1),
      );
    } else {
      _text.clear();
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          final viewport = Offset.zero & constraints.biggest;
          final safeViewport = widget.safeInsets.deflateRect(viewport);
          const edge = PreviewControls.clearance;
          const extent = PreviewControls.cell;
          final count = 3 + (widget.showMinimise ? 1 : 0);
          final visible = widget.controllerOpen || (_visible && !_gamepad);
          final length = count * extent;
          final width =
              math.min(viewport.height * widget.aspectRatio, viewport.width);
          final video = widget.videoBounds?.call(viewport.size) ??
              Rect.fromCenter(
                  center: viewport.center,
                  width: width,
                  height: width / widget.aspectRatio);
          final bands = [
            (
              Rect.fromLTRB(video.right, 0, viewport.right, viewport.bottom),
              true
            ),
            (
              Rect.fromLTRB(0, video.bottom, viewport.right, viewport.bottom),
              false
            ),
            (Rect.fromLTRB(0, 0, video.left, viewport.bottom), true),
            (Rect.fromLTRB(0, 0, viewport.right, video.top), false),
          ];
          final target = Offset(
              _preferred.dx * viewport.width, _preferred.dy * viewport.height);
          (Offset, Size)? placement;
          var vertical = false;
          double distance = double.infinity;
          for (final (band, axis) in bands) {
            final region = band.intersect(safeViewport);
            final size = axis ? Size(extent, length) : Size(length, extent);
            if (region.width < size.width + 2 * edge ||
                region.height < size.height + 2 * edge) continue;
            final position = _fit(region.deflate(edge), size, target);
            final score =
                (position + size.center(Offset.zero) - target).distanceSquared;
            if (score >= distance) continue;
            distance = score;
            placement = (position, size);
            vertical = axis;
          }
          double cell = extent;
          if (placement == null) {
            final safe = safeViewport.deflate(edge);
            if (safe.isEmpty) return const SizedBox.shrink();
            vertical = safe.width < length &&
                safe.height >= length &&
                safe.width >= extent;
            if (!vertical && (safe.width < length || safe.height < extent)) {
              // Tiny inline demo viewports still need an accessible fullscreen
              // escape. Compact only the overlay, never a letterbox candidate.
              vertical = safe.height > safe.width;
              cell = math.min(
                  extent,
                  vertical
                      ? math.min(safe.height / count, safe.width)
                      : math.min(safe.width / count, safe.height));
            }
            if (cell < 32) return const SizedBox.shrink();
            final size =
                vertical ? Size(cell, cell * count) : Size(cell * count, cell);
            placement = (_fit(safe, size, target), size);
          }
          final (position, pillSize) = placement;
          final hintBands = [
            for (final index in [1, 3, 0, 2])
              bands[index].$1.intersect(safeViewport).deflate(8),
          ];
          final hintFamily = widget.dualShock4
              ? ControllerFamily.playStation : ControllerNavigation.familyOf(context);
          final actions = <(String, IconData, VoidCallback)>[
            (_mode.tooltip, _mode.icon, _nextTouchMode),
            (
              'Keyboard',
              Icons.keyboard_outlined,
              _openKeyboard
            ),
            if (widget.physicalController)
              (
                _controllerMouse ? 'Turn off controller mouse' : 'Controller mouse',
                _controllerMouse ? Icons.sports_esports : Icons.sports_esports_outlined,
                _toggleControllerMouse,
              )
            else
              (
                'Virtual gamepad',
                _gamepad ? Icons.sports_esports : Icons.sports_esports_outlined,
                () {
                  if (_gamepad) widget.sendInput?.call('gamepad');
                  setState(() => _gamepad = !_gamepad);
                },
              ),
            if (widget.showMinimise)
              ('Minimise preview', Icons.fullscreen_exit, widget.onMinimise),
          ];
          return Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (event) {
              _pointers.add(event.pointer);
              _hide?.cancel();
              if (!_visible) setState(() => _visible = true);
            },
            onPointerUp: _release,
            onPointerCancel: _release,
            child: Stack(children: [
              if (widget.sendInput case final send?) ...[
                if (!widget.controllerOpen && _mode == _TouchMode.ds4Touchpad)
                  Positioned.fromRect(
                    rect: fitCenteredVideo(viewport, 1920 / 943),
                    child: _PlayerDs4Touchpad(
                      send: send,
                      outlined: _hintVisible && _hintTouchMode == _TouchMode.ds4Touchpad,
                    ),
                  )
                else if (!widget.controllerOpen && _mode != _TouchMode.disabled)
                  Positioned.fromRect(rect: video, child: _PlayerTouchInput(mode: _mode, send: send)),
                if (_gamepad && !widget.controllerOpen)
                  Positioned.fill(child: _virtualGamepad(send)),
              ],
              Positioned(
                  width: 0,
                  height: 0,
                  child: ExcludeSemantics(
                    child: Actions(
                      actions: {
                        DismissPlayerKeyboardIntent:
                            CallbackAction<DismissPlayerKeyboardIntent>(
                                onInvoke: (_) {
                          _keyboard.unfocus();
                          if (widget.controllerOpen)
                            _keyboardButton.requestFocus();
                          return null;
                        }),
                      },
                      child: EditableText(
                          controller: _text,
                          focusNode: _keyboard,
                          style: const TextStyle(fontSize: 14),
                          cursorColor: Colors.white,
                          backgroundCursorColor: Colors.transparent,
                          onSubmitted: (_) => widget.sendInput?.call('key', {'code': 66}),
                          onChanged: _sendKeyboardText),
                    ),
                  )),
              Positioned(
                left: position.dx,
                top: position.dy,
                child: IgnorePointer(
                  ignoring: !visible,
                  child: AnimatedOpacity(
                    opacity: visible ? .5 : 0,
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    child: GestureDetector(
                      onPanStart: (_) =>
                          _dragCenter = position + pillSize.center(Offset.zero),
                      onPanUpdate: (event) {
                        final center = _dragCenter! + event.delta;
                        _dragCenter = center;
                        setState(() => _preferred = Offset(
                            (center.dx / viewport.width).clamp(0, 1),
                            (center.dy / viewport.height).clamp(0, 1)));
                      },
                      onPanEnd: (_) {
                        _dragCenter = null;
                        unawaited(_save());
                      },
                      onPanCancel: () => _dragCenter = null,
                      child: ExcludeFocus(
                        excluding: !widget.controllerOpen,
                        child: Material(
                          key: const ValueKey('gameplay-pill'),
                          color: const Color(0xff303030),
                          shape: const StadiumBorder(),
                          clipBehavior: Clip.antiAlias,
                          child: Flex(
                            direction:
                                vertical ? Axis.vertical : Axis.horizontal,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final (label, icon, callback) in actions)
                                SizedBox.square(
                                    dimension: cell,
                                    child: ControllerFocusTarget(
                                        radius: cell / 2,
                                        child: IconButton(
                                          key: icon == Icons.fullscreen_exit
                                              ? const ValueKey(
                                                  'preview-viewport-toggle')
                                              : null,
                                          tooltip: label,
                                          focusNode: switch (icon) {
                                            Icons.fullscreen_exit => _minimise,
                                            Icons.keyboard_outlined =>
                                              _keyboardButton,
                                            _ => null,
                                          },
                                          padding: EdgeInsets.zero,
                                          onPressed: callback,
                                          icon: switch (label) {
                                            'Touchpad' ||
                                            'Touch mouse disabled' =>
                                              SizedBox.square(
                                                  dimension: cell / 2,
                                                  child: CustomPaint(
                                                      painter: _MouseIcon(
                                                          disabled:
                                                              _mode == _TouchMode.disabled))),
                                            'Controller mouse' || 'Turn off controller mouse' =>
                                              _ControllerMouseIcon(size: cell / 2, active: _controllerMouse),
                                            _ => Icon(icon,
                                                color: Colors.white,
                                                size: cell / 2),
                                          },
                                        ))),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (_windowHint != null || _hintTouchMode != null || _hintControllerMouse ||
                  (widget.physicalController && widget.showShortcutHint))
                Positioned.fill(
                  child: IgnorePointer(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: _hintVisible ? 1.0 : 0.0),
                      duration: const Duration(milliseconds: 180),
                      onEnd: () {
                        if (!_hintVisible && _windowHint != null) {
                          setState(() => _windowHint = null);
                        }
                      },
                      builder: (context, opacity, child) => _PlayerHintLayout(
                        key: const ValueKey('player-hint-layout'),
                        safeViewport: safeViewport,
                        bands: hintBands,
                        pill: (position & pillSize).inflate(4),
                        fallbackOpacity: opacity,
                        keepInLetterbox: _windowHint == null && (_hintTouchMode != null ||
                            (_hintControllerMouse ? _controllerMouse : !widget.controllerOpen)),
                        child: child!,
                      ),
                      child: switch (_hintTouchMode) {
                        _ when _windowHint != null => _PlayerHintPill(
                          child: Semantics(liveRegion: true, child: Text(
                            _windowHint!, maxLines: 2, overflow: TextOverflow.ellipsis,
                          )),
                        ),
                        final mode? => _TouchModeHint(mode: mode),
                        null when _hintControllerMouse => _ControllerMouseHint(family: hintFamily),
                        null => _PlayerShortcutHint(family: hintFamily),
                      },
                    ),
                  ),
                ),
            ]),
          );
        },
      );

  static Offset _fit(Rect region, Size size, Offset center) => Offset(
      (center.dx - size.width / 2)
          .clamp(region.left, region.right - size.width),
      (center.dy - size.height / 2)
          .clamp(region.top, region.bottom - size.height));
}

/// Measures the actual hint at each available width, including accessibility
/// text scaling, before deciding whether a letterbox can hold it.
class _PlayerHintLayout extends SingleChildRenderObjectWidget {
  const _PlayerHintLayout({
    super.key,
    required this.safeViewport,
    required this.bands,
    required this.pill,
    required this.fallbackOpacity,
    required this.keepInLetterbox,
    required super.child,
  });

  final Rect safeViewport, pill;
  final List<Rect> bands;
  final double fallbackOpacity;
  final bool keepInLetterbox;

  @override
  _RenderPlayerHint createRenderObject(BuildContext context) => _RenderPlayerHint(this);

  @override
  void updateRenderObject(BuildContext context, _RenderPlayerHint renderObject) {
    renderObject.update(this);
  }
}

class _RenderPlayerHint extends RenderShiftedBox {
  _RenderPlayerHint(this._layout) : super(null);
  _PlayerHintLayout _layout;
  bool _inLetterbox = false;
  double get _opacity => _inLetterbox ? 1 : _layout.fallbackOpacity;

  @override
  bool get alwaysNeedsCompositing => child != null;

  void update(_PlayerHintLayout layout) {
    final previous = _layout;
    _layout = layout;
    if (previous.safeViewport != layout.safeViewport || previous.pill != layout.pill ||
        previous.keepInLetterbox != layout.keepInLetterbox || !listEquals(previous.bands, layout.bands)) {
      markNeedsLayout();
    }
    if (previous.fallbackOpacity != layout.fallbackOpacity) {
      markNeedsPaint();
      markNeedsSemanticsUpdate();
    }
  }

  Iterable<Rect> _available(Rect band) sync* {
    if (!band.overlaps(_layout.pill)) {
      yield band;
      return;
    }
    final pill = band.intersect(_layout.pill);
    yield Rect.fromLTRB(band.left, band.top, band.right, pill.top);
    yield Rect.fromLTRB(band.left, pill.bottom, band.right, band.bottom);
    yield Rect.fromLTRB(band.left, band.top, pill.left, band.bottom);
    yield Rect.fromLTRB(pill.right, band.top, band.right, band.bottom);
  }

  @override
  void performLayout() {
    size = constraints.biggest;
    _inLetterbox = false;
    final hint = child;
    if (hint == null) return;
    final data = hint.parentData! as BoxParentData;
    if (_layout.keepInLetterbox) {
      for (final band in _layout.bands.expand(_available)) {
        if (band.width < 160 || band.height < 28) continue;
        hint.layout(BoxConstraints(maxWidth: band.width), parentUsesSize: true);
        if (hint.size.height > band.height) continue;
        data.offset = band.center - hint.size.center(Offset.zero);
        _inLetterbox = true;
        return;
      }
    }
    final safe = _layout.safeViewport;
    hint.layout(BoxConstraints(maxWidth: math.max(0, safe.width - 16)), parentUsesSize: true);
    data.offset = Offset(safe.center.dx - hint.size.width / 2,
        math.max(safe.top, safe.bottom - hint.size.height - 20));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final hint = child;
    if (hint == null || _opacity == 0) return;
    if (_opacity == 1) {
      super.paint(context, offset);
    } else {
      context.pushOpacity(offset, (_opacity * 255).round(), super.paint);
    }
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (_opacity > 0) super.visitChildrenForSemantics(visitor);
  }
}

class _PlayerTouchInput extends StatelessWidget {
  const _PlayerTouchInput({required this.mode, required this.send});
  final _TouchMode mode;
  final PlayerInput send;

  void _position(Offset local, Size size) {
    if (size.isEmpty) return;
    send('position', {
      'x': (local.dx / size.width).clamp(0.0, 1.0),
      'y': (local.dy / size.height).clamp(0.0, 1.0),
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (event) {
        if (mode == _TouchMode.directTouch) _position(event.localPosition, constraints.biggest);
        send('click', {'button': 1});
      },
      onLongPressStart: (event) {
        if (mode == _TouchMode.directTouch) _position(event.localPosition, constraints.biggest);
        send('click', {'button': 3});
      },
      onPanStart: (event) {
        if (mode == _TouchMode.directTouch) {
          _position(event.localPosition, constraints.biggest);
          send('mouseDown');
        }
      },
      onPanUpdate: (event) {
        if (mode == _TouchMode.directTouch) {
          _position(event.localPosition, constraints.biggest);
        } else {
          send('move', {'x': event.delta.dx.round(), 'y': event.delta.dy.round()});
        }
      },
      onPanEnd: (_) { if (mode == _TouchMode.directTouch) send('mouseUp'); },
      onPanCancel: () { if (mode == _TouchMode.directTouch) send('mouseUp'); },
    ),
  );
}

class _PlayerDs4Touchpad extends StatefulWidget {
  const _PlayerDs4Touchpad({required this.send, required this.outlined});
  final PlayerInput send;
  final bool outlined;

  @override
  State<_PlayerDs4Touchpad> createState() => _PlayerDs4TouchpadState();
}

class _PlayerDs4TouchpadState extends State<_PlayerDs4Touchpad> {
  int? _pointer;
  Offset _start = Offset.zero, _last = Offset.zero;
  Duration _startedAt = Duration.zero;
  bool _moved = false;

  void _send(String phase, {bool click = false}) {
    widget.send('ds4Touch', {
      'phase': phase,
      'x': _last.dx,
      'y': _last.dy,
      if (click) 'click': true,
    });
  }

  @override
  void dispose() {
    if (_pointer != null) _send('cancel');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
    final size = constraints.biggest;
    if (size.isEmpty) return const SizedBox.shrink();
    void track(PointerEvent event) {
      final point = event.localPosition;
      _last = Offset((point.dx / size.width).clamp(0.0, 1.0),
          (point.dy / size.height).clamp(0.0, 1.0));
      _moved |= (point - _start).distanceSquared > 12 * 12;
    }

    return Listener(
      key: const ValueKey('player-ds4-touchpad'),
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        if (_pointer != null) return;
        _pointer = event.pointer;
        _start = event.localPosition;
        _startedAt = event.timeStamp;
        _moved = false;
        track(event);
        _send('down');
      },
      onPointerMove: (event) {
        if (_pointer != event.pointer) return;
        track(event);
        _send('move');
      },
      onPointerUp: (event) {
        if (_pointer != event.pointer) return;
        track(event);
        _send('up', click: !_moved &&
            event.timeStamp - _startedAt <= const Duration(milliseconds: 250));
        _pointer = null;
      },
      onPointerCancel: (event) {
        if (_pointer != event.pointer) return;
        _send('cancel');
        _pointer = null;
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          border: Border.all(color: widget.outlined ? Colors.white70 : Colors.transparent),
          borderRadius: BorderRadius.circular(10),
        ),
      ),
    );
  });
}

extension on _PreviewControlsState {
  Widget _virtualGamepad(PlayerInput send) {
    Widget pad(TouchControllerSettings? settings) => _PlayerVirtualGamepad(
      key: ValueKey(widget.controllerPosture),
      send: send,
      onHome: _openMenuFromGamepad,
      safeInsets: widget.safeInsets,
      layout: settings?.layoutFor(widget.controllerPosture) ?? const {},
      vibration: settings?.vibration ?? true,
      opacity: settings?.opacity ?? 1,
    );
    final settings = widget.touchController;
    return settings == null ? pad(null) : ListenableBuilder(
      listenable: settings,
      builder: (context, _) => pad(settings),
    );
  }
}

class _PlayerVirtualGamepad extends StatefulWidget {
  const _PlayerVirtualGamepad({
    super.key,
    this.send,
    this.onHome,
    this.safeInsets = EdgeInsets.zero,
    this.layout = const {},
    this.vibration = true,
    this.opacity = 1,
    this.grid = _TouchLayoutGrid.none,
    this.onEdit,
  });

  final PlayerInput? send;
  final VoidCallback? onHome;
  final EdgeInsets safeInsets;
  final TouchControllerLayout layout;
  final bool vibration;
  final double opacity;
  final _TouchLayoutGrid grid;
  final void Function(String, TouchControlPlacement)? onEdit;

  @override
  State<_PlayerVirtualGamepad> createState() => _PlayerVirtualGamepadState();
}

class _PlayerVirtualGamepadState extends State<_PlayerVirtualGamepad> {
  final _pointers = <String, int>{};
  String? _selectedControl;
  Offset _editCenter = Offset.zero, _editDelta = Offset.zero;
  double _editScale = 1;
  int _buttons = 0, _leftTrigger = 0, _rightTrigger = 0;
  Offset _leftStick = Offset.zero, _rightStick = Offset.zero;

  void _send() => widget.send?.call('gamepad', {
    'buttons': _buttons,
    'lt': _leftTrigger,
    'rt': _rightTrigger,
    'x': (_leftStick.dx * 32767).round(),
    'y': (-_leftStick.dy * 32767).round(),
    'rx': (_rightStick.dx * 32767).round(),
    'ry': (-_rightStick.dy * 32767).round(),
  });

  void _tick() {
    if (widget.vibration) unawaited(HapticFeedback.selectionClick());
  }

  Color _fade(Color color) => color.withValues(alpha: color.a * widget.opacity);

  void _setButtons(int mask, int value) {
    final next = (_buttons & ~mask) | value;
    if (next == _buttons) return;
    if (value != 0) _tick();
    setState(() => _buttons = next);
    _send();
  }

  Widget _track(String key, String label, Widget child,
      ValueChanged<Offset> update, VoidCallback release) {
    void stop(PointerEvent event) {
      if (_pointers[key] != event.pointer) return;
      _pointers.remove(key);
      release();
    }
    return Semantics(
      label: label,
      child: Listener(
        key: ValueKey('virtual-pad-$key'),
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) {
          if (_pointers.containsKey(key)) return;
          _pointers[key] = event.pointer;
          update(event.localPosition);
        },
        onPointerMove: (event) {
          if (_pointers[key] == event.pointer) update(event.localPosition);
        },
        onPointerUp: stop,
        onPointerCancel: stop,
        child: child,
      ),
    );
  }

  BoxDecoration _surface({required bool active, bool round = true}) =>
      BoxDecoration(
        shape: round ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: round ? null : BorderRadius.circular(10),
        color: _fade(active ? const Color(0xad555e6b) : const Color(0x93181c22)),
        border: Border.all(color: _fade(Colors.white.withValues(alpha: active ? .61 : .26))),
      );

  Widget _glyph(String name, double width, double height,
      {bool active = false, double? opacity}) =>
      ControllerPromptGlyph(
        family: ControllerFamily.xbox,
        button: name,
        width: width,
        height: height,
        color: _fade(Colors.white.withValues(alpha: opacity ?? (active ? 1 : .78))),
      );

  Widget _button(String glyph, String label, int flag, double size,
      {double? width}) {
    final active = _buttons & flag != 0;
    return _track(glyph, label,
      Container(
        width: width ?? size,
        height: size,
        alignment: Alignment.center,
        decoration: _surface(active: active, round: width == null),
        child: _glyph(glyph, (width ?? size) * .67, size * .67, active: active),
      ),
      (_) => _setButtons(flag, flag),
      () => _setButtons(flag, 0),
    );
  }

  Widget _trigger({required bool left, required double width, required double height}) {
    final key = left ? 'lt' : 'rt';
    final value = left ? _leftTrigger : _rightTrigger;
    void setValue(int next) {
      final previous = left ? _leftTrigger : _rightTrigger;
      if (previous == next) return;
      if ((previous == 0 && next > 0) || (next == 255 && previous > 0)) _tick();
      setState(() {
        if (left) {
          _leftTrigger = next;
        } else {
          _rightTrigger = next;
        }
      });
      _send();
    }
    return _track(key, left ? 'Left trigger' : 'Right trigger',
      Container(
        width: width,
        height: height,
        decoration: _surface(active: value > 0, round: false),
        child: Stack(
          alignment: Alignment.center,
          children: [
            _glyph(key, width * .38, height * .65, active: value > 0),
            Positioned(
              left: 8, right: 8, bottom: 5,
              child: SizedBox(height: 2, child: DecoratedBox(
                decoration: BoxDecoration(
                  color: _fade(Colors.white.withValues(alpha: .17)),
                  borderRadius: BorderRadius.circular(2),
                ),
                child: FractionallySizedBox(
                  alignment: left ? Alignment.centerRight : Alignment.centerLeft,
                  widthFactor: value / 255,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: _fade(Colors.white.withValues(alpha: .83)),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              )),
            ),
          ],
        ),
      ),
      (point) {
        final position = left ? 1 - point.dx / width : point.dx / width;
        // Leave room for full pressure before reaching Android's edge gestures.
        setValue((((position - .06) / .82).clamp(0.0, 1.0) * 255).round());
      },
      () => setValue(0),
    );
  }

  Widget _stick({required bool left, required double size}) {
    final travel = size * .26;
    final value = left ? _leftStick : _rightStick;
    void setValue(Offset next) {
      if ((left ? _leftStick : _rightStick) == next) return;
      setState(() {
        if (left) {
          _leftStick = next;
        } else {
          _rightStick = next;
        }
      });
      _send();
    }
    return _track(left ? 'left-stick' : 'right-stick',
      left ? 'Left stick' : 'Right stick',
      Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: _surface(active: value != Offset.zero),
        child: Transform.translate(
          key: ValueKey(left ? 'virtual-pad-left-cap' : 'virtual-pad-right-cap'),
          offset: value * travel,
          child: Container(
            width: size * .42,
            height: size * .42,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _fade(Colors.white.withValues(alpha: value == Offset.zero ? .36 : .67)),
              border: Border.all(color: _fade(Colors.white.withValues(alpha: .55))),
            ),
          ),
        ),
      ),
      (point) {
        final delta = (point - Offset(size / 2, size / 2)) / travel;
        setValue(delta.distance > 1 ? delta / delta.distance : delta);
      },
      () => setValue(Offset.zero),
    );
  }

  Widget _dpad(double size) {
    const directions = 0x0f;
    const highlights = {1: 'up', 2: 'down', 4: 'left', 8: 'right'};
    final glyphSize = size * .83;
    return _track('dpad', 'Directional pad',
      Container(
        width: size, height: size, alignment: Alignment.center,
        decoration: _surface(active: false),
        child: Stack(
          alignment: Alignment.center,
          children: [
            _glyph('dpad_none', glyphSize, glyphSize, opacity: .30),
            for (final MapEntry(key: flag, value: direction) in highlights.entries)
              if (_buttons & flag != 0)
                KeyedSubtree(
                  key: ValueKey('virtual-pad-dpad-highlight-$direction'),
                  child: _glyph('dpad_$direction', glyphSize, glyphSize, opacity: .95),
                ),
          ],
        ),
      ),
      (point) {
        final delta = point - Offset(size / 2, size / 2);
        final deadZone = size * .12;
        final vertical = delta.dy < -deadZone ? 1 : delta.dy > deadZone ? 2 : 0;
        final horizontal = delta.dx < -deadZone ? 4 : delta.dx > deadZone ? 8 : 0;
        _setButtons(directions, vertical | horizontal);
      },
      () => _setButtons(directions, 0),
    );
  }

  @override
  void dispose() {
    widget.send?.call('gamepad');
    super.dispose();
  }

  Widget _menuButton(double size) => Semantics(
    button: true,
    label: 'Open on-screen menu',
    child: GestureDetector(
      key: const ValueKey('virtual-pad-home'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        _tick();
        widget.onHome?.call();
      },
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: _surface(active: false),
        child: SizedBox(
          width: size * .32,
          child: Wrap(
            spacing: size * .10,
            runSpacing: size * .10,
            children: List.generate(4, (_) => SizedBox.square(
              dimension: size * .10,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _fade(const Color(0xc7ffffff)),
                ),
              ),
            )),
          ),
        ),
      ),
    ),
  );

  Rect _fitControl(Offset center, Size extent, Size canvas) {
    final half = extent / 2;
    return Rect.fromCenter(
      center: Offset(
        center.dx.clamp(half.width, math.max(half.width, canvas.width - half.width)),
        center.dy.clamp(half.height, math.max(half.height, canvas.height - half.height)),
      ),
      width: extent.width,
      height: extent.height,
    );
  }

  Rect _controlBounds(String id, Rect defaultRect, Size canvas) {
    final placement = widget.layout[id];
    if (placement == null) return defaultRect;
    final center = Offset(placement.center.dx * canvas.width, placement.center.dy * canvas.height);
    final scale = _limitScale(placement.scale, defaultRect.size, canvas);
    return _fitControl(center, defaultRect.size * scale, canvas);
  }

  double _limitScale(double scale, Size control, Size canvas) {
    final maxScale = math.min(TouchControllerSettings.maxScale,
        math.min(canvas.width / control.width, canvas.height / control.height));
    return scale.clamp(TouchControllerSettings.minScale, maxScale);
  }

  Widget _place(String id, Rect defaultRect, Size canvas, Widget Function(double) draw) {
    final bounds = _controlBounds(id, defaultRect, canvas);
    final scale = bounds.width / defaultRect.width;
    final control = draw(scale);
    final edit = widget.onEdit;
    if (edit == null) return Positioned.fromRect(key: ValueKey(id), rect: bounds, child: control);

    final selected = _selectedControl == id;
    final accent = Theme.of(context).colorScheme.primary;
    final gridStep = widget.grid.spacingFor(canvas.width);
    double snap(double value) =>
        gridStep == 0 ? value : (value / gridStep).round() * gridStep;
    void select() => setState(() => _selectedControl = id);
    void beginEdit() {
      _editCenter = bounds.center;
      _editDelta = Offset.zero;
      _editScale = scale;
    }
    void update(Offset next, double factor) {
      final target = _fitControl(next, defaultRect.size * factor, canvas).center;
      edit(id, (center: Offset(target.dx / canvas.width, target.dy / canvas.height), scale: factor));
    }

    return Positioned.fromRect(
      key: ValueKey(id),
      rect: bounds,
      child: Stack(fit: StackFit.expand, children: [
        GestureDetector(
          key: ValueKey('edit-touch-control-$id'),
          supportedDevices: const {
            PointerDeviceKind.touch, PointerDeviceKind.stylus, PointerDeviceKind.invertedStylus,
          },
          behavior: HitTestBehavior.opaque,
          onTap: select,
          onPanStart: (_) {
            beginEdit();
            select();
          },
          onPanUpdate: (event) {
            _editDelta += event.delta;
            final next = _editCenter + _editDelta;
            update(Offset(snap(next.dx), snap(next.dy)), _editScale);
          },
          child: IgnorePointer(child: control),
        ),
        if (selected) ...[
          IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(
            border: Border.all(color: accent, width: 2),
            borderRadius: BorderRadius.circular(6),
          ))),
          Positioned(right: 0, bottom: 0, child: GestureDetector(
            key: ValueKey('resize-touch-control-$id'),
            supportedDevices: const {
              PointerDeviceKind.touch, PointerDeviceKind.stylus, PointerDeviceKind.invertedStylus,
            },
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) => beginEdit(),
            onPanUpdate: (event) {
              final diagonal = defaultRect.bottomRight - defaultRect.center;
              _editDelta += event.delta;
              final step = (_editDelta.dx * diagonal.dx + _editDelta.dy * diagonal.dy) / diagonal.distanceSquared;
              final extent = defaultRect.size.longestSide;
              final snapped = snap((_editScale + step) * extent) / extent;
              update(_editCenter, _limitScale(snapped, defaultRect.size, canvas));
            },
            child: Container(
              width: math.min(32, bounds.width * .6),
              height: math.min(32, bounds.height * .6),
              decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(4)),
              child: FittedBox(fit: BoxFit.scaleDown,
                child: Icon(Icons.open_in_full, color: Theme.of(context).colorScheme.onPrimary, size: 18)),
            ),
          )),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    minimum: widget.safeInsets,
    child: LayoutBuilder(builder: (context, constraints) {
      final canvas = constraints.biggest;
      final size = math.min(52.0, math.min(canvas.width / 12, canvas.height / 7.5));
      if (size < 18) return const SizedBox.shrink();
      final edge = size * .3;
      final reach = size * .82;
      Rect rect(double x, double y, {double? width, double? height}) =>
          Rect.fromLTWH(x, y, width ?? size, height ?? size);
      final controls = <String, Widget>{};
      void place(String id, Rect bounds, Widget Function(double) draw) =>
          controls[id] = _place(id, bounds, canvas, draw);
      void button(String id, String label, int flag, Rect bounds) =>
          place(id, bounds, (scale) => _button(id, label, flag, size * scale,
              width: bounds.width == size ? null : bounds.width * scale));
      for (final left in [true, false]) {
        double x(double width) => left ? edge : canvas.width - edge - width;
        final triggerWidth = size * 2.15;
        final bumperWidth = size * 1.42;
        place(left ? 'lt' : 'rt', rect(x(triggerWidth), edge, width: triggerWidth),
            (scale) => _trigger(left: left, width: triggerWidth * scale, height: size * scale));
        button(left ? 'lb' : 'rb', left ? 'Left bumper' : 'Right bumper',
            left ? 0x100 : 0x200, rect(x(bumperWidth), edge + size * 1.14, width: bumperWidth));
        button(left ? 'stick_l_press' : 'stick_r_press', left ? 'Left stick click' : 'Right stick click',
            left ? 0x40 : 0x80, rect(x(size), canvas.height - edge - size));
      }
      final middle = (canvas.width - size) / 2;
      button('view', 'View', 0x20, rect(middle - size * 1.12, edge));
      place('home', rect(middle, edge), (scale) => _menuButton(size * scale));
      button('menu', 'Menu', 0x10, rect(middle + size * 1.12, edge));
      final stick = size * 1.9;
      place('left-stick', rect(edge + size * .24, canvas.height - edge - size * 1.18 - stick,
          width: stick, height: stick), (scale) => _stick(left: true, size: stick * scale));
      place('right-stick', rect(canvas.width - edge - size * 2.43 - stick,
          canvas.height - edge - size * .65 - stick, width: stick, height: stick),
          (scale) => _stick(left: false, size: stick * scale));
      final dpad = size * 1.64;
      place('dpad', rect(edge + size * 2.36, canvas.height - edge - size * .64 - dpad,
          width: dpad, height: dpad), (scale) => _dpad(dpad * scale));
      final faceRight = canvas.width - edge - size;
      final faceBottom = canvas.height - edge - size * 1.51 - size;
      // Older layouts stored these four buttons separately. Keep their
      // geometry as the group's starting point so upgrades don't move them.
      final faceButtons = [
        ('y', 'Y', 0x8000, _controlBounds('y', rect(faceRight - reach, faceBottom - 2 * reach), canvas)),
        ('x', 'X', 0x4000, _controlBounds('x', rect(faceRight - 2 * reach, faceBottom - reach), canvas)),
        ('b', 'B', 0x2000, _controlBounds('b', rect(faceRight, faceBottom - reach), canvas)),
        ('a', 'A', 0x1000, _controlBounds('a', rect(faceRight - reach, faceBottom), canvas)),
      ];
      final faceBounds = faceButtons.map((button) => button.$4).reduce((a, b) => a.expandToInclude(b));
      place('face-buttons', faceBounds, (scale) => Stack(children: [
        for (final (id, label, flag, rect) in faceButtons)
          Positioned(
            left: (rect.left - faceBounds.left) * scale,
            top: (rect.top - faceBounds.top) * scale,
            child: _button(id, label, flag, rect.width * scale),
          ),
      ]));
      final selected = controls.remove(_selectedControl);
      return Stack(children: [
        if (widget.grid != _TouchLayoutGrid.none)
          Positioned.fill(child: IgnorePointer(child: CustomPaint(
            key: const ValueKey('touch-layout-grid'),
            painter: _TouchGridPainter(widget.grid,
              Theme.of(context).colorScheme.onSurface.withValues(alpha: .22)),
          ))),
        ...controls.values,
        if (selected != null) selected,
      ]);
    }),
  );
}

enum _TouchLayoutGrid {
  none('None', 0),
  small('Small', 8),
  medium('Medium', 16),
  large('Large', 32);

  const _TouchLayoutGrid(this.label, this.step);
  final String label;
  final double step;

  _TouchLayoutGrid get next => values[(index + 1) % values.length];

  int columnsFor(double width) =>
      this == none ? 0 : 2 * math.max(1, (width / (2 * step)).round());

  double spacingFor(double width) => this == none ? 0 : width / columnsFor(width);
}

class _TouchGridPainter extends CustomPainter {
  const _TouchGridPainter(this.grid, this.color);

  final _TouchLayoutGrid grid;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final columns = grid.columnsFor(size.width);
    if (columns == 0) return;
    final step = grid.spacingFor(size.width);
    final line = Paint()
      ..color = color
      ..strokeWidth = .75;
    for (var column = 1; column < columns; column++) {
      final x = column * step;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
    for (var y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
  }

  @override
  bool shouldRepaint(_TouchGridPainter oldDelegate) =>
      grid != oldDelegate.grid || color != oldDelegate.color;
}

class TouchControllerSettingsPanel extends StatefulWidget {
  const TouchControllerSettingsPanel({
    super.key,
    required this.settings,
    required this.display,
    this.perGame = false,
    this.onEditorFullscreen,
  });

  final TouchControllerSettings settings;
  final StreamResolutionSettings display;
  final bool perGame;
  final Future<void> Function(bool)? onEditorFullscreen;

  @override
  State<TouchControllerSettingsPanel> createState() => _TouchControllerSettingsPanelState();
}

class _TouchControllerSettingsPanelState extends State<TouchControllerSettingsPanel> {
  bool _saving = false;

  Future<void> _openEditor() async {
    final fullscreen = widget.onEditorFullscreen;
    final editor = TouchControllerLayoutEditor(settings: widget.settings, display: widget.display);
    final route = Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => editor,
    ));
    try {
      await fullscreen?.call(true);
      await route;
    } finally {
      await fullscreen?.call(false);
    }
  }

  Future<void> _save(Future<void> Function() update) async {
    setState(() => _saving = true);
    try {
      await update();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save the controller setting.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.settings,
    builder: (context, _) {
      final settings = widget.settings;
      final editable = settings.loaded && !_saving;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ...settingsSeparated([
        if (widget.perGame)
          const Text('These on-screen controller settings apply to all games on this device.'),
        SettingsSwitch(title: 'Enable vibration', description: 'Feel on-screen button presses on this device.',
          value: settings.vibration,
          onChanged: editable ? (value) => _save(() => settings.setVibration(value)) : null),
        SettingsRow(
          title: 'Controller layout editor',
          description: 'Move and resize on-screen controls',
          trailing: const Icon(Icons.chevron_right),
          enabled: editable,
          onTap: _openEditor,
        ),
        ]),
      ]);
    },
  );
}

class TouchControllerLayoutEditor extends StatefulWidget {
  const TouchControllerLayoutEditor({
    super.key,
    required this.settings,
    required this.display,
  });

  final TouchControllerSettings settings;
  final StreamResolutionSettings display;

  @override
  State<TouchControllerLayoutEditor> createState() => _TouchControllerLayoutEditorState();
}

class _TouchControllerLayoutEditorState extends State<TouchControllerLayoutEditor> {
  final _drafts = <DisplayPosture?, TouchControllerLayout>{};
  DisplayPosture? _posture, _lastActivePosture;
  bool _saving = false;
  Alignment _toolbarAlignment = Alignment.center;
  _TouchLayoutGrid _grid = _TouchLayoutGrid.none;
  double? _opacityDraft;
  double get _opacity => _opacityDraft ?? widget.settings.opacity;

  @override
  void initState() {
    super.initState();
    _posture = _lastActivePosture = widget.display.activePosture;
    widget.display.addListener(_displayChanged);
  }

  void _displayChanged() {
    final active = widget.display.activePosture;
    setState(() {
      if (active != _lastActivePosture) _posture = active;
      _lastActivePosture = active;
    });
  }

  @override
  void dispose() {
    widget.display.removeListener(_displayChanged);
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.settings.saveLayouts(_drafts, newOpacity: _opacityDraft);
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save the controller layout.')),
      );
    }
  }

  Widget _toolbar(TouchControllerLayout layout) => SafeArea(
    minimum: const EdgeInsets.all(8),
    child: LayoutBuilder(builder: (context, viewport) => Align(
      alignment: _toolbarAlignment,
      child: Builder(builder: (pillContext) => Material(
        key: const ValueKey('touch-layout-toolbar'),
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        elevation: 8,
        borderRadius: BorderRadius.circular(28),
        clipBehavior: Clip.antiAlias,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            width: math.min(280.0, viewport.maxWidth),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                GestureDetector(
                  key: const ValueKey('touch-layout-toolbar-handle'),
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (event) {
                    final pill = pillContext.size!;
                    final width = viewport.maxWidth - pill.width;
                    final height = viewport.maxHeight - pill.height;
                    final dx = width > 0 ? 2 * event.delta.dx / width : 0.0;
                    final dy = height > 0 ? 2 * event.delta.dy / height : 0.0;
                    setState(() => _toolbarAlignment = Alignment(
                      (_toolbarAlignment.x + dx).clamp(-1.0, 1.0),
                      (_toolbarAlignment.y + dy).clamp(-1.0, 1.0),
                    ));
                  },
                  child: const Tooltip(
                    message: 'Drag toolbar',
                    child: SizedBox(height: 32, child: Icon(Icons.drag_handle)),
                  ),
                ),
                Flexible(child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: FocusTraversalGroup(child: _toolbarOptions(layout)),
                )),
              ],
            ),
          ),
        ),
      )),
    )),
  );

  Widget _toolbarOptions(TouchControllerLayout layout) {
    const rowStyle = ButtonStyle(alignment: AlignmentDirectional.centerStart);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextButton.icon(
          autofocus: true,
          onPressed: _saving ? null : () => Navigator.of(context).maybePop(),
          icon: const BackButtonIcon(),
          label: const Text('Back'),
          style: rowStyle,
        ),
        if (_posture case final posture?)
          SegmentedButton<DisplayPosture>(
            selected: {posture},
            onSelectionChanged: _saving ? null : (choice) => setState(() => _posture = choice.single),
            segments: const [
              ButtonSegment(value: DisplayPosture.folded, label: Text('Folded')),
              ButtonSegment(value: DisplayPosture.unfolded, label: Text('Unfolded')),
            ],
          ),
        TextButton.icon(
          key: const ValueKey('touch-layout-grid-mode'),
          onPressed: _saving ? null : () => setState(() => _grid = _grid.next),
          icon: const Icon(Icons.grid_on, size: 18),
          label: Text('Grid: ${_grid.label}'),
          style: rowStyle,
        ),
        ControllerSlider(
          enabled: !_saving,
          onAdjust: (delta) => setState(() =>
              _opacityDraft = (_opacity + delta * .05).clamp(0.0, 1.0)),
          builder: (context, trackKey) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text('Opacity ${(_opacity * 100).round()}%'),
              ),
              FocusTraversalGroup(
                descendantsAreTraversable: !ControllerNavigation.activeOf(context),
                child: KeyedSubtree(key: trackKey, child: Slider(
                  key: const ValueKey('touch-layout-opacity'),
                  value: _opacity,
                  divisions: 100,
                  semanticFormatterCallback: (value) => 'Opacity ${(value * 100).round()}%',
                  onChanged: _saving ? null : (value) => setState(() => _opacityDraft = value),
                )),
              ),
            ],
          ),
        ),
        Row(children: [
          Expanded(child: TextButton(
            onPressed: _saving || layout.isEmpty ? null : () => setState(() => _drafts[_posture] = const {}),
            child: const Text('Reset to default', textAlign: TextAlign.center),
          )),
          const SizedBox(width: 8),
          Expanded(child: FilledButton(
            onPressed: _saving ? null : _save,
            child: const Text('Save layout', textAlign: TextAlign.center),
          )),
        ]),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = _posture == widget.display.activePosture;
    final geometry = widget.display.geometryFor(_posture)?.landscape;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final previewInsets = geometry?.hasCutout == true
        ? EdgeInsets.fromLTRB(geometry!.safeInsets.left / ratio, geometry.safeInsets.top / ratio,
            geometry.safeInsets.right / ratio, geometry.safeInsets.bottom / ratio)
        : EdgeInsets.zero;
    final layout = _drafts[_posture] ?? widget.settings.layoutFor(_posture);
    final pad = _PlayerVirtualGamepad(
      key: ValueKey(_posture),
      safeInsets: active
          ? MediaQuery.viewPaddingOf(context)
          : previewInsets,
      layout: layout,
      grid: _grid,
      opacity: _opacity,
      onEdit: (id, placement) => setState(() {
        _drafts[_posture] = {...layout, id: placement};
      }),
    );
    final measured = widget.display.sizeFor(_posture);
    final viewport = MediaQuery.sizeOf(context);
    final previewSize = measured == null
        ? Size(viewport.longestSide, viewport.longestSide * 9 / 16)
        : measured / ratio;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerLowest,
        body: Stack(fit: StackFit.expand, children: [
          ExcludeFocus(child: IgnorePointer(ignoring: _saving, child: active ? pad : Center(
            child: FittedBox(fit: BoxFit.contain, child: SizedBox.fromSize(
              size: previewSize,
              child: MediaQuery.removePadding(
                context: context, removeLeft: true, removeRight: true, removeTop: true, removeBottom: true,
                child: pad,
              ),
            )),
          ))),
          _toolbar(layout),
        ]),
      ),
    );
  }
}

class _PlayerShortcutHint extends StatelessWidget {
  const _PlayerShortcutHint({required this.family});
  final ControllerFamily family;

  @override
  Widget build(BuildContext context) {
    final foreground = EchoColors.of(context).foreground;
    final label = switch (family) {
      ControllerFamily.xbox || ControllerFamily.generic => 'View and Menu',
      ControllerFamily.playStation => 'Create or Share and Options',
      ControllerFamily.nintendo => 'Minus and Plus',
    };
    Widget prompt(String button) => ControllerPromptGlyph(
      family: family,
      button: button,
      width: 16,
      height: 16,
      color: foreground,
    );
    return Semantics(
      label: 'Hold $label for player controls',
      excludeSemantics: true,
      child: _PlayerHintPill(child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Hold '),
          prompt('View'),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 4), child: Text('+')),
          prompt('Menu'),
          const Flexible(child: Text(' for player controls')),
        ],
      )),
    );
  }
}

class _PlayerHintPill extends StatelessWidget {
  const _PlayerHintPill({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(16),
    child: Stack(children: [
      const Positioned.fill(child: OriginMaterial(active: true)),
      DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: const Color(0x55d3e0f5)),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: DefaultTextStyle.merge(
            style: TextStyle(fontSize: 14, color: EchoColors.of(context).foreground),
            child: child,
          ),
        ),
      ),
    ]),
  );
}

class _TouchModeHint extends StatelessWidget {
  const _TouchModeHint({required this.mode});
  final _TouchMode mode;

  @override
  Widget build(BuildContext context) => _PlayerHintPill(child: Text.rich(
    TextSpan(children: [
      TextSpan(text: mode.title, style: const TextStyle(fontWeight: FontWeight.w600)),
      if (mode.hint.isNotEmpty) TextSpan(text: ' · ${mode.hint}'),
    ]),
    textAlign: TextAlign.center,
  ));
}

class _ControllerMouseIcon extends StatelessWidget {
  const _ControllerMouseIcon({required this.size, required this.active});
  final double size;
  final bool active;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Stack(clipBehavior: Clip.none, children: [
      Positioned(top: 0, left: 0, child: Icon(
        active ? Icons.sports_esports : Icons.sports_esports_outlined,
        size: size * .88, color: Colors.white,
      )),
      Positioned(right: 0, bottom: 0, child: DecoratedBox(
        decoration: const BoxDecoration(color: Color(0xff303030), shape: BoxShape.circle),
        child: Transform.rotate(
          angle: -math.pi / 2,
          child: Icon(Icons.near_me, size: size * .46, color: Colors.white),
        ),
      )),
    ]),
  );
}

class _ControllerMouseHint extends StatelessWidget {
  const _ControllerMouseHint({required this.family});
  final ControllerFamily family;

  String _buttonName(String key) => switch ((family, key)) {
    (_, 'stick_l') => 'Left stick',
    (_, 'stick_r') => 'Right stick',
    (_, 'dpad_left') => 'D-pad left',
    (_, 'dpad_right') => 'D-pad right',
    (ControllerFamily.playStation, 'a') => 'Cross',
    (ControllerFamily.playStation, 'b') => 'Circle',
    (ControllerFamily.playStation, 'lb') => 'L1',
    (ControllerFamily.playStation, 'rb') => 'R1',
    (ControllerFamily.nintendo, 'a') => 'B',
    (ControllerFamily.nintendo, 'b') => 'A',
    (ControllerFamily.nintendo, 'lb') => 'L',
    (ControllerFamily.nintendo, 'rb') => 'R',
    _ => key.toUpperCase(),
  };

  @override
  Widget build(BuildContext context) {
    const bindings = [
      ('Move pointer', ['stick_r'], null), ('Scroll', ['stick_l'], null),
      ('Left-click', ['a', 'lb'], null), ('Right-click', ['a', 'rb'], 'a'),
      ('Back', ['dpad_left'], null), ('Forward', ['dpad_right'], null),
      ('Return to overlay', ['b'], null),
    ];
    final color = EchoColors.of(context).foreground;
    return _PlayerHintPill(child: LayoutBuilder(builder: (context, limits) {
      final wide = limits.maxWidth >= 410;
      final width = math.min(limits.maxWidth, wide ? 196.0 : 252.0);
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Controller mouse', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          SizedBox(width: wide ? width * 2 + 12 : width, child: Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              for (final (label, buttons, holdButton) in bindings)
                SizedBox(width: width, child: Semantics(
                  label: '$label, ${buttons.map((button) =>
                      '${button == holdButton ? 'hold ' : ''}${_buttonName(button)}').join(' or ')}',
                  excludeSemantics: true,
                  child: Row(children: [
                    for (var index = 0; index < buttons.length; index++) ...[
                      if (index > 0) const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 2), child: Text('/'),
                      ),
                      ControllerPromptGlyph(family: family, button: buttons[index],
                        width: 22, height: 18, color: color),
                      if (buttons[index] == holdButton) const Padding(
                        padding: EdgeInsets.only(left: 3), child: Text('hold'),
                      ),
                    ],
                    const SizedBox(width: 7),
                    Flexible(child: Text(label)),
                  ]),
                )),
            ],
          )),
        ],
      );
    }));
  }
}

class _MouseIcon extends CustomPainter {
  const _MouseIcon({required this.disabled});
  final bool disabled;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final stroke = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    if (disabled) {
      canvas.drawRRect(
          RRect.fromLTRBR(6, 3, 18, 21, const Radius.circular(6)), stroke);
      canvas.drawLine(const Offset(12, 4), const Offset(12, 9), stroke);
      canvas.drawLine(const Offset(3, 3), const Offset(21, 21), stroke);
    } else {
      canvas.drawRRect(
          RRect.fromLTRBR(3, 4, 21, 20, const Radius.circular(2)), stroke);
      canvas.drawLine(const Offset(3, 15), const Offset(21, 15), stroke);
      canvas.drawLine(const Offset(12, 15), const Offset(12, 20), stroke);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MouseIcon oldDelegate) =>
      disabled != oldDelegate.disabled;
}

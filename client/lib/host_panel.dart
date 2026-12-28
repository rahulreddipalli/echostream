import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'android_layout.dart' show androidBubbleRadius;
import 'controller_navigation.dart';
import 'echo_material.dart';
import 'models.dart';

class HostPanel extends StatefulWidget {
  const HostPanel({
    super.key,
    required this.surfaceKey,
    this.geometryKey,
    required this.collapsedFocus,
    required this.expanded,
    required this.viewport,
    required this.cardHeight,
    required this.snapshot,
    required this.onToggle,
    required this.onSelect,
    required this.onAdd,
    required this.onForget,
    required this.onOrder,
    this.focusedPc,
    this.onFocusPc,
    this.title,
    this.subtitle,
    this.portrait,
    this.online = false,
    this.pending = false,
    this.amber = false,
    this.closing = false,
    this.active = true,
    this.prolonged = false,
    this.notice,
    this.resumeMotion,
    this.primary,
    this.secondary,
    this.onDetails,
  });

  final Key surfaceKey;
  final Key? geometryKey;
  final FocusNode collapsedFocus;
  final bool expanded, online, pending, amber, closing, active, prolonged;
  final Rect viewport;
  final double cardHeight;
  final OriginSnapshot snapshot;
  final String? title, subtitle, notice, focusedPc;
  final Widget? portrait;
  final Animation<double>? resumeMotion;
  final HostPanelAction? primary, secondary;
  final VoidCallback onToggle, onAdd;
  final VoidCallback? onDetails;
  final ValueChanged<String>? onFocusPc;
  final ValueChanged<OriginHost> onSelect, onForget;
  final ValueChanged<List<String>> onOrder;

  @override
  State<HostPanel> createState() => HostPanelState();
}

class HostPanelAction {
  const HostPanelAction(this.label, this.icon, this.onTap,
      {this.destructive = false, this.neutralWhenExpanded = false});
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool destructive, neutralWhenExpanded;
}

const hostAmber = Color(0xffd49443);

class HostPanelState extends State<HostPanel> with TickerProviderStateMixin {
  static const _row = 'row', _primary = 'primary', _secondary = 'secondary';
  static const _manage = 'manage', _add = 'add', _collapse = 'collapse';
  final _scope = FocusScopeNode(
      debugLabel: 'Host panel',
      directionalTraversalEdgeBehavior: TraversalEdgeBehavior.stop);
  final _nodes = <String, FocusNode>{};
  final _seenNearby = <String>{};
  late final _clock = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2800));
  final _canvas = GlobalKey();
  final _selectedIcon = GlobalKey(), _selectedName = GlobalKey();
  final _icons = <String, GlobalKey>{}, _names = <String, GlobalKey>{};
  late final _travel = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 330));
  ({String name, Rect icon, Rect text})? _flight;

  Rect? _bounds(GlobalKey? key) {
    final box = key?.currentContext?.findRenderObject();
    final surface = _canvas.currentContext?.findRenderObject();
    if (box is! RenderBox ||
        surface is! RenderBox ||
        !box.attached ||
        !surface.attached ||
        !box.hasSize ||
        !surface.hasSize) return null;
    return box.localToGlobal(Offset.zero, ancestor: surface) & box.size;
  }

  void _selectTile(OriginHost pc) {
    final icon = _bounds(_icons[pc.uuid]);
    if (_duration(context) != Duration.zero && icon != null) {
      final name = _bounds(_names[pc.uuid]);
      if (name != null) {
        _flight = (name: pc.name, icon: icon, text: name);
        _travel.value = 0;
        unawaited(_travel.forward().then((_) {
          if (!mounted) return;
          setState(() => _flight = null);
          if (widget.expanded && _realSelection) _focusInitial();
        }));
      }
    }
    widget.onSelect(pc);
  }

  Widget _selectionTravel() => IgnorePointer(
        child: ExcludeSemantics(
            child: AnimatedBuilder(
          animation: _travel,
          builder: (context, _) {
            final flight = _flight;
            if (flight == null) return const SizedBox.shrink();
            final destination = _bounds(_selectedIcon),
                title = _bounds(_selectedName);
            if (destination == null || title == null)
              return const SizedBox.shrink();
            final settle = Curves.easeOutCubic.transform(_travel.value);
            final first = Curves.easeOutCubic
                .transform((_travel.value / .45).clamp(0.0, 1.0));
            final across = Curves.easeInOutCubic
                .transform(((_travel.value - .22) / .78).clamp(0.0, 1.0));
            final left =
                (destination.left - flight.icon.left) * first * (1 - across);
            final icon = Rect.lerp(
                flight.icon.shift(Offset(left, 0)), destination, across)!;
            final text =
                Rect.lerp(flight.text.shift(Offset(left, 0)), title, across)!;
            final palette = EchoColors.of(context);
            return Stack(clipBehavior: Clip.none, children: [
              Positioned.fromRect(
                  rect: icon,
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: palette.secondaryText
                          .withValues(alpha: .12 * (1 - settle)),
                      border: _controller
                          ? Border.all(
                              color: palette.foreground
                                  .withValues(alpha: 1 - settle),
                              width: 2)
                          : null,
                    ),
                    child: Icon(Icons.desktop_windows_outlined,
                        size: uiLerp(27, 23, settle),
                        color: palette.foreground),
                  )),
              Positioned.fromRect(
                  rect: text,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(flight.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: uiLerp(13, 15, settle),
                            fontWeight: FontWeight.w600,
                            color: palette.foreground)),
                  )),
            ]);
          },
        )),
      );

  double uiLerp(double start, double end, double t) =>
      start + (end - start) * t;

  final _discoveryRingAnchor = GlobalKey();
  late final _ringTravel = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 300), value: 1);
  Rect? _ringFrom, _ringTo;

  int _ringPlacement(HostPanel panel) {
    if (!panel.expanded || panel.title != null || !panel.snapshot.scanning)
      return 0;
    if (panel.snapshot.discovered.isNotEmpty) return 1;
    return panel.snapshot.saved.isNotEmpty ? 2 : 3;
  }

  void _morphDiscoveryRing(HostPanel old) {
    if (_duration(context) == Duration.zero ||
        _ringPlacement(old) == 0 ||
        _ringPlacement(widget) == 0 ||
        _ringPlacement(old) == _ringPlacement(widget)) return;
    final current = _bounds(_discoveryRingAnchor);
    if (current == null) return;
    final previousFrom = _ringFrom, previousTo = _ringTo;
    _ringFrom = previousFrom != null && previousTo != null
        ? Rect.lerp(previousFrom, previousTo,
            Curves.easeOutCubic.transform(_ringTravel.value))
        : current;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _ringPlacement(widget) == 0) return;
      _ringTo = _bounds(_discoveryRingAnchor);
      if (_ringTo != null) unawaited(_ringTravel.forward(from: 0));
    });
  }

  Widget _discoveryRing(double size) => SizedBox.square(
        key: _discoveryRingAnchor,
        dimension: size,
        child: AnimatedBuilder(
          animation: _ringTravel,
          child: _ring(size),
          builder: (context, child) {
            final from = _ringFrom, to = _ringTo;
            if (from == null || to == null || _ringTravel.value == 1)
              return child!;
            final current = Rect.lerp(
                from, to, Curves.easeOutCubic.transform(_ringTravel.value))!;
            return Transform.translate(
                offset: current.center - to.center,
                child: Transform.scale(
                    scale: current.width / to.width, child: child));
          },
        ),
      );

  var _rows = <List<String>>[];
  var _column = 0;
  var _focusRequest = 0;
  var _lastAction = _primary;
  bool _managing = false, _controller = false;
  String? _held, _touchSource;
  List<String>? _draft;
  String? _localFocusPc;

  FocusNode _node(String id) =>
      _nodes.putIfAbsent(id, () => FocusNode(debugLabel: 'Host $id'));
  String? get _focused =>
      _nodes.keys.where((id) => _nodes[id]!.hasFocus).firstOrNull;
  bool get _realSelection => widget.title != null;

  Duration _duration(BuildContext context, [int ms = 310]) =>
      MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : Duration(milliseconds: ms);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncClock();
  }

  @override
  void didUpdateWidget(HostPanel old) {
    super.didUpdateWidget(old);
    _morphDiscoveryRing(old);
    _syncClock();
    if (!widget.expanded) {
      _managing = false;
      _clearMove();
      if (old.expanded && ControllerNavigation.activeOf(context)) {
        _requestCollapsed();
      }
    } else if (_managing && widget.snapshot.saved.isEmpty) {
      _managing = false;
      _clearMove();
      _focusInitial();
    } else if (widget.expanded &&
        (!old.expanded ||
            old.title != widget.title ||
            old.pending != widget.pending ||
            old.closing != widget.closing ||
            old.primary?.label != widget.primary?.label)) {
      if (_flight == null) _focusInitial();
    } else if (widget.expanded && _focused != null) {
      final id = _focused!;
      final wasPc = old.snapshot.hosts.any((pc) => pc.uuid == id);
      if (wasPc && !widget.snapshot.hosts.any((pc) => pc.uuid == id)) {
        final previous = old.snapshot.saved.indexWhere((pc) => pc.uuid == id);
        final saved = widget.snapshot.saved;
        if (saved.isNotEmpty) {
          _request(saved[previous.clamp(0, saved.length - 1)].uuid);
        } else {
          _focusInitial();
        }
      }
    }
  }

  void _syncClock() {
    final animate = widget.active &&
        !MediaQuery.disableAnimationsOf(context) &&
        (widget.pending ||
            widget.closing ||
            (widget.expanded && !_realSelection && widget.snapshot.scanning));
    if (animate && !_clock.isAnimating) _clock.repeat();
    if (!animate && _clock.isAnimating) _clock.stop();
  }

  void _requestCollapsed() {
    final ticket = ++_focusRequest;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ticket == _focusRequest && !widget.expanded)
        widget.collapsedFocus.requestFocus();
    });
  }

  bool _focus(String id) {
    final node = _node(id);
    final target = node.context;
    if (target == null || !target.mounted || !node.canRequestFocus)
      return false;
    node.requestFocus();
    if (id == _primary || id == _secondary) _lastAction = id;
    if (widget.snapshot.hosts.any((pc) => pc.uuid == id)) {
      _localFocusPc = id;
      widget.onFocusPc?.call(id);
    }
    unawaited(Scrollable.ensureVisible(target,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd));
    return true;
  }

  void _request(String id) {
    final ticket = ++_focusRequest;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          ticket == _focusRequest &&
          widget.expanded &&
          ControllerNavigation.activeOf(context)) {
        _focus(id);
      }
    });
  }

  void restoreResumeFocus() => _focusInitial();

  Rect? resumeFocusBounds(RenderBox viewport) {
    final node = widget.expanded ? _nodes[_primary] : widget.collapsedFocus;
    final target = node?.hasFocus == true ? node?.context?.findRenderObject() : null;
    if (target is! RenderBox || !target.attached || !target.hasSize) return null;
    return target.localToGlobal(Offset.zero, ancestor: viewport) & target.size;
  }

  void _focusInitial() {
    if (_realSelection) {
      _lastAction = _primary;
      _request(widget.primary != null ? _primary : _row);
      return;
    }
    final saved = widget.snapshot.saved;
    final preferred = _localFocusPc ?? widget.focusedPc;
    final choice = saved.where((pc) => pc.uuid == preferred).firstOrNull ??
        saved.firstOrNull ??
        widget.snapshot.discovered.firstOrNull;
    _request(choice?.uuid ?? _add);
  }

  void shortcut() {
    if (!widget.expanded) {
      widget.onToggle();
    } else if (_managing && _held == null) {
      final pc =
          widget.snapshot.saved.where((pc) => pc.uuid == _focused).firstOrNull;
      if (pc != null) widget.onForget(pc);
    } else if (_focused == null && _held == null) {
      _focusInitial();
    }
  }

  void back() {
    if (_held != null) {
      final id = _held!;
      setState(_clearMove);
      _request(id);
    } else if (_managing) {
      _toggleManage();
    } else {
      widget.onToggle();
    }
  }

  void _clearMove() {
    _held = null;
    _touchSource = null;
    _draft = null;
  }

  void _toggleManage() {
    setState(() {
      _managing = !_managing;
      _clearMove();
    });
    if (_managing) {
      _focusInitial();
    } else {
      _request(_manage);
    }
  }

  void _pick(OriginHost pc) {
    if (!_controller || !_managing) return;
    if (_held == pc.uuid) {
      final order = _draft!;
      setState(_clearMove);
      widget.onOrder(order);
    } else if (_held == null) {
      setState(() {
        _held = pc.uuid;
        _draft = widget.snapshot.saved.map((pc) => pc.uuid).toList();
      });
    }
  }

  void _move(String source, String destination, {required bool commit}) {
    final order = List.of(_draft ?? widget.snapshot.saved.map((pc) => pc.uuid));
    final from = order.indexOf(source), to = order.indexOf(destination);
    if (from < 0 || to < 0 || from == to) return;
    order.insert(to, order.removeAt(from));
    if (commit) {
      widget.onOrder(order);
    } else {
      setState(() => _draft = order);
    }
  }

  bool _navigate(TraversalDirection direction) {
    if (!widget.expanded) return false;
    ++_focusRequest;
    final id = _held ?? _focused;
    if (_realSelection) {
      final bottom = _lastAction == _secondary && widget.secondary != null
          ? _secondary
          : widget.primary != null
              ? _primary
              : widget.secondary != null
                  ? _secondary
                  : _row;
      final next = switch (direction) {
        TraversalDirection.up => _row,
        TraversalDirection.down when id == _row => bottom,
        TraversalDirection.left
            when id == _primary && widget.secondary != null =>
          _secondary,
        TraversalDirection.right
            when id == _secondary && widget.primary != null =>
          _primary,
        _ => id,
      };
      if (next != null) _focus(next);
      return true;
    }
    final rowIndex = _rows.indexWhere((row) => row.contains(id));
    if (rowIndex < 0) {
      _focusInitial();
      return true;
    }
    final row = _rows[rowIndex], index = row.indexOf(id!);
    final horizontal = direction == TraversalDirection.left ||
        direction == TraversalDirection.right;
    final step = direction == TraversalDirection.left ||
            direction == TraversalDirection.up
        ? -1
        : 1;
    final nextRow = rowIndex + step;
    if (horizontal && (index + step < 0 || index + step >= row.length))
      return true;
    if (!horizontal && (nextRow < 0 || nextRow >= _rows.length)) return true;
    final target = horizontal
        ? row[index + step]
        : _rows[nextRow][_column.clamp(0, _rows[nextRow].length - 1)];
    if (_held != null && !widget.snapshot.saved.any((pc) => pc.uuid == target))
      return true;
    if (horizontal) _column = index + step;
    if (_held case final String held) {
      _move(held, target, commit: false);
    } else {
      _focus(target);
    }
    return true;
  }

  @override
  void dispose() {
    _clock.dispose();
    _travel.dispose();
    _ringTravel.dispose();
    _scope.dispose();
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  Widget _target(String id, Widget child,
      {VoidCallback? onTap,
      bool enabled = true,
      double radius = 14,
      bool ringOnly = false}) {
    return ControllerFocusTarget(
      radius: radius,
      color: _held == id ? EchoColors.of(context).green : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        focusNode: _node(id),
        focusColor: ringOnly ? Colors.transparent : null,
        hoverColor: ringOnly ? Colors.transparent : null,
        canRequestFocus: enabled,
        onTap: enabled ? onTap : null,
        child: child,
      ),
    );
  }

  Widget _control(HostPanelAction action, String id,
      {bool iconOnly = false, bool expanded = false}) {
    final palette = EchoColors.of(context);
    final neutral = expanded && action.neutralWhenExpanded;
    final color = action.destructive
        ? Theme.of(context).colorScheme.error
        : id == _primary && !neutral
            ? palette.green
            : palette.foreground;
    final control = Tooltip(
          message: action.label,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(action.icon, color: color, size: 20),
                  if (!iconOnly) ...[
                    const SizedBox(width: 5),
                    Flexible(
                        child: Text(action.label,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: color))),
                  ],
                ]),
          ),
        );
    final motion = action.neutralWhenExpanded ? widget.resumeMotion : null;
    return _target(
        id,
        !action.neutralWhenExpanded ? control : AnimatedBuilder(
          animation: motion ?? kAlwaysDismissedAnimation,
          child: control,
          builder: (context, child) => DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: palette.foreground.withValues(alpha:
                .13 * math.sin(math.pi * ((motion?.value ?? 0) / .24).clamp(0, 1))),
            ),
            child: child,
          ),
        ),
        ringOnly: neutral,
        onTap: action.onTap);
  }

  Widget _divider() =>
      const Divider(indent: 14, endIndent: 14, height: 1, thickness: 1);

  Widget _dot(Color color) => SizedBox.square(
        dimension: 6,
        child: DecoratedBox(
            decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      );

  Widget _ring(double size, {bool amber = false, Widget? child}) =>
      HostLoadingRing(
        clock: _clock,
        size: size,
        amber: amber,
        child: child,
      );

  Widget _identity(double width, bool controller) {
    final palette = EchoColors.of(context);
    final narrow =
        width < 305 || MediaQuery.textScalerOf(context).scale(1) > 1.35;
    final isSelected = _realSelection;
    final action = widget.primary;
    final pendingRow = widget.pending && !widget.closing;
    final expanded = widget.expanded && !pendingRow;
    final bottom = expanded &&
        (widget.primary != null || widget.secondary != null || widget.closing);
    final (title, subtitle) = isSelected
        ? (widget.title!, widget.subtitle ?? '')
        : widget.snapshot.discoveryMessage;
    final rowHeight = widget.cardHeight;
    final hasTopAction = action != null && (!expanded || pendingRow);
    final topActionWidth = narrow || action?.label == 'Cancel' ? 48.0 : 101.0;
    final body = Row(children: [
      const SizedBox(width: 12),
      if (controller && !expanded) ...[
        const ControllerHint('X'),
        const SizedBox(width: 5),
      ],
      SizedBox(
          width: 48,
          height: rowHeight,
          child: Center(
            child: AnimatedSwitcher(
              duration: _duration(context, 180),
              child: widget.portrait != null
                  ? SizedBox(
                      key: ValueKey(title),
                      width: 30,
                      height: 45,
                      child: ClipRRect(
                          borderRadius: BorderRadius.circular(5),
                          child: widget.portrait))
                  : Opacity(
                      key: _selectedIcon,
                      opacity: _flight == null ? 1 : 0,
                      child: HostLoadingRing(
                          clock: widget.pending ? _clock : null,
                          size: 44,
                          amber: widget.amber,
                          child: Icon(
                            Icons.desktop_windows_outlined,
                            color: widget.online
                                ? palette.green
                                : palette.secondaryText,
                            size: 23,
                          ))),
            ),
          )),
      const SizedBox(width: 7),
      Expanded(
          child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Flexible(
                child: Opacity(
                    key: _selectedName,
                    opacity: _flight == null ? 1 : 0,
                    child: Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: palette.foreground)))),
          ]),
          if (subtitle.isNotEmpty)
            Row(children: [
              if (isSelected && !widget.pending && !widget.closing) ...[
                _dot(widget.online ? palette.green : palette.secondaryText),
                const SizedBox(width: 5),
              ],
              Flexible(
                  child: Text(subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12, color: palette.secondaryText))),
            ]),
        ],
      )),
      SizedBox(
          width: hasTopAction ? 8 : 36,
          child: hasTopAction
              ? null
              : Icon(
                  expanded && widget.onDetails != null
                      ? Icons.chevron_right
                      : expanded
                          ? Icons.expand_more
                          : Icons.expand_less,
                  color: palette.secondaryText)),
      const SizedBox(width: 6),
    ]);
    final tap =
        expanded ? widget.onDetails ?? widget.onToggle : widget.onToggle;
    final row = SizedBox(
      height: rowHeight,
      child: Padding(
        padding: EdgeInsets.only(right: hasTopAction ? topActionWidth : 0),
        child: widget.expanded
            ? _target(_row, body, onTap: pendingRow ? null : tap)
            : ControllerFocusTarget(
                radius: androidBubbleRadius,
                child: InkWell(
                    focusNode: widget.collapsedFocus, onTap: tap, child: body)),
      ),
    );
    // Keep the primary input mounted while it moves between the compact row
    // and the action bar. Its focus geometry follows the painted position.
    return Stack(children: [
      Column(mainAxisSize: MainAxisSize.min, children: [
        row,
        if (bottom) ...[
          _divider(),
          SizedBox(
              height: 50,
              child: widget.closing
                  ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      _ring(19),
                      const SizedBox(width: 9),
                      const Text('Closing game…'),
                    ])
                  : widget.secondary == null
                      ? null
                      : Align(
                          alignment: Alignment.centerLeft,
                          child: SizedBox(
                            width: action == null ? width : width / 2,
                            child: _control(widget.secondary!, _secondary,
                                iconOnly: width < 260),
                          ))),
        ],
        if (expanded && widget.notice != null)
          Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Text(
                widget.notice!,
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.secondaryText, fontSize: 12),
              )),
      ]),
      if (action != null && !widget.closing)
        AnimatedPositioned(
          key: const ValueKey('host-moving-primary'),
          duration: _duration(context),
          curve: Curves.easeOutCubic,
          top: bottom ? rowHeight + 1 : (rowHeight - 48) / 2,
          right: bottom ? 4 : 5,
          width: bottom
              ? (widget.secondary == null ? width - 8 : width / 2 - 4)
              : topActionWidth,
          height: 48,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: bottom && !action.neutralWhenExpanded
                  ? palette.green.withValues(alpha: .07)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(14),
            ),
            child: _control(action, _primary,
                expanded: expanded,
                iconOnly: !bottom && (narrow || action.label == 'Cancel')),
          ),
        ),
    ]);
  }

  Widget _pcFace(OriginHost pc, bool saved, bool controller, double diameter,
      {bool feedback = false}) {
    final palette = EchoColors.of(context);
    final grabbed = _held == pc.uuid;
    final circle = Container(
      key: feedback ? null : _icons.putIfAbsent(pc.uuid, GlobalKey.new),
      width: diameter,
      height: diameter,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: palette.secondaryText.withValues(alpha: saved ? .12 : .08),
        border: grabbed ? Border.all(color: palette.green, width: 2) : null,
      ),
      alignment: Alignment.center,
      child: Icon(Icons.desktop_windows_outlined,
          size: 27, color: palette.foreground),
    );
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Stack(clipBehavior: Clip.none, children: [
        circle,
        if (!saved)
          Positioned(
              right: -3, bottom: -3, child: _badge(Icons.add, palette.green)),
        if (saved && _managing && !controller && !feedback)
          Positioned(
              right: -11,
              top: -11,
              child: ExcludeFocus(
                  child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => widget.onForget(pc),
                child: Semantics(
                    button: true,
                    label: 'Forget ${pc.name}',
                    child: SizedBox.square(
                      dimension: 48,
                      child: Center(
                          child: _badge(Icons.remove,
                              Theme.of(context).colorScheme.error)),
                    )),
              ))),
      ]),
      const SizedBox(height: 6),
      Text(pc.name,
          key: feedback ? null : _names.putIfAbsent(pc.uuid, GlobalKey.new),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      const SizedBox(height: 3),
      AnimatedSwitcher(
        duration: _duration(context, 170),
        child: _managing && saved
            ? SizedBox(
                key: const ValueKey('drag-handle'),
                height: MediaQuery.textScalerOf(context).scale(15),
                child: Icon(grabbed ? Icons.open_with : Icons.drag_indicator,
                    size: 15, color: palette.secondaryText))
            : Row(
                key: const ValueKey('availability'),
                mainAxisSize: MainAxisSize.min,
                children: [
                    if (saved) ...[
                      _dot(pc.online ? palette.green : palette.secondaryText),
                      const SizedBox(width: 5)
                    ],
                    Flexible(
                        child: Text(saved ? pc.connectionLabel : 'Pair',
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                            style: TextStyle(
                                fontSize: 11, color: palette.secondaryText))),
                  ]),
      ),
    ]);
  }

  Widget _badge(IconData icon, Color color) => DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Color.alphaBlend(color.withValues(alpha: .19),
              EchoColors.of(context).panelMaterial),
          border: Border.all(
              color: EchoColors.of(context).panelMaterial, width: 1.5),
        ),
        child: SizedBox.square(
            dimension: 21, child: Icon(icon, color: color, size: 14)),
      );

  Widget _grid(List<OriginHost> pcs, double width, int columns,
      {required bool saved, required bool controller}) {
    final scale = MediaQuery.textScalerOf(context);
    final columnWidth = width / columns;
    final diameter = math.min(66.0, columnWidth - 14);
    final height = diameter + scale.scale(42) + 22;
    final rows = (pcs.length / columns).ceil();
    return SizedBox(
        height: rows * height,
        child: Stack(clipBehavior: Clip.none, children: [
          for (var i = 0; i < pcs.length; i++)
            _gridItem(pcs[i], i, pcs.length, columns, width, columnWidth,
                height, diameter, saved, controller),
        ]));
  }

  Widget _gridItem(
      OriginHost pc,
      int index,
      int count,
      int columns,
      double width,
      double columnWidth,
      double height,
      double diameter,
      bool saved,
      bool controller) {
    final row = index ~/ columns;
    final inRow = math.min(columns, count - row * columns);
    final appearing = !saved && _seenNearby.add(pc.uuid);
    Widget tile = _target(
        pc.uuid,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
          child: _pcFace(pc, saved, controller, diameter),
        ),
        enabled: !_managing || saved, onTap: () {
      if (_managing) {
        _pick(pc);
      } else {
        _localFocusPc = pc.uuid;
        widget.onFocusPc?.call(pc.uuid);
        _selectTile(pc);
      }
    });
    if (_managing && saved && !controller) {
      final contents = tile;
      tile = DragTarget<String>(
        onWillAcceptWithDetails: (details) {
          if (_touchSource != details.data) return false;
          if (details.data != pc.uuid)
            _move(details.data, pc.uuid, commit: false);
          return true;
        },
        onAcceptWithDetails: (details) {
          if (_touchSource == details.data && _draft != null) {
            widget.onOrder(List.of(_draft!));
          }
        },
        builder: (context, candidates, rejected) => LongPressDraggable<String>(
          data: pc.uuid,
          onDragStarted: () => setState(() {
            _touchSource = pc.uuid;
            _draft = widget.snapshot.saved.map((item) => item.uuid).toList();
          }),
          onDragEnd: (_) {
            if (mounted) setState(_clearMove);
          },
          feedback: Material(
              type: MaterialType.transparency,
              child: SizedBox(
                  width: columnWidth,
                  child: _pcFace(pc, true, false, diameter, feedback: true))),
          childWhenDragging:
              Opacity(opacity: .3, child: tileFace(pc, diameter)),
          child: contents,
        ),
      );
    }
    return AnimatedPositioned(
      key: ValueKey(pc.uuid),
      duration: _duration(context, 220),
      curve: Curves.easeOutCubic,
      left: (width - inRow * columnWidth) / 2 + columnWidth * (index % columns),
      top: row * height,
      width: columnWidth,
      height: height,
      child: _Materialising(
          key: ValueKey(pc.uuid),
          animate: appearing,
          duration: _duration(context, 360),
          child: tile),
    );
  }

  Widget tileFace(OriginHost pc, double diameter) =>
      _pcFace(pc, true, false, diameter, feedback: true);

  Iterable<List<String>> _deviceRows(
      List<OriginHost> devices, int columns) sync* {
    for (var i = 0; i < devices.length; i += columns) {
      yield devices.skip(i).take(columns).map((pc) => pc.uuid).toList();
    }
  }

  Widget _directory(double width, bool controller) {
    final palette = EchoColors.of(context);
    final snapshot = widget.snapshot;
    final byId = {for (final pc in snapshot.saved) pc.uuid: pc};
    final saved = _draft == null
        ? snapshot.saved
        : [
            for (final id in _draft!)
              if (byId[id] case final pc?) pc,
            ...snapshot.saved.where((pc) => !_draft!.contains(pc.uuid)),
          ];
    final nearby = snapshot.discovered;
    final empty = saved.isEmpty && nearby.isEmpty;
    final columns =
        (width / (MediaQuery.textScalerOf(context).scale(1) > 1.5 ? 112 : 91))
            .floor()
            .clamp(2, 5);
    _rows = [
      if (!_managing) [_collapse],
      if (saved.isNotEmpty) ...[
        [_manage],
        ..._deviceRows(saved, columns)
      ],
      if (!_managing) ...[
        ..._deviceRows(nearby, columns),
        [_add]
      ],
    ];
    final innerWidth = width - 24;
    final hint = _held == null
        ? [('A', 'Move'), ('X', 'Forget'), ('B', 'Done')]
        : [('A', 'Drop'), ('B', 'Cancel')];
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(
          padding: const EdgeInsets.only(left: 16, right: 8),
          child: Row(children: [
            const Expanded(
                child: Text('Hosts',
                    style:
                        TextStyle(fontSize: 17, fontWeight: FontWeight.w600))),
            _target(
                _collapse,
                const SizedBox.square(
                    dimension: 48, child: Icon(Icons.expand_more)),
                onTap: back,
                enabled: !_managing),
          ])),
      if (empty)
        Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 18),
            child: Column(children: [
              SizedBox.square(
                  dimension: 70,
                  child: Stack(alignment: Alignment.center, children: [
                    if (snapshot.scanning) _discoveryRing(70),
                    const Icon(Icons.desktop_windows_outlined, size: 30),
                  ])),
              const SizedBox(height: 9),
              Text(
                  snapshot.scanning
                      ? 'Finding PCs'
                      : snapshot.error ?? 'No PCs found',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(
                  snapshot.scanning
                      ? widget.prolonged
                          ? 'No PCs found yet'
                          : 'Searching your network'
                      : 'Check that your PC is online',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: palette.secondaryText, fontSize: 12)),
            ])),
      if (saved.isNotEmpty) ...[
        Padding(
            padding: const EdgeInsets.only(left: 16, right: 12),
            child: Row(children: [
              const Expanded(
                  child: Text('Your PCs',
                      style: TextStyle(fontWeight: FontWeight.w600))),
              _target(
                  _manage,
                  SizedBox(
                      width: math.min(
                          120.0, MediaQuery.textScalerOf(context).scale(76)),
                      height: 48,
                      child: Center(
                        child: Text(_managing ? 'Done' : 'Manage',
                            style: TextStyle(color: palette.green)),
                      )),
                  onTap: _toggleManage),
            ])),
        _grid(saved, innerWidth, columns, saved: true, controller: controller),
        if (_managing)
          Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: controller
                  ? Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 13,
                      runSpacing: 5,
                      children: [
                          for (final (glyph, label) in hint)
                            Row(mainAxisSize: MainAxisSize.min, children: [
                              ControllerHint(glyph),
                              const SizedBox(width: 5),
                              Text(label,
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: palette.secondaryText)),
                            ]),
                        ])
                  : Text('Drag to reorder · Tap minus to forget',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: palette.secondaryText, fontSize: 11))),
      ],
      if (nearby.isNotEmpty) ...[
        if (saved.isNotEmpty) _divider(),
        Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Row(children: [
              const Expanded(
                  child: Text('Nearby PCs',
                      style: TextStyle(fontWeight: FontWeight.w600))),
              if (snapshot.scanning) _discoveryRing(17),
            ])),
        _grid(nearby, innerWidth, columns,
            saved: false, controller: controller),
      ] else if (saved.isNotEmpty &&
          (snapshot.scanning || snapshot.error != null)) ...[
        _divider(),
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (snapshot.scanning) ...[
                  _discoveryRing(17),
                  const SizedBox(width: 8)
                ],
                Flexible(
                    child: Text(snapshot.error ?? 'Finding nearby PCs…',
                        style: TextStyle(
                            color: palette.secondaryText, fontSize: 12))),
              ],
            )),
      ],
      if (widget.notice != null)
        Padding(
            padding: const EdgeInsets.all(8),
            child: Text(widget.notice!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: palette.secondaryText))),
      _divider(),
      _target(
          _add,
          SizedBox(
              height: 52,
              child:
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.add, size: 19, color: palette.green),
                const SizedBox(width: 6),
                Flexible(
                    child: Text('Add manually',
                        style: TextStyle(color: palette.foreground))),
              ])),
          onTap: widget.onAdd,
          enabled: !_managing),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final controller = ControllerNavigation.activeOf(context);
    if (_controller != controller) {
      _controller = controller;
      if (!controller || _touchSource != null) _clearMove();
      if (controller && widget.expanded && _focused == null) _focusInitial();
    }
    final pane = widget.viewport;
    final directory = widget.expanded && !_realSelection;
    final inset = pane.width < 330 ? 12.0 : 20.0;
    final maximum = math.max(0.0, pane.width - inset * 2);
    // Opening the directory changes its height. Keep both edges anchored
    // to the collapsed card, even when discovery changes the number of PCs.
    final width = pane.width < 600
        ? maximum
        : math.min(maximum, widget.portrait == null ? 340.0 : 460.0);
    final expanded = widget.expanded;
    final duration = _duration(context);
    return LayoutBuilder(
        builder: (context, limits) => Stack(key: _canvas, children: [
              if (widget.resumeMotion == null) Positioned.fill(
                  child: IgnorePointer(
                      ignoring: !expanded || widget.pending,
                      child: GestureDetector(
                        excludeFromSemantics: true,
                        onTap: back,
                        child: AnimatedContainer(
                            duration: duration,
                            color: Colors.black.withValues(
                                alpha: expanded && !widget.pending ? .38 : 0)),
                      ))),
              AnimatedPositioned(
                duration: duration,
                curve: Curves.easeOutCubic,
                right: (limits.maxWidth - pane.right + inset)
                    .clamp(0, double.infinity),
                bottom: (limits.maxHeight - pane.bottom + 10)
                    .clamp(0, double.infinity),
                child: AnimatedContainer(
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  width: width,
                  child: LayoutBuilder(builder: (context, constraints) {
                    final liveWidth = constraints.maxWidth;
                    final content = ConstrainedBox(
                      constraints: BoxConstraints(
                          maxHeight: math
                              .max(
                                  math.min(
                                      pane.height - 20, widget.cardHeight + 52),
                                  pane.height * .70)
                              .clamp(0, double.infinity)),
                      child: Actions(
                        actions: {
                          ControllerGridMoveIntent:
                              CallbackAction<ControllerGridMoveIntent>(
                                  onInvoke: (intent) =>
                                      _navigate(intent.direction)),
                          DismissIntent:
                              CallbackAction<DismissIntent>(onInvoke: (_) {
                            if (widget.expanded) back();
                            return null;
                          }),
                        },
                        child: FocusScope(
                          node: _scope,
                          child: SingleChildScrollView(
                            physics: expanded
                                ? null
                                : const NeverScrollableScrollPhysics(),
                            child: directory
                                ? _directory(liveWidth, controller)
                                : _identity(liveWidth, controller),
                          ),
                        ),
                      ),
                    );
                    final dissolve = widget.resumeMotion?.drive(CurveTween(
                      curve: const Interval(.10, .45, curve: Curves.easeInOut),
                    ));
                    return ClipRRect(
                      key: widget.geometryKey,
                      borderRadius: BorderRadius.circular(androidBubbleRadius),
                      child: Material(
                        key: widget.surfaceKey,
                        color: Colors.transparent,
                        shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(androidBubbleRadius)),
                        clipBehavior: Clip.antiAlias,
                        child: Stack(children: [
                          if (widget.resumeMotion == null)
                            Positioned.fill(
                              child: OriginMaterial(active: widget.active)),
                          if (duration == Duration.zero)
                            FadeTransition(opacity: dissolve == null
                                ? kAlwaysCompleteAnimation : ReverseAnimation(dissolve), child: content)
                          else
                            AnimatedSize(
                              duration: duration,
                              curve: Curves.easeOutCubic,
                              alignment: Alignment.topCenter,
                              child: FadeTransition(opacity: dissolve == null
                                  ? kAlwaysCompleteAnimation : ReverseAnimation(dissolve), child: content),
                            ),
                        ]),
                      ),
                    );
                  }),
                ),
              ),
              if (_flight != null && _realSelection)
                Positioned.fill(child: _selectionTravel()),
            ]));
  }
}

class _Materialising extends StatelessWidget {
  const _Materialising(
      {super.key,
      required this.animate,
      required this.duration,
      required this.child});
  final bool animate;
  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: animate ? 0 : 1, end: 1),
        duration: duration,
        curve: Curves.easeOutCubic,
        child: child,
        builder: (context, progress, child) =>
            Opacity(opacity: progress, child: child),
      );
}

class HostLoadingRing extends StatelessWidget {
  const HostLoadingRing(
      {super.key,
      required this.clock,
      required this.size,
      this.amber = false,
      this.child});
  final Animation<double>? clock;
  final double size;
  final bool amber;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final light = Theme.of(context).brightness == Brightness.light;
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: amber ? hostAmber : EchoColors.of(context).green),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 190),
      child: child,
      builder: (context, color, child) => SizedBox.square(
          dimension: size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (clock != null)
                Positioned.fill(
                    child: RepaintBoundary(
                  child: CustomPaint(
                      painter: _HostRingPainter(clock!, color!, light)),
                )),
              if (child != null) child,
            ],
          )),
    );
  }
}

class _HostRingPainter extends CustomPainter {
  _HostRingPainter(this.clock, this.color, this.light) : super(repaint: clock);
  final Animation<double> clock;
  final Color color;
  final bool light;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 2;
    if (radius <= 0) return;
    final bounds = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = color.withValues(alpha: .22);
    canvas.drawCircle(center, radius, paint);
    final phase = clock.value * math.pi * 2 - math.pi / 2;
    const sweep = 1.45;
    paint.shader = SweepGradient(
      transform: GradientRotation(phase - sweep),
      colors: [
        color.withValues(alpha: 0),
        color,
        color.withValues(alpha: 0),
        color.withValues(alpha: 0)
      ],
      stops: const [0, .18, .231, 1],
    ).createShader(bounds);
    canvas.drawArc(bounds, phase - sweep, sweep, false, paint);
    paint.maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
    paint.strokeWidth = light ? 2 : 3;
    canvas.drawArc(bounds, phase - sweep, sweep, false, paint);
  }

  @override
  bool shouldRepaint(_HostRingPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.light != light;
}

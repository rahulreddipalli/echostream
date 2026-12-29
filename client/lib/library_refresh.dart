import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;

import 'echo_material.dart';

typedef LibraryRefreshResult = ({int removed, int added});

class LibraryRefresh extends StatefulWidget {
  const LibraryRefresh(
      {super.key, required this.onRefresh, required this.builder});

  final Future<LibraryRefreshResult?> Function()? onRefresh;
  final Widget Function(
      BuildContext context, ScrollPhysics physics, bool refreshVisible) builder;

  @override
  State<LibraryRefresh> createState() => LibraryRefreshState();
}

class LibraryRefreshState extends State<LibraryRefresh>
    with TickerProviderStateMixin {
  static const _threshold = 72.0;
  static const _resultHold = Duration(seconds: 1);
  late final _glow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  late final _shortcutPull = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  )..addListener(() => setState(() {}));
  bool _eligibleDrag = false;
  bool _refreshing = false;
  double _drag = 0;
  String? _feedback;
  bool _failed = false;

  bool get _showingResult => _feedback != null;
  bool get canStart => widget.onRefresh != null &&
      !_refreshing && !_showingResult && !_shortcutPull.isAnimating;
  double get _pullHeight => math.max(
      _threshold * _shortcutPull.value,
      math.min(_threshold, 84 * (1 - math.exp(-_drag / 65))));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateGlow();
  }

  @override
  void dispose() {
    _shortcutPull.dispose();
    _glow.dispose();
    super.dispose();
  }

  void _updateGlow() {
    if (_refreshing && !MediaQuery.disableAnimationsOf(context)) {
      if (!_glow.isAnimating) _glow.repeat();
    } else {
      _glow.stop();
    }
  }

  Future<void> refreshFromShortcut(bool Function() isCurrent) async {
    if (!canStart || !isCurrent()) return;
    if (!MediaQuery.disableAnimationsOf(context)) {
      _eligibleDrag = false;
      _drag = 0;
      try {
        await _shortcutPull.animateTo(1, curve: Curves.easeOutCubic).orCancel;
      } on TickerCanceled {
        return;
      }
      if (!mounted) return;
      _shortcutPull.reset();
    }
    if (isCurrent()) await _refresh();
  }

  Future<void> _refresh() async {
    final refresh = widget.onRefresh;
    if (!canStart || refresh == null) return;
    setState(() {
      _refreshing = true;
      _eligibleDrag = false;
      _drag = 0;
    });
    _updateGlow();
    final glowMinimum = Future<void>.delayed(const Duration(milliseconds: 300));
    LibraryRefreshResult? result;
    try {
      result = await refresh();
    } catch (_) {
      // Keep failures distinct from a successful refresh with zero changes.
    }
    await glowMinimum;
    if (!mounted) return;
    String games(int count) => '$count ${count == 1 ? 'game' : 'games'}';
    setState(() {
      _refreshing = false;
      _failed = result == null;
      _feedback = switch (result) {
        (:final removed, :final added) =>
          'Refresh complete · ${games(removed)} removed, ${games(added)} added',
        null => 'Couldn’t refresh library',
      };
    });
    _updateGlow();
    await Future<void>.delayed(_resultHold);
    if (mounted) setState(() => _feedback = null);
  }

  bool _onScroll(ScrollNotification event) {
    if (event.depth != 0 || event.metrics.axis != Axis.vertical) return false;
    if (event is ScrollStartNotification) {
      _eligibleDrag = canStart &&
          event.dragDetails != null &&
          event.metrics.extentBefore == 0;
    } else if (event is ScrollEndNotification) {
      _eligibleDrag = false;
      if (_drag > 0) setState(() => _drag = 0);
    } else if (_eligibleDrag &&
        event is OverscrollNotification &&
        event.dragDetails != null) {
      setState(() => _drag = math.max(0.0, _drag - event.overscroll));
      if (_pullHeight >= _threshold) unawaited(_refresh());
    } else if (_eligibleDrag &&
        event is ScrollUpdateNotification &&
        (event.scrollDelta ?? 0) > 0) {
      _eligibleDrag = false;
      if (_drag > 0) setState(() => _drag = 0);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final active = _refreshing || _showingResult;
    final labelStyle =
        Theme.of(context).textTheme.labelLarge?.copyWith(height: 1.3);
    final line =
        MediaQuery.textScalerOf(context).scale(labelStyle?.fontSize ?? 14) *
            1.3;
    final bannerHeight = math.max(58.0, (line * 2).ceilToDouble() + 16);
    final height = active ? bannerHeight : _pullHeight;
    final palette = EchoColors.of(context);
    final color = !active
        ? Colors.white
        : _showingResult && _failed
            ? Theme.of(context).colorScheme.error
            : palette.green;
    return Semantics(
      customSemanticsActions: !canStart
          ? null
          : {
              const CustomSemanticsAction(label: 'Refresh library'): () =>
                  unawaited(_refresh()),
            },
      child: Column(children: [
        AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context) || _eligibleDrag ||
                  _shortcutPull.isAnimating
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          height: height,
          clipBehavior: Clip.hardEdge,
          decoration: const BoxDecoration(),
          child: height == 0
              ? null
              : OverflowBox(
                  alignment: Alignment.bottomCenter,
                  minHeight: bannerHeight,
                  maxHeight: bannerHeight,
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Semantics(
                            liveRegion: active,
                            child: Text(
                              _feedback ??
                                  (_refreshing
                                      ? 'Refreshing library'
                                      : 'Refresh library'),
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: labelStyle,
                            ),
                          ),
                        ),
                        const SizedBox(height: 7),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 5),
                          child: SizedBox(
                            width: double.infinity,
                            height: 4,
                            child: CustomPaint(
                              painter: _RefreshGlow(
                                color: color,
                                progress: active ? 1 : _pullHeight / _threshold,
                                motion: _refreshing &&
                                        !MediaQuery.disableAnimationsOf(context)
                                    ? _glow
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      ]),
                ),
        ),
        Expanded(
            child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: widget.builder(
            context,
            _LibraryPullPhysics(
              remainingPull: () => _eligibleDrag ? _drag : 0.0,
              parent: const AlwaysScrollableScrollPhysics(),
            ),
            height > 0,
          ),
        )),
      ]),
    );
  }
}

class _LibraryPullPhysics extends ClampingScrollPhysics {
  const _LibraryPullPhysics({required this.remainingPull, super.parent});

  final double Function() remainingPull;

  @override
  _LibraryPullPhysics applyTo(ScrollPhysics? ancestor) => _LibraryPullPhysics(
      remainingPull: remainingPull, parent: buildParent(ancestor));

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    final boundary = super.applyBoundaryConditions(position, value);
    if (position.pixels <= position.minScrollExtent &&
        value > position.pixels) {
      final pull = remainingPull();
      if (pull > 0) {
        return math.max(boundary, math.min(pull, value - position.pixels));
      }
    }
    return boundary;
  }
}

class _RefreshGlow extends CustomPainter {
  _RefreshGlow({required this.color, required this.progress, this.motion})
      : super(repaint: motion);

  final Color color;
  final double progress;
  final Animation<double>? motion;

  @override
  void paint(Canvas canvas, Size size) {
    final track = Offset.zero & size;
    final radius = Radius.circular(size.height / 2);
    final fill = RRect.fromRectAndRadius(
        Rect.fromCenter(
            center: track.center,
            width: size.width * progress,
            height: size.height),
        radius);
    canvas.drawRRect(fill, Paint()..color = color.withValues(alpha: .92));
    final animation = motion;
    if (animation == null) {
      canvas.drawRRect(
          fill,
          Paint()
            ..color = color.withValues(alpha: .52)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
      return;
    }
    final beam = size.width * .55;
    final center = (size.width + beam) * animation.value - beam / 2;
    final shader = LinearGradient(colors: [
      color.withValues(alpha: 0),
      Color.lerp(color, Colors.white, .75)!,
      color.withValues(alpha: 0),
    ]).createShader(Rect.fromLTWH(center - beam / 2, 0, beam, size.height));
    canvas.drawRRect(
        fill,
        Paint()
          ..shader = shader
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
    canvas.drawRRect(fill, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(covariant _RefreshGlow oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.progress != progress ||
      oldDelegate.motion != motion;
}

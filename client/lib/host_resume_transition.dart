import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import 'android_layout.dart' show androidBubbleRadius;
import 'echo_material.dart';
import 'host_panel.dart';

const hostResumeDuration = Duration(milliseconds: 430);
const hostResumeContentFade = Interval(.10, .45, curve: Curves.easeInOut);
const hostResumeLibraryFade = Interval(.48, .95);

/// Bridges the rendered Host glass to the black surface used by both players.
/// The player itself stays in its final viewport throughout the handover.
class HostResumeSurface extends StatefulWidget {
  const HostResumeSurface({
    super.key,
    required this.clock,
    required this.source,
    this.focus,
    required this.returnBounds,
    required this.waiting,
  });

  final Animation<double> clock;
  final Rect source;
  final Rect? focus;
  final Rect? Function() returnBounds;
  final bool waiting;

  @override
  State<HostResumeSurface> createState() => _HostResumeSurfaceState();
}

class _HostResumeSurfaceState extends State<HostResumeSurface> {
  Rect? _last, _destination, _segmentStart;
  double _segmentProgress = 0;
  bool _returning = false;

  Rect _bounds(Rect viewport, double progress) {
    final returning = widget.clock.status == AnimationStatus.reverse ||
        widget.clock.isDismissed;
    final destination =
        returning ? widget.returnBounds() ?? widget.source : viewport;
    if (_destination != destination || _returning != returning) {
      if (_last != null) {
        _segmentStart = _last;
        _segmentProgress = progress;
      }
      _destination = destination;
      _returning = returning;
    }
    final remaining = returning ? _segmentProgress : 1 - _segmentProgress;
    final delta = (progress - _segmentProgress).abs();
    final local = remaining <= 0 ? 1.0 : (delta / remaining).clamp(0.0, 1.0);
    return _last = Rect.lerp(_segmentStart ?? widget.source, destination,
        const Cubic(.25, .10, .18, 1).transform(local))!;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, limits) => AnimatedBuilder(
          animation: widget.clock,
          child: widget.waiting ? const _ResumeLoading() : null,
          builder: (context, loading) {
            final phase = widget.clock.value;
            final bounds = _bounds(Offset.zero & limits.biggest, phase);
            final radius = lerpDouble(
                androidBubbleRadius, 0, Curves.easeOut.transform(phase))!;
            final tint = Color.lerp(
                EchoColors.of(context).frostTint,
                Colors.black,
                const Interval(.13, .86, curve: Curves.easeIn)
                    .transform(phase))!;
            final focus = widget.focus;
            final focusOpacity = 1 - hostResumeContentFade.transform(phase);
            return Stack(children: [
              Positioned.fromRect(
                rect: bounds,
                child: RepaintBoundary(
                  child: ClipRRect(
                    key: const ValueKey('host-resume-surface'),
                    borderRadius: BorderRadius.circular(radius),
                    child: Stack(fit: StackFit.expand, children: [
                      if (phase < .13) const OriginMaterial(active: true),
                      ColoredBox(
                          color: tint.withValues(
                        alpha: tint.a * (phase / .13).clamp(0.0, 1.0),
                      )),
                    ]),
                  ),
                ),
              ),
              if (focus != null && focusOpacity > 0)
                Positioned.fromRect(
                  rect: focus.deflate(2),
                  child: DecoratedBox(
                      decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: EchoColors.of(context)
                          .foreground
                          .withValues(alpha: focusOpacity * .65),
                      width: 2,
                    ),
                  )),
                ),
              if (loading != null && phase == 1)
                Positioned.fill(child: Center(child: loading)),
            ]);
          },
        ),
      );
}

class _ResumeLoading extends StatefulWidget {
  const _ResumeLoading();

  @override
  State<_ResumeLoading> createState() => _ResumeLoadingState();
}

class _ResumeLoadingState extends State<_ResumeLoading>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2800));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _clock.stop();
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Resuming…',
        child: HostLoadingRing(clock: _clock, size: 42),
      );
}

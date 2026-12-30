import 'controller_navigation.dart';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'android_layout.dart';
import 'ambient_spill.dart';
import 'artwork.dart';
import 'echo_material.dart';
import 'stream_resolution.dart' show fitCenteredVideo;
import 'game_detail_layout.dart';
import 'game_catalog.dart';
import 'models.dart';
import 'host_panel.dart' show hostAmber;
import 'perimeter_light.dart';

class DemoScene extends StatelessWidget {
  const DemoScene({super.key, required this.game, required this.motion});

  final Game game;
  final Animation<double> motion;

  @override
  Widget build(BuildContext context) {
    final art = (game.steamAppId ?? 0) % _Atmosphere.colors.length;
    return RepaintBoundary(
      child: ClipRect(
        child: AnimatedBuilder(
          animation: motion,
          child: GameArtwork(game: game, asset: GameAsset.landscape),
          builder: (context, artwork) {
            final progress = motion.value;
            return Stack(fit: StackFit.expand, children: [
              FractionalTranslation(
                translation: demoArtDrift(progress),
                child: Transform.scale(scale: demoArtZoom, child: artwork),
              ),
              CustomPaint(painter: _Atmosphere(progress, art)),
            ]);
          },
        ),
      ),
    );
  }
}

class _Atmosphere extends CustomPainter {
  const _Atmosphere(this.progress, this.art);
  final double progress;
  final int art;

  static const colors = [
    Color(0xffaec3ff),
    Color(0xfffdd59e),
    Color(0xffbef1ff),
    Color(0xffffa86a),
    Color(0xffb1f8e0),
    Color(0xfffbdcf1),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final rain = art == 0;
    final paint = Paint()
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < (rain ? 48 : 23); i++) {
      final x = ((i * 0.618 + progress * (rain ? 1 : 2)) % 1) * size.width;
      final y = ((i * 0.287 + progress * (rain ? 5 : 1)) % 1) * size.height;
      final fade = math.sin(math.pi * x / size.width) *
          math.sin(math.pi * y / size.height);
      paint.color = colors[art]
          .withValues(alpha: (rain ? 0.30 : 0.52) * fade.clamp(0, 1));
      if (rain) {
        canvas.drawLine(Offset(x, y), Offset(x + 3, y + 7 + i % 12), paint);
      } else {
        canvas.drawCircle(Offset(x, y), 0.6 + i % 3 * 0.37, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Atmosphere oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.art != art;
}

class StreamFormat {
  const StreamFormat(this.width, this.height, this.fps, this.bitrateMbps,
      {this.encoding = 'Auto', this.hdr = false});

  final int width;
  final int height;
  final num fps;
  final num bitrateMbps;
  final String encoding;
  final bool hdr;

  String get dimensions => '$width × $height × ${_displayNumber(fps)}Hz';
  String get videoQuality =>
      '$encoding · ${_displayNumber(bitrateMbps)} Mbps · ${hdr ? "HDR" : "SDR"}';

  double get aspectRatio => width / height;

  static String _displayNumber(num value) =>
      value.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');
}

class InlineGamePlayer extends StatelessWidget {
  const InlineGamePlayer({
    super.key,
    required this.aspectRatio,
    required this.fullscreen,
    required this.video,
    this.artwork,
    required this.details,
    this.keepArtworkSize = false,
    this.detailLayout,
    this.controls,
    this.inlinePane,
    this.artworkBoundsKey,
    this.instantFullscreen = false,
    this.coverArtwork = false,
    this.coverVideoWithArtwork = false,
    this.retainVideoOnExit = true,
    this.onVideoPainted,
    this.fullscreenVideoBounds,
    this.metrics,
    this.videoCurtain,
    this.onTransitionEnd,
  });

  static const transitionDuration = Duration(milliseconds: 320);

  static bool usesLandscapeDetails(Size pane) =>
      pane.width >= 360 && pane.width > pane.height;
  final double aspectRatio;
  final bool fullscreen;
  final Widget? video;
  final Widget? artwork;
  final Widget details;
  final GameDetailLayout? detailLayout;
  final Widget? controls;
  final bool keepArtworkSize;
  final Rect? inlinePane;
  final GlobalKey? artworkBoundsKey;
  final bool instantFullscreen;
  final bool coverArtwork;
  final bool coverVideoWithArtwork, retainVideoOnExit;
  final VoidCallback? onVideoPainted;
  final Rect Function(Size)? fullscreenVideoBounds;
  final ValueListenable<String?>? metrics;
  final Animation<double>? videoCurtain;
  final VoidCallback? onTransitionEnd;

  @override
  Widget build(BuildContext context) {
    final duration =
        instantFullscreen || MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : transitionDuration;
    return TweenAnimationBuilder<double>(
      onEnd: onTransitionEnd,
      tween: Tween(end: fullscreen ? 1 : 0),
      duration: duration,
      curve: Curves.easeInOutCubic,
      builder: (context, expansion, _) => ClipRect(
        child: _GamePageLayout(
          aspectRatio: artwork == null ? aspectRatio : 16 / 9,
          expansion: expansion,
          keepArtworkSize: keepArtworkSize,
          detailLayout: detailLayout,
          inlinePane: inlinePane,
          previewScale:
              MediaQuery.textScalerOf(context).scale(1).clamp(1, 3).toDouble(),
          children: [
            ExcludeSemantics(
              excluding: fullscreen,
              child: ExcludeFocus(
                excluding: fullscreen,
                child: IgnorePointer(ignoring: fullscreen, child: details),
              ),
            ),
            ClipRect(
              key: const ValueKey('game-player'),
              child: SizedBox.expand(
                key: artworkBoundsKey,
                child: Stack(fit: StackFit.expand, children: [
                  ColoredBox(
                    color: Colors.black,
                    child: _PlayerLayers(
                      artwork: artwork,
                      skipArtworkFade: instantFullscreen || videoCurtain != null,
                      coverArtwork: coverArtwork,
                      coverVideoWithArtwork: coverVideoWithArtwork,
                      retainVideoOnExit: retainVideoOnExit,
                      video: video == null
                          ? null
                          : _VideoPaintSignal(
                              onPainted: onVideoPainted,
                              child: video!,
                            ),
                      aspectRatio: aspectRatio,
                      videoBounds: expansion == 1 ? fullscreenVideoBounds : null,
                      metrics: metrics,
                    ),
                  ),
                  if (videoCurtain case final curtain?)
                    IgnorePointer(
                      child: FadeTransition(
                        opacity: curtain,
                        child: const ColoredBox(color: Colors.black),
                      ),
                    ),
                  if (controls != null) controls!,
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoPaintSignal extends SingleChildRenderObjectWidget {
  const _VideoPaintSignal({required this.onPainted, required super.child});

  final VoidCallback? onPainted;

  @override
  _RenderVideoPaintSignal createRenderObject(BuildContext context) =>
      _RenderVideoPaintSignal()..onPainted = onPainted;

  @override
  void updateRenderObject(
      BuildContext context, _RenderVideoPaintSignal renderObject) {
    renderObject.onPainted = onPainted;
  }
}

class _RenderVideoPaintSignal extends RenderProxyBox {
  VoidCallback? onPainted;

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    final callback = onPainted;
    if (callback == null || size.isEmpty) return;
    onPainted = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached) callback();
    });
  }
}

class _PlayerLayers extends StatefulWidget {
  const _PlayerLayers(
      {required this.artwork,
      required this.video,
      required this.aspectRatio,
      required this.skipArtworkFade,
      required this.coverArtwork,
      required this.coverVideoWithArtwork,
      required this.retainVideoOnExit,
      this.metrics,
      this.videoBounds});

  final Widget? artwork;
  final Widget? video;
  final double aspectRatio;
  final bool skipArtworkFade;
  final bool coverArtwork;
  final bool coverVideoWithArtwork, retainVideoOnExit;
  final Rect Function(Size)? videoBounds;
  final ValueListenable<String?>? metrics;

  @override
  State<_PlayerLayers> createState() => _PlayerLayersState();
}

class _PlayerLayersState extends State<_PlayerLayers> {
  Widget? _lastVideo;
  double? _lastVideoAspect;

  @override
  void didUpdateWidget(covariant _PlayerLayers oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.video == null && widget.artwork != null && oldWidget.retainVideoOnExit) {
      if (oldWidget.video != null) _lastVideoAspect = oldWidget.aspectRatio;
      _lastVideo = oldWidget.video ?? _lastVideo;
    } else {
      _lastVideo = null;
      _lastVideoAspect = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final video = widget.video ?? (reducedMotion ? null : _lastVideo);
    return Stack(fit: StackFit.expand, children: [
      if (video != null)
        LayoutBuilder(builder: (context, limits) {
          final viewport = Offset.zero & limits.biggest;
          final bounds = widget.videoBounds?.call(limits.biggest) ??
              fitCenteredVideo(viewport, _lastVideoAspect ?? widget.aspectRatio);
          return Stack(fit: StackFit.expand, children: [
            Positioned.fromRect(rect: bounds, child: video),
            if (widget.metrics case final metrics?)
              Positioned.fromRect(
                rect: bounds,
                child: IgnorePointer(
                  child: ValueListenableBuilder<String?>(
                    valueListenable: metrics,
                    builder: (context, text, _) => text == null || text.isEmpty
                        ? const SizedBox.shrink()
                        : Align(
                            alignment: AlignmentDirectional.topStart,
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: Colors.black87,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 5),
                                  child: Text(
                                    text.replaceAll('\t', '  '),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
                ),
              ),
          ]);
        }),
      if (widget.artwork != null)
        IgnorePointer(
          child: AnimatedOpacity(
            opacity: (widget.video == null || widget.coverVideoWithArtwork) && !widget.coverArtwork ? 1 : 0,
            duration: reducedMotion || widget.skipArtworkFade
                ? Duration.zero
                : const Duration(milliseconds: 500),
            curve: Curves.easeInOut,
            onEnd: reducedMotion
                ? null
                : () {
                    if (widget.video == null && _lastVideo != null) {
                      setState(() {
                        _lastVideo = null;
                        _lastVideoAspect = null;
                      });
                    }
                  },
            child: widget.artwork,
          ),
        ),
    ]);
  }
}

class _GamePageLayout extends MultiChildRenderObjectWidget {
  const _GamePageLayout({
    required this.aspectRatio,
    required this.expansion,
    required this.previewScale,
    required this.keepArtworkSize,
    required this.detailLayout,
    required this.inlinePane,
    required super.children,
  });

  final double aspectRatio;
  final double expansion;
  final double previewScale;
  final bool keepArtworkSize;
  final GameDetailLayout? detailLayout;
  final Rect? inlinePane;

  @override
  _RenderGamePage createRenderObject(BuildContext context) => _RenderGamePage(
      aspectRatio,
      expansion,
      previewScale,
      keepArtworkSize,
      inlinePane,
      detailLayout);

  @override
  void updateRenderObject(BuildContext context, _RenderGamePage renderObject) {
    renderObject.updateGeometry(aspectRatio, expansion, previewScale,
        keepArtworkSize, inlinePane, detailLayout);
  }
}

class _GamePageParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderGamePage extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _GamePageParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _GamePageParentData> {
  _RenderGamePage(this._aspectRatio, this._expansion, this._previewScale,
      this._keepArtworkSize, this._inlinePane, this._detailLayout);

  static const _previewLimit = .7;

  double _aspectRatio;
  double _expansion;
  double _previewScale;
  bool _keepArtworkSize;
  Rect? _inlinePane;
  GameDetailLayout? _detailLayout;

  void updateGeometry(double aspectRatio, double expansion, double previewScale,
      bool keepArtworkSize, Rect? inlinePane, GameDetailLayout? detailLayout) {
    if (aspectRatio == _aspectRatio &&
        expansion == _expansion &&
        previewScale == _previewScale &&
        keepArtworkSize == _keepArtworkSize &&
        inlinePane == _inlinePane &&
        detailLayout == _detailLayout) return;
    _aspectRatio = aspectRatio;
    _expansion = expansion;
    _previewScale = previewScale;
    _keepArtworkSize = keepArtworkSize;
    _inlinePane = inlinePane;
    _detailLayout = detailLayout;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _GamePageParentData) {
      child.parentData = _GamePageParentData();
    }
  }

  @override
  void performLayout() {
    size = constraints.biggest;
    final details = firstChild!;
    final player = childAfter(details)!;
    final pane = _inlinePane ?? (Offset.zero & size);
    final geometry = _detailLayout;
    if (geometry != null) {
      details.layout(BoxConstraints.tight(geometry.info.size));
      _position(details, pane.topLeft + geometry.info.topLeft);
      final frame = Rect.lerp(
          geometry.player.shift(pane.topLeft), Offset.zero & size, _expansion)!;
      player.layout(BoxConstraints.tight(frame.size));
      _position(player, frame.topLeft);
      return;
    }
    final stackedDetailsWidth = math.min(pane.width, 720.0);
    final preferredHeight =
        math.min(pane.width / _aspectRatio, pane.height * _previewLimit) /
            _previewScale;
    final requiredHeight = _keepArtworkSize
        ? 0.0
        : details.getMaxIntrinsicHeight(stackedDetailsWidth);
    final sideBySide = _keepArtworkSize
        ? InlineGamePlayer.usesLandscapeDetails(pane.size)
        : pane.width > pane.height &&
            (pane.height < 480 ||
                preferredHeight + requiredHeight > pane.height);
    final minimumInfoWidth = math.min(
      240.0 + (_previewScale - 1) * 72,
      math.max(0.0, pane.width - 144),
    );
    var sideDetailsWidth = _keepArtworkSize
        ? math.max(minimumInfoWidth, pane.width - pane.height * _aspectRatio)
        : math.max(
            pane.width * (1 - _previewLimit), math.min(220.0, pane.width / 2));
    if (!_keepArtworkSize &&
        sideBySide &&
        details.getMaxIntrinsicHeight(sideDetailsWidth) > pane.height) {
      sideDetailsWidth = pane.width / 2;
    }

    final mediaColumn = pane.width - sideDetailsWidth;
    final sideArtworkWidth = _keepArtworkSize
        ? math.min(mediaColumn, pane.height * _aspectRatio)
        : mediaColumn;
    final sideArtworkHeight =
        _keepArtworkSize ? sideArtworkWidth / _aspectRatio : pane.height;
    final stackedArtworkHeight = _keepArtworkSize
        ? math.min(pane.width / _aspectRatio, pane.height * _previewLimit)
        : math.min(
            preferredHeight, math.max(0.0, pane.height - requiredHeight));
    final stackedArtworkWidth =
        _keepArtworkSize ? stackedArtworkHeight * _aspectRatio : pane.width;
    final inline = sideBySide
        ? Rect.fromLTWH(
            (mediaColumn - sideArtworkWidth) / 2,
            (pane.height - sideArtworkHeight) / 2,
            sideArtworkWidth,
            sideArtworkHeight,
          )
        : Rect.fromLTWH(
            (pane.width - stackedArtworkWidth) / 2,
            0,
            stackedArtworkWidth,
            stackedArtworkHeight,
          );
    final detailsWidth = sideBySide ? sideDetailsWidth : stackedDetailsWidth;
    final detailsOffset = sideBySide
        ? Offset(mediaColumn, 0)
        : Offset((pane.width - detailsWidth) / 2, inline.bottom);
    final detailsHeight = pane.height - detailsOffset.dy;

    details.layout(
        BoxConstraints.tightFor(width: detailsWidth)
            .copyWith(maxHeight: detailsHeight),
        parentUsesSize: true);
    _position(details, pane.topLeft + detailsOffset);

    final frame =
        Rect.lerp(inline.shift(pane.topLeft), Offset.zero & size, _expansion)!;
    player.layout(BoxConstraints.tight(frame.size));
    _position(player, frame.topLeft);
  }

  void _position(RenderBox child, Offset offset) {
    (child.parentData! as _GamePageParentData).offset = offset;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_expansion == 1) {
      final player = lastChild!;
      final data = player.parentData! as _GamePageParentData;
      context.paintChild(player, offset + data.offset);
    } else {
      defaultPaint(context, offset);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

class GameLaunchButton extends StatefulWidget {
  const GameLaunchButton({
    super.key,
    required this.label,
    required this.onPressed,
    required this.luminous,
    required this.loading,
    required this.amber,
    required this.active,
    required this.closingAction,
    required this.compactStyle,
    required this.visibleHeight,
    this.leading,
    this.retainFocus = false,
    this.surfaceKey,
    this.autofocus = true,
  });

  final GlobalKey? surfaceKey;
  final String label;
  final VoidCallback? onPressed;
  final bool luminous, loading, amber, active, closingAction;
  final TextStyle compactStyle;
  final double visibleHeight;
  final IconData? leading;
  final bool retainFocus, autofocus;

  @override
  State<GameLaunchButton> createState() => _GameLaunchButtonState();
}

class _GameLaunchButtonState extends State<GameLaunchButton>
    with SingleTickerProviderStateMixin {
  final _artwork = GlobalKey();
  final _states = WidgetStatesController();
  late final _clock = AnimationController(vsync: this, duration: const Duration(seconds: 3));

  static void _ignoreActivation() {}

  void _updateClock() {
    if (widget.loading && widget.active && TickerMode.of(context) &&
        !MediaQuery.disableAnimationsOf(context)) {
      if (!_clock.isAnimating) _clock.repeat();
    } else if (_clock.isAnimating) {
      _clock.reset();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateClock();
  }

  @override
  void didUpdateWidget(GameLaunchButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateClock();
  }

  @override
  void dispose() {
    _states.dispose();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = EchoColors.of(context);
    final light = scheme.brightness == Brightness.light;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero : const Duration(milliseconds: 180);
    final idleFill = widget.onPressed != null || widget.luminous
        ? scheme.primary : scheme.surfaceContainerHighest;
    final fill = widget.closingAction ? scheme.errorContainer
        : widget.loading ? Color.alphaBlend(palette.foreground.withValues(alpha: .06), palette.launchTrack)
        : idleFill;
    final labelColor = widget.closingAction ? scheme.onErrorContainer
        : widget.loading ? palette.foreground
        : widget.luminous || widget.onPressed != null ? scheme.onPrimary : palette.foreground;

    return ControllerFocusTarget(
      anchor: widget.surfaceKey ?? _artwork,
      radius: 12,
      child: SizedBox(
        width: double.infinity,
        height: double.infinity,
        child: FilledButton(
          autofocus: widget.autofocus,
          statesController: _states,
          onPressed: widget.retainFocus ? _ignoreActivation : widget.onPressed,
          style: FilledButton.styleFrom(
            padding: EdgeInsets.zero,
            backgroundColor: Colors.transparent,
            disabledBackgroundColor: Colors.transparent,
          ),
          child: Center(child: SizedBox(
            key: widget.surfaceKey ?? _artwork,
            height: widget.visibleHeight,
            width: double.infinity,
            child: ValueListenableBuilder(
              valueListenable: _states,
              child: Semantics(
                liveRegion: widget.loading,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (widget.leading case final icon?) ...[
                    Icon(icon, size: (widget.compactStyle.fontSize ?? 14) + 4, color: labelColor),
                    const SizedBox(width: 4),
                  ],
                  Flexible(child: Text(widget.label, textAlign: TextAlign.center,
                    style: widget.compactStyle.copyWith(color: labelColor))),
                ]),
              ),
              builder: (context, states, label) {
                final pressed = states.contains(WidgetState.pressed);
                final focused = states.contains(WidgetState.focused) &&
                    ControllerNavigation.activeOf(context);
                final shine = !widget.luminous || widget.loading ? 0.0
                    : (light ? .12 : .19) * (focused ? .7 : 1) + (pressed ? .09 : 0);
                final top = Color.lerp(fill, Colors.white, shine * .55)!;
                final bottom = Color.lerp(fill, Colors.black, shine * .30)!;
                const radius = BorderRadius.all(Radius.circular(12));
                return AnimatedContainer(
                  duration: duration,
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    gradient: LinearGradient(begin: Alignment.topCenter,
                      end: Alignment.bottomCenter, colors: [top, bottom]),
                    boxShadow: [BoxShadow(
                      color: scheme.primary.withValues(alpha: shine),
                      blurRadius: 8,
                    )],
                  ),
                  foregroundDecoration: BoxDecoration(
                    borderRadius: radius,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: shine * .75),
                      strokeAlign: BorderSide.strokeAlignInside,
                    ),
                  ),
                  child: TweenAnimationBuilder<Color?>(
                    tween: ColorTween(end: (widget.closingAction ? palette.error
                        : widget.amber ? hostAmber : palette.green)
                        .withValues(alpha: widget.loading ? 1 : 0)),
                    duration: duration,
                    child: Center(child: label),
                    builder: (context, color, label) => RepaintBoundary(
                      child: CustomPaint(
                        foregroundPainter: _LaunchPerimeter(_clock, color!, light,
                          widget.active && !MediaQuery.disableAnimationsOf(context),
                          closing: widget.closingAction),
                        child: label,
                      ),
                    ),
                  ),
                );
              },
            ),
          )),
        ),
      ),
    );
  }
}

class _LaunchPerimeter extends CustomPainter {
  _LaunchPerimeter(this.clock, this.color, this.light, this.motion,
      {required this.closing}) : super(repaint: clock);
  final AnimationController clock;
  final Color color;
  final bool light, motion, closing;

  @override
  void paint(Canvas canvas, Size size) {
    if (color.a == 0 || size.shortestSide < 4) return;
    final contour = RRect.fromRectAndRadius((Offset.zero & size).deflate(1), const Radius.circular(11));
    canvas.drawRRect(contour, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = color.withValues(alpha: color.a * .25));
    if (!motion || !clock.isAnimating) return;
    final perimeter = (Path()..addRRect(contour)).computeMetrics().first;
    final elapsed = (clock.lastElapsedDuration ?? Duration.zero).inMicroseconds / 1e6;
    if (closing) {
      final pulse = (elapsed / .68) % 1;
      final inset = math.min(3 * pulse, size.shortestSide / 6);
      final path = (Path()..addRRect(contour.deflate(inset))).computeMetrics().first;
      final span = math.min(76 * (1 - pulse * .7), path.length);
      final strength = color.a * (1 - pulse) * (light ? .62 : .9);
      for (final offset in [0.0, .5]) {
        paintPerimeterLight(canvas, path, color,
          start: (path.length * (1 + offset) - elapsed * 360) % path.length,
          span: span, fadeLength: math.min(22, span / 2),
          alpha: strength, light: light);
      }
      return;
    }
    paintPerimeterLight(canvas, perimeter, color,
      start: (elapsed * 200) % perimeter.length,
      span: math.min(68, perimeter.length), fadeLength: 23,
      alpha: color.a * (light ? .55 : .76), light: light);
  }

  @override
  bool shouldRepaint(_LaunchPerimeter old) =>
      color != old.color || motion != old.motion || light != old.light || closing != old.closing;
}

const demoLaunchDuration = Duration(milliseconds: 1700);
const _fadeEnd = 550 / 1700;
const _zoomEnd = 1500 / 1700;

class DemoPlayerTransition extends StatelessWidget {
  const DemoPlayerTransition({
    super.key,
    required this.animation,
    required this.source,
    required this.previewScene,
    required this.player,
    this.scene = const SizedBox.expand(),
  });

  final Animation<double> animation;
  final Rect? source;
  final Widget? previewScene;
  final Widget? player;
  final Widget scene;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: animation,
        child: scene,
        builder: (context, scene) =>
            LayoutBuilder(builder: (context, constraints) {
          final viewport = Offset.zero & constraints.biggest;
          final progress = animation.value;
          final artwork = source?.intersect(viewport) ?? Rect.zero;
          final transitioning =
              player != null && !artwork.isEmpty && progress < 1;
          final preview = previewScene;
          final previewProgress = androidExpandCurve.transform(progress);
          final zooming =
              transitioning && preview == null && progress < _zoomEnd;
          final revealing = transitioning && preview == null && !zooming;
          final pivot = artwork.center;
          var zoom = 0.0;
          var scale = 1.0;
          if (zooming) {
            final time = const Interval(_fadeEnd, _zoomEnd).transform(progress);
            zoom = (math.exp(3.25 * time) - 1) / (math.exp(3.25) - 1);
            final cover = math.max(
              math.max(pivot.dx, viewport.right - pivot.dx) /
                  (artwork.width / 2),
              math.max(pivot.dy, viewport.bottom - pivot.dy) /
                  (artwork.height / 2),
            );
            scale += (cover - 1) * zoom;
          }

          return ClipRect(
              child: Stack(fit: StackFit.expand, children: [
            IgnorePointer(
              ignoring: player != null,
              child: ExcludeFocus(
                excluding: player != null,
                child: ExcludeSemantics(
                  excluding: player != null,
                  child: Transform.scale(
                    scale: scale,
                    alignment: Alignment.topLeft,
                    origin: pivot,
                    child: Stack(fit: StackFit.expand, children: [
                      scene!,
                      if (zooming)
                        Positioned.fromRect(
                          rect: artwork,
                          child: ClipRRect(
                            key: const ValueKey('demo-launch-artwork'),
                            borderRadius:
                                BorderRadius.circular(14 * (1 - zoom) / scale),
                            child: ColoredBox(
                                color: Colors.black.withValues(
                              alpha: const Interval(0, _fadeEnd,
                                      curve: Curves.easeInOut)
                                  .transform(progress),
                            )),
                          ),
                        ),
                    ]),
                  ),
                ),
              ),
            ),
            if (player != null && (!transitioning || revealing))
              Positioned.fill(
                  child: IgnorePointer(
                ignoring: revealing,
                child: ExcludeFocus(
                  excluding: revealing,
                  child: KeyedSubtree(
                      key: const ValueKey('demo-fullscreen'), child: player!),
                ),
              )),
            if (revealing)
              Positioned.fill(
                  child: ColoredBox(
                key: const ValueKey('demo-launch-cover'),
                color: Colors.black.withValues(
                  alpha: 1 -
                      const Interval(_zoomEnd, 1, curve: Curves.easeOut)
                          .transform(progress),
                ),
              )),
            if (transitioning && preview != null)
              Positioned.fromRect(
                rect: Rect.lerp(artwork, viewport, previewProgress)!,
                child: ClipRRect(
                  borderRadius:
                      BorderRadius.circular(14 * (1 - previewProgress)),
                  child: preview,
                ),
              ),
            if (transitioning)
              const Positioned.fill(child: ModalBarrier(dismissible: false)),
          ]));
        }),
      );
}

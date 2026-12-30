import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'artwork.dart';
import 'controller_navigation.dart';
import 'demo_session.dart';
import 'echo_material.dart';
import 'game_catalog.dart';
import 'models.dart';

/// Owns the switch card through confirmation, close retries, and the return
/// flight to the game action.
class GameSwitchPrompt {
  GameSwitchPrompt(
    BuildContext context, {
    required Game running,
    required Game next,
    required GameCatalog catalog,
    required bool glass,
    required Rect? Function() buttonBounds,
  }) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final origin = buttonBounds();
    _route = RawDialogRoute<void>(
      barrierDismissible: false,
      barrierColor: const Color(0x73000000),
      transitionDuration: Duration(milliseconds: reduced ? 120 : 340),
      transitionBuilder: (_, __, ___, child) => child,
      pageBuilder: (context, animation, _) {
        final media = MediaQuery.of(context);
        final motion =
            animation.drive(CurveTween(curve: Curves.easeInOutCubic));
        return Flow(
          delegate: _SwitchFlight(
            motion: motion,
            origin: reduced ? () => null : () => _returnBounds ?? origin,
            insets: EdgeInsets.fromLTRB(
                media.padding.left,
                media.padding.top,
                media.padding.right,
                math.max(media.padding.bottom, media.viewInsets.bottom)),
          ),
          children: [
            CatalogScope(
              notifier: catalog,
              child: ValueListenableBuilder<bool>(
                valueListenable: _closing,
                builder: (context, closing, _) => _GameSwitchCard(
                  running: running,
                  next: next,
                  closing: closing,
                  error: _error,
                  glass: glass,
                  motion: motion,
                  morphing: origin != null && !reduced,
                  onCancel: () => _decide(false),
                  onConfirm: () => _decide(true),
                ),
              ),
            ),
          ],
        );
      },
    );
    _readButtonBounds = buttonBounds;
    unawaited(Navigator.of(context, rootNavigator: true).push(_route).then((_) {
      if (!_decision.isCompleted) _decision.complete(false);
    }));
    unawaited(_route.completed.then((_) => _closing.dispose()));
  }

  Completer<bool> _decision = Completer<bool>();
  final _closing = ValueNotifier(false);
  late final RawDialogRoute<void> _route;
  late final Rect? Function() _readButtonBounds;
  Rect? _returnBounds;
  String? _error;

  Future<bool> get confirmed => _decision.future;
  bool get awaitingConfirmation => !_decision.isCompleted;

  void _decide(bool accepted) {
    if (!awaitingConfirmation) return;
    if (accepted) _closing.value = true;
    _decision.complete(accepted);
  }

  void retry(String error) {
    _decision = Completer<bool>();
    _error = error;
    _closing.value = false;
  }

  Future<void> dismiss() async {
    if (_route.isActive) {
      _returnBounds = _readButtonBounds();
      final navigator = _route.navigator;
      if (_route.isCurrent) {
        navigator?.pop();
      } else {
        navigator?.removeRoute(_route);
      }
    }
    await _route.completed;
  }
}

class _SwitchFlight extends FlowDelegate {
  _SwitchFlight(
      {required this.motion, required this.origin, required this.insets})
      : super(repaint: motion);

  final Animation<double> motion;
  final Rect? Function() origin;
  final EdgeInsets insets;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: math.min(
            440, math.max(0, constraints.maxWidth - insets.horizontal - 40)),
        maxHeight: math.max(0, constraints.maxHeight - insets.vertical - 32),
      );

  @override
  void paintChildren(FlowPaintingContext context) {
    final child = context.getChildSize(0)!;
    if (child.isEmpty) return;
    final safe = insets.deflateRect(Offset.zero & context.size);
    final destination = Rect.fromCenter(
        center: safe.center, width: child.width, height: child.height);
    final button = origin();
    final rect = Rect.lerp(button ?? destination, destination, motion.value)!;
    context.paintChild(0,
        opacity: button == null ? motion.value : 1,
        transform: Matrix4.identity()
          ..translateByDouble(rect.left, rect.top, 0, 1)
          ..scaleByDouble(
              rect.width / child.width, rect.height / child.height, 1, 1));
  }

  @override
  bool shouldRelayout(_SwitchFlight oldDelegate) =>
      insets != oldDelegate.insets;

  @override
  bool shouldRepaint(_SwitchFlight oldDelegate) => true;
}

class _GameSwitchCard extends StatelessWidget {
  const _GameSwitchCard({
    required this.running,
    required this.next,
    required this.closing,
    required this.error,
    required this.glass,
    required this.motion,
    required this.morphing,
    required this.onCancel,
    required this.onConfirm,
  });

  final Game running, next;
  final bool closing, glass, morphing;
  final String? error;
  final Animation<double> motion;
  final VoidCallback onCancel, onConfirm;

  @override
  Widget build(BuildContext context) {
    final catalog = CatalogScope.watch(context)!;
    final colors = EchoColors.of(context);
    final typography = Theme.of(context).textTheme;
    final runningTitle = catalog.titleFor(running);
    final nextTitle = catalog.titleFor(next);
    final corners = BorderRadius.circular(24);
    final notice = closing
        ? 'Closing $runningTitle\u2026'
        : error ?? 'Unsaved progress in $runningTitle may be lost.';
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !closing) onCancel();
      },
      child: Actions(
        actions: {
          DismissIntent: CallbackAction<DismissIntent>(onInvoke: (_) {
            if (!closing) onCancel();
            return null;
          }),
        },
        child: Semantics(
          scopesRoute: true,
          explicitChildNodes: true,
          namesRoute: true,
          label: 'Switch games?',
          child: ClipRRect(
            borderRadius: corners,
            child: Material(
              key: const ValueKey('game-switch-dialog'),
              type: MaterialType.transparency,
              child: Stack(
                children: [
                  Positioned.fill(child: OriginMaterial(active: glass)),
                  FadeTransition(
                    opacity: morphing
                        ? motion.drive(CurveTween(
                            curve: const Interval(.2, .8),
                          ))
                        : kAlwaysCompleteAnimation,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: corners,
                        border: Border.all(color: colors.edge),
                      ),
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Semantics(
                                header: true,
                                child: Text('Switch games?',
                                    style: typography.titleLarge)),
                            const SizedBox(height: 16),
                            GameTransitionRow(
                              from: GameTransitionTile(
                                image: GameCover(game: running),
                                title: runningTitle,
                                label: 'Currently running',
                              ),
                              to: GameTransitionTile(
                                image: GameCover(game: next),
                                title: nextTitle,
                                label: 'Launch next',
                              ),
                            ),
                            const SizedBox(height: 16),
                            Semantics(
                              liveRegion: closing || error != null,
                              child: Text(notice,
                                  style: typography.bodyMedium?.copyWith(
                                      color: !closing && error != null
                                          ? colors.error
                                          : colors.secondaryText)),
                            ),
                            const SizedBox(height: 16),
                            OverflowBar(
                              alignment: MainAxisAlignment.end,
                              overflowAlignment: OverflowBarAlignment.end,
                              spacing: 8,
                              overflowSpacing: 6,
                              children: [
                                if (!closing)
                                  ControllerFocusTarget(
                                    radius: 10,
                                    child: OutlinedButton(
                                      autofocus: true,
                                      onPressed: onCancel,
                                      child: const Text('Cancel'),
                                    ),
                                  ),
                                SizedBox(
                                  width: 164,
                                  height: 48,
                                  child: GameLaunchButton(
                                    label: closing
                                        ? 'Closing\u2026'
                                        : 'Close & launch',
                                    onPressed: closing ? null : onConfirm,
                                    autofocus: false,
                                    retainFocus: closing,
                                    luminous: false,
                                    loading: closing,
                                    amber: false,
                                    active: true,
                                    closingAction: true,
                                    compactStyle: typography.labelLarge!
                                        .copyWith(fontWeight: FontWeight.w700),
                                    visibleHeight: 48,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (morphing)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: FadeTransition(
                          opacity: ReverseAnimation(motion.drive(
                            CurveTween(curve: const Interval(0, .55)),
                          )),
                          child: ColoredBox(color: colors.accent),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class GameTransitionRow extends StatelessWidget {
  const GameTransitionRow({super.key, required this.from, required this.to});

  final Widget from, to;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(child: from),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Icon(Icons.arrow_forward_rounded,
              color: EchoColors.of(context).secondaryText),
        ),
        Expanded(child: to),
      ]);
}

class GameTransitionTile extends StatelessWidget {
  const GameTransitionTile({
    super.key,
    required this.image,
    required this.title,
    required this.label,
  });

  final Widget image;
  final String title, label;

  @override
  Widget build(BuildContext context) {
    final colors = EchoColors.of(context);
    final typography = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.raised.withValues(alpha: .52),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(children: [
          SizedBox(width: 32, height: 48, child: image),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: typography.bodySmall
                        ?.copyWith(color: colors.secondaryText)),
                Text(title,
                    style: typography.titleSmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

class RefocusGameCard extends StatelessWidget {
  const RefocusGameCard({
    super.key,
    required this.foregroundApp,
    required this.game,
    required this.requesting,
    required this.denied,
    required this.focusNode,
    required this.onRefocus,
  });

  final String foregroundApp;
  final Game game;
  final bool requesting, denied;
  final FocusNode focusNode;
  final VoidCallback onRefocus;

  @override
  Widget build(BuildContext context) {
    final colors = EchoColors.of(context);
    final typography = Theme.of(context).textTheme;
    final title = CatalogScope.watch(context)!.titleFor(game);
    final shape = BorderRadius.circular(24);
    return Center(
      child: SafeArea(
        minimum: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ClipRRect(
            borderRadius: shape,
            child: Stack(children: [
              const Positioned.fill(child: OriginMaterial(active: true)),
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: shape,
                  border: Border.all(color: colors.edge),
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        header: true,
                        child: Text('Active window changed on PC', style: typography.titleLarge),
                      ),
                      const SizedBox(height: 16),
                      GameTransitionRow(
                        from: GameTransitionTile(
                          image: const Icon(Icons.window_outlined),
                          title: foregroundApp,
                          label: 'Active window',
                        ),
                        to: GameTransitionTile(
                          image: GameCover(game: game),
                          title: title,
                          label: 'Return to',
                        ),
                      ),
                      if (denied) ...[
                        const SizedBox(height: 12),
                        Semantics(
                          liveRegion: true,
                          child: const Text('Select the game on your PC'),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: ControllerFocusTarget(
                          radius: 10,
                          child: FilledButton(
                            autofocus: true,
                            focusNode: focusNode,
                            onPressed: requesting ? () {} : onRefocus,
                            child: const Text('Return to game'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

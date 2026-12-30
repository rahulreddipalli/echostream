import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/services.dart';

/// Android composes the decoder's SurfaceView separately from the Flutter UI.
class AndroidVideoSurface extends StatelessWidget {
  static const _viewType = 'echostream/benchmark_surface';
  final ValueChanged<int> onCreated;

  const AndroidVideoSurface({super.key, required this.onCreated});

  @override
  Widget build(BuildContext context) => PlatformViewLink(
    viewType: _viewType,
    surfaceFactory: (context, controller) => AndroidViewSurface(
      controller: controller as AndroidViewController,
      hitTestBehavior: PlatformViewHitTestBehavior.transparent,
      gestureRecognizers: const {},
    ),
    onCreatePlatformView: (params) {
      final controller = PlatformViewsService.initExpensiveAndroidView(
        id: params.id,
        viewType: _viewType,
        layoutDirection: Directionality.of(context),
      );
      controller.addOnPlatformViewCreatedListener(params.onPlatformViewCreated);
      controller.addOnPlatformViewCreatedListener(onCreated);
      unawaited(controller.create());
      return controller;
    },
  );
}

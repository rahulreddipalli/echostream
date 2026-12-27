import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class EchoColors {
  const EchoColors({required this.ink, required this.surface,
    required this.raised, required this.edge, required this.accent,
    required this.secondaryText, required this.green, required this.panelMaterial,
    required this.frostTint, required this.foreground, required this.error,
    required this.closeActionColor, required this.closeActionText,
    required this.launchProgress, required this.launchTrack});

  final Color ink, surface, raised, edge, accent, secondaryText, green;
  final Color panelMaterial, frostTint, foreground, error;
  final Color closeActionColor, closeActionText, launchProgress, launchTrack;

  static const dark = EchoColors(
    ink: Color(0xff000000), surface: Color(0xab1b1e25),
    raised: Color(0xcc262a34), edge: Color(0x487a879f),
    accent: Color(0xffb7c4e7), secondaryText: Color(0xffafb5c2),
    green: Color(0xff98e7bd), panelMaterial: Color(0xf212141a),
    frostTint: Color(0xcb171a21), foreground: Color(0xfff1f2f6),
    error: Color(0xffffa7a7), closeActionColor: Color(0xff713b46),
    closeActionText: Color(0xffffdfe3), launchProgress: Color(0xff586785),
    launchTrack: Color(0xff242935),
  );
  static const light = EchoColors(
    ink: Color(0xffeeeff4), surface: Color(0xabf7f8fc),
    raised: Color(0xccdce1ed), edge: Color(0x486b7486),
    accent: Color(0xff394e8c), secondaryText: Color(0xff4d5668),
    green: Color(0xff23694f), panelMaterial: Color(0xf2f5f6fa),
    frostTint: Color(0xcbeef0f6), foreground: Color(0xff1c2331),
    error: Color(0xffa42436), closeActionColor: Color(0xfff0c7cd),
    closeActionText: Color(0xff6d1827), launchProgress: Color(0xff536ba4),
    launchTrack: Color(0xffccd4e9),
  );

  static EchoColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.light ? light : dark;
}

// Graphics drawn directly over artwork keep their contrast in both themes.
const artworkControl = Color(0xb5101217);

/// Paints a material inside the Origin card's existing rounded clip.
class OriginMaterial extends StatelessWidget {
  const OriginMaterial(
      {super.key, required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) {
    final frosted = active &&
        !kIsWeb &&
        !MediaQuery.highContrastOf(context);
    final colors = EchoColors.of(context);
    final tint = ColoredBox(
      color: frosted ? colors.frostTint : colors.panelMaterial,
      child: const SizedBox.expand(),
    );
    return IgnorePointer(
      child: frosted
          ? BackdropFilter(
              filter: ui.ImageFilter.blur(
                sigmaX: 6,
                sigmaY: 6,
              ),
              child: tint,
            )
          : tint,
    );
  }
}

import 'settings_components.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'stream_resolution_view.dart' show ResolutionTrackShape;

const refreshRatePresets = [30, 60, 90, 120];

String? validRefreshRate(String value) {
  final draft = value.trim().replaceAll(',', '.');
  if (!RegExp(r'^\d{1,3}(\.\d{1,3})?$').hasMatch(draft)) return null;
  final rate = num.tryParse(draft);
  if (rate == null || rate < 30 || rate > 120) return null;
  return draft;
}

class RefreshRateControl extends StatefulWidget {
  const RefreshRateControl({
    super.key,
    required this.value,
    required this.enabled,
    required this.onSave,
  });

  final String value;
  final bool enabled;
  final Future<bool> Function(String) onSave;

  @override
  State<RefreshRateControl> createState() => _RefreshRateControlState();
}

class _RefreshRateControlState extends State<RefreshRateControl> {
  late final TextEditingController field =
      TextEditingController(text: widget.value);
  final focus = FocusNode();
  bool saving = false;
  String? error;
  double? preview;

  @override
  void initState() {
    super.initState();
    focus.addListener(commitOnBlur);
  }

  @override
  void didUpdateWidget(RefreshRateControl oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value && !focus.hasFocus && error == null) {
      field.text = widget.value;
    }
  }

  @override
  void dispose() {
    focus.removeListener(commitOnBlur);
    focus.dispose();
    field.dispose();
    super.dispose();
  }

  void commitOnBlur() {
    if (!focus.hasFocus && preview == null) save();
  }

  Future<void> save() async {
    if (saving || !widget.enabled) return;
    if (field.text == widget.value && error == null) {
      if (preview != null) setState(() => preview = null);
      return;
    }
    final next = validRefreshRate(field.text);
    if (next == null) {
      setState(
          () => error = 'Enter 30–120 Hz with up to three decimal places.');
      return;
    }
    setState(() {
      error = null;
      saving = true;
    });
    final ok = await widget.onSave(next);
    if (!mounted) return;
    setState(() {
      saving = false;
      preview = null;
      if (ok) {
        field.text = next;
      } else {
        error = 'This refresh rate could not be saved.';
      }
    });
  }

  void selectPreset(double value) {
    final preset = refreshRatePresets[value.round()];
    setState(() {
      preview = preset.toDouble();
      field.text = '$preset';
      error = null;
    });
    focus.unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final enabled = widget.enabled && !saving;
    final rate = preview ?? double.tryParse(widget.value) ?? 60;
    final position = ((rate - 30) / 30).clamp(0.0, 3.0);
    final style = SettingsStyle.supporting(context, size: 12);
    final label = TextPainter(
      text: TextSpan(text: '120', style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final labelWidth = label.width + 4, labelHeight = label.height;
    label.dispose();

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
            child: Text('Refresh rate', style: SettingsStyle.title)),
        const SizedBox(width: 12),
        SizedBox(
            width: 118,
            child: TextField(
              key: const ValueKey('refresh-rate-entry'),
              controller: field,
              focusNode: focus,
              enabled: enabled,
              style: SettingsStyle.number(context),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                LengthLimitingTextInputFormatter(12),
              ],
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Hz',
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 12, vertical: 10)),
              onSubmitted: (_) => save(),
            )),
      ]),
      if (error != null)
        Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Semantics(
                liveRegion: true,
                child: Text(error!,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: colors.error)))),
      Center(
          child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: LayoutBuilder(builder: (context, limits) {
          final cell = math.min(labelWidth, limits.maxWidth / 4);
          final track = ResolutionTrackShape(math.max(12, cell / 2));
          return Directionality(
              textDirection: TextDirection.ltr,
              child: SizedBox(
                height: math.max(48, 36 + labelHeight),
                child: Stack(children: [
                  Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      height: 48,
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3,
                          trackShape: track,
                          thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 8),
                        ),
                        child: Slider(
                          key: const ValueKey('refresh-rate-slider'),
                          padding: EdgeInsets.zero,
                          min: 0,
                          max: 3,
                          value: position,
                          semanticFormatterCallback: (value) => value ==
                                  position
                              ? '${preview == null ? widget.value : rate.round()} Hz'
                              : '${refreshRatePresets[value.round()]} Hz',
                          onChanged: enabled ? selectPreset : null,
                          onChangeEnd: enabled
                              ? (value) {
                                  selectPreset(value);
                                  save();
                                }
                              : null,
                        ),
                      )),
                  for (var i = 0; i < refreshRatePresets.length; i++) ...[
                    Positioned(
                        left: track.stop(limits.maxWidth, i, intervals: 3) - 2,
                        top: 22,
                        width: 4,
                        height: 4,
                        child: IgnorePointer(
                            child: DecoratedBox(
                          decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: position == i && enabled
                                  ? colors.onPrimary
                                  : colors.onSurfaceVariant),
                        ))),
                    Positioned(
                        left: track.stop(limits.maxWidth, i, intervals: 3) -
                            cell / 2,
                        top: 36,
                        width: cell,
                        height: labelHeight,
                        child: IgnorePointer(
                            child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.topCenter,
                          child: Text('${refreshRatePresets[i]}',
                              style: style.copyWith(
                                  color: position == i && enabled
                                      ? colors.primary
                                      : colors.onSurfaceVariant)),
                        ))),
                  ],
                ]),
              ));
        }),
      )),
    ]);
  }
}

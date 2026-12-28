import 'controller_navigation.dart';
import 'settings_components.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'stream_resolution_view.dart' show ResolutionTrackShape, resolutionPresetLabelCell, resolutionPresetLabelSize;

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
    this.available,
    required this.onSave,
  });

  final String value;
  final bool enabled;
  final bool? available;
  final Future<bool> Function(String) onSave;

  @override
  State<RefreshRateControl> createState() => _RefreshRateControlState();
}

class _RefreshRateControlState extends State<RefreshRateControl> {
  late final TextEditingController field =
      TextEditingController(text: widget.value);
  final focus = FocusNode();
  bool saving = false;
  bool restoreRejectedOnBlur = false;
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
    if (!focus.hasFocus && preview == null) {
      final restoreRejected = restoreRejectedOnBlur;
      restoreRejectedOnBlur = false;
      save(restoreRejected: restoreRejected);
    }
  }

  Future<void> save({bool restoreRejected = false}) async {
    if (saving || !widget.enabled) return;
    if (field.text == widget.value && error == null) {
      if (preview != null) setState(() => preview = null);
      return;
    }
    final next = validRefreshRate(field.text);
    if (next == null) {
      setState(() {
        if (restoreRejected) field.text = widget.value;
        error = 'Enter 30–120 Hz with up to three decimal places.';
      });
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
        if (restoreRejected) field.text = widget.value;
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
    final labels = resolutionPresetLabelSize(context);

    return ControllerSlider(
      enabled: widget.available ?? widget.enabled, manualField: focus, discrete: true,
      onAdjust: (delta) {
        if (!enabled) return;
        final next = (position.round() + delta).clamp(0, 3);
        if (next == position) return;
        selectPreset(next.toDouble());
        save();
      },
      builder: (context, trackKey) => Padding(
      padding: const EdgeInsets.symmetric(vertical: SettingsStyle.headingGap),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SettingsSliderEntry(
        title: 'Refresh rate',
        unit: 'Hz',
        fieldKey: const ValueKey('refresh-rate-entry'),
        controller: field,
        focus: focus,
        enabled: enabled,
        error: error,
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
          LengthLimitingTextInputFormatter(12),
        ],
        onSubmitted: save,
        onControllerDismiss: () => restoreRejectedOnBlur = true,
      ),
      const SizedBox(height: SettingsStyle.descriptionGap),
      Center(
          child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: LayoutBuilder(builder: (context, limits) {
          final cell = resolutionPresetLabelCell(labels, limits.maxWidth);
          final track = ResolutionTrackShape.preset(cell);
          return Directionality(
              textDirection: TextDirection.ltr,
              child: SizedBox(
                height: SettingsStyle.touch + labels.height,
                child: Stack(children: [
                  Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      height: SettingsStyle.touch,
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3,
                          trackShape: track,
                          thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 8),
                        ),
                        child: KeyedSubtree(key: trackKey, child: FocusTraversalGroup(
                          descendantsAreTraversable: !ControllerNavigation.activeOf(context),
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
                        ))),
                      )),
                  for (var i = 0; i < refreshRatePresets.length; i++) ...[
                    Positioned(
                        left: track.stop(limits.maxWidth, i, intervals: 3) - 2,
                        top: SettingsStyle.touch / 2 - 2,
                        width: 4,
                        height: 4,
                        child: IgnorePointer(
                            child: DecoratedBox(
                          key: ValueKey('refresh-rate-dot-$i'),
                          decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: position == i && enabled
                                  ? colors.onPrimary
                                  : colors.onSurfaceVariant),
                        ))),
                    Positioned(
                        left: track.stop(limits.maxWidth, i, intervals: 3) -
                            cell / 2,
                        top: SettingsStyle.touch,
                        width: cell,
                        height: labels.height,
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
      ]),
    ));
  }
}

import 'controller_navigation.dart';
import 'settings_components.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';

import 'stream_resolution.dart';

class StreamResolutionView extends StatefulWidget {
  const StreamResolutionView({
    super.key,
    required this.settings,
    required this.artwork,
    this.game,
    this.legacy,
    this.inherit = true,
    this.fitDecoder,
  });

  final StreamResolutionSettings settings;
  final Widget artwork;
  final String? game;
  final ResolutionChoice? legacy;
  final bool inherit;
  final Future<Dimensions> Function(StreamRatio, Dimensions)? fitDecoder;

  @override
  State<StreamResolutionView> createState() => _StreamResolutionViewState();
}

class _StreamResolutionViewState extends State<StreamResolutionView> {
  final _width = TextEditingController();
  final _height = TextEditingController();
  final _widthFocus = FocusNode();
  final _heightFocus = FocusNode();
  DisplayPosture? _editing, _lastActive;
  String? _error;
  (StreamRatio, Dimensions)? _requested;
  Dimensions? _decoderSize;
  bool _decoderUnsupported = false;

  Dimensions? get effective =>
      _decoderSize ?? settings.effectiveChoice(choice, posture);

  StreamResolutionSettings get settings => widget.settings;
  late bool _lastCutout;
  DisplayPosture? get _cutoutPosture => posture ?? settings.activePosture;
  bool get _useCameraCutout => settings.cameraCutoutFor(_cutoutPosture);
  DisplayPosture? get posture =>
      settings.separate && settings.activePosture != null
          ? _editing ?? settings.activePosture
          : null;
  ResolutionChoice get choice => settings.choice(widget.game, posture,
      legacy: widget.legacy, inherit: widget.inherit);

  @override
  void initState() {
    super.initState();
    _lastActive = settings.activePosture;
    _lastCutout = _useCameraCutout;
    settings.addListener(_update);
    _widthFocus.addListener(_widthChanged);
    _heightFocus.addListener(_heightChanged);
    _syncText();
  }

  @override
  void dispose() {
    settings.removeListener(_update);
    _widthFocus.removeListener(_widthChanged);
    _heightFocus.removeListener(_heightChanged);
    _widthFocus.dispose();
    _heightFocus.dispose();
    _width.dispose();
    _height.dispose();
    super.dispose();
  }

  void _update() {
    final postureChanged = _lastActive != settings.activePosture;
    if (postureChanged) {
      _lastActive = settings.activePosture;
      _editing = null;
    }
    final cutoutChanged = _lastCutout != _useCameraCutout;
    _lastCutout = _useCameraCutout;
    setState(() {
      if (postureChanged || !cutoutChanged || choice.native) {
        _syncText();
      }
    });
  }

  void _syncText() {
    final candidate = settings.effectiveChoice(choice, posture);
    final native =
        choice.native && widget.fitDecoder != null && candidate != null;
    final request = native ? (choice.ratio, candidate) : null;
    if (_requested != request) {
      _requested = request;
      _decoderSize = null;
      _decoderUnsupported = false;
      if (request != null) _checkDecoder(request);
    }
    final value = effective;
    _width.text = value?.$1.toString() ?? '';
    _height.text = value?.$2.toString() ?? '';
  }

  Future<void> _checkDecoder((StreamRatio, Dimensions) request) async {
    try {
      final result = await widget.fitDecoder!(request.$1, request.$2);
      if (!mounted || _requested != request) return;
      setState(() {
        _decoderSize = result;
        _syncText();
      });
    } on PlatformException {
      if (!mounted || _requested != request) return;
      setState(() => _decoderUnsupported = true);
    }
  }

  Future<void> _save(Future<void> Function() write) async {
    try {
      if (_error != null) setState(() => _error = null);
      await write();
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not save the resolution.');
    }
  }

  void _select(ResolutionChoice value) =>
      _save(() => settings.setChoice(widget.game, posture, value));

  void _widthChanged() {
    if (!_widthFocus.hasFocus) _commit(true);
  }

  void _heightChanged() {
    if (!_heightFocus.hasFocus) _commit(false);
  }

  void _commit(bool width) {
    final current = choice;
    if (current.native) return;
    final value = int.tryParse((width ? _width : _height).text);
    if (value == null || value <= 0) {
      _syncText();
      return;
    }
    if (value == (width ? current.manual.$1 : current.manual.$2)) return;
    final targetWidth = width ? value.toDouble() : value * current.ratio.aspect;
    _select(current.withManual(current.ratio.aligned(targetWidth)));
  }

  Widget _field(String label, TextEditingController controller, FocusNode focus,
          bool enabled, bool width) =>
      Expanded(
          child: ControllerTextField(
        fieldKey: ValueKey('stream-resolution-$label'),
        shortcut: width ? 'X' : 'Y',
        controller: controller,
        focusNode: focus,
        enabled: enabled,
        style: enabled ? SettingsStyle.number(context) : SettingsStyle.title,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(8)
        ],
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _commit(width),
        decoration: InputDecoration(labelText: label),
      ));

  Orientation _previewOrientation = Orientation.landscape;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selected = choice;
    final landscape = settings.sizeFor(posture);
    final portrait = _previewOrientation == Orientation.portrait;
    final geometry = settings.geometryFor(posture);
    final previewGeometry = portrait && geometry != null
        ? geometry.forRotation((geometry.rotation + 3) % 4)
        : geometry;
    final display = previewGeometry?.full ?? (portrait && landscape != null
        ? Size(landscape.height, landscape.width) : landscape);
    final effective = this.effective;
    final foldable = settings.activePosture != null;
    final videoAspect = effective == null ? selected.ratio.aspect : effective.$1 / effective.$2;
    final fit = previewGeometry?.fit(videoAspect, includeCutout: _useCameraCutout)
        ?? (display == null ? null : fitCenteredVideo(Offset.zero & display, videoAspect));
    final occupancy = fit == null || display == null
        ? null
        : (100 * fit.width * fit.height / (display.width * display.height)).round();

    return Column(
      key: const ValueKey('resolution-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
          Padding(
            padding: const EdgeInsets.only(
                top: SettingsStyle.headingGap, bottom: SettingsStyle.headingGap),
            child: Text('Resolution', style: SettingsStyle.heading(context)),
          ),
          ControllerRevealStart(child: SegmentedButton<Orientation>(
            showSelectedIcon: false,
            expandedInsets: EdgeInsets.zero,
            style: SegmentedButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, SettingsStyle.touch),
              textStyle: theme.textTheme.bodyLarge!.merge(SettingsStyle.radio),
            ),
            segments: const [
              ButtonSegment(value: Orientation.portrait, label: Text('Portrait')),
              ButtonSegment(value: Orientation.landscape, label: Text('Landscape')),
            ],
            selected: {_previewOrientation},
            onSelectionChanged: (value) => setState(() => _previewOrientation = value.single),
          )),
          const SizedBox(height: SettingsStyle.headingGap),
          if (foldable && settings.separate) ...[
            ControllerRevealStart(child: Center(
                child: SegmentedButton<DisplayPosture>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                    value: DisplayPosture.folded, label: Text('Folded')),
                ButtonSegment(
                    value: DisplayPosture.unfolded, label: Text('Unfolded')),
              ],
              selected: {posture!},
              onSelectionChanged: (values) {
                if (_widthFocus.hasFocus || _heightFocus.hasFocus) {
                  FocusScope.of(context).unfocus();
                }
                setState(() {
                  _editing = values.single;
                  _lastCutout = _useCameraCutout;
                  _syncText();
                });
              },
            ))),
            const SizedBox(height: 12),
          ],
          if (display != null)
            Center(
                child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 340, maxHeight: 230),
              child: Semantics(
                label: '${selected.ratio.label} stream on the selected display',
                child: AspectRatio(
                  aspectRatio: display.aspectRatio,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: LayoutBuilder(builder: (context, limits) {
                      final w = limits.maxWidth / display.width;
                      final h = limits.maxHeight / display.height;
                      final video = fit!;
                      final cutouts = previewGeometry?.cutouts ?? const <Rect>[];
                      return Stack(fit: StackFit.expand, children: [
                        const ColoredBox(color: Colors.black),
                        Positioned.fromRect(
                          rect: Rect.fromLTRB(video.left * w, video.top * h,
                              video.right * w, video.bottom * h),
                          child: KeyedSubtree(
                            key: const ValueKey('resolution-preview-image'),
                            child: widget.artwork,
                          ),
                        ),
                        if (cutouts.isNotEmpty)
                          CustomPaint(
                            key: const ValueKey('resolution-cutout-preview'),
                            painter: _CutoutPainter(display, cutouts),
                          ),
                      ]);
                    }),
                  ),
                ),
              ),
            ))
          else
            Text(
                posture == null
                    ? 'Detecting display dimensions…'
                    : 'Physically ${posture == DisplayPosture.folded ? 'fold' : 'unfold'} this device to measure its display.',
                textAlign: TextAlign.center),
          const SizedBox(height: 10),
          if (effective != null)
            Text('${effective.$1} × ${effective.$2}',
                textAlign: TextAlign.center,
                style: SettingsStyle.title),
          Text(
              [
                selected.ratio.label,
                if (occupancy != null) '$occupancy% of display'
              ].join(' · '),
              textAlign: TextAlign.center,
              style: SettingsStyle.supporting(context, size: 12)),
          if (foldable && !settings.separate)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Configure foldable display resolutions'),
              subtitle:
                  const Text('Separate settings for folded and unfolded use.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _save(settings.enableProfiles),
            ),
          const SizedBox(height: SettingsStyle.headingGap),
          Text('Aspect ratio', style: SettingsStyle.heading(context)),
          const SizedBox(height: SettingsStyle.headingGap),
          Row(children: [
            Expanded(child: SegmentedButton<StreamRatio>(
              showSelectedIcon: false,
              expandedInsets: EdgeInsets.zero,
              style: SegmentedButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, SettingsStyle.touch),
                textStyle: theme.textTheme.bodyLarge!.merge(SettingsStyle.radio),
              ),
              segments: [
                for (final ratio in StreamRatio.values)
                  ButtonSegment(value: ratio, label: Text(ratio.label, key: ValueKey(ratio.label))),
              ],
              selected: {selected.ratio},
              onSelectionChanged: (values) => _select(choice.select(values.single)),
            )),
          ]),
          ResolutionPresetSlider(
            ratio: selected.ratio,
            resolution: effective ?? selected.manual,
            enabled: !selected.native,
            manualField: _widthFocus,
            secondaryManualField: _heightFocus,
            fields: Row(children: [
              _field('Width', _width, _widthFocus, !selected.native, true),
              const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Text('×', semanticsLabel: 'by')),
              _field('Height', _height, _heightFocus, !selected.native, false),
            ]),
            onSelected: (preset) {
              if (choice.manual != preset) _select(choice.withManual(preset));
            },
          ),
          SettingsSwitch(
            title: 'Native resolution',
            value: selected.native,
            onChanged: (value) => _select(choice.withNative(value)),
          ),
          if (settings.hasCameraCutout)
            SettingsSwitch(
              key: const ValueKey('use-camera-cutout'),
              title: 'Use camera cutout',
              description: 'Extend fullscreen video into the camera cutout area.',
              value: _useCameraCutout,
              onChanged: (value) =>
                  _save(() => settings.setUseCameraCutout(value, posture: _cutoutPosture)),
            ),
          if (_decoderUnsupported)
            const Text(
                'The selected codec cannot use this native resolution. Choose another codec or turn off Native resolution.'),
          if (_error != null)
            Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_error!, style: TextStyle(color: colors.error))),
      ],
    );
  }
}

class _CutoutPainter extends CustomPainter {
  const _CutoutPainter(this.display, this.cutouts);
  final Size display;
  final List<Rect> cutouts;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / display.width, y = size.height / display.height;
    final fill = Paint()..color = Colors.black;
    final outline = Paint()
      ..color = const Color(0x8c969696)
      ..style = PaintingStyle.stroke;
    for (final cutout in cutouts) {
      var rect = Rect.fromLTRB(cutout.left * x, cutout.top * y,
          cutout.right * x, cutout.bottom * y);
      final shorter = math.min(rect.width, rect.height);
      if (shorter <= 0) continue;
      if (math.max(rect.width, rect.height) / shorter <= 1.2) {
        rect = Rect.fromCenter(center: rect.center, width: shorter, height: shorter);
      }
      final radius = shorter / 2;
      final stroke = math.min(1.0, radius);
      outline.strokeWidth = stroke;
      canvas.drawRRect(RRect.fromRectXY(rect, radius, radius), fill);
      final border = rect.deflate(stroke / 2);
      canvas.drawRRect(RRect.fromRectXY(border, radius - stroke / 2, radius - stroke / 2), outline);
    }
  }

  @override
  bool shouldRepaint(_CutoutPainter oldDelegate) =>
      display != oldDelegate.display || !listEquals(cutouts, oldDelegate.cutouts);
}

class ResolutionPresetSlider extends StatelessWidget {
  const ResolutionPresetSlider({
    super.key,
    required this.ratio,
    required this.resolution,
    required this.enabled,
    required this.onSelected,
    this.manualField,
    this.secondaryManualField,
    this.fields,
  });

  final StreamRatio ratio;
  final Dimensions resolution;
  final bool enabled;
  final FocusNode? manualField, secondaryManualField;
  final Widget? fields;
  final ValueChanged<Dimensions> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final style = SettingsStyle.supporting(context, size: 12);
    final labels = resolutionPresetLabelSize(context);
    final position = ratio.position(resolution);

    return ControllerSlider(
      enabled: enabled, discrete: true, manualField: manualField,
      secondaryManualField: secondaryManualField,
      onAdjust: (delta) => onSelected(ratio.presets[(position.round() + delta).clamp(0, 6)]),
      builder: (context, trackKey) => Padding(
        padding: fields == null ? EdgeInsets.zero
            : const EdgeInsets.symmetric(vertical: SettingsStyle.headingGap),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (fields != null) fields!,
        if (fields != null) const SizedBox(height: SettingsStyle.descriptionGap),
        Center(
        child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: LayoutBuilder(builder: (context, limits) {
              final cell = resolutionPresetLabelCell(labels, limits.maxWidth);
              final track = ResolutionTrackShape.preset(cell);
              const height = SettingsStyle.touch;
              return Directionality(
                  textDirection: TextDirection.ltr,
                  child: SizedBox(
                    height: height + labels.height,
                    child: Stack(clipBehavior: Clip.none, children: [
                      Positioned(
                          left: 0,
                          right: 0,
                          top: 0,
                          height: height,
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 3,
                              trackShape: track,
                              thumbShape: const RoundSliderThumbShape(
                                  enabledThumbRadius: 8,
                                  disabledThumbRadius: 8),
                            ),
                            child: KeyedSubtree(key: trackKey, child: FocusTraversalGroup(
                              descendantsAreTraversable: !ControllerNavigation.activeOf(context),
                              child: Slider(
                              key: const ValueKey('resolution-preset-track'),
                              padding: EdgeInsets.zero,
                              min: 0,
                              max: 6,
                              value: position,
                              semanticFormatterCallback: (value) {
                                final (w, h) = (value - position).abs() < .001
                                    ? resolution
                                    : ratio.presets[value.round()];
                                return '$w by $h';
                              },
                              onChanged: enabled
                                  ? (value) =>
                                      onSelected(ratio.presets[value.round()])
                                  : null,
                            ))),
                          )),
                      for (var stop = 0; stop < 7; stop++)
                        Positioned(
                          left: track.stop(limits.maxWidth, stop) - 2,
                          top: height / 2 - 2,
                          width: 4,
                          height: 4,
                          child: IgnorePointer(
                              child: DecoratedBox(
                            key: ValueKey('resolution-dot-$stop'),
                            decoration: BoxDecoration(
                              color: (stop - position).abs() < .01 && enabled
                                  ? colors.onPrimary
                                  : colors.onSurfaceVariant,
                              shape: BoxShape.circle,
                            ),
                          )),
                        ),
                      for (final stop in const [0, 2, 4, 6])
                        Positioned(
                          left: track.stop(limits.maxWidth, stop) - cell / 2,
                          top: height,
                          width: cell,
                          height: labels.height,
                          child: IgnorePointer(
                              child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.topCenter,
                            child: Text('${ratio.presets[stop].$2}p',
                                key: ValueKey('resolution-label-$stop'),
                                maxLines: 1,
                                style: style.copyWith(
                                    color:
                                        enabled && (position - stop).abs() < .01
                                            ? colors.primary
                                            : colors.onSurfaceVariant)),
                          )),
                        ),
                    ]),
                  ));
            }))),
      ])));
  }
}

// Both sliders reserve space for the largest resolution preset label.
Size resolutionPresetLabelSize(BuildContext context) {
  final style = SettingsStyle.supporting(context, size: 12);
  // Every ratio uses four labels of the same measured maximum width.
  final scaler = MediaQuery.textScalerOf(context);
  final measure = TextPainter(
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    maxLines: 1,
  );
  var labelWidth = 0.0;
  var labelHeight = 0.0;
  for (final aspect in StreamRatio.values) {
    for (final stop in const [0, 2, 4, 6]) {
      measure.text =
          TextSpan(text: '${aspect.presets[stop].$2}p', style: style);
      measure.layout();
      labelWidth = math.max(labelWidth, measure.width);
      labelHeight = math.max(labelHeight, measure.height);
    }
  }
  measure.dispose();
  return Size(labelWidth, labelHeight);
}

double resolutionPresetLabelCell(Size labels, double width) =>
    math.min(labels.width.ceilToDouble() + 2, width / 4);

/// One set of endpoints drives both the Material slider and its stop labels.
class ResolutionTrackShape extends RoundedRectSliderTrackShape {
  const ResolutionTrackShape(this.gutter);
  ResolutionTrackShape.preset(double labelCell)
      : gutter = math.max(12.0, labelCell / 2);

  final double gutter;

  double stop(double width, int index, {int intervals = 6}) =>
      gutter + (width - gutter * 2) * index / intervals;

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) =>
      Rect.fromLTWH(
        offset.dx + gutter,
        offset.dy + (parentBox.size.height - sliderTheme.trackHeight!) / 2,
        math.max(0, parentBox.size.width - gutter * 2),
        sliderTheme.trackHeight!,
      );
}

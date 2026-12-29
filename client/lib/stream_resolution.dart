import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef Dimensions = (int, int);

enum StreamRatio {
  wide('16:9', 'Widescreen', 16, 9, [
    (1280, 720),
    (1600, 900),
    (1920, 1080),
    (2304, 1296),
    (2560, 1440),
    (3200, 1800),
    (3840, 2160),
  ]),
  extended('16:10', 'Extended widescreen', 8, 5, [
    (1280, 800),
    (1440, 900),
    (1920, 1200),
    (2304, 1440),
    (2560, 1600),
    (3200, 2000),
    (3840, 2400),
  ]),
  ultra('21:9', 'Ultrawide', 64, 27, [
    (1280, 540),
    (1920, 810),
    (2560, 1080),
    (3008, 1260),
    (3440, 1440),
    (4266, 1800),
    (5120, 2160),
  ]),
  classic('4:3', 'Classic', 4, 3, [
    (800, 600),
    (1024, 768),
    (1280, 960),
    (1600, 1200),
    (1920, 1440),
    (2400, 1800),
    (2880, 2160),
  ]);

  const StreamRatio(this.label, this.description, this.x, this.y, this.presets);
  final String label, description;
  final int x, y;
  final List<Dimensions> presets;

  double get aspect => x / y;

  // Reserve even dimensions for 4:2:0 video. Preserve the exact ratio.
  Dimensions aligned(double width, {bool fit = false, Size? display}) {
    final (maxWidth, maxHeight) = presets.last;
    final ceiling = math.min(
      math.min(maxWidth, display?.width.floor() ?? maxWidth) ~/ (2 * x),
      math.min(maxHeight, display?.height.floor() ?? maxHeight) ~/ (2 * y),
    );
    final steps = width / (2 * x);
    final count = (fit ? steps.floor() : steps.round())
        .clamp(1, math.max(1, ceiling))
        .toInt();
    return (count * 2 * x, count * 2 * y);
  }

  double position(Dimensions resolution) {
    for (var i = 1; i < presets.length; i++) {
      if (resolution.$1 <= presets[i].$1) {
        final low = presets[i - 1].$1;
        return i -
            1 +
            ((resolution.$1 - low) / (presets[i].$1 - low)).clamp(0, 1);
      }
    }
    return 6;
  }
}

class ResolutionChoice {
  const ResolutionChoice({
    this.ratio = StreamRatio.wide,
    this.native = true,
    this.manual = (1920, 1080),
    Map<StreamRatio, Dimensions> manualByRatio = const {},
  }) : _manualByRatio = manualByRatio;

  final StreamRatio ratio;
  final bool native;
  final Dimensions manual;
  final Map<StreamRatio, Dimensions> _manualByRatio;

  factory ResolutionChoice.legacy(Dimensions dimensions,
      {bool native = false}) {
    final ratio = StreamRatio.values.reduce((a, b) =>
        (a.aspect - dimensions.$1 / dimensions.$2).abs() <=
                (b.aspect - dimensions.$1 / dimensions.$2).abs()
            ? a
            : b);
    return ResolutionChoice(
        ratio: ratio,
        native: native,
        manual: dimensions.$1 <= ratio.presets.last.$1 &&
                dimensions.$2 <= ratio.presets.last.$2
            ? dimensions
            : ratio.aligned(dimensions.$1.toDouble()));
  }

  ResolutionChoice select(StreamRatio next) {
    if (next == ratio) return this;
    return ResolutionChoice(
      ratio: next,
      native: native,
      manual: _manualByRatio[next] ?? next.presets[2],
      manualByRatio: {..._manualByRatio, ratio: manual},
    );
  }

  ResolutionChoice withManual(Dimensions value) => ResolutionChoice(
      ratio: ratio, native: native, manual: value, manualByRatio: _manualByRatio);

  ResolutionChoice withNative(bool value) => ResolutionChoice(
      ratio: ratio, native: value, manual: manual, manualByRatio: _manualByRatio);

  // A native profile without measured dimensions cannot resolve yet.
  Dimensions? effective(Size? display) => native
      ? display == null
          ? null
          : ratio.aligned(display.width, fit: true, display: display)
      : manual;

  Map<String, Object> toJson() => {
        'ratio': ratio.name,
        'native': native,
        'width': manual.$1,
        'height': manual.$2,
        if (_manualByRatio.isNotEmpty)
          'manualByRatio': {
            for (final entry in _manualByRatio.entries)
              entry.key.name: [entry.value.$1, entry.value.$2],
          },
      };

  factory ResolutionChoice.fromJson(Map<String, dynamic> json) {
    final ratio = StreamRatio.values.byName(json['ratio'] as String);
    final manual = (json['width'] as int, json['height'] as int);
    final savedSizes = json['manualByRatio'];
    return ResolutionChoice(
        ratio: ratio,
        native: json['native'] as bool,
        manual: ratio.presets.contains(manual)
            ? manual
            : ratio.aligned(manual.$1.toDouble()),
        manualByRatio: {
          if (savedSizes is Map)
            for (final aspect in StreamRatio.values)
              if (savedSizes[aspect.name] case [final int width, final int height])
                aspect: aspect.presets.contains((width, height))
                    ? (width, height)
                    : aspect.aligned(width.toDouble()),
        });
  }
}

enum DisplayPosture { folded, unfolded }

/// Kept equivalent to EchoVideoFit on Android. Touching an edge is safe.
Rect fitCenteredVideo(Rect area, double aspect) {
  final width = math.min(area.width, area.height * aspect);
  return Rect.fromCenter(center: area.center, width: width, height: width / aspect);
}

/// Native pixel measurements for one display configuration. Insets and cutout
/// bounds are in the reported rotation, independently of visible system bars.
class DisplayGeometry {
  const DisplayGeometry({
    required this.identity,
    required this.rotation,
    required this.physical,
    required this.full,
    required this.safeInsets,
    this.cutouts = const [],
    this.cutoutUnsupported = false,
    this.edgeToEdgeCutoutFit = true,
  });

  final String identity;
  final int rotation;
  final Size physical, full;
  // A Rect stores left, top, right and bottom distances from the display edges.
  final Rect safeInsets;
  final List<Rect> cutouts;
  final bool cutoutUnsupported, edgeToEdgeCutoutFit;

  bool get hasCutout => !cutoutUnsupported && hasSafeInsets;
  bool get hasSafeInsets => safeInsets.left + safeInsets.top +
      safeInsets.right + safeInsets.bottom > 0;

  Rect get safeBounds => Rect.fromLTRB(safeInsets.left, safeInsets.top,
      full.width - safeInsets.right, full.height - safeInsets.bottom);

  DisplayGeometry get landscape => full.width >= full.height
      ? this : forRotation((rotation + 1) % 4);

  DisplayGeometry forRotation(int target) {
    if (rotation == target) return this;
    // Android's next display rotation maps (x, y) to (y, width - x).
    final rotated = DisplayGeometry(
      identity: identity, rotation: (rotation + 1) % 4, physical: physical,
      full: Size(full.height, full.width),
      safeInsets: Rect.fromLTRB(
        safeInsets.top, safeInsets.right, safeInsets.bottom, safeInsets.left),
      cutouts: [
        for (final cutout in cutouts)
          Rect.fromLTRB(cutout.top, full.width - cutout.right,
            cutout.bottom, full.width - cutout.left),
      ],
      cutoutUnsupported: cutoutUnsupported, edgeToEdgeCutoutFit: edgeToEdgeCutoutFit,
    );
    return rotated.forRotation(target);
  }

  Rect fit(double aspect, {required bool includeCutout}) {
    final bounds = Offset.zero & full;
    final centered = fitCenteredVideo(bounds, aspect);
    if (includeCutout && hasCutout) return centered;
    if (!hasSafeInsets) return centered;
    if (!edgeToEdgeCutoutFit || cutoutUnsupported || cutouts.isEmpty || cutouts.any(centered.overlaps)) {
      return fitCenteredVideo(safeBounds, aspect);
    }
    return centered;
  }

  Rect fitViewport(Size viewport, double aspect, {required bool includeCutout}) {
    // A constrained window (including PiP and transient insets) has already
    // been sized by Android. Physical fullscreen coordinates don't apply.
    if (viewport.isEmpty ||
        (viewport.aspectRatio - full.aspectRatio).abs() > .01) {
      return fitCenteredVideo(Offset.zero & viewport, aspect);
    }
    final video = fit(aspect, includeCutout: includeCutout);
    final x = viewport.width / full.width, y = viewport.height / full.height;
    return fitCenteredVideo(Rect.fromLTRB(video.left * x, video.top * y,
        video.right * x, video.bottom * y), aspect);
  }

  static List<double> _coords(Rect rect) =>
      [rect.left, rect.top, rect.right, rect.bottom];

  Map<String, Object> toJson() => {
        'display': identity,
        'rotation': rotation,
        'physicalWidth': physical.width,
        'physicalHeight': physical.height,
        'width': full.width,
        'height': full.height,
        'safeInsets': _coords(safeInsets),
        'cutouts': cutouts.map(_coords).toList(),
        'cutoutUnsupported': cutoutUnsupported,
        'edgeToEdgeCutoutFit': edgeToEdgeCutoutFit,
      };

  static DisplayGeometry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final identity = raw['display'];
    final rotation = raw['rotation'];
    final width = raw['width'], height = raw['height'];
    final physicalWidth = raw['physicalWidth'],
        physicalHeight = raw['physicalHeight'];
    Rect? rect(Object? value) {
      if (value is! List ||
          value.length != 4 ||
          value.any((item) => item is! num || !item.isFinite || item < 0))
        return null;
      final v = value.cast<num>().map((number) => number.toDouble()).toList();
      return Rect.fromLTRB(v[0], v[1], v[2], v[3]);
    }

    final insets = rect(raw['safeInsets']);
    final cutouts = raw['cutouts'];
    if (identity is! String ||
        rotation is! int || rotation < 0 || rotation > 3 ||
        width is! num ||
        height is! num ||
        physicalWidth is! num ||
        physicalHeight is! num ||
        !width.isFinite ||
        !height.isFinite ||
        !physicalWidth.isFinite ||
        !physicalHeight.isFinite ||
        physicalWidth <= 0 ||
        physicalHeight <= 0 ||
        insets == null ||
        width <= insets.left + insets.right ||
        height <= insets.top + insets.bottom ||
        cutouts is! List) return null;
    final bounds = cutouts.map(rect).toList();
    if (bounds.any((value) => value == null || value.isEmpty)) return null;
    return DisplayGeometry(
      identity: identity,
      rotation: rotation,
      physical: Size(physicalWidth.toDouble(), physicalHeight.toDouble()),
      full: Size(width.toDouble(), height.toDouble()),
      safeInsets: insets,
      cutouts: bounds.cast<Rect>(),
      cutoutUnsupported: raw['cutoutUnsupported'] == true,
      edgeToEdgeCutoutFit: raw['edgeToEdgeCutoutFit'] != false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DisplayGeometry &&
      identity == other.identity &&
      rotation == other.rotation &&
      physical == other.physical &&
      full == other.full &&
      safeInsets == other.safeInsets &&
      listEquals(cutouts, other.cutouts) &&
      cutoutUnsupported == other.cutoutUnsupported &&
      edgeToEdgeCutoutFit == other.edgeToEdgeCutoutFit;

  @override
  int get hashCode => Object.hash(identity, rotation, physical, full,
      safeInsets, Object.hashAll(cutouts), cutoutUnsupported, edgeToEdgeCutoutFit);
}

/// Stores EchoStream-only preferences alongside existing global and per-game settings.
/// The native engine receives a resolved size for each new stream.
class StreamResolutionSettings extends ChangeNotifier {
  StreamResolutionSettings() {
    ready = _load();
  }

  static const _key = 'echo.streamResolution';
  static const _channel = MethodChannel('echostream/stream');
  late final Future<void> ready;
  late SharedPreferences _prefs;
  final _choices = <String, ResolutionChoice>{};
  final _sizes = <DisplayPosture, Size>{};
  final _geometries = <DisplayPosture?, Map<int, DisplayGeometry>>{};
  Size? _display;
  DisplayGeometry? activeGeometry;
  bool _defaultCameraCutout = true;
  final _cameraCutoutByPosture = <DisplayPosture, bool>{};

  bool get useCameraCutout => cameraCutoutFor(activePosture);

  bool cameraCutoutFor(DisplayPosture? posture) =>
      _cameraCutoutByPosture[posture] ?? _defaultCameraCutout;
  Size? get display => activeGeometry?.landscape.full ?? _display;
  bool get hasCameraCutout =>
      activeGeometry?.hasCutout == true ||
      (activePosture != null &&
          _geometries.entries.any((profile) =>
              profile.key != null &&
              profile.value.values.any((geometry) => geometry.hasCutout)));
  DisplayPosture? activePosture;
  bool separate = false;
  int _measurement = 0;

  @override
  void dispose() {
    _measurement++;
    super.dispose();
  }

  Future<void> _load() async {
    _prefs = await SharedPreferences.getInstance();
    try {
      final saved = jsonDecode(_prefs.getString(_key) ?? '{}') as Map;
      separate = saved['separate'] == true;
      final defaultCutout = saved['useCameraCutout'];
      if (defaultCutout is bool) _defaultCameraCutout = defaultCutout;
      final cutouts = saved['cameraCutoutByPosture'];
      for (final posture in DisplayPosture.values) {
        final value = cutouts is Map ? cutouts[posture.name] : null;
        if (value is bool) _cameraCutoutByPosture[posture] = value;
      }
      for (final entry in (saved['choices'] as Map? ?? {}).entries) {
        _choices[entry.key as String] = ResolutionChoice.fromJson(
            Map<String, dynamic>.from(entry.value as Map));
      }
      for (final posture in DisplayPosture.values) {
        final size = (saved['sizes'] as Map?)?[posture.name] as List?;
        if (size != null && size.length == 2) {
          _sizes[posture] =
              Size((size[0] as num).toDouble(), (size[1] as num).toDouble());
        }
      }
      final geometries = saved['geometry'];
      if (geometries is Map) {
        for (final posture in [null, ...DisplayPosture.values]) {
          final reports = geometries[posture?.name ?? 'default'];
          if (reports is! List) continue;
          for (final report in reports) {
            final geometry = DisplayGeometry.fromJson(report);
            if (geometry != null) {
              (_geometries[posture] ??= {})[geometry.rotation] = geometry;
            }
          }
        }
      }
    } on FormatException {
      // An unreadable preference is equivalent to an unconfigured profile.
    } on TypeError {
      // Older or incomplete values can be replaced by the next save.
    } on ArgumentError {
      // Unknown aspect ratios are ignored.
    }
  }

  Future<void> measure(Size physical, {bool native = true}) async {
    final request = ++_measurement;
    await ready;
    Map<String, Object?>? info;
    if (native) {
      try {
        info = await _channel
            .invokeMapMethod<String, Object?>('resolutionDisplay');
      } on MissingPluginException {
        // Flutter provides physical display dimensions on other platforms.
      } on PlatformException {
        // Keep measured Flutter dimensions if Android cannot inspect posture.
      }
    }
    if (request != _measurement) return;
    final reported = switch ((info?['width'], info?['height'])) {
      (final num width, final num height) when width > 0 && height > 0 =>
        Size(width.toDouble(), height.toDouble()),
      _ => physical,
    };
    final posture = switch (info?['posture']) {
      'folded' => DisplayPosture.folded,
      'unfolded' => DisplayPosture.unfolded,
      _ => null,
    };
    await recordDisplay(reported, posture,
        geometry: DisplayGeometry.fromJson(info));
  }

  Future<Dimensions> fitDecoder(
      String? profile, StreamRatio ratio, Dimensions size) async {
    final result =
        await _channel.invokeListMethod<int>('settingsFitResolution', {
      'profile': profile,
      'width': size.$1,
      'height': size.$2,
      'x': ratio.x,
      'y': ratio.y,
    });
    return result == null || result.length != 2 ? size : (result[0], result[1]);
  }

  Future<void> recordDisplay(Size physical, DisplayPosture? posture,
      {DisplayGeometry? geometry}) async {
    if (physical.isEmpty) return;
    final size = Size(physical.longestSide, physical.shortestSide);
    final before = (display, activePosture, activeGeometry);
    _display = size;
    activePosture = posture;

    final configurations = _geometries[posture] ??= {};
    var geometryChanged = false;
    if (geometry != null) {
      final previous = configurations[geometry.rotation];
      final changedDisplay = configurations.values.any((cached) =>
          cached.identity != geometry.identity ||
          cached.physical != geometry.physical ||
          cached.full.longestSide != geometry.full.longestSide ||
          cached.full.shortestSide != geometry.full.shortestSide);
      if (changedDisplay) configurations.clear();
      geometryChanged = changedDisplay || previous != geometry;
      if (geometryChanged) configurations[geometry.rotation] = geometry;
    }
    // A partial report can arrive before Android has delivered fullscreen
    // insets. Keep a matching measurement without stamping in temporary insets.
    final available = configurations.values.where((cached) =>
        cached.full.longestSide == size.width &&
        cached.full.shortestSide == size.height);
    activeGeometry = geometry ?? (available.isEmpty ? null : available.last);
    final newSize = posture != null && _sizes[posture] != size;
    if (newSize) _sizes[posture] = size;
    if (before != (display, activePosture, activeGeometry) || geometryChanged)
      notifyListeners();
    if (newSize || geometryChanged) await _save();
  }

  DisplayGeometry? geometryFor(DisplayPosture? posture) {
    final configurations = _geometries[posture ?? activePosture];
    final active = activePosture == posture || posture == null
        ? activeGeometry : null;
    if (active != null && active.full.width >= active.full.height) return active;
    final landscapeRotation = activeGeometry?.landscape.rotation;
    final cached = configurations?[landscapeRotation];
    if (cached != null && cached.full.width >= cached.full.height) return cached;
    final observed = active ?? configurations?.values.lastOrNull;
    if (observed == null || landscapeRotation == null) return observed?.landscape;
    return observed.forRotation(landscapeRotation).landscape;
  }

  Size? sizeFor(DisplayPosture? posture) {
    final geometry = geometryFor(posture);
    if (geometry != null) return geometry.full;
    if (posture == null || posture == activePosture) return display;
    // Older caches only record dimensions. Require a measurement where there
    // may be a cutout on that display.
    return hasCameraCutout ? null : _sizes[posture];
  }

  Rect? fittedVideo(DisplayPosture? posture, double aspect, {bool? includeCutout}) {
    final geometry = geometryFor(posture);
    final full = sizeFor(posture);
    return geometry?.fit(aspect, includeCutout: includeCutout ?? cameraCutoutFor(posture ?? activePosture)) ??
        (full == null ? null : fitCenteredVideo(Offset.zero & full, aspect));
  }

  Dimensions? effectiveChoice(ResolutionChoice choice, [DisplayPosture? posture]) =>
      choice.effective(fittedVideo(posture, choice.ratio.aspect)?.size);

  Future<void> setUseCameraCutout(bool value, {DisplayPosture? posture}) async {
    final target = posture ?? activePosture;
    if (cameraCutoutFor(target) == value) return;
    if (target == null) {
      _defaultCameraCutout = value;
    } else {
      _cameraCutoutByPosture[target] = value;
    }
    notifyListeners();
    await _save();
  }

  String _scope(String? game, DisplayPosture? posture) =>
      '${game ?? 'global'}:${posture?.name ?? 'all'}';

  ResolutionChoice choice(String? game, DisplayPosture? posture,
          {ResolutionChoice? legacy, bool inherit = true}) =>
      _choices[_scope(game, posture)] ??
      _choices[_scope(game, null)] ??
      (game != null && inherit
          ? _choices[_scope(null, posture)] ?? _choices[_scope(null, null)]
          : null) ??
      legacy ??
      const ResolutionChoice(native: false);

  Future<void> setChoice(
      String? game, DisplayPosture? posture, ResolutionChoice value) async {
    _choices[_scope(game, posture)] = value;
    notifyListeners();
    await _save();
  }

  Future<void> enableProfiles() async {
    separate = true;
    notifyListeners();
    await _save();
  }

  Future<void> resetGame(String game) async {
    _choices.removeWhere((key, _) => key.startsWith('$game:'));
    notifyListeners();
    await _save();
  }

  Future<void> _save() async {
    final success = await _prefs.setString(
        _key,
        jsonEncode({
          'separate': separate,
          'useCameraCutout': _defaultCameraCutout,
          'cameraCutoutByPosture': _cameraCutoutByPosture.map(
            (posture, value) => MapEntry(posture.name, value),
          ),
          'geometry': _geometries.map((posture, configurations) => MapEntry(
                posture?.name ?? 'default',
                configurations.values
                    .map((geometry) => geometry.toJson())
                    .toList(),
              )),
          'choices':
              _choices.map((key, value) => MapEntry(key, value.toJson())),
          'sizes': _sizes.map(
              (key, value) => MapEntry(key.name, [value.width, value.height])),
        }));
    if (!success) throw StateError('Could not save stream resolution');
  }
}

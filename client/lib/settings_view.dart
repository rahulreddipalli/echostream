import 'controller_navigation.dart';
import 'settings_components.dart';
import 'dart:async';
import 'package:flutter/material.dart';

import 'resolution_fields.dart';
import 'refresh_rate_control.dart';
import 'stream_resolution.dart';
import 'stream_resolution_view.dart' show ResolutionTrackShape;

typedef SettingsRows = List<Map<String, dynamic>>;
typedef SettingWrite = Future<bool> Function(String key, Object value);

SettingsRows _maps(Object? raw) => (raw as List? ?? const [])
    .map((item) => Map<String, dynamic>.from(item as Map)).toList();
String _str(Object? value) => value?.toString() ?? '';
int _int(Object? value, [int fallback = 0]) => (value as num?)?.toInt() ?? fallback;

const _icons = <String, IconData>{
  'video': Icons.monitor_rounded,
  'performance': Icons.speed_rounded,
  'audio': Icons.headphones_rounded,
  'controller': Icons.sports_esports_outlined,
  'input': Icons.keyboard_alt_outlined,
  'host': Icons.dns_outlined,
  'interface': Icons.dashboard_customize_outlined,
  'diagnostics': Icons.analytics_outlined,
};

const _controllerCategory = 'controller';

/// Per-library-session controller position for the settings pages of one profile.
class SettingsNavigationMemory {
  final _scroll = PageStorageBucket();
  final _focus = <(String?, bool), _SettingsFocusMemory>{};
}

/// Flutter owns the visible settings, the native engine owns their values.
class EchoSettingsView extends StatefulWidget {
  final bool demo, demoEnabled, useToolbar;
  final String? gameName;
  final SettingsNavigationMemory? navigationMemory;
  final Widget? artworkSettings;
  final Widget? onScreenControllerSettings;
  final VoidCallback? onDemoControls;
  final VoidCallback? onStreamBenchmark;
  final Widget Function(ResolutionChoice? legacy, bool inherit)? resolutionPage;
  final Future<SettingsRows> Function()? reset;
  final ValueChanged<bool> onDemo;
  final Future<SettingsRows> Function() load;
  final Future<SettingsRows> Function(String key, Object value) change;
  final Future<SettingsRows> Function(String key) action;
  const EchoSettingsView({super.key, required this.demo, required this.demoEnabled,
    required this.onDemo, required this.load, required this.change, required this.action,
    this.gameName, this.navigationMemory, this.reset, this.artworkSettings, this.onScreenControllerSettings,
    this.onDemoControls, this.onStreamBenchmark, this.resolutionPage, this.useToolbar = false});
  @override State<EchoSettingsView> createState() => _EchoSettingsViewState();
}

class _EchoSettingsViewState extends State<EchoSettingsView> with WidgetsBindingObserver {
  SettingsRows pages = [];
  String? category, error;
  bool advanced = false, loading = true, saving = false;
  final _localNavigation = SettingsNavigationMemory();
  SettingsNavigationMemory get _navigation => widget.navigationMemory ?? _localNavigation;
  bool navigatingBack = false;
  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(refresh());
  }
  @override void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !saving) unawaited(refresh());
  }
  Future<void> refresh() async {
    try {
      final next = await widget.load();
      if (mounted) setState(() { pages = next; error = null; loading = false; });
    } catch (_) {
      if (mounted) setState(() { error = 'Could not load streaming preferences.'; loading = false; });
    }
  }
  void open(String? id, {bool advancedPage = false, bool backwards = false}) {
    setState(() {
      category = id;
      advanced = advancedPage;
      navigatingBack = backwards;
      error = null;
    });
  }

  void back() => open(advanced ? category : null, backwards: true);
  Future<bool> mutate(Future<SettingsRows> Function() operation) async {
    if (saving) return false;
    setState(() { saving = true; error = null; });
    try {
      final next = await operation();
      if (mounted) setState(() { pages = next; });
      return true;
    } catch (_) {
      if (mounted) setState(() { error = 'Could not apply that setting. Check the value and try again.'; });
      return false;
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }
  Future<bool> write(String key, Object value) => mutate(() => widget.change(key, value));

  Widget routeTile(IconData icon, String title, String description, VoidCallback onTap) =>
      SettingsRow(title: title, description: description,
        leading: Icon(icon, color: Theme.of(context).colorScheme.primary, size: 25),
        trailing: const Icon(Icons.chevron_right), onTap: saving ? null : onTap,
        enabled: !saving);

  List<Widget> _controllerSettings(SettingsRows basic, SettingsRows advanced) {
    const onScreenKeys = {
      'seekbar_osc_opacity', 'checkbox_vibrate_osc',
      'checkbox_show_guide_button', 'option_reset_osc_preference',
    };
    const retiredRumbleKeys = {'checkbox_vibrate_fallback', 'checkbox_enable_device_rumble'};
    final rumble = basic.where((row) => row['key'] == 'checkbox_enable_rumble').firstOrNull;
    final strength = advanced.where((row) => row['key'] == 'seekbar_vibrate_fallback_strength').firstOrNull;
    final onScreen = basic.where((row) => onScreenKeys.contains(row['key'])).toList();
    final physical = basic.where((row) => !onScreenKeys.contains(row['key']) &&
        row['key'] != 'checkbox_enable_rumble').toList();
    final compatibility = advanced.where((row) => row['key'] != 'seekbar_vibrate_fallback_strength' &&
        !retiredRumbleKeys.contains(row['key'])).toList();
    Widget control(Map<String, dynamic> setting) => SettingControl(
      key: ValueKey(setting['key']), setting: setting,
      enabled: !saving && setting['enabled'] != false,
      write: write, action: (key) => mutate(() => widget.action(key)),
    );
    Widget heading(String title) => Padding(
      padding: const EdgeInsets.only(top: SettingsStyle.sectionGap, bottom: SettingsStyle.headingGap),
      child: Semantics(header: true, child: Text(title, style: SettingsStyle.heading(context))),
    );
    return [
      if (widget.gameName == null) ...[
        heading('Controller profile'),
        const _ControllerLayoutSettings(),
      ],
      if (rumble != null || physical.isNotEmpty) ...[
        heading('Physical controller'),
        ...settingsSeparated([
          if (rumble != null) control(rumble),
          if (rumble?['value'] == 'device' && strength != null) control(strength),
          for (final row in physical) control(row),
        ]),
      ],
      if (widget.onScreenControllerSettings != null || onScreen.isNotEmpty) ...[
        heading('On-screen controller'),
        widget.onScreenControllerSettings ?? Column(children: settingsSeparated(onScreen.map(control).toList()).toList()),
      ],
      if (compatibility.isNotEmpty) ...[
        heading('Compatibility'),
        ...settingsSeparated(compatibility.map(control).toList()),
      ],
    ];
  }

  @override Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final selected = pages.where((page) => page['id'] == category).firstOrNull;
    final hub = selected == null;
    final controllerMenu = !hub && category == _controllerCategory;
    final rows = _maps(selected?[advanced ? 'advanced' : 'basic'])
        .where((row) => row['key'] != 'list_languages' &&
            row['key'] != 'checkbox_mouse_emulation').toList();
    final advancedRows = _maps(selected?['advanced']);
    final hasAdvanced = advancedRows.isNotEmpty;
    final resolutionRow = rows.where((row) => row['key'] == 'list_resolution').firstOrNull;
    final pageTitle = _str(selected?['title']);
    final title = hub ? (widget.gameName == null ? 'Settings' : 'Game Settings') : advanced ? 'Advanced settings' : pageTitle;
    final backLabel = hub ? 'Back' : advanced ? 'Back to category' : 'Back to settings';
    final menu = (category, advanced);
    final content = _SettingsFocusPage(
      key: PageStorageKey(menu),
      memory: _navigation._focus.putIfAbsent(menu, _SettingsFocusMemory.new),
      ready: !loading,
      isCurrent: () => (category, advanced) == menu,
      child: ListView(primary: false, padding: const EdgeInsets.fromLTRB(SettingsStyle.inset, 4, SettingsStyle.inset, SettingsStyle.sectionGap),
        children: [Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!widget.useToolbar) ...[
            Row(children: [
              if (!hub) ...[
                IconButton(tooltip: backLabel,
                  onPressed: saving ? null : back, icon: const Icon(Icons.arrow_back_rounded)),
                const SizedBox(width: 4),
              ],
              Expanded(child: Text(title, style: SettingsStyle.toolbarTitle)),
              if (saving) const SizedBox(width: 18, height: 18,
                child: CircularProgressIndicator(strokeWidth: 2)),
            ]),
            if (!hub && advanced) Padding(padding: const EdgeInsets.only(left: 52, top: 3),
              child: Text(pageTitle, style: TextStyle(color: colors.onSurfaceVariant))),
            const SizedBox(height: 18),
          ],
          if (error != null) Row(children: [
            Expanded(child: Text(error!, style: TextStyle(color: colors.error))),
            if (hub) TextButton(onPressed: saving ? null : refresh, child: const Text('Retry')),
          ]),
          if (hub) ...[
            if (widget.gameName == null) ...[
              SettingsSwitch(value: widget.demo, title: 'Demo mode',
                description: 'Use the sample game library',
                onChanged: widget.demoEnabled && !saving ? widget.onDemo : null),
              if (pages.isNotEmpty) const SettingsDivider(),
            ],
            if (widget.gameName != null) ...[
              if (!widget.useToolbar) Text(widget.gameName!, style: Theme.of(context).textTheme.titleLarge),
              const Text('Changes apply to this game on this device. Other settings use your global defaults.'),
              if (widget.reset != null)
                Align(alignment: Alignment.centerLeft, child: TextButton(
                  onPressed: saving ? null : () => mutate(widget.reset!),
                  child: const Text('Reset game settings to defaults'),
                )),
            ],
            if (loading) const Center(child: Padding(padding: EdgeInsets.all(22),
              child: CircularProgressIndicator())),
            ...settingsSeparated([
              for (final p in pages)
                routeTile(_icons[p['id']] ?? Icons.tune, _str(p['title']), _str(p['summary']),
                  () => open(_str(p['id']))),
            ]),
            if (!loading && widget.gameName == null && widget.demo && widget.onDemoControls != null) ...[
                const SettingsDivider(),
                SettingsRow(title: 'Demo Host controls', description: 'Simulate wake and connection events',
                  onTap: widget.onDemoControls),
              ],
            const SizedBox(height: 16),
            if (widget.gameName == null) Text('EchoStream · 0.6.0', style: TextStyle(color: colors.onSurfaceVariant)),
          ] else if (controllerMenu) ..._controllerSettings(rows, advancedRows)
          else ...settingsSeparated([
            for (final setting in rows)
              if (setting['key'] == 'list_resolution' && widget.resolutionPage != null)
                widget.resolutionPage!(
                    switch (parseCustomResolution(_str(resolutionRow?['value']))) {
                      final dimensions? when resolutionRow?['overridden'] == true || resolutionRow?['configured'] == true =>
                        ResolutionChoice.legacy(dimensions),
                      _ => null,
                    },
                    resolutionRow?['overridden'] != true,
                )
              else if (setting['key'] == 'list_fps')
                RefreshRateControl(key: const ValueKey('list_fps'),
                  enabled: !saving && setting['enabled'] != false,
                  available: setting['enabled'] != false,
                  value: _str(setting['value']),
                  onSave: (value) => write('custom_refresh_rate', value))
              else SettingControl(
                key: ValueKey(setting['key']), setting: setting,
                enabled: !saving && setting['enabled'] != false, write: write,
                action: (key) => mutate(() => widget.action(key)),
              ),
            if (!advanced && category == 'interface') ...[
              const EchoLightModeSetting(),
              if (widget.artworkSettings != null) widget.artworkSettings!,
            ],
            if (!advanced && category == 'diagnostics' && widget.onStreamBenchmark != null)
              routeTile(Icons.speed_rounded, 'Stream Benchmark', '', widget.onStreamBenchmark!),
            if (!advanced && hasAdvanced)
              routeTile(Icons.tune, 'Advanced settings', '', () => open(category, advancedPage: true)),
          ]),
        ])],
      ));
    final subtitle = hub ? widget.gameName : advanced ? pageTitle : null;
    void goBack() {
      if (saving) return;
      if (hub) {
        Navigator.of(context).maybePop();
      } else {
        back();
      }
    }
    return Actions(
      actions: {
        ControllerCommandIntent: CallbackAction<ControllerCommandIntent>(onInvoke: (intent) {
          if (saving || hub) return null;
          final step = switch (intent.command) {
            ControllerCommand.previousSection => -1,
            ControllerCommand.nextSection => 1,
            _ => 0,
          };
          if (step == 0) return null;
          final index = pages.indexWhere((page) => page['id'] == category);
          final next = index + step;
          if (next >= 0 && next < pages.length) {
            final nextPage = pages[next];
            open(_str(nextPage['id']), advancedPage: advanced &&
                nextPage['id'] != _controllerCategory && _maps(nextPage['advanced']).isNotEmpty);
          }
          return null;
        }),
      },
      child: PopScope(
      canPop: hub && !saving,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && !hub && !saving) back();
      },
      child: widget.useToolbar ? Actions(
        actions: <Type, Action<Intent>>{
          DismissIntent: CallbackAction<DismissIntent>(onInvoke: (_) {
            goBack();
            return null;
          }),
        },
        child: LayoutBuilder(builder: (context, bounds) {
          double heightFor(String label, TextStyle style) {
            final painter = TextPainter(text: TextSpan(text: label, style: style),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context))
              ..layout(maxWidth: (bounds.maxWidth - (saving ? 112 : 72)).clamp(1.0, double.infinity));
            final height = painter.height;
            painter.dispose();
            return height;
          }
          final toolbarTitle = Theme.of(context).textTheme.titleLarge!
              .merge(SettingsStyle.toolbarTitle).copyWith(color: colors.onSurface);
          final toolbarSubtitle = Theme.of(context).textTheme.bodySmall!
              .merge(SettingsStyle.supporting(context));
          final titleHeight = heightFor(title, toolbarTitle);
          final subtitleHeight = subtitle == null ? 0.0 :
              heightFor(subtitle, toolbarSubtitle);
          final toolbarHeight = (titleHeight + subtitleHeight + 12)
              .clamp(SettingsStyle.toolbar, double.infinity).toDouble();
          return Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          titleTextStyle: toolbarTitle,
          scrolledUnderElevation: 0,
          surfaceTintColor: Colors.transparent,
          toolbarHeight: toolbarHeight,
          titleSpacing: 0,
          leading: IconButton(
            tooltip: backLabel,
            icon: const BackButtonIcon(),
            onPressed: saving ? null : goBack,
          ),
          title: subtitle == null ? Text(title) : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title),
              Text(subtitle, style: toolbarSubtitle),
            ],
          ),
          actions: [
            if (saving) const Padding(padding: EdgeInsets.only(right: 20),
              child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
          ],
        ),
        body: SafeArea(child: PageStorage(
          bucket: _navigation._scroll,
          child: ClipRect(child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 160),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [
              for (final old in previous)
                IgnorePointer(child: ExcludeFocus(child: ExcludeSemantics(child: old))),
              if (current != null) current,
            ]),
            transitionBuilder: (child, animation) {
              final incoming = child.key == PageStorageKey(menu);
              final direction = (navigatingBack ? -1.0 : 1.0) * (incoming ? 1 : -1);
              return FadeTransition(opacity: animation, child: SlideTransition(
                position: Tween(begin: Offset(direction * .055, 0), end: Offset.zero).animate(animation),
                child: child,
              ));
            },
            child: content,
          )),
        )),
      );
        }),
      ) : content,
    ));
  }
}

class _SettingsFocusMemory {
  int? index;
}

class _ControllerLayoutSettings extends StatelessWidget {
  const _ControllerLayoutSettings();

  @override
  Widget build(BuildContext context) {
    final layout = ControllerNavigation.layoutOf(context);
    final effectiveLayout = ControllerNavigation.effectiveLayoutOf(context);
    final connected = ControllerNavigation.physicalControllerOf(context);
    final family = layout == ControllerLayout.auto
        ? ControllerNavigation.connectedFamilyOf(context) ?? effectiveLayout.family!
        : effectiveLayout.family!;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: SettingsStyle.headingGap),
      SizedBox(width: double.infinity, child: SegmentedButton<ControllerLayout>(
        showSelectedIcon: false,
        expandedInsets: EdgeInsets.zero,
        style: SettingsStyle.segmented(context),
        segments: [
          for (final profile in ControllerLayout.values)
            ButtonSegment(value: profile, label: Text(profile.label)),
        ],
        selected: {layout},
        onSelectionChanged: connected
            ? (selection) => ControllerNavigation.setLayout(context, selection.single)
            : null,
      )),
      const SizedBox(height: SettingsStyle.headingGap),
      Text(
        connected
            ? '${family.label} Connected'
            : 'No controller connected. Using the on-screen controller.',
        style: SettingsStyle.supporting(context),
      ),
      SettingsSwitch(
        title: 'Swap face buttons',
        description: 'Match Switch button labels to Xbox-style prompts in streamed games.',
        value: ControllerNavigation.invertSwitchButtonsOf(context),
        onChanged: connected && effectiveLayout == ControllerLayout.nintendo
            ? (invert) => ControllerNavigation.setInvertSwitchButtons(context, invert)
            : null,
      ),
    ]);
  }
}

class _SettingsFocusPage extends StatefulWidget {
  const _SettingsFocusPage({super.key, required this.memory, required this.ready,
    required this.isCurrent, required this.child});
  final _SettingsFocusMemory memory;
  final bool ready;
  final bool Function() isCurrent;
  final Widget child;

  @override
  State<_SettingsFocusPage> createState() => _SettingsFocusPageState();
}

class _SettingsFocusPageState extends State<_SettingsFocusPage> {
  final _scope = FocusScopeNode(debugLabel: 'Settings rows',
    directionalTraversalEdgeBehavior: TraversalEdgeBehavior.parentScope);
  bool _restoreQueued = false;
  bool _restoring = false;
  FocusNode? _lastFocus;

  List<FocusNode> get _targets => _scope.traversalDescendants
      .where((node) => node is! FocusScopeNode && node.context?.mounted == true)
      .toList(growable: false);

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_focusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ControllerNavigation.activeOf(context)) _restore();
  }

  @override
  void didUpdateWidget(_SettingsFocusPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.ready && widget.ready) _restore();
  }

  void _restore() {
    if (_restoreQueued || !widget.ready) return;
    _restoreQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restoreQueued = false;
      if (!mounted || !widget.isCurrent() || _scope.hasFocus ||
          ModalRoute.of(context)?.isCurrent == false ||
          !ControllerNavigation.activeOf(context)) return;
      final targets = _targets;
      if (targets.isEmpty) return;
      final index = (widget.memory.index ?? 0).clamp(0, targets.length - 1);
      _restoring = true;
      targets[index].requestFocus();
    });
  }

  void _focusChanged() {
    if (!mounted || !_scope.hasFocus || !widget.isCurrent()) return;
    final node = FocusManager.instance.primaryFocus;
    if (node == _lastFocus) return;
    final index = _targets.indexOf(node!);
    if (index < 0) return;
    _lastFocus = node;
    final previous = widget.memory.index;
    widget.memory.index = index;
    if (_restoring && previous != null) {
      _restoring = false;
      return;
    }
    _restoring = false;
    if (!ControllerNavigation.activeOf(context)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.isCurrent() || !node.hasPrimaryFocus) return;
      final target = node.context;
      if (target == null || !target.mounted) return;
      final duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : ControllerNavigation.focusMoveDuration;
      if (ControllerRevealStart.contains(target)) {
        final position = Scrollable.maybeOf(target, axis: Axis.vertical)?.position;
        if (position != null && position.hasContentDimensions) {
          if (duration == Duration.zero) position.jumpTo(position.minScrollExtent);
          else unawaited(position.animateTo(position.minScrollExtent,
            duration: duration, curve: Curves.easeOutCubic));
        }
      } else {
        Scrollable.ensureVisible(target, alignment: .5,
          duration: duration, curve: Curves.easeOutCubic);
      }
    });
  }

  bool _move(TraversalDirection direction) {
    if (direction != TraversalDirection.up && direction != TraversalDirection.down) return false;
    final current = FocusManager.instance.primaryFocus;
    if (current == null || !_scope.hasFocus) return false;
    final center = current.rect.center;
    FocusNode? best;
    var distance = double.infinity;
    var horizontal = double.infinity;
    for (final node in _targets) {
      final other = node.rect.center;
      final delta = (other.dy - center.dy) * (direction == TraversalDirection.up ? -1 : 1);
      if (delta <= 8) continue;
      final dx = (other.dx - center.dx).abs();
      if (delta < distance - 8 || ((delta - distance).abs() <= 8 && dx < horizontal)) {
        best = node;
        distance = delta;
        horizontal = dx;
      }
    }
    if (best == null && direction == TraversalDirection.up &&
        ControllerRevealStart.contains(current.context)) {
      final position = Scrollable.maybeOf(current.context!, axis: Axis.vertical)?.position;
      if (position != null && position.hasContentDimensions &&
          position.pixels > position.minScrollExtent + .5) {
        if (MediaQuery.disableAnimationsOf(context)) {
          position.jumpTo(position.minScrollExtent);
        } else {
          unawaited(position.animateTo(position.minScrollExtent,
            duration: ControllerNavigation.focusMoveDuration, curve: Curves.easeOutCubic));
        }
        return true;
      }
    }
    best?.requestFocus();
    // Back stays reachable above the first row through normal traversal.
    return best != null || direction == TraversalDirection.down;
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_focusChanged);
    _scope.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Actions(
    actions: {
      ControllerGridMoveIntent: CallbackAction<ControllerGridMoveIntent>(
        onInvoke: (intent) => _move(intent.direction)),
    },
    child: FocusScope(node: _scope, child: widget.child),
  );
}

class SettingControl extends StatelessWidget {
  final Map<String, dynamic> setting;
  final bool enabled;
  final SettingWrite write;
  final Future<bool> Function(String) action;
  const SettingControl({super.key, required this.setting, required this.enabled,
    required this.write, required this.action});
  String get id => _str(setting['key']);
  @override Widget build(BuildContext context) {
    final summary = _str(setting['summary']), title = _str(setting['title']);
    if (setting['kind'] == 'rumbleMode') {
      return _RumbleModeSetting(
        selected: _str(setting['value']),
        onChange: enabled ? (value) => write(id, value) : null,
      );
    }
    if (setting['kind'] == 'compactChoice') {
      return CompactSettingChoice(setting: setting, enabled: enabled,
        onChanged: (value) => write(id, value));
    }
    if (setting['kind'] == 'toggle') {
      return SettingsSwitch(title: title, description: summary,
        value: setting['value'] == true, onChanged: enabled ? (v) => write(id, v) : null);
    }
    if (setting['kind'] == 'action') {
      return SettingsRow(title: title, description: summary, enabled: enabled,
        trailing: const Icon(Icons.chevron_right), onTap: () => action(id));
    }
    if (setting['kind'] == 'slider') {
      return InlineSettingSlider(setting: setting, enabled: enabled, write: write);
    }
    return Padding(padding: const EdgeInsets.symmetric(vertical: SettingsStyle.rowPadding),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: SettingsStyle.title),
      if (summary.isNotEmpty) ...[
        const SizedBox(height: SettingsStyle.descriptionGap),
        Text(summary, style: SettingsStyle.supporting(context)),
      ],
      const SizedBox(height: SettingsStyle.headingGap),
      switch (setting['kind']) {
        'choice' => InlineSettingChoice(setting: setting, enabled: enabled, write: write),
        'text' => InlineSettingText(setting: setting, enabled: enabled, write: write),
        _ => const SizedBox.shrink(),
      }
    ]));
  }
}

class _RumbleModeSetting extends StatelessWidget {
  const _RumbleModeSetting({required this.selected, required this.onChange});
  final String selected;
  final ValueChanged<String>? onChange;

  @override
  Widget build(BuildContext context) {
    final description = switch (selected) {
      'off' => 'Rumble disabled',
      'device' => 'Using device vibration for rumble',
      _ => 'Gamepad rumble enabled',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: SettingsStyle.rowPadding),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Enable rumble', style: SettingsStyle.title),
        const SizedBox(height: SettingsStyle.descriptionGap),
        Text(description, style: SettingsStyle.supporting(context)),
        const SizedBox(height: SettingsStyle.headingGap),
        SegmentedButton<String>(
          key: const ValueKey('rumble-mode-selector'),
          style: SettingsStyle.segmented(context),
          showSelectedIcon: false,
          expandedInsets: EdgeInsets.zero,
          segments: const [
            ButtonSegment(value: 'off', label: Text('Off')),
            ButtonSegment(value: 'controller', label: Text('Controller')),
            ButtonSegment(value: 'device', label: Text('Device')),
          ],
          selected: {selected},
          onSelectionChanged: onChange == null ? null : (selection) => onChange!(selection.single),
        ),
      ]),
    );
  }
}

class InlineSettingSlider extends StatefulWidget {
  final Map<String, dynamic> setting;
  final bool enabled;
  final SettingWrite write;
  const InlineSettingSlider({super.key, required this.setting, required this.enabled, required this.write});
  @override State<InlineSettingSlider> createState() => _InlineSettingSliderState();
}
class _InlineSettingSliderState extends State<InlineSettingSlider> {
  late final controller = TextEditingController(text: display(saved));
  final focus = FocusNode();
  double? drag;
  bool saving = false;
  bool restoreRejectedOnBlur = false;
  String? error;

  int get saved => _int(widget.setting['value']);

  @override void initState() {
    super.initState();
    focus.addListener(_focusChanged);
  }

  @override void didUpdateWidget(InlineSettingSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_int(oldWidget.setting['value']) != saved &&
        !focus.hasFocus && !saving && drag == null) {
      controller.text = display(saved);
      error = null;
    }
  }

  void _focusChanged() {
    if (!mounted) return;
    setState(() {});
    if (!focus.hasFocus && drag == null) {
      final restoreRejected = restoreRejectedOnBlur;
      restoreRejectedOnBlur = false;
      apply(restoreRejected: restoreRejected);
    }
  }

  @override void dispose() {
    focus.removeListener(_focusChanged);
    focus.dispose();
    controller.dispose();
    super.dispose();
  }

  int get divisor => _int(widget.setting['divisor'], 1).clamp(1, 100000).toInt();
  String display(num raw) {
    final n = raw / divisor;
    return n == n.roundToDouble() ? n.toInt().toString() : n.toStringAsFixed(3).replaceFirst(RegExp(r'0+$'), '');
  }
  Future<void> apply({bool restoreRejected = false}) async {
    if (saving || !widget.enabled) return;
    if (controller.text == display(saved) && error == null) return;
    final number = double.tryParse(controller.text.trim().replaceAll(',', '.'));
    final min = _int(widget.setting['min']);
    final max = _int(widget.setting['manualMax'], _int(widget.setting['max']));
    if (number == null || !number.isFinite || number * divisor < min || number * divisor > max) {
      setState(() {
        if (restoreRejected) controller.text = display(saved);
        error = 'Enter ' + display(min) + '–' + display(max) + '.';
      });
      return;
    }
    final value = (number * divisor).round();
    if (value == saved) {
      setState(() { controller.text = display(saved); error = null; });
      return;
    }
    setState(() { saving = true; error = null; });
    final ok = await widget.write(_str(widget.setting['key']), value);
    if (!mounted) return;
    setState(() {
      saving = false;
      if (ok) {
        controller.text = display(value);
      } else {
        if (restoreRejected) controller.text = display(saved);
        error = 'This value could not be saved.';
      }
    });
  }
  @override Widget build(BuildContext context) {
    final s = widget.setting;
    final min = _int(s['min']).toDouble(), max = _int(s['max'], 100).toDouble();
    final step = _int(s['step'], 1).clamp(1, 10000000);
    final raw = drag ?? _int(s['value']).toDouble();
    final suffix = _str(s['suffix']);
    final divisions = ((max - min) / step).round().clamp(1, 10000).toInt();
    final title = _str(s['title']);
    final summary = _str(s['summary']);
    final sliderEnabled = widget.enabled && !saving && !focus.hasFocus;
    Future<void> select(num value) async {
      final next = (min + ((value - min) / step).round() * step).clamp(min, max).round();
      if (next == saved && drag == null) return;
      setState(() {
        drag = next.toDouble();
        controller.text = display(next);
        error = null;
        saving = true;
      });
      final ok = await widget.write(_str(s['key']), next);
      if (mounted) setState(() {
        drag = null;
        saving = false;
        controller.text = display(ok ? next : saved);
      });
    }
    return ControllerSlider(
      enabled: s['enabled'] != false, manualField: focus,
      onAdjust: (delta) {
        if (sliderEnabled) unawaited(select(raw + delta * step));
      },
      builder: (context, track) => Padding(
      padding: const EdgeInsets.symmetric(vertical: SettingsStyle.headingGap),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SettingsSliderEntry(
        title: title, unit: suffix, description: summary, error: error,
        fieldKey: ValueKey('slider-entry-${s['key']}'),
        controller: controller, focus: focus, enabled: widget.enabled && !saving,
        signed: min < 0, onSubmitted: apply,
        onControllerDismiss: () => restoreRejectedOnBlur = true,
      ),
      const SizedBox(height: SettingsStyle.descriptionGap),
      // Keep visible endpoint labels centred on the exact track endpoints.
      LayoutBuilder(builder: (context, constraints) {
        final labels = [display(min), display(max)];
        final style = SettingsStyle.supporting(context, size: 12);
        final measure = TextPainter(textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context));
        var gutter = 16.0;
        for (final label in labels) {
          measure.text = TextSpan(text: label, style: style);
          measure.layout();
          if (measure.width / 2 + 2 > gutter) gutter = measure.width / 2 + 2;
        }
        measure.dispose();
        gutter = gutter.clamp(0.0, constraints.maxWidth / 4);
        return Column(children: [
          SliderTheme(
            data: SliderTheme.of(context).copyWith(trackShape: ResolutionTrackShape(gutter)),
            child: SizedBox(height: SettingsStyle.touch,
              child: FocusTraversalGroup(
                descendantsAreTraversable: !ControllerNavigation.activeOf(context),
                child: Slider(key: track, padding: EdgeInsets.zero,
                value: raw.clamp(min, max).toDouble(), min: min, max: max > min ? max : min + 1,
                divisions: divisions,
                onChanged: sliderEnabled ? (v) => setState(() {
                  drag = v;
                  controller.text = display(v);
                  error = null;
                }) : null,
                onChangeEnd: sliderEnabled ? select : null,
              )),
            ),
          ),
          Row(children: [
            SizedBox(width: gutter * 2, child: Text(labels.first, textAlign: TextAlign.center, style: style)),
            const Spacer(),
            SizedBox(width: gutter * 2, child: Text(labels.last, textAlign: TextAlign.center, style: style)),
          ]),
        ]);
      }),
    ])));
  }
}

class CompactSettingChoice extends StatelessWidget {
  const CompactSettingChoice({super.key, required this.setting,
    required this.enabled, required this.onChanged});

  final Map<String, dynamic> setting;
  final bool enabled;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final choices = _maps(setting['options']);
    final value = _str(setting['value']);
    final selected = choices.where((choice) => _str(choice['value']) == value).firstOrNull;
    final colors = Theme.of(context).colorScheme;
    return PopupMenuButton<String>(
      tooltip: _str(setting['title']),
      enabled: enabled && choices.isNotEmpty,
      initialValue: value,
      onSelected: onChanged,
      itemBuilder: (context) => [
        for (final option in choices)
          PopupMenuItem(value: _str(option['value']), child: Text(_str(option['label']))),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Row(children: [
          Expanded(child: Text(_str(setting['title']),
            style: const TextStyle(fontWeight: FontWeight.w600))),
          const SizedBox(width: 12),
          Flexible(child: Text(_str(selected?['label'] ?? value),
            textAlign: TextAlign.end, style: TextStyle(color: colors.onSurfaceVariant))),
          const SizedBox(width: 8),
          const Icon(Icons.expand_more),
        ]),
      ),
    );
  }
}

class InlineSettingChoice extends StatefulWidget {
  final Map<String, dynamic> setting;
  final bool enabled;
  final SettingWrite write;
  const InlineSettingChoice({super.key, required this.setting, required this.enabled, required this.write});
  @override State<InlineSettingChoice> createState() => _InlineSettingChoiceState();
}
class _InlineSettingChoiceState extends State<InlineSettingChoice> {
  bool editing = false;
  String? resolutionSeed;
  final controller = TextEditingController();
  @override void dispose() { controller.dispose(); super.dispose(); }
  String get customKey => _str(widget.setting['customKey']);
  bool get resolution => customKey == 'edit_diy_w_h';
  bool matches(String a, String b) {
    if (a.isEmpty || b.isEmpty) return false;
    if (resolution) return a == b;
    final x = double.tryParse(a), y = double.tryParse(b);
    return x != null && y != null ? x == y : a == b;
  }
  Widget radio(String title, bool selected, VoidCallback? onTap, {String? subtitle}) =>
      SettingsRadio(title: title, description: subtitle, selected: selected, onTap: onTap);
  Future<void> apply() async {
    final ok = await widget.write(customKey, controller.text);
    if (mounted && ok) setState(() => editing = false);
  }
  @override Widget build(BuildContext context) {
    final s = widget.setting;
    final options = _maps(s['options']);
    final current = _str(s['value']), custom = _str(s['customValue']);
    final isCustom = customKey.isNotEmpty && matches(current, custom);
    final warn = isCustom || options.any((option) =>
      option['warning'] == true && _str(option['value']) == current);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ...settingsSeparated([
      for (final option in options)
        if (customKey.isEmpty || !matches(_str(option['value']), custom))
          radio(_str(option['label']), !editing && current == _str(option['value']),
            widget.enabled ? () {
              setState(() { editing = false; resolutionSeed = null; });
              widget.write(_str(s['key']), _str(option['value']));
            } : null),
      ]),
      if (customKey.isNotEmpty) ...[
        if (options.any((o) => !matches(_str(o['value']), custom))) const SettingsDivider(),
        radio(resolution ? 'Custom resolution' : 'Custom refresh rate', editing || isCustom,
          widget.enabled ? () {
            if (resolution) {
              if (editing || isCustom) return;
              setState(() {
                resolutionSeed = custom.isNotEmpty ? custom : current;
                editing = true;
              });
              if (parseCustomResolution(custom) != null) widget.write(customKey, custom);
            } else {
              setState(() {
                editing = true;
                controller.text = custom;
              });
            }
          } : null,
          subtitle: custom.isEmpty ? null : resolution ? custom.replaceAll('x', ' × ') : custom + ' Hz'),
        if (resolution && (editing || isCustom))
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 4, 6, 8),
            child: ResolutionFields(
              initialValue: resolutionSeed ?? custom,
              enabled: widget.enabled,
              onSave: (value) => widget.write(customKey, value),
            ),
          ),
        if (editing && !resolution) Padding(padding: const EdgeInsets.fromLTRB(10, 4, 6, 8),
          child: Column(children: [
            ControllerTextField(controller: controller, autofocus: true, enabled: widget.enabled,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textInputAction: TextInputAction.done, onSubmitted: (_) => apply(),
              decoration: const InputDecoration(labelText: 'Refresh rate (Hz)', hintText: '120')),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton(onPressed: () => setState(() => editing = false), child: const Text('Cancel')),
              FilledButton(onPressed: widget.enabled ? apply : null, child: const Text('Apply')),
            ]),
          ])),
      ],
      if (warn && _str(s['warning']).isNotEmpty) Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(_str(s['warning']), style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant))),
    ]);
  }
}

class InlineSettingText extends StatefulWidget {
  final Map<String, dynamic> setting;
  final bool enabled;
  final SettingWrite write;
  const InlineSettingText({super.key, required this.setting, required this.enabled, required this.write});
  @override State<InlineSettingText> createState() => _InlineSettingTextState();
}
class _InlineSettingTextState extends State<InlineSettingText> {
  late final TextEditingController controller;
  @override void initState() { super.initState(); controller = TextEditingController(text: _str(widget.setting['value'])); }
  @override void dispose() { controller.dispose(); super.dispose(); }
  @override Widget build(BuildContext context) => Row(children: [
    Expanded(child: ControllerTextField(controller: controller, enabled: widget.enabled)),
    const SizedBox(width: 8),
    FilledButton(onPressed: widget.enabled ? () => widget.write(_str(widget.setting['key']), controller.text) : null,
      child: const Text('Apply')),
  ]);
}

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;
import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport, RenderBox;
import 'android_layout.dart';
import 'controller_navigation.dart';
import 'ambient_spill.dart';
import 'echo_material.dart';
import 'library_refresh.dart';
import 'library_search.dart';
import 'demo_settings.dart';
import 'demo_settings_inventory.dart';
import 'demo_session.dart';
import 'embedded_player.dart';
import 'core.dart';
import 'demo.dart';
import 'artwork.dart';
import 'game_catalog.dart';
import 'game_detail_layout.dart';
import 'game_switch_dialog.dart';
import 'host_panel.dart';
import 'host_resume_transition.dart';
import 'preview_controls.dart';
import 'touch_controller_settings.dart';
import 'artwork_settings.dart';
import 'settings_view.dart';
import 'settings_components.dart';
import 'resolution_fields.dart';
import 'stream_resolution.dart';
import 'stream_resolution_view.dart';

void main() => runApp(const EchoApp());
SystemUiOverlayStyle echoSystemBars(bool light) => SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  systemNavigationBarColor: Colors.transparent,
  statusBarIconBrightness: light ? Brightness.dark : Brightness.light,
  systemNavigationBarIconBrightness: light ? Brightness.dark : Brightness.light,
  statusBarBrightness: light ? Brightness.light : Brightness.dark,
);

ThemeData echoTheme({bool light = false}) {
  final p = light ? EchoColors.light : EchoColors.dark;
  final brightness = light ? Brightness.light : Brightness.dark;
  return ThemeData(
      brightness: brightness, useMaterial3: true,
      scaffoldBackgroundColor: p.ink,
      colorScheme: ColorScheme.fromSeed(seedColor: p.accent, brightness: brightness).copyWith(
        primary: p.accent, onPrimary: light ? const Color(0xfffafaff) : p.ink, surface: p.surface,
        secondary: p.green, onSurface: p.foreground,
        secondaryContainer: light ? const Color(0xffcbe8d9) : p.green,
        onSecondaryContainer: light ? const Color(0xff153f30) : p.ink,
        onSurfaceVariant: p.secondaryText, outline: p.edge, error: p.error,
        surfaceContainerLow: p.surface,
        surfaceContainer: p.surface,
        surfaceContainerHigh: p.raised,
        surfaceContainerHighest: p.raised,
        errorContainer: p.closeActionColor,
        onErrorContainer: p.closeActionText,
      ),
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.disabled) ? p.foreground.withValues(alpha: .10)
            : states.contains(WidgetState.selected) ? p.accent : p.raised),
        thumbColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.disabled) ? p.foreground.withValues(alpha: .30)
            : states.contains(WidgetState.selected)
                ? (light ? Colors.white : p.ink) : p.secondaryText),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) =>
          states.contains(WidgetState.selected) ? Colors.transparent : p.secondaryText.withValues(alpha: .55)),
      ),
      dividerColor: p.edge,
      appBarTheme: AppBarTheme(backgroundColor: p.ink, surfaceTintColor: Colors.transparent,
          systemOverlayStyle: echoSystemBars(light)),
      cardTheme: CardThemeData(color: p.surface, surfaceTintColor: Colors.transparent),
      dialogTheme: DialogThemeData(backgroundColor: p.panelMaterial, surfaceTintColor: Colors.transparent),
      popupMenuTheme: PopupMenuThemeData(color: p.panelMaterial, surfaceTintColor: Colors.transparent),
      bottomSheetTheme: BottomSheetThemeData(backgroundColor: p.panelMaterial, surfaceTintColor: Colors.transparent),
      inputDecorationTheme: InputDecorationTheme(
        filled: true, fillColor: p.surface, contentPadding: const EdgeInsets.symmetric(vertical: 15, horizontal: 15),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.edge)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.edge)),
      ),
      filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
        minimumSize: const Size(96, 48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      )),
      outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
        minimumSize: const Size(96, 48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        side: BorderSide(color: p.edge),
      )),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.surface, indicatorColor: p.raised, labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      ),
    );
}

class EchoApp extends StatefulWidget {
  const EchoApp({super.key, this.catalog, this.embeddedHostOverride, this.hostStorage});
  final GameCatalog? catalog;
  @visibleForTesting
  final bool? embeddedHostOverride;
  @visibleForTesting
  final Storage? hostStorage;

  @override
  State<EchoApp> createState() => _EchoAppState();
}

class _EchoAppState extends State<EchoApp> {
  static const _themeKey = 'echo.lightMode';
  final _navigator = GlobalKey<NavigatorState>();
  bool light = false;
  bool _edited = false;

  @override
  void initState() {
    super.initState();
    unawaited(_restoreTheme());
  }

  Future<void> _restoreTheme() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted && !_edited && prefs.getBool(_themeKey) == true) {
      setState(() => light = true);
    }
  }

  Future<void> _setLight(bool value) async {
    _edited = true;
    setState(() => light = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_themeKey, value);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'EchoStream',
    navigatorKey: _navigator,
    locale: const Locale('en'),
    debugShowCheckedModeBanner: false,
    theme: echoTheme(light: light),
    themeAnimationDuration: Duration.zero,
    builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
      value: echoSystemBars(light),
      child: EchoThemePreference(
        light: light, onChanged: _setLight,
        child: ControllerNavigation(navigator: _navigator, child: child!),
      ),
    ),
    home: EchoScreen(catalog: widget.catalog, embeddedHostOverride: widget.embeddedHostOverride, hostStorage: widget.hostStorage),
  );
}

enum EchoPage { library, favorites, settings }

enum _HostOperation { loadingCache, checking, waking, connecting, reconnecting }
enum SortMode { alphabetical, recent }
enum _InitialLaunchPhase { fade, expand, covered, reveal }

class EchoScreen extends StatefulWidget {
  const EchoScreen({super.key, this.catalog, this.embeddedHostOverride, this.hostStorage});
  final GameCatalog? catalog;
  @visibleForTesting
  final bool? embeddedHostOverride;
  @visibleForTesting
  final Storage? hostStorage;
  @override
  State<EchoScreen> createState() => _EchoScreenState();
}
class _EchoScreenState extends State<EchoScreen>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  late final storage = widget.hostStorage ?? Storage();
  late final GameCatalog catalog = widget.catalog ?? GameCatalog();
  bool _catalogStarted = false;
  final search = TextEditingController();
  final searchFocus = FocusNode(debugLabel: 'Library search');
  final searchFieldKey = GlobalKey();
  double? searchReturnOffset;
  ({FocusNode? focus, double offset, String query})? _searchShortcutReturn;
  bool _restoringSearch = false;
  int _libraryMoveGeneration = 0;
  bool _offscreenGridMove = false;
  bool _minimizingGame = false;
  bool _returningToLibrary = false;
  final _hostPanelKey = GlobalKey();
  final _inlinePlayerFocus = FocusNode(debugLabel: 'Play fullscreen');
  FocusNode? _inlineFocusBeforeFullscreen;
  bool detailFromCompactSearch = false;
  HostSettings settings = const HostSettings();
  Library? library;
  EchoPage page = EchoPage.library;
  static const _librarySortPreference = 'echo.librarySort';
  SortMode sort = SortMode.alphabetical;
  final Set<String> favourites = {};
  final List<String> recent = [];
  List<String> libraryRecent = const [];
  bool searchActive = false;
  String status = 'Connecting';
  String? error;
  Game? launching, demoRetry;
  String? detailGameId;
  Game? _detailGameSnapshot;
  String? launchError, launchErrorGameId;
  final previewArtworkKey = GlobalKey();
  final launchViewportKey = GlobalKey();
  final inlineArtworkKey = GlobalKey();
  late final initialLaunchAnimation = AnimationController(vsync: this);
  _InitialLaunchPhase? initialLaunchPhase;
  Rect? initialLaunchBounds;
  late final _resumeAnimation = AnimationController(
    vsync: this, duration: hostResumeDuration, reverseDuration: const Duration(milliseconds: 280),
  );
  late final _resumeLibraryOpacity = ReverseAnimation(
    _resumeAnimation.drive(CurveTween(curve: hostResumeLibraryFade)),
  );
  Rect? _hostResumeOrigin, _hostResumeFocus;
  Completer<void>? _resumeVideoPaint, _resumeForeground;
  bool _nativeResumeHandoff = false;
  bool _nativeResumeReturned = false;
  bool _nativeResumeFullscreen = false;
  Completer<void>? fullscreenVideoPaint;
  final desktopViewportKey = GlobalKey();
  final androidViewportKey = GlobalKey();
  final settingsButtonKey = GlobalKey();
  final gameSettingsCardKey = GlobalKey();
  final headerCoverKey = GlobalKey();
  final libraryCoverKeys = <String, GlobalKey>{};
  late final gamePageAnimation = AnimationController(vsync: this, value: 1);
  Rect? gamePageSource;
  Rect? gamePageDestination;
  bool _detailUsesLandscapeArtwork = false;
  bool settingsOpen = false;
  FocusNode? returnFocus;
  final _hostCardFocus = FocusNode(debugLabel: 'Floating host', skipTraversal: true);
  final _hostPanel = GlobalKey<HostPanelState>();
  final _portraitFocus = FocusNode(debugLabel: 'Game portrait');
  bool _hostExpanded = false;
  FocusNode? _focusBeforeHost;
  bool get _hostControllerActive => _hostExpanded;
  Future<StreamFormat>? detailQuality;
  String? qualityGameId;
  final libraryScroll = ScrollController();
  final _libraryRefreshView = GlobalKey<LibraryRefreshState>();
  bool _scrollingToRefresh = false;
  final _sortFocus = FocusNode(debugLabel: 'Library sort');
  final _refreshFocus = FocusNode(debugLabel: 'Library refresh');
  FocusNode? _compactLibraryActionPreview;
  Timer? _compactLibraryActionPreviewTimer;
  final _allGamesFocus = FocusNode(debugLabel: 'All Games');
  final _favouritesFocus = FocusNode(debugLabel: 'Favourites');
  final _librarySettingsFocus = FocusNode(debugLabel: 'Library Settings');
  final Map<String, FocusNode> gameFocus = {};
  bool busy = false, loaded = false, demo = true, cancelled = false;
  int generation = 0, launchStep = 0;
  Game? demoSession;
  NativeOriginSession? nativeOriginSession;
  StreamSubscription<NativeOriginSession?>? nativeOriginSessionSubscription;
  StreamFormat? demoSessionFormat;
  bool demoFullscreen = false;
  bool _demoControlsOpen = false;
  final _embeddedPlayer = EmbeddedPlayer();
  Game? _liveGame;
  ({int revision, int epoch, String uuid, Game game})? _endedStream;
  StreamFormat? _liveFormat;
  String? _closePreviewGameId;
  late final _closeVideoCurtain = AnimationController(vsync: this);
  bool _showStartupPromptHint = false;
  bool _inlinePlayer = false;
  bool _playerKeyboardFocused = false;
  bool _refocusingGame = false, _refocusDenied = false;
  final _refocusGameFocus = FocusNode(debugLabel: 'Refocus game');
  final _playerKeyboard = ValueNotifier<int>(0);

  bool get _playerFocusBlocked => !demo && demoFullscreen && _embeddedPlayer.focusLost;

  void _toggleDemoControls() {
    if (demoFullscreen && !_playerFocusBlocked) {
      setState(() => _demoControlsOpen = !_demoControlsOpen);
      if (!demo) {
        _embeddedPlayer.inputMode(_demoControlsOpen || _playerKeyboardFocused ? 'overlay' : 'gameplay');
      }
    }
  }

  Future<void> _refocusGame() async {
    if (_refocusingGame || !_playerFocusBlocked) return;
    final revision = _embeddedPlayer.revision;
    setState(() {
      _refocusingGame = true;
      _refocusDenied = false;
    });
    var accepted = false;
    try {
      accepted = await _embeddedPlayer.refocusGame();
    } on PlatformException {
      // The host may have stopped or Windows may have denied activation.
    }
    if (!mounted || revision != _embeddedPlayer.revision) return;
    setState(() {
      _refocusingGame = false;
      _refocusDenied = !accepted && _playerFocusBlocked;
    });
  }
  bool materialsActive = true;
  final displayedArtwork = ValueNotifier<DisplayedArtwork?>(null);
  Rect? cinematicSource;
  bool cinematicFromPreview = false;
  late final cinematic = AnimationController(vsync: this, value: 1);
  late final demoMotion = AnimationController(vsync: this, duration: const Duration(seconds: 12));
  bool demoPaired = false, demoAutoSleep = true, demoWakeTimeout = false;
  bool demoDisconnected = false;
  bool demoCloseFails = false;
  bool closingDemoGame = false;
  String? demoCloseError;
  final demoSettings = DemoSettings();
  final resolutionSettings = StreamResolutionSettings();
  final touchControllerSettings = TouchControllerSettings();
  StreamSubscription<Object?>? resolutionDisplaySubscription;
  (int, Size, Size)? measuredResolutionDisplay;
  Timer? resolutionDisplayDebounce;
  bool _explicitDemoResolution = false;
  final demoDefaults = {for (final setting in DemoSetting.values) setting: setting.defaultValue};
  final demoProfiles = <String, Map<DemoSetting, String>>{};
  bool embeddedStreaming = false;
  bool favouritesOnly = false;
  bool get androidLayout => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get showingFavourites => androidLayout ? favouritesOnly : page == EchoPage.favorites;
  String? selectedOrigin;
  OriginSnapshot origins = const OriginSnapshot();
  Timer? discoveryTimer;
  bool readingOrigins = false, originAction = false;
  String? originError;
  String? _lastFocusedPc;
  int _hostEpoch = 0;
  int _discoveryEpoch = 0;
  int _healthTicks = 0;
  DateTime? _searchStarted;
  _HostOperation? _hostOperation;
  bool _companionDisconnected = false;
  bool _hostOnline = false, _closingHostGame = false, _resumingHostGame = false;
  bool _browseOfflineHost = false;
  bool _healthProbe = false, _demoHostSelected = true;
  bool _hostOperationFromGrid = false;
  OriginHost? _pendingPair;
  List<OriginHost> _savedHosts = [];
  Future<void> _hostWrites = Future.value();
  Future<bool>? _libraryRefresh;
  int? _libraryRefreshEpoch;
  bool _libraryRefreshScans = false;
  NativeOriginSession? _knownHostGame;
  Game? _lastKnownGame;
  DateTime? _demoSyncedAt;
  final _hostClock = ValueNotifier(DateTime.now());
  Timer? _hostTimeTimer;
  static const _wakeCooldownSeconds = 10;
  final _hostWakeCooldowns = <String, Timer>{};

  OriginHost? get _selectedPc =>
      origins.hosts.where((pc) => pc.uuid == selectedOrigin).firstOrNull ??
      _savedHosts.where((pc) => pc.uuid == selectedOrigin).firstOrNull;

  bool _hostCurrent(int epoch, String? uuid) =>
      mounted && !demo && _hostEpoch == epoch && selectedOrigin == uuid;

  Future<void> _writeHosts(Future<void> Function() action) {
    final write = _hostWrites.then((_) => action());
    _hostWrites = write.catchError((Object _) {});
    return write;
  }

  void _setKnownGame(NativeOriginSession? session) {
    final ended = _endedStream;
    if (ended != null && ended.revision == _embeddedPlayer.revision &&
        ended.epoch == _hostEpoch && ended.uuid == selectedOrigin &&
        (session == null || !session.matches(ended.game))) {
      _endedStream = null;
      if (launchErrorGameId == ended.game.id) {
        launchError = null;
        launchErrorGameId = null;
      }
    }
    _knownHostGame = session;
    if (session == null) {
      nativeOriginSession = null;
      _lastKnownGame = null;
    } else {
      final current = games.where(session.matches).firstOrNull;
      if (current != null) _lastKnownGame = current;
      if (_lastKnownGame != null && !session.matches(_lastKnownGame!)) _lastKnownGame = null;
    }
    unawaited(_writeHosts(() => storage.saveRunningHostGame(session)).catchError((Object _) {}));
  }

  bool get _needsDemoHost => demo && !_demoHostSelected;

  List<Game> get games => demo
      ? [for (final appId in demoSteamAppIds)
          Game('steam-$appId', 'Steam game', null, null, steamAppId: appId)]
      : embeddedStreaming && (selectedOrigin == null || library?.hostUuid != selectedOrigin)
          ? const []
          : library?.games ?? [];

  @override
  void initState() {
    super.initState();
    catalog.addListener(_catalogChanged);
    _configureEmbeddedPlayer();
    unawaited(catalog.initialize());
    WidgetsBinding.instance.addObserver(this);
    unawaited(loadDemoSettings());
    resolutionSettings.addListener(_resolutionChanged);
    searchFocus.addListener(() {
      if (!mounted) return;
      if (searchFocus.hasFocus && androidLayout && libraryScroll.hasClients) {
        searchReturnOffset ??= libraryScroll.offset;
      }
      setState(() {});
    });
    search.addListener(() {
      if (!mounted) return;
      if (_movingGridFocus) _cancelLibraryMove();
      final active = search.text.trim().isNotEmpty;
      if (androidLayout && active && !searchActive && !_restoringSearch && libraryScroll.hasClients) {
        searchReturnOffset ??= libraryScroll.offset;
        libraryScroll.jumpTo(0);
      }
      setState(() => searchActive = active);
    });
    if (supportsLiveHost || widget.embeddedHostOverride == true) {
      unawaited(initialize());
    } else {
      // The browser and unsupported desktop platforms are intentionally demo-only.
      // Do not touch native secure-storage plugins in these environments.
      loaded = true;
      demo = true;
      status = 'Sleeping';
    }
  }
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _measureResolutionDisplay(onlyIfChanged: true);
    catalog.language = 'english';
    if (!_catalogStarted) {
      _catalogStarted = true;
      if (demo) unawaited(catalog.warm(games));
    }
  }

  @override
  void didChangeMetrics() {
    if (!androidLayout) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _measureResolutionDisplay(onlyIfChanged: true);
    });
  }

  void _measureResolutionDisplay({bool onlyIfChanged = false}) {
    if (!mounted || !androidLayout) return;
    final view = View.of(context);
    final configuration = (view.display.id, view.display.size, view.physicalSize);
    if (onlyIfChanged && measuredResolutionDisplay == configuration) return;
    measuredResolutionDisplay = configuration;
    void measure() {
      unawaited(resolutionSettings.measure(view.display.size).catchError((Object _) {}));
    }
    if (embeddedStreaming) {
      // A fold can change both the screen and the posture callback.
      resolutionDisplayDebounce?.cancel();
      resolutionDisplayDebounce = Timer(const Duration(milliseconds: 120), measure);
    } else {
      measure();
    }
  }

  bool _lastCutoutPreference = false;
  StreamRatio? _displayedResolutionRatio;
  DisplayGeometry? _lastResolutionGeometry;
  DisplayPosture? _lastResolutionPosture;

  void _resolutionChanged() {
    if (!mounted) return;
    final previous = _lastCutoutPreference;
    final sameDisplay = _lastResolutionGeometry == resolutionSettings.activeGeometry &&
        _lastResolutionPosture == resolutionSettings.activePosture;
    _lastResolutionGeometry = resolutionSettings.activeGeometry;
    _lastResolutionPosture = resolutionSettings.activePosture;
    _lastCutoutPreference = resolutionSettings.useCameraCutout;
    final aspect = _displayedResolutionRatio?.aspect;
    if (sameDisplay && previous != _lastCutoutPreference && aspect != null &&
        resolutionSettings.fittedVideo(_resolutionPosture, aspect, includeCutout: previous) ==
            resolutionSettings.fittedVideo(_resolutionPosture, aspect)) {
      return;
    }
    setState(() => detailQuality = null);
  }

  void _catalogChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _compactLibraryActionPreviewTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _embeddedPlayer.dispose();
    _playerKeyboard.dispose();
    _refocusGameFocus.dispose();
    catalog.removeListener(_catalogChanged);
    unawaited(resolutionDisplaySubscription?.cancel());
    resolutionDisplayDebounce?.cancel();
    resolutionSettings.removeListener(_resolutionChanged);
    resolutionSettings.dispose();
    touchControllerSettings.dispose();
    if (widget.catalog == null) catalog.dispose();
    if (demoFullscreen && androidLayout) unawaited(setPlayerFullscreen(false));
    searchFocus.dispose();
    _hostCardFocus.dispose();
    _portraitFocus.dispose();
    _inlinePlayerFocus.dispose();
    search.dispose();
    final readiness = fullscreenVideoPaint;
    if (readiness != null && !readiness.isCompleted) readiness.complete();
    initialLaunchAnimation.dispose();
    _closeVideoCurtain.dispose();
    _resumeAnimation.dispose();
    final resumePaint = _resumeVideoPaint;
    if (resumePaint != null && !resumePaint.isCompleted) resumePaint.complete();
    _resumeForeground?.complete();
    _resumeForeground = null;
    cinematic.dispose();
    gamePageAnimation.dispose();
    demoMotion.dispose();
    displayedArtwork.dispose();
    libraryScroll.dispose();
    _sortFocus.dispose();
    _refreshFocus.dispose();
    _allGamesFocus.dispose();
    _favouritesFocus.dispose();
    _librarySettingsFocus.dispose();
    for (final node in gameFocus.values) {
      node.dispose();
    }
    discoveryTimer?.cancel();
    _hostTimeTimer?.cancel();
    for (final timer in _hostWakeCooldowns.values) {
      timer.cancel();
    }
    _hostClock.dispose();
    unawaited(nativeOriginSessionSubscription?.cancel());
    if (embeddedStreaming) unawaited(stopOriginDiscovery().catchError((Object _) {}));
    generation++;
    super.dispose();
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    final active = state == AppLifecycleState.resumed;
    final returned = active && !materialsActive;
    if (materialsActive != active) setState(() => materialsActive = active);
    if (active) {
      if (returned && _nativeResumeHandoff) _nativeResumeReturned = true;
      if (returned && _nativeResumeFullscreen) {
        // Flutter may have stopped painting while the native Activity was in
        // front. Paint the fullscreen starting frame before shrinking it.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && materialsActive) _finishNativeResumeReturn();
        });
      }
      _resumeForeground?.complete();
      _resumeForeground = null;
    }
    if (!loaded) return;
    if (active) {
      _measureResolutionDisplay();
      if (detailGameId == null && !demoFullscreen && _hostResumeOrigin == null &&
          FocusManager.instance.primaryFocus is FocusScopeNode &&
          _searchShortcutReturn == null && !searchFocus.hasFocus &&
          !ControllerTextField.hasNavigationFocus(searchFocus)) restoreGameFocus();
      if (embeddedStreaming && !demo) {
        unawaited(beginDiscovery());
        if (_hostOnline) unawaited(_checkHostHealth());
        else if (selectedOrigin != null && !_browseOfflineHost && !busy && _hostOperation == null) {
          unawaited(_connectSelected(keepPanelOpen: true));
        }
      } else if (!busy && !demo) {
        unawaited(sync());
      }
    } else {
      discoveryTimer?.cancel();
      discoveryTimer = null;
      _discoveryEpoch++;
    }
  }
  Future<void> loadDemoSettings({bool reload = false}) async {
    _explicitDemoResolution = await demoSettings.read('defaults.resolution') != null;
    final profiles = <String, Map<DemoSetting, String>>{};
    final defaults = {for (final setting in DemoSetting.values) setting: setting.defaultValue};
    final paired = await demoSettings.read('paired');
    final autoSleep = await demoSettings.read('autoSleep');
    for (final setting in DemoSetting.values) {
      final value = await demoSettings.read('defaults.${setting.name}');
      if (value != null && setting.accepts(value)) defaults[setting] = value;
    }
    for (final appId in demoSteamAppIds) {
      final profile = <DemoSetting, String>{};
      for (final setting in DemoSetting.values) {
        final value = await demoSettings.read('game.steam-$appId.${setting.name}');
        if (value != null && setting.accepts(value)) profile[setting] = value;
      }
      profiles['steam-$appId'] = profile;
    }
    if (!mounted) return;
    setState(() {
      detailQuality = null;
      for (final entry in defaults.entries) {
        if (reload || demoDefaults[entry.key] == entry.key.defaultValue) demoDefaults[entry.key] = entry.value;
      }
      for (final entry in profiles.entries) {
        if (reload) {
          demoProfiles[entry.key] = entry.value;
        } else {
          demoProfiles.putIfAbsent(entry.key, () => entry.value);
        }
      }
      demoPaired = demoPaired || paired == 'true';
      demoAutoSleep = demoAutoSleep && autoSleep != 'false';
    });
  }

  void saveDemoSetting(String key, String? value) {
    unawaited(demoSettings.save(key, value).catchError((Object _) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save your demo settings.')),
      );
    }));
  }

  void editDemoGame(Game game) {
    if (androidLayout) {
      unawaited(openAndroidSettings(game: game));
      return;
    }
    if (embeddedStreaming) {
      final profile = gameProfileId(demo ? 'demo' : (selectedOrigin ?? ''), game.id);
      Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
        builder: (context) => EchoSettingsView(
          useToolbar: true,
          gameName: catalog.titleFor(game),
          onScreenControllerSettings: _touchControllerSettingsPage(perGame: true),
          demo: demo,
          demoEnabled: false,
          onDemo: (_) {},
          load: () => streamSettingsSnapshot(profile: profile),
          change: (key, value) => changeStreamSetting(key, value, profile: profile),
          action: (_) async => [],
          reset: () => _resetResolutionProfile(profile),
          resolutionPage: (legacy, inherit) => _resolutionPage(
            profile: profile, game: game, legacy: legacy, inherit: inherit),
        ),
      ));
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (context) => _demoSettingsView(game: game),
    ));
  }

  Future<void> initialize() async {
    try {
      final embedded = widget.embeddedHostOverride ?? await hasEmbeddedStreaming();
      final s = await storage.settings();
      final uuid = embedded ? await storage.selectedOrigin() : null;
      final cached = embedded
          ? (uuid == null ? null : await storage.readOriginCache(uuid))
          : (s.configured ? await storage.readCache(s) : null);
      final preferences = await storage.readPreferences();
      final savedSort = (await SharedPreferences.getInstance()).getString(_librarySortPreference);
      final saved = embedded ? await storage.savedHosts() : <OriginHost>[];
      final running = uuid == null ? null : await storage.runningHostGame(uuid);
      final savedMode = embedded ? await storage.liveHostsEnabled() : null;
      final liveEnabled = embedded && (savedMode ?? (uuid != null));
      final focused = embedded ? await storage.focusedHost() : null;
      final companionDisconnected = !embedded && await storage.companionDisconnected();
      if (!mounted) return;
      setState(() {
        embeddedStreaming = embedded;
        selectedOrigin = uuid;
        _knownHostGame = running;
        _lastFocusedPc = focused;
        _companionDisconnected = companionDisconnected;
        _savedHosts = saved;
        origins = OriginSnapshot(hosts: saved);
        settings = s; library = cached; loaded = true;
        demo = embedded ? !liveEnabled : !s.configured || !supportsLiveHost;
        status = demo ? 'Sleeping' : _companionDisconnected ? 'Offline' : 'Checking connection';
        sort = savedSort == SortMode.recent.name ? SortMode.recent : SortMode.alphabetical;
        favourites.addAll(preferences['favourites'] ?? <String>[]);
        recent.addAll(preferences['recent'] ?? <String>[]);
        libraryRecent = List.of(recent);
      });
      if (embedded) {
        resolutionDisplaySubscription = const EventChannel('echostream/resolution-display')
            .receiveBroadcastStream().listen((_) => _measureResolutionDisplay(), onError: (Object _) {});
        nativeOriginSessionSubscription = watchNativeOriginSession().listen((session) {
          if (mounted) setState(() {
            nativeOriginSession = session;
            if (session != null && !demo && session.hostUuid == selectedOrigin) _setKnownGame(session);
          });
        }, onError: (Object _) {
          if (mounted) setState(() => nativeOriginSession = null);
        });
      }
      if (embedded && !demo) {
        unawaited(beginDiscovery());
        if (uuid != null) await _connectSelected();
      } else if (!demo && !_companionDisconnected) {
        await sync();
      }
    } catch (_) {
      if (mounted) {
        final embedded = widget.embeddedHostOverride ?? await hasEmbeddedStreaming();
        if (mounted) setState(() { embeddedStreaming = embedded; demo = true; loaded = true; status = 'Sleeping'; });
      }
    }
  }
  void savePreferences() {
    unawaited(storage.savePreferences({'favourites': favourites.toList(), 'recent': recent}).catchError((Object _) {}));
  }
  void toggleFavorite(Game game) {
    setState(() {
      if (!favourites.add(game.id)) favourites.remove(game.id);
    });
    savePreferences();
  }
  void recordPlay(Game game) {
    recent.remove(game.id);
    recent.insert(0, game.id);
    if (recent.length > 40) recent.removeLast();
    savePreferences();
  }
  void navigate(EchoPage next) {
    if (busy && launching != null) return;
    if (_hostExpanded) _toggleHost();
    setState(() {
      if (androidLayout && next == EchoPage.library && page != EchoPage.library) libraryRecent = List.of(recent);
      page = next;
      if (!androidLayout) search.clear();
    });
  }

  void _toggleHost() {
    _cancelLibraryMove();
    final expand = !_hostExpanded;
    if (expand) {
      final focus = FocusManager.instance.primaryFocus;
      _focusBeforeHost = focus is FocusScopeNode || focus == _hostCardFocus ? null : focus;
    }
    setState(() => _hostExpanded = expand);
    if (expand && embeddedStreaming && !demo && discoveryTimer == null) unawaited(beginDiscovery());
  }

  void setDemo(bool value) {
    if ((!supportsLiveHost && !value) || runningOriginGame != null || _closingHostGame) return;
    _hostEpoch++;
    _discoveryEpoch++;
    discoveryTimer?.cancel();
    discoveryTimer = null;
    if (embeddedStreaming) {
      unawaited(_writeHosts(() => storage.setLiveHostsEnabled(value == false)).catchError((Object _) {}));
      if (value) unawaited(stopOriginDiscovery().catchError((Object _) {}));
    }
    setState(() {
      generation++; busy = false; demo = value; error = null;
      _hostOperation = null;
      _hostOnline = false;
      detailGameId = null; detailQuality = null;
      status = demo ? 'Sleeping' : 'Offline';
      if (page != EchoPage.settings) page = EchoPage.library;
      search.clear();
    });
    if (embeddedStreaming && !demo) {
      unawaited(beginDiscovery());
      if (selectedOrigin != null) {
        final uuid = selectedOrigin!;
        final epoch = _hostEpoch;
        unawaited(storage.readOriginCache(uuid).then<void>((cache) async {
          if (!_hostCurrent(epoch, uuid)) return;
          setState(() => library = cache);
          if (!_browseOfflineHost) await _connectSelected();
        }));
      } else if (!_hostExpanded) {
        _toggleHost();
      }
    } else if (!demo && settings.configured) {
      unawaited(sync());
    }
  }

  Future<bool> sync({bool showError = false, bool rescan = false}) async {
    if (embeddedStreaming && !demo) {
      return _refreshSelectedLibrary(rescan: rescan);
    }
    if (demo || busy || _companionDisconnected || !settings.configured) return false;
    final s = settings;
    final op = ++generation;
    setState(() { busy = true; status = 'Syncing library'; error = null; });
    try {
      final raw = await HostApi(s).get('/v1/library');
      raw['echo_synced_at'] = DateTime.now().toUtc().toIso8601String();
      final lib = Library.fromJson(raw);
      if (!mounted || op != generation) return false;
      await storage.writeCache(s, raw);
      if (!mounted || op != generation) return false;
      setState(() { library = lib; status = 'Online'; });
      return true;
    } catch (_) {
      if (mounted && op == generation) setState(() {
        status = 'Offline';
        if (showError || library == null) error = embeddedStreaming ? 'Host unavailable. Check pairing and networking.' : 'Host unavailable. Check networking and credentials.';
      });
      return false;
    } finally {
      if (mounted && op == generation) {
        setState(() => busy = false);
      }
    }
  }
  Future<void> editSettings() async {
    if (busy || !supportsLiveHost) return;
    if (embeddedStreaming) { _toggleHost(); return; }
    final s = await showDialog<HostSettings>(context: context,
        builder: (_) => SettingsDialog(settings: settings));
    if (s == null || !mounted) return;
    try {
      await storage.saveSettings(s);
      await storage.setCompanionDisconnected(false);
      final cached = await storage.readCache(s);
      if (!mounted) return;
      setState(() {
        settings = s; library = cached; demo = false; status = 'Checking connection';
        error = null; page = EchoPage.library; _companionDisconnected = false; _hostExpanded = false;
      });
      await sync(showError: true);
    } catch (e) {
      if (mounted) setState(() => error = 'Unable to save connection: $e');
    }
  }
  Future<void> wakeOrigin() async {
    if (busy || demo || !settings.configured) return;
    setState(() { busy = true; status = 'Sending wake request'; error = null; });
    try {
      await wake(settings);
      final api = HostApi(settings);
      final stop = DateTime.now().add(const Duration(seconds: 85));
      while (mounted && DateTime.now().isBefore(stop)) {
        try {
          await api.get('/v1/status');
          if (mounted) setState(() { busy = false; status = 'Online'; });
          await sync(showError: true);
          return;
        } catch (_) { await Future<void>.delayed(const Duration(seconds: 2)); }
      }
      if (mounted) setState(() { status = 'Offline'; error = 'Host did not respond to Wake-on-LAN.'; });
    } catch (_) {
      if (mounted) setState(() => error = 'Wake-on-LAN failed.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
  Future<void> openPlayer() async {
    if (!supportsLiveHost || (demo && !embeddedStreaming)) return;
    try { await openStreamingClient(settings); }
    catch (e) { if (mounted) setState(() => error = 'Could not open streaming client: $e'); }
  }
  Future<void> beginDiscovery() async {
    if (!embeddedStreaming || demo || !materialsActive) return;
    final epoch = ++_discoveryEpoch;
    discoveryTimer?.cancel();
    discoveryTimer = null;
    _searchStarted = DateTime.now();
    try {
      await startOriginDiscovery();
      if (!mounted || epoch != _discoveryEpoch || !materialsActive) return;
      await refreshOrigins();
      if (!mounted || epoch != _discoveryEpoch || !materialsActive) return;
      discoveryTimer = Timer.periodic(const Duration(seconds: 2), (_) => unawaited(refreshOrigins()));
    } catch (_) {
      if (mounted && epoch == _discoveryEpoch) {
        setState(() => origins = OriginSnapshot(hosts: _savedHosts, error: 'Discovery unavailable'));
      }
    }
  }

  Future<void> refreshOrigins() async {
    if (readingOrigins || !embeddedStreaming || demo || !materialsActive) return;
    readingOrigins = true;
    final epoch = _discoveryEpoch;
    try {
      final snapshot = await originSnapshot();
      if (!mounted || epoch != _discoveryEpoch || demo) return;
      final previous = _selectedPc;
      final live = {for (final pc in snapshot.saved) pc.uuid: pc};
      final merged = [
        for (final pc in _savedHosts)
          if (live.remove(pc.uuid) case final current?) current
          else if (!snapshot.ready) pc.lastKnown,
        ...live.values,
      ];
      final records = merged.map((pc) => pc.lastKnown).toList();
      if (!listEquals(_savedHosts.map((pc) => (pc.uuid, pc.name, pc.address, pc.canWake)).toList(),
          records.map((pc) => (pc.uuid, pc.name, pc.address, pc.canWake)).toList())) {
        _savedHosts = records;
        unawaited(_writeHosts(() => storage.saveHosts(records)).catchError((Object _) {}));
      }
      setState(() => origins = OriginSnapshot(
        hosts: [...merged, ...snapshot.discovered], ready: snapshot.ready,
        scanning: snapshot.scanning,
        error: snapshot.error ?? (!snapshot.ready && _searchStarted != null &&
            DateTime.now().difference(_searchStarted!) > const Duration(seconds: 12) ? 'Discovery unavailable' : null),
      ));
      final observed = _selectedPc;
      if (selectedOrigin != null && !busy && _hostOperation == null && !_closingHostGame) {
        if (_hostOnline && observed?.state == 'offline') {
          unawaited(_connectSelected(reconnect: true));
        } else if (!_hostOnline && observed?.online == true && previous?.online != true) {
          unawaited(_connectSelected(reconnect: true));
        } else if (_hostOnline && ++_healthTicks >= 8) {
          _healthTicks = 0;
          unawaited(_checkHostHealth());
        }
      }
    } catch (_) {
      if (mounted && epoch == _discoveryEpoch) {
        setState(() => origins = OriginSnapshot(hosts: _savedHosts, error: 'Discovery unavailable'));
      }
    } finally {
      readingOrigins = false;
    }
  }

  Future<void> _checkHostHealth() async {
    final uuid = selectedOrigin, epoch = _hostEpoch;
    if (_healthProbe || uuid == null || !_hostOnline || _hostOperation != null || busy || _closingHostGame) return;
    _healthProbe = true;
    try {
      final running = await probeOrigin(uuid);
      if (_hostCurrent(epoch, uuid) && !busy && !_closingHostGame) {
        setState(() => _setKnownGame(running));
      }
    } catch (_) {
      if (_hostCurrent(epoch, uuid) && _hostOperation == null && !busy && !_closingHostGame) {
        unawaited(_connectSelected(reconnect: true));
      }
    } finally {
      _healthProbe = false;
    }
  }

  Future<bool> _connectSelected({
    bool wakeAllowed = false,
    bool reconnect = false,
    bool refresh = true,
    bool keepPanelOpen = false,
  }) async {
    final uuid = selectedOrigin;
    if (uuid == null || demo || _hostOperation != null) return false;
    final epoch = ++_hostEpoch;
    bool current() => _hostCurrent(epoch, uuid);
    setState(() {
      _hostOnline = false;
      _hostOperation = reconnect ? _HostOperation.reconnecting : _HostOperation.checking;
      originError = null;
    });
    final pc = _selectedPc;
    try {
      NativeOriginSession? running;
      if (pc?.state != 'offline' || !wakeAllowed) {
        try {
          running = await probeOrigin(uuid);
        } on PlatformException catch (failure) {
          if (failure.message == 'Pairing required') rethrow;
          if (!current()) return false;
          if (!wakeAllowed || (pc ?? _selectedPc)?.canWake != true) rethrow;
          await _wakeSelected(uuid, current);
          if (!current()) return false;
          running = await _probeAfterWake(uuid, current);
        }
      } else if (pc?.canWake == true) {
        await _wakeSelected(uuid, current);
        if (!current()) return false;
        running = await _probeAfterWake(uuid, current);
      } else {
        if (current()) setState(() => originError = 'Wake information is unavailable. Turn on your PC and retry.');
        return false;
      }
      if (!current()) return false;
      setState(() {
        _hostOnline = true;
        _setKnownGame(running);
        status = 'Online';
        _hostOperation = null;
        _hostOperationFromGrid = false;
        if (!keepPanelOpen && !reconnect && !_browseOfflineHost) _hostExpanded = false;
        _browseOfflineHost = false;
      });
      unawaited(_writeHosts(() => storage.rememberConnectedHost(uuid)).catchError((Object _) {}));
      if (!refresh) return true;
      final refreshed = await _refreshSelectedLibrary();
      return current() && refreshed;
    } catch (failure) {
      if (current()) {
        setState(() {
          status = 'Offline';
          if (failure is PlatformException && failure.message == 'Pairing required') {
            originError = 'Pairing required';
          } else if (_hostOperation == _HostOperation.waking) {
            originError = "PC didn't respond";
          } else if (wakeAllowed || (_hostOperationFromGrid && pc?.online == true)) {
            originError = "Couldn't connect";
          }
        });
      }
      return false;
    } finally {
      if (current() && _hostOperation != null) {
        setState(() {
          _hostOperation = null;
          _hostOperationFromGrid = false;
        });
      }
    }
  }

  Future<void> _wakeSelected(String uuid, bool Function() current) async {
    if (!current()) return;
    setState(() => _hostOperation = _HostOperation.waking);
    await wakeSavedOrigin(uuid);
  }

  String? get _hostWakeCountdownLabel {
    final cooldown = _hostWakeCooldowns[selectedOrigin];
    return cooldown == null ? null : 'Waking PC · ${_wakeCooldownSeconds - cooldown.tick}s';
  }

  bool get _canRequestHostWake => !demo && !_hostOnline && !busy &&
      !originAction && _hostOperation == null && _selectedPc?.canWake == true &&
      !_hostWakeCooldowns.containsKey(selectedOrigin);

  Future<void> _requestHostWake() async {
    if (!_canRequestHostWake) return;
    final pc = _selectedPc!;
    final timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (timer.tick >= _wakeCooldownSeconds) {
        timer.cancel();
        _hostWakeCooldowns.remove(pc.uuid);
      }
      if (!demo && selectedOrigin == pc.uuid) setState(() {});
    });
    setState(() {
      _hostWakeCooldowns[pc.uuid] = timer;
      originError = null;
    });
    try {
      await wakeSavedOrigin(pc.uuid);
    } catch (_) {
      if (mounted && !demo && selectedOrigin == pc.uuid &&
          identical(_hostWakeCooldowns[pc.uuid], timer)) {
        setState(() => originError = "Couldn't send wake request");
      }
    }
  }

  Future<NativeOriginSession?> _probeAfterWake(String uuid, bool Function() current) async {
    final deadline = DateTime.now().add(const Duration(seconds: 75));
    while (current() && DateTime.now().isBefore(deadline)) {
      try {
        final snapshot = await originSnapshot();
        if (!current()) break;
        if (snapshot.hosts.any((pc) => pc.uuid == uuid && pc.online)) {
          setState(() => _hostOperation = _HostOperation.connecting);
          return await probeOrigin(uuid);
        }
        await Future<void>.delayed(const Duration(seconds: 2));
      } on PlatformException catch (failure) {
        if (failure.message == 'Pairing required') rethrow;
        if (current()) await Future<void>.delayed(const Duration(seconds: 2));
      }
    }
    throw TimeoutException('PC did not respond');
  }

  Future<bool> _refreshSelectedLibrary({bool rescan = false}) async {
    final current = _libraryRefresh;
    if (current != null && _libraryRefreshEpoch == _hostEpoch) {
      if (!rescan || _libraryRefreshScans) return current;
      final epoch = _hostEpoch;
      await current;
      if (!mounted || epoch != _hostEpoch) return false;
      return _refreshSelectedLibrary(rescan: true);
    }
    final uuid = selectedOrigin;
    if (uuid == null || !_hostOnline || demo) return Future.value(false);
    final epoch = _hostEpoch;
    final refresh = _fetchSelectedLibrary(uuid, epoch, rescan: rescan);
    _libraryRefresh = refresh;
    _libraryRefreshEpoch = epoch;
    _libraryRefreshScans = rescan;
    unawaited(refresh.whenComplete(() {
      if (identical(_libraryRefresh, refresh)) {
        _libraryRefresh = null;
        _libraryRefreshEpoch = null;
        _libraryRefreshScans = false;
        if (mounted) setState(() {});
      }
    }));
    if (library == null) setState(() {});
    return refresh;
  }

  Future<bool> _fetchSelectedLibrary(String uuid, int epoch, {required bool rescan}) async {
    bool current() => _hostCurrent(epoch, uuid);
    try {
      final raw = await nativeLibrary(uuid, rescan: rescan);
      if (!current()) return false;
      raw['echo_synced_at'] = DateTime.now().toUtc().toIso8601String();
      final fresh = Library.fromJson(raw);
      if (fresh.hostUuid != uuid) throw const FormatException('Host identity changed');
      await _writeHosts(() => storage.writeOriginCache(uuid, raw, isCurrent: current));
      if (!current()) return false;
      final visible = filteredGames();
      final focus = FocusManager.instance.primaryFocus;
      final focusedIndex = visible.indexWhere((game) => gameFocus[game.id] == focus);
      setState(() {
        library = fresh;
        error = null;
        if (_knownHostGame case final running?) {
          _lastKnownGame = fresh.games.where(running.matches).firstOrNull ?? _lastKnownGame;
        }
      });
      if (focusedIndex >= 0 && !fresh.games.any((game) => game.id == visible[focusedIndex].id)) {
        final remaining = filteredGames();
        final ticket = _libraryMoveGeneration;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!current() || _hostExpanded || ticket != _libraryMoveGeneration || detailGameId != null || settingsOpen) return;
          if (remaining.isEmpty) {
            (showingFavourites ? _favouritesFocus : _allGamesFocus).requestFocus();
          } else {
            final index = focusedIndex.clamp(0, remaining.length - 1);
            unawaited(_focusGridGame(remaining[index].id, index));
          }
        });
      }
      return true;
    } catch (_) {
      if (current()) setState(() => error = "Couldn't load games");
      return false;
    }
  }

  Future<void> chooseOrigin(OriginHost host) async {
    if (busy || originAction || !host.saved || _hostOperation != null || runningOriginGame != null) return;
    final epoch = ++_hostEpoch;
    setState(() {
      selectedOrigin = host.uuid;
      _browseOfflineHost = !host.online;
      _hostOperation = _HostOperation.loadingCache;
      _hostOperationFromGrid = true;
      _hostOnline = false;
      status = 'Offline';
      _libraryRefresh = null;
      library = null;
      error = null;
      originError = null;
      detailGameId = null;
      _lastFocusedPc = host.uuid;
    });
    try {
      final cached = await storage.readOriginCache(host.uuid);
      if (!_hostCurrent(epoch, host.uuid)) return;
      setState(() { library = cached; libraryRecent = List.of(recent); });
      await _writeHosts(() async {
        await storage.setLiveHostsEnabled(true);
        await storage.saveSelectedOrigin(host.uuid);
      });
      if (!_hostCurrent(epoch, host.uuid)) return;
      setState(() {
        _hostOperation = null;
        if (!host.online) _hostOperationFromGrid = false;
      });
      if (host.online) {
        await _connectSelected();
      } else if (_selectedPc?.online == true) {
        await _connectSelected(reconnect: true);
      }
    } catch (_) {
      if (_hostCurrent(epoch, host.uuid)) setState(() {
        _hostOperation = null;
        _hostOperationFromGrid = false;
        originError = "Couldn't load saved PC";
      });
    }
  }

  void _cancelHostOperation() {
    if (_hostOperation == null) return;
    final returnToGrid = _hostOperationFromGrid;
    _hostEpoch++;
    setState(() {
      _hostOperation = null;
      _hostOperationFromGrid = false;
      _hostOnline = false;
      originError = null;
      if (returnToGrid) {
        selectedOrigin = null;
        _browseOfflineHost = false;
        library = null;
        _hostExpanded = true;
      }
    });
    if (returnToGrid && !demo) {
      unawaited(_writeHosts(() => storage.saveSelectedOrigin(null)).catchError((Object _) {}));
    }
  }

  Future<void> connectOrigin(OriginHost host) async {
    if (originAction || busy || runningOriginGame != null) return;
    if (demo) {
      setState(() {
        _demoHostSelected = true;
        demoPaired = true;
        if (host.online) {
          status = 'Online';
          _demoSyncedAt = DateTime.now();
        }
      });
      return;
    }
    if (!embeddedStreaming && settings.configured) {
      await storage.setCompanionDisconnected(false);
      if (!mounted) return;
      setState(() { _companionDisconnected = false; _hostExpanded = false; });
      await sync(showError: true);
      return;
    }
    if (host.saved && (!host.online || (host.paired && originError != 'Pairing required'))) {
      await chooseOrigin(host);
      return;
    }
    if (!host.online) return;
    setState(() { originAction = true; originError = null; _pendingPair = host; });
    OriginHost? paired;
    try {
      final pin = await originPin();
      if (!mounted) return;
      paired = await showDialog<OriginHost>(context: context, barrierDismissible: false,
        builder: (_) => PairOriginDialog(host: host, pin: pin));
      if (mounted && paired != null) {
        final pc = paired;
        final order = [..._savedHosts.where((item) => item.uuid != pc.uuid), pc.lastKnown];
        if (_savedHosts.any((item) => item.uuid == pc.uuid)) {
          order
            ..clear()
            ..addAll(_savedHosts.map((item) => item.uuid == pc.uuid ? pc.lastKnown : item));
        }
        _savedHosts = order;
        await _writeHosts(() => storage.saveHosts(order));
      }
      await refreshOrigins();
    } catch (_) {
      if (mounted) setState(() => originError = 'Pairing failed');
    } finally {
      if (mounted) setState(() { originAction = false; _pendingPair = null; });
    }
    if (mounted && paired != null) {
      if (paired.uuid == selectedOrigin) {
        await _connectSelected();
      } else {
        await chooseOrigin(paired);
      }
    }
  }

  Future<void> manualOrigin() async {
    if (originAction || busy) return;
    if (demo && !embeddedStreaming) {
      await showDialog<void>(context: context, builder: (dialog) => AlertDialog(
        title: const Text('Add manually'), content: const Text('PC pairing is available in the Android app. Demo Host is simulated.'),
        actions: [TextButton(autofocus: true, onPressed: () => Navigator.pop(dialog), child: const Text('Done'))],
      ));
      return;
    }
    if (!embeddedStreaming) {
      await editSettings();
      return;
    }
    if (demo) {
      setDemo(false);
      return;
    }
    final address = await showDialog<String>(context: context, builder: (_) => const ManualOriginDialog());
    if (address == null || !mounted) return;
    setState(() { originAction = true; originError = null; });
    OriginHost? pc;
    try {
      pc = await addOrigin(address);
      await refreshOrigins();
    } catch (_) {
      if (mounted) setState(() => originError = 'No PC found at that address');
    } finally {
      if (mounted) setState(() => originAction = false);
    }
    if (mounted && pc != null) await connectOrigin(pc);
  }

  void _orderHosts(List<String> ids) {
    if (demo) return;
    final records = {for (final pc in _savedHosts) pc.uuid: pc};
    final ordered = [for (final id in ids) if (records.remove(id) case final pc?) pc, ...records.values];
    final live = {for (final pc in origins.saved) pc.uuid: pc};
    setState(() {
      _savedHosts = ordered;
      origins = OriginSnapshot(hosts: [
        for (final pc in ordered) live[pc.uuid] ?? pc, ...origins.discovered,
      ], ready: origins.ready, scanning: origins.scanning, error: origins.error);
    });
    unawaited(_writeHosts(() => storage.saveHosts(ordered)).catchError((Object _) {
      if (mounted) setState(() => originError = "Couldn't save PC order");
    }));
  }

  Future<void> removeOrigin(OriginHost host) async {
    if (originAction || busy || host.uuid == selectedOrigin || _closingHostGame) return;
    final confirmed = await _confirmHostAction(
      'Forget ${host.name}?',
      "This will remove the saved PC and its cached library from EchoStream. You'll need to pair again to connect.",
      'Forget PC',
    );
    if (confirmed != true || !mounted || originAction || host.uuid == selectedOrigin) return;
    if (demo) {
      setState(() => demoPaired = false);
      saveDemoSetting('paired', 'false');
      return;
    }
    setState(() { originAction = true; originError = null; });
    try {
      if (!embeddedStreaming) {
        await storage.forgetCompanion(settings);
        if (mounted) setState(() {
          settings = const HostSettings();
          library = null;
          _companionDisconnected = false;
          status = 'Offline';
        });
        return;
      }
      await forgetOrigin(host.uuid);
      final remaining = _savedHosts.where((pc) => pc.uuid != host.uuid).toList();
      if (mounted) setState(() {
        _savedHosts = remaining;
        origins = OriginSnapshot(hosts: origins.hosts.where((pc) => pc.uuid != host.uuid).toList(),
          ready: origins.ready, scanning: origins.scanning, error: origins.error);
      });
      await _writeHosts(() async {
        await storage.clearOriginCache(host.uuid);
        await storage.clearConnectedHost(host.uuid);
        await storage.saveHosts(remaining);
      });
      await refreshOrigins();
    } catch (_) {
      if (mounted) setState(() => originError = "Couldn't forget this PC");
    } finally {
      if (mounted) setState(() => originAction = false);
    }
  }

  Future<bool?> _confirmHostAction(String title, String body, String action) =>
      showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
        title: Text(title), content: Text(body),
        actions: [
          TextButton(autofocus: true, onPressed: () => Navigator.pop(dialog, false), child: const Text('Cancel')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Theme.of(dialog).colorScheme.error),
            onPressed: () => Navigator.pop(dialog, true), child: Text(action)),
        ],
      ));

  Future<void> _disconnectHost() async {
    if (runningOriginGame != null || _closingHostGame || busy || _hostOperation != null || originAction) return;
    if (demo) {
      setState(() => _demoHostSelected = false);
      return;
    }
    if (!embeddedStreaming) {
      await storage.setCompanionDisconnected(true);
      if (mounted) setState(() { _companionDisconnected = true; status = 'Offline'; });
      return;
    }
    final uuid = selectedOrigin;
    if (uuid == null) return;
    setState(() => originAction = true);
    try {
      await _writeHosts(() => storage.saveSelectedOrigin(null));
      if (!mounted || selectedOrigin != uuid) return;
      if (runningOriginGame != null) {
        await _writeHosts(() => storage.saveSelectedOrigin(uuid));
        return;
      }
      _hostEpoch++;
      setState(() {
        _lastFocusedPc = uuid;
        selectedOrigin = null;
        _browseOfflineHost = false;
        _hostOnline = false;
        _libraryRefresh = null;
        library = null;
        error = null;
        originError = null;
        status = 'Offline';
      });
    } catch (_) {
      if (mounted) setState(() => originError = "Couldn't disconnect");
    } finally {
      if (mounted) setState(() => originAction = false);
    }
  }

  GameSwitchPrompt? _gameSwitch;
  final _gameActionSurface = GlobalKey();

  Rect? _gameActionBounds() {
    final box = _gameActionSurface.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  Future<void> play(Game game) async {
    if (_needsDemoHost || busy || _gameSwitch != null || _closingHostGame || _resumingHostGame || closingDemoGame || (!demo && (library == null || (embeddedStreaming ? selectedOrigin == null : !settings.configured || _companionDisconnected)))) return;
    if (!demo && _hostOnline && runningOriginGame?.id == game.id) {
      await resumeOriginGame(game);
      return;
    }
    final active = demoSession;
    if (active?.id == game.id) {
      if (androidLayout) {
        openInlineFullscreen();
      } else {
        openDemoFullscreen(previewArtworkKey);
      }
      return;
    }

    Future<bool> closeForSwitch(Game running, {
      required bool Function() isCurrent,
      required Future<bool> Function() close,
      required String Function() closeError,
    }) async {
      final prompt = GameSwitchPrompt(context, running: running,
          next: game, catalog: catalog, glass: materialsActive,
          buttonBounds: _gameActionBounds);
      setState(() => _gameSwitch = prompt);
      while (await prompt.confirmed && isCurrent()) {
        if (await close()) return mounted && !cancelled;
        if (!isCurrent()) return false;
        prompt.retry(closeError());
        setState(() {});
      }
      return false;
    }

    Future<void> dismissSwitch() async {
      final prompt = _gameSwitch;
      if (prompt == null) return;
      await prompt.dismiss();
      if (mounted) setState(() => _gameSwitch = null);
    }

    var launchStarted = false;
    var nativeLaunchCovered = false;
    try {
      if (active != null) {
        cancelled = false;
        final closed = await closeForSwitch(active,
            isCurrent: () => mounted && demoSession == active && !busy,
            close: () => closeDemoGame(keepHostAwake: true),
            closeError: () => demoCloseError ?? "Couldn't close game");
        if (!closed || !mounted) return;
      }
      if (androidLayout) returnFocus = gameCardFocus(game.id);
      final mode = demo;
      final timeout = mode && demoWakeTimeout && status != 'Online';
      final s = settings;
      var original = library;
      final needsDemoWake = mode && status != 'Online';
      launchStarted = true;
      setState(() {
        busy = true; launching = game; launchStep = 0;
        status = embeddedStreaming && !mode || mode && !needsDemoWake ? 'Connecting stream' : 'Waking Host';
        error = null; demoRetry = null; launchError = null; launchErrorGameId = null;
        cancelled = false;
      });
      if (mode) {
        await dismissSwitch();
        for (int i = 0; i < 3; i++) {
          if (!mounted || cancelled) return;
          setState(() => launchStep = i);
          await Future<void>.delayed(const Duration(milliseconds: 750));
          if (timeout && i == 0 && mounted && !cancelled) {
            setState(() {
              demoWakeTimeout = false;
              status = 'Sleeping';
              showLaunchError(game, 'Demo Host did not wake.');
            });
            return;
          }
        }
        if (!mounted || cancelled) return;
        StreamFormat? format;
        if (androidLayout) {
          try {
            format = await (detailQuality ?? effectiveStreamFormat(game));
          } on PlatformException {
            format = demoStreamFormat(game);
          }
        }
        if (!mounted || cancelled) return;
        demoMotion.value = 0;
        if (androidLayout) {
          await openInitialDemoFullscreen(game, format);
        } else {
          setState(() {
            demoSession = game;
            demoSessionFormat = format;
          });
          openDemoFullscreen(null);
        }
        if (mounted && !cancelled && demoSession?.id == game.id) {
          setState(() {
            status = 'Online';
            recordPlay(game);
          });
        }
        return;
      }
      if (embeddedStreaming) {
        if (original == null || original.hostUuid != selectedOrigin) throw StateError('Select a saved PC');
        final wasOnline = _hostOnline;
        if (!wasOnline && !await _connectSelected(wakeAllowed: true)) {
          if (mounted && !cancelled) setState(() => showLaunchError(game, originError ?? "Couldn't load games"));
          return;
        }
        if (!mounted || cancelled) return;
        if (wasOnline && !await _refreshSelectedLibrary()) {
          if (mounted && !cancelled) setState(() => showLaunchError(game, "Couldn't load games"));
          return;
        }
        if (!mounted || cancelled) return;
        original = library;
        final available = original?.games.where((item) => item.id == game.id).firstOrNull;
        if (available == null) {
          setState(() => showLaunchError(game, 'This game is no longer available on this PC.'));
          return;
        }
        if (runningOriginGame case final active?) {
          if (active.id != game.id) {
            final closed = await closeForSwitch(active,
                isCurrent: () => mounted && !cancelled &&
                    selectedOrigin == original?.hostUuid && runningOriginGame?.id == active.id,
                close: _closeRunningGame,
                closeError: () => originError ?? "Couldn't close game");
            if (!closed || !mounted || cancelled) return;
            setState(() { launchStep = 2; status = 'Launching'; });
            await dismissSwitch();
            if (!mounted || cancelled) return;
          }
        }
        setState(() => launchStep = 2);
        if (androidLayout && _inlinePlayer) {
          final quality = await effectiveStreamFormat(game);
          if (!mounted || cancelled) return;
          await _startEmbeddedGame(available, original!.hostUuid, quality);
          return;
        }
        final reduceMotion = MediaQuery.disableAnimationsOf(context);
        final artwork = await catalog.cachedLandscapePath(game);
        if (!mounted || cancelled) return;
        // Resolve the host and decoder parameters before covering the library.
        final quality = await effectiveStreamFormat(game);
        if (!mounted || cancelled) return;
        setState(() => status = 'Launching');
        final handedOffUnderCover = await coverInitialLaunch(game, coverWithoutMotion: true);
        if (!mounted || cancelled) return;
        if (handedOffUnderCover) {
          nativeLaunchCovered = true;
          await setPlayerFullscreen(true);
          if (!mounted || cancelled) return;
        }
        final connected = await launchStream(s, original!, available,
          resolution: (quality.width, quality.height),
          useCameraCutout: resolutionSettings.useCameraCutout,
          cameraCutoutProfiles: resolutionSettings.activePosture == null ? null : (
            resolutionSettings.cameraCutoutFor(DisplayPosture.folded),
            resolutionSettings.cameraCutoutFor(DisplayPosture.unfolded),
          ),
          artworkPath: artwork, reduceMotion: reduceMotion,
          cinematicLaunch: handedOffUnderCover, embeddedClient: true);
        if (mounted) setState(() {
          status = connected ? 'Online' : 'Connection cancelled';
          if (connected) recordPlay(game);
        });
        return;
      }
      bool ready = false;
      final api = HostApi(s);
      try { await api.get('/v1/status'); ready = true; }
      catch (_) { if (!cancelled) await wake(s); }
      final stop = DateTime.now().add(const Duration(seconds: 85));
      while (!ready && !cancelled && DateTime.now().isBefore(stop)) {
        try { await api.get('/v1/status'); ready = true; }
        catch (_) { await Future<void>.delayed(const Duration(seconds: 2)); }
      }
      if (!mounted || cancelled) return;
      if (!ready) throw StateError('Host did not wake. Check Wake-on-LAN.');
      setState(() => launchStep = 1);
      final raw = await api.get('/v1/library');
      final fresh = Library.fromJson(raw);
      final matches = fresh.games.where((g) => g.id == game.id).toList();
      if (matches.isEmpty) throw StateError('This game is no longer available on this Host.');
      if (fresh.hostName != original!.hostName ||
          (original.hostUuid.isNotEmpty && fresh.hostUuid != original.hostUuid)) {
        throw StateError('Host identity changed. Refresh and retry.');
      }
      await storage.writeCache(s, raw);
      if (!mounted || cancelled) return;
      setState(() => launchStep = 2);
      await launchStream(s, fresh, matches.first);
      if (mounted) setState(() { library = fresh; status = 'Online'; recordPlay(game); });
    } on TickerCanceled {
      // Back or disposal interrupted the initial transition.
    } catch (e) {
      if (mounted && !cancelled) setState(() {
        showLaunchError(game, e is PlatformException
            ? e.message ?? 'Could not start the stream.'
            : 'Could not launch: $e');
        status = 'Launch failed';
      });
    } finally {
      await dismissSwitch();
      if (nativeLaunchCovered) await setPlayerFullscreen(false);
      if (mounted && launchStarted) {
        if (initialLaunchPhase != null && demoFullscreen && (cancelled || launchError != null)) {
          demoMotion.stop();
          await setPlayerFullscreen(false);
          if (mounted) setState(resetDemoSession);
        }
        if (!mounted) return;
        setState(() {
          initialLaunchPhase = null;
          initialLaunchBounds = null;
          busy = false;
          launching = null;
          if (cancelled) status = demo ? 'Sleeping' : _hostOnline ? 'Online' : 'Offline';
        });
        if (!demoFullscreen && detailGameId == null) restoreGameFocus();
      }
    }
  }

  void showLaunchError(Game game, String message) {
    if (androidLayout && detailGameId == game.id) {
      launchError = message;
      launchErrorGameId = game.id;
    } else {
      error = message;
      demoRetry = game;
    }
  }

  List<String> get browserRecent => androidLayout ? libraryRecent : recent;

  List<Game> filteredGames() {
    if (_needsDemoHost) return const [];
    final order = browserRecent;
    final query = LibrarySearch(search.text);
    final ranks = <String, int>{};
    final list = <Game>[];
    for (final game in games) {
      if (showingFavourites && !favourites.contains(game.id)) continue;
      final rank = query.isEmpty ? 0 : query.score(catalog.titleFor(game));
      if (rank == null) continue;
      list.add(game);
      ranks[game.id] = rank;
    }
    list.sort((a, b) {
      final byRelevance = ranks[a.id]!.compareTo(ranks[b.id]!);
      if (byRelevance != 0) return byRelevance;
      if (sort == SortMode.recent) {
        final ai = order.indexOf(a.id), bi = order.indexOf(b.id);
        final c = (ai < 0 ? 9999 : ai).compareTo(bi < 0 ? 9999 : bi);
        if (c != 0) return c;
        if (demo) return demoSteamAppIds.indexOf(a.steamAppId ?? 0).compareTo(demoSteamAppIds.indexOf(b.steamAppId ?? 0));
      }
      return catalog.titleFor(a).toLowerCase().compareTo(catalog.titleFor(b).toLowerCase());
    });
    return list;
  }
  Future<StreamFormat> effectiveStreamFormat(Game game) async {
    if (!androidLayout && !embeddedStreaming) return demoStreamFormat(game);
    await resolutionSettings.ready;
    if (demo && !embeddedStreaming) {
      final from = demoStreamFormat(game);
      final choice = _demoResolutionChoice(game);
      _displayedResolutionRatio = choice.ratio;
      final size = resolutionSettings.effectiveChoice(choice, _resolutionPosture);
      final preferences = DemoSettingsInventory(demoSettings, game: game.id);
      final encoding = switch (await preferences.effective('video_format')) {
        'forceav1' => 'AV1', 'forceh265' => 'HEVC', 'neverh265' => 'H.264', _ => 'Auto',
      };
      final hdr = await preferences.effective('checkbox_enable_hdr') == 'true';
      return StreamFormat(size?.$1 ?? from.width, size?.$2 ?? from.height,
        from.fps, from.bitrateMbps, encoding: encoding, hdr: hdr);
    }
    if (!embeddedStreaming) return demoStreamFormat(game);
    final id = gameProfileId(demo ? 'demo' : (selectedOrigin ?? ''), game.id);
    final quality = await streamLaunchQuality(id);
    final oldSize = ((quality['width'] as num).toInt(), (quality['height'] as num).toInt());
    final legacy = quality['resolutionOverridden'] == true || quality['resolutionConfigured'] == true
        ? ResolutionChoice.legacy(oldSize) : null;
    final choice = resolutionSettings.choice(id, _resolutionPosture, legacy: legacy,
      inherit: quality['resolutionOverridden'] != true);
    _displayedResolutionRatio = choice.ratio;
    var size = androidLayout
        ? resolutionSettings.effectiveChoice(choice, _resolutionPosture) ?? oldSize : oldSize;
    if (androidLayout && choice.native) {
      try {
        size = await resolutionSettings.fitDecoder(id, choice.ratio, size);
      } on PlatformException {
        // Native launch validates dimensions again and reports the reason if unsupported.
      }
    }
    final (width, height) = size;
    return StreamFormat(
      width, height,
      quality['fps'] as num, (quality['bitrate'] as num) / 1000,
      encoding: quality['encoding'] as String? ?? 'Auto',
      hdr: quality['hdr'] == true,
    );
  }

  DisplayPosture? get _resolutionPosture =>
      resolutionSettings.separate ? resolutionSettings.activePosture : null;

  ResolutionChoice _demoResolutionChoice(Game game) {
    final manual = demoProfiles[game.id]?[DemoSetting.resolution];
    final inherited = _explicitDemoResolution ? demoDefaults[DemoSetting.resolution] : null;
    final old = manual ?? inherited;
    return resolutionSettings.choice('demo-${game.id}', _resolutionPosture,
      inherit: manual == null, legacy: old == null ? null : _demoResolutionSeed(old));
  }

  ResolutionChoice _demoResolutionSeed(String old) => ResolutionChoice.legacy(
    parseCustomResolution(old) ?? switch (old) {
      '1080p' => (1920, 1080),
      '2160p' => (3840, 2160),
      _ => (2560, 1440),
    },
  );

  Widget _resolutionPage({String? profile, Game? game, ResolutionChoice? legacy,
      bool inherit = true}) => StreamResolutionView(
    settings: resolutionSettings, game: profile, legacy: legacy, inherit: inherit,
    fitDecoder: embeddedStreaming
        ? (ratio, size) => resolutionSettings.fitDecoder(profile, ratio, size) : null,
    artwork: CatalogScope(notifier: catalog, child: GameArtwork(game: game ??
      Game('steam-${demoSteamAppIds.first}', 'Steam game', null, null,
        steamAppId: demoSteamAppIds.first))),
  );

  Widget _touchControllerSettingsPage({bool perGame = false}) => TouchControllerSettingsPanel(
    settings: touchControllerSettings,
    display: resolutionSettings,
    perGame: perGame,
    onEditorFullscreen: (editing) => setPlayerFullscreen(editing || demoFullscreen),
  );

  Future<SettingsRows> _resetResolutionProfile(String profile) async {
    final rows = await resetStreamProfile(profile);
    await resolutionSettings.resetGame(profile);
    return rows;
  }

  void _openDemoControls() {
    if (!demo) return;
    unawaited(showDialog<void>(context: context, builder: (dialog) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        title: const Text('Demo Host controls'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (demoSession == null) ...[
            TextButton(onPressed: () {
              setState(() { demoPaired = true; demoWakeTimeout = true; status = 'Sleeping'; });
              Navigator.pop(dialog);
            }, child: const Text('Simulate a wake timeout')),
            SwitchListTile(
              title: const Text('Sleep when a session ends'),
              value: demoAutoSleep,
              onChanged: (value) {
                setState(() => demoAutoSleep = value);
                update(() {});
                saveDemoSetting('autoSleep', value.toString());
              },
            ),
          ] else ...[
            TextButton(onPressed: () {
              toggleDemoConnection();
              Navigator.pop(dialog);
            }, child: Text(demoDisconnected ? 'Simulate reconnect' : 'Simulate disconnect')),
            TextButton(onPressed: () {
              setState(() => demoCloseFails = true);
              Navigator.pop(dialog);
            }, child: const Text('Simulate close failure')),
          ],
        ]),
        actions: [TextButton(autofocus: true, onPressed: () => Navigator.pop(dialog), child: const Text('Done'))],
      ),
    )));
  }

  Widget _demoSettingsView({Game? game, ValueChanged<bool>? onDemo, bool useToolbar = true}) {
    final inventory = DemoSettingsInventory(demoSettings, game: game?.id);
    return EchoSettingsView(
      useToolbar: useToolbar,
      gameName: game == null ? null : catalog.titleFor(game),
      onScreenControllerSettings: _touchControllerSettingsPage(perGame: game != null),
      demo: demo,
      demoEnabled: supportsLiveHost && !busy,
      onDemo: onDemo ?? setDemo,
      onDemoControls: game == null ? _openDemoControls : null,
      load: inventory.snapshot,
      change: (key, value) async {
        final rows = await inventory.change(key, value);
        await loadDemoSettings(reload: true);
        return rows;
      },
      action: (_) async => inventory.snapshot(),
      reset: game == null ? null : () async {
        final rows = await inventory.reset();
        await resolutionSettings.resetGame('demo-${game.id}');
        await loadDemoSettings(reload: true);
        return rows;
      },
      resolutionPage: (legacy, inherit) => _resolutionPage(
        profile: game == null ? null : 'demo-${game.id}',
        game: game, legacy: legacy, inherit: inherit),
      artworkSettings: game == null ? ArtworkSettings(catalog: catalog) : null,
    );
  }

  StreamFormat demoStreamFormat(Game game) {
    String effective(DemoSetting setting) =>
        demoProfiles[game.id]?[setting] ?? demoDefaults[setting]!;
    final resolution = effective(DemoSetting.resolution);
    final (width, height) = parseCustomResolution(resolution) ?? switch (resolution) {
      '1080p' => (1920, 1080),
      '2160p' => (3840, 2160),
      _ => (2560, 1440),
    };
    return StreamFormat(
      width, height,
      num.parse(effective(DemoSetting.refreshRate).split(' ').first),
      num.parse(effective(DemoSetting.bitrate).split(' ').first),
    );
  }

  FocusNode gameCardFocus(String id) =>
      gameFocus.putIfAbsent(id, () => FocusNode(debugLabel: 'Game $id'));

  void restoreGameFocus({bool scrollIntoView = true, bool fromDetails = false}) {
    final focus = returnFocus;
    if (launching != null || (focus == null && !fromDetails)) return;
    final source = FocusManager.instance.primaryFocus;
    final generation = _libraryMoveGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || launching != null || settingsOpen || page != EchoPage.library ||
          generation != _libraryMoveGeneration || _searchShortcutReturn != null ||
          searchFocus.hasFocus || ControllerTextField.hasNavigationFocus(searchFocus) ||
          (!fromDetails && FocusManager.instance.primaryFocus != source &&
           FocusManager.instance.primaryFocus is! FocusScopeNode)) return;
      final games = filteredGames();
      final available = focus != null && games.any((game) => fromDetails
          ? _visibleLibraryGameFocus(game) == focus
          : gameFocus[game.id] == focus);
      final focusContext = available ? focus.context : null;
      if (focusContext != null && focus!.canRequestFocus) {
        focus.requestFocus();
        if (scrollIntoView) Scrollable.ensureVisible(focusContext, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
      } else if (fromDetails && ControllerNavigation.activeOf(context)) {
        _restoreLibraryFallback(games);
      }
    });
  }

  Rect? artworkBounds(GlobalKey? key, GlobalKey viewportKey, {bool fullyVisible = false, bool global = false}) {
    final art = key?.currentContext?.findRenderObject();
    final root = viewportKey.currentContext?.findRenderObject();
    if (art is! RenderBox || root is! RenderBox || !art.attached || !root.attached ||
        !art.hasSize || !root.hasSize) return null;
    final bounds = art.localToGlobal(Offset.zero, ancestor: root) & art.size;
    final Object? viewport = RenderAbstractViewport.maybeOf(art);
    final visible = viewport is RenderBox && viewport.hasSize
        ? viewport.localToGlobal(Offset.zero, ancestor: root) & viewport.size
        : Offset.zero & root.size;
    final clipped = bounds.intersect(visible).intersect(Offset.zero & root.size);
    if (clipped.isEmpty) return null;
    if (fullyVisible && (clipped.width < bounds.width - 1 || clipped.height < bounds.height - 1)) return null;
    final result = fullyVisible ? bounds : clipped;
    return global ? result.shift(root.localToGlobal(Offset.zero)) : result;
  }

  Rect? libraryCoverBounds(String id) =>
      artworkBounds(libraryCoverKeys[id], androidViewportKey, fullyVisible: true);

  bool _libraryTileUsesLandscapeArtwork(String id) {
    final cover = libraryCoverKeys[id]?.currentWidget;
    return cover is GameCover && cover.asset == GameAsset.landscape;
  }

  Rect? _gamePageArtworkBounds(bool landscape) => artworkBounds(
      landscape ? inlineArtworkKey : headerCoverKey, androidViewportKey, fullyVisible: true);

  void clearDetails({bool keepLibraryPosition = false}) {
    final id = detailGameId;
    if (id == null || gamePageAnimation.status == AnimationStatus.reverse) return;
    _returningToLibrary = true;
    ControllerNavigation.hideIndicator(context, true);
    final duration = androidExpandDuration(context);
    void finish() {
      if (!mounted || detailGameId != id) return;
      returnFocus = gameFocus[id];
      setState(() {
        detailGameId = null;
        _detailGameSnapshot = null;
        _minimizingGame = false;
        detailQuality = null;
        gamePageSource = null;
        gamePageDestination = null;
      });
      restoreGameFocus(scrollIntoView: !keepLibraryPosition, fromDetails: true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _returningToLibrary = false);
      });
    }

    if (duration == Duration.zero || gamePageAnimation.value == 0) {
      finish();
      return;
    }
    final source = detailFromCompactSearch ? null : libraryCoverBounds(id);
    final landscape = !detailFromCompactSearch && _libraryTileUsesLandscapeArtwork(id);
    final destination = _gamePageArtworkBounds(landscape);
    setState(() {
      gamePageSource = source;
      gamePageDestination = destination;
      _detailUsesLandscapeArtwork = landscape;
    });
    ControllerNavigation.hideIndicator(context, true);
    gamePageAnimation.animateBack(0, duration: duration * gamePageAnimation.value).then((_) => finish());
  }

  Future<void> detail(Game game, {bool resume = false, bool fromCompactSearch = false}) async {
    if (_needsDemoHost) return;
    unawaited(catalog.loadGame(game));
    if (androidLayout) {
      if (busy) return;
      if (detailGameId == game.id) {
        if (resume) await resumeOriginGame(game);
        return;
      }
      _cancelLibraryMove();
      FocusManager.instance.primaryFocus?.unfocus();
      returnFocus = gameCardFocus(game.id);
      final duration = resume ? Duration.zero : androidExpandDuration(context);
      gamePageAnimation.value = duration == Duration.zero ? 1 : 0;
      setState(() {
        detailGameId = game.id;
        _detailGameSnapshot = game;
        detailFromCompactSearch = fromCompactSearch;
        _detailUsesLandscapeArtwork = !fromCompactSearch && _libraryTileUsesLandscapeArtwork(game.id);
        detailQuality = null;
        gamePageSource = duration == Duration.zero || fromCompactSearch ? null : libraryCoverBounds(game.id);
        gamePageDestination = null;
      });
      if (resume) {
        await resumeOriginGame(game);
      } else if (duration != Duration.zero) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || detailGameId != game.id) return;
          setState(() {
            gamePageDestination = _gamePageArtworkBounds(_detailUsesLandscapeArtwork);
          });
          gamePageAnimation.animateTo(1, duration: duration).then((_) {
            if (mounted && detailGameId == game.id) setState(() {});
          });
        });
      }
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 620),
      backgroundColor: EchoColors.of(context).panelMaterial,
      builder: (context) => SafeArea(child: ListenableBuilder(
        listenable: catalog,
        builder: (context, _) => gameDetails(
          game,
          onClose: () => Navigator.pop(context),
          closeOnAction: true,
        ),
      )),
    );
  }

  Widget gameDetails(Game game, {
    required VoidCallback onClose,
    bool closeOnAction = false,
  }) {
    final launch = FilledButton.icon(
      onPressed: busy ? null : () {
        if (closeOnAction) onClose();
        unawaited(play(game));
      },
      icon: const Icon(Icons.play_arrow_rounded),
      label: Text(demo ? 'Try launch' : 'Play now'),
    );
    return Align(
      alignment: Alignment.topCenter,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Flexible(child: SingleChildScrollView(
            key: PageStorageKey('game-details-${game.id}'),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(
                color: EchoColors.of(context).edge, borderRadius: BorderRadius.circular(3)))),
              const SizedBox(height: 12),
              ClipRect(
                child: AspectRatio(aspectRatio: 16 / 9, child: GameArtwork(game: game,
                  onDisplayed: (bytes) => displayedArtwork.value = (gameId: game.id, bytes: bytes)))),
              const SizedBox(height: 12),
              Builder(builder: (context) {
                final metrics = GameDetailMetrics(1, MediaQuery.textScalerOf(context),
                  Directionality.of(context), Theme.of(context).textTheme.bodyMedium!,
                  portraitAbove: false, compact: false);
                return AmbientSpill(
                  gameId: game.id, artwork: displayedArtwork, enabled: !demoFullscreen,
                  horizontal: false, trailing: true, playerSize: const Size(16, 9),
                  videoAspect: 16 / 9,
                  child: Column(children: [
                  gameTitleRow(game, metrics),
                  SizedBox(height: metrics.gap),
                  originDetailStatus(metrics, 'Host · $status'),
                  SizedBox(width: double.infinity, child: launch),
                  SizedBox(height: metrics.gap / 2),
                  if (demo || embeddedStreaming)
                    gameSettingsRow(demo ? demoStreamFormat(game) : null, metrics,
                      onTap: () {
                        if (closeOnAction && embeddedStreaming) onClose();
                        editDemoGame(game);
                      }),
                ]));
              }),
            ]),
          )),
          backToLibraryButton(onClose),
        ]),
      ),
    );
  }

  Offset? _focusCenter(FocusNode? node) {
    final context = node?.context;
    if (context?.mounted != true || node?.canRequestFocus != true) return null;
    final render = context!.findRenderObject();
    if (render is! RenderBox || !render.attached || !render.hasSize) return null;
    return render.localToGlobal(render.size.center(Offset.zero));
  }

  FocusNode? _visibleLibraryGameFocus(Game game) {
    final focus = gameFocus[game.id];
    if (_focusCenter(focus) == null || !libraryScroll.hasClients) return null;
    final cover = artworkBounds(libraryCoverKeys[game.id], androidViewportKey, global: true);
    final viewport = libraryScroll.position.context.notificationContext?.findRenderObject();
    if (cover == null || viewport is! RenderBox || !viewport.attached || !viewport.hasSize) return null;
    final bounds = viewport.localToGlobal(Offset.zero) & viewport.size;
    final visible = (_libraryGrid?.insets ?? EdgeInsets.zero).deflateRect(bounds);
    return visible.overlaps(cover) ? focus : null;
  }

  void _restoreLibraryFallback(List<Game> games) {
    for (final game in games) {
      final focus = _visibleLibraryGameFocus(game);
      if (focus == null) continue;
      focus.requestFocus();
      return;
    }
    if (_focusFirstLibraryGame(null)) return;
    final filter = showingFavourites ? _favouritesFocus : _allGamesFocus;
    unawaited(_revealLibraryTarget(() {
      if (_focusCenter(filter) != null) {
        filter.requestFocus();
      } else {
        ControllerTextField.focusForNavigation(searchFocus, reveal: false);
      }
    }, headerTarget: filter));
  }

  bool get _hideLibraryIndicator => _offscreenGridMove || _minimizingGame ||
      _returningToLibrary || initialLaunchPhase != null ||
      (androidLayout && detailGameId != null && gamePageAnimation.value < 1);

  void _cancelLibraryMove() {
    _libraryMoveGeneration++;
    if (_movingGridFocus && libraryScroll.hasClients) {
      final position = libraryScroll.position;
      position.jumpTo(position.pixels);
    }
    _movingGridFocus = false;
    _pendingGridGame = null;
    _offscreenGridMove = false;
    ControllerNavigation.hideIndicator(context, _hideLibraryIndicator);
  }

  void _openControllerSearch() {
    if (androidLayout && libraryScroll.hasClients &&
        !ControllerTextField.hasNavigationFocus(searchFocus)) {
      final focused = FocusManager.instance.primaryFocus;
      _cancelLibraryMove();
      _searchShortcutReturn = (focus: focused, offset: libraryScroll.offset, query: search.text);
    }
    ControllerTextField.focusForNavigation(searchFocus, reveal: !androidLayout);
  }

  bool _returnFromControllerSearch() {
    final previous = _searchShortcutReturn;
    if (previous == null || !ControllerTextField.hasNavigationFocus(searchFocus)) return false;
    _searchShortcutReturn = null;
    _cancelLibraryMove();
    final generation = _libraryMoveGeneration;
    searchFocus.unfocus();
    unawaited(SystemChannels.textInput.invokeMethod<void>('TextInput.hide'));
    _restoringSearch = true;
    search.text = previous.query;
    _restoringSearch = false;
    setState(() => searchReturnOffset = null);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || generation != _libraryMoveGeneration || !libraryScroll.hasClients) return;
      final source = FocusManager.instance.primaryFocus;
      final position = libraryScroll.position;
      final destination = previous.offset.clamp(position.minScrollExtent, position.maxScrollExtent).toDouble();
      await _scrollLibraryTo(position, destination);
      if (!mounted || generation != _libraryMoveGeneration || detailGameId != null ||
          page != EchoPage.library || settingsOpen ||
          (FocusManager.instance.primaryFocus != source &&
           FocusManager.instance.primaryFocus is! FocusScopeNode)) return;
      final old = previous.focus;
      final games = filteredGames();
      final isOldGame = gameFocus.containsValue(old);
      if (old is! FocusScopeNode && _focusCenter(old) != null &&
          (!isOldGame || games.any((game) => _visibleLibraryGameFocus(game) == old))) {
        old!.requestFocus();
        return;
      }
      _restoreLibraryFallback(games);
    });
    return true;
  }

  Future<void> _scrollLibraryTo(ScrollPosition position, double destination) async {
    if ((destination - position.pixels).abs() <= .5) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      position.jumpTo(destination);
    } else {
      await position.animateTo(destination, duration: ControllerNavigation.focusMoveDuration,
        curve: Curves.easeOutCubic);
    }
    if (mounted) await WidgetsBinding.instance.endOfFrame;
  }

  bool _movingGridFocus = false;
  String? _pendingGridGame;
  ({int columns, double stride, double gridStart, double cardHeight, double artworkHeight,
    double columnStride, double padding, EdgeInsets insets})? _libraryGrid;

  bool _moveGridFocus(TraversalDirection direction, List<Game> games, int index,
      {bool compactControls = false}) {
    final grid = _libraryGrid;
    if (grid == null) return false;
    final pending = _pendingGridGame;
    if (pending != null) {
      final next = games.indexWhere((game) => game.id == pending);
      if (next >= 0) index = next;
    }
    final columns = grid.columns;
    final column = index % columns;
    final row = index ~/ columns;
    final target = switch (direction) {
      TraversalDirection.up => row == 0 ? null : index - columns,
      TraversalDirection.down => (row + 1) * columns >= games.length
          ? index : (index + columns).clamp(0, games.length - 1),
      TraversalDirection.left => column == 0 ? index : index - 1,
      TraversalDirection.right => column == columns - 1 || index + 1 == games.length
          ? index : index + 1,
    };
    if (target == null) {
      if (!androidLayout) return false;
      final x = _focusCenter(gameFocus[games[index].id])?.dx ?? _gridColumnCenter(column);
      if (_movingGridFocus) _cancelLibraryMove();
      if (compactControls) {
        _focusCompactLibraryBar(x);
      } else {
        final header = _nearestLibraryControl([_allGamesFocus, _favouritesFocus, _sortFocus], x)
            ?? _allGamesFocus;
        unawaited(_revealLibraryTarget(header.requestFocus, headerTarget: header));
      }
    } else if (target != index) {
      unawaited(_focusGridGame(games[target].id, target));
    }
    return true;
  }

  double? _gridColumnCenter(int column) {
    final grid = _libraryGrid;
    final viewport = libraryScroll.hasClients
        ? libraryScroll.position.context.notificationContext?.findRenderObject() : null;
    if (grid == null || viewport is! RenderBox || !viewport.attached || !viewport.hasSize) return null;
    return viewport.localToGlobal(Offset(
      grid.padding + column * grid.columnStride + (grid.columnStride - 14) / 2, 0,
    )).dx;
  }

  Future<void> _focusGridGame(String target, int index) async {
    final grid = _libraryGrid;
    if (grid == null || !libraryScroll.hasClients) return;
    final position = libraryScroll.position;
    if (!position.hasContentDimensions) return;
    final gridRow = index ~/ grid.columns;
    final rowTop = grid.gridStart + gridRow * grid.stride;
    var lowerBound = position.viewportDimension - grid.insets.bottom;
    final host = _hostPanelKey.currentContext?.findRenderObject();
    final viewport = position.context.notificationContext?.findRenderObject();
    if (host is RenderBox && host.attached && host.hasSize &&
        viewport is RenderBox && viewport.attached && viewport.hasSize) {
      final hostTop = viewport.globalToLocal(host.localToGlobal(Offset.zero)).dy;
      if (hostTop > grid.insets.top && hostTop <= position.viewportDimension) {
        lowerBound = hostTop;
      }
    }
    final visibleCenter = (grid.insets.top + lowerBound) / 2;
    final centeredOffset = rowTop + grid.artworkHeight / 2 - visibleCenter;
    final titleClearanceOffset = rowTop + grid.cardHeight - lowerBound;
    final offset = math.max(centeredOffset, titleClearanceOffset);
    final destination = offset.clamp(position.minScrollExtent, position.maxScrollExtent).toDouble();
    final generation = ++_libraryMoveGeneration;
    final source = FocusManager.instance.primaryFocus;
    final focus = gameCardFocus(target);
    _pendingGridGame = target;
    _movingGridFocus = true;

    bool isCurrent() => mounted && generation == _libraryMoveGeneration &&
        ControllerNavigation.activeOf(context) && !_hostExpanded &&
        detailGameId == null && !settingsOpen;
    bool focusWhenVisible() {
      if (!isCurrent() || focus.context?.mounted != true || !focus.canRequestFocus) return false;
      final primary = FocusManager.instance.primaryFocus;
      if (primary != source && primary != focus && primary is! FocusScopeNode) return false;
      if (rowTop >= position.pixels + lowerBound ||
          rowTop + grid.cardHeight <= position.pixels + grid.insets.top) return false;
      focus.requestFocus();
      _offscreenGridMove = false;
      ControllerNavigation.hideIndicator(context, _hideLibraryIndicator);
      return true;
    }

    var focused = focusWhenVisible();
    if (!focused) {
      _offscreenGridMove = true;
      ControllerNavigation.hideIndicator(context, true);
    }
    var revealQueued = false;
    void reveal() {
      if (focused || revealQueued) return;
      revealQueued = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        revealQueued = false;
        focused = focused || focusWhenVisible();
      });
    }
    position.addListener(reveal);
    try {
      await _scrollLibraryTo(position, destination);
      if (!focused) focusWhenVisible();
    } finally {
      position.removeListener(reveal);
      if (mounted && generation == _libraryMoveGeneration) {
        _pendingGridGame = null;
        _movingGridFocus = false;
        _offscreenGridMove = false;
        ControllerNavigation.hideIndicator(context, _hideLibraryIndicator);
      }
    }
  }

  void _scrollLibraryToTop() {
    if (!libraryScroll.hasClients) return;
    final position = libraryScroll.position;
    if (position.hasContentDimensions && position.pixels != position.minScrollExtent) {
      position.jumpTo(position.minScrollExtent);
    }
  }

  void _selectLibraryFilter(bool saved, {bool moveFocus = false}) {
    _cancelLibraryMove();
    final ticket = _libraryMoveGeneration;
    _compactLibraryActionPreviewTimer?.cancel();
    setState(() {
      favouritesOnly = saved;
      _compactLibraryActionPreview = null;
    });
    _scrollLibraryToTop();
    if (!moveFocus) return;
    final target = saved ? _favouritesFocus : _allGamesFocus;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ticket != _libraryMoveGeneration || _hostExpanded ||
          detailGameId != null || settingsOpen) return;
      if (target.context?.mounted == true && target.canRequestFocus) target.requestFocus();
    });
  }

  void _restoreHostLibraryFocus() {
    final focus = _focusBeforeHost;
    _focusBeforeHost = null;
    final ticket = _libraryMoveGeneration;
    bool canRestore() => mounted && ticket == _libraryMoveGeneration &&
        !_hostExpanded && detailGameId == null && !settingsOpen &&
        ControllerNavigation.activeOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!canRestore()) return;
      final games = filteredGames();
      final center = _focusCenter(focus);
      final isGame = gameFocus.containsValue(focus);
      if (center != null && (!androidLayout || !isGame ||
          games.any((game) => _visibleLibraryGameFocus(game) == focus))) {
        final render = focus!.context!.findRenderObject();
        final Object? viewport = RenderAbstractViewport.maybeOf(render);
        if (viewport is! RenderBox ||
            (Offset.zero & viewport.size).contains(viewport.globalToLocal(center))) {
          focus.requestFocus();
          return;
        }
      }
      if (androidLayout) _restoreLibraryFallback(games);
    });
  }

  void _controllerCommand(ControllerCommand command) {
    if (!loaded || settingsOpen || launching != null || demoFullscreen ||
        _hostResumeOrigin != null || (androidLayout && detailGameId != null)) return;
    if (_hostExpanded) {
      if (command == ControllerCommand.hostPanel) _hostPanel.currentState?.shortcut();
      if (command == ControllerCommand.search) _hostPanel.currentState?.forgetShortcut();
      return;
    }
    if (command != ControllerCommand.search && _movingGridFocus) _cancelLibraryMove();
    final inLibrary = detailGameId == null && (page == EchoPage.library || page == EchoPage.favorites);
    switch (command) {
      case ControllerCommand.search:
        if (inLibrary) _openControllerSearch();
      case ControllerCommand.settings:
        if (androidLayout) {
          final game = games.where((item) => item.id == detailGameId).firstOrNull;
          unawaited(openAndroidSettings(game: game));
        } else {
          navigate(EchoPage.settings);
        }
      case ControllerCommand.previousSection:
      case ControllerCommand.nextSection:
        if (!inLibrary) return;
        final saved = command == ControllerCommand.nextSection;
        if (androidLayout) {
          _selectLibraryFilter(saved, moveFocus: true);
        } else {
          navigate(saved ? EchoPage.favorites : EchoPage.library);
        }
      case ControllerCommand.hostPanel:
        if (inLibrary) _toggleHost();
    }
  }

  Future<void> _refreshFromLibraryControl() async {
    final refresh = _libraryRefreshView.currentState;
    if (_scrollingToRefresh || refresh == null || !refresh.canStart ||
        !libraryScroll.hasClients || searchFocus.hasFocus) return;
    final position = libraryScroll.position;
    if (!position.hasContentDimensions) return;
    final generation = _libraryMoveGeneration;
    final hostEpoch = _hostEpoch;
    bool isCurrent() => mounted &&
        generation == _libraryMoveGeneration && hostEpoch == _hostEpoch &&
        refresh == _libraryRefreshView.currentState &&
        libraryScroll.hasClients && position == libraryScroll.position &&
        (position.pixels - position.minScrollExtent).abs() <= .5 &&
        !_hostExpanded && detailGameId == null && !settingsOpen &&
        !demoFullscreen && launching == null && _hostResumeOrigin == null &&
        !searchFocus.hasFocus && canRefreshLibrary;

    _scrollingToRefresh = true;
    try {
      final moved = position.pixels > position.minScrollExtent + .5;
      await _scrollLibraryTo(position, position.minScrollExtent);
      if (!isCurrent() || !refresh.canStart) return;
      final focus = FocusManager.instance.primaryFocus;
      if (moved && (focus is FocusScopeNode || gameFocus.containsValue(focus))) {
        final filter = favouritesOnly ? _favouritesFocus : _allGamesFocus;
        if (_focusCenter(filter) != null) filter.requestFocus();
      }
      await refresh.refreshFromButton(isCurrent);
    } finally {
      _scrollingToRefresh = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    ControllerNavigation.suspend(context,
        (demoFullscreen && !androidLayout) || _hostResumeOrigin != null || _nativeResumeFullscreen);
    ControllerNavigation.lockNavigation(context, androidLayout && launching != null &&
        _gameSwitch?.awaitingConfirmation != true);
    ControllerNavigation.fullscreenPlayer(context,
        active: androidLayout && demoFullscreen,
        controlsOpen: androidLayout && demoFullscreen && (_demoControlsOpen || _playerFocusBlocked),
        toggle: _toggleDemoControls);
    ControllerNavigation.hideIndicator(context, _hideLibraryIndicator);
    return Actions(
      actions: {
        ControllerCommandIntent: CallbackAction<ControllerCommandIntent>(
          onInvoke: (intent) { _controllerCommand(intent.command); return null; },
        ),
      },
      child: CatalogScope(
        notifier: catalog,
        child: androidLayout ? buildAndroid(context) : buildDesktop(context),
      ),
    );
  }

  Widget buildDesktop(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final desktop = constraints.maxWidth >= 900;
      return PopScope(
        canPop: launching == null && !demoFullscreen && !_hostExpanded,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (demoFullscreen) {
            endDemoSession();
          } else if (launching != null) {
            closeLaunch();
          } else if (_hostExpanded) {
            _hostPanel.currentState?.back();
          }
        },
        child: Scaffold(
        body: SafeArea(child: Stack(key: desktopViewportKey, children: [
          Offstage(offstage: demoFullscreen, child: ExcludeFocus(
            excluding: launching != null || demoFullscreen || _hostExpanded,
            child: IgnorePointer(ignoring: _hostExpanded, child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (desktop) Sidebar(selected: page, demo: demo, status: status, onNavigate: navigate),
            Expanded(child: Column(children: [
              buildTop(desktop),
              if (error != null) Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Row(children: [
                  const Icon(Icons.info_outline, color: Colors.orangeAccent, size: 18),
                  const SizedBox(width: 8), Expanded(child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
                  if (demo && demoRetry != null)
                    TextButton(onPressed: () => play(demoRetry!), child: const Text('Retry')),
                  IconButton(tooltip: 'Dismiss', onPressed: () => setState(() { error = null; demoRetry = null; }), icon: const Icon(Icons.close, size: 18)),
                ])),
              Expanded(child: !loaded ? const Center(child: CircularProgressIndicator()) : switch (page) {
                EchoPage.library || EchoPage.favorites => libraryBody(desktop,
                  floatingOriginPadding: originCardHeight + originCardBottom, fullWidthHost: !desktop),
                EchoPage.settings => settingsBody(),
              }),
            ])),
          ])))),
          if (loaded && page != EchoPage.settings && launching == null && !demoFullscreen)
            Positioned.fill(child: LayoutBuilder(builder: (context, pane) =>
              originOverlay(_hostExpanded, Offset.zero & pane.biggest, compact: desktop))),
          if (launching != null) Positioned.fill(child: Actions(
            actions: <Type, Action<Intent>>{
              DismissIntent: CallbackAction<DismissIntent>(onInvoke: (_) { closeLaunch(); return null; }),
            },
            child: FocusScope(autofocus: true, child: launchOverlay(launching!)),
          )),
          if (demoFullscreen) Positioned.fill(child: demoTransition()),
        ])),
        bottomNavigationBar: desktop || launching != null || demoFullscreen ? null : NavigationBar(
          selectedIndex: page.index, onDestinationSelected: (index) => navigate(EchoPage.values[index]),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.grid_view_outlined), selectedIcon: Icon(Icons.grid_view_rounded), label: 'Library'),
            NavigationDestination(icon: Icon(Icons.favorite_border), selectedIcon: Icon(Icons.favorite), label: 'Favourites'),
            NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings), label: 'Settings'),
          ],
        ),
      ));
    });
  }

  bool get _showLibraryHints => ControllerNavigation.activeOf(context) && !_hostExpanded;

  Widget _filterHint(String label, String glyph, bool highlighted) =>
    Row(mainAxisSize: MainAxisSize.min, children: [
      Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
      ControllerHintReveal(glyph,
        visible: _showLibraryHints && !highlighted,
        padding: const EdgeInsetsDirectional.only(start: 5),
      ),
    ]);

  Widget _libraryChipLabel(Widget label, {required bool stretch, required bool iconOnly}) =>
    stretch ? Align(
      alignment: iconOnly ? Alignment.center : AlignmentDirectional.centerStart,
      heightFactor: 1,
      child: label,
    ) : label;

  Widget _collapsedLibraryFilterLabel(IconData icon, String shortcut, bool highlighted) =>
    Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 18),
      if (_showLibraryHints && !highlighted) Flexible(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: ControllerHintReveal(shortcut,
            visible: true,
            expand: false,
            padding: const EdgeInsetsDirectional.only(start: 4),
          ),
        ),
      ),
    ]);

  Widget _libraryAllGamesChip({bool iconOnly = false, bool stretch = false, Key? key}) =>
    ControllerHintTarget(
      focusNode: _allGamesFocus,
      builder: (context, highlighted) => ChoiceChip(
        key: key,
        tooltip: 'All Games',
        label: _libraryChipLabel(iconOnly
            ? _collapsedLibraryFilterLabel(Icons.grid_view_rounded, 'LB', highlighted || !favouritesOnly)
            : _filterHint('All Games', 'LB', highlighted || !favouritesOnly),
            stretch: stretch, iconOnly: iconOnly),
        padding: iconOnly ? const EdgeInsets.symmetric(horizontal: 3, vertical: 8) : null,
        labelPadding: iconOnly ? EdgeInsets.zero : null,
        avatar: stretch && !iconOnly ? const Icon(Icons.grid_view_rounded, size: 18) : null,
        selected: !favouritesOnly,
        focusNode: _allGamesFocus,
        showCheckmark: false,
        onSelected: (_) => _selectLibraryFilter(false),
      ),
    );

  Widget _libraryFavouritesChip({bool iconOnly = false, bool stretch = false, Key? key}) =>
    ControllerHintTarget(
      focusNode: _favouritesFocus,
      builder: (context, highlighted) => FilterChip(
        key: key,
        tooltip: 'Favourites',
        label: _libraryChipLabel(iconOnly
            ? _collapsedLibraryFilterLabel(Icons.favorite_border, 'RB', highlighted || favouritesOnly)
            : _filterHint('Favourites', 'RB', highlighted || favouritesOnly),
            stretch: stretch, iconOnly: iconOnly),
        padding: iconOnly ? const EdgeInsets.symmetric(horizontal: 3, vertical: 8) : null,
        labelPadding: iconOnly ? EdgeInsets.zero : null,
        focusNode: _favouritesFocus,
        avatar: iconOnly ? null : const Icon(Icons.favorite_border, size: 18),
        showCheckmark: false,
        selected: favouritesOnly,
        onSelected: _selectLibraryFilter,
      ),
    );

  Widget buildAndroid(BuildContext context) {
    final media = MediaQuery.of(context);
    final display = resolutionSettings.activeGeometry;
    final extendDemo = demoFullscreen && display?.hasCutout == true &&
        (resolutionSettings.useCameraCutout || display!.edgeToEdgeCutoutFit);
    return Scaffold(body: Stack(key: launchViewportKey, fit: StackFit.expand, children: [
      ExcludeFocus(excluding: _hostResumeOrigin != null,
        child: SafeArea(
          left: !extendDemo, top: !extendDemo, right: !extendDemo, bottom: !extendDemo,
          child: LayoutBuilder(builder: (context, limits) {
      final window = AndroidWindow(limits.biggest, media);
      final originExpanded = _hostExpanded;
      final selected = games.where((game) => game.id == detailGameId).firstOrNull ??
          (_detailGameSnapshot?.id == detailGameId ? _detailGameSnapshot : null);
      final hostModal = originExpanded &&
          (_hostOperation == null || ControllerNavigation.activeOf(context));
      final covered = launching != null || hostModal || selected != null || _hostResumeOrigin != null;
      final region = window.trailing;
      final fullWidthHost = window.viewport.width < 600;
      final showLaunchOverlay = launching != null && selected == null;
      final keyboardOpen = media.viewInsets.bottom > 0;
      final searchInProgress = searchFocus.hasFocus || searchReturnOffset != null || searchActive;
      final compactHeight = 360 + (media.textScaler.scale(16) - 16).clamp(0, 40) * 2;
      final compactSearch = loaded && !covered && !settingsOpen &&
          searchFocus.hasFocus && keyboardOpen && window.primary.height < compactHeight;

      final searchResults = compactSearch ? filteredGames() : null;
      Future<StreamFormat>? quality;
      if (selected != null) {
        final id = gameProfileId(demo ? 'demo' : (selectedOrigin ?? ''), selected.id);
        if (id != qualityGameId) {
          qualityGameId = id;
          detailQuality = null;
        }
        quality = detailQuality ??= effectiveStreamFormat(selected);
      }
      void back() {
        if (_hostResumeOrigin != null) return;
        if (initialLaunchPhase != null) {
          closeLaunch();
        } else if (demoFullscreen) {
          if (_demoControlsOpen) {
            _toggleDemoControls();
          } else {
            minimizeDemoSession();
          }
        } else if (_nativeResumeFullscreen) {
          _finishNativeResumeReturn();
        } else if (launching != null) {
          closeLaunch();
        } else if (originExpanded) {
          _hostPanel.currentState?.back();
        } else if (selected != null) {
          clearDetails();
        } else if (searchInProgress) {
          backFromSearch(keyboardOpen);
        }
      }

      return PopScope(
        canPop: _hostResumeOrigin == null && !demoFullscreen && launching == null && !originExpanded && selected == null && !searchInProgress,
        onPopInvokedWithResult: (didPop, _) { if (!didPop) back(); },
        child: Actions(
          actions: <Type, Action<Intent>>{
            DismissIntent: CallbackAction<DismissIntent>(onInvoke: (_) { back(); return null; }),
          },
          child: Stack(key: androidViewportKey, clipBehavior: Clip.none, children: [
          if (_hostResumeOrigin != null) Positioned.fill(child: AnimatedBuilder(
            animation: _resumeAnimation,
            builder: (context, _) => ColoredBox(color: Color.lerp(
              EchoColors.of(context).ink, Colors.black,
              hostResumeLibraryFade.transform(_resumeAnimation.value),
            )!),
          )),
          Positioned.fromRect(
            key: const ValueKey('library-pane'),
            rect: window.primary,
            child: FadeTransition(
              opacity: _hostResumeOrigin == null ? kAlwaysCompleteAnimation
                  : _resumeLibraryOpacity,
              child: Offstage(offstage: demoFullscreen, child: IgnorePointer(ignoring: covered, child: ExcludeSemantics(excluding: covered, child: ExcludeFocus(
              excluding: covered,
              child: loaded
                  ? Stack(fit: StackFit.expand, children: [
                    Offstage(offstage: compactSearch, child: FocusTraversalGroup(
                      descendantsAreTraversable: !compactSearch,
                      child: LibraryRefresh(
                       key: _libraryRefreshView,
                      onRefresh: canRefreshLibrary && !covered && !compactSearch ? refreshLibrary : null,
                      builder: (context, physics) => libraryBody(false, wide: window.roomy, showSearchField: !compactSearch,
                        compactControls: window.compactPortrait,
                        physics: physics,
                        results: searchResults,
                        floatingOriginPadding: region == window.primary ? originCardHeight + originCardBottom : 0,
                        fullWidthHost: fullWidthHost,
                        landscapeArtwork: !fullWidthHost),
                    ))),
                    if (searchResults != null) compactLibrarySearch(searchResults),
                  ])
                  : const Center(child: CircularProgressIndicator()),
            ))))),
          ),
          if (selected != null)
            Positioned.fill(key: const ValueKey('android-game-detail'), child: AnimatedBuilder(
              animation: gamePageAnimation,
              child: Stack(children: [
                Positioned.fill(child: ColoredBox(color: EchoColors.of(context).ink)),
                Positioned.fromRect(
                  rect: window.viewport,
                  child: androidGamePage(selected, quality!, window.primary),
                ),
              ]),
              builder: (context, child) {
                final progress = androidExpandCurve.transform(gamePageAnimation.value);
                final source = gamePageSource;
                final destination = gamePageDestination;
                final coverTravels = source != null && destination != null && progress < 1;
                return Stack(fit: StackFit.expand, children: [
                  ClipRect(
                    clipper: coverTravels
                        ? _GamePageReveal(Rect.lerp(source, window.viewport, progress)!)
                        : null,
                    child: Opacity(opacity: progress, child: child),
                  ),
                  if (coverTravels) Positioned.fromRect(
                    rect: _travellingCoverBounds(source, destination, progress),
                    child: IgnorePointer(child: Opacity(
                      opacity: 1 - const Interval(.8, 1).transform(progress),
                      child: GameCover(
                        key: const ValueKey('travelling-game-cover'),
                        game: selected,
                        asset: _detailUsesLandscapeArtwork ? GameAsset.landscape : GameAsset.portrait,
                      ),
                    )),
                  ),
                ]);
              },
            )),
          if (_hostResumeOrigin case final source?) ...[
            if (originExpanded) Positioned.fill(child: AnimatedBuilder(
              animation: _resumeAnimation,
              builder: (context, _) => ColoredBox(color: Colors.black.withValues(
                alpha: .38 * (1 - hostResumeContentFade.transform(_resumeAnimation.value)),
              )),
            )),
            Positioned(
              left: extendDemo ? 0 : -media.padding.left,
              right: extendDemo ? 0 : -media.padding.right,
              top: extendDemo ? 0 : -media.padding.top,
              bottom: extendDemo ? 0 : -media.padding.bottom,
              child: AbsorbPointer(child: HostResumeSurface(
                clock: _resumeAnimation,
                source: source,
                focus: _hostResumeFocus,
                returnBounds: () => artworkBounds(_hostPanelKey, launchViewportKey),
                waiting: !demoFullscreen,
              )),
            ),
          ],
          if (loaded)
            Positioned.fill(
              key: const ValueKey('origin-pane'),
              child: Offstage(
                offstage: demoFullscreen || launching != null || selected != null || compactSearch,
                child: ExcludeFocus(
                  excluding: demoFullscreen || launching != null || selected != null || compactSearch,
                  child: IgnorePointer(
                    ignoring: _hostResumeOrigin != null,
                    child: originOverlay(originExpanded, region,
                      compact: !fullWidthHost),
                  ),
                ),
              ),
            ),
          if (showLaunchOverlay) Positioned.fromRect(
            rect: region,
            child: Actions(
              actions: <Type, Action<Intent>>{
                DismissIntent: CallbackAction<DismissIntent>(onInvoke: (_) { closeLaunch(); return null; }),
              },
              child: FocusScope(autofocus: true, child: launchOverlay(launching!)),
            ),
          ),
        ])),
      );
      }))),
      if (initialLaunchPhase case final phase?) initialLaunchCover(phase),
    ]));
  }

  Widget androidLibrarySearch({required bool compactControls}) => ColoredBox(
    color: EchoColors.of(context).ink,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      child: Row(children: [
        Expanded(child: compactControls
            ? _compactSearchEntry(searchField(), isSearch: true)
            : _libraryGridEntry(searchField(), routes: {
          TraversalDirection.down: _allGamesFocus,
          TraversalDirection.right: _librarySettingsFocus,
        })),
        const SizedBox(width: 8),
        if (compactControls)
          _compactSearchEntry(androidSettingsButton(), isSearch: false)
        else _libraryGridEntry(androidSettingsButton(), routes: {
          TraversalDirection.left: searchFocus,
          TraversalDirection.down: _sortFocus,
        }),
      ]),
    ),
  );

  Widget androidSettingsButton() => ControllerHintTarget(
    focusNode: _librarySettingsFocus,
    builder: (context, highlighted) => SizedBox.square(
      key: settingsButtonKey,
      dimension: 48,
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(child: IconButton(
          tooltip: 'Settings',
          focusNode: _librarySettingsFocus,
          onPressed: loaded ? openAndroidSettings : null,
          style: IconButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(androidBubbleRadius)),
          ),
          icon: const Icon(Icons.settings_outlined),
        )),
        Positioned(right: -4, bottom: -3, child: IgnorePointer(
          child: ControllerHintReveal('Menu',
            visible: _showLibraryHints && !highlighted,
            expand: false,
          ),
        )),
      ]),
    ),
  );

  bool get _libraryRefreshAvailable =>
      demo || (embeddedStreaming ? selectedOrigin != null : settings.configured);

  bool get canRefreshLibrary => !busy && _libraryRefreshAvailable;

  Future<LibraryRefreshResult?> refreshLibrary() async {
    if (!canRefreshLibrary) return null;
    if (demo) {
      await Future.wait([
        catalog.warm(games, refresh: true),
        Future<void>.delayed(const Duration(milliseconds: 450)),
      ]);
      if (!mounted || !demo) return null;
      if (status == 'Online') setState(() => _demoSyncedAt = DateTime.now());
      return (removed: 0, added: 0);
    }
    final epoch = _hostEpoch;
    final before = games.map((game) => game.id).toSet();
    if (!await sync(showError: true, rescan: true) || !mounted || demo || epoch != _hostEpoch) return null;
    final after = games.map((game) => game.id).toSet();
    return (removed: before.difference(after).length, added: after.difference(before).length);
  }

  Widget buildTop(bool desktop) => Padding(
    padding: EdgeInsets.fromLTRB(desktop ? 32 : 20, 16, desktop ? 32 : 16, 16),
    child: Row(children: [
      if (page == EchoPage.settings)
        Text('Settings',
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.7)),
      const Spacer(),
      if (demo) const _Tag('DEMO', icon: Icons.science_outlined),
      const SizedBox(width: 9),
      if (desktop && (page == EchoPage.library || page == EchoPage.favorites))
        SizedBox(width: 236, child: searchField()),
      if (desktop && (page == EchoPage.library || page == EchoPage.favorites)) const SizedBox(width: 12),
      if (page == EchoPage.settings)
        IconButton(tooltip: 'Refresh library', onPressed: busy || demo ? null : () => sync(showError: true), icon: const Icon(Icons.sync_rounded)),
    ]),
  );
  Future<void> openAndroidSettings({Game? game}) async {
    if (settingsOpen || _hostExpanded) return;
    final profile = game == null ? null : gameProfileId(demo ? 'demo' : (selectedOrigin ?? ''), game.id);
    final focus = FocusManager.instance.primaryFocus;
    final triggerKey = game == null ? settingsButtonKey : gameSettingsCardKey;
    Rect? measureTrigger() =>
        artworkBounds(triggerKey, androidViewportKey, global: true);
    var lastAnchor = measureTrigger();
    final duration = androidExpandDuration(context);
    setState(() => settingsOpen = true);
    await Navigator.of(context).push(PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: duration,
      reverseTransitionDuration: duration,
      pageBuilder: (routeContext, animation, _) => AndroidSettingsPanel(
        animation: animation,
        anchor: () {
          lastAnchor = measureTrigger() ?? lastAnchor;
          return lastAnchor;
        },
        child: StatefulBuilder(builder: (context, update) {
          if (game != null && profile != null) {
            if (!embeddedStreaming) return _demoSettingsView(game: game);
            return EchoSettingsView(
              useToolbar: true, gameName: catalog.titleFor(game), demo: demo, demoEnabled: false,
              onScreenControllerSettings: _touchControllerSettingsPage(perGame: true),
              onDemo: (_) {},
              load: () => streamSettingsSnapshot(profile: profile),
              change: (key, value) => changeStreamSetting(key, value, profile: profile),
              action: (_) async => [],
              reset: () => _resetResolutionProfile(profile),
              resolutionPage: (legacy, inherit) => _resolutionPage(
                profile: profile, game: game, legacy: legacy, inherit: inherit),
            );
          }
          return settingsBody(useToolbar: true, onDemo: (value) {
            setDemo(value);
            if (_hostExpanded) {
              Navigator.of(routeContext).pop();
            } else {
              update(() {});
            }
          });
        }),
      ),
    ));
    if (!mounted) return;
    setState(() {
      settingsOpen = false;
      detailQuality = null;
    });
    if (focus?.context != null && focus!.canRequestFocus) focus.requestFocus();
  }

  static const originCardBottom = 10.0;
  double get originCardHeight => 72.0 + 44.0 * (MediaQuery.textScalerOf(context).scale(1) - 1).clamp(0, 2);

  Widget originOverlay(bool expanded, Rect pane, {required bool compact}) {
    final running = runningOriginGame;
    final simulatedPc = OriginHost(uuid: 'demo', name: 'Demo Host', address: '',
      state: status == 'Online' ? 'online' : 'offline', saved: demoPaired, paired: demoPaired, canWake: true);
    final companionName = library?.hostName ?? Uri.tryParse(settings.url)?.host ?? 'PC';
    final directory = demo ? OriginSnapshot(hosts: [
      if (demoPaired) simulatedPc else const OriginHost(uuid: 'demo', name: 'Demo Host',
        address: '', state: 'online', saved: false, paired: false, canWake: false),
    ], ready: true) : !embeddedStreaming && settings.configured
        ? OriginSnapshot(ready: true, hosts: [
            OriginHost(uuid: settings.cacheKey, name: companionName, address: '',
              state: 'unknown', saved: true, paired: true, canWake: settings.mac.isNotEmpty),
          ])
        : origins;
    final pc = _selectedPc;
    final pcName = demo ? (_demoHostSelected ? 'Demo Host' : null)
        : selectedOrigin != null ? pc?.name ?? library?.hostName ?? 'PC'
        : !embeddedStreaming && settings.configured && !_companionDisconnected ? companionName : null;
    final hostName = _pendingPair?.name ?? pcName;
    final online = demo ? status == 'Online' && !demoDisconnected
        : embeddedStreaming ? _hostOnline : status == 'Online';
    final operation = _hostOperation;
    final closing = _closingHostGame || closingDemoGame;
    final critical = operation != null || _pendingPair != null || _resumingHostGame && _hostResumeOrigin == null;
    final wakeAvailable = demo || (embeddedStreaming ? pc?.canWake == true : settings.mac.isNotEmpty);
    final pendingStatus = switch (operation) {
      _HostOperation.loadingCache => 'Loading cached games…',
      _HostOperation.checking || _HostOperation.connecting => 'Connecting…',
      _HostOperation.waking => 'Waking PC…',
      _HostOperation.reconnecting => 'Reconnecting…',
      null => _pendingPair != null ? 'Pairing…' : _resumingHostGame && _hostResumeOrigin == null ? 'Resuming…' : null,
    };

    void wakeOrRetry() {
      if (demo) {
        if (demoDisconnected) {
          toggleDemoConnection();
          return;
        }
        if (_hostOperation != null) return;
        final epoch = ++_hostEpoch;
        setState(() { _hostOperation = _HostOperation.waking; originError = null; });
        unawaited(Future<void>.delayed(const Duration(milliseconds: 800), () {
          if (!mounted || epoch != _hostEpoch || !demo) return;
          setState(() {
            _hostOperation = null;
            if (demoWakeTimeout) {
              demoWakeTimeout = false;
              originError = "PC didn't respond";
            } else {
              status = 'Online';
              _demoSyncedAt = DateTime.now();
            }
          });
        }));
      } else if (embeddedStreaming) {
        unawaited(_requestHostWake());
      } else {
        unawaited(wakeOrigin());
      }
    }

    final wakeAction = embeddedStreaming && !demo
        ? HostPanelAction(_hostWakeCountdownLabel ?? 'Wake PC', Icons.power_settings_new,
            _canRequestHostWake ? wakeOrRetry : null)
        : HostPanelAction('Wake', Icons.power_settings_new, wakeOrRetry);
    HostPanelAction? primary, secondary;
    if (operation != null) {
      primary = HostPanelAction('Cancel', Icons.close, _cancelHostOperation);
    } else if (!critical && !closing && hostName != null) {
      if (running != null) {
        if (online) {
          final session = _knownHostGame ?? nativeOriginSession;
          if (demo || session != null && (session.appId > 0 || session.appUuid?.isNotEmpty == true)) {
            primary = HostPanelAction('Resume', Icons.play_arrow_rounded,
              () => unawaited(resumeOriginGame(running, fromHost: true)), neutralWhenExpanded: true);
          }
          secondary = HostPanelAction('Close game', Icons.stop_rounded,
            () => unawaited(_requestCloseGame(running)), destructive: true);
        } else if (embeddedStreaming && !demo) {
          if (wakeAvailable) primary = wakeAction;
        } else {
          primary = HostPanelAction('Retry', Icons.refresh, wakeOrRetry);
        }
      } else {
        secondary = HostPanelAction(online ? 'Disconnect' : 'Switch PC', Icons.link_off, () => unawaited(_disconnectHost()));
        if (!online) {
          if (originError == 'Pairing required' && pc != null) {
            primary = HostPanelAction('Retry', Icons.refresh, () => unawaited(connectOrigin(pc)));
          } else if (embeddedStreaming && !demo) {
            if (wakeAvailable) primary = wakeAction;
          } else if (originError != null && (wakeAvailable || originError == "Couldn't connect")) {
            primary = HostPanelAction('Retry', Icons.refresh, wakeOrRetry);
          } else if (wakeAvailable) {
            primary = wakeAction;
          }
        }
      }
    }

    final showSync = hostName != null && running == null;
    if (showSync && _hostTimeTimer == null) {
      _hostTimeTimer = Timer.periodic(const Duration(minutes: 1), (_) => _hostClock.value = DateTime.now());
    } else if (!showSync && _hostTimeTimer != null) {
      _hostTimeTimer?.cancel();
      _hostTimeTimer = null;
    }

    return ValueListenableBuilder(
      valueListenable: _hostClock,
      builder: (context, timestamp, _) {
        final name = running == null ? hostName : catalog.titleFor(running);
        final subtitle = running != null
          ? '${hostName ?? 'PC'}${pendingStatus != null ? ' · $pendingStatus' : online ? '' : ' · Offline'}'
          : pendingStatus ?? (online ? (_libraryRefresh != null && library == null ? 'Loading games…' : 'Online')
            : 'Offline');
        return HostPanel(
          key: _hostPanel, surfaceKey: const ValueKey('origin-bubble'), geometryKey: _hostPanelKey, collapsedFocus: _hostCardFocus,
          expanded: expanded, viewport: pane, cardHeight: originCardHeight, snapshot: directory,
          title: name, subtitle: subtitle, online: online,
          hostName: androidLayout ? hostName : null,
          showSleep: androidLayout && online && running == null && secondary != null,
          hostFacts: {
            'Connection': online ? 'Online' : 'Offline',
            if (demo || pc != null) 'Pairing': (demo ? demoPaired : pc!.paired)
                ? 'Paired' : 'Pairing not confirmed',
            if (pc case OriginHost(address: final address) when address.isNotEmpty)
              'Address': address,
            if (demo || library != null)
              'Cached games': '${demo ? games.length : library!.games.length}',
            'Library sync': lastLibrarySync(demo ? _demoSyncedAt : library?.syncedAt, timestamp),
            if (running != null) 'Current game': catalog.titleFor(running),
          },
          syncLabel: showSync ? lastLibrarySync(demo ? _demoSyncedAt : library?.syncedAt, timestamp, compact: pane.width <= 430) : null,
          onCollapsed: _restoreHostLibraryFocus,
          portrait: running == null ? null : GameCover(game: running),
          pending: critical, closing: closing,
          amber: operation == _HostOperation.waking || operation == _HostOperation.reconnecting,
          active: materialsActive && !demoFullscreen && !settingsOpen && detailGameId == null,
          resumeMotion: _hostResumeOrigin == null ? null : _resumeAnimation,
          prolonged: _searchStarted != null && DateTime.now().difference(_searchStarted!) > const Duration(seconds: 12),
          notice: running != null ? demoCloseError ?? originError
            : originError,
          primary: primary, secondary: secondary,
          onDetails: running == null ? null : () {
            if (closing) return;
            if (_hostExpanded) _toggleHost();
            unawaited(detail(running));
          },
          focusedPc: _lastFocusedPc,
          onFocusPc: (id) {
            if (_lastFocusedPc == id) return;
            _lastFocusedPc = id;
            if (!demo) unawaited(_writeHosts(() => storage.saveFocusedHost(id)).catchError((Object _) {}));
          },
          onToggle: _toggleHost, onSelect: (pc) => unawaited(connectOrigin(pc)),
          onAdd: () => unawaited(manualOrigin()), onForget: (pc) => unawaited(removeOrigin(pc)), onOrder: _orderHosts,
        );
      },
    );
  }

  void backFromSearch(bool keyboardOpen) {
    searchFocus.unfocus();
    if (keyboardOpen) {
      unawaited(SystemChannels.textInput.invokeMethod<void>('TextInput.hide'));
      return;
    }
    final previous = searchReturnOffset;
    setState(() => searchReturnOffset = null);
    search.clear();
    final generation = _libraryMoveGeneration;
    if (previous != null) WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _libraryMoveGeneration || !libraryScroll.hasClients ||
          _searchShortcutReturn != null) return;
      libraryScroll.jumpTo(previous.clamp(0.0, libraryScroll.position.maxScrollExtent));
    });
  }

  Widget searchField({bool compact = false}) => Actions(
    actions: {
      ControllerSearchReturnIntent: CallbackAction<ControllerSearchReturnIntent>(
        onInvoke: (_) => _returnFromControllerSearch()),
    },
    child: ControllerTextField(
    key: searchFieldKey,
    shortcut: 'Y',
    shortcutEnabled: !_hostControllerActive,
    controller: search,
    focusNode: searchFocus,
    unfocusOnKeyboardDismiss: true,
    decoration: InputDecoration(
      focusedBorder: Theme.of(context).inputDecorationTheme.enabledBorder,
      prefixIcon: compact ? null : const Icon(Icons.search, size: 20),
      hint: const Text('Search games'),
      isDense: true,
      suffixIcon: search.text.isEmpty ? null : IconButton(
        tooltip: 'Clear search query',
        onPressed: () {
          search.clear();
          searchFocus.requestFocus();
        },
        icon: const Icon(Icons.close, size: 20),
      ),
    ),
    textInputAction: TextInputAction.search,
    onSubmitted: (_) => searchFocus.unfocus(),
  ));

  Widget compactLibrarySearch(List<Game> results) {
    final scaler = MediaQuery.textScalerOf(context);
    final titleHeight = scaler.scale(15) * 1.25;
    final developerHeight = scaler.scale(12) * 1.25;
    final rowHeight = (titleHeight * 2 + developerHeight + 12).clamp(60.0, double.infinity);
    return ColoredBox(
      key: const ValueKey('compact-library-search'),
      color: EchoColors.of(context).ink,
      child: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(8, 2, 12, 4), child: Row(children: [
          IconButton(tooltip: 'Back from search', icon: const BackButtonIcon(),
            onPressed: () => backFromSearch(true)),
          Expanded(child: searchField(compact: true)),
        ])),
        Expanded(child: results.isEmpty
          ? const Center(child: Text('No games found'))
          : LayoutBuilder(builder: (context, limits) {
              const gap = 8.0;
              final minimumRowWidth = 300 + (scaler.scale(15) - 15).clamp(0, 60) * 6;
              final columns = ((limits.maxWidth - 24 + gap) / (minimumRowWidth + gap)).floor().clamp(1, 20);
              return GridView.builder(
                key: const ValueKey('compact-search-results'),
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 8),
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns, crossAxisSpacing: gap, mainAxisSpacing: 4,
                  mainAxisExtent: rowHeight,
                ),
                itemCount: results.length,
                itemBuilder: (context, index) {
                  final game = results[index];
                  final developers = catalog.metadataFor(game)?.developers.join(' · ') ?? '';
                  return ControllerFocusTarget(inset: 4, child: Material(color: EchoColors.of(context).surface, borderRadius: BorderRadius.circular(8), child: InkWell(
                    key: ValueKey('compact-result-${game.id}'),
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => detail(game, fromCompactSearch: true),
                    child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Row(children: [
                      SizedBox(width: 32, height: 48, child: GameCover(game: game)),
                      const SizedBox(width: 8),
                      Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(catalog.titleFor(game), maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 15, height: 1.25, fontWeight: FontWeight.w700)),
                          if (developers.isNotEmpty) Text(developers, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: EchoColors.of(context).secondaryText, fontSize: 12, height: 1.25)),
                        ],
                      )),
                      const SizedBox(width: 4),
                      const Icon(Icons.chevron_right, size: 20),
                    ])),
                  )));
                },
              );
            }),
        ),
      ]),
    );
  }

  Widget libraryHostMetadata(int count) {
    final selected = origins.hosts.where((host) => host.uuid == selectedOrigin).firstOrNull;
    String nonempty(Iterable<String?> options) =>
        options.whereType<String>().firstWhere((name) => name.trim().isNotEmpty,
          orElse: () => 'No PC selected');
    final name = demo ? (_needsDemoHost ? 'No PC selected' : 'Demo Host') : nonempty([
      selected?.name, library?.hostName, selected?.address, library?.hostAddress,
      if (settings.configured) Uri.tryParse(settings.url)?.host,
    ]);
    final pending = _hostOperation == _HostOperation.waking || _hostOperation == _HostOperation.reconnecting || switch (status) {
      'Waking Host' || 'Sending wake request' || 'Connecting stream' || 'Checking connection' =>
        demo || selectedOrigin != null || settings.configured,
      _ => false,
    };
    final online = demo ? !_needsDemoHost && status == 'Online' && !demoDisconnected : embeddedStreaming ? _hostOnline : status == 'Online';
    final palette = EchoColors.of(context);
    final style = TextStyle(color: palette.secondaryText, fontSize: 12);
    final dot = pending ? (Theme.of(context).brightness == Brightness.dark
      ? const Color(0xffffc16a) : const Color(0xffa96004)) :
      online ? palette.green : palette.secondaryText;
    return LayoutBuilder(builder: (context, limits) => Row(children: [
      SizedBox.square(dimension: 6, child: Semantics(
        label: pending ? 'Connecting' : online ? 'Online' : 'Offline',
        child: _HostStatusDot(color: dot, pulsing: pending && detailGameId == null && !settingsOpen),
      )),
      const SizedBox(width: 6),
      Flexible(child: Text(name, style: style, maxLines: 1, overflow: TextOverflow.ellipsis)),
      ConstrainedBox(constraints: BoxConstraints(maxWidth: limits.maxWidth * .75),
        child: Text(' · $count ${count == 1 ? 'game' : 'games'}', style: style,
          maxLines: 1, overflow: TextOverflow.ellipsis)),
    ]));
  }

  FocusNode? _nearestLibraryControl(Iterable<FocusNode> candidates, double? x) {
    FocusNode? best;
    var distance = double.infinity;
    for (final candidate in candidates) {
      final center = _focusCenter(candidate);
      if (center == null) continue;
      final delta = x == null ? 0.0 : (center.dx - x).abs();
      if (delta < distance) {
        best = candidate;
        distance = delta;
      }
    }
    return best;
  }

  List<FocusNode> get _compactLibraryControls =>
      [_allGamesFocus, _favouritesFocus, _refreshFocus, _sortFocus];

  void _focusCompactLibraryBar(double? x) {
    unawaited(_revealLibraryTarget(
      () => _nearestLibraryControl(_compactLibraryControls, x)?.requestFocus(),
      headerTarget: _allGamesFocus,
    ));
  }

  Widget _compactSearchEntry(Widget child, {required bool isSearch}) => Actions(
    actions: {
      ControllerGridMoveIntent: CallbackAction<ControllerGridMoveIntent>(onInvoke: (intent) {
        final rtl = Directionality.of(context) == TextDirection.rtl;
        final towardSettings = rtl ? TraversalDirection.left : TraversalDirection.right;
        final towardSearch = rtl ? TraversalDirection.right : TraversalDirection.left;
        if (intent.direction == TraversalDirection.down) {
          final x = _focusCenter(FocusManager.instance.primaryFocus)?.dx;
          if (isSearch) _searchShortcutReturn = null;
          _focusCompactLibraryBar(x);
        } else if (isSearch && intent.direction == towardSettings) {
          _librarySettingsFocus.requestFocus();
        } else if (!isSearch && intent.direction == towardSearch) {
          ControllerTextField.focusForNavigation(searchFocus, reveal: false);
        }
        return true;
      }),
    },
    child: child,
  );

  void _moveFromCompactLibraryControl(FocusNode source, TraversalDirection direction) {
    final x = _focusCenter(source)?.dx;
    switch (direction) {
      case TraversalDirection.up:
        final target = _nearestLibraryControl([searchFocus, _librarySettingsFocus], x);
        if (target == searchFocus) {
          ControllerTextField.focusForNavigation(searchFocus, reveal: false);
        } else {
          target?.requestFocus();
        }
      case TraversalDirection.down:
        _focusFirstLibraryGame(x);
      case TraversalDirection.left:
      case TraversalDirection.right:
        final controls = _compactLibraryControls.where((node) => _focusCenter(node) != null).toList();
        final rtl = Directionality.of(context) == TextDirection.rtl;
        final forwards = (direction == TraversalDirection.right) != rtl;
        final index = controls.indexOf(source) + (forwards ? 1 : -1);
        if (index >= 0 && index < controls.length) controls[index].requestFocus();
    }
  }

  bool _focusFirstLibraryGame(double? x) {
    final games = filteredGames();
    final grid = _libraryGrid;
    if (games.isEmpty || grid == null) return false;
    var index = 0;
    if (x != null) {
      var distance = double.infinity;
      for (var column = 0; column < grid.columns && column < games.length; column++) {
        final center = _focusCenter(gameFocus[games[column].id])?.dx ?? _gridColumnCenter(column);
        if (center != null && (center - x).abs() < distance) {
          distance = (center - x).abs();
          index = column;
        }
      }
    }
    unawaited(_focusGridGame(games[index].id, index));
    return true;
  }

  Widget _libraryGridEntry(Widget child, {Map<TraversalDirection, FocusNode> routes = const {}}) => Actions(
    actions: {
      ControllerGridMoveIntent: CallbackAction<ControllerGridMoveIntent>(
        onInvoke: (intent) {
          final destination = routes[intent.direction];
          if (destination == searchFocus) {
            _cancelLibraryMove();
            ControllerTextField.focusForNavigation(searchFocus, reveal: !androidLayout);
            return true;
          }
          if (destination == _librarySettingsFocus) {
            _cancelLibraryMove();
            destination!.requestFocus();
            return true;
          }
          if (destination != null) {
            if (intent.direction == TraversalDirection.down &&
                ControllerTextField.hasNavigationFocus(searchFocus)) {
              _searchShortcutReturn = null;
              _cancelLibraryMove();
            }
            unawaited(_revealLibraryTarget(destination.requestFocus, headerTarget: destination));
            return true;
          }
          return intent.direction == TraversalDirection.down &&
              _focusFirstLibraryGame(_focusCenter(FocusManager.instance.primaryFocus)?.dx);
        },
      ),
    },
    child: child,
  );

  Future<void> _revealLibraryTarget(VoidCallback focus, {FocusNode? headerTarget}) async {
    if (_movingGridFocus || !libraryScroll.hasClients) return;
    final source = FocusManager.instance.primaryFocus;
    final position = libraryScroll.position;
    final generation = ++_libraryMoveGeneration;
    _movingGridFocus = true;
    try {
      final header = headerTarget?.context?.findRenderObject();
      final searchBox = searchFieldKey.currentContext?.findRenderObject();
      final visible = header is RenderBox && header.attached && header.hasSize &&
          searchBox is RenderBox && searchBox.attached && searchBox.hasSize &&
          header.localToGlobal(Offset.zero).dy >=
            searchBox.localToGlobal(Offset(0, searchBox.size.height)).dy;
      if (!visible) await _scrollLibraryTo(position, position.minScrollExtent);
      if (mounted && generation == _libraryMoveGeneration &&
          ControllerNavigation.activeOf(context) && !_hostExpanded &&
          detailGameId == null && !settingsOpen &&
          FocusManager.instance.primaryFocus == source) focus();
    } finally {
      if (generation == _libraryMoveGeneration) _movingGridFocus = false;
    }
  }

  void _changeLibrarySort() {
      final next = sort == SortMode.recent ? SortMode.alphabetical : SortMode.recent;
      setState(() {
        sort = next;
        libraryRecent = List.of(recent);
      });
      unawaited(SharedPreferences.getInstance()
          .then((prefs) => prefs.setString(_librarySortPreference, next.name))
          .catchError((Object _) => false));
  }

  Widget _libraryActionChip({
    required FocusNode focusNode,
    required String tooltip,
    required IconData icon,
    required Widget label,
    required bool iconOnly,
    required bool stretch,
    required VoidCallback? onPressed,
    Key? key,
  }) => ActionChip(
    key: key,
    tooltip: tooltip,
    focusNode: focusNode,
    avatar: iconOnly ? null : Icon(icon, size: 18),
    label: _libraryChipLabel(iconOnly ? Icon(icon, size: 18) : label,
        stretch: stretch, iconOnly: iconOnly),
    onPressed: onPressed,
  );

  Widget _librarySortChip({bool iconOnly = false, bool stretch = false, Key? key}) => _libraryActionChip(
    key: key,
    tooltip: 'Sort games',
    focusNode: _sortFocus,
    icon: Icons.sort_rounded,
    label: IndexedStack(
      alignment: AlignmentDirectional.centerStart,
      index: sort == SortMode.recent ? 0 : 1,
      children: const [
        Text('Recent', maxLines: 1, overflow: TextOverflow.ellipsis),
        Text('A–Z', maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
    ),
    iconOnly: iconOnly,
    stretch: stretch,
    onPressed: () {
      if (stretch) _previewCompactLibraryAction(_sortFocus);
      _changeLibrarySort();
    },
  );

  Widget _libraryRefreshChip({bool iconOnly = false, bool stretch = false, Key? key}) => _libraryActionChip(
    key: key,
    tooltip: 'Refresh library',
    focusNode: _refreshFocus,
    icon: Icons.refresh_rounded,
    label: const Text('Refresh', maxLines: 1, overflow: TextOverflow.ellipsis),
    iconOnly: iconOnly,
    stretch: stretch,
    onPressed: !_libraryRefreshAvailable ? null : androidLayout
        ? () {
          if (stretch) _previewCompactLibraryAction(_refreshFocus);
          unawaited(_refreshFromLibraryControl());
        }
        : () => unawaited(refreshLibrary()),
  );

  void _previewCompactLibraryAction(FocusNode action) {
    if (ControllerNavigation.activeOf(context)) return;
    _compactLibraryActionPreviewTimer?.cancel();
    setState(() => _compactLibraryActionPreview = action);
    _compactLibraryActionPreviewTimer = Timer(const Duration(milliseconds: 1500), () {
      setState(() => _compactLibraryActionPreview = null);
    });
  }

  Widget _compactLibraryBar() {
    final selected = favouritesOnly ? _favouritesFocus : _allGamesFocus;
    final controls = _compactLibraryControls;
    return LayoutBuilder(builder: (context, limits) {
      const gap = 6.0;
      final available = limits.maxWidth - gap * (controls.length - 1);
      final collapsedWidth = math.min(52.0, available / 4.5);
      final expandedWidth = available - collapsedWidth * (controls.length - 1);
      return ListenableBuilder(listenable: FocusManager.instance, builder: (context, _) {
        final focus = FocusManager.instance.primaryFocus;
        final expanded = ControllerNavigation.activeOf(context)
            ? (controls.contains(focus) ? focus : selected)
            : _compactLibraryActionPreview ?? selected;
        return Row(spacing: gap, children: [
          for (final node in controls)
            Actions(actions: {
              ControllerGridMoveIntent: CallbackAction<ControllerGridMoveIntent>(
                onInvoke: (intent) {
                  _moveFromCompactLibraryControl(node, intent.direction);
                  return true;
                },
              ),
            }, child: TweenAnimationBuilder<double>(
              tween: Tween(end: expanded == node ? 1.0 : 0.0),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero : ControllerNavigation.focusMoveDuration,
              curve: Curves.easeOutCubic,
              builder: (context, progress, _) {
                final width = collapsedWidth + (expandedWidth - collapsedWidth) * progress;
                final iconOnly = width < math.min(84, expandedWidth - 1);
                final chip = switch (node) {
                  _ when node == _allGamesFocus => _libraryAllGamesChip(
                    key: const ValueKey('compact-library-all-games'), iconOnly: iconOnly, stretch: true),
                  _ when node == _favouritesFocus => _libraryFavouritesChip(
                    key: const ValueKey('compact-library-favourites'), iconOnly: iconOnly, stretch: true),
                  _ when node == _refreshFocus => _libraryRefreshChip(
                    key: const ValueKey('compact-library-refresh'), iconOnly: iconOnly, stretch: true),
                  _ => _librarySortChip(
                    key: const ValueKey('compact-library-sort'), iconOnly: iconOnly, stretch: true),
                };
                return SizedBox(width: width, child: chip);
              },
            )),
        ]);
      });
    });
  }

  Widget _wideLibraryBar() => LayoutBuilder(builder: (context, limits) {
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.4;
    final compactSort = limits.maxWidth < 440 || largeText;
    final compactRefresh = limits.maxWidth < 520 || largeText;
    final actions = [
      _libraryGridEntry(_libraryRefreshChip(iconOnly: compactRefresh), routes: {
        TraversalDirection.left: _favouritesFocus,
        TraversalDirection.right: _sortFocus,
      }),
      _libraryGridEntry(_librarySortChip(iconOnly: compactSort), routes: {
        TraversalDirection.left: _libraryRefreshAvailable ? _refreshFocus : _favouritesFocus,
      }),
    ];
    return Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
      Expanded(child: Wrap(spacing: 10, runSpacing: 4, children: [
        _libraryGridEntry(_libraryAllGamesChip(), routes: {
          TraversalDirection.right: _favouritesFocus, TraversalDirection.up: searchFocus,
        }),
        _libraryGridEntry(_libraryFavouritesChip(), routes: {
          TraversalDirection.left: _allGamesFocus,
          TraversalDirection.up: searchFocus,
          TraversalDirection.right: _libraryRefreshAvailable ? _refreshFocus : _sortFocus,
        }),
      ])),
      ...actions,
    ]);
  });

  Widget libraryBody(bool desktop, {bool wide = false, double floatingOriginPadding = 0, bool fullWidthHost = true,
    bool landscapeArtwork = false,
    bool showSearchField = true, bool compactControls = false,
    List<Game>? results, ScrollPhysics? physics}) {
    final filtered = results ?? filteredGames();
    return CustomScrollView(
      controller: libraryScroll,
      physics: physics ?? (androidLayout
          ? const ClampingScrollPhysics(parent: AlwaysScrollableScrollPhysics())
          : null),
      key: androidLayout ? const PageStorageKey('android-library') : null,
      slivers: [
      if (androidLayout) ...[
        SliverPersistentHeader(
          pinned: true,
          delegate: _LibrarySearchHeader(
            height: 62 + (MediaQuery.textScalerOf(context).scale(16) - 16).clamp(0, 60),
            child: showSearchField
                ? androidLibrarySearch(compactControls: compactControls)
                : const SizedBox(),
          ),
        ),
        if (error != null) SliverToBoxAdapter(child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Expanded(child: Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
            if (!demo && error == "Couldn't load games" && _hostOnline)
              TextButton(onPressed: refreshLibrary, child: const Text('Retry')),
            if (demo && demoRetry != null)
              TextButton(onPressed: () => play(demoRetry!), child: const Text('Retry')),
            IconButton(tooltip: 'Dismiss', onPressed: () => setState(() {
              error = null;
              demoRetry = null;
            }), icon: const Icon(Icons.close)),
          ]),
        )),
      ],
      if (!androidLayout && !desktop) SliverToBoxAdapter(child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 19), child: searchField(),
      )),
      if (!androidLayout && demoSession != null && (!demoFullscreen || cinematicFromPreview))
        SliverToBoxAdapter(child: demoPreview(height: 146)),
      if (androidLayout) SliverToBoxAdapter(child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
        child: compactControls ? _compactLibraryBar() : _wideLibraryBar(),
      )),
      SliverToBoxAdapter(child: Padding(
        padding: EdgeInsets.fromLTRB(desktop ? 32 : 20, 0, desktop ? 32 : 20, 12),
        child: LayoutBuilder(builder: (context, limits) {
          final compact = limits.maxWidth < 260 || MediaQuery.textScalerOf(context).scale(1) > 1.4;
          return Row(children: [
            Expanded(child: libraryHostMetadata(filtered.length)),
            if (androidLayout && demo && !compact) ...[
              const SizedBox(width: 6),
              const _Tag('DEMO', icon: Icons.science_outlined),
            ],
            if (!androidLayout) ...[
              const SizedBox(width: 5),
              _libraryRefreshChip(iconOnly: compact),
              const SizedBox(width: 8),
              _librarySortChip(iconOnly: compact),
            ],
          ]);
        }),
      )),
      if (filtered.isEmpty && !demo && library == null && _libraryRefresh != null)
        const SliverFillRemaining(hasScrollBody: false, child: Center(child: _HostProgressRing()))
      else if (filtered.isEmpty) SliverFillRemaining(hasScrollBody: false, child: Center(child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(showingFavourites ? Icons.favorite_border : Icons.sports_esports_outlined, size: 46, color: EchoColors.of(context).secondaryText),
          const SizedBox(height: 14),
          Text(
            _needsDemoHost ? 'Select a PC to browse games'
              : showingFavourites && (!androidLayout || search.text.isEmpty)
                  ? 'Save your favourites' : 'No games found',
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 9),
          if (_needsDemoHost || (!demo && library == null))
            FilledButton(onPressed: _toggleHost, child: const Text('Choose Host'))
          else if (showingFavourites && (!androidLayout || search.text.isEmpty)) TextButton(
            onPressed: androidLayout ? () => setState(() => favouritesOnly = false) : () => navigate(EchoPage.library),
            child: const Text('Browse library'),
          )
          else if (search.text.isNotEmpty) TextButton(onPressed: search.clear, child: const Text('Clear search')),
        ]),
      ))),
      if (filtered.isNotEmpty) SliverPadding(
        padding: EdgeInsets.fromLTRB(desktop ? 32 : 20, 0, desktop ? 32 : 20, 28),
        sliver: SliverLayoutBuilder(builder: (context, constraints) {
          const gap = 14.0;
          final width = constraints.crossAxisExtent;
          final rowGap = landscapeArtwork ? 12.0 : 16.0;
          final footerHeight = GameCard.footerHeight(context);
          final targetWidth = landscapeArtwork ? 190 : wide ? 166 : androidLayout ? 132 : 176;
          final columns = ((width + gap) / (targetWidth + gap)).ceil().clamp(1, 20);
          final coverWidth = (width - gap * (columns - 1)) / columns;
          final artworkHeight = coverWidth / (landscapeArtwork ? GameDetailLayout.referenceAspect : 2 / 3);
          final extent = artworkHeight + footerHeight;
          final insets = EdgeInsets.only(
            top: androidLayout ? 62 + (MediaQuery.textScalerOf(context).scale(16) - 16).clamp(0, 60) : 0,
            bottom: fullWidthHost ? floatingOriginPadding : 0,
          );
          _libraryGrid = (columns: columns, stride: extent + rowGap,
            gridStart: constraints.precedingScrollExtent, cardHeight: extent, artworkHeight: artworkHeight,
            columnStride: coverWidth + gap, padding: desktop ? 32.0 : 20.0, insets: insets);
          return SliverGrid(
            delegate: SliverChildBuilderDelegate((context, i) {
              final game = filtered[i];
              return GameCard(
                key: ValueKey(game.id), game: game,
                coverKey: libraryCoverKeys.putIfAbsent(game.id, GlobalKey.new),
                artworkAsset: landscapeArtwork ? GameAsset.landscape : GameAsset.portrait,
                focusNode: gameCardFocus(game.id),
                onDetails: () => detail(game),
                viewportInsets: insets,
                occluder: floatingOriginPadding > 0 ? _hostPanelKey : null,
                onMove: (direction) => _moveGridFocus(direction, filtered, i,
                    compactControls: compactControls),
              );
            }, childCount: filtered.length, findChildIndexCallback: (key) {
              final index = filtered.indexWhere((game) => ValueKey(game.id) == key);
              return index < 0 ? null : index;
            }),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns, crossAxisSpacing: gap, mainAxisSpacing: rowGap,
              mainAxisExtent: extent,
            ),
          );
        }),
      ),
      if (floatingOriginPadding > 0)
        SliverToBoxAdapter(child: SizedBox(height: floatingOriginPadding)),
    ]);
  }

  Widget settingsBody({ValueChanged<bool>? onDemo, bool useToolbar = false}) {
    if (embeddedStreaming) {
      return EchoSettingsView(
        useToolbar: useToolbar,
        demo: demo,
        demoEnabled: supportsLiveHost && !busy,
        onDemo: onDemo ?? setDemo,
        onDemoControls: _openDemoControls,
        load: streamSettingsSnapshot,
        change: changeStreamSetting,
        action: invokeStreamSetting,
        resolutionPage: (legacy, inherit) => _resolutionPage(legacy: legacy),
        artworkSettings: ArtworkSettings(catalog: catalog),
        onScreenControllerSettings: _touchControllerSettingsPage(),
      );
    }
    if (androidLayout || demo) return _demoSettingsView(onDemo: onDemo, useToolbar: useToolbar);
    final content = ListView(
      padding: const EdgeInsets.symmetric(horizontal: SettingsStyle.inset),
      children: [
        if (!useToolbar)
          const Padding(padding: EdgeInsets.symmetric(vertical: SettingsStyle.headingGap),
            child: Text('Settings', style: SettingsStyle.toolbarTitle)),
        ...settingsSeparated([
          SettingsSwitch(title: 'Demo mode', value: demo,
            description: supportsLiveHost ? 'Use the sample game library' : 'Browser preview only',
            onChanged: supportsLiveHost && !busy ? (onDemo ?? setDemo) : null),
          SettingsRow(title: 'Streaming preferences',
            description: 'Configure quality and input in your paired streaming client.',
            leading: Icon(Icons.tune, color: Theme.of(context).colorScheme.primary),
            trailing: const Icon(Icons.chevron_right), onTap: openPlayer),
          SettingsRow(title: 'Interface',
            leading: Icon(Icons.dashboard_customize_outlined, color: Theme.of(context).colorScheme.primary),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (context) => Scaffold(
                appBar: AppBar(title: const Text('Interface', style: SettingsStyle.toolbarTitle)),
                body: SafeArea(child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: SettingsStyle.inset),
                  children: [const EchoLightModeSetting(), const SettingsDivider(), ArtworkSettings(catalog: catalog)],
                )),
              ),
            ))),
        ]),
        const SizedBox(height: SettingsStyle.sectionGap),
        Text('EchoStream · 0.6.0', style: SettingsStyle.supporting(context)),
      ],
    );
    return useToolbar
        ? Scaffold(appBar: AppBar(title: const Text('Settings')), body: SafeArea(child: content))
        : content;
  }

  Widget androidGamePage(Game game, Future<StreamFormat>? quality, Rect inlinePane) {
    final live = demoSession?.id == game.id;
    final embedded = !demo && _liveGame?.id == game.id;
    final decodedVideo = embedded && _embeddedPlayer.firstFrame && _embeddedPlayer.texture != null;
    final starting = embedded && launching?.id == game.id;
    final waitingForGame = starting && initialLaunchPhase == null;
    final closingPreview = _closePreviewGameId == game.id;
    return FocusScope(
      key: ValueKey('android-game-page-${game.id}'),
      child: Material(
        color: EchoColors.of(context).ink,
        child: FutureBuilder<StreamFormat>(
          future: quality,
          builder: (context, snapshot) {
            final format = (embedded ? _liveFormat : live ? demoSessionFormat : null) ?? snapshot.data;
            final fullscreen = (live || embedded) && demoFullscreen || _nativeResumeFullscreen;
            final aspect = (embedded ? _embeddedPlayer.aspectRatio : null) ?? format?.aspectRatio ?? 16 / 9;
            final screen = resolutionSettings.activeGeometry;
            Rect fullscreenVideo(Size viewport) => screen?.fitViewport(viewport, aspect,
                includeCutout: resolutionSettings.useCameraCutout) ??
                fitCenteredVideo(Offset.zero & viewport, aspect);
            final spillActive = materialsActive && !fullscreen && !settingsOpen && initialLaunchPhase == null;
            final geometry = GameDetailLayout.solve(
              inlinePane.size,
              MediaQuery.textScalerOf(context), Directionality.of(context),
              Theme.of(context).textTheme.bodyMedium!,
            );
            final beside = geometry.info.left >= geometry.player.right - .01 ||
                geometry.info.right <= geometry.player.left + .01;
            final paintLeft = beside ? geometry.info.left : 0.0;
            final showVideo = decodedVideo && (!starting || fullscreen);
            final focusBlocked = showVideo && fullscreen && _embeddedPlayer.focusLost;
            final showFocusPrompt = focusBlocked && _embeddedPlayer.showFocusPrompt;
            final focusDuration = MediaQuery.disableAnimationsOf(context)
                ? Duration.zero : const Duration(milliseconds: 220);
            PreviewControls liveControls() => PreviewControls(
              aspectRatio: aspect,
              physicalController: ControllerNavigation.physicalControllerOf(context),
              controllerOpen: fullscreen && _demoControlsOpen,
              videoBounds: fullscreen ? fullscreenVideo : null,
              safeInsets: fullscreen && screen?.hasCutout == true
                  ? MediaQuery.viewPaddingOf(context) : EdgeInsets.zero,
              onMinimise: minimizeDemoSession,
              showMinimise: fullscreen,
              showShortcutHint: fullscreen,
              sendInput: _embeddedPlayer.input,
              dualShock4: _embeddedPlayer.dualShock4,
              controllerMouseExitRevision: _embeddedPlayer.controllerMouseExitRevision,
              onCloseControllerOverlay: _toggleDemoControls,
              touchController: touchControllerSettings,
              controllerPosture: resolutionSettings.activePosture,
              keyboardRequests: _playerKeyboard,
              onKeyboardFocus: (focused) {
                _playerKeyboardFocused = focused;
                if (fullscreen) {
                  _embeddedPlayer.inputMode(_playerFocusBlocked ? 'blocked' :
                      focused || _demoControlsOpen ? 'overlay' : 'gameplay');
                }
              },
            );
            final canExpand = !fullscreen && !closingPreview && !busy && !_resumingHostGame &&
                (demo ? live && !demoDisconnected
                    : _hostOnline && runningOriginGame?.id == game.id);
            return InlineGamePlayer(
              aspectRatio: aspect,
              fullscreen: fullscreen,
              onTransitionEnd: _minimizingGame ? () {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted || !_minimizingGame) return;
                  _restoreInlineGameFocus();
                  setState(() => _minimizingGame = false);
                });
              } : null,
              fullscreenVideoBounds: fullscreen ? fullscreenVideo : null,
              artwork: _gamePageArtwork(GameArtwork(game: game, asset: GameAsset.landscape, fit: BoxFit.cover,
                onDisplayed: spillActive ? (bytes) {
                  displayedArtwork.value = (gameId: game.id, bytes: bytes);
                } : null,
              ), landscape: true),
              video: showVideo ? TweenAnimationBuilder<double>(
                    tween: Tween(end: showFocusPrompt ? 1 : 0),
                    duration: focusDuration,
                    child: Texture(textureId: _embeddedPlayer.texture!, freeze: showFocusPrompt),
                    builder: (context, amount, child) => Stack(fit: StackFit.expand, children: [
                      ImageFiltered(
                        enabled: amount > 0,
                        imageFilter: ImageFilter.blur(sigmaX: amount * 12, sigmaY: amount * 12),
                        child: child!,
                      ),
                      if (amount > 0)
                        IgnorePointer(child: ColoredBox(color: Colors.black.withValues(alpha: amount * .34))),
                    ]),
                  )
                  : live && !demoDisconnected ? DemoScene(game: game, motion: demoMotion) : null,
              videoCurtain: closingPreview ? _closeVideoCurtain : null,
              controls: showVideo && fullscreen
                  ? AnimatedSwitcher(
                      duration: focusDuration,
                      layoutBuilder: (current, previous) => Stack(
                        fit: StackFit.expand,
                        children: [
                          for (final child in previous)
                            ExcludeFocus(child: IgnorePointer(child: child)),
                          if (current != null) current,
                        ],
                      ),
                      child: showFocusPrompt
                          ? RefocusGameCard(
                              key: const ValueKey('refocus-game-card'),
                              foregroundApp: _embeddedPlayer.foregroundApp!,
                              game: game,
                              requesting: _refocusingGame,
                              denied: _refocusDenied,
                              focusNode: _refocusGameFocus,
                              onRefocus: () => unawaited(_refocusGame()),
                            )
                          : focusBlocked ? null : liveControls(),
                    )
                  : waitingForGame && _showStartupPromptHint
                  ? const Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Card(
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            child: Text(
                              'If Steam or Windows is asking for approval, respond on the PC.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                      ),
                    )
                  : fullscreen && live && !demoDisconnected
                  ? PreviewControls(
                      aspectRatio: aspect,
                      physicalController: ControllerNavigation.physicalControllerOf(context),
                      controllerOpen: _demoControlsOpen,
                      videoBounds: fullscreenVideo,
                      safeInsets: screen?.hasCutout == true
                          ? MediaQuery.viewPaddingOf(context) : EdgeInsets.zero,
                      onMinimise: minimizeDemoSession,
                    )
                  : canExpand
                      ? ControllerFocusTarget(
                          radius: 0,
                          child: Semantics(
                            label: 'Play fullscreen',
                            button: true,
                            child: Material(
                              type: MaterialType.transparency,
                              child: InkWell(
                                key: const ValueKey('inline-player-fullscreen'),
                                focusNode: _inlinePlayerFocus,
                                onTap: demo || embedded ? openInlineFullscreen
                                    : () => unawaited(resumeOriginGame(game)),
                              ),
                            ),
                          ),
                        )
                      : null,
              detailLayout: geometry,
              details: AmbientSpill(
                key: ValueKey('ambient-${game.id}'),
                gameId: game.id,
                artwork: displayedArtwork,
                enabled: spillActive,
                horizontal: beside,
                trailing: geometry.info.center.dx >= geometry.player.center.dx - .01,
                playerSize: geometry.player.size,
                playerRect: geometry.player.shift(Offset(-paintLeft, -geometry.info.top)),
                bleedLeft: geometry.info.left - paintLeft,
                bleedRight: beside ? 0 : inlinePane.width - geometry.info.right,
                videoAspect: format?.aspectRatio ?? 16 / 9,
                demoMotion: live && !demoDisconnected ? demoMotion : null,
                child: androidGameDetails(game, format, geometry, fullscreen: fullscreen),
              ),
              keepArtworkSize: true,
              inlinePane: inlinePane,
              artworkBoundsKey: inlineArtworkKey,
              instantFullscreen: initialLaunchPhase != null,
              coverArtwork: _nativeResumeFullscreen,
              onVideoPainted: _resumeVideoPaint != null
                  ? () {
                      final ready = _resumeVideoPaint;
                      if (ready != null && !ready.isCompleted) ready.complete();
                    }
                  : initialLaunchPhase == _InitialLaunchPhase.covered
                      ? () {
                          final ready = fullscreenVideoPaint;
                          if (ready != null && !ready.isCompleted) ready.complete();
                        }
                      : null,
            );
          },
        ),
      ),
    );
  }

  Widget backToLibraryButton(VoidCallback? onPressed, {TextStyle? style, double? iconSize, double? visibleHeight}) => Center(
    heightFactor: 1,
    child: TextButton.icon(
      key: const ValueKey('game-back-to-library'),
      onPressed: onPressed,
      style: TextButton.styleFrom(
        backgroundColor: EchoColors.of(context).raised,
        disabledBackgroundColor: EchoColors.of(context).surface,
        foregroundColor: EchoColors.of(context).accent,
        minimumSize: Size(0, visibleHeight ?? 40),
        maximumSize: visibleHeight == null ? null : Size(double.infinity, visibleHeight),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        tapTargetSize: MaterialTapTargetSize.padded,
        visualDensity: VisualDensity.standard,
      ),
      icon: Icon(Icons.arrow_back_rounded, size: iconSize),
      label: Text('Back to Library', maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
    ),
  );

  Widget androidGameDetails(Game game, StreamFormat? format, GameDetailLayout geometry, {
    required bool fullscreen,
  }) {
    final metrics = geometry.metrics;
    final showSettings = demo || embeddedStreaming;
    final showBack = !fullscreen;
    if (geometry.settingsColumnWidth case final width?) {
      final padding = EdgeInsets.fromLTRB(
        metrics.padding, metrics.padding, metrics.padding, 0,
      );
      return Align(
        key: const ValueKey('game-detail-info'),
        alignment: Alignment.topCenter,
        child: SizedBox(
          height: metrics.twoColumnHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: Padding(
                padding: padding,
                child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                  gameTitleRow(game, metrics),
                  SizedBox(height: metrics.gap),
                  androidGameActions(game, metrics),
                ]),
              )),
              SizedBox(width: width, child: Padding(
                padding: padding,
                child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                  if (showSettings) ...[
                    gameSettingsRow(format, metrics, onTap: busy ? null : () => editDemoGame(game)),
                    SizedBox(height: metrics.twoColumnControlsGap),
                  ],
                  if (showBack)
                    SizedBox(height: metrics.controlHeight, child: backToLibraryButton(
                      launching == null ? () => clearDetails(keepLibraryPosition: true) : null,
                      style: metrics.action,
                      iconSize: (metrics.action.fontSize ?? 14) + 4,
                      visibleHeight: metrics.buttonHeight,
                    ))
                  else
                    SizedBox(height: metrics.controlHeight),
                ]),
              )),
            ],
          ),
        ),
      );
    }
    final scroll = geometry.scroll ||
        metrics.detailHeight(showSettings: showSettings, showBack: showBack) > geometry.info.height + .01;
    final content = Padding(
      padding: EdgeInsets.fromLTRB(metrics.padding, metrics.padding, metrics.padding, 0),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (geometry.sideBySide)
          SizedBox(
            key: const ValueKey('game-detail-identity-region'),
            height: metrics.headerHeight + metrics.gap + metrics.originHeight,
            child: gameTitleRow(game, metrics, status: gameDetailStatus(game, metrics, centered: true)),
          )
        else ...[
          gameTitleRow(game, metrics),
          SizedBox(height: metrics.gap),
          gameDetailStatus(game, metrics),
        ],
        androidGameActions(game, metrics, showStatus: false),
        if (showSettings) ...[
          SizedBox(height: metrics.gap / 2),
          gameSettingsRow(format, metrics, onTap: busy ? null : () => editDemoGame(game)),
        ],
      ]),
    );
    return Column(key: const ValueKey('game-detail-info'), children: [
      Expanded(child: scroll
        ? SingleChildScrollView(key: PageStorageKey('game-details-${game.id}'), child: content)
        : Align(alignment: Alignment.topCenter, child: content)),
      if (showBack) ...[
        SizedBox(height: metrics.gap / 2),
        SizedBox(height: metrics.controlHeight, child: backToLibraryButton(
          launching == null ? () => clearDetails(keepLibraryPosition: true) : null,
          style: metrics.action, iconSize: metrics.iconSize,
        )),
      ],
    ]);
  }

  Widget gameSettingsRow(StreamFormat? quality, GameDetailMetrics metrics, {
    required VoidCallback? onTap,
  }) => SizedBox(
    key: androidLayout ? gameSettingsCardKey : null,
    height: metrics.settingsHeight,
    child: Material(
      color: EchoColors.of(context).surface,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('game-stream-settings'),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: metrics.settingsPadding),
          child: Row(children: [
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(quality?.dimensions ?? 'Stream quality unavailable', maxLines: 1,
                  softWrap: false, overflow: TextOverflow.ellipsis, style: metrics.small,
                  strutStyle: GameDetailMetrics.strut(metrics.small)),
                SizedBox(height: metrics.settingsLineGap),
                Text(quality?.videoQuality ?? '—', maxLines: 1, softWrap: false,
                  overflow: TextOverflow.ellipsis, style: metrics.small.copyWith(color: EchoColors.of(context).secondaryText),
                  strutStyle: GameDetailMetrics.strut(metrics.small)),
                SizedBox(height: metrics.settingsLineGap),
                Text('Edit game settings', maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: metrics.action.copyWith(color: EchoColors.of(context).accent), strutStyle: GameDetailMetrics.strut(metrics.action)),
              ],
            )),
            Icon(Icons.chevron_right, size: metrics.iconSize),
          ]),
        ),
      ),
    ),
  );

  Widget _gamePageArtwork(Widget artwork, {required bool landscape}) => AnimatedBuilder(
    animation: gamePageAnimation,
    child: artwork,
    builder: (context, child) => Opacity(
      opacity: androidLayout && _detailUsesLandscapeArtwork == landscape &&
          gamePageSource != null && gamePageDestination != null
          ? const Interval(.8, 1).transform(androidExpandCurve.transform(gamePageAnimation.value))
          : 1,
      child: child,
    ),
  );

  Widget gameTitleRow(Game game, GameDetailMetrics metrics, {Widget? status}) {
    final metadata = catalog.metadataFor(game);
    final developers = metadata?.developers.join(' · ') ?? '';
    final year = metadata?.releaseYear ?? '';
    final credits = developers.isEmpty || year.isEmpty
        ? '$developers$year' : '$developers\u00a0·\u00a0$year';
    final portrait = SizedBox(
      key: const ValueKey('game-detail-portrait'),
      width: metrics.portraitWidth, height: metrics.portraitHeight,
      child: gameFavouriteButton(game, child: _gamePageArtwork(
        GameCover(key: androidLayout ? headerCoverKey : null, game: game), landscape: false,
      )),
    );
    final centered = metrics.portraitAbove || status != null;
    final alignment = centered ? TextAlign.center : TextAlign.start;
    final text = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      children: [
        Text(catalog.titleFor(game), key: const ValueKey('game-detail-title'),
          maxLines: 3, overflow: TextOverflow.ellipsis, textAlign: alignment,
          style: metrics.title, strutStyle: GameDetailMetrics.strut(metrics.title)),
        if (credits.isNotEmpty) ...[
          if (status != null) const SizedBox(height: 2),
          Text(credits, key: const ValueKey('game-detail-credits'),
            maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: alignment,
            style: metrics.small.copyWith(color: EchoColors.of(context).secondaryText), strutStyle: GameDetailMetrics.strut(metrics.small)),
        ],
      ],
    );
    if (status != null) {
      return Center(child: SingleChildScrollView(
        primary: false,
        child: Column(
          key: const ValueKey('game-detail-header'),
          mainAxisSize: MainAxisSize.min,
          children: [
            portrait,
            const SizedBox(height: 12),
            text,
            const SizedBox(height: 6),
            status,
          ],
        ),
      ));
    }
    final height = metrics.headerHeight;
    return SizedBox(
      key: const ValueKey('game-detail-header'),
      height: height,
      child: metrics.portraitAbove
          ? Column(children: [portrait, SizedBox(height: metrics.gap),
              Expanded(child: Center(child: text))])
          : Row(children: [portrait, SizedBox(width: metrics.gap), Expanded(child: text)]),
    );
  }

  Widget gameFavouriteButton(Game game, {required Widget child}) {
    final favourite = favourites.contains(game.id);
    return ControllerFocusTarget(
      child: Tooltip(
      message: favourite ? 'Remove favourite' : 'Add favourite',
      child: InkWell(
        key: const ValueKey('game-detail-favourite'),
        focusNode: _portraitFocus,
        autofocus: ControllerNavigation.activeOf(context),
        borderRadius: BorderRadius.circular(8),
        onTap: () => toggleFavorite(game),
        child: Stack(fit: StackFit.expand, children: [
          child,
          PositionedDirectional(
            top: 3,
            end: 3,
            child: ExcludeSemantics(child: DecoratedBox(
              decoration: const BoxDecoration(color: artworkControl, shape: BoxShape.circle),
              child: SizedBox.square(dimension: 24, child: Icon(
                favourite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                color: favourite ? const Color(0xffff5252) : Colors.white,
                size: 15,
              )),
            )),
          ),
        ]),
      ),
    ));
  }

  Widget originDetailStatus(GameDetailMetrics metrics, String text, {
    bool error = false, bool connecting = false, bool centered = false,
    String? actionLabel, VoidCallback? action,
  }) {
    final indicator = error ? Theme.of(context).colorScheme.error
        : connecting ? EchoColors.of(context).accent : status == 'Online' ? EchoColors.of(context).green : EchoColors.of(context).secondaryText;
    return SizedBox(
      key: const ValueKey('game-detail-origin-row'),
      height: centered ? null : metrics.originHeight,
      child: Row(
        mainAxisSize: centered ? MainAxisSize.min : MainAxisSize.max,
        children: [
        Padding(
          padding: EdgeInsetsDirectional.only(end: metrics.gap / 2),
          child: ExcludeSemantics(child: Icon(Icons.circle, size: 6, color: indicator)),
        ),
        Flexible(fit: centered ? FlexFit.loose : FlexFit.tight,
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: metrics.small.copyWith(color: error ? indicator : EchoColors.of(context).secondaryText),
            strutStyle: centered ? GameDetailMetrics.strut(metrics.small) : null)),

        if (actionLabel != null)
          InkWell(
            onTap: action,
            child: Padding(
              padding: EdgeInsetsDirectional.only(start: metrics.gap),
              child: Center(child: Text(actionLabel, style: metrics.small.copyWith(color: EchoColors.of(context).accent))),
            ),
          ),
      ]),
    );
  }

  Widget gameDetailStatus(Game game, GameDetailMetrics metrics, {bool centered = false}) {
    final live = runningOriginGame?.id == game.id;
    final pending = launching?.id == game.id;
    final disconnected = live && (demo ? demoDisconnected : !_hostOnline);
    final failure = launchErrorGameId == game.id ? launchError : null;
    final offline = !demo && embeddedStreaming && !_hostOnline;
    final notice = (offline ? originError : failure) ?? (live ? demoCloseError ?? originError : null) ??
        (disconnected ? 'Connection interrupted' : null);
    final pcName = _selectedPc?.name ?? library?.hostName ?? 'PC';
    final originStatus = demo
        ? 'Demo Host · ${status == 'Sleeping' ? 'Offline' : status}'
        : pending
            ? status
            : centered ? '$pcName · ${_hostOnline ? 'Online' : 'Offline'}'
            : offline ? 'Host · Offline'
            : status == 'Online' ? 'Host online' : 'Host · $status';
    final supplementalAction = disconnected && demo && !pending ? 'Close game' : null;
    return originDetailStatus(metrics, notice ?? originStatus,
      error: notice != null,
      connecting: pending,
      centered: centered,
      actionLabel: supplementalAction,
      action: supplementalAction == null ? null : () => unawaited(closeDemoGame()),
    );
  }

  Widget androidGameActions(Game game, GameDetailMetrics metrics, {bool showStatus = true}) {
    final running = runningOriginGame;
    final pending = launching?.id == game.id;
    final live = running?.id == game.id && !pending;
    final switching = running != null && running.id != game.id;
    final closing = live && (closingDemoGame || _closingHostGame);
    final disconnected = live && (demo ? demoDisconnected : !_hostOnline);
    final hostNeedsWake = !demo && embeddedStreaming && !_hostOnline;
    final wakeLabel = _hostOperation != null ? 'Connecting…'
        : _hostWakeCountdownLabel ?? 'Wake up PC';
    final failure = launchErrorGameId == game.id ? launchError : null;
    final waking = pending && !cancelled && (_hostOperation == _HostOperation.waking ||
        demo && launchStep == 0 && status == 'Waking Host');
    final connecting = pending && !cancelled && !waking && (demo
        ? launchStep < 2
        : _hostOperation != null || status == 'Connecting stream');
    final label = closing ? 'Closing game\u2026'
        : pending ? cancelled ? 'Cancelling…' : waking ? (demo ? 'Waking PC…' : 'Waking host…') : connecting ? 'Connecting…'
            : status == 'Waiting for game' ? 'Waiting for game…' : 'Launching…'
        : hostNeedsWake ? wakeLabel
        : switching ? 'Switch game'
        : disconnected ? 'Reconnect'
        : live ? 'Close game'
        : failure != null ? 'Retry' : 'Launch';
    final VoidCallback? action = pending || busy || closingDemoGame || _closingHostGame
        ? null
        : hostNeedsWake ? (_canRequestHostWake ? () => unawaited(_requestHostWake()) : null)
        : disconnected ? toggleDemoConnection
        : live ? () => unawaited(demo ? closeDemoGame() : _requestCloseGame(game))
        : () => unawaited(play(game));

    return Column(children: [
      if (showStatus) gameDetailStatus(game, metrics),
      SizedBox(
        height: metrics.controlHeight,
        child: Opacity(
          opacity: _gameSwitch != null && !MediaQuery.disableAnimationsOf(context) ? 0 : 1,
          child: GameLaunchButton(
            key: const ValueKey('game-launch-button'),
            label: label,
            onPressed: action,
            surfaceKey: _gameActionSurface,
            retainFocus: pending || closing,
            luminous: !live && (!hostNeedsWake || action != null),
            loading: closing || pending && !switching && _gameSwitch == null && !cancelled,
            amber: waking,
            active: materialsActive && !demoFullscreen && !settingsOpen && initialLaunchPhase == null,
            closingAction: closing || live && !disconnected,
            compactStyle: metrics.action,
            visibleHeight: metrics.buttonHeight,
            leading: hostNeedsWake && !pending ? Icons.power_settings_new
                : label == 'Launch' || label == 'Switch game' ? Icons.play_arrow_rounded : null,
          ),
        ),
      ),
    ]);
  }

  Game? get runningOriginGame {
    if (demo) return demoSession;
    final session = _knownHostGame ?? nativeOriginSession;
    if (session == null || session.hostUuid != selectedOrigin) return null;
    return games.where(session.matches).firstOrNull ?? _lastKnownGame ??
      Game('${session.hostUuid}:${session.appUuid ?? session.appId}', 'Running game', session.appUuid, null,
          nativeId: session.appId);
  }

  Future<void> resumeOriginGame(Game game, {bool fromHost = false}) async {
    if (runningOriginGame?.id != game.id || busy || _closingHostGame ||
        closingDemoGame || _resumingHostGame || (demo ? demoDisconnected : !_hostOnline)) return;
    if (!demo && embeddedStreaming && androidLayout && _inlinePlayer) {
      if (selectedOrigin == null) return;
      setState(() {
        _prepareResumedDetails(game);
        _hostExpanded = false;
        originError = null;
      });
      if (_liveGame?.id == game.id && _embeddedPlayer.firstFrame) {
        openInlineFullscreen();
        return;
      }
      setState(() {
        cancelled = false;
        busy = true;
        launching = game;
        status = 'Connecting stream';
      });
      try {
        final format = await effectiveStreamFormat(game);
        if (mounted && !cancelled) {
          await _startEmbeddedGame(game, selectedOrigin!, format, resumeOnly: true);
        }
      } catch (error) {
        if (mounted && !cancelled) {
          setState(() => showLaunchError(game, _embeddedFailure(error)));
        }
      } finally {
        if (mounted) {
          setState(() {
            launching = null;
            busy = false;
            initialLaunchPhase = null;
            initialLaunchBounds = null;
            if (cancelled) status = _hostOnline ? 'Online' : 'Offline';
          });
        }
      }
      return;
    }
    final source = fromHost && androidLayout
        ? artworkBounds(_hostPanelKey, launchViewportKey) : null;
    final morph = source != null;
    final returnToDetails = fromHost && androidLayout;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final session = _knownHostGame ?? nativeOriginSession;
    final original = library;
    if (!demo && session == null) return;

    if (!morph && _hostExpanded) _toggleHost();
    if (morph) {
      final viewport = launchViewportKey.currentContext?.findRenderObject();
      if (viewport is RenderBox && ControllerNavigation.activeOf(context)) {
        _hostResumeFocus = _hostPanel.currentState?.resumeFocusBounds(viewport);
      }
      _cancelLibraryMove();
      FocusManager.instance.primaryFocus?.unfocus();
      _resumeAnimation.value = 0;
    }
    setState(() {
      _resumingHostGame = true;
      _hostResumeOrigin = source;
      originError = null;
    });

    // Prepare the stream and expand in parallel. A separate Android Activity
    // can take the foreground only once the Flutter cover has been painted.
    final cover = morph ? _coverHostResume(reduceMotion) : Future<void>.value();
    var succeeded = false;
    var failed = false;
    try {
      if (demo) {
        await cover;
        if (!mounted) return;
        if (demoSession?.id != game.id || demoDisconnected) throw StateError("Couldn't resume");
        if (morph) {
          final ready = _resumeVideoPaint = Completer<void>();
          if (!demoMotion.isAnimating) demoMotion.repeat();
          setState(() {
            _prepareResumedDetails(game);
            demoFullscreen = true;
          });
          await ready.future;
        } else if (androidLayout) {
          if (returnToDetails) setState(() => _prepareResumedDetails(game));
          openInlineFullscreen();
        } else {
          openDemoFullscreen(null);
        }
        succeeded = true;
        return;
      }
      final native = session!;
      if (!morph || await resumeNativeOriginSession(native, checkOnly: true)) {
        await cover;
        if (!mounted || selectedOrigin != native.hostUuid) return;
        _nativeResumeHandoff = returnToDetails;
        if (await resumeNativeOriginSession(native, seamlessHandoff: returnToDetails)) {
          succeeded = true;
          return;
        }
        _nativeResumeHandoff = false;
        _nativeResumeReturned = false;
      }
      final confirmed = await probeOrigin(native.hostUuid);
      if (!mounted || selectedOrigin != native.hostUuid) return;
      if (confirmed == null || !confirmed.matches(game)) throw StateError('Game is no longer running');
      setState(() => _setKnownGame(confirmed));
      if (original == null) throw StateError('Library unavailable');
      final quality = await effectiveStreamFormat(game);
      await cover;
      if (!mounted || selectedOrigin != native.hostUuid) return;
      _nativeResumeHandoff = returnToDetails;
      final connected = await launchStream(settings, original, game,
        resolution: (quality.width, quality.height),
        useCameraCutout: resolutionSettings.useCameraCutout,
        cameraCutoutProfiles: resolutionSettings.activePosture == null ? null : (
          resolutionSettings.cameraCutoutFor(DisplayPosture.folded),
          resolutionSettings.cameraCutoutFor(DisplayPosture.unfolded),
        ),
        reduceMotion: reduceMotion,
        cinematicLaunch: morph, hostResume: morph, resumeOnly: true, embeddedClient: true,
      );
      if (!connected) throw StateError("Couldn't resume");
      succeeded = true;
    } catch (_) {
      failed = true;
    } finally {
      // The screen can be disposed while an Android Activity owns the window.
      if (mounted) {
        if (morph && (!demo || !succeeded)) unawaited(setPlayerFullscreen(false));
        if (morph && !succeeded) {
          try {
            if (!materialsActive) await (_resumeForeground ??= Completer<void>()).future;
            if (mounted && reduceMotion) {
              _resumeAnimation.value = 0;
            } else if (mounted) {
              await _resumeAnimation.reverse().orCancel;
            }
          } on TickerCanceled {
            // The screen was disposed during recovery.
          }
        }
        if (mounted) {
          final nativeReturn = succeeded && !demo && returnToDetails;
          final alreadyReturned = _nativeResumeReturned;
          setState(() {
            _nativeResumeHandoff = false;
            _nativeResumeReturned = false;
            if (nativeReturn) {
              _prepareResumedDetails(game);
              _nativeResumeFullscreen = !reduceMotion;
            }
            _hostResumeOrigin = null;
            _hostResumeFocus = null;
            _resumeVideoPaint = null;
            _resumingHostGame = false;
            if (succeeded && morph) _hostExpanded = false;
            if (failed && (demo || selectedOrigin == session?.hostUuid)) {
              originError = "Couldn't resume";
              if (detailGameId == game.id) showLaunchError(game, "Couldn't resume");
            }
          });
          if (nativeReturn) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              if (alreadyReturned) _finishNativeResumeReturn();
              if (reduceMotion) _restoreInlineGameFocus();
            });
          }
          if (morph && !succeeded) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || !ControllerNavigation.activeOf(context)) return;
              if (_hostExpanded) {
                _hostPanel.currentState?.restoreResumeFocus();
              } else {
                final focus = _focusBeforeHost;
                if (focus?.context != null && focus!.canRequestFocus) focus.requestFocus();
              }
            });
          }
        }
      }
    }
  }

  // Install the inline destination behind fullscreen before the user backs out.
  // Start at the settled game-page geometry, skipping the library cover motion.
  void _prepareResumedDetails(Game game) {
    unawaited(catalog.loadGame(game));
    returnFocus = gameCardFocus(game.id);
    detailGameId = game.id;
    _detailGameSnapshot = game;
    detailFromCompactSearch = false;
    _detailUsesLandscapeArtwork = false;
    detailQuality = null;
    gamePageSource = null;
    gamePageDestination = null;
    gamePageAnimation.value = 1;
  }

  void _finishNativeResumeReturn() {
    if (!_nativeResumeFullscreen) return;
    setState(() {
      _nativeResumeFullscreen = false;
      _minimizingGame = !MediaQuery.disableAnimationsOf(context);
    });
    if (!_minimizingGame) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _restoreInlineGameFocus();
      });
    }
  }

  Future<void> _coverHostResume(bool reduced) async {
    Future<void>? immersive;
    void extendIntoSystemBars() {
      if (_resumeAnimation.value < .85 || immersive != null || !mounted) return;
      // Start the window inset change once most of the display is covered.
      // The remaining cover animation can retarget while the insets update.
      immersive = setPlayerFullscreen(true);
    }

    _resumeAnimation.addListener(extendIntoSystemBars);
    try {
      if (reduced) {
        _resumeAnimation.value = 1;
      } else {
        await _resumeAnimation.forward().orCancel;
      }
      if (!mounted) return;
      await immersive;
      if (!mounted) return;
      await WidgetsBinding.instance.endOfFrame;
    } on TickerCanceled {
      // A failed operation can reverse the cover while it is still expanding.
    } finally {
      if (mounted) _resumeAnimation.removeListener(extendIntoSystemBars);
    }
  }

  Future<bool> _requestCloseGame(Game game) async {
    if (_closingHostGame || closingDemoGame || _resumingHostGame || runningOriginGame?.id != game.id) return false;
    return _closeRunningGame();
  }

  Future<bool> _closeRunningGame() async {
    if (demo) {
      final expanded = _hostExpanded;
      final success = await closeDemoGame();
      if (mounted && success && expanded) setState(() { _hostExpanded = true; status = 'Online'; });
      return success;
    }
    final session = _knownHostGame ?? nativeOriginSession;
    if (session == null || _closingHostGame || !_hostOnline) return false;
    final preview = _liveGame;
    final previewId = preview != null && session.matches(preview) ? preview.id : null;
    final animate = androidLayout && !MediaQuery.disableAnimationsOf(context);
    setState(() {
      _closingHostGame = true;
      originError = null;
      _closePreviewGameId = previewId;
    });
    if (previewId != null) _embeddedPlayer.inputMode('preview');
    final feedback = previewId == null && animate && detailGameId != null
        ? Future<void>.delayed(const Duration(milliseconds: 300))
        : Future<void>.value();
    try {
      if (previewId != null) {
        if (animate && detailGameId == previewId) {
          await _closeVideoCurtain.animateTo(1, duration: const Duration(milliseconds: 260),
              curve: Curves.easeInOut).orCancel;
        } else {
          _closeVideoCurtain.value = 1;
        }
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted || selectedOrigin != session.hostUuid) return false;
      }
      await closeOriginGame(session);
      if (mounted && previewId != null) {
        _closeVideoCurtain.value = 1;
        await WidgetsBinding.instance.endOfFrame;
      }
      if (_liveGame != null) await _embeddedPlayer.stop();
      await feedback;
      if (!mounted || selectedOrigin != session.hostUuid) return false;
      setState(() {
        _setKnownGame(null);
        nativeOriginSession = null;
        _liveGame = null;
        _liveFormat = null;
      });
      if (previewId != null && animate && detailGameId == previewId) {
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted) return false;
        await _closeVideoCurtain.animateBack(0, duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut).orCancel;
      }
      if (mounted && previewId != null) {
        setState(() => _closePreviewGameId = null);
        _closeVideoCurtain.value = 0;
      }
      return true;
    } on TickerCanceled {
      return false;
    } on PlatformException catch (error) {
      await feedback;
      if (mounted && selectedOrigin == session.hostUuid) {
        setState(() {
          originError = error.message ?? "Couldn't close game";
        });
      }
      return false;
    } catch (_) {
      await feedback;
      if (mounted && selectedOrigin == session.hostUuid) setState(() {
        originError = "Couldn't close game";
      });
      return false;
    } finally {
      if (mounted) setState(() {
        _closingHostGame = false;
        if (_embeddedPlayer.texture == null && _embeddedPlayer.failure != null) {
          _liveGame = null;
          _liveFormat = null;
          _closePreviewGameId = null;
        }
      });
      if (mounted && _closePreviewGameId == previewId && previewId != null) {
        setState(() => _closePreviewGameId = null);
        _closeVideoCurtain.value = 0;
      }
    }
  }

  Future<void> animateInitialLaunch(_InitialLaunchPhase phase, Duration duration) async {
    initialLaunchAnimation.value = 0;
    setState(() => initialLaunchPhase = phase);
    await initialLaunchAnimation.animateTo(1, duration: duration, curve: Curves.easeInOut).orCancel;
  }

  String _embeddedFailure(Object error) => switch (error) {
    PlatformException(:final message) => message ?? 'Could not start the stream.',
    StateError(:final message) => message,
    _ => 'Could not start the stream.',
  };

  void _configureEmbeddedPlayer() {
    unawaited(_embeddedPlayer.isAvailable().then((available) {
      if (mounted && available) setState(() => _inlinePlayer = true);
    }));
    _embeddedPlayer.addListener(() {
      if (!mounted) return;
      if (!demo && demoFullscreen && _embeddedPlayer.texture != null) {
        if (_playerFocusBlocked) {
          _embeddedPlayer.inputMode('blocked');
          _demoControlsOpen = false;
          _playerKeyboardFocused = false;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _playerFocusBlocked && _embeddedPlayer.showFocusPrompt &&
                _refocusGameFocus.context != null) {
              _refocusGameFocus.requestFocus();
            }
          });
        } else {
          _embeddedPlayer.inputMode(_demoControlsOpen || _playerKeyboardFocused ? 'overlay' : 'gameplay');
        }
      }
      if (!_playerFocusBlocked) _refocusDenied = false;
      setState(() {});
    });
    _embeddedPlayer.onOverlayShortcut = _toggleDemoControls;
    _embeddedPlayer.onControllerMouseExit = () {
      if (mounted && !_demoControlsOpen) _toggleDemoControls();
    };
    _embeddedPlayer.onKeyboardShortcut = () {
      if (mounted && demoFullscreen && !demo) _playerKeyboard.value++;
    };
    _embeddedPlayer.onDisconnected = () {
      if (!mounted || demo || launching != null || _closingHostGame) return;
      final game = _liveGame;
      if (demoFullscreen) minimizeDemoSession(animatePreview: false);
      setState(() {
        _liveGame = null;
        _liveFormat = null;
        _closePreviewGameId = null;
        _closeVideoCurtain.value = 0;
      });
      final uuid = selectedOrigin;
      if (game != null && uuid != null) unawaited(_reconcileStreamEnd(game, uuid));
    };
  }

  Future<void> _reconcileStreamEnd(Game game, String uuid) async {
    final ended = (epoch: _hostEpoch, revision: _embeddedPlayer.revision, uuid: uuid, game: game);
    _endedStream = ended;
    final failure = _embeddedPlayer.failure ?? 'The stream disconnected.';
    bool current() => _hostCurrent(ended.epoch, uuid) && _endedStream == ended &&
        ended.revision == _embeddedPlayer.revision && launching == null && !_closingHostGame;

    // Steam can still report the process as running just after its window closes.
    for (final delay in [0, 400, 1000, 1600, 2000]) {
      if (delay > 0) await Future<void>.delayed(Duration(milliseconds: delay));
      if (!current()) return;
      try {
        final running = await probeOrigin(uuid).timeout(const Duration(seconds: 2));
        if (!current()) return;
        if (running == null || !running.matches(game)) {
          setState(() => _setKnownGame(running));
          return;
        }
      } catch (_) {
        // Without confirmation from the host, keep the session available to resume.
      }
    }
    if (current()) setState(() => showLaunchError(game, failure));
  }

  Future<void> _startEmbeddedGame(Game game, String hostUuid, StreamFormat format,
      {bool resumeOnly = false}) async {
    setState(() {
      _endedStream = null;
      _refocusingGame = false;
      _refocusDenied = false;
      _liveGame = game;
      _liveFormat = format;
      _closePreviewGameId = null;
      _closeVideoCurtain.value = 0;
      _showStartupPromptHint = false;
      status = 'Connecting stream';
      launchError = null;
      launchErrorGameId = null;
    });
    var keepStream = false;
    try {
      await _embeddedPlayer.start(game, hostUuid, gameProfileId(hostUuid, game.id),
          format.width, format.height, resumeOnly: resumeOnly,
          emulateDualShock4: ControllerNavigation.layoutOf(context) == ControllerLayout.playStation,
          invertFaceButtons: ControllerNavigation.effectiveLayoutOf(context) == ControllerLayout.nintendo &&
              ControllerNavigation.invertSwitchButtonsOf(context));
      final startup = Stopwatch()..start();
      var ready = false;
      while (mounted && !cancelled && selectedOrigin == hostUuid &&
          startup.elapsed < const Duration(minutes: 2)) {
        final failure = _embeddedPlayer.failure;
        if (failure != null) throw StateError(failure);
        final showHint = startup.elapsed >= const Duration(seconds: 8);
        if ((_embeddedPlayer.firstFrame || showHint) &&
            (status != 'Waiting for game' || _showStartupPromptHint != showHint)) {
          setState(() {
            status = 'Waiting for game';
            _showStartupPromptHint = showHint;
          });
        }
        if (_embeddedPlayer.firstFrame && await _embeddedPlayer.gameReady()) {
          ready = true;
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 400));
      }
      if (!mounted || cancelled || selectedOrigin != hostUuid) return;
      if (!ready || !_embeddedPlayer.firstFrame) {
        throw StateError(_embeddedPlayer.failure ?? 'The game did not finish starting. Check Steam or Windows for a prompt on the PC.');
      }
      final covered = await coverInitialLaunch(game);
      if (!mounted || cancelled || !_embeddedPlayer.firstFrame) return;
      FocusManager.instance.primaryFocus?.unfocus();
      await setPlayerFullscreen(true);
      if (!mounted || cancelled || !_embeddedPlayer.firstFrame) return;
      final painted = covered ? Completer<void>() : null;
      fullscreenVideoPaint = painted;
      setState(() {
        _demoControlsOpen = false;
        demoFullscreen = true;
        status = 'Online';
        if (game.nativeId case final id?) {
          _setKnownGame(NativeOriginSession(hostUuid, id, game.uuid));
        }
        recordPlay(game);
      });
      _embeddedPlayer.inputMode(_playerFocusBlocked ? 'blocked' : 'gameplay');
      if (painted != null) {
        await painted.future.timeout(const Duration(seconds: 2), onTimeout: () {});
        fullscreenVideoPaint = null;
        if (!mounted || cancelled || !_embeddedPlayer.firstFrame) return;
        await animateInitialLaunch(_InitialLaunchPhase.reveal, const Duration(milliseconds: 500));
      }
      keepStream = !cancelled && _embeddedPlayer.firstFrame;
    } finally {
      if (!keepStream) {
        await _embeddedPlayer.stop();
        if (mounted) {
          if (demoFullscreen) await setPlayerFullscreen(false);
          if (mounted) setState(() {
            _liveGame = null;
            _liveFormat = null;
            demoFullscreen = false;
          });
        }
      }
    }
  }

  Future<bool> coverInitialLaunch(Game game, {bool coverWithoutMotion = false}) async {
    if (!androidLayout || detailGameId != game.id) return false;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion && !coverWithoutMotion) return false;
    final source = artworkBounds(inlineArtworkKey, launchViewportKey);
    initialLaunchBounds = source;
    if (!reduceMotion && source != null) {
      await animateInitialLaunch(_InitialLaunchPhase.fade, const Duration(milliseconds: 500));
      await animateInitialLaunch(_InitialLaunchPhase.expand, const Duration(milliseconds: 400));
    } else if (!coverWithoutMotion) {
      return false;
    }
    if (!mounted || cancelled) return false;
    setState(() => initialLaunchPhase = _InitialLaunchPhase.covered);
    await WidgetsBinding.instance.endOfFrame;
    return mounted && !cancelled;
  }

  Future<void> openInitialDemoFullscreen(Game game, StreamFormat? format) async {
    final covered = await coverInitialLaunch(game);
    if (!mounted || cancelled) return;
    if (!covered) {
      setState(() {
        demoSession = game;
        demoSessionFormat = format;
      });
      openInlineFullscreen();
      return;
    }
    await setPlayerFullscreen(true);
    if (!mounted) return;
    if (cancelled) {
      await setPlayerFullscreen(false);
      return;
    }
    final ready = Completer<void>();
    fullscreenVideoPaint = ready;
    setState(() {
      demoSession = game;
      demoSessionFormat = format;
      demoFullscreen = true;
    });
    await ready.future;
    fullscreenVideoPaint = null;
    if (!mounted || cancelled) return;
    if (!demoMotion.isAnimating) demoMotion.repeat();
    await animateInitialLaunch(_InitialLaunchPhase.reveal, const Duration(milliseconds: 500));
  }

  Widget initialLaunchCover(_InitialLaunchPhase phase) => Positioned.fill(
    child: Actions(
      actions: <Type, Action<Intent>>{
        DismissIntent: CallbackAction<DismissIntent>(onInvoke: (_) { closeLaunch(); return null; }),
      },
      child: Focus(autofocus: true, child: BlockSemantics(
      child: AbsorbPointer(
        child: LayoutBuilder(builder: (context, constraints) {
          final display = Offset.zero & constraints.biggest;
          final inline = phase == _InitialLaunchPhase.fade || phase == _InitialLaunchPhase.expand;
          final currentArtwork = inline ? artworkBounds(inlineArtworkKey, launchViewportKey) : null;
          final source = (currentArtwork ?? initialLaunchBounds)?.intersect(display) ?? display;
          return AnimatedBuilder(
            animation: initialLaunchAnimation,
            builder: (context, _) {
              final t = initialLaunchAnimation.value;
              final bounds = switch (phase) {
                _InitialLaunchPhase.fade => source,
                _InitialLaunchPhase.expand => Rect.lerp(source, display, t)!,
                _ => display,
              };
              final alpha = switch (phase) {
                _InitialLaunchPhase.fade => t,
                _InitialLaunchPhase.reveal => 1 - t,
                _ => 1.0,
              };
              return Stack(children: [
                Positioned.fromRect(
                  rect: bounds,
                  child: ColoredBox(
                    key: const ValueKey('initial-launch-cover'),
                    color: Colors.black.withValues(alpha: alpha),
                  ),
                ),
              ]);
            },
          );
        }),
      ),
    ))),
  );

  void openInlineFullscreen() {
    final active = demo ? demoSession : _liveGame;
    if (active == null || (detailGameId != null && active.id != detailGameId) ||
        (demo ? demoDisconnected : !_embeddedPlayer.firstFrame)) return;
    _inlineFocusBeforeFullscreen = ControllerNavigation.activeOf(context)
        ? FocusManager.instance.primaryFocus : null;
    FocusManager.instance.primaryFocus?.unfocus();
    if (demo && !demoMotion.isAnimating) demoMotion.repeat();
    setState(() {
      demoFullscreen = true;
      if (!demo) {
        _closePreviewGameId = null;
        _closeVideoCurtain.value = 0;
      }
    });
    if (!demo) _embeddedPlayer.inputMode(_playerFocusBlocked ? 'blocked' : 'gameplay');
    unawaited(setPlayerFullscreen(true));
  }

  Future<void> setPlayerFullscreen(bool fullscreen) async {
    if (!androidLayout) return;
    try {
      await const MethodChannel('echostream/stream').invokeMethod<void>(
        'setPlayerFullscreen', {
          'fullscreen': fullscreen,
          if (fullscreen && resolutionSettings.useCameraCutout) 'useCameraCutout': true,
        },
      );
    } on MissingPluginException {
      // The offline widget tests and development launcher have no native window.
    } on PlatformException {
      // Keep playback accessible if the system rejects a window change.
    }
  }

  Future<bool> closeDemoGame({bool keepHostAwake = false}) async {
    final active = demoSession;
    if (active == null || closingDemoGame) return false;
    setState(() {
      closingDemoGame = true;
      demoCloseError = null;
    });
    await Future<void>.delayed(const Duration(milliseconds: 240));
    if (!mounted || demoSession != active) return false;
    if (demoCloseFails) {
      setState(() {
        demoCloseFails = false;
        closingDemoGame = false;
        demoCloseError = 'Could not confirm the game closed. Try again.';
      });
      return false;
    }
    endDemoSession(keepHostAwake: keepHostAwake);
    return true;
  }

  Widget demoSessionMenu() => PopupMenuButton<String>(
    tooltip: 'Demo session controls',
    icon: const Icon(Icons.more_vert),
    style: IconButton.styleFrom(backgroundColor: EchoColors.of(context).ink),
    onSelected: (choice) {
      if (choice == 'end') {
        endDemoSession();
      } else {
        toggleDemoConnection();
      }
    },
    itemBuilder: (_) => [
      PopupMenuItem(value: 'connection', child: Text(demoDisconnected ? 'Reconnect' : 'Simulate disconnect')),
      const PopupMenuItem(value: 'end', child: Text('End stream')),
    ],
  );

  void closeLaunch() {
    if (cancelled) return;
    if (_hostOperation != null && !demo) _cancelHostOperation();
    setState(() { cancelled = true; status = 'Cancelling'; });
    if (!demo && launching != null) {
      unawaited(_embeddedPlayer.stop().catchError((Object _) {}));
    }
    initialLaunchAnimation.stop();
    final ready = fullscreenVideoPaint;
    if (ready != null && !ready.isCompleted) ready.complete();
  }

  void openDemoFullscreen(GlobalKey? sourceKey) {
    if (demoSession == null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final source = artworkBounds(sourceKey, desktopViewportKey);
    final resuming = sourceKey == previewArtworkKey;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : resuming ? androidExpandDuration(context) : demoLaunchDuration;
    if (duration == Duration.zero || source == null) {
      cinematic.value = 1;
    } else {
      cinematic.value = 0;
      unawaited(cinematic.animateTo(1, duration: duration).then((_) {
        if (mounted && cinematicFromPreview) setState(() => cinematicFromPreview = false);
      }));
    }
    if (duration != Duration.zero && !demoDisconnected && !demoMotion.isAnimating) {
      demoMotion.repeat();
    }
    setState(() {
      cinematicSource = source;
      cinematicFromPreview = resuming && duration != Duration.zero && source != null;
      demoFullscreen = true;
    });
  }

  void resetDemoSession() {
    demoSession = null;
    demoSessionFormat = null;
    cinematicSource = null;
    cinematicFromPreview = false;
    demoFullscreen = false;
    _demoControlsOpen = false;
    _minimizingGame = false;
    _inlineFocusBeforeFullscreen = null;
    demoDisconnected = false;
    demoCloseFails = false;
    closingDemoGame = false;
    demoCloseError = null;
  }

  void endDemoSession({bool keepHostAwake = false}) {
    if (demoFullscreen) unawaited(setPlayerFullscreen(false));
    demoMotion.stop();
    setState(() {
      resetDemoSession();
      status = demoAutoSleep && !keepHostAwake ? 'Sleeping' : 'Online';
      page = EchoPage.library;
    });
  }

  void _restoreInlineGameFocus() {
    final previous = _inlineFocusBeforeFullscreen;
    _inlineFocusBeforeFullscreen = null;
    if (demoFullscreen || detailGameId == null || !ControllerNavigation.activeOf(context)) return;
    final target = _focusCenter(_inlinePlayerFocus) != null ? _inlinePlayerFocus
        : previous is! FocusScopeNode && _focusCenter(previous) != null
            ? previous! : _portraitFocus;
    if (target.context?.mounted == true && target.canRequestFocus) target.requestFocus();
  }

  void minimizeDemoSession({bool animatePreview = true}) {
    final animate = animatePreview && androidLayout && demoFullscreen && detailGameId != null &&
        !MediaQuery.disableAnimationsOf(context);
    if (demoFullscreen) unawaited(setPlayerFullscreen(false));
    if (!demo) {
      _playerKeyboardFocused = false;
      _embeddedPlayer.inputMode('preview');
    }
    setState(() {
      _minimizingGame = animate;
      cinematicSource = null;
      cinematicFromPreview = false;
      demoFullscreen = false;
      _demoControlsOpen = false;
      page = EchoPage.library;
    });
    if (!animate) WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _restoreInlineGameFocus();
    });
  }

  void toggleDemoConnection() {
    setState(() => demoDisconnected = !demoDisconnected);
    if (demoDisconnected) {
      demoMotion.stop();
      if (androidLayout && demoFullscreen) minimizeDemoSession();
    } else if (androidLayout || !MediaQuery.disableAnimationsOf(context)) {
      demoMotion.repeat();
    }
  }

  Widget demoPreview({required double height}) {
    final game = demoSession!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: SizedBox(
        height: height,
        child: Material(
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: previewArtworkKey,
            onTap: () => openDemoFullscreen(previewArtworkKey),
            child: Stack(fit: StackFit.expand, children: [
              DemoScene(game: game, motion: demoMotion),
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
                begin: Alignment.bottomCenter, end: Alignment.topCenter,
                colors: [Color(0xd9000000), Color(0x10000000)],
              ))),
              Positioned(left: 14, right: 14, bottom: 10, child: Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(catalog.titleFor(game), overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                  const Text('Live demo preview', style: TextStyle(color: Colors.white70)),
                ])),
                const Tooltip(message: 'Resume fullscreen', child: Icon(Icons.fullscreen)),
              ])),
            ]),
          ),
        ),
      ),
    );
  }

  Widget demoTransition({Widget scene = const SizedBox.expand()}) => DemoPlayerTransition(
    animation: cinematic,
    source: cinematicSource,
    previewScene: cinematicFromPreview && demoFullscreen
        ? DemoScene(game: demoSession!, motion: demoMotion)
        : null,
    player: demoFullscreen ? demoPlayer() : null,
    scene: scene,
  );

  Widget demoPlayer() {
    final game = demoSession!;
    return Material(
      color: Colors.black,
      child: Stack(fit: StackFit.expand, children: [
        DemoScene(game: game, motion: demoMotion),
        if (demoDisconnected)
          const ColoredBox(color: Colors.black87, child: Center(child: Text('Connection interrupted'))),
        Positioned(top: 12, left: 16, right: 16, child: Row(children: [
          Expanded(child: Text('${catalog.titleFor(game)} · Demo session',
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.bold, shadows: [Shadow(blurRadius: 8, color: Colors.black)]))),
          if (!demoDisconnected) IconButton.filledTonal(
            autofocus: true, tooltip: 'Minimize',
            onPressed: minimizeDemoSession, icon: const Icon(Icons.fullscreen_exit)),
          const SizedBox(width: 8),
          demoSessionMenu(),
        ])),
      ]),
    );
  }

  Widget launchOverlay(Game game) => Material(
    color: EchoColors.of(context).ink,
    child: Center(child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(catalog.titleFor(game), style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 12),
        Text(launchStep == 0 ? 'Waking PC…' : 'Connecting…'),
        const SizedBox(height: 16),
        const _HostProgressRing(),
        const SizedBox(height: 12),
        TextButton(autofocus: true, onPressed: cancelled ? null : closeLaunch,
          child: Text(cancelled ? 'Cancelling…' : 'Cancel')),
      ]),
    )),
  );
}

class _LibrarySearchHeader extends SliverPersistentHeaderDelegate {
  const _LibrarySearchHeader({required this.height, required this.child});

  final double height;
  final Widget child;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) =>
      SizedBox(height: height, child: child);

  @override
  bool shouldRebuild(covariant _LibrarySearchHeader oldDelegate) =>
      oldDelegate.height != height || oldDelegate.child != child;
}

class Sidebar extends StatelessWidget {
  final EchoPage selected;
  final bool demo;
  final String status;
  final ValueChanged<EchoPage> onNavigate;
  const Sidebar({super.key, required this.selected, required this.demo, required this.status, required this.onNavigate});
  @override
  Widget build(BuildContext context) => Container(width: 216,
    decoration: BoxDecoration(color: EchoColors.of(context).surface, border: Border(right: BorderSide(color: EchoColors.of(context).edge))),
    padding: const EdgeInsets.all(20),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 42),
      for (int i = 0; i < EchoPage.values.length; i++)
        Padding(padding: const EdgeInsets.only(bottom: 7), child: Material(
          color: selected.index == i ? EchoColors.of(context).raised : Colors.transparent, borderRadius: BorderRadius.circular(10),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            leading: Icon(const [Icons.grid_view_rounded, Icons.favorite_border, Icons.settings_outlined][i], color: selected.index == i ? EchoColors.of(context).accent : EchoColors.of(context).secondaryText),
            title: Text(const ['Library', 'Favourites', 'Settings'][i], style: TextStyle(color: selected.index == i ? EchoColors.of(context).foreground : EchoColors.of(context).secondaryText, fontWeight: selected.index == i ? FontWeight.w700 : FontWeight.w500)),
            onTap: () => onNavigate(EchoPage.values[i]),
          ),
        )),

    ]),
  );
}

Rect _travellingCoverBounds(Rect source, Rect destination, double progress) {
  final liftedCover = Rect.fromCenter(
    center: source.center, width: source.width * 1.06, height: source.height * 1.06,
  );
  const liftEnd = .2;
  return progress <= liftEnd
      ? Rect.lerp(source, liftedCover, progress / liftEnd)!
      : Rect.lerp(liftedCover, destination, (progress - liftEnd) / (1 - liftEnd))!;
}

class _GamePageReveal extends CustomClipper<Rect> {
  const _GamePageReveal(this.bounds);

  final Rect bounds;

  @override
  Rect getClip(Size size) => bounds;

  @override
  bool shouldReclip(_GamePageReveal oldClipper) => bounds != oldClipper.bounds;
}

class GameCard extends StatefulWidget {
  const GameCard({super.key, required this.game, required this.onDetails,
    this.focusNode, this.coverKey, this.onMove, this.occluder,
    this.viewportInsets = EdgeInsets.zero, this.artworkAsset = GameAsset.portrait});

  final Game game;
  final GameAsset artworkAsset;
  final VoidCallback onDetails;
  final FocusNode? focusNode;
  final GlobalKey? coverKey, occluder;
  final bool Function(TraversalDirection)? onMove;
  final EdgeInsets viewportInsets;

  static const _titleStyle = TextStyle(fontSize: 14, height: 1.2, fontWeight: FontWeight.w700);
  static double footerHeight(BuildContext context) =>
      (MediaQuery.textScalerOf(context).scale(14) * 2.4).ceilToDouble() + 12;

  @override
  State<GameCard> createState() => _GameCardState();
}

class _GameCardState extends State<GameCard> with AutomaticKeepAliveClientMixin<GameCard> {
  bool _focused = false;
  @override
  bool get wantKeepAlive => _focused;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Material(
    color: Colors.transparent,
    borderRadius: BorderRadius.circular(8),
    clipBehavior: Clip.antiAlias,
    child: Actions(actions: {
      if (widget.onMove != null)
        ControllerGridMoveIntent: CallbackAction<ControllerGridMoveIntent>(
          onInvoke: (intent) => widget.onMove!(intent.direction)),
    }, child: ControllerFocusTarget(anchor: widget.coverKey, occluder: widget.occluder, viewportInsets: widget.viewportInsets, child: InkWell(onTap: widget.onDetails, focusNode: widget.focusNode,
      onFocusChange: (focused) {
        _focused = focused;
        updateKeepAlive();
      }, child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: GameCover(key: widget.coverKey, game: widget.game, asset: widget.artworkAsset)),
        SizedBox(height: GameCard.footerHeight(context), child: Padding(
          padding: const EdgeInsets.fromLTRB(2, 6, 2, 6),
          child: Text(CatalogScope.watch(context)?.titleFor(widget.game) ?? widget.game.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: GameCard._titleStyle),
        )),
      ],
    )))),
    );
  }
}

class _HostStatusDot extends StatefulWidget {
  const _HostStatusDot({required this.color, required this.pulsing});
  final Color color;
  final bool pulsing;

  @override
  State<_HostStatusDot> createState() => _HostStatusDotState();
}

class _HostStatusDotState extends State<_HostStatusDot> with SingleTickerProviderStateMixin {
  late final motion = AnimationController(vsync: this, duration: const Duration(milliseconds: 850));

  void _sync() {
    if (widget.pulsing && !MediaQuery.disableAnimationsOf(context)) {
      if (!motion.isAnimating) motion.repeat(reverse: true);
    } else {
      motion.stop();
      motion.value = 1;
    }
  }

  @override
  void didChangeDependencies() { super.didChangeDependencies(); _sync(); }

  @override
  void didUpdateWidget(_HostStatusDot oldWidget) { super.didUpdateWidget(oldWidget); _sync(); }

  @override
  void dispose() { motion.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: motion.drive(Tween(begin: .55, end: 1.0)),
    child: SizedBox.square(dimension: 6,
      child: DecoratedBox(decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle))),
  );
}

class _Tag extends StatelessWidget {
  final String text;
  final IconData icon;
  const _Tag(this.text, {required this.icon});
  @override
  Widget build(BuildContext context) => Container(padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
    decoration: BoxDecoration(color: EchoColors.of(context).raised, borderRadius: BorderRadius.circular(8)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 14, color: EchoColors.of(context).accent), const SizedBox(width: 5),
      Text(text, style: TextStyle(color: EchoColors.of(context).accent, fontSize: 11, letterSpacing: 1, fontWeight: FontWeight.bold)),
    ]));
}

class Panel extends StatelessWidget {
  final Widget child;
  const Panel({super.key, required this.child});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(19), decoration: BoxDecoration(color: EchoColors.of(context).surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: EchoColors.of(context).edge)), child: child);
}
class PanelPage extends StatelessWidget {
  final List<Widget> children;
  const PanelPage({super.key, required this.children});
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 30),
    child: Align(alignment: Alignment.topCenter, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 700),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children))));
}
class SettingsDialog extends StatefulWidget {
  final HostSettings settings;
  const SettingsDialog({super.key, required this.settings});
  @override
  State<SettingsDialog> createState() => _SettingsDialogState();
}
class _SettingsDialogState extends State<SettingsDialog> {
  late final List<TextEditingController> fields;
  String? error;
  @override
  void initState() {
    super.initState();
    final s = widget.settings;
    fields = [s.url, s.token, s.fingerprint, s.mac, s.broadcast, s.desktopExe]
        .map((v) => TextEditingController(text: v)).toList();
  }
  @override
  void dispose() { for (final f in fields) { f.dispose(); } super.dispose(); }
  void save() {
    final s = HostSettings(url: fields[0].text.trim(), token: fields[1].text.trim(),
        fingerprint: fields[2].text.trim(), mac: fields[3].text.trim(),
        broadcast: fields[4].text.trim(), desktopExe: fields[5].text.trim());
    try { s.validate(); Navigator.pop(context, s); }
    catch (e) { setState(() => error = e.toString()); }
  }
  @override
  Widget build(BuildContext context) {
    const labels = ['Host HTTPS URL', 'Access token', 'Certificate fingerprint',
      'Ethernet MAC address', 'LAN broadcast address', 'Desktop streaming client executable'];
    return AlertDialog(title: const Text('Connect Host'), content: SizedBox(width: 470,
      child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Copy your private connection details from EchoStream Host setup.', style: TextStyle(color: EchoColors.of(context).secondaryText)),
        const SizedBox(height: 16),
        for (int i = 0; i < (isDesktopClient ? 6 : 5); i++)
          Padding(padding: const EdgeInsets.only(bottom: 12), child: ControllerTextField(
            controller: fields[i], obscureText: i == 1, autocorrect: false, enableSuggestions: false,
            decoration: InputDecoration(labelText: labels[i]),
          )),
        if (error != null) Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ]))),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: save, child: const Text('Save and sync'))],
    );
  }
}

class ManualOriginDialog extends StatefulWidget {
  const ManualOriginDialog({super.key});
  @override State<ManualOriginDialog> createState() => _ManualOriginDialogState();
}
class _ManualOriginDialogState extends State<ManualOriginDialog> {
  final input = TextEditingController();
  String? error;
  @override void dispose() { input.dispose(); super.dispose(); }
  void submit() {
    try { parseOriginAddress(input.text); Navigator.pop(context, input.text.trim()); }
    catch (_) { setState(() => error = 'Enter a valid host name or IP with optional port.'); }
  }
  @override Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add Host'),
    content: ControllerTextField(controller: input, autofocus: true, autocorrect: false,
      decoration: InputDecoration(labelText: 'IP address or host name', hintText: '192.168.1.50', errorText: error),
      onSubmitted: (_) => submit()),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: submit, child: const Text('Find PC'))],
  );
}

class PairOriginDialog extends StatefulWidget {
  final OriginHost host;
  final String pin;
  const PairOriginDialog({super.key, required this.host, required this.pin});
  @override State<PairOriginDialog> createState() => _PairOriginDialogState();
}
class _PairOriginDialogState extends State<PairOriginDialog> {
  final _password = TextEditingController();
  String? error;
  bool waiting = false, cancelling = false, usingPin = false, passwordBlocked = false;
  int passwordAttempts = 0;
  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> attempt({required bool pin}) async {
    if (waiting || (!pin && (passwordBlocked || _password.text.isEmpty))) return;
    final password = _password.text;
    setState(() {
      usingPin = pin;
      waiting = true;
      error = null;
    });
    _password.clear();
    FocusScope.of(context).unfocus();
    try {
      final host = pin ? await pairOrigin(widget.host.uuid, widget.pin)
          : await pairOriginWithPassword(widget.host.uuid, password);
      if (mounted) Navigator.pop(context, cancelling ? null : host);
    } catch (failure) {
      if (!mounted) return;
      if (cancelling) { Navigator.pop(context); return; }
      setState(() {
        waiting = false;
        if (!pin) {
          passwordAttempts++;
          passwordBlocked = passwordAttempts >= 3 ||
              (failure is PlatformException && failure.code == 'pair_use_pin');
        }
        error = passwordAttempts >= 3 && !pin
            ? 'Password attempts exhausted. Use PIN pairing.'
            : failure is PlatformException ? failure.message ?? 'Pairing failed.' : 'Pairing failed.';
      });
    }
  }
  Future<void> cancel() async {
    if (!waiting) { Navigator.pop(context); return; }
    setState(() => cancelling = true);
    try { await cancelOriginPair(); } catch (_) {}
  }
  @override Widget build(BuildContext context) => PopScope(
    canPop: !waiting,
    onPopInvokedWithResult: (didPop, _) { if (!didPop && !cancelling) unawaited(cancel()); },
    child: AlertDialog(
      title: Text('Pair ${widget.host.name}'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        if (usingPin) ...[
          const Text('Enter this PIN on your PC'),
          const SizedBox(height: 16),
          Text(widget.pin, style: TextStyle(fontSize: 40, letterSpacing: 9, fontWeight: FontWeight.w800, color: EchoColors.of(context).accent)),
          const SizedBox(height: 18),
        ] else if (!passwordBlocked) ...[
          TextField(
            controller: _password,
            enabled: !waiting,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            maxLength: 64,
            decoration: const InputDecoration(labelText: 'Pairing password', counterText: ''),
            onSubmitted: (_) => unawaited(attempt(pin: false)),
          ),
          const SizedBox(height: 12),
        ],
        if (waiting) ...[
          const _HostProgressRing(),
          const SizedBox(height: 10),
          Text(cancelling ? 'Cancelling…' : 'Waiting for confirmation…'),
        ] else if (error != null) Text(error!, style: TextStyle(color: EchoColors.of(context).secondaryText)),
      ]),
      actions: [
        TextButton(onPressed: cancelling && waiting ? null : cancel, child: const Text('Cancel')),
        if (!waiting)
          TextButton(
            autofocus: passwordBlocked || usingPin,
            onPressed: () => unawaited(attempt(pin: true)),
            child: Text(usingPin ? 'Retry PIN' : 'Use PIN'),
          ),
        if (!waiting && !usingPin && !passwordBlocked)
          FilledButton(onPressed: () => unawaited(attempt(pin: false)), child: const Text('Pair')),
      ],
    ));
}

class _HostProgressRing extends StatefulWidget {
  const _HostProgressRing();
  @override
  State<_HostProgressRing> createState() => _HostProgressRingState();
}

class _HostProgressRingState extends State<_HostProgressRing> with SingleTickerProviderStateMixin {
  late final clock = AnimationController(vsync: this, duration: const Duration(milliseconds: 2800));
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      clock.stop();
    } else if (!clock.isAnimating) {
      clock.repeat();
    }
  }
  @override
  void dispose() { clock.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => HostLoadingRing(clock: clock, size: 21);
}

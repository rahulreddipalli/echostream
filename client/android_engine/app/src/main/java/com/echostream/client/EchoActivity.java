package com.echostream.client;

import android.content.Intent;
import android.os.Bundle;
import androidx.annotation.NonNull;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import com.limelight.Game;
import com.limelight.ShortcutTrampoline;
import com.limelight.preferences.EchoSettingsBridge;
import io.flutter.embedding.android.FlutterFragmentActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.EventChannel;
import io.flutter.plugin.common.MethodChannel;

/** EchoStream's Flutter library and the native Artemis activities live in one application. */
public class EchoActivity extends FlutterFragmentActivity {
    private static final String CHANNEL = "echostream/stream";
    private EchoHostBridge origins;
    private EventChannel.EventSink playbackEvents;
    private boolean playerFullscreen;
    private boolean playerCutout;
    private boolean lightStatusIcons, lightNavigationIcons;
    private int navigationCutoutMode;
    private final android.hardware.display.DisplayManager.DisplayListener displayListener =
        new android.hardware.display.DisplayManager.DisplayListener() {
            @Override public void onDisplayAdded(int id) { }
            @Override public void onDisplayRemoved(int id) { }
            @Override public void onDisplayChanged(int id) {
                android.view.Display current = getWindow().getDecorView().getDisplay();
                if (current != null && current.getDisplayId() == id) notifyDisplayGeometry();
            }
        };

    private void notifyDisplayGeometry() {
        if (resolutionEvents != null) resolutionEvents.success(null);
    }
    private EchoControllerNavigation controllerNavigation;
    private EchoEmbeddedStream embeddedStream;

    void resetControllerNavigation() {
        if (controllerNavigation != null) controllerNavigation.reset();
    }

    @Override public boolean dispatchKeyEvent(android.view.KeyEvent event) {
        return (embeddedStream != null && embeddedStream.key(event)) ||
            (controllerNavigation != null && controllerNavigation.key(event)) || super.dispatchKeyEvent(event);
    }

    @Override public boolean dispatchGenericMotionEvent(android.view.MotionEvent event) {
        return (embeddedStream != null && embeddedStream.motion(event)) ||
            (controllerNavigation != null && controllerNavigation.motion(event)) ||
            super.dispatchGenericMotionEvent(event);
    }

    @Override public boolean dispatchTouchEvent(android.view.MotionEvent event) {
        return (embeddedStream != null && embeddedStream.touchpad(event)) || super.dispatchTouchEvent(event);
    }

    private EchoSettingsBridge settingsModel;
    private androidx.window.java.layout.WindowInfoTrackerCallbackAdapter foldTracker;
    private androidx.core.util.Consumer<androidx.window.layout.WindowLayoutInfo> foldListener;
    private EventChannel.EventSink resolutionEvents;
    private Boolean unfolded;
    private boolean foldLayoutReady;

    private java.util.Map<String, Object> resolutionDisplay() {
        java.util.Map<String, Object> info = EchoDisplay.measure(this);
        boolean foldable = getPackageManager().hasSystemFeature("android.hardware.sensor.hinge_angle")
            || getPreferences(0).getBoolean("echo_detected_fold", false);
        if (foldable && foldLayoutReady && unfolded != null)
            info.put("posture", unfolded ? "unfolded" : "folded");
        return info;
    }
    public void invalidateSettingsModel() {
        if (settingsModel != null) settingsModel.invalidate();
    }
    @Override protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        EchoLaunch.applyEnglish(this);
        WindowCompat.setDecorFitsSystemWindows(getWindow(), false);
        if (android.os.Build.VERSION.SDK_INT >= 28)
            navigationCutoutMode = getWindow().getAttributes().layoutInDisplayCutoutMode;
        getSystemService(android.hardware.display.DisplayManager.class)
            .registerDisplayListener(displayListener, new android.os.Handler(getMainLooper()));
        getWindow().setStatusBarColor(android.graphics.Color.TRANSPARENT);
        getWindow().setNavigationBarColor(android.graphics.Color.TRANSPARENT);
        if (android.os.Build.VERSION.SDK_INT >= 29) {
            getWindow().setStatusBarContrastEnforced(false);
            getWindow().setNavigationBarContrastEnforced(false);
        }
        WindowInsetsControllerCompat controller =
            WindowCompat.getInsetsController(getWindow(), getWindow().getDecorView());
        controller.setAppearanceLightStatusBars(false);
        controller.setAppearanceLightNavigationBars(false);
        foldTracker = new androidx.window.java.layout.WindowInfoTrackerCallbackAdapter(
            androidx.window.layout.WindowInfoTracker.getOrCreate(this));
        foldListener = layout -> {
            boolean foldingFeature = EchoDisplay.isUnfolded(layout);
            if (foldingFeature && !getPreferences(0).getBoolean("echo_detected_fold", false))
                getPreferences(0).edit().putBoolean("echo_detected_fold", true).apply();
            foldLayoutReady = true;
            unfolded = foldingFeature;
            notifyDisplayGeometry();
        };
        foldTracker.addWindowLayoutInfoListener(this,
            androidx.core.content.ContextCompat.getMainExecutor(this), foldListener);
    }

    @Override public void onConfigurationChanged(@NonNull android.content.res.Configuration config) {
        super.onConfigurationChanged(config);
        invalidateSettingsModel();
        getWindow().getDecorView().post(this::notifyDisplayGeometry);
    }

    private void applyPlayerFullscreen() {
        EchoDisplay.apply(getWindow(), playerFullscreen,
            playerCutout || (playerFullscreen && EchoDisplay.supportsCutoutFit()), navigationCutoutMode);
        WindowInsetsControllerCompat controller =
            WindowCompat.getInsetsController(getWindow(), getWindow().getDecorView());
        if (playerFullscreen) {
            controller.setAppearanceLightStatusBars(false);
            controller.setAppearanceLightNavigationBars(false);
            controller.setSystemBarsBehavior(
                WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
            controller.hide(WindowInsetsCompat.Type.systemBars());
        } else {
            controller.setAppearanceLightStatusBars(lightStatusIcons);
            controller.setAppearanceLightNavigationBars(lightNavigationIcons);
            controller.setSystemBarsBehavior(WindowInsetsControllerCompat.BEHAVIOR_DEFAULT);
            controller.show(WindowInsetsCompat.Type.systemBars());
        }
    }

    @Override public void onWindowFocusChanged(boolean hasFocus) {
        super.onWindowFocusChanged(hasFocus);
        if (hasFocus && playerFullscreen) applyPlayerFullscreen();
    }

    @Override protected void onResume() {
        super.onResume();
        if (origins != null) origins.resume();
    }
    @Override protected void onPause() {
        if (embeddedStream != null) embeddedStream.pause();
        resetControllerNavigation();
        if (origins != null) origins.pause();
        super.onPause();
    }
    @Override protected void onDestroy() {
        if (embeddedStream != null) embeddedStream.close();
        if (controllerNavigation != null) controllerNavigation.close();
        EchoLaunch.removePlaybackListener(playbackEvents);
        if (foldTracker != null && foldListener != null)
            foldTracker.removeWindowLayoutInfoListener(foldListener);
        resolutionEvents = null;
        getSystemService(android.hardware.display.DisplayManager.class)
            .unregisterDisplayListener(displayListener);
        EchoLaunch.dispose(this);
        if (origins != null) origins.close();
        super.onDestroy();
    }

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine engine) {
        super.configureFlutterEngine(engine);
        controllerNavigation = new EchoControllerNavigation(this, engine.getDartExecutor().getBinaryMessenger());
        origins = new EchoHostBridge(this);
        embeddedStream = new EchoEmbeddedStream(this, origins, engine.getRenderer(),
            engine.getDartExecutor().getBinaryMessenger(),
            engine.getPlatformViewsController().getRegistry());
        settingsModel = new EchoSettingsBridge(this);
        new EventChannel(engine.getDartExecutor().getBinaryMessenger(), "echostream/playback")
            .setStreamHandler(new EventChannel.StreamHandler() {
                @Override public void onListen(Object arguments, EventChannel.EventSink events) {
                    playbackEvents = events;
                    EchoLaunch.addPlaybackListener(events);
                }

                @Override public void onCancel(Object arguments) {
                    EchoLaunch.removePlaybackListener(playbackEvents);
                    playbackEvents = null;
                }
            });
        new EventChannel(engine.getDartExecutor().getBinaryMessenger(), "echostream/resolution-display")
            .setStreamHandler(new EventChannel.StreamHandler() {
                @Override public void onListen(Object arguments, EventChannel.EventSink events) {
                    resolutionEvents = events;
                    events.success(null);
                }
                @Override public void onCancel(Object arguments) { resolutionEvents = null; }
            });
        new MethodChannel(engine.getDartExecutor().getBinaryMessenger(), CHANNEL)
            .setMethodCallHandler((call, result) -> {
                try {
                    if (settingsModel.handle(call, result) || origins.handle(call, result)) return;
                    switch (call.method) {
                        case "isEmbedded":
                            result.success(true);
                            return;
                        case "resolutionDisplay":
                            result.success(resolutionDisplay());
                            return;
                        case "setPlayerFullscreen":
                            boolean fullscreen = Boolean.TRUE.equals(call.argument("fullscreen"));
                            if (fullscreen && !playerFullscreen) {
                                WindowInsetsControllerCompat bars = WindowCompat.getInsetsController(
                                    getWindow(), getWindow().getDecorView());
                                lightStatusIcons = bars.isAppearanceLightStatusBars();
                                lightNavigationIcons = bars.isAppearanceLightNavigationBars();
                            }
                            playerFullscreen = fullscreen;
                            playerCutout = Boolean.TRUE.equals(call.argument("useCameraCutout"));
                            applyPlayerFullscreen();
                            result.success(null);
                            return;
                        case "openArtworkKeyPage":
                            startActivity(new Intent(Intent.ACTION_VIEW, android.net.Uri.parse(
                                "https://www.steamgriddb.com/profile/preferences/api")));
                            result.success(null);
                            return;
                        case "resumeActiveStream":
                            result.success(EchoLaunch.resume(this, call.argument("hostUuid"),
                                call.argument("appId"), call.argument("appUuid"),
                                Boolean.TRUE.equals(call.argument("checkOnly")),
                                Boolean.TRUE.equals(call.argument("seamlessHandoff"))));
                            return;
                        case "launch":
                            String host = call.argument("hostName");
                            String hostUuid = call.argument("hostUuid");
                            String game = call.argument("gameName");
                            String gameUuid = call.argument("gameUuid");
                            if (host == null || host.trim().isEmpty() ||
                                game == null || game.trim().isEmpty()) {
                                result.error("invalid", "Missing host or game name", null);
                                return;
                            }
                            Intent intent = new Intent(this, ShortcutTrampoline.class);
                            intent.putExtra(EchoLaunch.RESUME_ONLY, Boolean.TRUE.equals(call.argument("resumeOnly")));
                            intent.putExtra(EchoLaunch.HOST_RESUME, Boolean.TRUE.equals(call.argument("hostResume")));
                            intent.putExtra(EchoDisplay.USE_CUTOUT,
                                Boolean.TRUE.equals(call.argument("useCameraCutout")));
                            Boolean foldedCutout = call.argument("useCameraCutoutFolded");
                            Boolean unfoldedCutout = call.argument("useCameraCutoutUnfolded");
                            if (foldedCutout != null && unfoldedCutout != null) {
                                intent.putExtra(EchoDisplay.FOLDED_CUTOUT, foldedCutout.booleanValue());
                                intent.putExtra(EchoDisplay.UNFOLDED_CUTOUT, unfoldedCutout.booleanValue());
                            }
                            intent.putExtra("Name", host);
                            intent.putExtra("AppName", game);
                            EchoLaunch.attachArtwork(this, intent, call.argument("artworkPath"),
                                Boolean.TRUE.equals(call.argument("reduceMotion")),
                                Boolean.TRUE.equals(call.argument("cinematicLaunch")));
                            if (hostUuid != null && !hostUuid.trim().isEmpty())
                                intent.putExtra("UUID", hostUuid);
                            if (gameUuid != null && !gameUuid.trim().isEmpty())
                                intent.putExtra("AppUUID", gameUuid);
                            Integer gameId = call.argument("gameId");
                            if (gameId != null && gameId > 0)
                                intent.putExtra(Game.EXTRA_APP_ID, String.valueOf(gameId));
                            Boolean hdr = call.argument("hdr");
                            if (hdr != null) intent.putExtra(Game.EXTRA_APP_HDR, hdr);
                            String profile = call.argument("profile");
                            if (profile != null) {
                                intent.putExtra(com.limelight.preferences.EchoGameProfile.EXTRA, profile);
                                Integer width = call.argument("streamWidth");
                                Integer height = call.argument("streamHeight");
                                if (width != null && height != null) {
                                    String resolution = settingsModel.validateLaunchResolution(profile, width, height);
                                    intent.putExtra(com.limelight.preferences.EchoGameProfile.RESOLUTION, resolution);
                                }
                            }
                            // Release the discovery poller before ShortcutTrampoline takes over.
                            origins.releaseForStream();
                            if (!EchoLaunch.begin(this, intent, result)) return;
                            try {
                                startActivity(intent);
                                if (EchoLaunch.isCinematic(intent)) overridePendingTransition(0, 0);
                            } catch (RuntimeException error) {
                                EchoLaunch.report(intent, "failed", "Could not open the streaming player.");
                            }
                            return;
                        default:
                            result.notImplemented();
                    }
                } catch (IllegalArgumentException e) {
                    result.error("stream_resolution", e.getMessage(), null);
                } catch (Exception e) {
                    result.error("stream_client", "EchoStream could not open the streaming engine: " +
                        e.getClass().getSimpleName(), null);
                }
            });
    }
}

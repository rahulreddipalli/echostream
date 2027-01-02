package com.echostream.client;

import android.content.SharedPreferences;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import androidx.core.content.FileProvider;
import android.hardware.display.DisplayManager;
import android.net.ConnectivityManager;
import android.net.NetworkCapabilities;
import android.net.wifi.WifiInfo;
import android.net.wifi.WifiManager;
import android.os.Build;
import android.os.Handler;
import android.util.AtomicFile;
import android.view.Display;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.Surface;
import android.view.SurfaceHolder;
import android.view.SurfaceView;
import android.view.View;
import android.view.Window;
import android.view.WindowManager;

import androidx.preference.PreferenceManager;
import com.limelight.binding.PlatformBinding;
import com.limelight.binding.audio.AndroidAudioRenderer;
import com.limelight.binding.audio.EchoAudioEvidence;
import com.limelight.binding.input.ControllerHandler;
import com.limelight.binding.input.KeyboardTranslator;
import com.limelight.binding.video.MediaCodecDecoderRenderer;
import com.limelight.binding.video.MediaCodecHelper;
import com.limelight.nvstream.NvConnection;
import com.limelight.nvstream.NvConnectionListener;
import com.limelight.nvstream.StreamConfiguration;
import com.limelight.nvstream.http.NvApp;
import com.limelight.nvstream.input.KeyboardPacket;
import com.limelight.nvstream.jni.MoonBridge;
import com.limelight.preferences.EchoGameProfile;
import com.limelight.preferences.EchoRumbleMode;
import com.limelight.preferences.GlPreferences;
import com.limelight.preferences.PreferenceConfiguration;
import com.limelight.preferences.EchoBenchmarkOptions;
import com.limelight.preferences.EchoSessionOptions;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.plugin.common.StandardMessageCodec;
import io.flutter.plugin.platform.PlatformView;
import io.flutter.plugin.platform.PlatformViewFactory;
import io.flutter.plugin.platform.PlatformViewRegistry;
import io.flutter.view.TextureRegistry;

import com.limelight.binding.video.EchoPerformanceTrace;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.RandomAccessFile;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** Owns a GameStream session and one decoder surface for EchoStream's Flutter player. */
final class EchoEmbeddedStream {
    private final EchoActivity activity;
    private final EchoHostBridge hosts;
    private final TextureRegistry textures;
    private final MethodChannel channel;
    private final Handler main;
    private final ExecutorService network = Executors.newSingleThreadExecutor();
    private final ExecutorService cleanup = Executors.newSingleThreadExecutor();
    private final Map<Integer, BenchmarkSurface> benchmarkSurfaces = new HashMap<>();
    private Session session;
    private boolean stopping;
    private boolean nativeStopFailed;
    private boolean closed;
    private String completedBenchmarkRunId;
    private Map<String, Object> completedBenchmarkReport;
    private MethodChannel.Result awaitingBenchmarkStop;

    EchoEmbeddedStream(EchoActivity activity, EchoHostBridge hosts, TextureRegistry textures,
                       BinaryMessenger messenger, PlatformViewRegistry platformViews) {
        this.activity = activity;
        this.hosts = hosts;
        this.textures = textures;
        main = new Handler(activity.getMainLooper());
        channel = new MethodChannel(messenger, "echostream/embedded_player");
        channel.setMethodCallHandler(this::handle);
        platformViews.registerViewFactory("echostream/benchmark_surface",
                new PlatformViewFactory(StandardMessageCodec.INSTANCE) {
                    @Override public PlatformView create(Context context, int id, Object args) {
                        BenchmarkSurface view = new BenchmarkSurface(context, id);
                        benchmarkSurfaces.put(id, view);
                        return view;
                    }
                });
    }

    private void handle(MethodCall call, MethodChannel.Result result) {
        try {
            switch (call.method) {
                case "available":
                    result.success(true);
                    return;
                case "supportsLiveSurface":
                    result.success(android.os.Build.VERSION.SDK_INT >= 34);
                    return;
                case "start":
                    start(call, result);
                    return;
                case "stop":
                    stop(result);
                    return;
                case "exportBenchmark":
                    exportBenchmark(call.argument("runId"), call.argument("json"), result);
                    return;
                case "benchmarkPresentation":
                    benchmarkPresentation(call.argument("runId"), result);
                    return;
                default:
                    break;
            }
            Session current = session;
            Number id = call.argument("texture");
            if (current == null || id == null || current.id != id.longValue()) {
                result.success(null);
                return;
            }
            switch (call.method) {
                case "gameReady": checkGame(current, result); return;
                case "gameFocus": checkFocus(current, result); return;
                case "inputMode":
                    current.setMode(call.argument("mode"));
                    break;
                case "input":
                    current.sendInput(call);
                    break;
                default:
                    result.notImplemented();
                    return;
            }
            result.success(null);
        } catch (RuntimeException error) {
            result.error("embedded_player", "EchoStream could not prepare the player.", null);
        }
    }

    private void exportBenchmark(String runId, String json, MethodChannel.Result result) {
        network.execute(() -> {
            java.util.ArrayList<Uri> attachments = new java.util.ArrayList<>();
            try {
                java.util.List<File> files = new java.util.ArrayList<>();
                if (json != null && json.length() <= 4_194_304) {
                    File summary = new File(activity.getCacheDir(), "echostream-benchmark.json");
                    try (FileOutputStream output = new FileOutputStream(summary)) {
                        output.write(json.getBytes(StandardCharsets.UTF_8));
                    }
                    files.add(summary);
                } else if (json == null && runId != null && runId.matches("[0-9]{1,19}")) {
                    File directory = activity.getExternalFilesDir("performance");
                    if (directory != null) for (String suffix : new String[]{".csv", "-clock.csv", "-network.csv", "-rx.bin", "-presentation.json"}) {
                        File file = new File(directory, "android-" + runId + suffix);
                        if (file.isFile()) files.add(file);
                    }
                }
                for (File file : files) attachments.add(FileProvider.getUriForFile(activity,
                        activity.getPackageName() + ".fileprovider", file));
            } catch (RuntimeException | IOException ignored) {
                attachments.clear();
            }
            main.post(() -> {
                if (attachments.isEmpty()) {
                    result.error("export", "No benchmark files available", null);
                    return;
                }
                Intent share = new Intent(Intent.ACTION_SEND_MULTIPLE);
                share.setType(json == null ? "*/*" : "application/json");
                share.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
                share.putParcelableArrayListExtra(Intent.EXTRA_STREAM, attachments);
                try {
                    activity.startActivity(Intent.createChooser(share, "Export benchmark"));
                    result.success(null);
                } catch (RuntimeException error) {
                    result.error("export", "No app can receive the benchmark files", null);
                }
            });
        });
    }

    private void benchmarkPresentation(String runId, MethodChannel.Result result) {
        if (runId == null || !runId.equals(completedBenchmarkRunId) || !runId.matches("[0-9]{1,19}")) {
            result.success(null);
            return;
        }
        network.execute(() -> {
            Map<String, Object> report = null;
            File directory = activity.getExternalFilesDir("performance");
            if (directory != null) {
                File path = new File(directory, "android-" + runId + "-presentation.json");
                try (RandomAccessFile file = new RandomAccessFile(path, "r")) {
                    long length = file.length();
                    if (length > 0 && length <= 4_194_304) {
                        byte[] bytes = new byte[(int) length];
                        file.readFully(bytes);
                        JSONObject capture = new JSONObject(new String(bytes, StandardCharsets.UTF_8));
                        if ((capture.optInt("schema") == 1 || capture.optInt("schema") == 2) &&
                                runId.equals(capture.optString("runId"))) {
                            report = new HashMap<>();
                            JSONObject timeline = capture.optJSONObject("timeline");
                            if (timeline != null) report.put("timelineJson", timeline.toString());
                            if (capture.has("sceneAligned")) report.put("sceneAligned", capture.optBoolean("sceneAligned"));
                            for (String key : new String[]{"presentedFps", "presentationIntervalP99", "freezeCount",
                                    "worstFreezeMs", "presentationCoverage", "workloadVersion", "workloadSeed",
                                    "observedFreezes", "interruptionMs", "repeatedRefreshesLow", "repeatedRefreshesHigh",
                                    "gameSceneSeconds", "gameAverageFps"}) {
                                double value = capture.optDouble(key);
                                if (Double.isFinite(value)) report.put(key, value);
                            }
                            double p95 = capture.optDouble("firstPacketToPresentP95");
                            if (capture.optInt("samples") >= 20 && Double.isFinite(p95) && p95 >= 0) {
                                report.put("firstPacketToPresentP95", p95);
                            }
                            JSONArray range = capture.optJSONArray("receivedNeverShownPct");
                            if (range != null && range.length() == 2) {
                                double lower = range.optDouble(0), upper = range.optDouble(1);
                                if (lower >= 0 && upper >= lower && upper <= 100) {
                                    report.put("receivedNeverShownLowerPct", lower);
                                    report.put("receivedNeverShownUpperPct", upper);
                                }
                            }
                        }
                    }
                } catch (IOException | JSONException ignored) {
                    // The capture may still be in progress.
                }
            }
            Map<String, Object> imported = report;
            main.post(() -> result.success(runId.equals(completedBenchmarkRunId) ? imported : null));
        });
    }

    private void checkFocus(Session current, MethodChannel.Result result) {
        if (!current.connected || current.target == null || current.appUuid.isEmpty()) {
            result.success(null);
            return;
        }
        final EchoHostBridge.EmbeddedTarget target = current.target;
        network.execute(() -> {
            Map<String, String> response = null;
            try {
                String info = target.status.getEchoServerInfo();
                String state = target.status.getEchoGameFocus(info);
                if (state != null && current.appUuid.equals(target.status.getCurrentGameUUID(info))) {
                    response = new HashMap<>();
                    response.put("state", state);
                    response.put("foregroundApp", target.status.getEchoForegroundApp(info));
                }
            } catch (Exception ignored) {
                // Older hosts and interrupted requests keep the previous focus state.
            }
            final Object value = response;
            main.post(() -> result.success(session == current ? value : null));
        });
    }

    private void start(MethodCall call, MethodChannel.Result result) {
        String uuid = call.argument("hostUuid");
        String name = call.argument("name");
        Integer appId = call.argument("appId");
        Integer width = call.argument("width");
        Integer height = call.argument("height");
        if (nativeStopFailed) {
            result.error("native_stop", "Restart EchoStream before streaming again.", null);
            return;
        }
        if (closed || stopping || session != null) {
            result.error("embedded_busy", "Wait for the previous stream to close.", null);
            return;
        }
        if (uuid == null || name == null || appId == null || appId < 1 ||
                width == null || height == null || width < 16 || height < 16 ||
                width > 8192 || height > 8192) {
            result.error("embedded_target", "This game or stream size is unavailable.", null);
            return;
        }
        Object rawBenchmark = call.argument("benchmark");
        if (rawBenchmark != null && !(rawBenchmark instanceof Boolean)) {
            result.error("benchmark_options", "Invalid benchmark request.", null);
            return;
        }
        boolean benchmark = Boolean.TRUE.equals(rawBenchmark);
        final EchoBenchmarkOptions options;
        try {
            options = new EchoBenchmarkOptions(benchmark, (Map<?, ?>) call.arguments);
        } catch (IllegalArgumentException invalid) {
            result.error("benchmark_options", invalid.getMessage(), null);
            return;
        }
        Integer viewId = call.argument("surfaceViewId");
        BenchmarkSurface nativeView = viewId == null ? null : benchmarkSurfaces.get(viewId);
        if (viewId != null && (nativeView == null || (!benchmark && android.os.Build.VERSION.SDK_INT < 34))) {
            result.error("video_surface", "The native video view is unavailable.", null);
            return;
        }
        boolean traceEnabled = benchmark || activity.getIntent().getBooleanExtra("echo.performanceTrace", false);
        boolean trace1080p60 = !benchmark && traceEnabled &&
                activity.getIntent().getBooleanExtra("echo.trace1080p60", false);
        Session current = new Session(call, appId, trace1080p60 ? 1920 : width,
                trace1080p60 ? 1080 : height, traceEnabled, trace1080p60, benchmark, nativeView, options);
        int keepScreenOn = android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON;
        if (benchmark && (activity.getWindow().getAttributes().flags & keepScreenOn) == 0) {
            activity.getWindow().addFlags(keepScreenOn);
            current.addedKeepScreenOn = true;
        }
        session = current;
        completedBenchmarkRunId = null;
        completedBenchmarkReport = null;
        if (benchmark) cleanup.execute(() -> publishBenchmarkMarker(current));
        result.success(current.id);
        if (nativeView != null) {
            nativeView.view.getHolder().setFixedSize(current.width, current.height);
            nativeView.whenReady(() -> begin(current, uuid, name));
        } else {
            begin(current, uuid, name);
        }
    }

    private void begin(Session current, String uuid, String name) {
        if (session != current || closed) return;
        if (current.nativeView != null) current.surface = current.nativeView.view.getHolder().getSurface();
        boolean benchmark = current.benchmark;
        hosts.resolveEmbeddedTarget(uuid, benchmark, current.cyberpunkBenchmark(), (target, failure) -> {
            if (session != current || closed) {
                if (target != null) target.status.cancelEchoRequests();
                return;
            }
            if (failure != null) {
                current.fail(failure instanceof EchoHostBridge.BenchmarkUnavailable ? failure.getMessage() :
                        "Could not connect to the paired PC.");
                return;
            }
            try {
                current.start(target, name);
            } catch (RuntimeException error) {
                current.fail("Could not initialise video playback.");
            }
        });
    }

    private AtomicFile benchmarkMarker() {
        File directory = activity.getExternalFilesDir("performance");
        return directory == null ? null : new AtomicFile(new File(directory, "benchmark-active"));
    }

    private void publishBenchmarkMarker(Session current) {
        AtomicFile marker = benchmarkMarker();
        if (marker == null) return;
        FileOutputStream output = null;
        try {
            output = marker.startWrite();
            String renderer = current.nativeView != null ? "surface_view" : "flutter_texture";
            output.write((current.trace.runId() + "," + renderer + "," + current.options.duration)
                    .getBytes(StandardCharsets.UTF_8));
            marker.finishWrite(output);
        } catch (IOException error) {
            if (output != null) marker.failWrite(output);
            android.util.Log.w("EchoPerformance", "Could not publish benchmark marker", error);
        }
    }

    private final class BenchmarkSurface implements PlatformView, SurfaceHolder.Callback {
        final int viewId;
        final SurfaceView view;
        private Runnable ready;
        private boolean available;

        BenchmarkSurface(Context context, int viewId) {
            this.viewId = viewId;
            view = new SurfaceView(context);
            if (android.os.Build.VERSION.SDK_INT >= 34) {
                view.setSurfaceLifecycle(SurfaceView.SURFACE_LIFECYCLE_FOLLOWS_ATTACHMENT);
            }
            view.getHolder().addCallback(this);
        }

        void whenReady(Runnable action) {
            if (available) action.run();
            else ready = action;
        }

        @Override public View getView() { return view; }

        @Override public void dispose() {
            ready = null;
            benchmarkSurfaces.remove(viewId);
            view.getHolder().removeCallback(this);
            endIfActive();
        }

        @Override public void surfaceCreated(SurfaceHolder holder) {
            available = true;
            Runnable action = ready;
            ready = null;
            if (action != null) action.run();
        }

        @Override public void surfaceChanged(SurfaceHolder holder, int format, int width, int height) {}

        @Override public void surfaceDestroyed(SurfaceHolder holder) {
            available = false;
            endIfActive();
        }

        private void endIfActive() {
            Session current = session;
            if (current != null && current.nativeView == this) {
                current.fail("The video surface closed.");
            }
        }
    }

    private void checkGame(Session current, MethodChannel.Result result) {
        if (!current.connected || !current.firstFrame || current.target == null) {
            result.success(false);
            return;
        }
        network.execute(() -> {
            boolean ready = false;
            try {
                String info = current.target.status.getEchoServerInfo();
                Boolean hostReady = current.target.status.getEchoGameReady(info);
                ready = hostReady == null || (hostReady &&
                        (current.target.status.getCurrentGame(info) == current.appId ||
                         (!current.appUuid.isEmpty() &&
                          current.appUuid.equals(current.target.status.getCurrentGameUUID(info)))));
            } catch (Exception ignored) {
                // The normal stream callbacks report connection loss.
            }
            boolean resultReady = ready;
            main.post(() -> result.success(session == current && resultReady));
        });
    }

    boolean key(KeyEvent event) {
        return session != null && session.key(event);
    }

    boolean motion(MotionEvent event) {
        if (touchpad(event)) return true;
        if (session == null || !session.gameplay() ||
                !EchoControllerNavigation.controller(event.getSource())) return false;
        return session.controller.handleMotionEvent(event);
    }

    boolean touchpad(MotionEvent event) {
        return session != null && session.gameplay()
                && session.controller.tryHandleEchoTouchpadEvent(event);
    }

    void pause() {
        if (session != null) session.releaseInput();
    }

    void close() {
        closed = true;
        channel.setMethodCallHandler(null);
        stop(null);
        network.shutdown();
        cleanup.shutdown();
    }

    private void stop(MethodChannel.Result result) {
        Session previous = session;
        session = null;
        if (previous == null) {
            if (result != null) {
                if (stopping && awaitingBenchmarkStop == null) awaitingBenchmarkStop = result;
                else result.success(completedBenchmarkReport);
            }
            return;
        }
        stopping = true;
        if (previous.nativeView != null) previous.nativeView.ready = null;
        EchoCleanupSteps steps = new EchoCleanupSteps();
        steps.run("refresh", previous::clearRefreshRateRequest);
        if (previous.trace != null && previous.benchmarkStartNs > 0) {
            long end = System.nanoTime();
            if (previous.benchmark && !previous.cyberpunkBenchmark()) end = Math.min(end,
                    previous.benchmarkStartNs + TimeUnit.SECONDS.toNanos(previous.options.duration));
            previous.trace.benchmarkWindow(previous.benchmarkStartNs, end, previous.nativeView != null);
        }
        if (previous.traceClock != null) steps.run("trace_clock", previous.traceClock::shutdownNow);
        steps.run("input", previous::releaseInput);
        if (previous.controller != null) steps.run("controller", previous.controller::destroy);
        cleanup.execute(() -> {
            if (previous.target != null) steps.run("status", previous.target.status::cancelEchoRequests);
            boolean stopped = previous.connection == null || steps.run("connection", previous.connection::stop);
            steps.run("wifi_lock", previous::releaseWifiLock);
            // Never read or free native receive state if the join failed.
            if (stopped && previous.trace != null) {
                if (previous.cyberpunkBenchmark() && previous.target != null) {
                    String outcome = EchoBenchmarkCleanup.finish(
                            previous.connection != null && previous.connection.didAttemptEchoBenchmarkLaunch(),
                            previous.target.status::getEchoServerInfo,
                            uuid -> previous.target.status.quitApp(uuid, false));
                    previous.trace.addCompletedContext(java.util.Collections.singletonMap("benchmarkCleanup", outcome));
                    if ("unconfirmed".equals(outcome) || "different_app".equals(outcome)) {
                        android.util.Log.w("EchoStream", "Cyberpunk cleanup " + outcome);
                    }
                }
                if (previous.ingressRequested) steps.run("ingress", () ->
                        previous.trace.addCompletedContext(EchoIngressReport.summarize(MoonBridge.readBenchmarkIngress())));
                if (previous.stampAuditRequested) steps.run("stamps", () ->
                        previous.trace.addCompletedContext(EchoStampReport.summarize(MoonBridge.readStampAudit())));
                if (previous.audioEvidence != null) steps.run("audio_evidence", () ->
                        previous.trace.addCompletedContext(previous.audioEvidence.summary()));
                if (previous.benchmark) steps.run("submit_path", () ->
                        previous.trace.recordSubmitAttempts(MoonBridge.readSubmitAttempts()));
                if (previous.benchmark) steps.run("recovery_path", () ->
                        previous.trace.recordRecovery(MoonBridge.readBenchmarkRecovery()));
                steps.run("trace_detach", () -> MoonBridge.setPerformanceTrace(null));
                steps.run("trace_write", () -> {
                    File directory = activity.getExternalFilesDir("performance");
                    if (directory == null) throw new IOException("Trace storage unavailable");
                    previous.trace.write(directory);
                });
            }
            Map<String, Object> report = stopped && previous.benchmark && previous.benchmarkStartNs > 0
                    ? steps.report(previous.trace.runId(), () ->
                            previous.trace.benchmarkReport(previous.benchmarkStartNs)) : null;
            if (previous.benchmark) {
                if (stopped) steps.run("network_counters", () -> MoonBridge.setBenchmarkNetworkEnabled(false));
                steps.run("marker", () -> {
                    AtomicFile marker = benchmarkMarker();
                    if (marker != null) marker.delete();
                });
            }
            main.post(() -> {
                if (stopped && previous.texture != null) {
                    steps.run("surface", previous.surface::release);
                    steps.run("texture", previous.texture::release);
                }
                if (previous.addedKeepScreenOn) steps.run("window", () ->
                        activity.getWindow().clearFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON));
                stopping = false;
                nativeStopFailed = !stopped;
                steps.annotate(report);
                completedBenchmarkRunId = report == null ? null : (String) report.get("presentationRunId");
                completedBenchmarkReport = report;
                MethodChannel.Result waiting = awaitingBenchmarkStop;
                awaitingBenchmarkStop = null;
                for (MethodChannel.Result reply : new MethodChannel.Result[]{result, waiting}) {
                    if (reply != null) steps.run("reply", () -> {
                        if (stopped) reply.success(report);
                        else reply.error("native_stop", "Restart EchoStream before streaming again.", null);
                    });
                }
                if (!steps.failures.isEmpty()) android.util.Log.w("EchoStream", "Cleanup failures " + steps.failures);
            });
        });
    }

    private final class Session implements NvConnectionListener {
        final TextureRegistry.SurfaceTextureEntry texture;
        final BenchmarkSurface nativeView;
        final long id;
        Surface surface;
        final int appId, width, height;
        final String appUuid, profile;
        final boolean resumeOnly;
        final EchoPerformanceTrace trace;
        final boolean trace1080p60;
        final boolean benchmark;
        final EchoBenchmarkOptions options;
        int hostHz, phoneHz;
        boolean highestPhone;
        String capturePolicy;
        volatile String diagnostics = "";
        String effectivePacing, effectiveLead, adaptiveLeadNotice;
        boolean effectiveUll;
        int requestedKbps;
        private Boolean meteredBitrateSelected;
        private boolean ingressRequested;
        private boolean stampAuditRequested;
        private EchoAudioEvidence audioEvidence;
        private final EchoTransportEvidence transportEvidence = new EchoTransportEvidence();

        boolean addedKeepScreenOn;
        private DisplayManager displayManager;
        private float previousWindowRefreshRate;
        private float requestedRefreshRate = -1;
        private EchoDisplayRequest displayRequest;
        private final EchoDisplayRequest.History displayHistory = new EchoDisplayRequest.History();
        private String surfaceHint = "unattempted";
        private float streamFps;
        private boolean adaptivePacing;
        private final DisplayManager.DisplayListener displayListener = new DisplayManager.DisplayListener() {
            @Override public void onDisplayAdded(int displayId) { updateRefreshRateRequest(); }
            @Override public void onDisplayRemoved(int displayId) { updateRefreshRateRequest(); }
            @Override public void onDisplayChanged(int displayId) { updateRefreshRateRequest(); }
        };
        volatile long benchmarkStartNs;
        ScheduledExecutorService traceClock;
        final Map<String, KeyEvent> held = new HashMap<>();
        final Set<String> swallowed = new HashSet<>();
        final EchoControllerShortcut controllerShortcut = new EchoControllerShortcut(
                main, this::pressGameKey, this::releaseGameKey, this::toggleControllerOverlay);
        EchoHostBridge.EmbeddedTarget target;
        NvConnection connection;
        private WifiManager.WifiLock wifiLock;
        MediaCodecDecoderRenderer decoder;
        ControllerHandler controller;
        KeyboardTranslator keyboard;
        String mode = "preview";
        boolean connected, firstFrame, mouseDown;
        boolean virtualPadInputSent;
        boolean controllerMouse, phoneTouchActive;
        final Runnable releasePhoneClick = () -> controller.setEchoPhoneTouchpadClick(false);
        final boolean invertFaceButtons;
        final boolean emulateDualShock4;
        volatile String failure;

        Session(MethodCall call, int appId, int width, int height,
                boolean traceEnabled, boolean trace1080p60, boolean benchmark, BenchmarkSurface nativeView,
                EchoBenchmarkOptions options) {
            trace = traceEnabled ? new EchoPerformanceTrace() : null;
            this.trace1080p60 = trace1080p60;
            this.benchmark = benchmark;
            this.options = options;
            hostHz = options.hostHz;
            phoneHz = options.phoneHz;
            this.nativeView = nativeView;
            this.appId = appId;
            this.width = width;
            this.height = height;
            String uuid = call.argument("appUuid");
            appUuid = uuid == null ? "" : uuid;
            profile = call.argument("profile");
            resumeOnly = Boolean.TRUE.equals(call.argument("resumeOnly"));
            invertFaceButtons = Boolean.TRUE.equals(call.argument("invertFaceButtons"));
            emulateDualShock4 = Boolean.TRUE.equals(call.argument("emulateDualShock4"));
            texture = nativeView == null ? textures.createSurfaceTexture() : null;
            if (texture == null) {
                id = -1L - nativeView.viewId;
            } else {
                id = texture.id();
                texture.surfaceTexture().setDefaultBufferSize(width, height);
                if (benchmark) {
                    texture.setOnFrameConsumedListener(() ->
                            trace.textureConsumed(texture.surfaceTexture().getTimestamp()));
                }
                surface = new Surface(texture.surfaceTexture());
            }
        }

        boolean cyberpunkBenchmark() {
            return benchmark && "cyberpunk".equals(options.workload);
        }

        void start(EchoHostBridge.EmbeddedTarget target, String name) {
            this.target = target;
            SharedPreferences values = profile == null
                    ? PreferenceManager.getDefaultSharedPreferences(activity)
                    : EchoGameProfile.editor(activity, profile);
            PreferenceConfiguration prefs = PreferenceConfiguration.readPreferences(activity, values);
            if (trace1080p60) prefs.fps = 60;
            options.apply(prefs);
            if (benchmark) prefs.enablePerfOverlay = false;
            capturePolicy = EchoSessionOptions.capture(options.overrides ? options.capture :
                    values.getString("echo_capture_policy", "auto"), options.overrides);
            if (!options.overrides) {
                hostHz = EchoSessionOptions.displayHz(values.getString("echo_host_refresh", "auto"), prefs.fps);
                String phoneOption = values.getString("echo_phone_refresh", "auto");
                highestPhone = "highest".equals(phoneOption);
                phoneHz = EchoSessionOptions.displayHz(phoneOption, prefs.fps);
            }
            effectivePacing = EchoSessionOptions.pacing(prefs.framePacing);
            effectiveUll = prefs.enableUltraLowLatency;
            int lead = prefs.benchmarkLeadHundredths >= 0 ? prefs.benchmarkLeadHundredths : prefs.adaptiveLeadTenths * 10;
            effectiveLead = prefs.adaptiveLeadAuto ? prefs.benchmarkAdaptiveVariant : String.valueOf(lead / 100f);
            adaptiveLeadNotice = !options.overrides && "adaptive".equals(effectivePacing)
                    ? prefs.adaptiveLeadNotice : null;
            prefs.deviceSmoothest = prefs.framePacing == PreferenceConfiguration.FRAME_PACING_MAX_SMOOTHNESS;
            if (trace != null) trace.configure(width, height, prefs.fps);
            streamFps = prefs.fps;
            adaptivePacing = prefs.framePacing == PreferenceConfiguration.FRAME_PACING_ADAPTIVE;
            previousWindowRefreshRate = activity.getWindow().getAttributes().preferredRefreshRate;
            displayManager = activity.getSystemService(DisplayManager.class);
            if (displayManager != null) displayManager.registerDisplayListener(displayListener, main);
            updateRefreshRateRequest();
            prefs.flipFaceButtons = false;
            // The embedded overlay owns controller mode changes.
            prefs.mouseEmulation = false;
            prefs.enableBackMenu = false;
            prefs.gamepadTouchpadAsMouse = false;
            final short physicalGamepads = ControllerHandler.getAttachedControllerMask(activity, false);
            // The Flutter overlay can enable its pad at any time. Keep controller 0
            // present in this session without changing the saved Artemis preferences.
            prefs.onscreenController = true;
            String gl = GlPreferences.readPreferences(activity).glRenderer;
            MediaCodecHelper.initialize(activity, gl);
            ConnectivityManager connectivity = activity.getSystemService(ConnectivityManager.class);
            boolean metered = EchoNetwork.isMetered(connectivity);
            meteredBitrateSelected = metered;
            requestedKbps = metered ? prefs.meteredBitrate : prefs.bitrate;
            if (benchmark) {
                trace.setBenchmarkOptions(effectivePacing, effectiveUll,
                        options.workload, options.duration, requestedKbps);
                if ("adaptive".equals(effectivePacing)) {
                    if (prefs.adaptiveLeadAuto) {
                        trace.setAdaptiveVariant(prefs.benchmarkAdaptiveVariant);
                    } else {
                        trace.setAdaptiveLead(lead, prefs.benchmarkLeadHundredths < 0 || prefs.benchmarkDeadlineFloor);
                    }
                }
                trace.setDisplayRequests(hostHz, phoneHz);
                recordSessionContext(connectivity);
            }
            decoder = new MediaCodecDecoderRenderer(activity, prefs,
                    error -> fail("The video decoder stopped."), 0, metered,
                    false, false, gl, text -> event("metrics", text == null ? null : text + "\n" + diagnostics));
            decoder.setPerformanceTrace(trace);
            if (prefs.framePacing == PreferenceConfiguration.FRAME_PACING_BALANCED) {
                decoder.enableBalancedOutputQueue();
            }
            decoder.setRenderTarget(surface);
            decoder.setEchoFirstFrameListener(() -> main.post(() -> {
                if (session != this) return;
                firstFrame = true;
                if (trace != null) {
                    benchmarkStartNs = System.nanoTime() + (benchmark && !cyberpunkBenchmark() ?
                            TimeUnit.SECONDS.toNanos(5) : 0);
                    if (benchmark) trace.markBenchmarkStart(benchmarkStartNs);
                }
                event("frame", null);
            }));
            decoder.setEchoVideoFormatListener((w, h) -> {
                Map<String, Integer> size = new HashMap<>();
                size.put("width", w);
                size.put("height", h);
                event("format", size);
            });
            if (!decoder.isAvcSupported()) throw new IllegalStateException("No H.264 decoder");
            int codecs = MoonBridge.VIDEO_FORMAT_H264;
            if (decoder.isHevcSupported() && prefs.videoFormat != PreferenceConfiguration.FormatOption.FORCE_H264)
                codecs |= MoonBridge.VIDEO_FORMAT_H265;
            if (decoder.isAv1Supported() && (prefs.videoFormat == PreferenceConfiguration.FormatOption.AUTO ||
                    prefs.videoFormat == PreferenceConfiguration.FormatOption.FORCE_AV1))
                codecs |= MoonBridge.VIDEO_FORMAT_AV1_MAIN8;
            StreamConfiguration config = new StreamConfiguration.Builder()
                    .setApp(benchmark ? target.benchmarkApp : new NvApp(name, appUuid, appId, false))
                    .setEchoBenchmark(benchmark ? options.workload : "", options.duration)
                    .setBenchmarkDisplayHz(hostHz)
                    .setEchoCapture(capturePolicy)
                    .setResolution(width, height)
                    .setVirtualDisplay(target.virtualDisplay && !resumeOnly)
                    .setLaunchRefreshRate(prefs.fps)
                    .setRefreshRate(prefs.fps)
                    .setBitrate(requestedKbps)
                    .setEnableSops(prefs.enableSops)
                    .enableLocalAudioPlayback(prefs.playHostAudio)
                    .setMaxPacketSize(1392)
                    .setRemoteConfiguration(StreamConfiguration.STREAM_CFG_AUTO)
                    .setSupportedVideoFormats(codecs)
                    .setAttachedGamepadMask(physicalGamepads | 1)
                    .setEchoControllerProfiles(emulateDualShock4
                            ? "p" : ControllerHandler.getEchoControllerProfiles(activity))
                    .setEchoInvertFaceButtons(invertFaceButtons)
                    .setAudioConfiguration(prefs.audioConfiguration)
                    .setColorSpace(decoder.getPreferredColorSpace())
                    .setColorRange(decoder.getPreferredColorRange())
                    .build();
            if (trace != null) trace.setConfiguredRateToken(config.getRefreshRate());
            connection = new NvConnection(activity.getApplicationContext(), target.pc.activeAddress,
                    target.pc.httpsPort, target.uniqueId, config,
                    PlatformBinding.getCryptoProvider(activity, target.pc.uuid), target.pc.serverCert);
            connection.enableEchoEmbeddedPlayback();
            connection.setEchoResumeOnly(resumeOnly);
            controller = new ControllerHandler(activity, connection, () -> event("keyboard", null),
                    prefs, physicalGamepads, emulateDualShock4, this::exitControllerMouse);
            controller.setEchoRumbleMode(EchoRumbleMode.read(values));
            keyboard = new KeyboardTranslator(prefs);
            if (trace != null) MoonBridge.setPerformanceTrace(trace);
            if (benchmark) {
                MoonBridge.setBenchmarkNetworkEnabled(true);
                ingressRequested = activity.getIntent().getBooleanExtra("echo.benchmarkIngress", false);
                if (ingressRequested) MoonBridge.enableBenchmarkIngress();
                stampAuditRequested = activity.getIntent().getBooleanExtra("echo.benchmarkStampAudit", false);
                if (stampAuditRequested) MoonBridge.enableStampAudit();
                if (trace != null && activity.getIntent().getBooleanExtra("echo.benchmarkAudio", false)) {
                    audioEvidence = new EchoAudioEvidence();
                }
            }
            acquireWifiLock();
            connection.start(new AndroidAudioRenderer(activity, prefs.enableAudioFx, audioEvidence), decoder, this);
        }

        private void acquireWifiLock() {
            if (wifiLock != null) return;
            WifiManager wifi = activity.getApplicationContext().getSystemService(WifiManager.class);
            if (wifi == null) return;
            int mode = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
                    ? WifiManager.WIFI_MODE_FULL_LOW_LATENCY : WifiManager.WIFI_MODE_FULL_HIGH_PERF;
            try {
                WifiManager.WifiLock lock = wifi.createWifiLock(mode, "EchoStream:Video");
                lock.setReferenceCounted(false);
                lock.acquire();
                wifiLock = lock;
            } catch (SecurityException error) {
                android.util.Log.w("EchoStream", "Wi-Fi lock unavailable", error);
            }
        }

        private void releaseWifiLock() {
            WifiManager.WifiLock lock = wifiLock;
            wifiLock = null;
            try {
                if (lock != null && lock.isHeld()) lock.release();
            } catch (SecurityException error) {
                android.util.Log.w("EchoStream", "Could not release Wi-Fi lock", error);
            }
        }

        private void recordSessionContext(ConnectivityManager connectivity) {
            Map<String, Object> metadata = new HashMap<>();
            metadata.put("clientDevice", Build.MODEL);
            metadata.put("settingsMode", options.mode);
            if (adaptiveLeadNotice != null) metadata.put("adaptiveLeadNotice", adaptiveLeadNotice);
            metadata.put("requestedHostHz", hostHz);
            metadata.put("requestedPhoneHz", phoneHz);
            metadata.put("requestedPhoneHighest", highestPhone);
            if (displayRequest != null) displayRequest.describe(metadata);
            metadata.put("surfaceRateHint", surfaceHint);
            metadata.put("nativeRenderer", nativeView == null ? "flutter_texture" : "surface_view");
            metadata.put("profileScope", profile == null ? "global" : "game");
            metadata.put("captureRequest", capturePolicy);
            if (connection != null && connected) {
                metadata.put("capturePolicy", connection.echoCapture());
                metadata.put("captureOverride", connection.echoCaptureOverride());
                metadata.put("sessionOptionsSupported", connection.hasEchoSessionOptions());
            }
            metadata.put("fullscreen", options.fullscreen);
            if (target != null && target.pc.name != null) metadata.put("hostName", target.pc.name);
            metadata.put("requestedSurfaceHz", requestedRefreshRate);
            metadata.put("displayWidthDp", activity.getResources().getConfiguration().screenWidthDp);
            Display display = activity.getWindow().getDecorView().getDisplay();
            if (display != null) {
                metadata.put("displayId", display.getDisplayId());
                float reportedHz = display.getRefreshRate();
                displayHistory.observe(display.getDisplayId(), reportedHz, metadata);
                java.util.List<Float> refreshRates = new java.util.ArrayList<>();
                for (Display.Mode mode : display.getSupportedModes()) {
                    if (!refreshRates.contains(mode.getRefreshRate())) refreshRates.add(mode.getRefreshRate());
                }
                metadata.put("supportedDisplayHz", refreshRates);
                if (Build.VERSION.SDK_INT >= 36) metadata.put("arrSupported", display.hasArrSupport());
                if (trace != null) trace.displayRefresh(reportedHz);
            }
            String hint = "Unknown";
            try {
                NetworkCapabilities caps = connectivity == null ? null :
                        connectivity.getNetworkCapabilities(connectivity.getActiveNetwork());
                if (caps == null && connectivity != null) {
                    caps = EchoNetwork.localEthernet(connectivity);
                    if (caps != null) metadata.put("networkHintSource", "local_ethernet");
                } else if (caps != null) {
                    metadata.put("networkHintSource", "active_network");
                }
                if (caps != null) {
                    hint = EchoTransportEvidence.classify(
                            caps.hasTransport(NetworkCapabilities.TRANSPORT_VPN),
                            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI),
                            caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET),
                            caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR));
                    if (Build.VERSION.SDK_INT >= 29 && caps.getTransportInfo() instanceof WifiInfo) {
                        WifiInfo wifi = (WifiInfo) caps.getTransportInfo();
                        if (wifi.getFrequency() > 0) metadata.put("wifiMHz", wifi.getFrequency());
                        if (wifi.getLinkSpeed() > 0) metadata.put("wifiLinkMbps", wifi.getLinkSpeed());
                        if (wifi.getRssi() > -120) metadata.put("wifiRssiDbm", wifi.getRssi());
                        if (Build.VERSION.SDK_INT >= 30) metadata.put("wifiStandard", wifi.getWifiStandard());
                    }
                }
            } catch (SecurityException ignored) {
                // Network context is optional.
            }
            transportEvidence.describe(metadata, hint, connected && connection != null
                    ? connection.echoLaunchInterface() : null, meteredBitrateSelected);
            if (trace != null) trace.setContext(metadata);
            if (connected && connection != null) {
                String accepted = connection.echoCapture();
                String capture = "source".equals(accepted) ? "M3.1" : "legacy".equals(accepted) ? "M2" : "unconfirmed";
                diagnostics = effectivePacing + ("adaptive".equals(effectivePacing) ? " " + effectiveLead : "") +
                        (adaptiveLeadNotice != null ? " (fallback)" : "") +
                        " / " + capture + (connection.echoCaptureOverride() ? " (host override)" :
                        !capturePolicy.equals(accepted) ? " (requested " + capturePolicy + ")" : "") +
                        " / " + (nativeView == null ? "Texture" : "SurfaceView") +
                        " / " + metadata.get("reportedRefreshHz") + " Hz / " + metadata.get("transport") +
                        (metadata.containsKey("launchTransport") ? " launch" : " hint") +
                        " / " + requestedKbps + " kbps / ULL requested " + effectiveUll +
                        (hostHz > 0 ? " / host request " + hostHz + " Hz" : "");
            }
        }

        private void updateRefreshRateRequest() {
            if (session != this || streamFps <= 0) return;
            Window window = activity.getWindow();
            Display display = window.getDecorView().getDisplay();
            if (display == null) return;
            Display.Mode activeMode = display.getMode();
            displayRequest = new EchoDisplayRequest(activeMode.getPhysicalWidth(),
                    activeMode.getPhysicalHeight(), streamFps, adaptivePacing,
                    phoneHz, highestPhone, Build.VERSION.SDK_INT >= 34);
            for (Display.Mode mode : display.getSupportedModes()) {
                displayRequest.consider(mode.getPhysicalWidth(), mode.getPhysicalHeight(),
                        mode.getRefreshRate());
            }
            // Only change the local display request. The negotiated video FPS stays fixed.
            float rate = displayRequest.selectedHz();
            if (requestedRefreshRate == rate) {
                if (benchmark || connected) recordSessionContext(activity.getSystemService(ConnectivityManager.class));
                return;
            }
            requestedRefreshRate = rate;
            setWindowRefreshRate(rate == 0 ? previousWindowRefreshRate : rate);
            surfaceHint = setVideoSurfaceFrameRate(rate);
            if (benchmark || connected) recordSessionContext(activity.getSystemService(ConnectivityManager.class));
        }

        private void clearRefreshRateRequest() {
            if (displayManager != null) displayManager.unregisterDisplayListener(displayListener);
            if (requestedRefreshRate > 0) {
                setVideoSurfaceFrameRate(0);
                setWindowRefreshRate(previousWindowRefreshRate);
            }
        }

        private void setWindowRefreshRate(float rate) {
            Window window = activity.getWindow();
            WindowManager.LayoutParams attributes = window.getAttributes();
            if (attributes.preferredRefreshRate != rate) {
                attributes.preferredRefreshRate = rate;
                window.setAttributes(attributes);
            }
        }

        private String setVideoSurfaceFrameRate(float rate) {
            // Only the direct video surface participates in display composition.
            if (nativeView == null) return "texture";
            if (Build.VERSION.SDK_INT < 30) return "unsupported";
            if (!surface.isValid()) return "invalid_surface";
            try {
                if (Build.VERSION.SDK_INT >= 31) {
                    surface.setFrameRate(rate, Surface.FRAME_RATE_COMPATIBILITY_FIXED_SOURCE,
                            Surface.CHANGE_FRAME_RATE_ALWAYS);
                } else {
                    surface.setFrameRate(rate, Surface.FRAME_RATE_COMPATIBILITY_FIXED_SOURCE);
                }
                return rate > 0 ? "submitted" : "cleared";
            } catch (IllegalArgumentException | IllegalStateException error) {
                // The surface can close between isValid() and the request.
                android.util.Log.w("EchoEmbeddedStream", "Could not request video refresh rate", error);
                return "failed";
            }
        }

        void event(String type, Object value) {
            main.post(() -> {
                if (!closed && session == this) {
                    Map<String, Object> event = new HashMap<>();
                    event.put("texture", id);
                    event.put("type", type);
                    event.put("value", value);
                    channel.invokeMethod("playerEvent", event);
                }
            });
        }

        void fail(String message) {
            main.post(() -> {
                if (session != this || closed) return;
                Map<String, Object> event = new HashMap<>();
                event.put("texture", id);
                event.put("type", "ended");
                event.put("value", message);
                channel.invokeMethod("playerEvent", event);
                stop(null);
            });
        }

        boolean gameplay() {
            return connected && "gameplay".equals(mode);
        }

        boolean fullscreen() {
            return "gameplay".equals(mode) || "overlay".equals(mode);
        }

        void setMode(String next) {
            if (next == null || next.equals(mode)) return;
            if ("overlay".equals(mode) || "overlay".equals(next)) activity.resetControllerNavigation();
            releaseInput();
            mode = next;
            if ("preview".equals(next)) controllerMouse = false;
            if (controller != null) controller.setEchoControllerMouseActive(controllerMouse && gameplay());
        }

        void releaseInput() {
            controllerShortcut.cancelAll(event -> swallowed.add(keyId(event)));
            if (controller == null) return;
            controller.beginEchoControllerInputRelease();
            main.removeCallbacks(releasePhoneClick);
            phoneTouchActive = false;
            if (connected) controller.cancelEchoTouchpadInput();
            if (connected && virtualPadInputSent) {
                resetVirtualPad();
                virtualPadInputSent = false;
            }
            for (KeyEvent down : held.values()) {
                controller.handleButtonUp(KeyEvent.changeAction(down, KeyEvent.ACTION_UP));
            }
            controller.releaseAndroidControllerAxes();
            controller.endEchoControllerInputRelease();
            if (mouseDown) {
                connection.sendMouseButtonUp((byte) 1);
                mouseDown = false;
            }
            swallowed.addAll(held.keySet());
            held.clear();
        }

        private String keyId(KeyEvent event) {
            return event.getDeviceId() + ":" + event.getKeyCode();
        }

        private void pressGameKey(KeyEvent event) {
            if (controller.handleButtonDown(event)) held.put(keyId(event), event);
        }

        private void releaseGameKey(KeyEvent event) {
            held.remove(keyId(event));
            controller.handleButtonUp(event);
        }

        private void toggleControllerOverlay(KeyEvent first, KeyEvent second) {
            swallowed.add(keyId(first));
            swallowed.add(keyId(second));
            if (gameplay()) setMode("overlay");
            else releaseInput();
            event("toggleOverlay", null);
        }

        private void exitControllerMouse() {
            if (session != this || !gameplay() || !controllerMouse) return;
            controllerMouse = false;
            setMode("overlay");
            event("exitControllerMouse", null);
        }

        boolean key(KeyEvent event) {
            if (!EchoControllerNavigation.controller(event.getSource())) return false;
            int code = event.getKeyCode();
            String key = keyId(event);
            boolean down = event.getAction() == KeyEvent.ACTION_DOWN && !event.isCanceled();
            if (swallowed.contains(key)) {
                if (!down) {
                    swallowed.remove(key);
                    return true;
                }
                if (event.getRepeatCount() != 0) return true;
                swallowed.remove(key);
            }
            if (fullscreen() && EchoControllerShortcut.isShortcutButton(code)) {
                controllerShortcut.handle(event, gameplay());
                return true;
            }
            if (!gameplay()) return false;
            if (down) pressGameKey(event);
            else releaseGameKey(event);
            return true;
        }

        void sendInput(MethodCall call) {
            String type = call.argument("type");
            if (!connected || !fullscreen()) return;
            if ("controllerMouse".equals(type)) {
                boolean enabled = Boolean.TRUE.equals(call.argument("enabled"));
                if (controllerMouse != enabled) {
                    releaseInput();
                    controllerMouse = enabled;
                    controller.setEchoControllerMouseActive(enabled && gameplay());
                }
                return;
            }
            if ("ds4Touch".equals(type)) {
                if (gameplay() && emulateDualShock4) sendPhoneTouchpad(call);
                return;
            }
            if ("text".equals(type)) {
                String text = call.argument("text");
                if (text != null && !text.isEmpty()) connection.sendUtf8Text(text);
                return;
            }
            if ("key".equals(type)) {
                int value = number(call, "code").intValue();
                short key = keyboard.translate(value, 0, -1);
                if (key != 0) {
                    connection.sendKeyboardInput(key, KeyboardPacket.KEY_DOWN, (byte) 0, (byte) 0);
                    connection.sendKeyboardInput(key, KeyboardPacket.KEY_UP, (byte) 0, (byte) 0);
                }
                return;
            }
            if ("mouseUp".equals(type) && mouseDown) {
                connection.sendMouseButtonUp((byte) 1);
                mouseDown = false;
                return;
            }
            switch (type == null ? "" : type) {
                case "move":
                    connection.sendMouseMove(number(call, "x").shortValue(), number(call, "y").shortValue());
                    break;
                case "position":
                    connection.sendMousePosition(
                            (short) Math.round(width * number(call, "x").doubleValue()),
                            (short) Math.round(height * number(call, "y").doubleValue()),
                            (short) width, (short) height);
                    break;
                case "mouseDown":
                    connection.sendMouseButtonDown((byte) 1);
                    mouseDown = true;
                    break;
                case "click":
                    byte button = number(call, "button").byteValue();
                    connection.sendMouseButtonDown(button);
                    connection.sendMouseButtonUp(button);
                    break;
                case "scroll":
                    connection.sendMouseHighResScroll(number(call, "y").shortValue());
                    break;
                case "gamepad":
                    if (ControllerHandler.getAttachedControllerMask(activity, false) == 0) {
                        controller.reportOscState(number(call, "buttons").intValue(),
                                number(call, "x").shortValue(), number(call, "y").shortValue(),
                                number(call, "rx").shortValue(), number(call, "ry").shortValue(),
                                number(call, "lt").byteValue(), number(call, "rt").byteValue());
                        virtualPadInputSent = true;
                    } else if (virtualPadInputSent) {
                        resetVirtualPad();
                        virtualPadInputSent = false;
                    }
                    break;
                default:
                    break;
            }
        }

        private void sendPhoneTouchpad(MethodCall call) {
            String phase = call.argument("phase");
            float x = Math.max(0, Math.min(1, number(call, "x").floatValue()));
            float y = Math.max(0, Math.min(1, number(call, "y").floatValue()));
            switch (phase == null ? "" : phase) {
                case "down":
                    if (!phoneTouchActive) {
                        phoneTouchActive = controller.sendEchoPhoneTouchpad(MoonBridge.LI_TOUCH_EVENT_DOWN, x, y);
                    }
                    break;
                case "move":
                    if (phoneTouchActive) controller.sendEchoPhoneTouchpad(MoonBridge.LI_TOUCH_EVENT_MOVE, x, y);
                    break;
                case "up":
                    if (!phoneTouchActive) break;
                    if (Boolean.TRUE.equals(call.argument("click"))) {
                        main.removeCallbacks(releasePhoneClick);
                        controller.setEchoPhoneTouchpadClick(false);
                        controller.setEchoPhoneTouchpadClick(true);
                        main.postDelayed(releasePhoneClick, 45);
                    }
                    controller.sendEchoPhoneTouchpad(MoonBridge.LI_TOUCH_EVENT_UP, x, y);
                    phoneTouchActive = false;
                    break;
                case "cancel":
                    if (phoneTouchActive) controller.sendEchoPhoneTouchpad(MoonBridge.LI_TOUCH_EVENT_CANCEL, x, y);
                    phoneTouchActive = false;
                    main.removeCallbacks(releasePhoneClick);
                    controller.setEchoPhoneTouchpadClick(false);
                    break;
                default:
                    break;
            }
        }

        private void resetVirtualPad() {
            controller.reportOscState(0, (short) 0, (short) 0, (short) 0, (short) 0, (byte) 0, (byte) 0);
        }

        @Override public void stageStarting(String stage) {}
        @Override public void stageComplete(String stage) {}
        @Override public boolean stageFailed(String stage, int portFlags, int errorCode) {
            fail(failure != null ? failure : "Could not start the stream (" + errorCode + ").");
            return false;
        }
        @Override public void connectionStarted() {
            main.post(() -> {
                if (session != this) return;
                controller.announceEchoControllers();
                connected = true;
                recordSessionContext(activity.getSystemService(ConnectivityManager.class));
                if (ControllerHandler.getAttachedControllerMask(activity, false) == 0) {
                    controller.announceEchoVirtualController();
                    resetVirtualPad();
                }
                if (trace != null) {
                    traceClock = Executors.newScheduledThreadPool(benchmark ? 2 : 1,
                            runnable -> new Thread(runnable, "EchoStreamDiagnostics"));
                    traceClock.scheduleWithFixedDelay(() -> {
                        try {
                            trace.clockSample(target.status.getEchoTraceClock());
                        } catch (IOException | org.xmlpull.v1.XmlPullParserException |
                                 NumberFormatException error) {
                            trace.clockFailure();
                        }
                    }, 0, 1, TimeUnit.SECONDS);
                    if (benchmark) {
                        traceClock.scheduleWithFixedDelay(() -> {
                            try {
                                trace.spool(activity.getExternalFilesDir("performance"));
                            } catch (IOException error) {
                                android.util.Log.w("EchoPerformance", "Could not spool benchmark samples", error);
                            }
                            long start = benchmarkStartNs;
                            long now = System.nanoTime();
                            if (start == 0 || now - start < TimeUnit.SECONDS.toNanos(1)) return;
                            Map<String, Object> metrics = trace.benchmarkLiveReport(start, now);
                            if (metrics != null) {
                                try {
                                    File path = new File(activity.getExternalFilesDir("performance"),
                                            "android-" + trace.runId() + "-live.json");
                                    if (path.isFile() && path.length() <= 2048) {
                                        try (RandomAccessFile input = new RandomAccessFile(path, "r")) {
                                            byte[] bytes = new byte[(int)input.length()];
                                            input.readFully(bytes);
                                            JSONObject live = new JSONObject(new String(bytes, StandardCharsets.UTF_8));
                                            double rate = live.optDouble("compositorUpdatesFps");
                                            long age = now - live.optLong("lastPresentNs");
                                            if (trace.runId().equals(live.optString("runId")) &&
                                                    age >= 0 && age < 6_000_000_000L && rate >= 0 && rate < 1000) {
                                                metrics.put("compositorUpdatesFps", rate);
                                            }
                                        }
                                    }
                                } catch (IOException | JSONException ignored) {
                                    // Companion metrics are optional.
                                }
                                event("benchmarkMetrics", metrics);
                            }
                        }, 0, 500, TimeUnit.MILLISECONDS);
                    }
                }
                event("connected", null);
            });
        }
        @Override public void connectionTerminated(int errorCode) {
            if (cyberpunkBenchmark() && benchmarkStartNs > 0 && !network.isShutdown()) {
                network.execute(() -> {
                    boolean success = false;
                    try {
                        success = "complete".equals(target.status.getCyberpunkBenchmarkResult(
                                target.status.getEchoServerInfo()));
                    } catch (Exception error) {
                        android.util.Log.w("EchoStream", "Could not verify Cyberpunk benchmark completion", error);
                    }
                    final boolean completed = success;
                    main.post(() -> {
                        if (session != this) return;
                        if (completed) {
                            event("benchmarkComplete", null);
                        } else fail("Cyberpunk closed before benchmark completion could be verified.");
                    });
                });
                return;
            }
            fail(errorCode == 0 ? null : "The stream disconnected (" + errorCode + ").");
        }
        @Override public void connectionStatusUpdate(int status) {}
        @Override public void displayMessage(String message) { failure = message; }
        @Override public void displayTransientMessage(String message) { event("notice", message); }
        @Override public void rumble(short id, short low, short high) { controller.handleRumble(id, low, high); }
        @Override public void rumbleTriggers(short id, short left, short right) { controller.handleRumbleTriggers(id, left, right); }
        @Override public void setHdrMode(boolean enabled, byte[] metadata) { decoder.setHdrMode(enabled, metadata); }
        @Override public void setMotionEventState(short id, byte type, short rate) { controller.handleSetMotionEventState(id, type, rate); }
        @Override public void setControllerLED(short id, byte r, byte g, byte b) { controller.handleSetControllerLED(id, r, g, b); }
    }

    private static Number number(MethodCall call, String key) {
        Number value = call.argument(key);
        return value == null ? 0 : value;
    }
}

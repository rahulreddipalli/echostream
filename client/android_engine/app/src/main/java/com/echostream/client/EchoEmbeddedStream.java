package com.echostream.client;

import android.content.SharedPreferences;
import android.net.ConnectivityManager;
import android.os.Handler;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.Surface;

import androidx.preference.PreferenceManager;
import com.limelight.binding.PlatformBinding;
import com.limelight.binding.audio.AndroidAudioRenderer;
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

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.view.TextureRegistry;

import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/** Owns a GameStream session and one decoder surface for EchoStream's Flutter player. */
final class EchoEmbeddedStream {
    private final EchoActivity activity;
    private final EchoHostBridge hosts;
    private final TextureRegistry textures;
    private final MethodChannel channel;
    private final Handler main;
    private final ExecutorService network = Executors.newSingleThreadExecutor();
    private final ExecutorService cleanup = Executors.newSingleThreadExecutor();
    private Session session;
    private boolean stopping;
    private boolean closed;

    EchoEmbeddedStream(EchoActivity activity, EchoHostBridge hosts, TextureRegistry textures,
                       BinaryMessenger messenger) {
        this.activity = activity;
        this.hosts = hosts;
        this.textures = textures;
        main = new Handler(activity.getMainLooper());
        channel = new MethodChannel(messenger, "echostream/embedded_player");
        channel.setMethodCallHandler(this::handle);
    }

    private void handle(MethodCall call, MethodChannel.Result result) {
        try {
            switch (call.method) {
                case "available":
                    result.success(true);
                    return;
                case "start":
                    start(call, result);
                    return;
                case "stop":
                    stop(result);
                    return;
                default:
                    break;
            }
            Session current = session;
            Number id = call.argument("texture");
            if (current == null || id == null || current.texture.id() != id.longValue()) {
                result.success(null);
                return;
            }
            switch (call.method) {
                case "gameReady": checkGame(current, result); return;
                case "gameFocus": checkFocus(current, result, false); return;
                case "refocusGame": checkFocus(current, result, true); return;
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

    private void checkFocus(Session current, MethodChannel.Result result, boolean refocus) {
        if (!current.connected || current.target == null || current.appUuid.isEmpty()) {
            result.success(refocus ? false : null);
            return;
        }
        final EchoHostBridge.EmbeddedTarget target = current.target;
        network.execute(() -> {
            Object response = refocus ? false : null;
            try {
                if (refocus) {
                    response = target.status.refocusEchoGame(current.appUuid);
                } else {
                    String info = target.status.getEchoServerInfo();
                    String state = target.status.getEchoGameFocus(info);
                    if (state != null && current.appUuid.equals(target.status.getCurrentGameUUID(info))) {
                        Map<String, String> focus = new HashMap<>();
                        focus.put("state", state);
                        focus.put("foregroundApp", target.status.getEchoForegroundApp(info));
                        response = focus;
                    }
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
        Session current = new Session(call, appId, width, height);
        session = current;
        result.success(current.texture.id());
        hosts.resolveEmbeddedTarget(uuid, (target, failure) -> {
            if (session != current || closed) {
                if (target != null) target.status.cancelEchoRequests();
                return;
            }
            if (failure != null) {
                current.fail("Could not connect to the paired PC.");
                return;
            }
            try {
                current.start(target, name);
            } catch (RuntimeException error) {
                current.fail("Could not initialise video playback.");
            }
        });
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
            if (result != null) result.success(null);
            return;
        }
        stopping = true;
        previous.releaseInput();
        if (previous.controller != null) previous.controller.destroy();
        cleanup.execute(() -> {
            try {
                if (previous.target != null) previous.target.status.cancelEchoRequests();
                if (previous.connection != null) previous.connection.stop();
            } finally {
                main.post(() -> {
                    previous.surface.release();
                    previous.texture.release();
                    stopping = false;
                    if (result != null) result.success(null);
                });
            }
        });
    }

    private final class Session implements NvConnectionListener {
        final TextureRegistry.SurfaceTextureEntry texture = textures.createSurfaceTexture();
        final Surface surface;
        final int appId, width, height;
        final String appUuid, profile;
        final boolean resumeOnly;
        final Map<String, KeyEvent> held = new HashMap<>();
        final Set<String> swallowed = new HashSet<>();
        final EchoControllerShortcut controllerShortcut = new EchoControllerShortcut(
                main, this::pressGameKey, this::releaseGameKey, this::toggleControllerOverlay);
        EchoHostBridge.EmbeddedTarget target;
        NvConnection connection;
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

        Session(MethodCall call, int appId, int width, int height) {
            this.appId = appId;
            this.width = width;
            this.height = height;
            String uuid = call.argument("appUuid");
            appUuid = uuid == null ? "" : uuid;
            profile = call.argument("profile");
            resumeOnly = Boolean.TRUE.equals(call.argument("resumeOnly"));
            invertFaceButtons = Boolean.TRUE.equals(call.argument("invertFaceButtons"));
            emulateDualShock4 = Boolean.TRUE.equals(call.argument("emulateDualShock4"));
            texture.surfaceTexture().setDefaultBufferSize(width, height);
            surface = new Surface(texture.surfaceTexture());
        }

        void start(EchoHostBridge.EmbeddedTarget target, String name) {
            this.target = target;
            SharedPreferences values = profile == null
                    ? PreferenceManager.getDefaultSharedPreferences(activity)
                    : EchoGameProfile.editor(activity, profile);
            PreferenceConfiguration prefs = PreferenceConfiguration.readPreferences(activity, values);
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
            boolean metered = activity.getSystemService(ConnectivityManager.class).isActiveNetworkMetered();
            decoder = new MediaCodecDecoderRenderer(activity, prefs,
                    error -> fail("The video decoder stopped."), 0, metered,
                    false, false, gl, text -> {});
            decoder.setRenderTarget(surface);
            decoder.setEchoFirstFrameListener(() -> main.post(() -> {
                if (session != this) return;
                firstFrame = true;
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
                    .setApp(new NvApp(name, appUuid, appId, false))
                    .setResolution(width, height)
                    .setVirtualDisplay(target.virtualDisplay && !resumeOnly)
                    .setLaunchRefreshRate(prefs.fps)
                    .setRefreshRate(prefs.fps)
                    .setBitrate(metered ? prefs.meteredBitrate : prefs.bitrate)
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
            connection = new NvConnection(activity.getApplicationContext(), target.pc.activeAddress,
                    target.pc.httpsPort, target.uniqueId, config,
                    PlatformBinding.getCryptoProvider(activity, target.pc.uuid), target.pc.serverCert);
            connection.enableEchoEmbeddedPlayback();
            connection.setEchoResumeOnly(resumeOnly);
            controller = new ControllerHandler(activity, connection, () -> event("keyboard", null),
                    prefs, physicalGamepads, emulateDualShock4, this::exitControllerMouse);
            controller.setEchoRumbleMode(EchoRumbleMode.read(values));
            keyboard = new KeyboardTranslator(prefs);
            connection.start(new AndroidAudioRenderer(activity, prefs.enableAudioFx), decoder, this);
        }

        void event(String type, Object value) {
            main.post(() -> {
                if (!closed && session == this) {
                    Map<String, Object> event = new HashMap<>();
                    event.put("texture", texture.id());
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
                event.put("texture", texture.id());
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
                if (ControllerHandler.getAttachedControllerMask(activity, false) == 0) {
                    controller.announceEchoVirtualController();
                    resetVirtualPad();
                }
                event("connected", null);
            });
        }
        @Override public void connectionTerminated(int errorCode) {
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

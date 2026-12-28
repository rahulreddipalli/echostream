package com.nightshift.gaming;

import android.app.Activity;
import android.hardware.input.InputManager;
import android.os.Handler;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.MotionEvent;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodChannel;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;

/** Flutter navigation input for the launcher activity only. */
final class EchoControllerNavigation implements InputManager.InputDeviceListener {
    private final MethodChannel channel;
    private final InputManager devices;
    private final Map<Integer, Set<String>> axes = new HashMap<>();

    EchoControllerNavigation(Activity activity, BinaryMessenger messenger) {
        channel = new MethodChannel(messenger, "nightshift/controller");
        devices = activity.getSystemService(InputManager.class);
        channel.setMethodCallHandler((call, result) -> {
            if ("hasPhysicalController".equals(call.method)) result.success(hasPhysicalController());
            else if ("physicalControllerFamily".equals(call.method)) result.success(physicalControllerFamily());
            else result.notImplemented();
        });
        if (devices != null) devices.registerInputDeviceListener(this, new Handler(activity.getMainLooper()));
        reportPhysicalController();
    }

    static boolean controller(int source) {
        return (source & InputDevice.SOURCE_GAMEPAD) == InputDevice.SOURCE_GAMEPAD ||
            (source & InputDevice.SOURCE_JOYSTICK) == InputDevice.SOURCE_JOYSTICK ||
            (source & InputDevice.SOURCE_DPAD) == InputDevice.SOURCE_DPAD;
    }

    boolean key(KeyEvent event) {
        if (!controller(event.getSource())) return false;
        String button;
        switch (event.getKeyCode()) {
            case KeyEvent.KEYCODE_DPAD_UP: button = "up"; break;
            case KeyEvent.KEYCODE_DPAD_DOWN: button = "down"; break;
            case KeyEvent.KEYCODE_DPAD_LEFT: button = "left"; break;
            case KeyEvent.KEYCODE_DPAD_RIGHT: button = "right"; break;
            case KeyEvent.KEYCODE_DPAD_CENTER:
            case KeyEvent.KEYCODE_BUTTON_A: button = "a"; break;
            case KeyEvent.KEYCODE_BUTTON_B: button = "b"; break;
            case KeyEvent.KEYCODE_BUTTON_Y: button = "y"; break;
            case KeyEvent.KEYCODE_BUTTON_X: button = "x"; break;
            case KeyEvent.KEYCODE_BUTTON_L1: button = "lb"; break;
            case KeyEvent.KEYCODE_BUTTON_R1: button = "rb"; break;
            case KeyEvent.KEYCODE_BUTTON_L2: button = "lt"; break;
            case KeyEvent.KEYCODE_BUTTON_R2: button = "rt"; break;
            case KeyEvent.KEYCODE_BUTTON_START: button = "menu"; break;
            case KeyEvent.KEYCODE_BUTTON_SELECT: button = "view"; break;
            case KeyEvent.KEYCODE_BUTTON_MODE: return true;
            default: return false;
        }
        if (event.getRepeatCount() == 0) {
            send("key:" + event.getDeviceId(), button,
                event.getAction() == KeyEvent.ACTION_DOWN && !event.isCanceled(), family(event.getDevice()));
        }
        return true;
    }

    boolean motion(MotionEvent event) {
        if (!controller(event.getSource()) || event.getActionMasked() != MotionEvent.ACTION_MOVE) return false;
        Set<String> before = axes.computeIfAbsent(event.getDeviceId(), unused -> new HashSet<>());
        Set<String> after = new HashSet<>();
        float x = event.getAxisValue(MotionEvent.AXIS_HAT_X), y = event.getAxisValue(MotionEvent.AXIS_HAT_Y);
        if (x == 0 && y == 0) {
            x = event.getAxisValue(MotionEvent.AXIS_X);
            y = event.getAxisValue(MotionEvent.AXIS_Y);
        }
        String direction = Math.abs(x) > Math.abs(y) ? (x < 0 ? "left" : "right") : (y < 0 ? "up" : "down");
        if (Math.max(Math.abs(x), Math.abs(y)) >= (before.contains(direction) ? .35f : .56f)) {
            after.add(direction);
        }
        trigger(after, before, "lt", Math.max(event.getAxisValue(MotionEvent.AXIS_LTRIGGER),
            event.getAxisValue(MotionEvent.AXIS_BRAKE)));
        trigger(after, before, "rt", Math.max(event.getAxisValue(MotionEvent.AXIS_RTRIGGER),
            event.getAxisValue(MotionEvent.AXIS_GAS)));
        String source = "axes:" + event.getDeviceId();
        for (String button : before) if (!after.contains(button)) send(source, button, false, family(event.getDevice()));
        for (String button : after) if (!before.contains(button)) send(source, button, true, family(event.getDevice()));
        before.clear();
        before.addAll(after);
        return true;
    }

    private static void trigger(Set<String> after, Set<String> before, String button, float value) {
        if (value >= (before.contains(button) ? .32f : .55f)) after.add(button);
    }

    static String family(InputDevice device) {
        if (device == null) return "xbox";
        int vendor = device.getVendorId();
        String name = device.getName().toLowerCase(java.util.Locale.ROOT);
        if (vendor == 0x054c || name.contains("dualsense") || name.contains("dualshock") ||
                name.contains("playstation")) return "playStation";
        if (vendor == 0x057e || name.contains("nintendo") || name.contains("joy-con") ||
                name.contains("switch pro")) return "nintendo";
        return "xbox";
    }

    private void send(String source, String button, boolean down, String family) {
        Map<String, Object> data = new HashMap<>();
        data.put("source", source);
        data.put("button", button);
        data.put("family", family);
        data.put("down", down);
        channel.invokeMethod("button", data);
    }

    void reset() {
        axes.clear();
        channel.invokeMethod("reset", null);
    }

    void close() {
        if (devices != null) devices.unregisterInputDeviceListener(this);
        channel.setMethodCallHandler(null);
        reset();
    }

    private boolean hasPhysicalController() { return firstController(devices) != null; }

    String physicalControllerFamily() { return family(firstController(devices)); }

    static InputDevice firstController(InputManager devices) {
        if (devices == null) return null;
        for (int id : devices.getInputDeviceIds()) {
            InputDevice device = devices.getInputDevice(id);
            if (device == null || device.isVirtual()) continue;
            int sources = device.getSources();
            if ((sources & InputDevice.SOURCE_GAMEPAD) == InputDevice.SOURCE_GAMEPAD ||
                ((sources & InputDevice.SOURCE_JOYSTICK) == InputDevice.SOURCE_JOYSTICK &&
                 device.getMotionRange(MotionEvent.AXIS_X, InputDevice.SOURCE_JOYSTICK) != null &&
                 device.getMotionRange(MotionEvent.AXIS_Y, InputDevice.SOURCE_JOYSTICK) != null)) return device;
        }
        return null;
    }

    private void reportPhysicalController() {
        InputDevice device = firstController(devices);
        channel.invokeMethod("physicalController", device == null ? null : family(device));
    }

    @Override public void onInputDeviceAdded(int id) { reportPhysicalController(); }
    @Override public void onInputDeviceChanged(int id) { reportPhysicalController(); }
    @Override public void onInputDeviceRemoved(int id) {
        reset();
        reportPhysicalController();
    }
}

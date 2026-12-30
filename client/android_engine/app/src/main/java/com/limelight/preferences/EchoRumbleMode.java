package com.limelight.preferences;

import android.content.SharedPreferences;

/** EchoStream's rumble destinations, stored in the inherited rumble preferences. */
public enum EchoRumbleMode {
    OFF, CONTROLLER, DEVICE;

    static final String KEY = "checkbox_enable_rumble";
    static final String FALLBACK = "checkbox_vibrate_fallback";
    static final String FORCE_DEVICE = "checkbox_enable_device_rumble";

    public static EchoRumbleMode read(SharedPreferences prefs) {
        if (!prefs.getBoolean(KEY, true)) return OFF;
        return prefs.getBoolean(FALLBACK, false) || prefs.getBoolean(FORCE_DEVICE, false)
                ? DEVICE : CONTROLLER;
    }

    String settingValue() {
        return name().toLowerCase(java.util.Locale.ROOT);
    }

    boolean save(SharedPreferences prefs) {
        return prefs.edit()
                .putBoolean(KEY, this != OFF)
                .putBoolean(FALLBACK, this == DEVICE)
                .putBoolean(FORCE_DEVICE, this == DEVICE)
                .commit();
    }
}

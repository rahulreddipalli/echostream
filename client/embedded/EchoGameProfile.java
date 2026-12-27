package com.limelight.preferences;

import android.app.Activity;
import android.content.Context;
import android.content.SharedPreferences;
import androidx.preference.PreferenceManager;
import com.limelight.EditProfileActivity;
import java.util.Collections;
import java.util.HashMap;
import java.util.Map;
import java.util.Set;

public final class EchoGameProfile {
    public static final String EXTRA = "com.nightshift.echo.GAME_PROFILE";

    public static final String RESOLUTION = "com.nightshift.echo.STREAM_RESOLUTION";

    static final int[] BUTTON_CODES = {96, 97, 99, 100, 102, 103, 106, 107};
    static final String BUTTON_PREFIX = "echo_button_";

    private static final Set<String> OVERRIDES = overrideKeys();

    private static Set<String> overrideKeys() {
        Set<String> keys = new java.util.HashSet<>();
        for (EchoSettingsPages.Page page : EchoSettingsPages.ALL)
            Collections.addAll(keys, page.game);
        Collections.addAll(keys, "edit_diy_w_h", "custom_refresh_rate", "edit_diy_bitrate");
        return keys;
    }

    static boolean allowsOverride(String key) {
        if (key == null) return false;
        if (OVERRIDES.contains(key)) return true;
        for (int code : BUTTON_CODES) if ((BUTTON_PREFIX + code).equals(key)) return true;
        return false;
    }

    private static Map<String, ?> gameValues(Context context, String id) {
        Map<String, Object> values = new HashMap<>(stored(context, id).getAll());
        // Retain older saved preferences on disk while taking global values for retired overrides.
        values.keySet().removeIf(key -> !allowsOverride(key));
        if (values.keySet().stream().anyMatch(key -> key.startsWith(BUTTON_PREFIX)))
            effectiveButtons(context, id).forEach((source, target) -> values.put(BUTTON_PREFIX + source, target));
        return values;
    }

    /** Resolve a one-to-one layout while keeping unmodified rows inherited. */
    static Map<Integer, Integer> effectiveButtons(Context context, String id) {
        SharedPreferences global = PreferenceManager.getDefaultSharedPreferences(context);
        SharedPreferences game = id == null ? null : stored(context, id);
        Map<Integer, Integer> result = new java.util.LinkedHashMap<>();
        Set<Integer> free = new java.util.LinkedHashSet<>();
        for (int code : BUTTON_CODES) free.add(code);
        if (game != null) {
            for (int code : BUTTON_CODES) {
                int target = game.getInt(BUTTON_PREFIX + code, -1);
                if (free.remove(target)) result.put(code, target);
            }
        }
        for (int code : BUTTON_CODES) {
            if (result.containsKey(code)) continue;
            int target = global.getInt(BUTTON_PREFIX + code, code);
            if (free.remove(target)) result.put(code, target);
        }
        for (int code : BUTTON_CODES) {
            if (result.containsKey(code)) continue;
            int target = free.iterator().next();
            free.remove(target);
            result.put(code, target);
        }
        return result;
    }

    public static SharedPreferences stored(Context context, String id) {
        if (id == null || !id.matches("[0-9a-f]{64}"))
            throw new IllegalArgumentException("Invalid game profile");
        return context.getSharedPreferences("echo_game_" + id, Context.MODE_PRIVATE);
    }

    public static SharedPreferences editor(Context context, String id) {
        Map<String, Object> values = new HashMap<>(PreferenceManager
            .getDefaultSharedPreferences(context).getAll());
        values.putAll(gameValues(context, id));
        return new EditProfileActivity.InMemorySharedPreferences(values);
    }

    public static Map<String, ?> overrides(Context context) {
        if (!(context instanceof Activity)) return Collections.emptyMap();
        String id = ((Activity) context).getIntent().getStringExtra(EXTRA);
        if (id == null) return Collections.emptyMap();
        Map<String, Object> values = new HashMap<>(gameValues(context, id));
        String resolution = ((Activity) context).getIntent().getStringExtra(RESOLUTION);
        if (resolution != null) values.put("list_resolution", resolution);
        values.put("checkbox_resume_without_confirm", true);
        return values;
    }

    @SuppressWarnings("unchecked")
    static void put(SharedPreferences.Editor editor, String key, Object value) {
        if (value instanceof String) editor.putString(key, (String) value);
        else if (value instanceof Boolean) editor.putBoolean(key, (Boolean) value);
        else if (value instanceof Integer) editor.putInt(key, (Integer) value);
        else if (value instanceof Float) editor.putFloat(key, (Float) value);
        else if (value instanceof Long) editor.putLong(key, (Long) value);
        else if (value instanceof Set) editor.putStringSet(key, (Set<String>) value);
        else if (value == null) editor.remove(key);
        else throw new IllegalArgumentException("Unsupported setting type");
    }
}

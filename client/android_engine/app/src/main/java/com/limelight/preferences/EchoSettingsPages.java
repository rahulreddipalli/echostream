package com.limelight.preferences;

final class EchoSettingsPages {
    static final class Page {
        final String id, title, summary;
        final String[] basic, advanced, game;
        Page(String id, String title, String summary, String[] basic, String[] advanced, String[] game) {
            this.id = id; this.title = title; this.summary = summary;
            this.basic = basic; this.advanced = advanced; this.game = game;
        }
    }
    static final Page[] ALL = {
        new Page("video", "Video & display", "Resolution, refresh rate, HDR and orientation", new String[]{"list_resolution", "list_fps", "checkbox_enable_hdr", "checkbox_auto_orientation"}, new String[]{"checkbox_full_range", "checkbox_use_virtual_display", "checkbox_enable_fullexdisplay", "echo_host_refresh", "echo_phone_refresh"}, new String[]{"list_resolution", "list_fps", "checkbox_enable_hdr", "echo_host_refresh", "echo_phone_refresh"}),
        new Page("performance", "Streaming performance", "Bitrate, codec, frame pacing and metered networks", new String[]{"seekbar_bitrate_kbps", "video_format", "frame_pacing", "seekbar_metered_bitrate_kbps"}, new String[]{"checkbox_ultra_low_latency", "checkbox_prevent_packet_loss", "adaptive_presentation_lead", "echo_capture_policy"}, new String[]{"seekbar_bitrate_kbps", "video_format", "frame_pacing", "seekbar_metered_bitrate_kbps", "checkbox_ultra_low_latency", "adaptive_presentation_lead", "echo_capture_policy"}),
        new Page("audio", "Audio", "Stereo, surround sound and host playback", new String[]{"list_audio_config", "checkbox_host_audio"}, new String[]{"checkbox_enable_audiofx"}, new String[]{"list_audio_config"}),
        new Page("controller", "Controller", "Gamepads and vibration", new String[]{"seekbar_deadzone", "checkbox_multi_controller", "checkbox_enable_rumble", "seekbar_osc_opacity", "checkbox_mouse_emulation", "checkbox_gamepad_motion_sensors", "checkbox_vibrate_osc", "checkbox_show_guide_button", "option_reset_osc_preference"}, new String[]{"checkbox_usb_driver", "checkbox_usb_bind_all", "checkbox_enable_joyconfix", "checkbox_gamepad_motion_fallback", "checkbox_vibrate_fallback", "seekbar_vibrate_fallback_strength", "checkbox_enable_device_rumble"}, new String[]{"seekbar_deadzone", "checkbox_multi_controller", "checkbox_enable_rumble", "seekbar_osc_opacity", "checkbox_gamepad_motion_sensors", "checkbox_vibrate_osc", "checkbox_vibrate_fallback", "checkbox_enable_device_rumble"}),
        new Page("input", "Mouse & keyboard", "Cursor, gestures and trackpad sensitivity", new String[]{"checkbox_mouse_local_cursor", "checkbox_multi_touch_gestures", "checkbox_mouse_nav_buttons", "seekbar_trackpad_sensitivity_x", "seekbar_trackpad_sensitivity_y"}, new String[]{"checkbox_force_qwerty", "checkbox_right_alt_as_meta", "checkbox_ignore_synth_events", "checkbox_enable_commit_text", "keyboard_axi_list", "checkbox_enable_touch_sensitivity", "checkbox_enable_global_touch_sensitivity", "checkbox_enable_touch_sensitivity_rotation_auto"}, new String[]{"checkbox_mouse_local_cursor", "checkbox_multi_touch_gestures", "seekbar_trackpad_sensitivity_x", "seekbar_trackpad_sensitivity_y"}),
        new Page("host", "Host", "Game optimisation and private clipboard sync", new String[]{"checkbox_enable_sops", "checkbox_smart_clipboard_sync"}, new String[]{}, new String[]{}),
        new Page("interface", "Interface", "Quit confirmation, picture-in-picture and artwork", new String[]{"checkbox_enable_quit_dialog", "checkbox_enable_pip"}, new String[]{"checkbox_full_screen"}, new String[]{}),
        new Page("diagnostics", "Info & diagnostics", "Performance overlay, logging and debug information", new String[]{"checkbox_enable_perf_overlay", "checkbox_enable_perf_overlay_bottom", "pref_debug_info"}, new String[]{"checkbox_enable_perf_logging", "share_performance_logs"}, new String[]{}),
    };
    static final String HUB = "hub";
    static Page find(String route) {
        String id = route.split("/", 2)[0];
        for (Page p : ALL) if (p.id.equals(id)) return p;
        return null;
    }
    static String title(String route) {
        Page p = find(route);
        return p == null ? "Streaming settings" : route.endsWith("/advanced")
            ? "Advanced settings" : p.title;
    }
    static String subtitle(String route) {
        Page p = find(route);
        return p == null ? "EchoStream" : route.endsWith("/advanced") ? p.title : "Streaming settings";
    }
    static String parent(String route) {
        if (route.endsWith("/advanced")) return route.substring(0, route.indexOf('/'));
        return HUB;
    }
    private EchoSettingsPages() {}
}

package com.limelight.preferences;

/** Resolve profile values without mutating global or per-title preferences. */
public final class EchoSessionOptions {
    private EchoSessionOptions() {}

    public static final String ADAPTIVE_LEAD_KEY = "adaptive_presentation_lead";

    /** Resolve a saved title or global value without ever persisting a fallback. */
    public static String gameplayLead(Object saved) {
        if ("auto".equals(saved) || "10".equals(saved) || "12".equals(saved)) {
            return (String) saved;
        }
        return "11";
    }

    public static String leadNotice(Object saved) {
        if (saved == null || gameplayLead(saved).equals(saved)) return null;
        if ("budget_only".equals(saved)) {
            return "Adaptive C is benchmark-only. Gameplay uses 1.1 display periods.";
        }
        return "Saved lead unavailable. Gameplay uses 1.1 display periods.";
    }

    public static String launchTransport(String name) {
        if (name == null || name.isEmpty()) return null;
        if (name.startsWith("eth")) return "Ethernet";
        if (name.startsWith("wlan")) return "Wi-Fi";
        if (name.startsWith("rmnet")) return "Cellular";
        return "Unknown";
    }

    public static String capture(String requested, boolean benchmarkDefaults) {
        if ("source".equals(requested) || "legacy".equals(requested)) return requested;
        return benchmarkDefaults ? "source" : "legacy";
    }

    public static int displayHz(String option, float fps) {
        if ("match".equals(option)) return bounded(Math.round(fps));
        if ("double".equals(option)) return bounded(Math.round(fps * 2));
        try {
            return bounded(Integer.parseInt(option));
        } catch (NumberFormatException ignored) {
            return 0;
        }
    }

    private static int bounded(int hz) { return hz >= 24 && hz <= 480 ? hz : 0; }

    public static String pacing(int policy) {
        switch (policy) {
            case PreferenceConfiguration.FRAME_PACING_BALANCED: return "balanced";
            case PreferenceConfiguration.FRAME_PACING_ADAPTIVE: return "adaptive";
            case PreferenceConfiguration.FRAME_PACING_MAX_SMOOTHNESS: return "smoothest";
            case PreferenceConfiguration.FRAME_PACING_CAP_FPS: return "cap";
            default: return "latest";
        }
    }

    public static float phoneRate(float automatic, float highest, float explicitMode,
                                  int requested, boolean preferHighest) {
        if (preferHighest && highest > 0) return highest;
        if (explicitMode > 0) return explicitMode;
        // Respect intermediate rates accepted by Android without exceeding the panel.
        if (requested > 0 && requested <= highest + 0.5f) return requested;
        return automatic;
    }
}

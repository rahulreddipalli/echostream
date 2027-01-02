package com.limelight.preferences;

import java.util.Collections;
import java.util.Map;

/** Validate the Flutter benchmark request before allocating a session or touching the host. */
public final class EchoBenchmarkOptions {
    public final String mode, workload, capture, pacing, variant;
    public final boolean overrides, fullscreen, ultraLowLatency, deadlineFloor;
    public final int duration, hostHz, phoneHz, fps, mbps, lead;

    public EchoBenchmarkOptions(boolean benchmark, Map<?, ?> arguments) {
        Map<?, ?> input = benchmark ? arguments : Collections.emptyMap();
        // The original benchmark channel had no mode, including its lab sweeps.
        // Only a genuinely absent field uses that compatibility path.
        mode = !benchmark ? "gameplay" : option(input, "benchmarkMode", "experimental",
                "gameplay", "custom", "experimental");
        overrides = !"gameplay".equals(mode);
        workload = option(input, "benchmarkWorkload", "dynamic", "dynamic", "steady", "extreme", "cyberpunk");
        duration = integer(input, "benchmarkDurationSeconds", 10, 3600, 300);
        fullscreen = flag(input, "benchmarkFullscreen", false);

        // Even a stale experiment left in a gameplay request must not override the profile.
        Map<?, ?> test = overrides ? input : Collections.emptyMap();
        capture = option(test, "benchmarkCapture", "source", "legacy", "source");
        ultraLowLatency = flag(test, "benchmarkUltraLowLatency", false);
        String defaultPacing = flag(test, "balancedPacing", false) ? "balanced" : "latest";
        pacing = option(test, "benchmarkPacing", defaultPacing,
                "latest", "balanced", "adaptive", "smoothest");

        Object rawRates = test.containsKey("benchmarkRates")
                ? test.get("benchmarkRates") : Collections.emptyMap();
        if (!(rawRates instanceof Map)) throw unsupported("benchmarkRates");
        Map<?, ?> rates = (Map<?, ?>) rawRates;
        for (Object key : rates.keySet()) {
            if (!"host".equals(key) && !"phone".equals(key) && !"fps".equals(key) && !"mbps".equals(key)) {
                throw unsupported("benchmarkRates");
            }
        }
        hostHz = integer(rates, "host", 24, 480, 0);
        phoneHz = integer(rates, "phone", 24, 480, 0);
        fps = integer(rates, "fps", 24, 240, 0);
        mbps = integer(rates, "mbps", 1, 150, 0);

        boolean experimental = "experimental".equals(mode);
        String variantKey = "benchmarkAdaptiveVariant";
        String leadKey = "benchmarkAdaptiveLeadHundredths";
        String floorKey = "benchmarkDeadlineFloor";
        if (!"adaptive".equals(pacing) && (test.containsKey(variantKey) ||
                test.containsKey(leadKey) || test.containsKey(floorKey))) {
            throw new IllegalArgumentException("Select Adaptive pacing to test an Adaptive lead.");
        }
        if (test.containsKey(variantKey) && test.containsKey(leadKey)) {
            throw new IllegalArgumentException("Choose one Adaptive variant or a fixed lead.");
        }
        variant = option(test, variantKey, "device", "device", "budget_only", "stay", "small_budget");
        if (!experimental && ("stay".equals(variant) || "small_budget".equals(variant))) {
            throw unsupported(variantKey);
        }
        lead = integer(test, leadKey, 0, 120, -1);
        if (lead >= 0 && lead != 100 && lead != 110 && lead != 120 &&
                !(experimental && (lead == 0 || lead == 50 || lead == 60 || lead == 75 || lead == 90))) {
            throw unsupported(leadKey);
        }
        if (test.containsKey(floorKey) && lead < 0) throw unsupported(floorKey);
        boolean floor = flag(test, floorKey, true);
        deadlineFloor = lead >= 100 || (lead != 0 && floor);
    }

    /** Only mutate the session-local copy. Gameplay always uses its resolved profile. */
    public void apply(PreferenceConfiguration prefs) {
        if (!overrides) return;
        if (fps > 0) prefs.fps = fps;
        else if ("cyberpunk".equals(workload)) prefs.fps = 60;
        if (mbps > 0) prefs.bitrate = prefs.meteredBitrate = mbps * 1000;
        prefs.enableUltraLowLatency = ultraLowLatency;
        switch (pacing) {
            case "adaptive":
                prefs.framePacing = PreferenceConfiguration.FRAME_PACING_ADAPTIVE;
                prefs.adaptiveLeadAuto = lead < 0;
                prefs.benchmarkAdaptiveVariant = variant;
                prefs.benchmarkLeadHundredths = lead;
                prefs.benchmarkDeadlineFloor = deadlineFloor;
                break;
            case "smoothest":
                prefs.framePacing = PreferenceConfiguration.FRAME_PACING_MAX_SMOOTHNESS;
                break;
            case "balanced":
                prefs.framePacing = PreferenceConfiguration.FRAME_PACING_BALANCED;
                break;
            default:
                prefs.framePacing = PreferenceConfiguration.FRAME_PACING_MIN_LATENCY;
        }
    }

    private static IllegalArgumentException unsupported(String field) {
        return new IllegalArgumentException("Unsupported benchmark setting (" + field + ").");
    }

    private static String option(Map<?, ?> map, String key, String fallback, String... allowed) {
        if (!map.containsKey(key)) return fallback;
        Object value = map.get(key);
        for (String name : allowed) if (name.equals(value)) return name;
        throw unsupported(key);
    }

    private static boolean flag(Map<?, ?> map, String key, boolean fallback) {
        if (!map.containsKey(key)) return fallback;
        Object value = map.get(key);
        if (!(value instanceof Boolean)) throw unsupported(key);
        return (Boolean) value;
    }

    private static int integer(Map<?, ?> map, String key, int min, int max, int fallback) {
        if (!map.containsKey(key)) return fallback;
        Object value = map.get(key);
        if (!(value instanceof Integer) && !(value instanceof Long)) throw unsupported(key);
        long number = ((Number) value).longValue();
        if (number < min || number > max) {
            throw new IllegalArgumentException("Benchmark " + key + " must be between " + min + " and " + max + ".");
        }
        return (int) number;
    }
}

package com.limelight.preferences;

import java.util.HashMap;
import java.util.Map;
import org.junit.Test;

import static org.junit.Assert.*;

public class EchoBenchmarkOptionsTest {
    private static EchoBenchmarkOptions parse(Map<?, ?> input) {
        return new EchoBenchmarkOptions(true, input);
    }

    private static void rejected(Map<?, ?> input) {
        assertThrows(IllegalArgumentException.class, () -> parse(input));
    }

    @Test public void ordinaryAndProfileLaunchIgnoreAllStaleOverrides() {
        Map<String, Object> input = new HashMap<>();
        input.put("benchmarkMode", "gameplay");
        input.put("benchmarkPacing", "adaptive");
        input.put("benchmarkAdaptiveVariant", "budget_only");
        input.put("benchmarkAdaptiveLeadHundredths", 60);
        input.put("benchmarkCapture", 1);
        input.put("benchmarkRates", Map.of("fps", 23.976, "phone", 999));
        input.put("benchmarkUltraLowLatency", true);
        input.put("benchmarkWorkload", "cyberpunk");
        for (boolean benchmark : new boolean[]{false, true}) {
            EchoBenchmarkOptions opts = new EchoBenchmarkOptions(benchmark, input);
            assertEquals("gameplay", opts.mode);
            assertFalse(opts.overrides);
            assertEquals(0, opts.fps);
            assertEquals(0, opts.phoneHz);
            assertEquals(benchmark ? "cyberpunk" : "dynamic", opts.workload);
            PreferenceConfiguration prefs = new PreferenceConfiguration();
            prefs.framePacing = PreferenceConfiguration.FRAME_PACING_CAP_FPS;
            prefs.fps = 59.94f;
            prefs.bitrate = 7755;
            prefs.meteredBitrate = 4411;
            prefs.adaptiveLeadTenths = 12;
            prefs.enableUltraLowLatency = false;
            opts.apply(prefs);
            assertEquals(59.94f, prefs.fps, 0);
            assertEquals(7755, prefs.bitrate);
            assertEquals(4411, prefs.meteredBitrate);
            assertEquals(PreferenceConfiguration.FRAME_PACING_CAP_FPS, prefs.framePacing);
            assertEquals(12, prefs.adaptiveLeadTenths);
            assertFalse(prefs.enableUltraLowLatency);
        }
    }

    @Test public void unknownModesAndMalformedTypesCannotSelectAWorkload() {
        for (Object mode : new Object[]{"", "lab", "Custom", 123, false}) {
            rejected(Map.of("benchmarkMode", mode));
        }
        Map<String, Object> nullMode = new HashMap<>();
        nullMode.put("benchmarkMode", null);
        rejected(nullMode);
        rejected(Map.of("benchmarkWorkload", "missing"));
        rejected(Map.of("benchmarkPacing", "maximum"));
        rejected(Map.of("benchmarkCapture", "auto"));
        rejected(Map.of("benchmarkDurationSeconds", 3601));
        rejected(Map.of("benchmarkDurationSeconds", 9));
        rejected(Map.of("benchmarkFullscreen", 1));
        rejected(Map.of("benchmarkUltraLowLatency", "true"));
        rejected(Map.of("benchmarkRates", "120 Hz"));
        rejected(Map.of("benchmarkRates", Map.of("hz", 90)));
        assertEquals(10, parse(Map.of("benchmarkDurationSeconds", 10)).duration);
        assertEquals(3600, parse(Map.of("benchmarkDurationSeconds", 3600L)).duration);
    }

    @Test public void validNonPickerRatesAreExactAndBounded() {
        for (String key : new String[]{"fps", "host", "phone", "mbps"}) {
            int min = key.equals("mbps") ? 1 : 24;
            int max = key.equals("mbps") ? 150 : key.equals("fps") ? 240 : 480;
            for (Object bad : new Object[]{min-1, max+1, "60", 59.94, 90.0, Long.MAX_VALUE,
                    Double.NaN, Double.POSITIVE_INFINITY, true}) {
                rejected(Map.of("benchmarkRates", Map.of(key, bad)));
            }
            for (int value : new int[]{min, 73, max}) {
                EchoBenchmarkOptions opts = parse(Map.of("benchmarkRates", Map.of(key, value)));
                assertEquals(value, opts.hostHz+opts.phoneHz+opts.mbps+opts.fps);
            }
        }
        EchoBenchmarkOptions opts = parse(Map.of("benchmarkWorkload", "cyberpunk",
                "benchmarkMode", "custom", "benchmarkPacing", "smoothest",
                "benchmarkRates", Map.of("fps", 117L, "phone", 144, "mbps", 57, "host", 234)));
        PreferenceConfiguration prefs = new PreferenceConfiguration();
        opts.apply(prefs);
        assertEquals(117, prefs.fps, 0);
        assertEquals(144, opts.phoneHz);
        assertEquals(234, opts.hostHz);
        assertEquals(57000, prefs.bitrate);
        assertEquals(57000, prefs.meteredBitrate);
        assertEquals(PreferenceConfiguration.FRAME_PACING_MAX_SMOOTHNESS, prefs.framePacing);
    }

    @Test public void legacyModeOmissionAndPacingRemainCompatible() {
        EchoBenchmarkOptions legacy = parse(Map.of("balancedPacing", true, "benchmarkWorkload", "cyberpunk"));
        assertEquals("balanced", legacy.pacing);
        assertEquals("experimental", legacy.mode);
        assertEquals(300, legacy.duration);
        PreferenceConfiguration prefs = new PreferenceConfiguration();
        legacy.apply(prefs);
        assertEquals(60, prefs.fps, 0);
        assertEquals("latest", parse(Map.of()).pacing);
        assertEquals(75, parse(Map.of("benchmarkPacing", "adaptive",
                "benchmarkAdaptiveLeadHundredths", 75)).lead);
    }

    @Test public void customAndExperimentalStayIsolated() {
        String modeKey = "benchmarkMode", leadKey = "benchmarkAdaptiveLeadHundredths";
        String pacingKey = "benchmarkPacing", variantKey = "benchmarkAdaptiveVariant";
        for (int lead : new int[]{0, 50, 60, 75, 90}) {
            rejected(Map.of(modeKey, "custom", pacingKey, "adaptive", leadKey, lead));
            EchoBenchmarkOptions opts = parse(Map.of(modeKey, "experimental", pacingKey, "adaptive",
                    leadKey, lead, "benchmarkDeadlineFloor", false));
            assertEquals(lead, opts.lead);
            assertFalse(opts.deadlineFloor);
        }
        for (String variant : new String[]{"stay", "small_budget"}) {
            rejected(Map.of(modeKey, "custom", pacingKey, "adaptive", variantKey, variant));
            assertEquals(variant, parse(Map.of(modeKey, "experimental", pacingKey, "adaptive",
                    variantKey, variant)).variant);
        }
        PreferenceConfiguration prefs = new PreferenceConfiguration();
        for (String mode : new String[]{"custom", "experimental"}) {
            for (int lead : new int[]{100, 110, 120}) {
                parse(Map.of(modeKey, mode, pacingKey, "adaptive", leadKey, lead)).apply(prefs);
                assertEquals(lead, prefs.benchmarkLeadHundredths);
                assertFalse(prefs.adaptiveLeadAuto);
            }
            parse(Map.of(modeKey, mode, pacingKey, "adaptive", variantKey, "budget_only")).apply(prefs);
            assertEquals("budget_only", prefs.benchmarkAdaptiveVariant);
            assertTrue(prefs.adaptiveLeadAuto);
            assertEquals(-1, prefs.benchmarkLeadHundredths);
        }
        rejected(Map.of(pacingKey, "adaptive", variantKey, "unknown"));
        rejected(Map.of(pacingKey, "adaptive", leadKey, 105));
        rejected(Map.of(pacingKey, "adaptive", leadKey, 110, variantKey, "stay"));
        rejected(Map.of(pacingKey, "balanced", leadKey, 110));
        rejected(Map.of(pacingKey, "adaptive", "benchmarkDeadlineFloor", false));
    }
}

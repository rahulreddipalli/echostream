package com.echostream.client;

import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;
import org.junit.Test;
import static org.junit.Assert.*;

public class EchoDisplayRequestTest {
    private static final boolean[] BOTH = {false, true};

    // Frozen pre-observer selection, independent of the production helper.
    private static float prior(float[] modes, float fps, int requested,
                               boolean highest, boolean adaptive, boolean api34) {
        float max = 0, supported = 0, explicit = 0, twice = 0;
        for (float rate : modes) {
            max = Math.max(max, rate);
            if (Math.abs(rate - requested) < 0.5f) explicit = rate;
            if (adaptive && Math.abs(rate - 2 * fps) <= 0.004f * fps)
                twice = Math.max(twice, rate);
            if (api34 || rate <= fps) supported = Math.max(supported, rate);
        }
        if (highest && max > 0) return max;
        if (explicit > 0) return explicit;
        if (api34 && requested > 0 && requested <= max + 0.5f) return requested;
        return twice > 0 ? twice : Math.min(fps, supported);
    }

    @Test public void existingChoicesStayBitIdenticalAcrossDeviceAndStreamGrids() {
        float[][] panels = {{}, {60}, {60, 90}, {60, 120}, {60, 96, 120},
                {60, 119.88f, 120}, {120, 119.88f, 60}, {59.94f, 89.91f, 119.88f},
                {48, 60, 144, 165}, {24, 60, 120, 240, 480}};
        for (float[] panel : panels)
        for (float fps : new float[]{23.976f, 24, 30, 45, 50, 59.94f, 60, 72, 90, 119.88f, 120, 144, 240})
        for (int requested : new int[]{0, 24, 60, 90, 96, 120, 144, 165, 240, 480})
        for (boolean highest : BOTH)
        for (boolean adaptive : BOTH)
        for (boolean api34 : BOTH) {
            EchoDisplayRequest selection = new EchoDisplayRequest(1920, 1080, fps, adaptive,
                    requested, highest, api34);
            selection.consider(1280, 1080, 480);
            selection.consider(1920, 1200, 90);
            for (float rate : panel) selection.consider(1920, 1080, rate);
            float expected = prior(panel, fps, requested, highest, adaptive, api34);
            assertEquals(Float.floatToIntBits(expected), Float.floatToIntBits(selection.selectedHz()));
        }
    }

    @Test public void unavailableRateAndIntermediateHintAreDifferentOutcomes() {
        for (boolean api34 : BOTH) {
            EchoDisplayRequest choice = new EchoDisplayRequest(1080, 2400, 50, false, 90, false, api34);
            choice.consider(720, 1600, 90);
            choice.consider(1080, 2400, 60);
            choice.consider(1080, 2400, 120);
            choice.consider(1080, 2400, 120);
            Map<String, Object> report = new HashMap<>();
            choice.describe(report);
            assertEquals(api34 ? 90 : 0, choice.selectedHz(), 0);
            assertEquals(!api34, report.get("phoneRateFallback"));
            assertEquals(api34 ? "intermediate" : "no_preference", report.get("phoneRateSelection"));
            assertEquals(Arrays.asList(60f, 120f), report.get("matchingResolutionHz"));
            assertFalse(report.containsKey("reportedRefreshHz"));
        }
    }

    @Test public void fractionalListedModeAndAbsentHighestAreLabelled() {
        Map<String, Object> report = new HashMap<>();
        EchoDisplayRequest choice = new EchoDisplayRequest(1, 1, 60, true, 120, false, true);
        choice.consider(1, 1, 119.88f);
        choice.describe(report);
        assertEquals(false, report.get("phoneRateFallback"));
        assertEquals("listed", report.get("phoneRateSelection"));
        new EchoDisplayRequest(1, 1, 60, true, 0, true, true).describe(report);
        assertEquals(true, report.get("phoneRateFallback"));
    }

    @Test public void repeatedSamplesDoNotHideExcursionsOrChangesOfDisplay() {
        Map<String, Object> report = new HashMap<>();
        EchoDisplayRequest.History history = new EchoDisplayRequest.History();
        for (float rate : new float[]{0, Float.NaN, Float.POSITIVE_INFINITY})
            history.observe(0, rate, report);
        assertTrue(report.isEmpty());
        for (float rate : new float[]{60, 60, 120, 120, 60, 60}) history.observe(0, rate, report);
        assertEquals(60f, report.get("reportedRefreshHz"));
        assertEquals(2, report.get("displayOrRateChanges"));
        history.observe(1, 60, report);
        assertEquals(3, report.get("displayOrRateChanges"));
        new EchoDisplayRequest.History().observe(1, 60, report);
        assertEquals(0, report.get("displayOrRateChanges"));
    }
}

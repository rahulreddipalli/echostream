package com.limelight.nvstream;

import com.limelight.binding.video.EchoPerformanceTrace;
import java.util.Map;
import org.junit.Test;
import static org.junit.Assert.*;

public class StreamRateTest {
    @Test public void inheritedFloatProtocolStaysExact() {
        for (int rate = 24; rate <= 480; rate++) {
            assertEquals(rate, StreamConfiguration.encodeRate(rate));
            for (int delta : new int[]{1, 42, 456, 999}) {
                float fps = rate + delta / 1000f;
                assertEquals((int)(fps * 1000), StreamConfiguration.encodeRate(fps));
            }
        }
        assertEquals(59940, StreamConfiguration.encodeRate(60000f / 1001));
        assertEquals(119880, StreamConfiguration.encodeRate(120000f / 1001));
        assertEquals(59999, StreamConfiguration.encodeRate(Math.nextDown(60f)));
    }

    @Test public void reportsPreserveConfiguredRatesWithoutInventingAcceptance() {
        EchoPerformanceTrace trace = new EchoPerformanceTrace();
        float fps = 24000f / 1001;
        trace.configure(1920, 1080, fps);
        trace.setBenchmarkOptions("balanced", false, "dynamic", 60, 12500);
        trace.benchmarkWindow(1L, 60000000001L, true);
        assertFalse(trace.benchmarkReport(1L).containsKey("configuredRateToken"));
        trace.setConfiguredRateToken(StreamConfiguration.encodeRate(fps));
        for (Map<String, Object> report : java.util.Arrays.asList(
                trace.benchmarkLiveReport(1L, 2000000000L), trace.benchmarkReport(1L))) {
            assertEquals(fps, report.get("configuredFps"));
            assertEquals(23976, report.get("configuredRateToken"));
            assertEquals(12500, report.get("configuredBitrateKbps"));
            assertFalse(report.containsKey("acceptedFps"));
        }
    }
}

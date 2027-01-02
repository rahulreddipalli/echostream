package com.echostream.client;

import com.limelight.binding.video.EchoPerformanceTrace;
import java.net.SocketException;
import java.util.Collections;
import java.util.Map;
import org.junit.Test;
import static org.junit.Assert.*;

public class EchoIngressReportTest {
    private static final long[] FULL = {1, 5000000, 6960000000L, 5000000, 6960000000L, 0, 0, 7};

    @Test public void fullCoverageReportsOnlyTheClassAndPreservesTheLaunchObservation() {
        Map<String, Object> result = EchoIngressReport.summarize(FULL, index -> {
            assertEquals(7, index);
            return "wlan123";
        });
        assertEquals("single", result.get("videoIngressStatus"));
        assertEquals("Wi-Fi", result.get("videoIngressTransport"));
        assertEquals(6960000000L, result.get("videoIngressBytes"));
        assertFalse(result.toString().contains("wlan123"));
        EchoPerformanceTrace trace = new EchoPerformanceTrace();
        trace.configure(1920, 1080, 60);
        trace.setBenchmarkOptions("adaptive", true, "dynamic", 60, 50000);
        trace.benchmarkWindow(1L, 60000000001L, true);
        trace.setContext(Collections.singletonMap("launchTransport", "Ethernet"));
        assertFalse(trace.benchmarkReport(1L).containsKey("videoIngressStatus"));
        trace.addCompletedContext(Collections.singletonMap("benchmarkCleanup", "unconfirmed"));
        trace.addCompletedContext(result);
        Map<String, Object> saved = trace.benchmarkReport(1L);
        assertEquals("unconfirmed", saved.get("benchmarkCleanup"));
        assertEquals("Ethernet", saved.get("launchTransport"));
        assertEquals("Wi-Fi", saved.get("videoIngressTransport"));
    }

    @Test public void noLookupOnIncompleteMixedOrInvalidResults() {
        check("unavailable", null);
        check("unavailable", new long[]{1});
        check("unavailable", new long[8]);
        check("unavailable", new long[]{1, 3, 300, 4, 400, 0, 0, 7});
        check("unavailable", new long[]{1, 3, 300, 3, 300, 1, 0, 7});
        check("empty", new long[]{1, 0, 0, 0, 0, 0, 0, 0});
        check("partial", new long[]{1, 3, 300, 2, 200, 1, 0, 7});
        check("mixed", new long[]{1, 3, 300, 3, 300, 0, 2, 7});
        check("mixed", new long[]{1, 3, 300, 2, 100, 1, 1, 7});
        check("unresolved", new long[]{1, 3, 300, 3, 300, 0, 0, 0});
    }

    private static void check(String expected, long[] sample) {
        Map<String, Object> out = EchoIngressReport.summarize(sample, index -> {
            throw new AssertionError("unexpected index lookup");
        });
        assertEquals(expected, out.get("videoIngressStatus"));
        assertFalse(out.containsKey("videoIngressTransport"));
    }

    @Test public void formerOrUnrecognisedInterfaceRemainsUnresolved() {
        for (EchoIngressReport.Lookup lookup : new EchoIngressReport.Lookup[]{
                i -> null, i -> "tun1", i -> "unknown",
                i -> { throw new SocketException(); }, i -> { throw new SecurityException(); }}) {
            Map<String, Object> out = EchoIngressReport.summarize(FULL, lookup);
            assertEquals("unresolved", out.get("videoIngressStatus"));
            assertFalse(out.containsKey("videoIngressTransport"));
        }
    }
}

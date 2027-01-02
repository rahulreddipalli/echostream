package com.echostream.client;

import java.io.IOException;
import java.util.Arrays;
import java.util.Collections;
import java.util.Map;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.Test;
import static org.junit.Assert.*;

public class EchoCleanupStepsTest {
    @Test public void optionalFailuresDoNotPreventLaterStepsOrOverwriteSummary() {
        EchoCleanupSteps steps = new EchoCleanupSteps();
        AtomicInteger calls = new AtomicInteger();
        assertFalse(steps.run("trace_write", () -> { throw new IOException("private path"); }));
        Map<String, Object> result = steps.report("1", () -> Collections.singletonMap("receivedFps", 60));
        assertTrue(steps.run("network_counters", calls::incrementAndGet));
        assertFalse(steps.run("marker", () -> { throw new SecurityException(); }));
        assertFalse(steps.run("texture", () -> { throw new IllegalStateException(); }));
        assertTrue(steps.run("window", calls::incrementAndGet));
        steps.annotate(result);
        assertFalse(steps.run("reply", () -> { throw new IllegalStateException(); }));
        assertTrue(steps.run("waiting", calls::incrementAndGet));
        assertEquals(3, calls.get());
        assertEquals(60, result.get("receivedFps"));
        assertEquals(Arrays.asList("trace_write", "marker", "texture"), result.get("cleanupFailures"));
        assertFalse(result.toString().contains("private"));
    }

    @Test public void brokenSummaryIsIdentifiedWithoutFabricatedMetrics() {
        EchoCleanupSteps steps = new EchoCleanupSteps();
        Map<String, Object> result = steps.report("42", () -> { throw new UnsatisfiedLinkError(); });
        steps.annotate(result);
        assertEquals("42", result.get("presentationRunId"));
        assertEquals("unavailable", result.get("frameSummaryStatus"));
        assertEquals(false, result.get("frameTracePublished"));
        assertFalse(result.containsKey("receivedFps"));
        assertEquals(Collections.singletonList("summary"), result.get("cleanupFailures"));
        assertTrue(new EchoCleanupSteps().failures.isEmpty());
    }
}

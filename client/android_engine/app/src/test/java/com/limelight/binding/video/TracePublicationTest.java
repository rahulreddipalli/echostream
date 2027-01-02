package com.limelight.binding.video;

import java.io.File;
import java.io.IOException;
import java.io.RandomAccessFile;
import java.util.Map;
import org.junit.Rule;
import org.junit.Test;
import org.junit.rules.TemporaryFolder;
import static org.junit.Assert.*;

public class TracePublicationTest {
    @Rule public TemporaryFolder files = new TemporaryFolder();

    private EchoPerformanceTrace sample() throws IOException {
        EchoPerformanceTrace trace = new EchoPerformanceTrace();
        trace.configure(1920, 1080, 60);
        trace.setBenchmarkOptions("adaptive", true, "dynamic", 100, 50000);
        trace.benchmarkWindow(1L, 100000000001L, true);
        for (int frame = 1; frame <= 6000; frame++) trace.decodeUnit(frame, 1, 2, 3);
        trace.spool(files.getRoot());
        assertTrue(spool(trace).isFile());
        return trace;
    }

    private File spool(EchoPerformanceTrace trace) {
        return new File(files.getRoot(), "android-" + trace.runId() + ".events");
    }

    @Test public void successfulRenameReleasesSpoolEvenWhenPacketExportIsUnavailable() throws Exception {
        EchoPerformanceTrace trace = sample();
        trace.write(files.getRoot(), path -> false);
        assertFalse(spool(trace).exists());
        Map<String, Object> report = trace.benchmarkReport(1L);
        assertEquals(true, report.get("frameTracePublished"));
        assertEquals(false, report.get("receiptTraceWritten"));
        assertEquals("aggregated", report.get("frameSummaryStatus"));
        assertEquals(60.0, report.get("receivedFps"));
    }

    @Test public void unavailableFolderRecoversCompleteSummaryFromSpoolAndTail() throws Exception {
        EchoPerformanceTrace trace = sample();
        try {
            trace.write(files.newFile(), path -> true);
            fail("A file cannot contain the trace");
        } catch (IOException expected) {}
        assertTrue(spool(trace).isFile());
        Map<String, Object> report = trace.benchmarkReport(1L);
        assertEquals(false, report.get("frameTracePublished"));
        assertEquals("recovered", report.get("frameSummaryStatus"));
        assertEquals(60.0, report.get("receivedFps"));
        assertEquals(0, report.get("rendererDrops"));
    }

    @Test public void unreadableSpoolNeverBecomesZeroFpsOrZeroDrops() throws Exception {
        EchoPerformanceTrace trace = sample();
        try (RandomAccessFile file = new RandomAccessFile(spool(trace), "rw")) {
            file.setLength(42);
        }
        try {
            trace.write(files.getRoot(), path -> true);
            fail("Truncated spool");
        } catch (IOException expected) {}
        assertTrue(spool(trace).isFile());
        Map<String, Object> report = trace.benchmarkReport(1L);
        assertEquals("unavailable", report.get("frameSummaryStatus"));
        assertFalse(report.containsKey("receivedFps"));
        assertFalse(report.containsKey("rendererDrops"));
        assertEquals(50000, report.get("configuredBitrateKbps"));
    }

    @Test public void lateFailurePreservesSummaryWithoutClaimingPublication() throws Exception {
        EchoPerformanceTrace trace = sample();
        files.newFolder("android-" + trace.runId() + ".csv");
        try {
            trace.write(files.getRoot(), path -> false);
            fail("Expected rename failure");
        } catch (IOException expected) {}
        assertTrue(spool(trace).isFile());
        Map<String, Object> report = trace.benchmarkReport(1L);
        assertEquals(false, report.get("frameTracePublished"));
        assertEquals("aggregated", report.get("frameSummaryStatus"));
        assertEquals(60.0, report.get("receivedFps"));
    }

    @Test public void packetExportFailureDoesNotBlockTheFrameTrace() throws Exception {
        EchoPerformanceTrace trace = sample();
        trace.write(files.getRoot(), path -> {
            try (RandomAccessFile partial = new RandomAccessFile(path, "rw")) {
                partial.writeInt(5);
            } catch (IOException error) { throw new AssertionError(error); }
            throw new SecurityException();
        });
        Map<String, Object> report = trace.benchmarkReport(1L);
        assertEquals(false, report.get("receiptTraceWritten"));
        assertEquals(true, report.get("frameTracePublished"));
        String name = "android-" + trace.runId() + "-rx.bin";
        assertFalse(new File(files.getRoot(), name).exists());
        assertFalse(new File(files.getRoot(), name + ".tmp").exists());
    }
}

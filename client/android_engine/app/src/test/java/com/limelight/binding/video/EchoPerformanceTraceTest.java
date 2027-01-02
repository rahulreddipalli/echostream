package com.limelight.binding.video;

import java.util.HashMap;
import java.util.Map;
import org.junit.Test;
import static org.junit.Assert.*;

public class EchoPerformanceTraceTest {
    @Test public void recoveryEvidenceValidatesVersionAndCounts() {
        for (long[] invalid : new long[][]{null, {1}, {2,1,0,0,0,0,0}, {1,1,1,1,2,0,0},
                {1,1,0,0,0,1,1}, {1,0,1,0,0,1,0}, {1,1,1,0,0,0,-1}}) {
            EchoPerformanceTrace trace = new EchoPerformanceTrace();
            trace.recordRecovery(invalid);
            assertEquals(",recovery_path=unavailable",trace.rateMetadata());
        }
        EchoPerformanceTrace trace = new EchoPerformanceTrace();
        trace.recordRecovery(new long[]{1,1,1,2,0,4,3});
        String header = trace.rateMetadata();
        assertTrue(header.contains(",recovery_path=strict_idr,strict_guard_build=true"));
        assertTrue(header.contains(",speculative_frames=2,speculative_assembled=0"));
        assertTrue(header.contains(",deferred_frames=4,deferred_assembled=3"));
        EchoPerformanceTrace other = new EchoPerformanceTrace();
        other.recordRecovery(new long[]{1,0,0,1,1,0,0});
        assertTrue(other.rateMetadata().contains(",recovery_path=rfi,strict_guard_build=false"));
    }
    @Test public void audioEvidenceUsesScalarAllowlist() {
        EchoPerformanceTrace trace = new EchoPerformanceTrace();
        Map<String, Object> context = new HashMap<>();
        context.put("audioEvidence", "complete");
        context.put("audioSampleHz", 48000);
        context.put("audioRequestedLowLatency", false);
        context.put("audioWrittenFrames", 480L);
        context.put("audioRouteName", "private");
        trace.addCompletedContext(context);
        String header = trace.rateMetadata();
        assertTrue(header.contains(",audio_evidence=complete"));
        assertTrue(header.contains(",audio_sample_hz=48000"));
        assertTrue(header.contains(",audio_requested_low_latency=false"));
        assertTrue(header.contains(",audio_written_frames=480"));
        assertFalse(header.contains("private"));
    }

    @Test public void headerIncludesScalarRateEvidenceOnly() {
        EchoPerformanceTrace trace = new EchoPerformanceTrace();
        assertEquals("", trace.rateMetadata());
        Map<String, Object> context = new HashMap<>();
        context.put("hostName", "private");
        context.put("clientDevice", "private");
        context.put("requestedPhoneHighest", false);
        context.put("requestedSurfaceHz", 119.88f);
        context.put("phoneRateSelection", "listed");
        context.put("phoneRateFallback", true);
        context.put("surfaceRateHint", "submitted");
        context.put("reportedRefreshHz", 60f);
        context.put("displayOrRateChanges", 2);
        context.put("nativeRenderer", "surface_view");
        trace.setContext(context);
        trace.setConfiguredRateToken(59940);
        assertEquals(",configured_rate_token=59940,requested_phone_highest=false,requested_surface_hz=119.88" +
                ",phone_rate_selection=listed,phone_rate_fallback=true,surface_rate_hint=submitted" +
                ",reported_refresh_hz=60.0,display_or_rate_changes=2,native_renderer=surface_view",
                trace.rateMetadata());
        context.put("nativeRenderer", "bad,other=value\n");
        assertFalse(trace.rateMetadata().contains("native_renderer"));
        context.put("networkHint", "Wi-Fi");
        context.put("launchTransport", "Ethernet");
        context.put("meteredBitrateSelected", true);
        context.put("launchHintConflictSeen", true);
        context.put("interfaceName", "private");
        String header = trace.rateMetadata();
        assertTrue(header.contains(",network_hint=Wi-Fi,launch_transport=Ethernet"));
        assertTrue(header.contains(",launch_hint_conflict_seen=true,metered_bitrate_selected=true"));
        assertFalse(header.contains("private"));
        assertFalse(header.contains("stamp_audit"));
        trace.addCompletedContext(java.util.Collections.singletonMap("stampAudit", "observed"));
        trace.addCompletedContext(java.util.Collections.singletonMap("stampMaxBackNs", 123L));
        trace.addCompletedContext(java.util.Collections.singletonMap("stampRawWall", "private"));
        assertTrue(trace.rateMetadata().contains(",stamp_audit=observed,stamp_max_back_ns=123"));
        assertFalse(trace.rateMetadata().contains("private"));
        trace.addCompletedContext(java.util.Collections.singletonMap("benchmarkCleanup", "already_idle"));
        assertTrue(trace.rateMetadata().endsWith(",benchmark_cleanup=already_idle"));
        trace.recordSubmitAttempts(null);
        assertTrue(trace.rateMetadata().contains(",observed_submit_path=unavailable"));
        trace.recordSubmitAttempts(new long[]{0,0});
        assertTrue(trace.rateMetadata().contains(",observed_submit_path=unavailable"));
        trace.recordSubmitAttempts(new long[]{4096,0});
        assertTrue(trace.rateMetadata().contains(",observed_submit_path=direct,direct_submit_attempts=4096,queued_submit_attempts=0"));
        trace.recordSubmitAttempts(new long[]{0,2});
        assertTrue(trace.rateMetadata().contains(",observed_submit_path=queued"));
        trace.recordSubmitAttempts(new long[]{3,2});
        assertTrue(trace.rateMetadata().contains(",observed_submit_path=mixed"));
    }
}

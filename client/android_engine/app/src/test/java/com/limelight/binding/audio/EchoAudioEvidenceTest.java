package com.limelight.binding.audio;

import java.util.Map;
import org.junit.Test;
import static org.junit.Assert.*;

public class EchoAudioEvidenceTest {
    private static EchoAudioEvidence stereo() {
        EchoAudioEvidence e = new EchoAudioEvidence();
        e.begin(48000, 2, 240, 1920, true, 768, 0, 3);
        return e;
    }

    @Test public void requestedDoesNotImplyAccepted() {
        EchoAudioEvidence e = stereo();
        e.record(0, 480, false, 480);
        e.finish(5);
        Map<String, Object> r = e.summary();
        assertEquals("complete", r.get("audioEvidence"));
        assertEquals(true, r.get("audioRequestedLowLatency"));
        assertEquals(0, r.get("audioPerformanceMode"));
        assertEquals(480, r.get("audioRequestedFrames"));
        assertEquals(768, r.get("audioBufferFrames"));
        assertEquals(240L, r.get("audioWrittenFrames"));
        assertEquals(2, r.get("audioUnderrunsDelta"));
    }

    @Test public void zeroPartialAndNegativeWritesKeepExactUnits() {
        EchoAudioEvidence e = stereo();
        for (int value : new int[]{480, 0, 80, -6}) e.record(35, 480, false, value);
        e.finish(3);
        Map<String, Object> r = e.summary();
        assertEquals(4L, r.get("audioCallbacks"));
        assertEquals(2L, r.get("audioPartialWrites"));
        assertEquals(1L, r.get("audioWriteErrors"));
        assertEquals(280L, r.get("audioWrittenFrames"));
        assertEquals(0, r.get("audioUnderrunsDelta"));
    }

    @Test public void burstsAndUnresolvedTail() {
        EchoAudioEvidence e = stereo();
        for (int ms : new int[]{0,55,50,40,35,40,0,60,50}) {
            e.record(ms, 480, ms >= 40, ms >= 40 ? 0 : 480);
        }
        e.finish(2);
        Map<String, Object> r = e.summary();
        assertEquals(60, r.get("audioPendingPeakMs"));
        assertEquals(6L, r.get("audioSkipped"));
        assertEquals(3L, r.get("audioSkipBursts"));
        assertEquals(3L, r.get("audioLongestSkip"));
        assertEquals(2L, r.get("audioTrailingSkips"));
        assertEquals(720L, r.get("audioWrittenFrames"));
        assertFalse(r.containsKey("audioUnderrunsDelta"));
    }

    @Test public void noProbesAndSurround() {
        for (int frames : new int[]{240, 480, 960}) {
            EchoAudioEvidence e = new EchoAudioEvidence();
            e.begin(48000, 8, frames, 32 * frames, false, -1, -1, -1);
            e.record(0, frames * 8, false, frames * 8);
            e.finish(-1);
            Map<String, Object> r = e.summary();
            assertEquals((long) frames, r.get("audioWrittenFrames"));
            assertEquals(2 * frames, r.get("audioRequestedFrames"));
            for (String key : new String[]{"audioBufferFrames", "audioPerformanceMode",
                    "audioUnderrunsEnd", "audioUnderrunsDelta"}) assertFalse(r.containsKey(key));
        }
    }

    @Test public void noObservationIsNeverZeroLoss() {
        assertEquals("no_setup", new EchoAudioEvidence().summary().get("audioEvidence"));
        EchoAudioEvidence e = stereo();
        assertEquals("incomplete", e.summary().get("audioEvidence"));
        e.finish(3);
        assertEquals("no_callbacks", e.summary().get("audioEvidence"));
        assertFalse(e.summary().containsKey("audioSkipped"));
        e.finish(5);
        assertEquals("invalid", e.summary().get("audioEvidence"));
    }

    @Test public void impossibleSamplesInvalidateSession() {
        for (int written : new int[]{481, 3}) {
            EchoAudioEvidence e = stereo();
            e.record(0, 480, false, written);
            e.finish(0);
            assertEquals("invalid", e.summary().get("audioEvidence"));
            assertFalse(e.summary().containsKey("audioWrittenFrames"));
        }
        EchoAudioEvidence e = stereo();
        e.record(0, 481, false, 480);
        e.finish(2);
        assertEquals("invalid", e.summary().get("audioEvidence"));
    }
}

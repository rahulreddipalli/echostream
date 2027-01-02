package com.limelight.binding.audio;

import java.util.HashMap;
import java.util.Map;

/** One benchmark connection. One decoder thread, sampled only after its native join. */
public final class EchoAudioEvidence {
    private enum State { NEW, ACTIVE, FINISHED, INVALID }
    private volatile State state = State.NEW;
    private int hz, channels, framesPerPacket, requestedFrames, bufferFrames, performanceMode;
    private boolean requestedLowLatency;
    private int startUnderruns, endUnderruns;
    // Publish the single decoder writer's counters before the teardown reader samples them.
    private volatile long callbacks;
    private long skipped, skipBursts, consecutiveSkips, longestSkip;
    private long writtenShorts, partial, errors;
    private int peakPendingMs;

    void begin(int rate, int count, int samplesPerChannel, int bufferBytes, boolean lowLatency,
               int observedFrames, int observedMode, int underruns) {
        if (state != State.NEW || rate <= 0 || count <= 0 || samplesPerChannel <= 0 ||
                bufferBytes <= 0 || bufferBytes % (2L * count) != 0) {
            state = State.INVALID;
            return;
        }
        hz = rate;
        channels = count;
        framesPerPacket = samplesPerChannel;
        requestedFrames = (int) (bufferBytes / (2L * count));
        bufferFrames = observedFrames;
        requestedLowLatency = lowLatency;
        performanceMode = observedMode;
        startUnderruns = underruns;
        state = State.ACTIVE;
    }

    // AudioTrack.write(short[]) returns interleaved shorts, not PCM frames.
    void record(int pendingMs, int offered, boolean skip, int written) {
        if (state != State.ACTIVE || pendingMs < 0 || offered != (long) channels * framesPerPacket ||
                written > offered || (skip && written != 0) || (written > 0 && written % channels != 0)) {
            state = State.INVALID;
            return;
        }
        peakPendingMs = Math.max(peakPendingMs, pendingMs);
        if (skip) {
            if (consecutiveSkips++ == 0) skipBursts++;
            longestSkip = Math.max(longestSkip, consecutiveSkips);
            skipped++;
            callbacks++;
            return;
        }
        consecutiveSkips = 0;
        if (written < 0) {
            errors++;
        } else {
            if (written < offered) partial++;
            writtenShorts += written;
        }
        callbacks++;
    }

    void finish(int underruns) {
        endUnderruns = underruns;
        state = state == State.ACTIVE ? State.FINISHED : State.INVALID;
    }

    public Map<String, Object> summary() {
        Map<String, Object> out = new HashMap<>();
        State snapshot = state;
        if (snapshot != State.FINISHED) {
            out.put("audioEvidence", snapshot == State.NEW ? "no_setup" :
                    snapshot == State.INVALID ? "invalid" : "incomplete");
            return out;
        }
        long count = callbacks;
        out.put("audioEvidence", count == 0 ? "no_callbacks" : "complete");
        out.put("audioSampleHz", hz);
        out.put("audioChannels", channels);
        out.put("audioFramesPerPacket", framesPerPacket);
        out.put("audioRequestedFrames", requestedFrames);
        out.put("audioRequestedLowLatency", requestedLowLatency);
        if (bufferFrames > 0) out.put("audioBufferFrames", bufferFrames);
        if (performanceMode >= 0) out.put("audioPerformanceMode", performanceMode);
        if (endUnderruns >= 0) out.put("audioUnderrunsEnd", endUnderruns);
        if (startUnderruns >= 0 && endUnderruns >= startUnderruns) {
            out.put("audioUnderrunsDelta", endUnderruns - startUnderruns);
        }
        out.put("audioCallbacks", count);
        if (count != 0) {
            out.put("audioPendingPeakMs", peakPendingMs);
            out.put("audioSkipped", skipped);
            out.put("audioSkipBursts", skipBursts);
            out.put("audioLongestSkip", longestSkip);
            out.put("audioTrailingSkips", consecutiveSkips);
            out.put("audioPartialWrites", partial);
            out.put("audioWriteErrors", errors);
            out.put("audioWrittenFrames", writtenShorts / channels);
        }
        return out;
    }
}

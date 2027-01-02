package com.limelight.binding.video;

import com.limelight.nvstream.jni.MoonBridge;

import java.io.BufferedWriter;
import java.io.BufferedInputStream;
import java.io.BufferedOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.File;
import java.io.FileWriter;
import java.io.IOException;
import java.util.Arrays;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLongArray;
import java.util.concurrent.locks.ReentrantLock;

/** A bounded, opt-in diagnostic trace. All timestamps use Android CLOCK_MONOTONIC. */
public final class EchoPerformanceTrace {
    private static final int EVENT_LIMIT = 32768;
    private static final int PTS_SLOTS = 2048;
    private static final int OUTPUT_SLOTS = 256;
    private static final int CLOCK_LIMIT = 3700;
    private static final int RECENT_EVENTS = 8192;
    private static final int SPOOL_LIMIT = 6_000_000;

    private final long startedNs = System.nanoTime();
    private final ReentrantLock lock = new ReentrantLock();
    private final AtomicInteger dropped = new AtomicInteger();
    private final AtomicInteger clockFailures = new AtomicInteger();
    private final AtomicInteger balancedSubmissions = new AtomicInteger();
    private final AtomicInteger adaptiveSubmissions = new AtomicInteger();
    private final AtomicInteger laterSlotSubmissions = new AtomicInteger();
    private final long[] times = new long[EVENT_LIMIT];
    private final long[] details = new long[EVENT_LIMIT];
    private final int[] frames = new int[EVENT_LIMIT];
    private final byte[] stages = new byte[EVENT_LIMIT];
    private final long[] inputPts = new long[PTS_SLOTS];
    private final int[] inputFrames = new int[PTS_SLOTS];
    private final AtomicLongArray outputPts = new AtomicLongArray(OUTPUT_SLOTS);
    private final ClockSample[] clockSamples = new ClockSample[CLOCK_LIMIT];
    private boolean sealed;
    private int size, clockCount, unknown, width, height, codec;
    private float fps;
    private String decoder = "";
    private volatile long measurementStart;
    private long measurementEnd;
    private long lastLiveFeedback;
    private int liveFreezes;
    private boolean surfaceView;
    private String benchmarkPacing;
    private int adaptiveLead;
    private String adaptivePolicy = "floor";

    private int hostHz, phoneHz;
    public void setDisplayRequests(int host, int phone) {
        hostHz = host;
        phoneHz = phone;
    }

    public void setAdaptiveVariant(String variant) {
        adaptiveLead = -1;
        adaptivePolicy = variant;
    }

    public void setAdaptiveLead(int hundredths, boolean floor) {
        adaptiveLead = hundredths;
        adaptivePolicy = hundredths < 0 ? "device" : hundredths == 0 ? "immediate" : floor ? "floor" : "direct";
    }
    private boolean benchmarkUltraLowLatency;
    private volatile Boolean qtiLowLatencyHint;
    private File eventSpool;
    private int spooledEvents;
    private Map<String, Object> completedSummary;
    private boolean frameTracePublished;
    private Boolean receiptTraceWritten;
    private String workload;
    private int durationSeconds;
    private int configuredBitrate;
    private volatile int configuredRateToken;
    private volatile Map<String, Object> context = java.util.Collections.emptyMap();

    public EchoPerformanceTrace() {
        Arrays.fill(inputPts, Long.MIN_VALUE);
        for (int i = 0; i < OUTPUT_SLOTS; i++) outputPts.set(i, Long.MIN_VALUE);
    }

    public String runId() { return Long.toString(startedNs); }

    public void configure(int width, int height, float fps) {
        this.width = width;
        this.height = height;
        this.fps = fps;
    }

    public void decoder(int codec, String decoder, boolean qtiLowLatencyHint) {
        this.codec = codec;
        this.decoder = decoder;
        this.qtiLowLatencyHint = qtiLowLatencyHint;
    }

    public static final class ClockSample {
        final long session, clientStart, hostReceive, hostSend, clientEnd;
        final long encodedBytes, encoderKbps;
        final VideoSendSample videoSend;

        public ClockSample(long session, long clientStart, long hostReceive, long hostSend, long clientEnd,
                           long encodedBytes, long encoderKbps, VideoSendSample videoSend) {
            this.session = session;
            this.clientStart = clientStart;
            this.hostReceive = hostReceive;
            this.hostSend = hostSend;
            this.clientEnd = clientEnd;
            this.encodedBytes = encodedBytes;
            this.encoderKbps = encoderKbps;
            this.videoSend = videoSend;
        }
    }

    public static final class VideoSendSample {
        final long lastFrame, frames, packets, dataPackets, discontinuities;

        public VideoSendSample(long lastFrame, long frames, long packets, long dataPackets, long discontinuities) {
            this.lastFrame = lastFrame;
            this.frames = frames;
            this.packets = packets;
            this.dataPackets = dataPackets;
            this.discontinuities = discontinuities;
        }
    }

    public void clockSample(ClockSample sample) {
        lock.lock();
        try {
            if (!sealed && clockCount < CLOCK_LIMIT) clockSamples[clockCount++] = sample;
        } finally {
            lock.unlock();
        }
    }

    public void clockFailure() {
        clockFailures.incrementAndGet();
    }

    private boolean begin() {
        if (lock.tryLock()) {
            if (!sealed && size < EVENT_LIMIT) return true;
            lock.unlock();
        }
        dropped.incrementAndGet();
        return false;
    }

    private void append(int frame, int stage, long time, long detail) {
        if (time == 0) return;
        if (size == EVENT_LIMIT) {
            dropped.incrementAndGet();
            return;
        }
        if (stage == 8 && measurementStart > 0 && time >= measurementStart) {
            if (lastLiveFeedback > 0 && time - lastLiveFeedback >= 100_000_000L) liveFreezes++;
            lastLiveFeedback = Math.max(lastLiveFeedback, time);
        }
        times[size] = time;
        details[size] = detail;
        frames[size] = frame;
        stages[size++] = (byte) stage;
    }

    public void decodeUnit(int frame, long firstPacket, long ready, long handoff) {
        if (!begin()) return;
        try {
            append(frame, 1, firstPacket, 0);
            append(frame, 2, ready, 0);
            append(frame, 3, handoff, 0);
        } finally {
            lock.unlock();
        }
    }

    private static int ptsSlot(long pts) {
        // The decoder PTS often has zeroes in the low digits. Mix high bits too.
        return ((int) (pts ^ (pts >>> 11) ^ (pts >>> 22))) & (PTS_SLOTS - 1);
    }

    public void input(int frame, long pts) {
        long now = System.nanoTime();
        if (!begin()) return;
        try {
            int i = ptsSlot(pts);
            inputPts[i] = pts;
            inputFrames[i] = frame;
            append(frame, 4, now, pts);
        } finally {
            lock.unlock();
        }
    }

    private void appendByPts(long pts, int stage, long time, long detail) {
        int i = ptsSlot(pts);
        if (pts != Long.MIN_VALUE && inputPts[i] == pts) {
            append(inputFrames[i], stage, time, detail);
        } else {
            unknown++;
        }
    }

    public void output(int index, long pts) {
        long now = System.nanoTime();
        if (index < OUTPUT_SLOTS) outputPts.set(index, pts);
        if (!begin()) return;
        try {
            appendByPts(pts, 5, now, pts);
        } finally {
            lock.unlock();
        }
    }

    public long takeOutputPts(int index) {
        return index < OUTPUT_SLOTS ? outputPts.getAndSet(index, Long.MIN_VALUE) : Long.MIN_VALUE;
    }

    public void queued(int frame) {
        if (benchmarkPacing == null || !begin()) return;
        try { append(frame, 21, System.nanoTime(), 0); }
        finally { lock.unlock(); }
    }

    public void adaptiveDecision(int index, long predicted, long deadline, boolean later,
                                 long earliest, long margin, int flags, long readyNs, long allowanceNs) {
        if (benchmarkPacing == null || index >= OUTPUT_SLOTS || !begin()) return;
        try {
            long pts = outputPts.get(index);
            long now = System.nanoTime();
            appendByPts(pts, 22, now, predicted);
            appendByPts(pts, 23, now, deadline);
            appendByPts(pts, 24, now, later ? 1 : 0);
            if (earliest != 0) appendByPts(pts, 25, now, earliest);
            if (margin != 0) appendByPts(pts, 26, now, margin);
            if (flags != 0) appendByPts(pts, 27, now, flags);
            appendByPts(pts, 28, now, readyNs);
            if (allowanceNs > 0) appendByPts(pts, 29, now, allowanceNs);
        } finally { lock.unlock(); }
    }

    public void release(long pts, boolean render, long time, long targetNs) {
        if (!begin()) return;
        try {
            appendByPts(pts, render ? 6 : 7, time, targetNs);
        } finally {
            lock.unlock();
        }
    }

    public void rendered(long pts, long time) {
        if (!begin()) return;
        try {
            appendByPts(pts, 8, time, pts);
        } finally {
            lock.unlock();
        }
    }

    public void textureConsumed(long surfaceTimestampNs) {
        long time = System.nanoTime();
        if (surfaceTimestampNs <= 0 || !begin()) return;
        try {
            // The SurfaceTexture exposes the producer timestamp. Resolve it
            // against the decoder's release records after the measurement.
            append(0, 10, time, surfaceTimestampNs);
        } finally {
            lock.unlock();
        }
    }

    public void markBenchmarkStart(long startNs) {
        measurementStart = startNs;
    }

    public void benchmarkWindow(long startNs, long endNs, boolean surfaceView) {
        measurementStart = startNs;
        measurementEnd = endNs;
        this.surfaceView = surfaceView;
    }

    public void setBenchmarkOptions(String pacing, boolean ultraLowLatency, String workload,
                                    int durationSeconds, int configuredBitrate) {
        this.workload = workload;
        this.durationSeconds = durationSeconds;
        this.configuredBitrate = configuredBitrate;
        benchmarkPacing = pacing;
        benchmarkUltraLowLatency = ultraLowLatency;
    }

    /** Raw client stream configuration. This is not a server acknowledgement. */
    public void setConfiguredRateToken(int token) {
        configuredRateToken = token;
    }

    public void recordAdaptiveSubmission(boolean laterSlot) {
        adaptiveSubmissions.incrementAndGet();
        if (laterSlot) laterSlotSubmissions.incrementAndGet();
    }

    public void recordBalancedSubmission() {
        balancedSubmissions.incrementAndGet();
    }

    public void displayRefresh(float rate) {
        if (!begin()) return;
        try {
            append(0, 20, System.nanoTime(), Math.round(rate * 1000));
        } finally {
            lock.unlock();
        }
    }

    public void setContext(Map<String, Object> snapshot) {
        context = snapshot;
    }

    /** Called by the cleanup worker after joining the native receive thread. */
    public void recordSubmitAttempts(long[] attempts) {
        Map<String, Object> result = new HashMap<>();
        String path = "unavailable";
        if (attempts != null && attempts.length == 2 && attempts[0] >= 0 && attempts[1] >= 0) {
            result.put("directSubmitAttempts", attempts[0]);
            result.put("queuedSubmitAttempts", attempts[1]);
            if (attempts[0] > 0) path = attempts[1] > 0 ? "mixed" : "direct";
            else if (attempts[1] > 0) path = "queued";
        }
        result.put("observedSubmitPath", path);
        addCompletedContext(result);
    }

    public void addCompletedContext(Map<String, Object> fields) {
        Map<String, Object> snapshot = new HashMap<>(context);
        snapshot.putAll(fields);
        context = snapshot;
    }

    /** One read per benchmark after joining native video. Completion is assembly only. */
    public void recordRecovery(long[] a) {
        Map<String, Object> result = new HashMap<>();
        if (a != null && a.length == 7 && a[0] == 1 &&
                (a[1] == 0 || a[1] == 1) && (a[2] == 0 || a[2] == 1) &&
                a[3] >= a[4] && a[4] >= 0 && a[5] >= a[6] && a[6] >= 0 &&
                (a[5] == 0 || (a[1] == 1 && a[2] == 1))) {
            result.put("recoveryPath", a[1] == 1 ? "strict_idr" : "rfi");
            result.put("strictGuardBuild", a[2] == 1);
            result.put("speculativeFrames", a[3]);
            result.put("speculativeAssembled", a[4]);
            result.put("deferredFrames", a[5]);
            result.put("deferredAssembled", a[6]);
        } else {
            result.put("recoveryPath", "unavailable");
        }
        addCompletedContext(result);
    }

    /** Only the diagnostics worker calls this during streaming. */
    public synchronized void spool(File directory) throws IOException {
        if (directory == null || sealed) return;
        long[] chunkTime;
        long[] chunkDetails;
        int[] chunkFrames;
        byte[] chunkStages;
        lock.lock();
        try {
            if (size < 2 * RECENT_EVENTS) return;
            int count = size - RECENT_EVENTS;
            chunkTime = Arrays.copyOf(times, count);
            chunkDetails = Arrays.copyOf(details, count);
            chunkFrames = Arrays.copyOf(frames, count);
            chunkStages = Arrays.copyOf(stages, count);
            System.arraycopy(times, count, times, 0, RECENT_EVENTS);
            System.arraycopy(details, count, details, 0, RECENT_EVENTS);
            System.arraycopy(frames, count, frames, 0, RECENT_EVENTS);
            System.arraycopy(stages, count, stages, 0, RECENT_EVENTS);
            size = RECENT_EVENTS;
        } finally {
            lock.unlock();
        }

        if (eventSpool == null) {
            eventSpool = new File(directory, "android-" + startedNs + ".events");
        }
        int first = spooledEvents;
        try (DataOutputStream output = new DataOutputStream(
                new BufferedOutputStream(new FileOutputStream(eventSpool, true)))) {
            for (int i = 0; i < chunkTime.length && spooledEvents < SPOOL_LIMIT; i++) {
                output.writeLong(chunkTime[i]);
                output.writeLong(chunkDetails[i]);
                output.writeInt(chunkFrames[i]);
                output.writeByte(chunkStages[i]);
                spooledEvents++;
            }
            output.flush();
        } catch (IOException error) {
            spooledEvents = first;
            // A partial record must never silently shift the remaining binary rows.
            try (java.io.RandomAccessFile output = new java.io.RandomAccessFile(eventSpool, "rw")) {
                output.setLength(first * 21L);
            }
            throw error;
        } finally {
            dropped.addAndGet(chunkTime.length - (spooledEvents - first));
        }
    }

    private static void writeRow(BufferedWriter output, BenchmarkAggregate aggregate,
                                 long time, long detail, int frame, int stage) throws IOException {
        if (output != null) output.write(time + "," + Integer.toUnsignedString(frame) + "," + stage + "," + detail + "\n");
        if (aggregate != null) aggregate.record(time, frame, stage);
    }

    // A failed publish can still yield a full summary using the exact same
    // event order and bounded histogram. Never summarize just the recent tail.
    private void replayRows(BufferedWriter output, BenchmarkAggregate aggregate) throws IOException {
        if (spooledEvents > 0) {
            try (DataInputStream input = new DataInputStream(
                    new BufferedInputStream(new FileInputStream(eventSpool)))) {
                for (int i = 0; i < spooledEvents; i++) {
                    writeRow(output, aggregate, input.readLong(), input.readLong(),
                            input.readInt(), input.readUnsignedByte());
                }
            }
        }
        for (int i = 0; i < size; i++) writeRow(output, aggregate, times[i], details[i], frames[i], stages[i]);
    }

    // Export only scalar policy observations, never device names, addresses or profile IDs.
    String rateMetadata() {
        StringBuilder fields = new StringBuilder();
        if (configuredRateToken > 0) fields.append(",configured_rate_token=").append(configuredRateToken);
        Map<String, Object> snapshot = context;
        for (String key : new String[]{"requestedPhoneHighest", "requestedSurfaceHz", "phoneRateSelection",
                "phoneRateFallback", "surfaceRateHint", "reportedRefreshHz", "displayOrRateChanges",
                "nativeRenderer", "networkHint", "networkHintSource", "networkHintChanges", "launchTransport",
                "launchHintConflict", "launchHintConflictSeen", "meteredBitrateSelected",
                "videoIngressStatus", "videoSocketReads", "videoSocketBytes", "videoIngressReads",
                "videoIngressBytes", "videoIngressTruncated", "videoIngressChanges", "videoIngressTransport",
                "stampAudit", "stampSamples", "stampInvalid", "stampPairs", "stampResets", "stampRawTies",
                "stampRawBack", "stampMappedBack", "stampTieBack", "stampOutside", "stampMaxWidthNs",
                "stampMaxBackNs",
                "observedSubmitPath", "directSubmitAttempts", "queuedSubmitAttempts",
                "recoveryPath", "strictGuardBuild", "speculativeFrames", "speculativeAssembled",
                "deferredFrames", "deferredAssembled",
                "audioEvidence", "audioSampleHz", "audioChannels", "audioFramesPerPacket",
                "audioRequestedFrames", "audioRequestedLowLatency", "audioBufferFrames",
                "audioPerformanceMode", "audioUnderrunsEnd", "audioUnderrunsDelta",
                "audioCallbacks", "audioPendingPeakMs", "audioSkipped", "audioSkipBursts",
                "audioLongestSkip", "audioTrailingSkips", "audioPartialWrites",
                "audioWriteErrors", "audioWrittenFrames",
                "benchmarkCleanup"}) {
            Object value = snapshot.get(key);
            if (value == null || !value.toString().matches("[A-Za-z0-9_.-]+")) continue;
            fields.append(',').append(key.replaceAll("([A-Z])", "_$1").toLowerCase(java.util.Locale.ROOT))
                    .append('=').append(value);
        }
        return fields.toString();
    }

    public void write(File directory) throws IOException {
        write(directory, path -> MoonBridge.exportReceipts(path));
    }

    synchronized void write(File directory, java.util.function.Predicate<String> export) throws IOException {
        lock.lock();
        try {
            sealed = true;
        } finally {
            lock.unlock();
        }
        String basename = "android-" + startedNs;
        File temporary = new File(directory, basename + ".csv.tmp");
        BenchmarkAggregate aggregate = benchmarkPacing == null ? null :
                new BenchmarkAggregate(measurementStart, measurementEnd, fps);
        try (BufferedWriter output = new BufferedWriter(new FileWriter(temporary))) {
            output.write("# schema=1,clock=android_monotonic_ns,run_id=" + startedNs +
                    ",width=" + width + ",height=" + height +
                    ",requested_fps=" + fps + ",codec=" + codec + ",decoder=" + decoder + rateMetadata() +
                    ",dropped=" + dropped.get() + ",unmatched_pts=" + unknown +
                    (benchmarkPacing != null ? ",pacing=" + benchmarkPacing +
                            ",ultra_low_latency=" + benchmarkUltraLowLatency +
                            ",requested_workload=" + workload + ",duration_seconds=" + durationSeconds +
                            ",requested_host_hz=" + hostHz + ",requested_phone_hz=" + phoneHz +
                            ("adaptive".equals(benchmarkPacing) ? ",adaptive_lead_policy=" + adaptivePolicy +
                                    (adaptiveLead >= 0 ? ",adaptive_lead_hundredths=" + adaptiveLead : "") +
                                    (adaptiveLead >= 0 && adaptiveLead % 10 == 0
                                            ? ",adaptive_lead_tenths=" + adaptiveLead / 10 : "") : "") +
                            ",configured_bitrate_kbps=" + configuredBitrate +
                            ",balanced_submissions=" + balancedSubmissions.get() : "") +
                    (benchmarkPacing != null && qtiLowLatencyHint != null ?
                            ",qti_low_latency_hint=" + qtiLowLatencyHint : "") +
                    ("adaptive".equals(benchmarkPacing) || adaptiveSubmissions.get() > 0 ?
                            ",adaptive_submissions=" + adaptiveSubmissions.get() +
                            ",adaptive_later_slot_submissions=" + laterSlotSubmissions.get() : "") +
                    (measurementStart > 0 ? ",benchmark_start_ns=" + measurementStart +
                            ",benchmark_end_ns=" + measurementEnd +
                            ",transport=" + context.get("transport") +
                            ",transport_source=" + context.get("transportSource") +
                            ",settings_mode=" + context.get("settingsMode") +
                            ",capture_request=" + context.get("captureRequest") +
                            ",capture_policy=" + context.get("capturePolicy") +
                            ",capture_override=" + context.get("captureOverride") +
                            ",fullscreen=" + Boolean.TRUE.equals(context.get("fullscreen")) +
                            ",renderer=" + (surfaceView ? "surface_view" : "flutter_texture") : "") + "\n");
            output.write("time_ns,frame,stage,value\n");
            replayRows(output, aggregate);
        }
        completedSummary = aggregate == null ? null : aggregate.summary();
        try (BufferedWriter output = new BufferedWriter(new FileWriter(new File(directory, basename + "-clock.csv")))) {
            output.write("# schema=1,failed_requests=" + clockFailures.get() + "\n");
            output.write("session,client_start_ns,host_receive_ns,host_send_ns,client_end_ns\n");
            for (int i = 0; i < clockCount; i++) {
                ClockSample s = clockSamples[i];
                output.write(s.session + "," + s.clientStart + "," + s.hostReceive + "," +
                        s.hostSend + "," + s.clientEnd + "\n");
            }
        }
        if (benchmarkPacing != null && measurementStart > 0) {
            writeNetworkWindows(directory, basename);
            File raw = new File(directory, basename + "-rx.bin");
            File pending = new File(directory, basename + "-rx.bin.tmp");
            try {
                receiptTraceWritten = export.test(pending.getAbsolutePath()) && pending.renameTo(raw);
            } catch (RuntimeException | UnsatisfiedLinkError unavailable) {
                receiptTraceWritten = false;
            } finally {
                // Never expose a partial EXR1 file under the companion's final name.
                if (Boolean.FALSE.equals(receiptTraceWritten)) {
                    try { pending.delete(); } catch (SecurityException ignored) {}
                }
            }
        }
        File finalTrace = new File(directory, basename + ".csv");
        if (!temporary.renameTo(finalTrace)) throw new IOException("Could not publish benchmark frame trace");
        frameTracePublished = true;
        if (eventSpool != null) eventSpool.delete();
        if (benchmarkPacing != null) pruneTraces(directory, finalTrace);
    }

    private static void pruneTraces(File directory, File current) {
        File[] frames = directory.listFiles((dir, name) -> name.matches("android-[0-9]{1,19}[.]csv"));
        if (frames == null) return;
        Arrays.sort(frames, (a, b) -> Long.compare(b.lastModified(), a.lastModified()));
        long retainedBytes = 0;
        int retainedRuns = 0;
        for (File trace : frames) {
            String name = trace.getName();
            String prefix = name.substring(0, name.length() - 4);
            File[] bundle = directory.listFiles((dir, n) -> n.equals(name) ||
                    n.equals(prefix + "-rx.bin") || n.equals(prefix + "-clock.csv") || n.equals(prefix + "-network.csv") ||
                    n.equals(prefix + "-presentation.json") || n.equals(prefix + "-live.json"));
            if (bundle == null) continue;
            long bytes = 0;
            for (File file : bundle) bytes += file.length();
            if (trace.equals(current) || (retainedRuns < 8 && retainedBytes + bytes <= 536_870_912L)) {
                retainedRuns++;
                retainedBytes += bytes;
            } else {
                for (File file : bundle) file.delete();
            }
        }
    }

    private boolean networkSampleInWindow(ClockSample sample, long startNs) {
        // Leave a packet-arrival grace interval before benchmark teardown.
        return sample.clientStart >= startNs && sample.clientEnd <= measurementEnd - 250_000_000L &&
                sample.videoSend != null;
    }

    private void writeNetworkWindows(File directory, String basename) throws IOException {
        try (BufferedWriter output = new BufferedWriter(
                new FileWriter(new File(directory, basename + "-network.csv")))) {
            output.write("# schema=1,client_clock=android_monotonic_ns,host_clock=host_steady_ns\n");
            output.write("session,first_frame,last_frame,client_first_request_ns,client_last_response_ns," +
                    "host_first_sample_ns,host_last_sample_ns,sent_packets,missing_packets," +
                    "sent_data_packets,missing_data_packets,recovered_data_packets,sent_frames,missing_frames\n");
            for (int i = 1; i < clockCount; i++) {
                ClockSample first = clockSamples[i - 1], last = clockSamples[i];
                if (!networkSampleInWindow(first, measurementStart) ||
                        !networkSampleInWindow(last, measurementStart)) continue;
                NetworkCounts counts = networkCounts(first, last);
                if (counts == null) continue;
                output.write(first.session + "," + (first.videoSend.lastFrame + 1) + "," +
                        last.videoSend.lastFrame + "," + first.clientStart + "," + last.clientEnd + "," +
                        first.hostSend + "," + last.hostSend + "," + counts.sentPackets + "," +
                        counts.missingPackets + "," + counts.sentData + "," + counts.missingData + "," +
                        counts.recoveredData + "," + counts.sentFrames + "," + counts.missingFrames + "\n");
            }
        }
    }

    /** Summarize the measured window after teardown, off the playback threads. */
    public synchronized Map<String, Object> benchmarkReport(long startNs) {
        Map<String, Object> report = benchmarkMetadata();
        report.put("frameTracePublished", frameTracePublished);
        if (receiptTraceWritten != null) report.put("receiptTraceWritten", receiptTraceWritten);
        if (completedSummary != null) {
            report.putAll(completedSummary);
            report.put("frameSummaryStatus", "aggregated");
        } else {
            BenchmarkAggregate recovered = new BenchmarkAggregate(startNs, measurementEnd, fps);
            try {
                replayRows(null, recovered);
                report.putAll(recovered.summary());
                report.put("frameSummaryStatus", "recovered");
            } catch (IOException | SecurityException error) {
                report.put("frameSummaryStatus", "unavailable");
            }
        }
        report.put("presentationRunId", runId());
        addClockMetrics(report, startNs, measurementEnd, false);
        addBenchmarkNetworkMetrics(startNs, report);
        return report;
    }

    /** Read the append-only prefix published before taking this snapshot. */
    public synchronized Map<String, Object> benchmarkLiveReport(long startNs, long nowNs) {
        if (!lock.tryLock()) return null;
        int publishedSize, freezes;
        try {
            if (sealed) return null;
            publishedSize = size;
            freezes = liveFreezes;
        } finally {
            lock.unlock();
        }
        Map<String, Object> metrics = summarizeBenchmark(Math.max(startNs, nowNs - 3_000_000_000L),
                nowNs, publishedSize, true);
        metrics.put("sampleTimeSeconds", (nowNs - startNs) / 1e9);
        metrics.put("suspectedFreezes", freezes);
        return metrics;
    }

    private Map<String, Object> benchmarkMetadata() {
        Map<String, Object> report = new HashMap<>();
        report.put("width", width);
        report.put("height", height);
        report.put("decoder", decoder);
        report.put("telemetryDrops", dropped.get());
        if (benchmarkPacing != null) {
            report.put("pacing", benchmarkPacing);
            if ("adaptive".equals(benchmarkPacing)) {
                if (adaptiveLead >= 0) report.put("adaptiveLeadHundredths", adaptiveLead);
                report.put("adaptiveLeadPolicy", adaptivePolicy);
                if (adaptiveLead >= 0 && adaptiveLead % 10 == 0) report.put("adaptiveLeadTenths", adaptiveLead / 10);
            }
            report.put("ultraLowLatency", benchmarkUltraLowLatency);
            if (qtiLowLatencyHint != null) report.put("qtiLowLatencyHint", qtiLowLatencyHint);
            report.put("workload", workload);
            report.put("durationSeconds", durationSeconds);
            report.put("configuredBitrateKbps", configuredBitrate);
            if (fps > 0) report.put("configuredFps", fps);
            if (configuredRateToken > 0) report.put("configuredRateToken", configuredRateToken);
            report.put("codec", codec);
            report.putAll(context);
        }
        return report;
    }

    private Map<String, Object> summarizeBenchmark(long startNs, long endNs, int eventCount, boolean live) {
        Map<String, Object> report = benchmarkMetadata();
        Map<Integer, Long> packet = new HashMap<>();
        Map<Integer, Long> input = new HashMap<>();
        List<Long> decode = new ArrayList<>();
        List<Long> render = new ArrayList<>();
        List<Long> feedbackTimes = new ArrayList<>();
        int received = 0, decoded = 0, submitted = 0, skipped = 0;
        for (int i = 0; i < eventCount; i++) {
            int frame = frames[i];
            long time = times[i];
            if (time < startNs || time >= endNs) continue;
            switch (stages[i]) {
                case 1: packet.put(frame, time); break;
                case 2: received++; break;
                case 4: input.put(frame, time); break;
                case 5:
                    decoded++;
                    addDuration(decode, input.get(frame), time);
                    break;
                case 6: submitted++; break;
                case 7: skipped++; break;
                case 8:
                    addDuration(render, packet.get(frame), time);
                    feedbackTimes.add(time);
                    break;
                default: break;
            }
        }
        double measuredSeconds = (endNs - startNs) / 1_000_000_000.0;
        if (measuredSeconds > 0) {
            report.put("receivedFps", received / measuredSeconds);
            report.put("decodedFps", decoded / measuredSeconds);
            report.put("submittedFps", submitted / measuredSeconds);
        }
        report.put("rendererDrops", skipped);
        putPercentiles(report, "decode", decode);
        putPercentiles(report, "receiveToSurface", render);
        feedbackTimes.sort(null);
        List<Long> intervals = new ArrayList<>();
        for (int i = 1; i < feedbackTimes.size(); i++) {
            intervals.add(feedbackTimes.get(i) - feedbackTimes.get(i - 1));
        }
        putPercentiles(report, "surfaceInterval", intervals);
        if (feedbackTimes.size() > 1) {
            long duration = feedbackTimes.get(feedbackTimes.size() - 1) - feedbackTimes.get(0);
            if (duration > 0 && !live) report.put("surfaceFps", intervals.size() * 1_000_000_000.0 / duration);
        }
        if (live && measuredSeconds > 0) {
            report.put("surfaceFps", feedbackTimes.size() / measuredSeconds);
        }
        addClockMetrics(report, startNs, endNs, live);
        return report;
    }

    private void addClockMetrics(Map<String, Object> report, long startNs, long endNs, boolean live) {
        ClockSample first = null, last = null;
        lock.lock();
        try {
            for (int i = 0; i < clockCount; i++) {
                ClockSample sample = clockSamples[i];
                if (sample.clientStart < startNs || sample.clientEnd > endNs - (live ? 250_000_000L : 0L) ||
                        sample.encodedBytes < 0) continue;
                if (first == null) first = sample;
                if (sample.session == first.session) last = sample;
            }
        } finally {
            lock.unlock();
        }
        if (first != null && last != null && last.hostSend > first.hostSend &&
                last.encodedBytes >= first.encodedBytes) {
            double seconds = (last.hostSend - first.hostSend) / 1_000_000_000.0;
            report.put("sampleSeconds", seconds);
            report.put("videoMbps", (last.encodedBytes - first.encodedBytes) * 8 / (seconds * 1_000_000));
            report.put("encoderMbps", last.encoderKbps / 1000.0);
            if (live && first.videoSend != null && last.videoSend != null) {
                NetworkCounts counts = networkCounts(first, last);
                if (counts != null) report.put("preFecPacketLossPct",
                        100.0 * counts.missingPackets / counts.sentPackets);
            }
        }
    }

    private void addBenchmarkNetworkMetrics(long startNs, Map<String, Object> report) {
        ClockSample first = null, last = null;
        lock.lock();
        try {
            for (int i = 0; i < clockCount; i++) {
                ClockSample sample = clockSamples[i];
                if (!networkSampleInWindow(sample, startNs)) continue;
                if (first == null) first = sample;
                if (sample.session == first.session) last = sample;
                else return;
            }
        } finally {
            lock.unlock();
        }
        if (first == null || last == null) return;
        NetworkCounts counts = networkCounts(first, last);
        if (counts == null) return;
        report.put("preFecPacketLossPct", 100.0 * counts.missingPackets / counts.sentPackets);
        report.put("sentPackets", counts.sentPackets);
        report.put("missingPackets", counts.missingPackets);
        report.put("sentFrames", counts.sentFrames);
        report.put("missingFrames", counts.missingFrames);
        report.put("hostToClientFrameLossPct", 100.0 * counts.missingFrames / counts.sentFrames);
        report.put("networkSampleSeconds", (last.hostSend - first.hostSend) / 1_000_000_000.0);
        if (counts.missingData > 0) {
            report.put("fecRecoveredDataPct", 100.0 * counts.recoveredData / counts.missingData);
        }
    }

    private static final class NetworkCounts {
        final long sentPackets, missingPackets, sentData, missingData, recoveredData, sentFrames, missingFrames;

        NetworkCounts(long sentPackets, long missingPackets, long sentData, long missingData,
                      long recoveredData, long sentFrames, long missingFrames) {
            this.sentPackets = sentPackets;
            this.missingPackets = missingPackets;
            this.sentData = sentData;
            this.missingData = missingData;
            this.recoveredData = recoveredData;
            this.sentFrames = sentFrames;
            this.missingFrames = missingFrames;
        }
    }

    private NetworkCounts networkCounts(ClockSample first, ClockSample last) {
        if (first.session != last.session || last.hostSend <= first.hostSend) return null;
        VideoSendSample start = first.videoSend, end = last.videoSend;
        long sentFrames = end.frames - start.frames;
        long sentPackets = end.packets - start.packets;
        long sentData = end.dataPackets - start.dataPackets;
        if (sentFrames <= 0 || sentPackets <= 0 || sentData <= 0 || sentData > sentPackets ||
                end.discontinuities != start.discontinuities || end.lastFrame - start.lastFrame != sentFrames) return null;

        int[] counts = MoonBridge.readBenchmarkNetwork(start.packets, end.packets,
                start.lastFrame + 1, end.lastFrame + 1);
        if (counts == null) return null;
        long missingPackets = sentPackets - counts[0];
        long missingData = sentData - counts[1];
        long missingFrames = sentFrames - counts[3];
        if (missingPackets < 0 || missingData < 0 || missingData > missingPackets ||
                missingFrames < 0 || counts[2] > missingData) return null;
        return new NetworkCounts(sentPackets, missingPackets, sentData, missingData,
                counts[2], sentFrames, missingFrames);
    }

    private static void addDuration(List<Long> values, Long start, long end) {
        if (start != null && end >= start) values.add(end - start);
    }

    private static void putPercentiles(Map<String, Object> report, String metric, List<Long> values) {
        values.sort(null);
        int count = values.size();
        if (count >= 2) report.put(metric + "P50", values.get((count - 1) / 2) / 1_000_000.0);
        if (count >= 20) report.put(metric + "P95", values.get((int) Math.ceil(count * 0.95) - 1) / 1_000_000.0);
        if (count >= 100) report.put(metric + "P99", values.get((int) Math.ceil(count * 0.99) - 1) / 1_000_000.0);
    }
}

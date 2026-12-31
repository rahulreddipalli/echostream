package com.limelight.binding.video;

import java.util.HashMap;
import java.util.Map;

/** Bounded final aggregation for the benchmark CSV as it is published. */
final class BenchmarkAggregate {
    private static final int SLOTS = 4096;
    private final long startNs;
    private final long endNs;
    private final long expectedIntervalNs;
    private final int[] packetFrames = new int[SLOTS];
    private final int[] inputFrames = new int[SLOTS];
    private final long[] packets = new long[SLOTS];
    private final long[] inputs = new long[SLOTS];
    private final Histogram decode = new Histogram();
    private final Histogram receiveToSurface = new Histogram();
    private final Histogram interval = new Histogram();
    private long previousFeedback;
    private int received, decoded, submitted, discards, freezes, interruptions;
    private long worstGap, gapTotal;

    BenchmarkAggregate(long startNs, long endNs, float fps) {
        this.startNs = startNs;
        this.endNs = endNs;
        expectedIntervalNs = Math.round(1_000_000_000.0 / Math.max(1, fps));
    }

    void record(long time, int frame, int stage) {
        if (time < startNs || time >= endNs) return;
        int slot = frame & (SLOTS - 1);
        switch (stage) {
            case 1:
                packetFrames[slot] = frame;
                packets[slot] = time;
                break;
            case 2: received++; break;
            case 4:
                inputFrames[slot] = frame;
                inputs[slot] = time;
                break;
            case 5:
                decoded++;
                if (inputs[slot] != 0 && inputFrames[slot] == frame) decode.add(time - inputs[slot]);
                break;
            case 6: submitted++; break;
            case 7: discards++; break;
            case 8:
                if (packets[slot] != 0 && packetFrames[slot] == frame) receiveToSurface.add(time - packets[slot]);
                if (previousFeedback != 0 && time > previousFeedback) {
                    long gap = time - previousFeedback;
                    interval.add(gap);
                    if (gap >= Math.max(50_000_000L, 2 * expectedIntervalNs)) {
                        interruptions++;
                        gapTotal += gap;
                        worstGap = Math.max(gap, worstGap);
                        if (gap >= 100_000_000L) freezes++;
                    }
                }
                previousFeedback = Math.max(previousFeedback, time);
                break;
            default: break;
        }
    }

    Map<String, Object> summary() {
        Map<String, Object> report = new HashMap<>();
        double seconds = Math.max(0, endNs - startNs) / 1e9;
        report.put("measuredSeconds", seconds);
        if (seconds > 0) {
            report.put("receivedFps", received / seconds);
            report.put("decodedFps", decoded / seconds);
            report.put("submittedFps", submitted / seconds);
            if (interval.count > 0) report.put("surfaceFps", (interval.count + 1) / seconds);
        }
        if (interval.count > 0) {
            report.put("suspectedFreezes", freezes);
            report.put("suspectedInterruptions", interruptions);
            report.put("suspectedWorstGapMs", worstGap / 1e6);
            report.put("suspectedInterruptionMs", gapTotal / 1e6);
        }
        report.put("rendererDrops", discards);
        decode.write(report, "decode");
        receiveToSurface.write(report, "receiveToSurface");
        interval.write(report, "surfaceInterval");
        return report;
    }

    private static final class Histogram {
        private static final long STEP_NS = 250_000;
        private final int[] buckets = new int[4000];
        private int count;
        private long max;
        private double mean, varianceSum;

        void add(long ns) {
            if (ns < 0) return;
            ++count;
            double delta = ns - mean;
            mean += delta / count;
            varianceSum += delta * (ns - mean);
            max = Math.max(ns, max);
            int index = (int) Math.min(buckets.length - 1, ns / STEP_NS);
            buckets[index]++;
        }

        void write(Map<String, Object> report, String name) {
            report.put(name + "Count", count);
            if (count == 0) return;
            report.put(name + "Mean", mean / 1e6);
            report.put(name + "Max", max / 1e6);
            report.put(name + "Stddev", Math.sqrt(varianceSum / count) / 1e6);
            percentile(report, name + "P50", .50, 2);
            percentile(report, name + "P95", .95, 20);
            percentile(report, name + "P99", .99, 100);
            percentile(report, name + "P999", .999, 1000);
            percentile(report, name + "P9999", .9999, 10000);
        }

        private void percentile(Map<String, Object> report, String key, double p, int minimum) {
            if (count < minimum) return;
            int remaining = (int) Math.ceil(p * count);
            for (int i = 0; i < buckets.length - 1; i++) {
                remaining -= buckets[i];
                if (remaining <= 0) {
                    // Midpoint of the 0.25 ms bucket. The exact maximum remains available.
                    report.put(key, (i + .5) * STEP_NS / 1e6);
                    return;
                }
            }
        }
    }
}

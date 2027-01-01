package com.limelight.binding.video;

/** Choreographer-thread release gate for the existing Balanced output queue. */
final class BalancedFramePacer {
    private long dueNs, previousNs, periodNs;
    private int fps;

    boolean isDue(long now, long displayPeriod, int streamFps) {
        if (displayPeriod != periodNs || fps != streamFps || now < previousNs) {
            periodNs = displayPeriod;
            fps = streamFps;
            dueNs = 0;
        }
        previousNs = now;
        // Choose the nearest refresh. Keep the fractional remainder across releases
        // so e.g. 90 FPS on 120 Hz consumes four refreshes per three frames.
        return dueNs == 0 || now + periodNs / 2 >= dueNs;
    }

    void onRendered() {
        long interval = Math.round(1e9 / Math.max(1, fps));
        // An empty queue or a missed callback must never build up catch-up debt.
        if (dueNs == 0 || previousNs - dueNs > periodNs / 2) {
            dueNs = previousNs;
        }
        dueNs += interval;
    }
}

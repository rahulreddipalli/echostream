package com.limelight.binding.video;

/** Assigns decoder outputs to display slots within a bounded look-ahead window. */
final class AdaptiveFramePacer {
    static final long DISCARD = -1;
    private static final long MAX_TIMESTAMP_LEAD_NS = 4_000_000;
    private static final long QUEUE_BUDGET_MARGIN_NS = 1_000_000;
    private static final int CONSERVATIVE_LEAD_TENTHS = 12;
    private final int leadHundredths;
    private final boolean deadlineFloor;
    private final float streamFps;
    private int refreshesPerFrame;

    private long expectedPresentNs;
    private long deadlineNs;
    private long periodNs;
    private boolean stablePeriod;
    private long lastPresentSlotNs;
    private boolean laterSlot;
    // Snapshot on the decoder thread, independent of the next display callback.
    long decisionPresentNs, decisionDeadlineNs;

    AdaptiveFramePacer(int leadTenths) {
        this(leadTenths, 0);
    }

    AdaptiveFramePacer(int leadTenths, float streamFps) {
        this(leadTenths, streamFps, -1, true);
    }

    AdaptiveFramePacer(int leadTenths, float streamFps, int benchmarkLead, boolean floor) {
        this.streamFps = streamFps;
        int normal = leadTenths >= 10 && leadTenths <= 12 ? leadTenths : CONSERVATIVE_LEAD_TENTHS;
        this.leadHundredths = benchmarkLead >= 0 && benchmarkLead <= 120 ? benchmarkLead : normal * 10;
        this.deadlineFloor = floor || benchmarkLead < 0 || leadHundredths >= 100;
    }

    // Allow fractional display modes such as 119.88 Hz, but never round 90/60 to 2.
    static int cadenceMultiple(float streamFps, double displayHz) {
        if (streamFps <= 0) return 1;
        double ratio = displayHz / streamFps;
        int multiple = (int) Math.round(ratio);
        return multiple >= 2 && Math.abs(ratio - multiple) <= multiple * 0.002 ? multiple : 1;
    }

    // Choreographer publishes a coherent set of timing estimates for the display.
    synchronized void updateDisplay(long expectedPresentNs, long deadlineNs, long periodNs) {
        stablePeriod = periodNs > 0 && periodNs == this.periodNs
                && expectedPresentNs > this.expectedPresentNs;
        refreshesPerFrame = stablePeriod ? cadenceMultiple(streamFps, 1e9 / periodNs) : 1;
        this.expectedPresentNs = expectedPresentNs;
        this.deadlineNs = deadlineNs;
        this.periodNs = periodNs;
    }

    synchronized long targetFor(long readyNs) {
        laterSlot = false;
        decisionPresentNs = decisionDeadlineNs = 0;
        // Use a real monotonic release timestamp even for immediate mode so
        // SurfaceFlinger samples can still be joined to stream frames.
        if (leadHundredths == 0) return readyNs;
        if (periodNs <= 0 || readyNs - expectedPresentNs > 4 * periodNs) {
            reset();
            periodNs = 0;
            return readyNs;
        }

        // Include a codec-to-surface margin in addition to the platform deadline.
        // The period-based minimum gives the compositor time to latch a codec buffer.
        boolean reliable = stablePeriod && deadlineNs > 0 && deadlineNs < expectedPresentNs;
        int effectiveLead = reliable ? leadHundredths : CONSERVATIVE_LEAD_TENTHS * 10;
        long platformLeadNs = deadlineNs > 0 ? Math.max(0, expectedPresentNs - deadlineNs) : 0;
        // The experimental sub-period sweep may target a slot inside the
        // estimated deadline. Preserve that deadline for observed miss analysis.
        long submitLeadNs = periodNs * effectiveLead / 100;
        if (deadlineFloor || !reliable) submitLeadNs = Math.max(platformLeadNs, submitLeadNs);
        long deltaNs = readyNs + submitLeadNs - expectedPresentNs;
        long firstSlot = deltaNs / periodNs + (deltaNs % periodNs > 0 ? 1 : 0);
        long earliestPresentNs = expectedPresentNs + firstSlot * periodNs;

        // Carry the last assignment forward on the new timeline even if its phase shifted
        // slightly. Preserve the stream interval while it fits the existing queue budget.
        // A late frame can slide forward and an early burst can use consecutive slots.
        long occupiedDeltaNs = lastPresentSlotNs - expectedPresentNs;
        long occupiedSlot = Math.floorDiv(occupiedDeltaNs + periodNs / 2, periodNs);
        long slot = Math.max(firstSlot, occupiedSlot + 1);
        long latestPresentNs = Math.max(earliestPresentNs, readyNs + 3 * periodNs - QUEUE_BUDGET_MARGIN_NS);
        if (refreshesPerFrame > 1 && lastPresentSlotNs != 0) {
            long cadenceSlot = occupiedSlot + refreshesPerFrame;
            long lastFeasible = Math.floorDiv(latestPresentNs - expectedPresentNs, periodNs);
            slot = Math.max(slot, Math.min(cadenceSlot, lastFeasible));
        }
        long presentNs = earliestPresentNs + (slot - firstSlot) * periodNs;
        long timestampLeadNs = Math.min(periodNs / 2, MAX_TIMESTAMP_LEAD_NS);
        // A slot count relative to the latest deadline can leave the schedule permanently
        // behind after a burst. Cap the actual time from decode output to intended refresh.
        // Always allow the earliest feasible slot when a device reports a long lead time.
        decisionPresentNs = presentNs;
        decisionDeadlineNs = platformLeadNs > 0 ? presentNs - platformLeadNs : 0;
        if (presentNs > latestPresentNs) {
            return DISCARD;
        }

        laterSlot = slot > firstSlot;
        lastPresentSlotNs = presentNs;
        // Leave headroom for the compositor's predicted latch time while keeping this
        // timestamp between the preceding refresh and our target refresh.
        return presentNs - timestampLeadNs;
    }

    boolean usedLaterSlot() {
        return laterSlot;
    }

    synchronized void reset() {
        lastPresentSlotNs = 0;
        laterSlot = false;
    }
}

package com.limelight.binding.video;

/** Assigns decoder outputs to display slots within a bounded look-ahead window. */
final class AdaptiveFramePacer {
    static final long DISCARD = -1;
    private static final long MAX_TIMESTAMP_LEAD_NS = 4_000_000;
    private static final long QUEUE_BUDGET_MARGIN_NS = 1_000_000;

    private long expectedPresentNs;
    private long deadlineNs;
    private long periodNs;
    private long lastPresentSlotNs;
    private boolean laterSlot;

    // Choreographer publishes a coherent set of timing estimates for the display.
    synchronized void updateDisplay(long expectedPresentNs, long deadlineNs, long periodNs) {
        this.expectedPresentNs = expectedPresentNs;
        this.deadlineNs = deadlineNs;
        this.periodNs = periodNs;
    }

    synchronized long targetFor(long readyNs) {
        laterSlot = false;
        if (periodNs <= 0 || readyNs - expectedPresentNs > 4 * periodNs) {
            reset();
            return readyNs;
        }

        // Include a codec-to-surface margin in addition to the platform deadline.
        // The period-based minimum gives the compositor time to latch a codec buffer.
        long submitLeadNs = Math.max(expectedPresentNs - deadlineNs, periodNs + periodNs / 5);
        long deltaNs = readyNs + submitLeadNs - expectedPresentNs;
        long firstSlot = deltaNs / periodNs + (deltaNs % periodNs > 0 ? 1 : 0);
        long earliestPresentNs = expectedPresentNs + firstSlot * periodNs;

        // Carry the last assignment forward on the new timeline even if its phase shifted
        // slightly. Decoder bursts can use consecutive slots without changing a latency mode.
        long occupiedDeltaNs = lastPresentSlotNs - expectedPresentNs;
        long occupiedSlot = Math.floorDiv(occupiedDeltaNs + periodNs / 2, periodNs);
        long slot = Math.max(firstSlot, occupiedSlot + 1);
        long presentNs = earliestPresentNs + (slot - firstSlot) * periodNs;
        long timestampLeadNs = Math.min(periodNs / 2, MAX_TIMESTAMP_LEAD_NS);
        // A slot count relative to the latest deadline can leave the schedule permanently
        // behind after a burst. Cap the actual time from decode output to intended refresh.
        // Always allow the earliest feasible slot when a device reports a long lead time.
        long latestPresentNs = Math.max(earliestPresentNs, readyNs + 3 * periodNs - QUEUE_BUDGET_MARGIN_NS);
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

    void reset() {
        lastPresentSlotNs = 0;
        laterSlot = false;
    }
}

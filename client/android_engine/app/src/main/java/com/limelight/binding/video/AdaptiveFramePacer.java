package com.limelight.binding.video;

/** Assigns decoder outputs to display slots within a bounded look-ahead window. */
final class AdaptiveFramePacer {
    static final long DISCARD = -1;
    private static final long MAX_TIMESTAMP_LEAD_NS = 4_000_000;
    private static final long QUEUE_BUDGET_MARGIN_NS = 1_000_000;
    private static final int CONSERVATIVE_LEAD_TENTHS = 12;
    enum Policy { FIXED, ADAPTIVE, SMOOTHEST, STAY, SMALL_BUDGET, BUDGET_ONLY }

    static Policy benchmarkPolicy(String variant) {
        if ("stay".equals(variant)) return Policy.STAY;
        if ("small_budget".equals(variant)) return Policy.SMALL_BUDGET;
        if ("budget_only".equals(variant)) return Policy.BUDGET_ONLY;
        return Policy.ADAPTIVE;
    }

    // Match offline replay: P90 positive readiness interval excess over one
    // stream second. Reuse storage and never allocate on the decoder hot path.
    private final long[] errors, ordered;
    private int samples, cursor;
    private long lastSampleNs;
    long decisionAllowanceNs;

    private long allowance(long ready, long streamPeriod) {
        if (errors == null || lastReadyNs == 0) return 0;
        long gap = ready - lastReadyNs;
        if (gap <= 0 || gap > streamPeriod * 7 / 4) {
            // At 1:1 a single missing input often looks like a two-period gap.
            // Retire the cadence phase below, but exclude that interval from C's
            // jitter estimate. Consecutive gaps must still expire stale history.
            if (policy != Policy.BUDGET_ONLY || Math.abs(streamPeriod - periodNs) > periodNs / 500
                    || gap <= 0 || ready - lastSampleNs >= 3 * streamPeriod) {
                samples = cursor = 0;
            }
            return 0;
        }
        lastSampleNs = ready;
        errors[cursor] = Math.max(0, gap - streamPeriod);
        cursor = (cursor + 1) % errors.length;
        if (samples < errors.length) samples++;
        if (samples < errors.length) return 0;
        System.arraycopy(errors, 0, ordered, 0, samples);
        java.util.Arrays.sort(ordered);
        long p90 = ordered[(9 * samples - 1) / 10];
        return Math.min(periodNs / (policy == Policy.SMALL_BUDGET ? 8 : 4), p90 / 2);
    }

    static final int TIMING_FALLBACK = 1;
    static final int CADENCE_HOLD = 2;
    static final int REANCHOR = 4;
    static final int CADENCE_BUDGET_LIMIT = 8;
    static final int CADENCE_MISS = 16;
    private static final long ADVANCE_AFTER_NS = 1_000_000_000L;
    private static final int STABLE_CALLBACKS = 32;
    private static final long MARGIN_STEP_NS = 250_000;
    private static final int FEEDBACK_MASK = 63;

    private final Policy policy;
    private final boolean preserveSkippedReservation;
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
    long decisionEarliestNs, decisionMarginNs;
    int decisionFlags;

    private int stableCallbacks, lateFeedback;
    private long earlySinceNs, lastCadenceNs;
    private long lastReadyNs, marginNs = -1, cleanSinceNs, lastFeedbackNs;
    private double fractionalSlot;
    private final long[] outputPts = new long[FEEDBACK_MASK + 1];
    private final long[] outputTargets = new long[FEEDBACK_MASK + 1];

    AdaptiveFramePacer(int leadTenths) {
        this(leadTenths, 0);
    }

    AdaptiveFramePacer(int leadTenths, float streamFps) {
        this(leadTenths, streamFps, -1, true);
    }

    AdaptiveFramePacer(int leadTenths, float streamFps, int benchmarkLead, boolean floor) {
        this(leadTenths, streamFps, benchmarkLead, floor, Policy.FIXED);
    }

    AdaptiveFramePacer(int leadTenths, float streamFps, int benchmarkLead, boolean floor, Policy policy) {
        this(leadTenths, streamFps, benchmarkLead, floor, policy, false);
    }

    // Offline comparison only. All renderer constructors leave the experiment disabled.
    AdaptiveFramePacer(int leadTenths, float streamFps, int benchmarkLead, boolean floor,
                       Policy policy, boolean preserveSkippedReservation) {
        this.policy = policy;
        this.preserveSkippedReservation = preserveSkippedReservation;
        int window = Math.max(1, Math.min(1000, Math.round(streamFps)));
        errors = policy == Policy.SMALL_BUDGET || policy == Policy.BUDGET_ONLY ? new long[window] : null;
        ordered = errors == null ? null : new long[window];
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
        updateDisplay(expectedPresentNs, deadlineNs, periodNs, true);
    }

    synchronized void updateDisplay(long expectedPresentNs, long deadlineNs, long periodNs,
                                    boolean platformTimeline) {
        long advance = expectedPresentNs - this.expectedPresentNs;
        if (policy != Policy.FIXED) {
            if (!platformTimeline || periodNs <= 0 || periodNs != this.periodNs ||
                    advance <= 0 || Math.abs(advance - periodNs) > periodNs / 4 ||
                    deadlineNs <= 0 || deadlineNs >= expectedPresentNs) {
                if (periodNs != this.periodNs || stableCallbacks >= STABLE_CALLBACKS) {
                    // One missed callback can invalidate learning while a submitted
                    // buffer still occupies the same grid. Never carry across a new
                    // period, missing timeline, explicit reset or longer interruption.
                    long pending = preserveSkippedReservation && platformTimeline &&
                            periodNs > 0 && periodNs == this.periodNs && advance > 0 &&
                            Math.abs(advance - 2 * periodNs) <= periodNs / 10 &&
                            deadlineNs > 0 && deadlineNs < expectedPresentNs ? lastPresentSlotNs : 0;
                    reset();
                    lastPresentSlotNs = pending;
                }
                stableCallbacks = 0;
            } else if (stableCallbacks < STABLE_CALLBACKS) {
                stableCallbacks++;
            }
        }
        stablePeriod = periodNs > 0 && periodNs == this.periodNs
                && expectedPresentNs > this.expectedPresentNs;
        refreshesPerFrame = stablePeriod ? cadenceMultiple(streamFps, 1e9 / periodNs) : 1;
        this.expectedPresentNs = expectedPresentNs;
        this.deadlineNs = deadlineNs;
        this.periodNs = periodNs;
    }

    synchronized long targetFor(long readyNs) {
        laterSlot = false;
        decisionPresentNs = decisionDeadlineNs = decisionEarliestNs = decisionMarginNs = 0;
        decisionAllowanceNs = 0;
        decisionFlags = 0;
        if (policy != Policy.FIXED) return deviceTarget(readyNs);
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
        decisionEarliestNs = earliestPresentNs;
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

    private long deviceTarget(long readyNs) {
        if (periodNs <= 0 || readyNs - expectedPresentNs > 4 * periodNs) {
            reset();
            decisionFlags = TIMING_FALLBACK;
            return readyNs;
        }
        long platformLead = deadlineNs > 0 ? Math.max(0, expectedPresentNs - deadlineNs) : 0;
        boolean reliable = stableCallbacks >= STABLE_CALLBACKS;
        long streamPeriod = streamFps > 0 ? Math.round(1e9 / streamFps) : periodNs;
        long initialMargin = Math.min(periodNs / 4, Math.max(0, periodNs * 11 / 10 - platformLead));
        if (marginNs < 0) marginNs = initialMargin;
        long safeLead = reliable ? platformLead + marginNs : Math.max(platformLead, periodNs * 12 / 10);
        long first = nextSlot(readyNs + safeLead);
        decisionEarliestNs = first;
        decisionMarginNs = reliable ? marginNs : safeLead - platformLead;
        boolean smoothest = policy == Policy.SMOOTHEST;
        long target = reliable && smoothest ? first + periodNs : first;
        decisionAllowanceNs = allowance(readyNs, streamPeriod);
        long budget = Math.max(target, readyNs + (smoothest ? 4 : 3) * periodNs
                + decisionAllowanceNs - QUEUE_BUDGET_MARGIN_NS);
        if (!reliable) decisionFlags = TIMING_FALLBACK;

        if (lastReadyNs > 0 && readyNs - lastReadyNs > streamPeriod * 7 / 4) {
            earlySinceNs = lastCadenceNs = 0;
            fractionalSlot = 0;
            // A stall can retire the old phase. Any still-pending assignment stays occupied.
            if (lastPresentSlotNs <= readyNs) lastPresentSlotNs = 0;
            decisionFlags |= REANCHOR;
        }
        lastReadyNs = readyNs;

        if (lastPresentSlotNs != 0) {
            long occupied = expectedPresentNs + Math.round((lastPresentSlotNs - expectedPresentNs) /
                    (double) periodNs) * periodNs;
            long nextFree = occupied + periodNs;
            target = Math.max(target, nextFree);
            if (reliable && streamPeriod > periodNs && !smoothest) {
                target = adaptiveCadence(readyNs, streamPeriod, first, occupied, target, budget);
            } else if (reliable && streamPeriod > periodNs) {
                int multiple = cadenceMultiple(streamFps, 1e9 / periodNs);
                double ratio = multiple > 1 ? multiple : streamPeriod / (double) periodNs;
                // Retain the fractional remainder for 60 fps on 90 Hz and similar ratios.
                double spacing = Math.max(1.0, ratio) + fractionalSlot;
                long intervals = (long) Math.floor(spacing);
                long cadence = occupied + intervals * periodNs;
                if (cadence > target && cadence <= budget) {
                    target = cadence;
                    fractionalSlot = spacing - intervals;
                } else {
                    fractionalSlot = cadence == target ? spacing - intervals : 0;
                }
            }
        }
        if (target == DISCARD || target > budget) return DISCARD;
        lastPresentSlotNs = target;
        laterSlot = target > first;
        if (laterSlot) decisionFlags |= CADENCE_HOLD;
        decisionPresentNs = target;
        decisionDeadlineNs = platformLead > 0 ? target - platformLead : 0;
        return target - Math.min(periodNs / 2, MAX_TIMESTAMP_LEAD_NS);
    }

    // Keep cadence on the display grid even when decode readiness oscillates
    // across a slot boundary. One late picture may borrow a refresh without
    // permanently shifting the following pictures.
    private long adaptiveCadence(long ready, long streamPeriod, long first, long occupied,
                                 long available, long budget) {
        if (available > budget) return DISCARD;
        int multiple = cadenceMultiple(streamFps, 1e9 / periodNs);
        double ratio = multiple > 1 ? multiple : streamPeriod / (double) periodNs;
        double spacing = ratio + fractionalSlot;
        long intervals = (long) Math.floor(spacing + 1e-6);
        fractionalSlot = Math.max(0, spacing - intervals);
        long anchor = lastCadenceNs == 0 ? occupied : expectedPresentNs +
                Math.round((lastCadenceNs - expectedPresentNs) / (double) periodNs) * periodNs;
        long cadence = anchor + intervals * periodNs;
        if (available > cadence) {
            decisionFlags |= CADENCE_MISS;
            earlySinceNs = 0;
            // Preserve phase only for a single isolated miss with a spare slot.
            if (policy == Policy.ADAPTIVE && multiple >= 2 &&
                    available == cadence + periodNs && anchor == occupied) {
                lastCadenceNs = cadence;
            } else {
                lastCadenceNs = available;
                decisionFlags |= REANCHOR;
            }
            return available;
        }
        if (cadence > budget) {
            // Use the last affordable slot, even if several earlier ones are free.
            long last = first + (budget - first) / periodNs * periodNs;
            lastCadenceNs = Math.max(available, last);
            earlySinceNs = 0;
            decisionFlags |= CADENCE_BUDGET_LIMIT;
            return lastCadenceNs;
        }
        // A faster source can drift a full slot ahead. Require sustained
        // headroom at integer rates before intentionally shortening an interval.
        if (multiple >= 2 && available <= cadence - periodNs &&
                cadence - periodNs - ready >= decisionMarginNs + periodNs) {
            if (earlySinceNs == 0) earlySinceNs = ready;
            if (ready - earlySinceNs >= ADVANCE_AFTER_NS) {
                cadence -= periodNs;
                decisionFlags |= REANCHOR;
                earlySinceNs = 0;
            }
        } else {
            earlySinceNs = 0;
        }
        lastCadenceNs = cadence;
        return cadence;
    }

    private long nextSlot(long safeNs) {
        long delta = safeNs - expectedPresentNs;
        return expectedPresentNs + (delta / periodNs + (delta % periodNs > 0 ? 1 : 0)) * periodNs;
    }

    boolean usesRenderFeedback() {
        return policy != Policy.FIXED && policy != Policy.SMOOTHEST;
    }

    synchronized void submitted(long ptsUs) {
        if (!usesRenderFeedback() || (decisionFlags & TIMING_FALLBACK) != 0 ||
                decisionPresentNs <= 0 || decisionDeadlineNs <= 0) return;
        int index = (int) ptsUs & FEEDBACK_MASK;
        outputPts[index] = ptsUs;
        outputTargets[index] = decisionPresentNs;
    }

    // MediaCodec render time describes output to the surface. Use compositor
    // presentation separately to validate whether changes actually improve motion.
    synchronized void rendered(long ptsUs, long renderNs) {
        int index = (int) ptsUs & FEEDBACK_MASK;
        long target = outputTargets[index];
        if (target <= 0 || outputPts[index] != ptsUs || stableCallbacks < STABLE_CALLBACKS ||
                target <= lastFeedbackNs || renderNs < target - periodNs || renderNs > target + 4 * periodNs) return;
        outputTargets[index] = 0;
        lastFeedbackNs = target;
        if (renderNs > target + periodNs / 2) {
            cleanSinceNs = 0;
            if (++lateFeedback >= 2) {
                marginNs = Math.min(periodNs / 4, marginNs + MARGIN_STEP_NS);
                lateFeedback = 0;
            }
        } else {
            lateFeedback = 0;
            if (cleanSinceNs == 0) cleanSinceNs = target;
            // Render callbacks can precede the compositor. Keep half the
            // initial safety margin and require sustained clean feedback.
            if (target - cleanSinceNs >= 4_000_000_000L) {
                long minimum = Math.max(0, periodNs * 11 / 10 - (expectedPresentNs - deadlineNs)) / 2;
                marginNs = Math.max(Math.min(periodNs / 8, minimum), marginNs - MARGIN_STEP_NS);
                cleanSinceNs = target;
            }
        }
    }

    boolean usedLaterSlot() {
        return laterSlot;
    }

    synchronized void reset() {
        lastPresentSlotNs = 0;
        laterSlot = false;
        if (policy != Policy.FIXED) {
            samples = cursor = 0;
            lastSampleNs = 0;
            stableCallbacks = lateFeedback = 0;
            earlySinceNs = lastCadenceNs = 0;
            fractionalSlot = 0;
            lastReadyNs = cleanSinceNs = lastFeedbackNs = 0;
            marginNs = -1;
            java.util.Arrays.fill(outputTargets, 0);
        }
    }
}

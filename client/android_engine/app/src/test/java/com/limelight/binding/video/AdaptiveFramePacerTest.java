package com.limelight.binding.video;

import org.junit.Test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

public class AdaptiveFramePacerTest {
    private static final long START = 10_000_000_000L;
    private static final long PERIOD = 8_333_333L;
    private static final long TIMESTAMP_LEAD = 4_000_000L;

    private AdaptiveFramePacer pendingSlot(boolean guard) {
        AdaptiveFramePacer p = new AdaptiveFramePacer(11, 60, -1, true,
                AdaptiveFramePacer.Policy.SMOOTHEST, guard);
        for (int i = -40; i <= 0; i++) {
            long expected = START + i * PERIOD;
            p.updateDisplay(expected, expected - PERIOD, PERIOD);
        }
        assertTrue(p.targetFor(START - PERIOD / 4) > 0);
        p.submitted(1);
        return p;
    }

    @Test
    public void missedCallbackReservationIsExperimentOnly() {
        for (boolean guard : new boolean[]{false, true}) {
            AdaptiveFramePacer p = pendingSlot(guard);
            long target = p.decisionPresentNs;
            p.updateDisplay(START + 2 * PERIOD, START + PERIOD, PERIOD);
            assertTrue(p.targetFor(START + PERIOD / 2) > 0);
            assertEquals(target + (guard ? PERIOD : 0), p.decisionPresentNs);
            assertTrue((p.decisionFlags & AdaptiveFramePacer.TIMING_FALLBACK) != 0);
        }
    }

    @Test
    public void explicitRecoveryDoesNotCarryReservation() {
        AdaptiveFramePacer p = pendingSlot(true);
        long target = p.decisionPresentNs;
        p.reset();
        p.updateDisplay(START + 2 * PERIOD, START + PERIOD, PERIOD);
        assertTrue(p.targetFor(START + PERIOD / 2) > 0);
        assertEquals(target, p.decisionPresentNs);
    }

    @Test
    public void skippedReservationDoesNotCrossReportedDiscontinuities() {
        long next = START + 2 * PERIOD;
        for (int row = 0; row < 7; row++) {
            AdaptiveFramePacer original = pendingSlot(false);
            AdaptiveFramePacer guarded = pendingSlot(true);
            long period = row == 0 ? PERIOD / 2 : row == 1 ? 2 * PERIOD : PERIOD;
            long timestamp = row == 2 ? START : row == 3 ? next + PERIOD : next;
            long deadline = row == 4 ? 0 : row == 5 ? timestamp : timestamp - period;
            for (AdaptiveFramePacer p : new AdaptiveFramePacer[]{original,guarded}) {
                p.updateDisplay(timestamp,deadline,period,row != 6);
            }
            long ready = START + PERIOD / 2;
            assertEquals(original.targetFor(ready),guarded.targetFor(ready));
            assertEquals(original.decisionPresentNs,guarded.decisionPresentNs);
        }
    }

    @Test
    public void unreportedSlowerPanelCanLookExactlyLikeOneMiss() {
        AdaptiveFramePacer guarded = pendingSlot(true);
        long previous = guarded.decisionPresentNs;
        // The cached period can remain P on the first 2P callback after a mode change.
        // These inputs are identical to skipping one callback with no mode change.
        guarded.updateDisplay(START + 2 * PERIOD, START + PERIOD, PERIOD);
        assertTrue(guarded.targetFor(START + PERIOD / 2) > 0);
        assertEquals(previous + PERIOD,guarded.decisionPresentNs);
        // Once the actual period reaches the scheduler the reservation must expire.
        long actual = 2 * PERIOD;
        long expected = START + 4 * PERIOD;
        AdaptiveFramePacer fresh = new AdaptiveFramePacer(11, 60, -1, true,
                AdaptiveFramePacer.Policy.SMOOTHEST, true);
        guarded.updateDisplay(expected,expected - actual,actual);
        fresh.updateDisplay(expected,expected - actual,actual);
        assertEquals(fresh.targetFor(START + PERIOD),guarded.targetFor(START + PERIOD));
    }

    @Test
    public void benchmarkLeadsResolveExactSlotBoundariesAcrossRates() {
        for (int hz : new int[]{60, 90, 120, 144}) {
            long period = 1_000_000_000L / hz;
            for (int lead : new int[]{50, 60, 75, 90, 100, 110}) {
                for (int offset : new int[]{0, 1}) {
                    AdaptiveFramePacer pacer = new AdaptiveFramePacer(11, 60, lead, lead >= 100);
                    pacer.updateDisplay(START - period, START - 2 * period, period);
                    pacer.updateDisplay(START, START - period + 100_000, period);
                    long ready = START - period * lead / 100 + offset;
                    long expected = START + period * offset;
                    assertEquals(expected - Math.min(period / 2, TIMESTAMP_LEAD), pacer.targetFor(ready));
                    assertEquals(expected, pacer.decisionPresentNs);
                    assertEquals(expected - period + 100_000, pacer.decisionDeadlineNs);
                }
            }
        }
    }

    @Test
    public void benchmarkControlEnforcesPlatformDeadlineAndUnstableFallback() {
        for (boolean floor : new boolean[]{false, true}) {
            AdaptiveFramePacer pacer = new AdaptiveFramePacer(11, 60, 50, floor);
            pacer.updateDisplay(START, START - PERIOD, PERIOD);
            pacer.targetFor(START - PERIOD);
            assertEquals(START + PERIOD, pacer.decisionPresentNs);
            pacer.reset();
            pacer.updateDisplay(START + PERIOD, START, PERIOD);
            pacer.targetFor(START + PERIOD / 4);
            assertEquals(START + (floor ? 2 : 1) * PERIOD, pacer.decisionPresentNs);
        }
    }

    @Test
    public void immediateReleaseDoesNotReserveSlots() {
        AdaptiveFramePacer pacer = new AdaptiveFramePacer(11, 60, 0, false);
        pacer.updateDisplay(START, START - PERIOD, PERIOD);
        pacer.updateDisplay(START + PERIOD, START, PERIOD);
        for (long ready : new long[]{START + 1, START + 2, START + PERIOD}) {
            assertEquals(ready, pacer.targetFor(ready));
            assertEquals(0, pacer.decisionPresentNs);
            assertEquals(0, pacer.decisionDeadlineNs);
            assertFalse(pacer.usedLaterSlot());
        }
    }

    private static AdaptiveFramePacer devicePacer(AdaptiveFramePacer.Policy policy, long period) {
        AdaptiveFramePacer pacer = new AdaptiveFramePacer(11, 60, -1, true, policy);
        for (int i = 32; i >= 0; i--) {
            timeline(pacer, START - i * period, period);
        }
        return pacer;
    }

    private static void timeline(AdaptiveFramePacer pacer, long present, long period) {
        pacer.updateDisplay(present, present - period + 100_000, period);
    }

    @Test
    public void smoothestWaitsOneMoreSlotAndBoundsBursts() {
        AdaptiveFramePacer adaptive = devicePacer(AdaptiveFramePacer.Policy.ADAPTIVE, PERIOD);
        AdaptiveFramePacer smooth = devicePacer(AdaptiveFramePacer.Policy.SMOOTHEST, PERIOD);
        long ready = START - 2 * PERIOD;
        assertEquals(adaptive.targetFor(ready) + PERIOD, smooth.targetFor(ready));
        assertEquals(AdaptiveFramePacer.CADENCE_HOLD, smooth.decisionFlags);
        for (int i = 0; i < 8; i++) smooth.targetFor(ready);
        assertEquals(AdaptiveFramePacer.DISCARD, smooth.targetFor(ready));
        for (int i = 1; i <= 8; i++) timeline(smooth, START + i * PERIOD, PERIOD);
        assertTrue(smooth.targetFor(START + 7 * PERIOD) > ready);
        assertTrue((smooth.decisionFlags & AdaptiveFramePacer.REANCHOR) != 0);
    }

    @Test
    public void devicePolicyResetsOnRefreshChangeAndStaleTimeline() {
        AdaptiveFramePacer pacer = devicePacer(AdaptiveFramePacer.Policy.ADAPTIVE, PERIOD);
        pacer.targetFor(START - PERIOD);
        assertEquals(0, pacer.decisionFlags);
        timeline(pacer, START + 2 * PERIOD, 2 * PERIOD);
        pacer.targetFor(START);
        assertEquals(AdaptiveFramePacer.TIMING_FALLBACK, pacer.decisionFlags);
        assertEquals(START + 12 * PERIOD, pacer.targetFor(START + 12 * PERIOD));
        assertEquals(AdaptiveFramePacer.TIMING_FALLBACK, pacer.decisionFlags);
    }

    @Test
    public void adaptiveRaisesTheMarginAfterMatchedLateRenders() {
        AdaptiveFramePacer pacer = devicePacer(AdaptiveFramePacer.Policy.ADAPTIVE, PERIOD);
        pacer.targetFor(START - 2 * PERIOD);
        long initial = pacer.decisionMarginNs;
        pacer.submitted(1);
        pacer.rendered(1, pacer.decisionPresentNs + PERIOD);
        timeline(pacer, START + PERIOD, PERIOD);
        pacer.targetFor(START);
        pacer.submitted(2);
        pacer.rendered(2, pacer.decisionPresentNs + PERIOD);
        timeline(pacer, START + 2 * PERIOD, PERIOD);
        pacer.targetFor(START + PERIOD);
        assertEquals(initial + 250_000, pacer.decisionMarginNs);
    }

    @Test
    public void adaptiveUsesAlternatingSlotsForSixtyFpsAtNinetyHz() {
        long period = 11_111_111L;
        AdaptiveFramePacer pacer = devicePacer(AdaptiveFramePacer.Policy.ADAPTIVE, period);
        long ready = START - 2 * period;
        int callback = 0;
        for (int i = 0; i < 16; i++) {
            int slot = i * 3 / 2;
            while (callback < slot) timeline(pacer, START + ++callback * period, period);
            assertTrue(pacer.targetFor(ready + i * 16_666_667L) > 0);
            assertEquals(START + slot * period, pacer.decisionPresentNs);
        }
    }

    @Test
    public void adaptiveKeepsPhaseThroughAnIsolatedLatePicture() {
        AdaptiveFramePacer pacer = devicePacer(AdaptiveFramePacer.Policy.ADAPTIVE, PERIOD);
        pacer.targetFor(START - 2 * PERIOD);
        timeline(pacer, START + PERIOD, PERIOD);
        timeline(pacer, START + 2 * PERIOD, PERIOD);
        pacer.targetFor(START + PERIOD);
        assertEquals(START + 3 * PERIOD, pacer.decisionPresentNs);
        assertTrue((pacer.decisionFlags & AdaptiveFramePacer.CADENCE_MISS) != 0);
        timeline(pacer, START + 3 * PERIOD, PERIOD);
        timeline(pacer, START + 4 * PERIOD, PERIOD);
        pacer.targetFor(START + 2 * PERIOD);
        assertEquals(START + 4 * PERIOD, pacer.decisionPresentNs);
    }

    @Test
    public void benchmarkVariantsKeepNewPhaseAndRenderFeedback() {
        for (String variant : new String[]{"stay", "small_budget", "budget_only"}) {
            AdaptiveFramePacer pacer = devicePacer(AdaptiveFramePacer.benchmarkPolicy(variant), PERIOD);
            assertTrue(pacer.usesRenderFeedback());
            pacer.targetFor(START - 2 * PERIOD);
            timeline(pacer, START + PERIOD, PERIOD);
            timeline(pacer, START + 2 * PERIOD, PERIOD);
            pacer.targetFor(START + PERIOD);
            assertEquals(START + 3 * PERIOD, pacer.decisionPresentNs);
            assertTrue((pacer.decisionFlags & AdaptiveFramePacer.REANCHOR) != 0);
            timeline(pacer, START + 3 * PERIOD, PERIOD);
            timeline(pacer, START + 4 * PERIOD, PERIOD);
            pacer.targetFor(START + 2 * PERIOD + 2_000_000L);
            assertEquals(START + 5 * PERIOD, pacer.decisionPresentNs);
        }
        assertEquals(AdaptiveFramePacer.Policy.ADAPTIVE, AdaptiveFramePacer.benchmarkPolicy("device"));
    }

    @Test
    public void allowanceUsesFullWindowRespectsCapsAndClearsAfterStalls() {
        for (String variant : new String[]{"stay", "small_budget", "budget_only"}) {
            AdaptiveFramePacer pacer = devicePacer(AdaptiveFramePacer.benchmarkPolicy(variant), PERIOD);
            for (int i = 0; i <= 60; ++i) {
                long t = START + 2 * i * PERIOD;
                if (i > 0) {
                    timeline(pacer, t - PERIOD, PERIOD);
                    timeline(pacer, t, PERIOD);
                }
                pacer.targetFor(t - 2 * PERIOD + (i % 2) * 5_000_000L);
                if (i < 60) assertEquals(0, pacer.decisionAllowanceNs);
            }
            long cap = variant.equals("stay") ? 0 : PERIOD / (variant.equals("small_budget") ? 8 : 4);
            assertEquals(cap, pacer.decisionAllowanceNs);
            pacer.targetFor(START + 122 * PERIOD);
            assertEquals(0, pacer.decisionAllowanceNs);
        }
    }

    @Test
    public void oneToOneBudgetSkipsSingleMissingFramesButExpiresStaleSamples() {
        for (int hz : new int[]{60, 90, 120}) {
            long period = Math.round(1e9 / hz);
            AdaptiveFramePacer pacer = new AdaptiveFramePacer(11, hz, -1, true,
                    AdaptiveFramePacer.Policy.BUDGET_ONLY);
            long ready = START;
            for (int i = 0; i <= hz; i++) {
                timeline(pacer, ready + 2 * period, period);
                pacer.targetFor(ready + (i % 2) * 1_000_000L);
                ready += period;
            }
            assertEquals(500_000L, pacer.decisionAllowanceNs);
            timeline(pacer, ready + 2 * period, period);
            ready += period;
            timeline(pacer, ready + 2 * period, period);
            pacer.targetFor(ready);
            assertEquals(0, pacer.decisionAllowanceNs);
            assertTrue((pacer.decisionFlags & AdaptiveFramePacer.REANCHOR) != 0);
            ready += period;
            timeline(pacer, ready + 2 * period, period);
            pacer.targetFor(ready);
            assertEquals(500_000L, pacer.decisionAllowanceNs);
            for (int i = 1; i <= 5; i++) {
                ready += period;
                timeline(pacer, ready + 2 * period, period);
                if (i == 2 || i >= 4) pacer.targetFor(ready);
            }
            assertEquals(0, pacer.decisionAllowanceNs);
        }
    }

    @Test
    public void shortReadinessBurstsDoNotChangeAdaptivePhase() {
        AdaptiveFramePacer pacer = devicePacer(AdaptiveFramePacer.Policy.ADAPTIVE, PERIOD);
        pacer.targetFor(START - 2 * PERIOD);
        for (int i = 1; i <= 12; i++) {
            long due = START + 2 * i * PERIOD;
            timeline(pacer, due - PERIOD, PERIOD);
            timeline(pacer, due, PERIOD);
            pacer.targetFor(due - PERIOD * 23 / 10);
            assertEquals(due, pacer.decisionPresentNs);
            assertEquals(AdaptiveFramePacer.CADENCE_HOLD, pacer.decisionFlags);
        }
    }

    @Test
    public void cadenceRequiresAnIntegerMultiple() {
        assertEquals(2, AdaptiveFramePacer.cadenceMultiple(60, 119.88));
        assertEquals(3, AdaptiveFramePacer.cadenceMultiple(30, 90));
        assertEquals(1, AdaptiveFramePacer.cadenceMultiple(60, 90));
        assertEquals(1, AdaptiveFramePacer.cadenceMultiple(60, 60));
        assertEquals(1, AdaptiveFramePacer.cadenceMultiple(0, 120));
    }

    @Test
    public void earlyDecodeDoesNotStealTheIntermediateRefresh() {
        for (int lead : new int[]{10, 11}) {
            AdaptiveFramePacer pacer = new AdaptiveFramePacer(lead, 60);
            pacer.updateDisplay(START - PERIOD, START - PERIOD * 2, PERIOD);
            pacer.updateDisplay(START, START - PERIOD, PERIOD);
            long first = pacer.targetFor(START - 11_000_000);
            assertEquals(START - TIMESTAMP_LEAD, first);
            assertEquals(first + 2 * PERIOD, pacer.targetFor(START - 2_000_000));
            assertTrue(pacer.usedLaterSlot());
            // A missed slot moves the phase forward without scheduling in the past.
            assertEquals(first + 5 * PERIOD, pacer.targetFor(START + 3 * PERIOD + 1));
            assertFalse(pacer.usedLaterSlot());
        }
    }

    @Test
    public void cadenceYieldsToQueueLimitAndRefreshChanges() {
        AdaptiveFramePacer pacer = new AdaptiveFramePacer(11, 60);
        pacer.updateDisplay(START - PERIOD, START - PERIOD * 2, PERIOD);
        pacer.updateDisplay(START, START - PERIOD, PERIOD);
        long first = pacer.targetFor(START - 11_000_000);
        assertEquals(first + PERIOD, pacer.targetFor(START - 10_000_000));
        assertEquals(AdaptiveFramePacer.DISCARD, pacer.targetFor(START - 9_000_000));
        pacer.updateDisplay(START + PERIOD, START, PERIOD * 2);
        assertEquals(first + 3 * PERIOD, pacer.targetFor(START));
    }

    @Test
    public void configuredLeadScalesWithDisplayPeriodAndHonorsPlatformDeadline() {
        for (long period : new long[]{16_666_667L, 8_333_333L}) {
            long present = START + 2 * period;
            long ready = present - period * 115 / 100;
            for (int lead = 10; lead <= 12; lead++) {
                AdaptiveFramePacer pacer = new AdaptiveFramePacer(lead);
                pacer.updateDisplay(present - period, present - period - period / 2, period);
                pacer.updateDisplay(present, present - period / 2, period);
                assertEquals(present + (lead == 12 ? period : 0) - TIMESTAMP_LEAD,
                        pacer.targetFor(ready));
            }
            AdaptiveFramePacer pacer = new AdaptiveFramePacer(11);
            pacer.updateDisplay(present - period, ready - period - 1, period);
            pacer.updateDisplay(present, ready - 1, period);
            assertEquals(present + period - TIMESTAMP_LEAD, pacer.targetFor(ready));
        }
    }

    @Test
    public void rateChangeUsesConservativeLeadUntilTheNextTimingSample() {
        AdaptiveFramePacer pacer = new AdaptiveFramePacer(11);
        pacer.updateDisplay(START, START - PERIOD / 2, PERIOD);
        long newPeriod = 16_666_667L;
        long present = START + 2 * newPeriod;
        long ready = present - newPeriod * 115 / 100;
        pacer.updateDisplay(present, present - newPeriod / 2, newPeriod);
        assertEquals(present + newPeriod - TIMESTAMP_LEAD, pacer.targetFor(ready));
        pacer.reset();
        pacer.updateDisplay(present + newPeriod, present + newPeriod / 2, newPeriod);
        assertEquals(present + newPeriod - TIMESTAMP_LEAD, pacer.targetFor(ready + newPeriod));
    }

    @Test
    public void steadyFramesUseTheEarliestViableSlots() {
        AdaptiveFramePacer pacer = new AdaptiveFramePacer(11);
        for (int i = 0; i < 120; i++) {
            long ready = START + i * PERIOD;
            long present = ready + 2 * PERIOD;
            pacer.updateDisplay(present, ready + PERIOD / 2, PERIOD);
            assertEquals(present - TIMESTAMP_LEAD, pacer.targetFor(ready));
            assertFalse(pacer.usedLaterSlot());
        }
    }

    @Test
    public void shortBurstsUseDistinctSlotsAndSustainedOverloadIsBounded() {
        AdaptiveFramePacer pacer = new AdaptiveFramePacer(11);
        long present = START + 2 * PERIOD;
        pacer.updateDisplay(present, START + PERIOD / 2, PERIOD);
        long first = pacer.targetFor(START + 1_100_000);
        assertFalse(pacer.usedLaterSlot());
        assertEquals(first + PERIOD, pacer.targetFor(START + 1_200_000));
        assertTrue(pacer.usedLaterSlot());
        assertEquals(AdaptiveFramePacer.DISCARD, pacer.targetFor(START + 1_300_000));
        assertEquals(first + 2 * PERIOD, pacer.targetFor(START + PERIOD + 1_000_000));
    }

    @Test
    public void missedDeadlineAdvancesTheEarliestSlot() {
        AdaptiveFramePacer pacer = new AdaptiveFramePacer(11);
        long present = START + 2 * PERIOD;
        long deadline = START + PERIOD / 2;
        pacer.updateDisplay(present, deadline, PERIOD);
        assertEquals(present - TIMESTAMP_LEAD, pacer.targetFor(deadline));
        assertEquals(present + PERIOD - TIMESTAMP_LEAD, pacer.targetFor(deadline + 1));
        assertFalse(pacer.usedLaterSlot());
    }

    @Test
    public void phaseShiftDoesNotReassignAnOccupiedSlot() {
        AdaptiveFramePacer pacer = new AdaptiveFramePacer(11);
        long present = START + 2 * PERIOD;
        pacer.updateDisplay(present, START + PERIOD / 2, PERIOD);
        long first = pacer.targetFor(START + 1_100_000);
        pacer.updateDisplay(present + 100_000, START + PERIOD / 2 + 100_000, PERIOD);
        assertEquals(first + PERIOD + 100_000, pacer.targetFor(START + 1_200_000));
    }

    @Test
    public void longCompositorLeadStillAllowsTheFirstFeasibleSlot() {
        AdaptiveFramePacer pacer = new AdaptiveFramePacer(11);
        long present = START + 5 * PERIOD;
        pacer.updateDisplay(present, START, PERIOD);
        assertEquals(present - TIMESTAMP_LEAD, pacer.targetFor(START - 100_000));
        assertEquals(AdaptiveFramePacer.DISCARD, pacer.targetFor(START));
    }

    @Test
    public void staleDisplayTimingAndCodecResetDoNotCarryAQueuedSlotForward() {
        AdaptiveFramePacer pacer = new AdaptiveFramePacer(11);
        pacer.updateDisplay(START + 2 * PERIOD, START + PERIOD / 2, PERIOD);
        long first = pacer.targetFor(START);
        pacer.reset();
        assertEquals(first, pacer.targetFor(START));
        long stale = START + 7 * PERIOD;
        assertEquals(stale, pacer.targetFor(stale));
    }
}

package com.limelight.binding.video;

import org.junit.Test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

public class AdaptiveFramePacerTest {
    private static final long START = 10_000_000_000L;
    private static final long PERIOD = 8_333_333L;
    private static final long TIMESTAMP_LEAD = 4_000_000L;

    @Test
    public void steadyFramesUseTheEarliestViableSlots() {
        AdaptiveFramePacer pacer = new AdaptiveFramePacer();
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
        AdaptiveFramePacer pacer = new AdaptiveFramePacer();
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
        AdaptiveFramePacer pacer = new AdaptiveFramePacer();
        long present = START + 2 * PERIOD;
        long deadline = START + PERIOD / 2;
        pacer.updateDisplay(present, deadline, PERIOD);
        assertEquals(present - TIMESTAMP_LEAD, pacer.targetFor(deadline));
        assertEquals(present + PERIOD - TIMESTAMP_LEAD, pacer.targetFor(deadline + 1));
        assertFalse(pacer.usedLaterSlot());
    }

    @Test
    public void phaseShiftDoesNotReassignAnOccupiedSlot() {
        AdaptiveFramePacer pacer = new AdaptiveFramePacer();
        long present = START + 2 * PERIOD;
        pacer.updateDisplay(present, START + PERIOD / 2, PERIOD);
        long first = pacer.targetFor(START + 1_100_000);
        pacer.updateDisplay(present + 100_000, START + PERIOD / 2 + 100_000, PERIOD);
        assertEquals(first + PERIOD + 100_000, pacer.targetFor(START + 1_200_000));
    }

    @Test
    public void longCompositorLeadStillAllowsTheFirstFeasibleSlot() {
        AdaptiveFramePacer pacer = new AdaptiveFramePacer();
        long present = START + 5 * PERIOD;
        pacer.updateDisplay(present, START, PERIOD);
        assertEquals(present - TIMESTAMP_LEAD, pacer.targetFor(START - 100_000));
        assertEquals(AdaptiveFramePacer.DISCARD, pacer.targetFor(START));
    }

    @Test
    public void staleDisplayTimingAndCodecResetDoNotCarryAQueuedSlotForward() {
        AdaptiveFramePacer pacer = new AdaptiveFramePacer();
        pacer.updateDisplay(START + 2 * PERIOD, START + PERIOD / 2, PERIOD);
        long first = pacer.targetFor(START);
        pacer.reset();
        assertEquals(first, pacer.targetFor(START));
        long stale = START + 7 * PERIOD;
        assertEquals(stale, pacer.targetFor(stale));
    }
}

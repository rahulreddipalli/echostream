package com.limelight.binding.video;

import org.junit.Test;

import static org.junit.Assert.*;

public class BalancedFramePacerTest {
    private static final long PERIOD = 8_333_333L;

    @Test
    public void fractionalAndIntegerRatesKeepTheirPattern() {
        for (int hz : new int[]{60, 90, 120, 144}) {
            for (int fps : new int[]{24, 30, 60, 90, 120}) {
                BalancedFramePacer pacer = new BalancedFramePacer();
                long period = Math.round(1e9 / hz);
                int count = 0;
                for (int slot = 0; slot < hz * 60; slot++) {
                    if (pacer.isDue(1_000_000_000L + slot * period, period, fps)) {
                        assertEquals(count * (double) hz / Math.min(hz, fps), slot, 0.501);
                        pacer.onRendered();
                        count++;
                    }
                }
                assertEquals(60 * Math.min(hz, fps), count);
            }
        }
    }

    @Test
    public void skipsEmptySlotsAndReanchorsAfterPauseOrRateChange() {
        BalancedFramePacer pacer = new BalancedFramePacer();
        assertTrue(pacer.isDue(PERIOD, PERIOD, 60));
        pacer.onRendered();
        assertFalse(pacer.isDue(2 * PERIOD, PERIOD, 60));
        assertTrue(pacer.isDue(3 * PERIOD, PERIOD, 60)); // No buffer.
        assertTrue(pacer.isDue(4 * PERIOD, PERIOD, 60));
        pacer.onRendered();
        assertFalse(pacer.isDue(5 * PERIOD, PERIOD, 60));
        assertTrue(pacer.isDue(100 * PERIOD, PERIOD, 60));
        pacer.onRendered();
        assertFalse(pacer.isDue(101 * PERIOD, PERIOD, 60));
        assertTrue(pacer.isDue(101 * PERIOD, 2 * PERIOD, 60));
        pacer.onRendered();
        assertTrue(pacer.isDue(PERIOD, 2 * PERIOD, 60));
    }
}

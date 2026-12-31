package com.limelight.binding.video;

import java.util.Map;
import org.junit.Test;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;

public class BenchmarkAggregateTest {
    @Test
    public void measuresAcrossAnHourWithoutKeepingPerFrameMaps() {
        long start = 5_000_000_000L;
        long end = start + 3_600_000_000_000L;
        BenchmarkAggregate aggregate = new BenchmarkAggregate(start, end, 120);
        aggregate.record(start - 1, 0, 2);
        for (int i = 0; i < 432_000; i++) {
            // Exercise signed frame IDs across the unsigned wire wrap boundary.
            int frame = -50 + i;
            long time = start + i * 8_333_333L;
            aggregate.record(time, frame, 1);
            aggregate.record(time, frame, 2);
            aggregate.record(time, frame, 4);
            aggregate.record(time + 2_000_000, frame, 5);
            aggregate.record(time + 2_000_000, frame, 6);
            aggregate.record(time + 4_000_000, frame, 8);
        }
        aggregate.record(end, 7, 2);
        Map<String, Object> report = aggregate.summary();
        assertEquals(120.0, (double) report.get("receivedFps"), 0.0001);
        assertEquals(432_000, report.get("decodeCount"));
        assertEquals(2.125, (double) report.get("decodeP9999"), 0.0001);
        assertEquals(0, report.get("suspectedFreezes"));
    }

    @Test
    public void countsFeedbackGapsAsSuspectedAndOmitsUnsupportedTails() {
        BenchmarkAggregate aggregate = new BenchmarkAggregate(0, 1_000_000_000L, 120);
        aggregate.record(1, 1, 8);
        aggregate.record(149_000_001, 2, 8);
        Map<String, Object> report = aggregate.summary();
        assertEquals(1, report.get("suspectedFreezes"));
        assertEquals(149.0, (double) report.get("suspectedWorstGapMs"), 0.001);
        assertFalse(report.containsKey("surfaceIntervalP99"));
        assertFalse(report.containsKey("presentedFps"));
    }
}

package com.echostream.client;

import java.util.Map;
import org.junit.Test;
import static org.junit.Assert.*;

public class EchoStampReportTest {
    @Test public void aggregateOnly() {
        Map<String, Object> r = EchoStampReport.summarize(new long[]{10,0,9,0,7,1,4,3,1,1500,5000});
        assertEquals(12, r.size());
        assertEquals("observed", r.get("stampAudit"));
        assertEquals(3L, r.get("stampTieBack"));
        assertEquals(5000L, r.get("stampMaxBackNs"));
    }
    @Test public void missingOrInconsistentCountsGiveNoMetrics() {
        for (long[] values : new long[][]{null, {}, new long[11],
                {10,0,10,0,0,0,0,0,0,0,0}, {10,0,9,0,1,0,2,2,0,0,5},
                {10,0,9,1,0,0,0,0,0,0,0}, {2,1,0,0,0,0,0,0,0,50000,0},
                {1,0,0,0,0,0,0,0,0,-1,0}}) {
            Map<String, Object> r = EchoStampReport.summarize(values);
            assertEquals(1, r.size());
            assertEquals("unavailable", r.get("stampAudit"));
        }
    }
    @Test public void retainInvalidOrDiscontinuousEvidence() {
        assertEquals("partial", EchoStampReport.summarize(
                new long[]{8,1,4,1,0,0,0,0,0,900,0}).get("stampAudit"));
        assertEquals("no_pairs", EchoStampReport.summarize(
                new long[]{8,8,0,0,0,0,0,0,0,0,0}).get("stampAudit"));
    }
}

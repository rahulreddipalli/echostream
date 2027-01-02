package com.echostream.client;

import java.io.IOException;
import java.util.concurrent.atomic.AtomicInteger;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import static org.junit.Assert.*;

@Config(manifest = Config.NONE, sdk = 33)
@RunWith(RobolectricTestRunner.class)
public class EchoBenchmarkCleanupTest {
    private static final String BENCH = "<currentgameuuid>" + EchoHostBridge.BENCHMARK_UUID + "</currentgameuuid>";
    private static final String ACTIVE = "<EchostreamCyberpunkResult/>";
    private static String info(String contents) {
        return "<?xml version=\"1.0\"?><root status_code=\"200\">" + contents + "</root>";
    }

    private static String skip(String xml) {
        return EchoBenchmarkCleanup.finish(true, () -> xml, uuid -> {
            throw new AssertionError("Unexpected cancel for fixture " + xml);
        });
    }

    @Test public void noContactForRejectedStartup() {
        assertEquals("not_launched", EchoBenchmarkCleanup.finish(false, () -> {
            throw new AssertionError("Unexpected status probe");
        }, uuid -> { throw new AssertionError("Unexpected cancel"); }));
    }

    @Test public void guardedCancelExactlyOnceForPendingOrCompleteOwnedRun() {
        for (String marker : new String[]{ACTIVE,
                "<EchostreamCyberpunkResult></EchostreamCyberpunkResult>",
                "<EchostreamCyberpunkResult>complete</EchostreamCyberpunkResult>"}) {
            AtomicInteger calls = new AtomicInteger();
            String result = EchoBenchmarkCleanup.finish(true, () -> info(marker + BENCH), uuid -> {
                assertEquals(EchoHostBridge.BENCHMARK_UUID, uuid);
                calls.incrementAndGet();
                return true;
            });
            assertEquals("closed", result);
            assertEquals(1, calls.get());
        }
    }

    @Test public void emptyOrReplacedOrUnownedRunNeverTriggersCancel() {
        assertEquals("already_idle", skip(info("<currentgameuuid/><state>SUNSHINE_SERVER_FREE</state>")));
        assertEquals("different_app", skip(info(ACTIVE + "<currentgameuuid>other</currentgameuuid>")));
        for (String xml : new String[]{null, "", info(BENCH), info(ACTIVE), info(BENCH + ACTIVE + BENCH),
                info(BENCH + ACTIVE + ACTIVE), info(BENCH + "<nested>" + ACTIVE + "</nested>"),
                info(BENCH + ACTIVE).replace("200", "403"), info(BENCH + ACTIVE).replace("</root>", ""),
                info(BENCH + "<EchostreamCyberpunkResult>cancelled</EchostreamCyberpunkResult>")}) {
            assertEquals("unconfirmed", skip(xml));
        }
    }

    @Test public void noBlindFallbackOrRetryOnNetworkFailure() {
        assertEquals("unconfirmed", EchoBenchmarkCleanup.finish(true,
                () -> { throw new IOException(); }, uuid -> { throw new AssertionError(); }));
        AtomicInteger calls = new AtomicInteger();
        assertEquals("unconfirmed", EchoBenchmarkCleanup.finish(true, () -> info(BENCH + ACTIVE), uuid -> {
            calls.incrementAndGet();
            throw new IOException();
        }));
        assertEquals(1, calls.get());
        assertEquals("unconfirmed", EchoBenchmarkCleanup.finish(true, () -> info(BENCH + ACTIVE), uuid -> false));
    }
}

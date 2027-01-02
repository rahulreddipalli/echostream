package com.limelight.preferences;

import org.junit.Test;
import static org.junit.Assert.*;
import static com.limelight.preferences.EchoSessionOptions.*;

public class EchoSessionOptionsTest {
    @Test public void gameplayPreservesExistingLeadsAndIgnoresLabOnlyValues() {
        assertEquals("11", gameplayLead(null));
        assertNull(leadNotice(null));
        for (String saved : new String[]{"10", "11", "12", "auto"}) {
            assertEquals(saved, gameplayLead(saved));
            assertNull(leadNotice(saved));
        }
        for (Object retired : new Object[]{"budget_only", "stay", "small_budget", "90", "0",
                "110", "1.1", "11 ", "", 10, true}) {
            assertEquals("11", gameplayLead(retired));
            assertNotNull(leadNotice(retired));
        }
        assertTrue(leadNotice("budget_only").contains("benchmark-only"));
    }

    @Test public void captureDefaultsAndOverridesStaySessionLocal() {
        assertEquals("legacy", capture("auto", false));
        assertEquals("source", capture(null, true));
        assertEquals("legacy", capture("legacy", true));
        assertEquals("source", capture("source", false));
        assertEquals("legacy", capture("unknown", false));
    }

    @Test public void reportLaunchRouteWithoutGuessingUnknownInterfaces() {
        assertEquals("Ethernet", launchTransport("eth0"));
        assertEquals("Wi-Fi", launchTransport("wlan1"));
        assertEquals("Cellular", launchTransport("rmnet_data1"));
        assertEquals("Unknown", launchTransport("tun0"));
        assertNull(launchTransport(null));
    }

    @Test public void displayRequestsRespectBounds() {
        assertEquals(120, displayHz("double", 59.94f));
        assertEquals(90, displayHz("match", 90));
        assertEquals(240, displayHz("240", 60));
        for (String bad : new String[]{"auto","highest","0","-1","481","abc",null})
            assertEquals(0, displayHz(bad, 60));
        assertEquals(60, phoneRate(60, 120, 0, 144, false), 0);
        assertEquals(120, phoneRate(60, 120, 0, 0, true), 0);
        assertEquals(119.88f, phoneRate(60, 120, 119.88f, 120, false), 0);
        assertEquals(90, phoneRate(60, 120, 0, 90, false), 0);
    }
}

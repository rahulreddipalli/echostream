package com.echostream.client;

import java.util.HashMap;
import java.util.Map;
import org.junit.Test;
import static org.junit.Assert.*;

public class EchoTransportEvidenceTest {
    private static Map<String, Object> snapshot(EchoTransportEvidence observations, String hint,
                                                 String launch, Boolean metered) {
        Map<String, Object> report = new HashMap<>();
        report.put("wifiMHz", 5180);
        report.put("wifiRssiDbm", -55);
        report.put("wifiLinkMbps", 800);
        report.put("wifiStandard", 6);
        observations.describe(report, hint, launch, metered);
        return report;
    }

    @Test public void distinguishVpnAndMultipleFromSingleTransport() {
        for (int mask = 0; mask < 16; mask++) {
            String expected = mask >= 8 ? "VPN" : mask == 0 ? "Unknown" :
                    mask == 1 ? "Wi-Fi" : mask == 2 ? "Ethernet" : mask == 4 ? "Cellular" : "Multiple";
            assertEquals(expected, EchoTransportEvidence.classify((mask & 8) != 0,
                    (mask & 1) != 0, (mask & 2) != 0, (mask & 4) != 0));
        }
    }

    @Test public void noInterfaceNamesOrUnjustifiedWifiMeasurements() {
        for (String hint : new String[]{"Unknown", "Wi-Fi", "Ethernet", "Cellular", "VPN", "Multiple"})
        for (String nic : new String[]{null, "eth1", "wlan1", "rmnet_data2", "tun0", "peer0"})
        for (Boolean metered : new Boolean[]{null, false, true}) {
            Map<String, Object> report = snapshot(new EchoTransportEvidence(), hint, nic, metered);
            boolean wifi = hint.equals("Wi-Fi") && (nic == null || nic.equals("wlan1"));
            for (String name : new String[]{"wifiMHz", "wifiRssiDbm", "wifiLinkMbps", "wifiStandard"})
                assertEquals(wifi, report.containsKey(name));
            assertEquals(metered, report.get("meteredBitrateSelected"));
            assertEquals(nic == null ? "network_hint" : "launch_socket", report.get("transportSource"));
            assertFalse(report.containsKey("udpTransport"));
            if (nic != null) assertFalse(report.toString().contains(nic));
            if ("eth1".equals(nic)) assertEquals("Ethernet", report.get("transport"));
            if ("tun0".equals(nic)) assertEquals("Unknown", report.get("transport"));
            if (nic == null || "VPN".equals(hint) || "Multiple".equals(hint) || "Unknown".equals(hint))
                assertFalse(report.containsKey("launchHintConflict"));
        }
    }

    @Test public void meteredWifiDefaultCanCoexistWithWiredLaunch() {
        EchoTransportEvidence history = new EchoTransportEvidence();
        Map<String, Object> first = snapshot(history, "Wi-Fi", "eth0", true);
        assertEquals("Wi-Fi", first.get("networkHint"));
        assertEquals("Ethernet", first.get("launchTransport"));
        assertEquals(true, first.get("meteredBitrateSelected"));
        assertEquals(true, first.get("launchHintConflict"));
        snapshot(history, "Unknown", "eth0", true);
        snapshot(history, "Ethernet", "eth0", true);
        Map<String, Object> last = snapshot(history, "Ethernet", "eth0", true);
        assertEquals(2, last.get("networkHintChanges"));
        assertEquals(false, last.get("launchHintConflict"));
        assertEquals(true, last.get("launchHintConflictSeen"));
        Map<String, Object> fresh = snapshot(new EchoTransportEvidence(), "Ethernet", "eth0", false);
        assertEquals(0, fresh.get("networkHintChanges"));
        assertEquals(false, fresh.get("launchHintConflictSeen"));
    }
}

package com.echostream.client;

import com.limelight.preferences.EchoSessionOptions;
import java.util.Map;

/** OS snapshots and an HTTPS interface class never prove the video datagram route. */
final class EchoTransportEvidence {
    private String previousHint;
    private int hintChanges;
    private boolean conflictSeen;

    static String classify(boolean vpn, boolean wifi, boolean ethernet, boolean cellular) {
        if (vpn) return "VPN";
        if ((wifi ? 1 : 0) + (ethernet ? 1 : 0) + (cellular ? 1 : 0) > 1) return "Multiple";
        if (wifi) return "Wi-Fi";
        if (ethernet) return "Ethernet";
        return cellular ? "Cellular" : "Unknown";
    }

    void describe(Map<String, Object> report, String hint, String launchInterface,
                  Boolean meteredSelection) {
        String launch = EchoSessionOptions.launchTransport(launchInterface);
        if (previousHint != null && !previousHint.equals(hint)) hintChanges++;
        previousHint = hint;
        report.put("networkHint", hint);
        report.put("networkHintChanges", hintChanges);
        if (meteredSelection != null) report.put("meteredBitrateSelected", meteredSelection);
        if (launch != null) report.put("launchTransport", launch);
        report.put("transport", launch != null ? launch : hint);
        report.put("transportSource", launch != null ? "launch_socket" : "network_hint");
        boolean comparable = launch != null && !"Unknown".equals(launch) &&
                ("Wi-Fi".equals(hint) || "Ethernet".equals(hint) || "Cellular".equals(hint));
        if (comparable) {
            boolean conflict = !hint.equals(launch);
            report.put("launchHintConflict", conflict);
            conflictSeen |= conflict;
        }
        report.put("launchHintConflictSeen", conflictSeen);
        if (!"Wi-Fi".equals(hint) || (launch != null && !"Wi-Fi".equals(launch))) {
            report.remove("wifiMHz");
            report.remove("wifiLinkMbps");
            report.remove("wifiRssiDbm");
            report.remove("wifiStandard");
        }
    }
}

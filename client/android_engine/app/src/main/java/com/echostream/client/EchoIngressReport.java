package com.echostream.client;

import com.limelight.preferences.EchoSessionOptions;
import java.net.NetworkInterface;
import java.net.SocketException;
import java.util.HashMap;
import java.util.Map;

/** Whole-session socket reads, including warmup and before packet validation. */
final class EchoIngressReport {
    private EchoIngressReport() {}

    interface Lookup {
        String name(int index) throws SocketException;
    }

    static Map<String, Object> summarize(long[] values) {
        return summarize(values, index -> {
            NetworkInterface nic = NetworkInterface.getByIndex(index);
            return nic == null ? null : nic.getName();
        });
    }

    static Map<String, Object> summarize(long[] values, Lookup lookup) {
        Map<String, Object> out = new HashMap<>();
        out.put("videoIngressStatus", "unavailable");
        if (values == null || values.length != 8 || values[0] != 1) return out;
        for (long value : values) if (value < 0) return out;
        long packets = values[1], bytes = values[2], identified = values[3], identifiedBytes = values[4];
        long truncated = values[5], changes = values[6], index = values[7];
        if (identified > packets || identifiedBytes > bytes || truncated > packets - identified ||
                bytes < packets || identifiedBytes < identified || bytes - identifiedBytes < packets - identified ||
                changes > Math.max(0L, identified - 1) || index > Integer.MAX_VALUE) return out;
        out.put("videoSocketReads", packets);
        out.put("videoSocketBytes", bytes);
        out.put("videoIngressReads", identified);
        out.put("videoIngressBytes", identifiedBytes);
        out.put("videoIngressTruncated", truncated);
        out.put("videoIngressChanges", changes);
        String status;
        if (packets == 0) status = "empty";
        else if (changes > 0) status = "mixed";
        else if (identified != packets || identifiedBytes != bytes) status = "partial";
        else {
            status = "unresolved";
            if (index > 0) {
                try {
                    String route = EchoSessionOptions.launchTransport(lookup.name((int) index));
                    if (route != null && !"Unknown".equals(route)) {
                        out.put("videoIngressTransport", route);
                        status = "single";
                    }
                } catch (SocketException | RuntimeException ignored) {
                    // The interface may have gone away before connection teardown.
                }
            }
        }
        out.put("videoIngressStatus", status);
        return out;
    }
}

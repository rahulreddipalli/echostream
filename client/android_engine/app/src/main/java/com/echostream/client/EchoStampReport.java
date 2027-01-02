package com.echostream.client;

import java.util.HashMap;
import java.util.Map;

/** Video datagrams, before packet validation. No clock anchors or absolute times. */
final class EchoStampReport {
    private EchoStampReport() {}

    private static final String[] FIELDS = {
        "Samples", "Invalid", "Pairs", "Resets", "RawTies", "RawBack", "MappedBack",
        "TieBack", "Outside", "MaxWidthNs", "MaxBackNs"
    };

    static Map<String, Object> summarize(long[] v) {
        Map<String, Object> out = new HashMap<>();
        out.put("stampAudit", "unavailable");
        if (v == null || v.length != FIELDS.length || v[0] == 0) return out;
        for (long value : v) if (value < 0) return out;
        long valid = v[0] - v[1];
        if (valid < 0 || v[2] > Math.max(0, valid - 1) || v[3] > Math.max(0, valid - 1 - v[2])
                || v[4] > v[2] || v[5] > v[2] - v[4] || v[6] > v[2]
                || v[7] > Math.min(v[4], v[6]) || v[8] > v[6] || v[9] >= 50000
                || (v[10] == 0) != (v[6] == 0)) return out;
        for (int i = 0; i < FIELDS.length; ++i) out.put("stamp" + FIELDS[i], v[i]);
        out.put("stampAudit", v[2] == 0 ? "no_pairs" : v[1] > 0 || v[3] > 0 ? "partial" : "observed");
        return out;
    }
}

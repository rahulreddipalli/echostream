package com.echostream.client;

import com.limelight.preferences.EchoSessionOptions;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;

/** One display-policy evaluation. A selected rate is only a hint. */
final class EchoDisplayRequest {
    private final int width, height, requested;
    private final boolean adaptive, intermediate, preferHighest;
    private final float fps;
    private float highest, supported, doubleRate, explicit;
    private final List<Float> rates = new ArrayList<>();

    EchoDisplayRequest(int width, int height, float fps, boolean adaptive,
                       int requested, boolean preferHighest, boolean intermediate) {
        this.width = width;
        this.height = height;
        this.fps = fps;
        this.adaptive = adaptive;
        this.requested = requested;
        this.preferHighest = preferHighest;
        this.intermediate = intermediate;
    }

    void consider(int modeWidth, int modeHeight, float rate) {
        if (width != modeWidth || height != modeHeight) return;
        if (!rates.contains(rate)) rates.add(rate);
        highest = Math.max(highest, rate);
        if (Math.abs(rate - requested) < 0.5f) explicit = rate;
        if (adaptive && Math.abs(rate - 2 * fps) <= 0.004f * fps) {
            doubleRate = Math.max(doubleRate, rate);
        }
        if (intermediate || rate <= fps) supported = Math.max(supported, rate);
    }

    float selectedHz() {
        float automatic = doubleRate > 0 ? doubleRate : Math.min(fps, supported);
        return EchoSessionOptions.phoneRate(automatic, highest, explicit,
                intermediate ? requested : 0, preferHighest);
    }

    void describe(Map<String, Object> report) {
        float selected = selectedHz();
        report.put("matchingResolutionHz", rates);
        if (preferHighest || requested > 0) {
            report.put("phoneRateFallback", selected <= 0 ||
                    (!preferHighest && Math.abs(requested - selected) > 0.5f));
        }
        report.put("phoneRateSelection", selected <= 0 ? "no_preference" :
                rates.contains(selected) ? "listed" : "intermediate");
    }

    /** Callback observations across the session, including startup and warmup. */
    static final class History {
        private int displayId, changes;
        private float lastHz;

        void observe(int id, float hz, Map<String, Object> report) {
            if (!(hz > 0 && hz < Float.POSITIVE_INFINITY)) return;
            if (lastHz > 0 && (displayId != id || lastHz != hz)) changes++;
            lastHz = hz;
            displayId = id;
            report.put("reportedRefreshHz", hz);
            report.put("displayOrRateChanges", changes);
        }
    }
}

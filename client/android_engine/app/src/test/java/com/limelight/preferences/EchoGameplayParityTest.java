package com.limelight.preferences;

import android.content.Context;
import android.content.SharedPreferences;
import androidx.preference.PreferenceManager;
import androidx.test.core.app.ApplicationProvider;
import com.limelight.shadows.ShadowGameManager;
import com.limelight.shadows.ShadowMoonBridge;
import java.util.Map;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

import static org.junit.Assert.*;

/** M4.10 profile-to-session boundary only. Host acceptance still needs a real session. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 33, shadows = {ShadowMoonBridge.class, ShadowGameManager.class})
public class EchoGameplayParityTest {
    @Test public void benchmarkAndOrdinaryPlayRespectTitleAndNextTitleInheritance() {
        Context context = ApplicationProvider.getApplicationContext();
        String first = "a".repeat(64);
        String next = "b".repeat(64);
        SharedPreferences global = PreferenceManager.getDefaultSharedPreferences(context);
        SharedPreferences title = EchoGameProfile.stored(context, first);
        global.edit().clear().putString("frame_pacing", "balanced")
                .putString("echo_capture_policy", "auto")
                .putString("adaptive_presentation_lead", "auto")
                .putBoolean("checkbox_ultra_low_latency", false).commit();
        title.edit().clear().putString("frame_pacing", "adaptive")
                .putString("echo_capture_policy", "source")
                .putString("adaptive_presentation_lead", "budget_only")
                .putBoolean("checkbox_ultra_low_latency", true).commit();
        Map<String, ?> before = title.getAll();
        Map<String, ?> defaults = global.getAll();
        Map<String, ?> stale = Map.of("benchmarkMode", "gameplay", "benchmarkWorkload", "cyberpunk",
                "benchmarkPacing", "latest", "benchmarkCapture", "legacy",
                "benchmarkAdaptiveVariant", "budget_only", "benchmarkUltraLowLatency", false);
        for (boolean benchmark : new boolean[]{true, false}) {
            EchoBenchmarkOptions opts = new EchoBenchmarkOptions(benchmark, stale);
            for (String id : new String[]{first, next, first}) {
                boolean custom = first.equals(id);
                SharedPreferences values = EchoGameProfile.editor(context, id);
                PreferenceConfiguration prefs = PreferenceConfiguration.readPreferences(context, values);
                float fps = prefs.fps;
                int bitrate = prefs.bitrate;
                opts.apply(prefs);
                assertEquals(fps, prefs.fps, 0f);
                assertEquals(bitrate, prefs.bitrate);
                assertEquals(custom ? "adaptive" : "balanced", EchoSessionOptions.pacing(prefs.framePacing));
                assertEquals(custom, prefs.enableUltraLowLatency);
                assertEquals(!custom, prefs.adaptiveLeadAuto);
                assertEquals(11, prefs.adaptiveLeadTenths);
                assertEquals(custom, prefs.adaptiveLeadNotice != null);
                assertEquals(custom ? "source" : "legacy", EchoSessionOptions.capture(
                        values.getString("echo_capture_policy", "auto"), opts.overrides));
            }
        }
        assertEquals(before, title.getAll());
        assertEquals(defaults, global.getAll());
        assertTrue(EchoGameProfile.stored(context, next).getAll().isEmpty());
    }
}

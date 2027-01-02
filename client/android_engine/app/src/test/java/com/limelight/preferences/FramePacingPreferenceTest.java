package com.limelight.preferences;

import android.content.Context;
import android.content.SharedPreferences;
import androidx.preference.PreferenceManager;
import androidx.test.core.app.ApplicationProvider;

import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

import static org.junit.Assert.assertEquals;

@Config(manifest = Config.NONE, sdk = 33)
@RunWith(RobolectricTestRunner.class)
public class FramePacingPreferenceTest {
    @Test
    public void titleLeadIsInheritedWithoutWritingBackOrLeakingExperiments() {
        Context context = ApplicationProvider.getApplicationContext();
        SharedPreferences global = PreferenceManager.getDefaultSharedPreferences(context);
        String id = "b".repeat(64);
        SharedPreferences game = EchoGameProfile.stored(context, id);
        String key = EchoSessionOptions.ADAPTIVE_LEAD_KEY;
        PreferenceConfiguration session = new PreferenceConfiguration();
        global.edit().putString(key, "auto").commit();
        session.readGameplayLead(EchoGameProfile.editor(context, id));
        assertEquals(true, session.adaptiveLeadAuto);
        game.edit().putString(key, "12").commit();
        session.readGameplayLead(EchoGameProfile.editor(context, id));
        assertEquals(false, session.adaptiveLeadAuto);
        assertEquals(12, session.adaptiveLeadTenths);
        game.edit().putString(key, "budget_only").commit();
        session.benchmarkAdaptiveVariant = "stay";
        session.benchmarkLeadHundredths = 75;
        session.benchmarkDeadlineFloor = false;
        session.readGameplayLead(EchoGameProfile.editor(context, id));
        assertEquals(false, session.adaptiveLeadAuto);
        assertEquals(11, session.adaptiveLeadTenths);
        assertEquals("device", session.benchmarkAdaptiveVariant);
        assertEquals(-1, session.benchmarkLeadHundredths);
        assertEquals(true, session.benchmarkDeadlineFloor);
        assertEquals(EchoSessionOptions.leadNotice("budget_only"), session.adaptiveLeadNotice);
        assertEquals("budget_only", game.getString(key, null));
        assertEquals("auto", global.getString(key, null));
        game.edit().remove(key).commit();
        session.readGameplayLead(EchoGameProfile.editor(context, id));
        assertEquals(true, session.adaptiveLeadAuto);
        assertEquals(null, session.adaptiveLeadNotice);
    }

    @Test
    public void adaptiveUsesTheSamePreferenceAndInheritanceAsOtherModes() {
        Context context = ApplicationProvider.getApplicationContext();
        SharedPreferences global = PreferenceManager.getDefaultSharedPreferences(context);
        String gameId = "a".repeat(64);
        SharedPreferences game = EchoGameProfile.stored(context, gameId);

        assertEquals(PreferenceConfiguration.FRAME_PACING_MIN_LATENCY,
                PreferenceConfiguration.getFramePacingValue(global));

        global.edit().putString("frame_pacing", "adaptive").commit();
        assertEquals(PreferenceConfiguration.FRAME_PACING_ADAPTIVE,
                PreferenceConfiguration.getFramePacingValue(EchoGameProfile.editor(context, gameId)));

        game.edit().putString("frame_pacing", "balanced").commit();
        assertEquals(PreferenceConfiguration.FRAME_PACING_BALANCED,
                PreferenceConfiguration.getFramePacingValue(EchoGameProfile.editor(context, gameId)));
        assertEquals(PreferenceConfiguration.FRAME_PACING_ADAPTIVE,
                PreferenceConfiguration.getFramePacingValue(global));
    }
}

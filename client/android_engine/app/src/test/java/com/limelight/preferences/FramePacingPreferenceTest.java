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

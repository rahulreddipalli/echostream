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
import static org.junit.Assert.assertTrue;

@Config(manifest = Config.NONE, sdk = 33)
@RunWith(RobolectricTestRunner.class)
public class EchoRumbleModeTest {
    private final Context context = ApplicationProvider.getApplicationContext();
    private final SharedPreferences global = PreferenceManager.getDefaultSharedPreferences(context);

    @Test
    public void readsExistingPreferences() {
        assertEquals(EchoRumbleMode.CONTROLLER, EchoRumbleMode.read(global));
        global.edit().putBoolean(EchoRumbleMode.FALLBACK, true).commit();
        assertEquals(EchoRumbleMode.DEVICE, EchoRumbleMode.read(global));
        global.edit().remove(EchoRumbleMode.FALLBACK).putBoolean(EchoRumbleMode.FORCE_DEVICE, true).commit();
        assertEquals(EchoRumbleMode.DEVICE, EchoRumbleMode.read(global));
        global.edit().putBoolean(EchoRumbleMode.KEY, false).commit();
        assertEquals(EchoRumbleMode.OFF, EchoRumbleMode.read(global));
    }

    @Test
    public void eachGameModeOverridesTheWholeGlobalSelection() {
        String id = "a".repeat(64);
        SharedPreferences game = EchoGameProfile.stored(context, id);
        assertTrue(EchoRumbleMode.DEVICE.save(global));
        assertEquals(EchoRumbleMode.DEVICE, EchoRumbleMode.read(EchoGameProfile.editor(context, id)));

        for (EchoRumbleMode mode : EchoRumbleMode.values()) {
            assertTrue(mode.save(game));
            assertEquals(mode, EchoRumbleMode.read(EchoGameProfile.editor(context, id)));
            assertEquals(EchoRumbleMode.DEVICE, EchoRumbleMode.read(global));
        }

        game.edit().clear().commit();
        assertEquals(EchoRumbleMode.DEVICE, EchoRumbleMode.read(EchoGameProfile.editor(context, id)));
    }
}

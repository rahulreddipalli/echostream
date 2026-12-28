package com.limelight.binding;

import android.content.Context;

import com.limelight.binding.audio.AndroidAudioRenderer;
import com.limelight.binding.crypto.AndroidCryptoProvider;
import com.limelight.nvstream.av.audio.AudioRenderer;
import com.limelight.nvstream.http.LimelightCryptoProvider;

public class PlatformBinding {
    private static android.content.SharedPreferences echoIdentities(Context c) {
        return c.getSharedPreferences("echo-host-identities", Context.MODE_PRIVATE);
    }

    public static LimelightCryptoProvider getCryptoProvider(Context c, String hostUuid) {
        String identity = hostUuid == null ? "client" :
            echoIdentities(c).getString(hostUuid, "client");
        return new AndroidCryptoProvider(c, identity);
    }

    public static void beginEchoPairing(Context c, String hostUuid) {
        forgetEchoPairing(c, hostUuid);
        String identity = "echo-" + java.util.UUID.randomUUID();
        if (!echoIdentities(c).edit().putString(hostUuid, identity).commit())
            throw new IllegalStateException("Couldn't save this PC's pairing identity");
    }

    public static void forgetEchoPairing(Context c, String hostUuid) {
        String identity = echoIdentities(c).getString(hostUuid, null);
        if (identity == null) return;
        echoIdentities(c).edit().remove(hostUuid).commit();
        c.deleteFile(identity + ".crt");
        c.deleteFile(identity + ".key");
    }

    public static LimelightCryptoProvider getCryptoProvider(Context c) {
        return new AndroidCryptoProvider(c);
    }
}

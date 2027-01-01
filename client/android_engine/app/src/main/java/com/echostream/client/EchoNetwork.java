package com.echostream.client;

import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;

public final class EchoNetwork {
    private EchoNetwork() {}

    // An Ethernet tether can reach the paired PC without any internet/default network.
    // Leave socket routing to Android and preserve normal metered/default handling.
    @SuppressWarnings("deprecation")
    static NetworkCapabilities localEthernet(ConnectivityManager manager) {
        if (manager.getActiveNetwork() != null) return null;
        for (Network candidate : manager.getAllNetworks()) {
            NetworkCapabilities caps = manager.getNetworkCapabilities(candidate);
            if (caps != null && caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET)
                    && caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)) {
                return caps;
            }
        }
        return null;
    }

    public static boolean isMetered(ConnectivityManager manager) {
        if (manager == null) return false;
        NetworkCapabilities wired = localEthernet(manager);
        return wired == null ? manager.isActiveNetworkMetered()
                : !wired.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED);
    }
}

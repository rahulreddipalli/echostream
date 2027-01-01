package com.echostream.client;

import android.app.Activity;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.ServiceConnection;
import android.net.ConnectivityManager;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.provider.Settings;

import com.limelight.binding.PlatformBinding;
import com.limelight.computers.ComputerManagerService;
import com.limelight.nvstream.http.ComputerDetails;
import com.limelight.nvstream.http.HostHttpResponseException;
import com.limelight.nvstream.http.NvApp;
import com.limelight.nvstream.http.NvHTTP;
import com.limelight.nvstream.http.PairingManager;
import com.limelight.nvstream.wol.WakeOnLanSender;
import com.limelight.utils.ServerHelper;

import java.io.IOException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/** A UI-free adapter around Artemis's existing discovery, database and pairing service. */
final class EchoHostBridge {
    private final Activity activity;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService work = Executors.newSingleThreadExecutor();
    private volatile ComputerManagerService.ComputerManagerBinder binder;
    private volatile boolean ready, destroyed;
    private boolean bound, requested, foreground, polling, pairing;
    private volatile boolean pairCancelled;
    private volatile NvHTTP pairingHttp;
    private String discoveryError;
    private final Map<String, Long> observed = new java.util.concurrent.ConcurrentHashMap<>();
    private static final long OBSERVATION_MS = 15000;
    private Thread readiness;

    EchoHostBridge(Activity activity) { this.activity = activity; }

    private final ServiceConnection connection = new ServiceConnection() {
        @Override public void onServiceConnected(ComponentName name, IBinder service) {
            final ComputerManagerService.ComputerManagerBinder local =
                (ComputerManagerService.ComputerManagerBinder) service;
            binder = local;
            readiness = new Thread(() -> {
                local.waitForReady();
                if (Thread.currentThread().isInterrupted()) return;
                main.post(() -> {
                    if (!destroyed && binder == local) {
                        ready = true;
                        startIfNeeded();
                    }
                });
            }, "EchoStream discovery readiness");
            readiness.start();
        }
        @Override public void onServiceDisconnected(ComponentName name) {
            ready = false;
            polling = false;
            binder = null;
        }
    };

    private void ensureBound() {
        if (!bound && !destroyed) {
            bound = activity.bindService(new Intent(activity, ComputerManagerService.class),
                connection, Context.BIND_AUTO_CREATE);
            if (!bound) discoveryError = "Could not connect to the discovery service.";
        }
    }

    private void startIfNeeded() {
        if (requested && foreground) {
            ConnectivityManager network = activity.getSystemService(ConnectivityManager.class);
            if (network != null && network.getActiveNetwork() == null &&
                    EchoNetwork.localEthernet(network) == null) {
                stopPolling();
                discoveryError = "No network connection";
                return;
            }
        }
        if (ready && binder != null && requested && foreground && !polling && !pairing && !destroyed) {
            try {
                binder.startPolling(details -> {
                    if (details.uuid != null && details.state == ComputerDetails.State.ONLINE)
                        observed.put(details.uuid, android.os.SystemClock.elapsedRealtime());
                });
                polling = true;
                discoveryError = null;
            } catch (RuntimeException ex) {
                polling = false;
                discoveryError = "Discovery unavailable";
            }
        }
    }

    private void stopPolling() {
        if (polling && binder != null) binder.stopPolling();
        polling = false;
        observed.clear();
    }

    void resume() { foreground = true; startIfNeeded(); }
    void pause() { foreground = false; stopPolling(); }
    void releaseForStream() {
        // ShortcutTrampoline owns its own service binding and polling listener.
        // Drop EchoStream's binding so its normal unbind cleanup can run.
        requested = false;
        foreground = false;
        stopPolling();
        if (readiness != null) readiness.interrupt();
        ready = false;
        binder = null;
        if (bound) { activity.unbindService(connection); bound = false; }
    }
    void close() {
        destroyed = true;
        cancelPair();
        stopPolling();
        if (readiness != null) readiness.interrupt();
        work.shutdownNow();
        if (bound) { activity.unbindService(connection); bound = false; }
        binder = null;
    }

    private void discover() {
        requested = true;
        ensureBound();
        startIfNeeded();
    }

    private Map<String,Object> hostMap(ComputerDetails pc) {
        Map<String,Object> row = new HashMap<>();
        row.put("uuid", pc.uuid);
        row.put("name", pc.name == null ? "Unknown PC" : pc.name);
        row.put("echoStreamHost", pc.echoStreamHost);
        ComputerDetails.AddressTuple addr = pc.activeAddress != null ? pc.activeAddress :
            pc.localAddress != null ? pc.localAddress : pc.manualAddress;
        row.put("address", addr == null ? "" : addr.address);
        boolean recent = polling && android.os.SystemClock.elapsedRealtime() -
            observed.getOrDefault(pc.uuid, -OBSERVATION_MS) < OBSERVATION_MS;
        row.put("state", pc.state == ComputerDetails.State.ONLINE && !recent
            ? "unknown" : pc.state.name().toLowerCase(java.util.Locale.ROOT));
        // A pinned server certificate is the durable trust relationship, including when offline.
        row.put("saved", pc.serverCert != null);
        row.put("paired", pc.serverCert != null && pc.pairState == PairingManager.PairState.PAIRED);
        row.put("canWake", pc.macAddress != null && pc.macAddress.matches("(?i)[0-9a-f]{2}(:[0-9a-f]{2}){5}") &&
            (pc.localAddress != null || pc.manualAddress != null || pc.remoteAddress != null || pc.ipv6Address != null));
        return row;
    }

    private Map<String,Object> snapshot() {
        startIfNeeded();
        Map<String,Object> result = new HashMap<>();
        List<Map<String,Object>> hosts = new ArrayList<>();
        ComputerManagerService.ComputerManagerBinder local = binder;
        if (ready && local != null) {
            for (ComputerDetails pc : local.echoSnapshotComputers()) {
                if (pc.uuid != null && !pc.uuid.isEmpty() && Boolean.TRUE.equals(pc.echoStreamHost)) {
                    hosts.add(hostMap(pc));
                }
            }
        }
        result.put("hosts", hosts);
        result.put("ready", ready);
        result.put("scanning", polling);
        result.put("error", discoveryError);
        return result;
    }

    private interface Task { Object run() throws Exception; }
    private void async(MethodChannel.Result result, Task task) {
        work.execute(() -> {
            try {
                Object value = task.run();
                main.post(() -> { if (!destroyed) result.success(value); });
            } catch (Exception e) {
                main.post(() -> { if (!destroyed) result.error("origin", safeMessage(e), null); });
            }
        });
    }
    private String safeMessage(Exception e) {
        if (e instanceof IllegalStateException) return e.getMessage();
        return "Could not contact the PC. Check its network and pairing.";
    }

    private ComputerManagerService.ComputerManagerBinder waitBinder() throws Exception {
        long until = android.os.SystemClock.elapsedRealtime() + 10000;
        while ((!ready || binder == null) && !destroyed &&
               android.os.SystemClock.elapsedRealtime() < until) Thread.sleep(100);
        if (!ready || binder == null || destroyed) throw new IllegalStateException("Discovery is not ready.");
        return binder;
    }

    private ComputerDetails awaitComputer(ComputerManagerService.ComputerManagerBinder local, String uuid, boolean online) throws Exception {
        long until = android.os.SystemClock.elapsedRealtime() + 10000;
        do {
            ComputerDetails pc = local.getComputer(uuid);
            if (pc != null && (!online || (pc.state == ComputerDetails.State.ONLINE && pc.activeAddress != null))) {
                if (!Boolean.TRUE.equals(pc.echoStreamHost)) {
                    throw new IllegalStateException("Select a PC running EchoStream Host.");
                }
                return new ComputerDetails(pc);
            }
            Thread.sleep(200);
        } while (!destroyed && android.os.SystemClock.elapsedRealtime() < until);
        throw new IllegalStateException(online ? "PC is offline or still waking." : "PC is no longer saved.");
    }

    private NvHTTP http(ComputerManagerService.ComputerManagerBinder local, ComputerDetails pc) throws IOException {
        return new NvHTTP(ServerHelper.getCurrentAddressFromComputer(pc), pc.httpsPort,
            local.getUniqueId(), pc.serverCert, PlatformBinding.getCryptoProvider(activity, pc.uuid));
    }

    private NvHTTP authenticated(ComputerManagerService.ComputerManagerBinder local, ComputerDetails pc)
            throws Exception {
        if (pc.serverCert == null) throw new IllegalStateException("Pairing required");
        NvHTTP conn = http(local, pc);
        conn.requireEchoPinnedCertificate();
        return conn;
    }

    static final String BENCHMARK_UUID = "72cf5bda-18cf-4876-b1f1-6aa18c7ae672";

    void resolveEmbeddedTarget(String uuid, boolean benchmark, boolean cyberpunkBenchmark,
                               java.util.function.BiConsumer<EmbeddedTarget, Exception> callback) {
        discover();
        work.execute(() -> {
            try {
                ComputerManagerService.ComputerManagerBinder local = waitBinder();
                ComputerDetails pc = awaitComputer(local, uuid, true);
                NvHTTP status = authenticated(local, pc);
                String info = status.getEchoServerInfo();
                boolean virtualDisplay = status.supportsEchoVirtualDisplay(info);
                NvApp benchmarkApp = null;
                if (benchmark) {
                    if (cyberpunkBenchmark && !status.supportsCyberpunkBenchmark(info)) {
                        main.post(() -> callback.accept(null,
                                new BenchmarkUnavailable("This PC needs a host build with Cyberpunk benchmark support.")));
                        return;
                    }
                    if (status.isEchoGameRunning(info)) {
                        main.post(() -> callback.accept(null,
                                new BenchmarkUnavailable("Close the current game before starting the test.")));
                        return;
                    }
                    for (NvApp app : status.getAppList()) {
                        if (BENCHMARK_UUID.equals(app.getAppUUID())) {
                            benchmarkApp = app;
                            break;
                        }
                    }
                    if (!virtualDisplay || benchmarkApp == null) {
                        main.post(() -> callback.accept(null,
                                new BenchmarkUnavailable("This PC needs a host build with Stream Benchmark support.")));
                        return;
                    }
                }
                EmbeddedTarget target = new EmbeddedTarget(pc, local.getUniqueId(), status, virtualDisplay, benchmarkApp);
                main.post(() -> callback.accept(target, null));
            } catch (Exception error) {
                main.post(() -> callback.accept(null, error));
            }
        });
    }

    static final class BenchmarkUnavailable extends Exception {
        BenchmarkUnavailable(String message) { super(message); }
    }

    static final class EmbeddedTarget {
        final ComputerDetails pc;
        final String uniqueId;
        final NvHTTP status;
        final boolean virtualDisplay;
        final NvApp benchmarkApp;

        EmbeddedTarget(ComputerDetails pc, String uniqueId, NvHTTP status, boolean virtualDisplay,
                       NvApp benchmarkApp) {
            this.pc = pc;
            this.uniqueId = uniqueId;
            this.status = status;
            this.virtualDisplay = virtualDisplay;
            this.benchmarkApp = benchmarkApp;
        }
    }

    private Map<String, Object> runningGame(NvHTTP conn, String uuid) throws Exception {
        String info = conn.getEchoServerInfo();
        if (conn.getPairState(info) != PairingManager.PairState.PAIRED)
            throw new IllegalStateException("Pairing required");
        if (!conn.isEchoGameRunning(info)) return null;
        int id = conn.getCurrentGame(info);
        Map<String, Object> session = new HashMap<>();
        session.put("hostUuid", uuid);
        session.put("appId", id);
        session.put("appUuid", conn.getCurrentGameUUID(info));
        return session;
    }

    private Object closeGame(String uuid, Integer id, String appUuid) throws Exception {
        ComputerManagerService.ComputerManagerBinder local = waitBinder();
        NvHTTP conn = authenticated(local, awaitComputer(local, uuid, true));
        Map<String, Object> running = runningGame(conn, uuid);
        if (running == null) return null;
        boolean same = appUuid != null && !appUuid.isEmpty() && running.get("appUuid") != null
            ? appUuid.equals(running.get("appUuid")) : java.util.Objects.equals(id, running.get("appId"));
        if (!same) throw new IllegalStateException("The active game changed.");
        boolean verifying = false;
        long deadline = android.os.SystemClock.elapsedRealtime() + 10000;
        while (true) {
            try {
                if (!conn.quitApp(appUuid, verifying) || runningGame(conn, uuid) != null)
                    throw new IllegalStateException("Game still running.");
                return null;
            } catch (HostHttpResponseException error) {
                switch (error.getErrorCode()) {
                    case 409:
                        if (appUuid == null || appUuid.isEmpty() ||
                                android.os.SystemClock.elapsedRealtime() >= deadline) {
                            throw new IllegalStateException("Game still running. Finish closing it on the PC and try again.");
                        }
                        verifying = true;
                        Thread.sleep(500);
                        break;
                    case 412:
                        throw new IllegalStateException("The active game changed.");
                    case 422:
                        throw new IllegalStateException("EchoStream couldn't identify the game window. Close the game on the PC.");
                    default:
                        throw error;
                }
            }
        }
    }

    private Map<String,Object> library(String uuid, boolean rescan) throws Exception {
        ComputerManagerService.ComputerManagerBinder local = waitBinder();
        ComputerDetails pc = awaitComputer(local, uuid, true);
        NvHTTP conn = authenticated(local, pc);
        List<Map<String,Object>> games = new ArrayList<>();
        for (NvApp app : rescan ? conn.getEchoScannedAppList() : conn.getAppList()) {
            if (app.getAppName() == null || app.getAppName().isEmpty() || app.getAppId() <= 0) continue;
            String appUuid = app.getAppUUID();
            if (BENCHMARK_UUID.equals(appUuid)) continue;
            Map<String,Object> game = new HashMap<>();
            game.put("id", pc.uuid + ":" + (appUuid == null || appUuid.isEmpty() ? app.getAppId() : appUuid));
            game.put("name", app.getAppName());
            game.put("app_uuid", appUuid == null || appUuid.isEmpty() ? null : appUuid);
            game.put("app_id", app.getAppId());
            if (app.getSteamAppId() > 0) game.put("steam_app_id", app.getSteamAppId());
            game.put("hdr", app.isHdrSupported());
            games.add(game);
        }
        Map<String,Object> result = new HashMap<>();
        result.put("version", 1);
        result.put("host_uuid", pc.uuid);
        result.put("host_name", pc.name == null ? "Host" : pc.name);
        result.put("host_address", pc.activeAddress.address);
        result.put("games", games);
        return result;
    }

    private void cancelPair() {
        pairCancelled = true;
        NvHTTP conn = pairingHttp;
        if (conn != null) conn.cancelEchoRequests();
    }

    private void pair(String uuid, String pin, boolean passwordMode, MethodChannel.Result result) {
        if (pairing) { result.error("pair", "A pairing request is already running.", null); return; }
        if (pin == null || !(passwordMode ? pin.matches("[ -~]{1,64}") : pin.matches("[0-9]{4}"))) {
            result.error("pair", passwordMode ? "Enter the PC's pairing password." : "Invalid PIN.", null);
            return;
        }
        if (!ready || binder == null) { result.error("pair", "Discovery is not ready.", null); return; }
        ComputerManagerService.ComputerManagerBinder local = binder;
        ComputerDetails live = local.getComputer(uuid);
        if (live == null || live.state != ComputerDetails.State.ONLINE || live.activeAddress == null) {
            result.error("pair", "PC must be online to pair.", null); return;
        }
        if (!Boolean.TRUE.equals(live.echoStreamHost)) {
            result.error("pair", "Select a PC running EchoStream Host.", null); return;
        }
        final ComputerDetails pc = new ComputerDetails(live);
        pairing = true;
        pairCancelled = false;
        stopPolling();
        work.execute(() -> {
            String failure = null;
            String failureCode = "pair";
            Map<String,Object> host = null;
            try {
                local.waitForPollingStopped();
                if (pairCancelled) throw new IllegalStateException("Pairing cancelled.");
                if (pc.serverCert == null) PlatformBinding.beginEchoPairing(activity, pc.uuid);
                NvHTTP conn = http(local, pc);
                try {
                    conn.setPairingDeviceName(Settings.Global.getString(
                            activity.getContentResolver(), Settings.Global.DEVICE_NAME));
                } catch (SecurityException ignored) {
                    // Some Android builds restrict access to the configured name.
                }
                pairingHttp = conn;
                if (pairCancelled) throw new IllegalStateException("Pairing cancelled.");
                conn.limitEchoPairingWait();
                if (!(pc.serverCert != null && conn.getPairState() == PairingManager.PairState.PAIRED)) {
                    PairingManager pm = conn.getPairingManager();
                    String serverInfo = conn.getServerInfo(true);
                    if (pairCancelled) throw new IllegalStateException("Pairing cancelled.");
                    ComputerDetails responding = conn.getComputerDetails(serverInfo);
                    if (!Boolean.TRUE.equals(responding.echoStreamHost) || !pc.uuid.equals(responding.uuid)) {
                        throw new IllegalStateException("The PC is no longer the EchoStream Host you selected.");
                    }
                    if (passwordMode && !conn.hasEchoPasswordPairing(serverInfo)) {
                        throw new HostHttpResponseException(403, "Password pairing is unavailable");
                    }
                    PairingManager.PairState state = passwordMode
                            ? pm.pairWithEchoPassword(serverInfo, pin)
                            : pm.pair(serverInfo, pin, null);
                    if (state != PairingManager.PairState.PAIRED || pm.getPairedCert() == null)
                        throw new IllegalStateException(state == PairingManager.PairState.PIN_WRONG ?
                            (passwordMode ? "Incorrect pairing password." : "Incorrect PIN. Try again.")
                            : "Pairing was not accepted by the PC.");
                    if (pairCancelled) throw new IllegalStateException("Pairing cancelled.");
                    local.echoSavePairing(pc.uuid, pm.getPairedCert());
                }
                host = hostMap(local.getComputer(uuid));
            } catch (Exception e) {
                if (pc.serverCert == null) PlatformBinding.forgetEchoPairing(activity, pc.uuid);
                failure = pairCancelled ? "Pairing cancelled." : safeMessage(e);
                if (!pairCancelled && passwordMode && e instanceof HostHttpResponseException) {
                    int status = ((HostHttpResponseException) e).getErrorCode();
                    if (status == 403 || status == 429) {
                        failureCode = "pair_use_pin";
                        failure = status == 429 ? "Password attempts exhausted. Use PIN pairing."
                                : "Password pairing is unavailable on this PC. Use PIN pairing.";
                    }
                }
            }
            finally { pairingHttp = null; }
            final String error = failure;
            final String errorCode = failureCode;
            final Map<String,Object> value = host;
            main.post(() -> {
                pairing = false;
                if (destroyed) return;
                startIfNeeded();
                if (error == null) result.success(value);
                else result.error(errorCode, error, null);
            });
        });
    }

    boolean handle(MethodCall call, MethodChannel.Result result) {
        String uuid = call.argument("uuid");
        switch (call.method) {
            case "originStart": discover(); result.success(null); return true;
            case "originStop": requested = false; stopPolling(); result.success(null); return true;
            case "originSnapshot": result.success(snapshot()); return true;
            case "originPin": result.success(PairingManager.generatePinString()); return true;
            case "originPair": pair(uuid, call.argument("pin"), false, result); return true;
            case "originPairWithPassword": pair(uuid, call.argument("password"), true, result); return true;
            case "originCancelPair": cancelPair(); result.success(null); return true;
            case "originAdd":
                discover();
                String address = call.argument("address");
                Integer port = call.argument("port");
                if (address == null || address.trim().isEmpty() || port == null || port < 1 || port > 65535) {
                    result.error("origin", "Invalid PC address.", null); return true;
                }
                async(result, () -> {
                    ComputerManagerService.ComputerManagerBinder local = waitBinder();
                    ComputerDetails candidate = new ComputerDetails();
                    candidate.manualAddress = new ComputerDetails.AddressTuple(address, port);
                    if (local.addComputerBlocking(candidate)) return hostMap(candidate);
                    throw new IllegalStateException("EchoStream Host not found at that address.");
                });
                return true;
            case "originLibrary":
                discover();
                boolean rescan = Boolean.TRUE.equals(call.argument("rescan"));
                async(result, () -> library(uuid, rescan));
                return true;
            case "originProbe":
                discover();
                async(result, () -> {
                    ComputerManagerService.ComputerManagerBinder local = waitBinder();
                    ComputerDetails pc = awaitComputer(local, uuid, true);
                    return runningGame(authenticated(local, pc), uuid);
                });
                return true;
            case "originCloseGame":
                discover();
                async(result, () -> closeGame(uuid, call.argument("appId"), call.argument("appUuid")));
                return true;
            case "originWake":
                discover();
                async(result, () -> {
                    ComputerDetails pc = awaitComputer(waitBinder(), uuid, false);
                    if (pc.serverCert == null) throw new IllegalStateException("Pair this PC before waking it.");
                    WakeOnLanSender.sendWolPacket(pc);
                    return null;
                });
                return true;
            case "originForget":
                async(result, () -> {
                    ComputerManagerService.ComputerManagerBinder local = waitBinder();
                    ComputerDetails pc = awaitComputer(local, uuid, false);
                    try {
                        if (pc.state == ComputerDetails.State.ONLINE && pc.activeAddress != null) {
                            NvHTTP conn = authenticated(local, pc);
                            conn.getEchoServerInfo();
                            conn.unpair();
                        }
                    } catch (Exception ignored) {
                        // The Host may be offline or decline remote revocation.
                    }
                    local.removeComputer(pc);
                    PlatformBinding.forgetEchoPairing(activity, uuid);
                    observed.remove(uuid);
                    local.echoRediscoverComputer(pc);
                    return null;
                });
                return true;
            default: return false;
        }
    }
}

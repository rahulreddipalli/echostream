"""Expose narrow native service methods for the Echo host directory."""
from pathlib import Path
import shutil

DIR = Path(__file__).resolve().parent

def once(text, before, after):
    if text.count(before) != 1:
        raise ValueError(f"Expected pinned host engine anchor {before!r}")
    return text.replace(before, after, 1)

def patch_hosts(artemis: Path) -> None:
    java = artemis / "app/src/main/java"
    service = java / "com/limelight/computers/ComputerManagerService.java"
    s = service.read_text()
    s = once(s, "        public ComputerDetails getComputer(String uuid) {", """        // Echo reads copies of the same database-backed native host records.
        public java.util.List<ComputerDetails> echoSnapshotComputers() {
            java.util.List<ComputerDetails> result = new java.util.ArrayList<>();
            synchronized (pollingTuples) {
                for (PollingTuple tuple : pollingTuples) {
                    result.add(new ComputerDetails(tuple.computer));
                }
            }
            return result;
        }

        // Persist the certificate immediately after the original cryptographic
        // pairing handshake, rather than relying on the next periodic poll.
        public void echoSavePairing(String uuid, java.security.cert.X509Certificate cert) {
            if (cert == null) throw new IllegalArgumentException("Missing paired certificate");
            synchronized (pollingTuples) {
                for (PollingTuple tuple : pollingTuples) {
                    if (!uuid.equals(tuple.computer.uuid)) continue;
                    synchronized (tuple.networkLock) {
                        if (!getLocalDatabaseReference()) throw new IllegalStateException("Host database unavailable");
                        try {
                            tuple.computer.serverCert = cert;
                            tuple.computer.pairState = PairingManager.PairState.PAIRED;
                            dbManager.updateComputer(tuple.computer);
                            return;
                        } finally {
                            releaseLocalDatabaseReference();
                        }
                    }
                }
            }
            throw new IllegalStateException("PC no longer saved");
        }

        public ComputerDetails getComputer(String uuid) {""")
    service.write_text(s)
    http = java / "com/limelight/nvstream/http/NvHTTP.java"
    s = http.read_text()
    s = once(s, "    private X509Certificate serverCert;", """    private X509Certificate serverCert;
    private boolean echoRequirePairedCertificate;

    public void requireEchoPinnedCertificate() {
        if (serverCert == null) throw new IllegalStateException("No pinned PC certificate");
        echoRequirePairedCertificate = true;
    }""")
    s = once(s, "            public void checkServerTrusted(X509Certificate[] certs, String authType) throws CertificateException {", """            public void checkServerTrusted(X509Certificate[] certs, String authType) throws CertificateException {
                if (echoRequirePairedCertificate) {
                    if (certs.length == 0 || serverCert == null || !certs[0].equals(serverCert))
                        throw new CertificateException("Echo paired certificate mismatch");
                    return;
                }""")
    s = once(s, "    void setServerCert(X509Certificate serverCert) {", """    // Only Echo's explicit pairing operation opts into a bounded PIN wait.
    public void limitEchoPairingWait() {
        httpClientLongConnectNoReadTimeout = httpClientLongConnectNoReadTimeout.newBuilder()
                .callTimeout(180, TimeUnit.SECONDS).build();
    }

    public void cancelEchoRequests() {
        httpClientLongConnectTimeout.dispatcher().cancelAll();
        httpClientLongConnectNoReadTimeout.dispatcher().cancelAll();
        httpClientShortConnectTimeout.dispatcher().cancelAll();
    }

    void setServerCert(X509Certificate serverCert) {""")
    s = once(s, "    public String getServerInfo(boolean likelyOnline)", """    public String getEchoServerInfo() throws IOException, XmlPullParserException {
        requireEchoPinnedCertificate();
        return openHttpConnectionToString(httpClientShortConnectTimeout, getHttpsUrl(false), "serverinfo");
    }

    public boolean isEchoGameRunning(String serverInfo) throws IOException, XmlPullParserException {
        return getXmlString(serverInfo, "state", true).endsWith("_SERVER_BUSY");
    }

    public String getServerInfo(boolean likelyOnline)""")
    http.write_text(s)
    patch_host_credentials(java)
    shutil.copyfile(DIR / "EchoHostBridge.java", java / "com/nightshift/gaming/EchoHostBridge.java")


def patch_host_credentials(java: Path) -> None:
    """Keep legacy pairings on their existing identity and isolate new pairings."""
    crypto = java / "com/limelight/binding/crypto/AndroidCryptoProvider.java"
    s = crypto.read_text()
    s = once(s, '''    public AndroidCryptoProvider(Context c) {
        String dataPath = c.getFilesDir().getAbsolutePath();

        certFile = new File(dataPath + File.separator + "client.crt");
        keyFile = new File(dataPath + File.separator + "client.key");
    }''', '''    public AndroidCryptoProvider(Context c) { this(c, "client"); }

    public AndroidCryptoProvider(Context c, String identity) {
        certFile = new File(c.getFilesDir(), identity + ".crt");
        keyFile = new File(c.getFilesDir(), identity + ".key");
    }''')
    crypto.write_text(s)
    binding = java / "com/limelight/binding/PlatformBinding.java"
    s = binding.read_text()
    s = once(s, "    public static LimelightCryptoProvider getCryptoProvider(Context c) {", '''    private static android.content.SharedPreferences echoIdentities(Context c) {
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

    public static LimelightCryptoProvider getCryptoProvider(Context c) {''')
    binding.write_text(s)
    call_sites = {
        "computers/ComputerManagerService.java": [
            ("PlatformBinding.getCryptoProvider(ComputerManagerService.this));",
             ["details.uuid", "computer.uuid"], "ComputerManagerService.this"),
        ],
        "Game.java": [
            ("PlatformBinding.getCryptoProvider(this));", ["getIntent().getStringExtra(EXTRA_PC_UUID)"], "this"),
            ("PlatformBinding.getCryptoProvider(this), serverCert);", ["getIntent().getStringExtra(EXTRA_PC_UUID)"], "this"),
        ],
        "utils/ServerHelper.java": [
            ("PlatformBinding.getCryptoProvider(parent)", ["computer.uuid"], "parent"),
        ],
        "grid/assets/NetworkAssetLoader.java": [
            ("PlatformBinding.getCryptoProvider(context));", ["tuple.computer.uuid"], "context"),
        ],
    }
    for path, entries in call_sites.items():
        source = java / "com/limelight" / path
        s = source.read_text()
        for anchor, uuids, context in entries:
            parts = s.split(anchor)
            if len(parts) != len(uuids) + 1:
                raise ValueError(f"Unexpected pinned credential call site in {path}")
            s = parts[0] + "".join(
                anchor.replace(f"getCryptoProvider({context})", f"getCryptoProvider({context}, {uuid})") + tail
                for uuid, tail in zip(uuids, parts[1:])
            )
        source.write_text(s)

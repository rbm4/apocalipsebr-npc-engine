import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.ServerSocket;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.security.KeyStore;
import java.security.SecureRandom;
import java.util.ArrayList;
import java.util.Base64;
import java.util.List;
import java.util.concurrent.TimeUnit;
import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLSocket;

/** Windows development launcher for the loopback-only companion ingress. */
class LocalNpc {
    private static final Path STATE = Path.of(System.getenv("LOCALAPPDATA"), "ApocBR", "NpcCompanion");
    private static final Path JAVA_BIN = Path.of(System.getProperty("java.home"), "bin");
    private static final String JAVA = JAVA_BIN.resolve("java.exe").toString();
    private static final String LOOPBACK = "127.0.0.1";
    private static final int INGRESS_PORT = 16271;
    private static final int BACKEND_PORT = 16272;
    private static final String STORE_PASSWORD = "local-npc-trust";
    private static final String ACCOUNT = "John";

    public static void main(String[] args) throws Exception {
        if (args.length == 1 && "check".equals(args[0])) {
            checkListener(INGRESS_PORT, "TLS ingress");
            checkListener(BACKEND_PORT, "server companion backend");
            System.out.println("NPC_LOCAL_COMPANION_READY");
            return;
        }
        if (args.length < 2) throw new IllegalArgumentException("Select steam-server, gameplay-server, npc, or check");
        Files.createDirectories(STATE);
        switch (args[0]) {
            case "steam-server" -> runServer(List.of(args).subList(1, args.length), false);
            case "gameplay-server" -> runServer(gameplayServerArgs(args[1]), true);
            case "npc" -> runNpc(args[1], args[2]);
            default -> throw new IllegalArgumentException("Unknown local NPC launcher mode");
        }
    }

    private static void runServer(List<String> arguments, boolean isolated) throws Exception {
        SSLContext tls = localIdentity();
        try (var ingress = new ServerSocket()) {
            ingress.bind(new InetSocketAddress(LOOPBACK, INGRESS_PORT));
            String key = secret("companion-key", "local-engine.");
            Files.writeString(STATE.resolve("companion.env"), "NPC_COMPANION_API_KEY=" + key + "\n");
            Files.writeString(STATE.resolve("gameplay.env"), "NPC_USERNAME=" + ACCOUNT + "\nNPC_PASSWORD="
                    + secret("gameplay-password", "") + "\n");

            if (isolated) advertiseGameplayClient();
            var command = new ArrayList<>(List.of(JAVA, "-Dapocbr.npcCompanion.enabled=true",
                    "-Dapocbr.npcCompanion.port=" + BACKEND_PORT));
            command.addAll(arguments);
            var server = new ProcessBuilder(command).inheritIO();
            if (isolated) {
                server.environment().keySet().removeIf(name -> name.startsWith("APOCBR_")
                        || List.of("_JAVA_OPTIONS", "JAVA_TOOL_OPTIONS", "JDK_JAVA_OPTIONS").contains(name));
            }
            server.environment().put("APOCBR_NPC_COMPANION_API_KEYS", key);
            System.out.println("NPC_LOCAL_INGRESS 127.0.0.1:" + INGRESS_PORT);
            Thread.ofPlatform().daemon().name("npc-local-ingress").start(() -> accept(ingress, tls));
            int status = run(server);
            if (status != 0) throw new IOException("Dedicated server exited with status " + status);
        }
    }

    private static SSLContext localIdentity() throws Exception {
        Path identity = STATE.resolve("localhost.p12");
        if (Files.notExists(identity)) {
            var keytool = new ProcessBuilder(JAVA_BIN.resolve("keytool.exe").toString(), "-genkeypair",
                    "-alias", "local-npc", "-dname", "CN=localhost", "-keyalg", "RSA", "-keysize", "2048",
                    "-ext", "SAN=ip:127.0.0.1", "-ext", "EKU=serverAuth", "-validity", "3650",
                    "-storetype", "PKCS12", "-keystore", identity.toString(),
                    "-storepass:env", "NPC_LOCAL_STORE_PASSWORD", "-keypass:env", "NPC_LOCAL_STORE_PASSWORD");
            keytool.environment().put("NPC_LOCAL_STORE_PASSWORD", STORE_PASSWORD);
            if (run(keytool.inheritIO()) != 0) throw new IOException("Could not create the local TLS identity");
        }
        char[] password = STORE_PASSWORD.toCharArray();
        var keys = KeyStore.getInstance("PKCS12");
        try (var input = Files.newInputStream(identity)) {
            keys.load(input, password);
        }
        var trust = KeyStore.getInstance("PKCS12");
        trust.load(null, password);
        trust.setCertificateEntry("local-npc", keys.getCertificate("local-npc"));
        try (var output = Files.newOutputStream(STATE.resolve("trust.p12"))) {
            trust.store(output, password);
        }

        var manager = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm());
        manager.init(keys, password);
        var tls = SSLContext.getInstance("TLSv1.3");
        tls.init(manager.getKeyManagers(), null, null);
        return tls;
    }

    private static void checkListener(int port, String service) throws IOException {
        try (var socket = new Socket()) {
            socket.connect(new InetSocketAddress(LOOPBACK, port), 2_000);
        } catch (IOException unavailable) {
            throw new IOException("Local NPC " + service + " is unavailable on port " + port
                    + ". Start the original JAR servertest JDWP task through LocalNpc and wait for NPC_COMPANION_LISTENING.", unavailable);
        }
    }

    private static void accept(ServerSocket ingress, SSLContext tls) {
        while (!ingress.isClosed()) {
            try {
                var client = ingress.accept();
                Thread.ofPlatform().daemon().name("npc-local-peer").start(() -> relay(client, tls));
            } catch (IOException failure) {
                if (!ingress.isClosed()) System.err.println("Local NPC TLS listener stopped: " + failure.getMessage());
                return;
            }
        }
    }

    private static void relay(Socket raw, SSLContext tls) {
        try (raw; var backend = new Socket();
             var client = (SSLSocket) tls.getSocketFactory().createSocket(raw, LOOPBACK, raw.getPort(), false)) {
            client.setUseClientMode(false);
            client.setEnabledProtocols(new String[]{"TLSv1.3"});
            client.setSoTimeout(20_000);
            client.startHandshake();
            backend.connect(new InetSocketAddress(LOOPBACK, BACKEND_PORT), 2_000);
            backend.setSoTimeout(20_000);
            Thread.ofPlatform().daemon().name("npc-local-forward").start(() -> {
                try {
                    client.getInputStream().transferTo(backend.getOutputStream());
                    backend.shutdownOutput();
                } catch (IOException disconnected) {
                    try {
                        backend.close();
                    } catch (IOException ignored) {
                        // The connection has already closed.
                    }
                }
            });
            backend.getInputStream().transferTo(client.getOutputStream());
        } catch (IOException disconnected) {
            // A client disconnect or a server that is still starting ends the relay.
        }
    }

    private static List<String> gameplayServerArgs(String agent) throws IOException {
        Path cache = STATE.resolve("gameplay-server");
        Path settings = Files.createDirectories(cache.resolve("Server"));
        writeOnce(settings.resolve("npc-local.ini"), """
                Public=false
                UPnP=false
                Open=true
                PauseEmpty=true
                Mods=
                WorkshopItems=
                Map=Muldraugh, KY
                SpawnPoint=11417,6877,0
                MaxPlayers=4
                DoLuaChecksum=true
                RCONPort=0
                DefaultPort=26261
                UDPPort=26262
                """);
        writeOnce(settings.resolve("npc-local_SandboxVars.lua"), """
                SandboxVars = { VERSION = 6, Zombies = 6, ZombieConfig = { PopulationMultiplier = 0,
                        PopulationStartMultiplier = 0, PopulationPeakMultiplier = 0 } }
                """);
        return List.of("-Xmx2g", "-XX:ActiveProcessorCount=4", "--enable-native-access=ALL-UNNAMED",
                "--add-exports=java.base/jdk.internal.misc=ALL-UNNAMED", "-Djava.awt.headless=true",
                "-Djava.library.path=" + nativePath(), "-Dzomboid.steam=0", "-Dpz.server.gui.textures=false",
                "-javaagent:" + Path.of(agent).toAbsolutePath(),
                "-Dapocbr.postgres.enabled=false", "-Dapocbr.lua.enabled=false", "-Dapocbr.npc.enabled=true",
                "-Dapocbr.npc.persistence.enabled=false", "-Dapocbr.npcCompanion.spawn=11417,6877,0",
                "-Dapocbr.bridge.enabled=false", "-Dapocbr.steamPeer.enabled=false",
                "-Dapocbr.telemetry.endpoint=http://127.0.0.1:1",
                "-cp", Path.of("projectzomboid.jar").toAbsolutePath().toString(), "zombie.network.GameServer",
                "-cachedir=" + cache, "-servername", "npc-local", "-nosteam", "-ip", LOOPBACK,
                "-adminusername", "local-admin", "-adminpassword", secret("gameplay-admin-password", ""));
    }

    private static void advertiseGameplayClient() {
        System.out.println("Local gameplay client: start ProjectZomboid64.exe -nosteam and join 127.0.0.1:26261 as a separate user.");
    }

    private static void runNpc(String botJar, String gameJar) throws Exception {
        var npc = new ProcessBuilder(JAVA, "--enable-native-access=ALL-UNNAMED",
                "--add-exports=java.base/jdk.internal.misc=ALL-UNNAMED", "-Djava.awt.headless=true", "-Dzomboid.steam=0",
                "-Djava.library.path=" + nativePath(), "-cp", botJar + java.io.File.pathSeparator + gameJar,
                "cloud.apocalipse.pz.npc.Main", "engine").inheritIO();
        npc.environment().keySet().removeIf(name -> name.startsWith("NPC_"));
        npc.environment().putAll(java.util.Map.of("NPC_TRANSPORT", "raknet", "NPC_HOST", LOOPBACK, "NPC_PORT", "26261",
                "NPC_CACHE_DIR", STATE.resolve("gameplay-npc").toString(), "NPC_USERNAME", ACCOUNT,
                "NPC_PASSWORD", Files.readString(STATE.resolve("gameplay-password")).strip()));
        int status = run(npc);
        if (status != 0) throw new IOException("Autonomous engine exited with status " + status);
    }

    private static String nativePath() {
        var home = Path.of("").toAbsolutePath();
        return String.join(java.io.File.pathSeparator, home.toString(), home.resolve("win64").toString());
    }

    private static String secret(String file, String prefix) throws IOException {
        Path path = STATE.resolve(file);
        if (Files.notExists(path)) {
            byte[] random = new byte[32];
            new SecureRandom().nextBytes(random);
            writeOnce(path, prefix + Base64.getUrlEncoder().withoutPadding().encodeToString(random) + "\n");
        }
        return Files.readString(path).strip();
    }

    private static void writeOnce(Path file, String body) throws IOException {
        try {
            Files.writeString(file, body, StandardOpenOption.CREATE_NEW);
        } catch (java.nio.file.FileAlreadyExistsException existing) {
            // Preserve the user's local configuration and credentials.
        }
    }

    private static int run(ProcessBuilder builder) throws Exception {
        Process child = builder.start();
        Thread shutdown = new Thread(() -> {
            if (child.isAlive()) {
                child.destroy();
                try {
                    if (!child.waitFor(5, TimeUnit.SECONDS)) child.destroyForcibly();
                } catch (InterruptedException interrupted) {
                    Thread.currentThread().interrupt();
                    child.destroyForcibly();
                }
            }
        });
        Runtime.getRuntime().addShutdownHook(shutdown);
        try {
            return child.waitFor();
        } finally {
            Runtime.getRuntime().removeShutdownHook(shutdown);
        }
    }
}

package cloud.apocalipse.pz.npc.integration;

import cloud.apocalipse.pz.companion.Wire;
import cloud.apocalipse.pz.companion.Wire.ApiKey;
import cloud.apocalipse.pz.npc.compatibility.GameBuild;
import cloud.apocalipse.pz.npc.integration.VanillaServerIT.Child;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.EOFException;
import java.io.IOException;
import java.net.DatagramSocket;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyStore;
import java.security.SecureRandom;
import java.time.Duration;
import java.util.ArrayList;
import java.util.Base64;
import java.util.List;
import java.util.Map;
import java.util.Properties;
import java.util.UUID;
import java.util.jar.JarFile;
import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLSocket;
import javax.net.ssl.TrustManagerFactory;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class CompanionServerIT {
    private static final String SEP = java.io.File.pathSeparator;
    private static final String LOOPBACK = "127.0.0.1";
    private static final Duration SESSION = Duration.ofSeconds(25);
    private static final String AUTHORIZED = "NPC_EVENT COMPANION_AUTHORIZED ";
    private final String password = UUID.randomUUID().toString();
    private final ApiKey firstKey = newKey("fixture-one");
    private final ApiKey secondKey = newKey("fixture-two");
    private final ApiKey rotatedKey = newKey("fixture-one");
    private final ApiKey unknownKey = newKey("unregistered");
    private Path run;
    private Path home;
    private Path gameJar;
    private Path botJar;
    private Path agentJar;
    private String nativePath;
    private Wire.Build build;
    private boolean steam;
    private int bridgePort;
    private int backendPort;
    private int gamePort;

    @Test
    void packagedHostNegotiatesAndReleasesOnTheOriginalPatchedServer() throws Exception {
        prepare();
        try (var server = server("server", firstKey, secondKey);
             var ingress = awaitIngress(server)) {
            if (!steam) {
                server.command("adduser fixtureobserver " + password);
                server.await("User fixtureobserver created", SESSION);
            }

            try (var host = bot("host", firstKey, "connect", 16);
                 var other = bot("other", secondKey, "connect", 18)) {
                String admission = host.awaitEventLine(AUTHORIZED, SESSION);
                String secondAdmission = other.awaitEventLine(AUTHORIZED, SESSION);
                assertTrue(admission.contains("content=UNAVAILABLE actorAllowance=1 botKey=fixture-one steam=" + steam));
                assertTrue(secondAdmission.contains("content=UNAVAILABLE actorAllowance=1 botKey=fixture-two steam=" + steam));
                assertNotEquals(admission.split(" ")[2], secondAdmission.split(" ")[2]);
                assertNotEquals(admission.split(" ")[3], secondAdmission.split(" ")[3]);
                try (var duplicate = bot("duplicate", firstKey, "connect", 0)) {
                    duplicate.await("NPC_EVENT COMPANION_REJECTED BUSY", SESSION);
                    assertEquals(1, duplicate.exit(SESSION));
                }
                if (!steam) {
                    try (var observer = ordinaryBot()) {
                        observer.await("NPC_EVENT ACCOUNT_ADMITTED", SESSION);
                        assertEquals(0, observer.exit(SESSION));
                        assertTrue(host.alive());
                    }
                }
                host.await("NPC_EVENT COMPANION_HEARTBEAT", SESSION);
                other.await("NPC_EVENT COMPANION_HEARTBEAT", SESSION);
                assertEquals(0, host.exit(SESSION));
                assertTrue(host.has("NPC_EVENT COMPANION_CLOSED"));
                server.await("reason=CLIENT_CLOSE", SESSION);
                assertEquals(0, other.exit(SESSION));
                assertTrue(other.has("NPC_EVENT COMPANION_CLOSED"));
            }

            try (var denied = bot("denied", rotatedKey, "connect", 0)) {
                assertEquals(1, denied.exit(SESSION));
                assertFalse(denied.has(AUTHORIZED));
                denied.await("NPC_EVENT COMPANION_REJECTED AUTHENTICATION", SESSION);
                server.await("NPC_COMPANION_REFUSED AUTHENTICATION", SESSION);
            }
            try (var wrongName = bot("wrong-server-name", firstKey, "connect", 0, "localhost")) {
                assertEquals(1, wrongName.exit(SESSION));
                assertFalse(wrongName.has(AUTHORIZED));
                assertTrue(wrongName.has("SSLHandshakeException"));
            }

            assertRejected(new Wire.Hello(2, 2, build, unknownKey), Wire.Rejection.AUTHENTICATION);
            assertRejected(new Wire.Hello(1, 1, build, firstKey), Wire.Rejection.PROTOCOL);
            assertRejected(hello(new Wire.Build(build.version(), "0".repeat(64)), firstKey), Wire.Rejection.BUILD);
            assertRejected(hello(new Wire.Build("42.0.0", build.sha256()), firstKey), Wire.Rejection.BUILD);

            long stale;
            try (var peer = socket()) {
                stale = negotiate(peer);
                var input = new DataInputStream(peer.getInputStream());
                assertEquals(-1, input.read(), "The idle session must be closed");
                server.await("reason=IDLE_TIMEOUT", SESSION);
            }
            try (var peer = socket()) {
                long current = negotiate(peer);
                assertTrue(current > stale);
                Wire.send(new DataOutputStream(peer.getOutputStream()), Wire.Kind.PING, stale, 2);
                assertEquals(-1, peer.getInputStream().read());
            }

            assertMalformed();
            try (var host = bot("dropped", firstKey, "", 0)) {
                host.await(AUTHORIZED, SESSION);
            }
            server.awaitCount("NPC_COMPANION_RELEASED ", 5, SESSION);
            try (var host = bot("server-shutdown", firstKey, "", 0);
                 var other = bot("other-shutdown", secondKey, "", 0)) {
                host.await(AUTHORIZED, SESSION);
                other.await(AUTHORIZED, SESSION);
                server.command("quit");
                server.awaitCount("reason=SERVER_SHUTDOWN", 2, SESSION);
                server.await("NPC_COMPANION_STOPPED", SESSION);
                assertEquals(1, host.exit(SESSION));
                assertEquals(1, other.exit(SESSION));
                assertEquals(0, server.exit(Duration.ofSeconds(90)));
            }
            try (var probe = new Socket()) {
                assertThrows(IOException.class, () -> probe.connect(new InetSocketAddress(LOOPBACK, backendPort), 1_000));
            }
        }
        if (!steam) verifyKeyRotation();
    }

    private CompanionTestIngress awaitIngress(Child server) throws Exception {
        server.await("*** Steam is " + (steam ? "enabled" : "not enabled"),
                Duration.ofSeconds(Long.getLong("pz.it.startupSeconds", 240)));
        String listening = server.awaitEventLine("NPC_COMPANION_LISTENING port=", Duration.ofSeconds(20));
        backendPort = Integer.parseInt(listening.split("[= ]")[2]);
        assertTrue(listening.contains("steam=" + steam));
        assertTrue(listening.contains("game=" + build.version() + " sha256=" + build.sha256()));
        var store = loadStore("server");
        var keys = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm());
        keys.init(store, password.toCharArray());
        var tls = SSLContext.getInstance("TLSv1.3");
        tls.init(keys.getKeyManagers(), null, null);
        var ingress = new CompanionTestIngress(tls, backendPort);
        bridgePort = ingress.port();
        return ingress;
    }

    private void verifyKeyRotation() throws Exception {
        try (var server = server("rotated-server", rotatedKey, secondKey);
             var ingress = awaitIngress(server)) {
            try (var original = bot("old-key", firstKey, "connect", 0);
                 var replacement = bot("new-key", rotatedKey, "connect", 0);
                 var unchanged = bot("other-key", secondKey, "connect", 0)) {
                assertEquals(1, original.exit(SESSION));
                assertFalse(original.has(AUTHORIZED));
                assertEquals(0, replacement.exit(SESSION));
                assertTrue(replacement.has("NPC_EVENT COMPANION_CLOSED"));
                assertEquals(0, unchanged.exit(SESSION));
            }
            server.command("quit");
            server.await("NPC_COMPANION_STOPPED", SESSION);
            assertEquals(0, server.exit(Duration.ofSeconds(90)));
        }
    }

    private void prepare() throws Exception {
        home = propertyPath("pz.it.home");
        gameJar = propertyPath("pz.it.jar");
        botJar = propertyPath("pz.it.artifact");
        agentJar = propertyPath("pz.it.agent.jar");
        assertTrue(Files.isDirectory(home.resolve("media")), "Set pz.it.home to the full original game installation");
        assertTrue(Files.isRegularFile(agentJar), "Set pz.it.agent.jar to the packaged patches agent");
        var mode = System.getProperty("pz.it.mode");
        assertTrue(List.of("steam", "non-steam").contains(mode), "pz.it.mode must be steam or non-steam");
        steam = mode.equals("steam");

        var properties = new Properties();
        try (var jar = new JarFile(botJar.toFile());
             var input = jar.getInputStream(jar.getJarEntry("pz-build.properties"))) {
            properties.load(input);
        }
        build = new Wire.Build(properties.getProperty("game.version"), GameBuild.sha256(gameJar));
        assertEquals(build.sha256(), properties.getProperty("game.sha256"), "Bot and fixture archive differ");
        try (var jar = new JarFile(agentJar.toFile())) {
            assertNotNull(jar.getManifest().getMainAttributes().getValue("Premain-Class"), "Agent manifest missing");
            var entry = jar.getJarEntry("apocbr-companion-game.sha256");
            assertNotNull(entry, "Package the companion-capable agent first");
            try (var input = jar.getInputStream(entry)) {
                assertEquals(build.sha256(), new String(input.readAllBytes(), StandardCharsets.US_ASCII).strip(),
                        "Agent and fixture archive differ");
            }
        }

        run = Files.createTempDirectory(Files.createDirectories(propertyPath("pz.it.output")), mode + "-");
        Files.writeString(run.resolve("runtime.txt"), """
                os=%s %s
                java=%s
                game.version=%s
                game.sha256=%s
                steam.build=%s
                bot.sha256=%s
                agent.sha256=%s
                mode=%s
                """.formatted(System.getProperty("os.name"), System.getProperty("os.arch"), Runtime.version(),
                build.version(), build.sha256(), properties.getProperty("steam.build"), GameBuild.sha256(botJar),
                GameBuild.sha256(agentJar), mode));
        nativePath = String.join(SEP, home.toString(), home.resolve("linux64").toString(),
                home.resolve("win64").toString(), home.resolve("java").toString());
        issue("server", "-ext", "SAN=ip:127.0.0.1", "-ext", "EKU=serverAuth");
        trust("client-trust", "server");
    }

    private Child server(String name, ApiKey primary, ApiKey secondary) throws Exception {
        var cache = Files.createDirectory(run.resolve(name + "-cache"));
        var settings = Files.createDirectory(cache.resolve("Server"));
        int port;
        int udp;
        try (var first = new DatagramSocket(0, InetAddress.getByName(LOOPBACK));
             var second = new DatagramSocket(0, InetAddress.getByName(LOOPBACK))) {
            port = first.getLocalPort();
            udp = second.getLocalPort();
        }
        gamePort = port;
        Files.writeString(settings.resolve("npc-bridge-fixture.ini"), """
                Public=false
                UPnP=false
                Open=false
                Mods=
                WorkshopItems=
                SteamVAC=false
                Map=Muldraugh, KY
                MaxPlayers=4
                RCONPort=0
                DefaultPort=%d
                UDPPort=%d
                """.formatted(port, udp));
        var command = javaCommand("2g");
        command.addAll(List.of("-Dzomboid.steam=" + (steam ? 1 : 0),
                "-javaagent:" + agentJar, "-Dpz.server.gui.textures=false",
                "-Dapocbr.postgres.enabled=false", "-Dapocbr.lua.enabled=false", "-Dapocbr.npc.enabled=false",
                "-Dapocbr.telemetry.endpoint=http://127.0.0.1:1", "-Dapocbr.bridge.enabled=false",
                "-Dapocbr.steamPeer.enabled=false",
                "-Dapocbr.npcCompanion.port=0", "-cp", gameJar.toString(), "zombie.network.GameServer",
                "-cachedir=" + cache, "-servername", "npc-bridge-fixture", "-ip", LOOPBACK, "-debuglog=Network",
                "-adminusername", "fixtureadmin", "-adminpassword", password));
        if (!steam) command.add("-nosteam");
        return child(name, command, Map.of("APOCBR_NPC_COMPANION_API_KEYS", credential(primary) + "," + credential(secondary)));
    }

    private Child ordinaryBot() throws Exception {
        var command = javaCommand("512m");
        command.addAll(List.of("-Dzomboid.steam=0", "-cp", botJar + SEP + gameJar, "cloud.apocalipse.pz.npc.Main", "connect"));
        return child("ordinary", command, Map.of("NPC_HOST", LOOPBACK, "NPC_PORT", Integer.toString(gamePort),
                "NPC_USERNAME", "fixtureobserver", "NPC_PASSWORD", password,
                "NPC_CACHE_DIR", run.resolve("ordinary-cache").toString(), "NPC_TIMEOUT_SECONDS", "12"));
    }

    private Child bot(String name, ApiKey key, String action, int hold) throws Exception {
        return bot(name, key, action, hold, LOOPBACK);
    }

    private Child bot(String name, ApiKey key, String action, int hold, String hostname) throws Exception {
        var command = javaCommand("256m");
        command.addAll(List.of("-Djavax.net.ssl.trustStore=" + store("client-trust"),
                "-Djavax.net.ssl.trustStorePassword=" + password, "-cp", botJar + SEP + gameJar, "cloud.apocalipse.pz.npc.Main"));
        if (!action.isEmpty()) command.add(action);
        return child(name, command, Map.of("NPC_TRANSPORT", "companion", "NPC_HOST", hostname,
                "NPC_PORT", Integer.toString(bridgePort), "NPC_HOLD_SECONDS", Integer.toString(hold),
                "NPC_COMPANION_API_KEY", credential(key)));
    }

    private ArrayList<String> javaCommand(String heap) {
        return new ArrayList<>(List.of(executable("java"), "-Xmx" + heap, "-XX:ActiveProcessorCount=4",
                "--enable-native-access=ALL-UNNAMED", "--add-exports=java.base/jdk.internal.misc=ALL-UNNAMED",
                "-Djava.awt.headless=true", "-Djava.library.path=" + nativePath));
    }

    private Child child(String name, List<String> command, Map<String, String> overrides) throws IOException {
        var builder = new ProcessBuilder(command).directory(home.toFile()).redirectErrorStream(true);
        builder.environment().keySet().removeIf(key -> key.startsWith("NPC_") || key.startsWith("APOCBR_")
                || key.equals("DISPLAY") || key.equals("WAYLAND_DISPLAY"));
        builder.environment().put("LD_LIBRARY_PATH", nativePath);
        builder.environment().putAll(overrides);
        return new Child(builder.start(), run.resolve(name + ".log"),
                List.of(password, firstKey.secret(), secondKey.secret(), rotatedKey.secret(), unknownKey.secret()));
    }

    private SSLSocket socket() throws Exception {
        var trust = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
        trust.init(loadStore("client-trust"));
        var tls = SSLContext.getInstance("TLSv1.3");
        tls.init(null, trust.getTrustManagers(), null);
        var socket = (SSLSocket) tls.getSocketFactory().createSocket();
        try {
            socket.setEnabledProtocols(new String[]{"TLSv1.3"});
            socket.connect(new InetSocketAddress(LOOPBACK, bridgePort), 5_000);
            socket.setSoTimeout(20_000);
            socket.startHandshake();
            return socket;
        } catch (Exception failure) {
            socket.close();
            throw failure;
        }
    }

    private void assertRejected(Wire.Hello hello, Wire.Rejection reason) throws Exception {
        try (var socket = socket()) {
            sendHello(socket, hello);
            var input = new DataInputStream(socket.getInputStream());
            var frame = Wire.readHeader(input);
            assertTrue(frame.matches(Wire.Kind.REJECT, 0, 1));
            var payload = Wire.payload(input, frame);
            assertEquals(reason, Wire.Rejection.read(payload));
            Wire.requireEnd(payload);
        }
    }

    private void assertMalformed() throws Exception {
        try (var socket = socket()) {
            var bytes = new ByteArrayOutputStream();
            Wire.send(new DataOutputStream(bytes), Wire.Kind.HELLO, 0, 1);
            byte[] header = bytes.toByteArray();
            java.nio.ByteBuffer.wrap(header).putInt(8, Wire.MAX_PAYLOAD + 1);
            socket.getOutputStream().write(header);
            assertThrows(EOFException.class, () -> Wire.readHeader(new DataInputStream(socket.getInputStream())));
        }
    }

    private long negotiate(SSLSocket socket) throws Exception {
        sendHello(socket, hello(build, firstKey));
        var input = new DataInputStream(socket.getInputStream());
        var frame = Wire.readHeader(input);
        assertTrue(frame.matches(Wire.Kind.WELCOME, frame.generation(), 1));
        assertEquals(build, Wire.Welcome.read(Wire.payload(input, frame)).build());
        return frame.generation();
    }

    private static void sendHello(SSLSocket socket, Wire.Hello hello) throws Exception {
        var bytes = new ByteArrayOutputStream();
        hello.write(new DataOutputStream(bytes));
        Wire.send(new DataOutputStream(socket.getOutputStream()), Wire.Kind.HELLO, 0, 1, bytes.toByteArray());
    }

    private Path store(String name) { return run.resolve(name + ".p12"); }

    private KeyStore loadStore(String name) throws Exception {
        var store = KeyStore.getInstance("PKCS12");
        try (var input = Files.newInputStream(store(name))) {
            store.load(input, password.toCharArray());
        }
        return store;
    }

    private void issue(String name, String... options) throws Exception {
        var arguments = new ArrayList<>(List.of("-genkeypair", "-alias", name, "-keyalg", "RSA",
                "-keysize", "2048", "-validity", "2", "-dname", "CN=" + name,
                "-keystore", store(name).toString()));
        arguments.addAll(List.of(options));
        keytool(arguments);
        keytool(List.of("-exportcert", "-alias", name, "-keystore", store(name).toString(),
                "-file", run.resolve(name + ".der").toString()));
    }

    private void trust(String store, String identity) throws Exception {
        keytool(List.of("-importcert", "-noprompt", "-alias", identity, "-keystore", store(store).toString(),
                "-file", run.resolve(identity + ".der").toString()));
    }

    private void keytool(List<String> arguments) throws Exception {
        var command = new ArrayList<>(List.of(executable("keytool"), "-storetype", "PKCS12", "-storepass:env",
                "NPC_FIXTURE_STORE_PASSWORD"));
        command.addAll(arguments);
        try (var tool = child("keytool", command, Map.of("NPC_FIXTURE_STORE_PASSWORD", password))) {
            assertEquals(0, tool.exit(Duration.ofSeconds(15)));
        }
    }

    private static Wire.Hello hello(Wire.Build build, ApiKey key) {
        return new Wire.Hello(Wire.VERSION, Wire.VERSION, build, key);
    }

    private static String credential(ApiKey key) { return key.id() + "." + key.secret(); }

    private static ApiKey newKey(String id) {
        byte[] secret = new byte[32];
        new SecureRandom().nextBytes(secret);
        return new ApiKey(id, Base64.getUrlEncoder().withoutPadding().encodeToString(secret));
    }

    private static Path propertyPath(String name) {
        return Path.of(System.getProperty(name)).toAbsolutePath().normalize();
    }

    private static String executable(String name) {
        if (System.getProperty("os.name").startsWith("Windows")) name += ".exe";
        return Path.of(System.getProperty("java.home"), "bin", name).toString();
    }
}

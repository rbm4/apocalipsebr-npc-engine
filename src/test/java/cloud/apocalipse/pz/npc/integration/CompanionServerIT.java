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
    private static final Duration SESSION = Duration.ofSeconds(90);
    private static final String AUTHORIZED = "NPC_EVENT COMPANION_AUTHORIZED ";
    private static final String ACTOR_ADMITTED = "NPC_EVENT COMPANION_ACTOR_ADMITTED ";
    private final String password = UUID.randomUUID().toString();
    private final ApiKey firstKey = newKey("fixture-one");
    private final ApiKey secondKey = newKey("fixture-two");
    private final ApiKey rotatedKey = newKey("fixture-one");
    private final ApiKey unknownKey = newKey("unregistered");
    private Path run;
    private Path serverMods;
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
    void packagedContentSynchronizesAndValidates() throws Exception {
        prepare();
        try (var server = server("server", firstKey, secondKey);
             var ingress = awaitIngress(server)) {
            verifyContent(server);
            verifyContentGate();
            server.command("quit");
            assertEquals(0, server.exit(Duration.ofSeconds(90)));
        }
    }

    @Test
    void packagedHostNegotiatesAndReleasesOnTheOriginalPatchedServer() throws Exception {
        prepare();
        try (var server = server("server", firstKey, secondKey);
             var ingress = awaitIngress(server)) {
            if (!steam) {
                server.command("adduser fixtureobserver " + password);
                server.await("User fixtureobserver created", SESSION);
                server.command("adduser fixtureanchor " + password);
                server.await("User fixtureanchor created", SESSION);
            }

            try (var host = bot("host", firstKey, "connect", 16);
                 var other = bot("other", secondKey, "connect", 18)) {
                String admission = host.awaitEventLine(AUTHORIZED, SESSION);
                String secondAdmission = other.awaitEventLine(AUTHORIZED, SESSION);
                assertTrue(admission.contains("content=REQUIRED actorAllowance=1 botKey=fixture-one steam=" + steam));
                assertTrue(secondAdmission.contains("content=REQUIRED actorAllowance=1 botKey=fixture-two steam=" + steam));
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
            // Exercise player-relative spawning in P and the explicit server-owned spawn in S.
            try (var anchor = steam ? null : ordinaryBot("spawn-observer", "join", 300, "fixtureanchor")) {
                if (anchor != null) anchor.await("NPC_EVENT CHARACTER_ADMITTED ", SESSION);
                verifyActors(server);
                String droppedSession;
                try (var host = bot("dropped", firstKey, "", 0)) {
                    droppedSession = host.awaitEventLine(AUTHORIZED, SESSION).split(" ")[2];
                    host.await(ACTOR_ADMITTED, SESSION);
                }
                server.await("NPC_COMPANION_RELEASED session=" + droppedSession, SESSION);
                server.await("NPC_COMPANION_ACTOR_RELEASED keyId=fixture-one session=" + droppedSession, SESSION);
                try (var host = bot("server-shutdown", firstKey, "", 0);
                     var other = bot("other-shutdown", secondKey, "", 0)) {
                    host.await(ACTOR_ADMITTED, SESSION);
                    other.await(ACTOR_ADMITTED, SESSION);
                    server.command("quit");
                    server.awaitCount("reason=SERVER_SHUTDOWN", 2, SESSION);
                    server.await("NPC_COMPANION_STOPPED", SESSION);
                    assertEquals(1, host.exit(SESSION));
                    assertEquals(1, other.exit(SESSION));
                    assertEquals(0, server.exit(Duration.ofSeconds(90)));
                }
            }
            try (var probe = new Socket()) {
                assertThrows(IOException.class, () -> probe.connect(new InetSocketAddress(LOOPBACK, backendPort), 1_000));
            }
        }
        if (!steam) verifyKeyRotation();
    }

    private void verifyContent(Child server) throws Exception {
        try (var cold = bot("content-cold", firstKey, "validate-content", 0)) {
            cold.await("NPC_EVENT CONTENT_DOWNLOADED ", SESSION);
            cold.await("NPC_EVENT CONTENT_RESOLVED 2", SESSION);
            cold.await("NPC_FIXTURE_SHARED_ITEM_LOADED", SESSION);
            cold.await("NPC_EVENT MODS_LOADED 2", SESSION);
            cold.await("NPC_EVENT CONTENT_VALIDATED ", SESSION);
            assertEquals(0, cold.exit(SESSION));
            assertFalse(cold.has(ACTOR_ADMITTED));
        }
        try (var warm = bot("content-warm", firstKey, "validate-content", 0)) {
            warm.await("NPC_EVENT CONTENT_CACHE_HIT ", SESSION);
            warm.await("NPC_EVENT CONTENT_VALIDATED ", SESSION);
            assertEquals(0, warm.exit(SESSION));
            assertFalse(warm.has("NPC_EVENT CONTENT_DOWNLOADED "));
        }
        server.awaitCount("NPC_COMPANION_CONTENT_VALIDATED ", 2, SESSION);
    }

    private void verifyContentGate() throws Exception {
        try (var peer = socket()) {
            long generation = negotiate(peer);
            Wire.send(new DataOutputStream(peer.getOutputStream()), Wire.Kind.ACTOR_ACQUIRE, generation, 2);
            assertEquals(-1, peer.getInputStream().read());
        }
        try (var peer = socket()) {
            long generation = negotiate(peer);
            var input = new DataInputStream(peer.getInputStream());
            var output = new DataOutputStream(peer.getOutputStream());
            Wire.send(output, Wire.Kind.CONTENT_MANIFEST, generation, 2);
            var frame = Wire.readHeader(input);
            assertTrue(frame.matches(Wire.Kind.CONTENT_OFFER, generation, 2));
            var payload = Wire.payload(input, frame);
            assertEquals(1, payload.readUnsignedByte());
            var offer = Wire.ContentOffer.read(payload);
            var bytes = new ByteArrayOutputStream();
            var proof = new DataOutputStream(bytes);
            proof.writeUTF(offer.digest());
            new Wire.Checksums("bad-lua", "bad-scripts", "bad-animations").write(proof);
            Wire.send(output, Wire.Kind.CONTENT_READY, generation, 3, bytes.toByteArray());
            frame = Wire.readHeader(input);
            assertTrue(frame.matches(Wire.Kind.CONTENT_RESULT, generation, 3));
            var result = Wire.payload(input, frame);
            assertEquals(0, result.readUnsignedByte());
            Wire.requireEnd(result);
            assertEquals(-1, input.read());
        }
    }

    private void verifyActors(Child server) throws Exception {
        try (var first = bot("first-actor", firstKey, "engine", 45);
             var second = bot("second-actor", secondKey, "engine", 50)) {
            first.await("NPC_EVENT CONTENT_VALIDATED ", SESSION);
            second.await("NPC_EVENT CONTENT_VALIDATED ", SESSION);
            int firstId = Integer.parseInt(first.awaitEventLine(ACTOR_ADMITTED, SESSION).split(" ")[2]);
            int secondId = Integer.parseInt(second.awaitEventLine(ACTOR_ADMITTED, SESSION).split(" ")[2]);
            assertNotEquals(firstId, secondId);
            assertTrue(firstId >= 768 && firstId <= 1023);
            assertTrue(secondId >= 768 && secondId <= 1023);
            if (!steam) {
                // Join after the bodies already exist. The normal client must receive a late announcement.
                try (var observer = ordinaryBot("actor-observer", "join", 65)) {
                    observer.await("NPC_EVENT CHARACTER_ADMITTED ", SESSION);
                    observer.await("NPC_EVENT CHARACTER_OBSERVED " + firstId + "\n", SESSION);
                    observer.await("NPC_EVENT CHARACTER_OBSERVED " + secondId + "\n", SESSION);
                    observer.await("NPC_EVENT CHARACTER_DEPARTED " + firstId + "\n", SESSION);
                    observer.await("NPC_EVENT CHARACTER_DEPARTED " + secondId + "\n", SESSION);
                }
            }
            assertEquals(0, first.exit(SESSION));
            assertEquals(0, second.exit(SESSION));
            server.awaitCount("NPC_COMPANION_ACTOR_RELEASED ", 2, SESSION);
        }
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
        serverMods = cache.resolve("mods");
        VanillaServerIT.stageMod(serverMods, "0.25");
        var dependent = Files.createDirectories(serverMods.resolve("dependent/common"));
        Files.createDirectories(dependent.resolve("media/AnimSets"));
        Files.createDirectories(dependent.resolve("media/actiongroups"));
        byte[] multiBlock = new byte[Wire.MAX_PAYLOAD + 4096];
        new java.util.Random(42).nextBytes(multiBlock);
        Files.write(dependent.resolve("fixture-content.bin"), multiBlock);
        Files.writeString(dependent.resolve("mod.info"), "name=NPC dependent fixture\nid=npc-dependent-mod\nrequire=" + VanillaServerIT.REQUIRED_MOD + "\n");
        int port;
        int udp;
        try (var first = new DatagramSocket(0, InetAddress.getByName(LOOPBACK));
             var second = new DatagramSocket(0, InetAddress.getByName(LOOPBACK))) {
            port = first.getLocalPort();
            udp = second.getLocalPort();
        }
        gamePort = port;
        // The ordinary observer uses join without movement updates. Keep player anti-cheat logging
        // active while allowing the observer to remain connected through repeated content loads.
        Files.writeString(settings.resolve("npc-bridge-fixture.ini"), """
                Public=false
                UPnP=false
                Open=false
                Mods=npc-dependent-mod
                WorkshopItems=
                SteamVAC=false
                AntiCheatPlayer=3
                Map=Muldraugh, KY
                SpawnPoint=11417,6877,0
                MaxPlayers=4
                RCONPort=0
                DefaultPort=%d
                UDPPort=%d
                """.formatted(port, udp));
        var command = javaCommand("2g");
        if (steam) command.add("-Dapocbr.npcCompanion.spawn=11417,6877,0");
        command.addAll(List.of("-Dzomboid.steam=" + (steam ? 1 : 0),
                "-javaagent:" + agentJar, "-Dpz.server.gui.textures=false",
                "-Dapocbr.postgres.enabled=false", "-Dapocbr.lua.enabled=false", "-Dapocbr.npc.enabled=true",
                "-Dapocbr.npc.persistence.enabled=false",
                "-Dapocbr.telemetry.endpoint=http://127.0.0.1:1", "-Dapocbr.bridge.enabled=false",
                "-Dapocbr.steamPeer.enabled=false",
                "-Dapocbr.npcCompanion.port=0", "-cp", gameJar.toString(), "zombie.network.GameServer",
                "-cachedir=" + cache, "-servername", "npc-bridge-fixture", "-ip", LOOPBACK, "-debuglog=Network",
                "-adminusername", "fixtureadmin", "-adminpassword", password));
        if (!steam) command.add("-nosteam");
        return child(name, command, Map.of("APOCBR_NPC_COMPANION_API_KEYS", credential(primary) + "," + credential(secondary)));
    }

    private Child ordinaryBot() throws Exception {
        return ordinaryBot("ordinary", "connect", 0);
    }

    private Child ordinaryBot(String name, String action, int hold) throws Exception {
        return ordinaryBot(name, action, hold, "fixtureobserver");
    }

    private Child ordinaryBot(String name, String action, int hold, String username) throws Exception {
        var command = javaCommand("512m");
        command.addAll(List.of("-Dzomboid.steam=0", "-cp", botJar + SEP + gameJar, "cloud.apocalipse.pz.npc.Main", action));
        return child(name, command, Map.of("NPC_HOST", LOOPBACK, "NPC_PORT", Integer.toString(gamePort),
                "NPC_USERNAME", username, "NPC_PASSWORD", password,
                "NPC_CACHE_DIR", run.resolve(name + "-cache").toString(),
                "NPC_TIMEOUT_SECONDS", "15", "NPC_HOLD_SECONDS", Integer.toString(hold), "NPC_MOD_ROOTS", serverMods.toString()));
    }

    private Child bot(String name, ApiKey key, String action, int hold) throws Exception {
        return bot(name, key, action, hold, LOOPBACK);
    }

    private Child bot(String name, ApiKey key, String action, int hold, String hostname) throws Exception {
        var command = javaCommand("1g");
        command.addAll(List.of("-Djavax.net.ssl.trustStore=" + store("client-trust"),
                "-Djavax.net.ssl.trustStorePassword=" + password, "-cp", botJar + SEP + gameJar, "cloud.apocalipse.pz.npc.Main"));
        if (!action.isEmpty()) command.add(action);
        return child(name, command, Map.of("NPC_TRANSPORT", "companion", "NPC_HOST", hostname,
                "NPC_PORT", Integer.toString(bridgePort), "NPC_HOLD_SECONDS", Integer.toString(hold),
                "NPC_COMPANION_API_KEY", credential(key), "NPC_CACHE_DIR", run.resolve("companion-content-cache").toString()));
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

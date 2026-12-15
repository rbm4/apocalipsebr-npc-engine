package cloud.apocalipse.pz.npc.integration;

import static org.junit.jupiter.api.Assertions.*;

import cloud.apocalipse.pz.npc.compatibility.GameBuild;
import java.io.BufferedReader;
import java.io.BufferedWriter;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.OutputStreamWriter;
import java.net.DatagramSocket;
import java.net.InetAddress;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.regex.Pattern;
import java.util.stream.Collectors;
import java.util.stream.Stream;
import org.junit.jupiter.api.Test;

class VanillaServerIT {
    private static final Duration BOOT = Duration.ofMinutes(4);
    private static final Duration SESSION = Duration.ofSeconds(40);
    private static final String ACCOUNT = "npcfixture";
    private static final String REQUIRED_MOD = "npc-fixture-mod";
    private final String password = UUID.randomUUID().toString();
    private final String wrongPassword = UUID.randomUUID().toString();
    private final String adminPassword = UUID.randomUUID().toString();

    @Test
    void ordinaryAccountExchangesLoginPacketsAndDisconnects() throws Exception {
        try (var fixture = startFixture(false)) {
            String guid;
            try (var bot = fixture.bot("admitted", fixture.port, password, 0)) {
                bot.await("NPC_EVENT TRANSPORT_CONNECTED", SESSION);
                bot.await("NPC_EVENT LOGIN_SENT", SESSION);
                bot.await("NPC_EVENT ACCOUNT_ADMITTED", SESSION);
                guid = fixture.awaitConnection("receive-packet", "client-connect", "");
                fixture.awaitConnection("receive-packet", "login", guid);
                bot.await("NPC_EVENT QUEUE_GRANTED", SESSION);
                bot.await("NPC_EVENT DISCONNECTED", SESSION);
                assertEquals(0, bot.exit(SESSION));
            }
            fixture.awaitConnection("disconnect", "receive-disconnect", guid);
            try (var bot = fixture.bot("denied", fixture.port, wrongPassword, 0)) {
                bot.await("NPC_EVENT LOGIN_DENIED InvalidUsernamePassword", SESSION);
                assertNotEquals(0, bot.exit(SESSION));
                assertFalse(bot.has("NPC_EVENT ACCOUNT_ADMITTED"));
            }
            try (var unused = loopbackSocket();
                 var bot = fixture.bot("unreachable", unused.getLocalPort(), password, 0)) {
                bot.await("NPC_EVENT TRANSPORT_TIMEOUT", SESSION);
                assertNotEquals(0, bot.exit(SESSION));
                assertFalse(bot.has("NPC_EVENT LOGIN_SENT"));
            }
            try (var bot = fixture.bot("interrupted", fixture.port, password, 75)) {
                bot.await("NPC_EVENT ACCOUNT_ADMITTED", SESSION);
                fixture.server.command("quit");
                bot.await("NPC_EVENT CONNECTION_LOST", Duration.ofSeconds(70));
                assertNotEquals(0, bot.exit(SESSION));
            }
        }
    }

    @Test
    void forwardsServerModRequirementsToTheLocalCatalog() throws Exception {
        try (var fixture = startFixture(true)) {
            try (var bot = fixture.bot("missing-mod", fixture.port, password, 0)) {
                bot.await("NPC_EVENT ACCOUNT_ADMITTED", SESSION);
                bot.await("NPC_EVENT CONTENT_MISSING npc-fixture-mod", SESSION);
                assertNotEquals(0, bot.exit(SESSION));
            }
            String guid = fixture.awaitConnection("receive-packet", "client-connect", "");
            fixture.awaitConnection("disconnect", "receive-disconnect", guid);
            try (var bot = fixture.bot("local-mod", fixture.port, password, 0, fixture.run.resolve("server-cache/mods"))) {
                bot.await("NPC_EVENT CONTENT_RESOLVED 1", SESSION);
                bot.await("NPC_EVENT DEFINITIONS_PARSED 1", SESSION);
                bot.await("NPC_EVENT CHECKSUM_PENDING", SESSION);
                bot.await("NPC_EVENT QUEUE_GRANTED", SESSION);
                assertEquals(0, bot.exit(SESSION));
            }
        }
    }

    private Fixture startFixture(boolean modded) throws Exception {
        Path output = Files.createDirectories(propertyPath("pz.it.output"));
        Path run = Files.createTempDirectory(output, modded ? "mod-required-" : "vanilla-");
        Path home = propertyPath("pz.it.home");
        Path gameJar = propertyPath("pz.it.jar");
        Path artifact = propertyPath("pz.it.artifact");
        assertTrue(Files.isDirectory(home.resolve("media")), "Set -Dpz.it.home to the full game runtime");
        assertTrue(Files.isRegularFile(gameJar), "Original game JAR is missing");
        assertTrue(Files.isRegularFile(artifact), "Packaged bot is missing");
        Path cache = Files.createDirectories(run.resolve("server-cache"));
        if (modded) {
            Path mod = Files.createDirectories(cache.resolve("mods/fixture/42"));
            Files.writeString(mod.resolve("mod.info"), "name=NPC integration fixture\nid=" + REQUIRED_MOD + "\n");
            Path scripts = Files.createDirectories(mod.resolve("media/scripts"));
            Files.writeString(scripts.resolve("npc_fixture.txt"), """
                    module NpcFixture {
                        item Sample {
                            DisplayCategory = Material,
                            ItemType = base:normal,
                            Weight = 0.01,
                            Icon = Paperclip,
                        }
                    }
                    """);
        }
        Path settings = Files.createDirectories(cache.resolve("Server"));
        int port;
        int udpPort;
        try (var bind = loopbackSocket(); var udp = loopbackSocket()) {
            port = bind.getLocalPort();
            udpPort = udp.getLocalPort();
        }
        Files.writeString(settings.resolve("npc-fixture.ini"), """
                Public=false
                UPnP=false
                Open=false
                PauseEmpty=true
                Mods=%s
                WorkshopItems=
                Map=Muldraugh, KY
                MaxPlayers=4
                LoginQueueEnabled=true
                RCONPort=0
                DefaultPort=%d
                UDPPort=%d
                """.formatted(modded ? REQUIRED_MOD : "", port, udpPort));
        Files.writeString(settings.resolve("npc-fixture_SandboxVars.lua"),
                "SandboxVars = { VERSION = 6, Zombies = 6, ZombieConfig = { PopulationMultiplier = 0 } }\n");
        Files.writeString(run.resolve("runtime.txt"), "game.sha256=" + GameBuild.sha256(gameJar)
                + "\njava=" + Runtime.version() + "\nmode=non-steam\nport=" + port + "\nudp.port=" + udpPort + "\n");
        var fixture = new Fixture(home, run, gameJar, artifact, port);
        try {
            fixture.server.await("SteamUtils started without Steam", BOOT);
            fixture.server.await("*** SERVER STARTED ****", BOOT);
            fixture.server.command("adduser " + ACCOUNT + " " + password);
            fixture.server.await("User " + ACCOUNT + " created", SESSION);
            return fixture;
        } catch (Exception | AssertionError error) {
            fixture.close();
            throw error;
        }
    }

    private static DatagramSocket loopbackSocket() throws IOException {
        return new DatagramSocket(0, InetAddress.getByName("127.0.0.1"));
    }

    private static Path propertyPath(String name) {
        return Path.of(System.getProperty(name)).toAbsolutePath();
    }

    private final class Fixture implements AutoCloseable {
        private static final String SEP = java.io.File.pathSeparator;
        private static final Pattern GUID = Pattern.compile("guid=\"([0-9]+)\"");
        private final Path home;
        private final Path run;
        private final Path gameJar;
        private final Path artifact;
        private final int port;
        private final String nativePath;
        private final Child server;

        private Fixture(Path home, Path run, Path gameJar, Path artifact, int port) throws IOException {
            this.home = home;
            this.run = run;
            this.gameJar = gameJar;
            this.artifact = artifact;
            this.port = port;
            nativePath = String.join(SEP, home.toString(), home.resolve("linux64").toString(),
                    home.resolve("win64").toString(), home.resolve("java").toString());
            var command = javaCommand("2g");
            command.addAll(List.of("-Dpz.server.gui.textures=false", "-cp", gameJar.toString(),
                    "zombie.network.GameServer", "-cachedir=" + run.resolve("server-cache"),
                    "-servername", "npc-fixture", "-nosteam", "-ip", "127.0.0.1", "-debuglog=Network,DetailedInfo",
                    "-adminusername", "fixtureadmin", "-adminpassword", adminPassword));
            server = child(command, "server", Map.of());
        }

        private Child bot(String scenario, int destination, String accountPassword, int hold, Path... modRoots) throws IOException {
            var command = javaCommand("512m");
            command.addAll(List.of("-cp", artifact + SEP + gameJar, "cloud.apocalipse.pz.npc.Main", "connect"));
            return child(command, scenario, Map.of("NPC_HOST", "127.0.0.1", "NPC_PORT", "" + destination,
                    "NPC_USERNAME", ACCOUNT, "NPC_PASSWORD", accountPassword,
                    "NPC_CACHE_DIR", run.resolve(scenario + "-cache").toString(), "NPC_TIMEOUT_SECONDS", "12",
                    "NPC_HOLD_SECONDS", "" + hold,
                    "NPC_MOD_ROOTS", Stream.of(modRoots).map(Path::toString).collect(Collectors.joining(SEP))));
        }

        private String awaitConnection(String event, String message, String expectedGuid) throws Exception {
            Path logs = run.resolve("server-cache/Logs");
            String prefix = "event=\"" + event + "\" message=\"" + message + "\"";
            long deadline = System.nanoTime() + SESSION.toNanos();
            while (System.nanoTime() < deadline && server.alive()) {
                if (Files.isDirectory(logs)) {
                    try (var files = Files.list(logs)) {
                        for (Path file : files.filter(path -> path.getFileName().toString().endsWith("_connections.txt")).toList()) {
                            for (String line : Files.readAllLines(file)) {
                                var id = GUID.matcher(line);
                                boolean ordinaryUser = line.contains("role=\"user\" username=\"" + ACCOUNT + "\"");
                                if (line.contains(prefix) && id.find() && (expectedGuid.isEmpty() ? ordinaryUser
                                        : expectedGuid.equals(id.group(1))) && line.contains("connection-type=\"UDPRakNet\"")) {
                                    Files.writeString(run.resolve("connection-events.log"), line + "\n",
                                            java.nio.file.StandardOpenOption.CREATE, java.nio.file.StandardOpenOption.APPEND);
                                    return id.group(1);
                                }
                            }
                        }
                    }
                }
                Thread.sleep(100);
            }
            fail("Missing server connection record " + prefix + " in " + logs);
            return "";
        }

        private ArrayList<String> javaCommand(String heap) {
            return new ArrayList<>(List.of(Path.of(System.getProperty("java.home"), "bin", "java").toString(),
                    "-Xmx" + heap, "-XX:ActiveProcessorCount=4", "--enable-native-access=ALL-UNNAMED",
                    "--add-exports=java.base/jdk.internal.misc=ALL-UNNAMED", "-Djava.awt.headless=true",
                    "-Dzomboid.steam=0", "-Djava.library.path=" + nativePath));
        }

        private Child child(List<String> command, String name, Map<String, String> environment) throws IOException {
            var builder = new ProcessBuilder(command).directory(home.toFile()).redirectErrorStream(true);
            builder.environment().keySet().removeIf(key -> key.startsWith("NPC_") || key.equals("DISPLAY")
                    || key.equals("WAYLAND_DISPLAY"));
            builder.environment().put("LD_LIBRARY_PATH", nativePath);
            builder.environment().putAll(environment);
            return new Child(builder.start(), run.resolve(name + ".log"), List.of(password, wrongPassword, adminPassword));
        }

        @Override public void close() throws Exception {
            try (server) {
                if (server.alive()) {
                    server.command("quit");
                    server.process.waitFor(Duration.ofSeconds(25));
                }
            }
        }
    }

    private static final class Child implements AutoCloseable {
        private final Process process;
        private final Path log;
        private final BufferedWriter input;
        private final Thread output;

        private Child(Process process, Path log, List<String> secrets) {
            this.process = process;
            this.log = log;
            input = new BufferedWriter(new OutputStreamWriter(process.getOutputStream()));
            output = Thread.startVirtualThread(() -> {
                try (var reader = new BufferedReader(new InputStreamReader(process.getInputStream()));
                     var writer = Files.newBufferedWriter(log)) {
                    String line;
                    while ((line = reader.readLine()) != null) {
                        for (String secret : secrets) {
                            line = line.replace(secret, "[redacted]");
                        }
                        writer.write(line);
                        writer.newLine();
                        writer.flush();
                    }
                } catch (IOException error) {
                    System.err.println("Could not collect child output for " + log + ": " + error);
                }
            });
        }

        boolean alive() { return process.isAlive(); }

        void command(String command) throws IOException {
            input.write(command);
            input.newLine();
            input.flush();
        }

        boolean has(String event) throws IOException {
            return Files.isRegularFile(log) && Files.readString(log).contains(event);
        }

        void await(String event, Duration timeout) throws Exception {
            long deadline = System.nanoTime() + timeout.toNanos();
            while (!has(event) && (alive() || output.isAlive()) && System.nanoTime() < deadline) {
                Thread.sleep(100);
            }
            assertTrue(has(event), () -> "Missing " + event + " in " + log);
        }

        int exit(Duration timeout) throws InterruptedException {
            assertTrue(process.waitFor(timeout), () -> "Child process did not exit: " + log);
            output.join(Duration.ofSeconds(5));
            return process.exitValue();
        }

        @Override public void close() throws InterruptedException {
            if (alive()) {
                process.destroy();
                if (!process.waitFor(Duration.ofSeconds(5))) {
                    process.destroyForcibly();
                    process.waitFor(Duration.ofSeconds(5));
                }
            }
            output.join(Duration.ofSeconds(5));
        }
    }
}

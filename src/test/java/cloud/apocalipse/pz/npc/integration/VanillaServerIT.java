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
    private static final Duration COEXIST_BOOT = Duration.ofSeconds(100);
    private static final String ACCOUNT = "npcfixture";
    private static final String OBSERVER = "npcobserver";
    static final String REQUIRED_MOD = "npc-fixture-mod";
    private final String password = UUID.randomUUID().toString();
    private final String wrongPassword = UUID.randomUUID().toString();
    private final String adminPassword = UUID.randomUUID().toString();

    @Test
    void opensCrossesAndClosesDoorInLivingSession() throws Exception {
        try (var fixture = startFixture(false, "11417,6877,0");
             var bot = fixture.runBot("engine", "autonomous-door", fixture.port, password, 55)) {
            bot.await("NPC_EVENT ENGINE_READY", COEXIST_BOOT);
            String opened = bot.awaitEventLine("NPC_EVENT ACTION_SUCCEEDED 1 open ", SESSION);
            String location = opened.substring("NPC_EVENT ACTION_SUCCEEDED 1 open ".length());
            bot.await("NPC_EVENT DOOR_SYNCED " + location + " true", SESSION);
            bot.await("NPC_EVENT ACTION_SUCCEEDED 2 close " + location, SESSION);
            bot.await("NPC_EVENT DOOR_SYNCED " + location + " false", SESSION);
            bot.await("NPC_EVENT ENGINE_DOOR_SEQUENCE_COMPLETE " + location, SESSION);
            assertEquals(0, bot.exit(Duration.ofSeconds(65)));
        }
    }

    @Test
    void defaultEngineContinuesZombieSimulationAfterDoorWorkflow() throws Exception {
        try (var fixture = startFixture(true, "11417,6877,0", false, true);
             var bot = fixture.runBot("", "default-engine", fixture.port, password, 0,
                     fixture.run.resolve("server-cache/mods"))) {
            bot.await("NPC_EVENT ENGINE_DOOR_SEQUENCE_COMPLETE ", COEXIST_BOOT);
            String id = fixture.spawnZombie();
            bot.await("NPC_EVENT ZOMBIE_ASSIGNED " + id + "\n", SESSION);
            bot.await("NPC_EVENT ZOMBIE_SIMULATED " + id + " ", SESSION);
            bot.await("NPC_EVENT ZOMBIE_MOVED " + id + " ", SESSION);
            fixture.server.command("kickuser " + ACCOUNT + " -r fixture");
            bot.await("NPC_EVENT ZOMBIE_DROPPED " + id + "\n", SESSION);
            assertNotEquals(0, bot.exit(SESSION));
        }
    }

    @Test
    void simulatesDelegatedZombie() throws Exception {
        try (var fixture = startFixture(true, "11417,6877,0", false, true);
             var bot = fixture.runBot("coexist", "zombie-owner", fixture.port, password, 95,
                     fixture.run.resolve("server-cache/mods"))) {
            bot.await("NPC_EVENT COEXIST_READY", COEXIST_BOOT);
            String id = fixture.spawnZombie();
            bot.await("NPC_EVENT ZOMBIE_ASSIGNED " + id + "\n", SESSION);
            bot.await("NPC_EVENT ZOMBIE_SIMULATED " + id + " ", SESSION);
            bot.await("NPC_EVENT ZOMBIE_MOVED ", SESSION);
            fixture.server.command("quit");
            bot.await("NPC_EVENT CONNECTION_LOST", Duration.ofSeconds(70));
            bot.await("NPC_EVENT ZOMBIE_DROPPED " + id + "\n", SESSION);
            assertNotEquals(0, bot.exit(SESSION));
        }
    }

    @Test
    void handsOffZombieAndReassignsItAfterOwnerDisconnect() throws Exception {
        try (var fixture = startFixture(true, "11417,6877,0", false, true)) {
            fixture.provision(OBSERVER);
            Path mods = fixture.run.resolve("server-cache/mods");
            try (var observer = fixture.runBotAs("coexist", "handoff-observer", fixture.port, OBSERVER, password, 120, mods)) {
                observer.await("NPC_EVENT COEXIST_READY", COEXIST_BOOT);
                try (var bot = fixture.runBot("coexist", "handoff-bot", fixture.port, password, 120, mods)) {
                    bot.await("NPC_EVENT COEXIST_READY", COEXIST_BOOT);
                    String id = fixture.spawnZombie();
                    bot.await("NPC_EVENT ZOMBIE_SIMULATED " + id + " ", SESSION);
                    fixture.zombieCommand("target", OBSERVER);
                    bot.await("NPC_EVENT ZOMBIE_RELEASED " + id + "\n", SESSION);
                    observer.await("NPC_EVENT ZOMBIE_SIMULATED " + id + " ", SESSION);
                    fixture.zombieCommand("target", ACCOUNT);
                    observer.await("NPC_EVENT ZOMBIE_RELEASED " + id + "\n", SESSION);
                    bot.awaitCount("NPC_EVENT ZOMBIE_SIMULATED " + id + " ", 2, SESSION);
                    fixture.server.command("kickuser " + ACCOUNT + " -r fixture");
                    bot.await("NPC_EVENT ZOMBIE_DROPPED " + id + "\n", SESSION);
                    assertNotEquals(0, bot.exit(SESSION));
                    fixture.awaitUserLog(ACCOUNT, "disconnected player", 1);
                    observer.awaitCount("NPC_EVENT ZOMBIE_SIMULATED " + id + " ", 2, SESSION);
                }
            }
        }
    }

    @Test
    void appliesServerDamageAndDeath() throws Exception {
        try (var fixture = startFixture(true, "11417,6877,0", false, true);
             var bot = fixture.runBot("coexist", "injured-player", fixture.port, password, 95,
                     fixture.run.resolve("server-cache/mods"))) {
            bot.await("NPC_EVENT COEXIST_READY", COEXIST_BOOT);
            fixture.zombieCommand("damage", ACCOUNT);
            bot.await("NPC_EVENT PLAYER_DAMAGE 97.5\n", SESSION);
            fixture.zombieCommand("die", ACCOUNT);
            bot.await("NPC_EVENT PLAYER_DIED ", SESSION);
            assertEquals(0, bot.exit(SESSION));
            fixture.awaitUserLog(ACCOUNT, "disconnected player", 1);
        }
    }

    @Test
    void walksAndRelaysPositionToAnotherOrdinaryAccount() throws Exception {
        try (var fixture = startFixture(false, "11417,6877,0")) {
            fixture.provision(OBSERVER);
            String blockedAccount = "npcblocked";
            fixture.provision(blockedAccount);
            try (var observer = fixture.runBotAs("join", "walk-observer", fixture.port, OBSERVER, password, 42);
                 var bot = fixture.walk("walking", ACCOUNT, "11421,6877", 8)) {
                observer.awaitAdmission(SESSION);
                int id = bot.awaitAdmission(SESSION);
                bot.await("NPC_EVENT WORLD_READY chunks=9", SESSION);
                bot.await("NPC_EVENT WALK_ROUTE 6", SESSION); // Four tiles directly east, six around the obstruction.
                bot.await("NPC_EVENT WALK_ARRIVED 11421.5 6877.5 0.0", SESSION);
                String relay = "NPC_EVENT PLAYER_UPDATE_OBSERVED " + id + " ";
                var waypoints = Files.readAllLines(bot.log).stream()
                        .filter(line -> line.startsWith("NPC_EVENT WALK_TILE ")).toList();
                assertEquals(6, waypoints.size());
                observer.await(relay + "11421.5 6877.5 0.0", SESSION);
                var updates = Files.readAllLines(observer.log);
                assertTrue(waypoints.stream().map(line -> line.substring("NPC_EVENT WALK_TILE ".length()).split(" "))
                        .filter(tile -> !tile[1].equals("6877"))
                        .anyMatch(tile -> updates.contains(relay + tile[0] + ".5 " + tile[1] + ".5 0.0")),
                        "The server did not relay any waypoint off the direct route");
                fixture.server.command("teleportto " + ACCOUNT + " 11417.5,6877.5,0");
                bot.await("NPC_EVENT WALK_CORRECTED 11417.5 6877.5 0.0", SESSION);
                assertEquals(0, bot.exit(SESSION));
                fixture.awaitUserLog(ACCOUNT, "disconnected player", 1);
            }
            try (var obstructed = fixture.walk("blocked-walk", blockedAccount, "11418,6877", 0)) {
                obstructed.await("NPC_EVENT WALK_BLOCKED 11417.5 6877.5 0.0", SESSION);
                assertEquals(0, obstructed.exit(SESSION));
                assertFalse(obstructed.has("NPC_EVENT WALK_TILE "));
                fixture.awaitUserLog(blockedAccount, "disconnected player", 1);
            }
        }
    }

    @Test
    void streamsNativeSpawnChunks() throws Exception {
        try (var fixture = startFixture(false, "11417,6877,0");
             var bot = fixture.runBot("stream-world", "spawn-chunks", fixture.port, password, 2)) {
            bot.awaitAdmission(SESSION);
            bot.await("NPC_EVENT CHUNK_LOADED 1427 859 ", SESSION);
            bot.await("NPC_EVENT WORLD_READY chunks=9", SESSION);
            bot.await("NPC_EVENT WORLD_DOOR ", SESSION);
            bot.await("NPC_EVENT CHUNK_OBJECT_STATE ", SESSION);
            String ready = bot.awaitEventLine("NPC_EVENT WORLD_READY ", SESSION);
            assertTrue(ready.matches(".*floors=[1-9][0-9]* walls=[1-9][0-9]* doors=[1-9][0-9]*"), ready);
            assertEquals(0, bot.exit(SESSION));
            fixture.awaitUserLog(ACCOUNT, "fully connected", 1);
            fixture.awaitUserLog(ACCOUNT, "disconnected player", 1);
        }
    }

    @Test
    void reloadsNativeChunkAndReceivesServerDoorChange() throws Exception {
        try (var fixture = startFixture(true, "11417,6877,0", true);
             var bot = fixture.runBot("stream-world", "reload-chunks", fixture.port, password, 12,
                     fixture.run.resolve("server-cache/mods"))) {
            bot.await("NPC_EVENT CHUNK_UNLOADED 1427 859", SESSION);
            bot.await("NPC_EVENT WORLD_RELOADED", SESSION);
            assertEquals(2, Files.readAllLines(bot.log).stream()
                    .filter(line -> line.startsWith("NPC_EVENT CHUNK_LOADED 1427 859 ")).count());
            String door = bot.awaitEventLine("NPC_EVENT WORLD_DOOR ", SESSION);
            String[] fields = door.substring("NPC_EVENT WORLD_DOOR ".length()).split(" ");
            String location = String.join(" ", fields[0], fields[1], fields[2], fields[3]);
            boolean expected = !Boolean.parseBoolean(fields[4]);
            Files.writeString(fixture.run.resolve("server-cache/mods/fixture/42/phase3-door.txt"), location + "\n");
            fixture.server.command("reloadlua NpcPhaseThreeDoor.lua");
            fixture.server.await("NPC_FIXTURE_DOOR_TOGGLED " + location + " " + expected, SESSION);
            bot.await("NPC_EVENT DOOR_SYNCED " + location + " " + expected, SESSION);
            assertEquals(0, bot.exit(SESSION));
        }
    }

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
    void validatesModContentAndAdmitsCharacters() throws Exception {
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
            try (var bot = fixture.runBot("validate-content", "validated-mod", fixture.port, password, 0,
                    fixture.run.resolve("server-cache/mods"))) {
                bot.await("NPC_FIXTURE_SHARED_ITEM_LOADED", SESSION);
                bot.await("NPC_EVENT MODS_LOADED 1", SESSION);
                bot.await("NPC_EVENT CONTENT_VALIDATED", SESSION);
                assertEquals(0, bot.exit(SESSION));
            }
            Path changed = fixture.run.resolve("changed-mods");
            stageMod(changed, "0.02");
            try (var bot = fixture.runBot("join", "checksum-mismatch", fixture.port, password, 0, changed)) {
                bot.await("NPC_EVENT CHECKSUM_REJECTED lua=true scripts=false animations=true", SESSION);
                assertNotEquals(0, bot.exit(SESSION));
                assertFalse(bot.has("NPC_EVENT CONTENT_VALIDATED"));
                assertFalse(bot.has("NPC_EVENT PROFILE_REQUESTED"));
            }
            verifyCharacterAdmission(fixture);
        }
    }

    private void verifyCharacterAdmission(Fixture fixture) throws Exception {
        Path mods = fixture.run.resolve("server-cache/mods");
        try (var first = fixture.runBot("join", "create-character", fixture.port, password, 0, mods)) {
            first.await("NPC_EVENT CONTENT_VALIDATED", SESSION);
            first.await("NPC_EVENT CHARACTER_CREATE_SENT", SESSION);
            first.await("NPC_EVENT PROFILE_AVAILABLE created", SESSION);
            first.awaitAdmission(SESSION);
            assertEquals(0, first.exit(SESSION));
        }
        fixture.awaitUserLog(ACCOUNT, "fully connected", 1);
        fixture.awaitUserLog(ACCOUNT, "disconnected player", 1);

        fixture.provision(OBSERVER);
        try (var existing = fixture.runBot("join", "load-character", fixture.port, password, 40, mods)) {
            existing.await("NPC_EVENT PROFILE_AVAILABLE existing", SESSION);
            int onlineId = existing.awaitAdmission(SESSION);
            assertFalse(existing.has("NPC_EVENT CHARACTER_CREATE_SENT"));
            fixture.awaitUserLog(ACCOUNT, "fully connected", 2);
            try (var observer = fixture.runBotAs("join", "observe-character", fixture.port, OBSERVER, password, 5, mods)) {
                observer.awaitAdmission(SESSION);
                observer.await("NPC_EVENT CHARACTER_OBSERVED " + onlineId + "\n", SESSION);
                assertEquals(0, observer.exit(SESSION));
            }
            fixture.awaitUserLog(OBSERVER, "fully connected", 1);
            assertEquals(0, existing.exit(SESSION.plusSeconds(15)));
        }
        fixture.awaitUserLog(ACCOUNT, "disconnected player", 2);
    }

    private Fixture startFixture(boolean modded) throws Exception {
        return startFixture(modded, "0,0,0");
    }

    private Fixture startFixture(boolean modded, String spawn) throws Exception {
        return startFixture(modded, spawn, false);
    }

    private Fixture startFixture(boolean modded, String spawn, boolean doorControl) throws Exception {
        return startFixture(modded, spawn, doorControl, false);
    }

    private Fixture startFixture(boolean modded, String spawn, boolean doorControl, boolean zombieControl) throws Exception {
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
            stageMod(cache.resolve("mods"), "0.01");
        }
        if (doorControl) {
            Path serverLua = Files.createDirectories(cache.resolve("mods/fixture/42/media/lua/server"));
            Files.writeString(serverLua.resolve("NpcPhaseThreeDoor.lua"), """
                    local trigger = getModFileReader("npc-fixture-mod", "phase3-door.txt")
                    if not trigger then return end
                    local coordinates = trigger:readLine()
                    trigger:close()
                    local x, y, z, index = string.match(coordinates, "^(%d+) (%d+) (%d+) (%d+)$")
                    local square = getCell():getGridSquare(tonumber(x), tonumber(y), tonumber(z))
                    local door = square:getObjects():get(tonumber(index))
                    assert(instanceof(door, "IsoDoor"))
                    door:ToggleDoorSilent()
                    door:sync()
                    print("NPC_FIXTURE_DOOR_TOGGLED " .. coordinates .. " " .. tostring(door:isOpen()))
                    """);
        }
        if (zombieControl && modded) {
            Path serverLua = Files.createDirectories(cache.resolve("mods/fixture/42/media/lua/server"));
            Files.writeString(serverLua.resolve("NpcPhaseFive.lua"), """
                    local trigger = getModFileReader("npc-fixture-mod", "phase5-command.txt")
                    if not trigger then return end
                    local action = trigger:readLine()
                    local username = trigger:readLine()
                    trigger:close()
                    local players = getOnlinePlayers()
                    local player
                    for i = 0, players:size() - 1 do
                        if players:get(i):getUsername() == username then player = players:get(i) end
                    end
                    assert(player)
                    if action == "spawn" then
                        local zombies = addZombiesInOutfit(11419, 6878, 0, 1, "Generic01", 0)
                        NpcFixtureZombie = zombies:get(0)
                        NpcFixtureZombie:setTarget(player)
                        NpcFixtureZombie:pathToCharacter(player)
                        print("NPC_FIXTURE_SPAWNED " .. NpcFixtureZombie:getOnlineID())
                    elseif action == "target" then
                        NpcFixtureZombie:setTarget(player)
                        NpcFixtureZombie:setTargetSeenTime(0)
                    elseif action == "damage" then
                        local damage = player:getBodyDamage()
                        damage:applyDamageFromWeapon(0, 25, 0, 2)
                    elseif action == "die" then
                        if NpcFixtureZombie then player:Kill(NpcFixtureZombie) end
                        player:die()
                    end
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
                SpawnPoint=%s
                MaxPlayers=4
                LoginQueueEnabled=true
                DoLuaChecksum=true
                RCONPort=0
                DefaultPort=%d
                UDPPort=%d
                """.formatted(modded ? REQUIRED_MOD : "", spawn, port, udpPort));
        Files.writeString(settings.resolve("npc-fixture_SandboxVars.lua"),
                ("SandboxVars = { VERSION = 6, Zombies = %d, ZombieConfig = { PopulationMultiplier = 0, "
                        + "PopulationStartMultiplier = 0, PopulationPeakMultiplier = 0 } }\n")
                        .formatted(zombieControl ? 4 : 6));
        Files.writeString(run.resolve("runtime.txt"), "game.sha256=" + GameBuild.sha256(gameJar)
                + "\njava=" + Runtime.version() + "\nmode=non-steam\nport=" + port + "\nudp.port=" + udpPort + "\n");
        var fixture = new Fixture(home, run, gameJar, artifact, port);
        try {
            fixture.server.await("SteamUtils started without Steam", BOOT);
            fixture.server.await("*** SERVER STARTED ****", BOOT);
            fixture.provision(ACCOUNT);
            return fixture;
        } catch (Exception | AssertionError error) {
            fixture.close();
            throw error;
        }
    }

    private static DatagramSocket loopbackSocket() throws IOException {
        return new DatagramSocket(0, InetAddress.getByName("127.0.0.1"));
    }

    static void stageMod(Path root, String weight) throws IOException {
        Path common = Files.createDirectories(root.resolve("fixture/common"));
        Path mod = Files.createDirectories(root.resolve("fixture/42"));
        Files.writeString(mod.resolve("mod.info"), "name=NPC integration fixture\nid=" + REQUIRED_MOD + "\n");
        for (Path tier : List.of(common, mod)) {
            Files.createDirectories(tier.resolve("media/AnimSets"));
            Files.createDirectories(tier.resolve("media/actiongroups"));
        }
        Path scripts = Files.createDirectories(mod.resolve("media/scripts"));
        Files.writeString(scripts.resolve("npc_fixture.txt"), """
                module NpcFixture {
                    item Sample {
                        DisplayCategory = Material,
                        ItemType = base:normal,
                        Weight = %s,
                        Icon = Paperclip,
                    }
                }
                """.formatted(weight));
        Path lua = Files.createDirectories(common.resolve("media/lua/shared"));
        Files.writeString(lua.resolve("NpcFixture.lua"), """
                assert(getScriptManager():FindItem("NpcFixture.Sample"))
                print("NPC_FIXTURE_SHARED_ITEM_LOADED")
                """);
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
            return runBot("connect", scenario, destination, accountPassword, hold, modRoots);
        }

        private Child runBot(String action, String scenario, int destination, String accountPassword, int hold,
                Path... modRoots) throws IOException {
            return runBotAs(action, scenario, destination, ACCOUNT, accountPassword, hold, modRoots);
        }

        private Child runBotAs(String action, String scenario, int destination, String username, String accountPassword,
                int hold, Path... modRoots) throws IOException {
            return runBotAs(action, scenario, destination, username, accountPassword, hold, Map.of(), modRoots);
        }

        private Child walk(String scenario, String username, String target, int hold) throws IOException {
            return runBotAs("walk", scenario, port, username, password, hold, Map.of("NPC_WALK_TARGET", target));
        }

        private Child runBotAs(String action, String scenario, int destination, String username, String accountPassword,
                int hold, Map<String, String> overrides, Path... modRoots) throws IOException {
            var command = javaCommand("connect".equals(action) ? "512m" : "2g");
            command.addAll(List.of("-cp", artifact + SEP + gameJar, "cloud.apocalipse.pz.npc.Main"));
            if (!action.isEmpty()) command.add(action);
            var settings = new java.util.HashMap<>(Map.of("NPC_HOST", "127.0.0.1", "NPC_PORT", "" + destination,
                    "NPC_USERNAME", username, "NPC_PASSWORD", accountPassword,
                    "NPC_CACHE_DIR", run.resolve(scenario + "-cache").toString(),
                    "NPC_TIMEOUT_SECONDS", "connect".equals(action) || "validate-content".equals(action) ? "12" : "35",
                    "NPC_HOLD_SECONDS", "" + hold,
                    "NPC_RELOAD_CENTER", Boolean.toString("reload-chunks".equals(scenario)),
                    "NPC_MOD_ROOTS", Stream.of(modRoots).map(Path::toString).collect(Collectors.joining(SEP))));
            settings.putAll(overrides);
            return child(command, scenario, settings);
        }

        private void provision(String username) throws Exception {
            server.command("adduser " + username + " " + password);
            server.await("User " + username + " created", SESSION);
        }

        private void zombieCommand(String action, String username) throws IOException {
            Files.writeString(run.resolve("server-cache/mods/fixture/42/phase5-command.txt"), action + "\n" + username + "\n");
            server.command("reloadlua NpcPhaseFive.lua");
        }

        private String spawnZombie() throws Exception {
            zombieCommand("spawn", ACCOUNT);
            String marker = "NPC_FIXTURE_SPAWNED ";
            server.await(marker, SESSION);
            return Files.readAllLines(server.log).stream().filter(line -> line.contains(marker))
                    .map(line -> line.substring(line.lastIndexOf(marker) + marker.length()).strip())
                    .findFirst().orElseThrow();
        }

        private void awaitUserLog(String username, String action, int count) throws Exception {
            Path logs = run.resolve("server-cache/Logs");
            String marker = "\"" + username + "\" " + action;
            long deadline = System.nanoTime() + SESSION.toNanos();
            while (System.nanoTime() < deadline && server.alive()) {
                try (var files = Files.list(logs)) {
                    var records = new ArrayList<String>();
                    for (Path file : files.filter(path -> path.getFileName().toString().endsWith("_user.txt")).toList()) {
                        Files.readAllLines(file).stream().filter(line -> line.contains(marker)).forEach(records::add);
                    }
                    if (records.size() >= count) {
                        Files.writeString(run.resolve("character-events.log"), records.get(count - 1) + "\n",
                                java.nio.file.StandardOpenOption.CREATE, java.nio.file.StandardOpenOption.APPEND);
                        return;
                    }
                }
                Thread.sleep(100);
            }
            fail("Missing server character record " + marker + " occurrence " + count + " in " + logs);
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

    static final class Child implements AutoCloseable {
        private final Process process;
        private final Path log;
        private final BufferedWriter input;
        private final Thread output;

        Child(Process process, Path log, List<String> secrets) {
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
            return Files.isRegularFile(log) && Files.readString(log).replace("\r\n", "\n").contains(event);
        }

        void await(String event, Duration timeout) throws Exception {
            long deadline = System.nanoTime() + timeout.toNanos();
            while (!has(event) && (alive() || output.isAlive()) && System.nanoTime() < deadline) {
                Thread.sleep(100);
            }
            assertTrue(has(event), () -> "Missing " + event + " in " + log);
        }

        void awaitCount(String event, int count, Duration timeout) throws Exception {
            long deadline = System.nanoTime() + timeout.toNanos();
            while ((alive() || output.isAlive()) && System.nanoTime() < deadline) {
                if (Files.isRegularFile(log) && Files.readAllLines(log).stream()
                        .filter(line -> line.contains(event)).count() >= count) {
                    return;
                }
                Thread.sleep(100);
            }
            fail("Missing occurrence " + count + " of " + event + " in " + log);
        }

        int exit(Duration timeout) throws InterruptedException {
            assertTrue(process.waitFor(timeout), () -> "Child process did not exit: " + log);
            output.join(Duration.ofSeconds(5));
            return process.exitValue();
        }

        int awaitAdmission(Duration timeout) throws Exception {
            String marker = "NPC_EVENT CHARACTER_ADMITTED ";
            String line = awaitEventLine(marker, timeout);
            return Integer.parseInt(line.substring(marker.length()));
        }

        String awaitEventLine(String marker, Duration timeout) throws Exception {
            await(marker, timeout);
            return Files.readAllLines(log).stream().filter(value -> value.contains(marker))
                    .map(value -> value.substring(value.indexOf(marker))).reduce((first, second) -> second).orElseThrow();
        }

        void abort() throws InterruptedException {
            process.destroyForcibly();
            assertTrue(process.waitFor(Duration.ofSeconds(10)), () -> "Child process did not stop: " + log);
            output.join(Duration.ofSeconds(5));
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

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
    private boolean cycleFixture;
    private int companionSlots = 1;
    private boolean threatFixture;
    private boolean routeDoorFixture;
    private boolean gaitFixture;
    private boolean orderFixture;
    private boolean alifeActionsFixture;
    private String actionServerLog;
    private String fixturePostgres;
    private final String fixtureUsername = "fixturebot" + UUID.randomUUID().toString().substring(0, 8);

    @Test
    void verifiesModCyclesAndRestoresPlayerAccount() throws Exception {
        fixturePostgres = System.getenv("NPC_IT_ISOLATED_POSTGRES_URL");
        if (fixturePostgres != null && !fixturePostgres.matches(
                "jdbc:postgresql://127\\.0\\.0\\.1:[0-9]+/companion_fixture(?:\\?.*)?")) {
            throw new IllegalArgumentException("Use an isolated loopback companion_fixture database");
        }
        cycleFixture = true;
        prepare();
        org.junit.jupiter.api.Assumptions.assumeFalse(steam, "Run isolated mod cycles without a Steam client");
        String username = fixturePostgres == null ? "NPC-fixture-one" : fixtureUsername;
        try (var server = server("cycle-server", firstKey, secondKey, true, "11417,6877,0");
             var ingress = awaitIngress(server)) {
            if (fixturePostgres != null) {
                server.command("adduser " + fixtureUsername + " " + password);
                server.await("User " + fixtureUsername + " created", SESSION);
            }
            try (var host = bot("mod-client", firstKey, "stream-world", 120)) {
                String admission = host.awaitEventLine(ACTOR_ADMITTED, SESSION);
                assertTrue(admission.contains(" " + username + " "));
                host.await("NPC_FIXTURE_CLIENT_REJECTED", SESSION);
                host.await("NPC_FIXTURE_CLIENT_COMMITTED 0.375 true", SESSION);
                host.await("NPC_FIXTURE_CLIENT_SERVER_TICK", SESSION);
                assertFalse(host.has("NPC_EVENT WALK_STARTED"));
                if (fixturePostgres != null) {
                    try (var ordinary = ordinaryBot("reserved-account", "connect", 0, fixtureUsername)) {
                        assertEquals(1, ordinary.exit(SESSION));
                        assertFalse(ordinary.has("NPC_EVENT ACCOUNT_ADMITTED"));
                    }
                    host.abort();
                    assertFalse(host.has("NPC_EVENT COMPANION_CLOSED"));
                }
            }
            server.await("NPC_COMPANION_ACTOR_RELEASED keyId=fixture-one", SESSION);
            if (fixturePostgres != null) {
                try (var unbound = bot("unbound-account", secondKey, "stream-world", 5)) {
                    assertEquals(1, unbound.exit(SESSION));
                    assertFalse(unbound.has(ACTOR_ADMITTED));
                }
            }
            server.command("quit");
            assertEquals(0, server.exit(SESSION));
        }
        if (fixturePostgres == null) return;
        try (var server = server("restored-server", firstKey, secondKey, true, "11417,6877,0");
             var ingress = awaitIngress(server);
             var host = bot("restored-client", firstKey, "stream-world", 120)) {
            host.await("NPC_FIXTURE_CLIENT_BODY " + fixtureUsername + " 0.375 true", SESSION);
            host.await("NPC_FIXTURE_CLIENT_RESTORED 0.375 true", SESSION);
            assertFalse(host.has("NPC_EVENT WALK_STARTED"));
            server.command("quit");
            assertEquals(0, server.exit(SESSION));
        }
    }

    @Test
    void reconstructsAndSynchronizesNativeWorldOnSteam() throws Exception {
        prepare();
        org.junit.jupiter.api.Assumptions.assumeTrue(steam, "M3 is validated through the Steam companion pathway");
        try (var server = server("server", firstKey, secondKey);
             var ingress = awaitIngress(server);
             var host = bot("world", firstKey, "stream-world", 65)) {
            host.await(ACTOR_ADMITTED, SESSION);
            host.await("NPC_EVENT WORLD_READY chunks=169", Duration.ofSeconds(180));
            host.await("NPC_EVENT LOCAL_ACTOR_READY ", SESSION);
            String door = host.awaitEventLine("NPC_EVENT WORLD_DOOR ", SESSION);
            String[] fields = door.substring("NPC_EVENT WORLD_DOOR ".length()).split(" ");
            String location = String.join(" ", fields[0], fields[1], fields[2], fields[3]);
            boolean expected = !Boolean.parseBoolean(fields[4]);
            Files.writeString(serverMods.resolve("fixture/42/phase3-door.txt"), location + "\n");
            server.command("reloadlua NpcCompanionDoor.lua");
            server.await("NPC_FIXTURE_DOOR_TOGGLED " + location + " " + expected, SESSION);
            host.await("NPC_EVENT DOOR_SYNCED " + location + " " + expected, SESSION);
            server.command("reloadlua NpcCompanionDoor.lua");
            server.await("NPC_FIXTURE_DOOR_TOGGLED " + location + " " + !expected, SESSION);
            host.await("NPC_EVENT DOOR_SYNCED " + location + " " + !expected, SESSION);
            host.awaitCount("NPC_EVENT WORLD_SYNCED ", 2, SESSION);
            host.await("NPC_EVENT WORLD_TIME_SYNCED ", SESSION);
            assertEquals(0, host.exit(Duration.ofSeconds(120)));
            assertTrue(host.has("NPC_EVENT WORLD_RELEASED"));
            server.command("quit");
            assertEquals(0, server.exit(SESSION));
        }
    }

    @Test
    void movesAuthoritativeActorInStreamedWorld() throws Exception {
        prepare();
        try (var server = server("server", firstKey, secondKey, true, "11416,6876,0");
             var ingress = awaitIngress(server)) {
            if (!steam) {
                server.command("adduser fixtureobserver " + password);
                server.await("User fixtureobserver created", SESSION);
            }
            try (var observer = steam ? null : ordinaryBot("movement-observer", "join", 240)) {
                if (observer != null) {
                    observer.awaitAdmission(SESSION);
                }
                try (var host = bot("movement", firstKey, "engine", 35)) {
                    String admitted = host.awaitEventLine(ACTOR_ADMITTED, SESSION);
                    String[] body = admitted.substring(ACTOR_ADMITTED.length()).split(" ");
                    host.await("NPC_EVENT WORLD_READY chunks=169", Duration.ofSeconds(180));
                    host.await("NPC_EVENT ENGINE_READY", SESSION);
                    host.await("NPC_EVENT WALK_ROUTE ", SESSION);
                    host.await("NPC_EVENT NATIVE_STRIDE_ACTIVE", SESSION);
                    String prefix = "NPC_EVENT COMPANION_MOVEMENT_ACCEPTED " + body[0] + " ";
                    String[] update = host.awaitEventLine(prefix, SESSION).substring(prefix.length()).split(" ");
                    assertTrue(Float.parseFloat(update[3]) > 0, "Expected a moving native prediction");
                    assertTrue(Float.parseFloat(update[0]) != Float.parseFloat(body[2])
                            || Float.parseFloat(update[1]) != Float.parseFloat(body[3]), "Expected position to change from spawn");
                    String arrival = host.awaitEventLine("NPC_EVENT WALK_ARRIVED ", SESSION)
                            .substring("NPC_EVENT WALK_ARRIVED ".length());
                    host.await(prefix + arrival + " 0.0", SESSION);
                    host.await("NPC_EVENT ENGINE_MOVEMENT_COMPLETE", SESSION);
                    if (observer != null) {
                        observer.await("NPC_EVENT PLAYER_UPDATE_OBSERVED " + body[0] + " " + arrival, SESSION);
                        observer.await("NPC_EVENT PLAYER_PREDICTION_OBSERVED " + body[0] + " ", SESSION);
                    }
                    String opened = "NPC_EVENT ACTION_SUCCEEDED 1 open ";
                    String door = host.awaitEventLine(opened, SESSION).substring(opened.length());
                    server.await("NPC_COMPANION_DOOR_APPLIED actor=" + body[0] + " door=" + door + " open=true", SESSION);
                    host.await("NPC_EVENT DOOR_SYNCED " + door + " true", SESSION);
                    host.awaitCount("NPC_EVENT WALK_ARRIVED ", 2, SESSION);
                    host.await("NPC_EVENT ACTION_SUCCEEDED 2 close " + door + "\n", SESSION);
                    server.await("NPC_COMPANION_DOOR_APPLIED actor=" + body[0] + " door=" + door + " open=false", SESSION);
                    host.await("NPC_EVENT DOOR_SYNCED " + door + " false", SESSION);
                    host.await("NPC_EVENT ENGINE_DOOR_SEQUENCE_COMPLETE " + door + "\n", SESSION);
                    assertEquals(0, host.exit(SESSION));
                    var events = Files.readAllLines(run.resolve("movement.log"));
                    int opening = events.indexOf(opened + door);
                    int closing = events.indexOf("NPC_EVENT ACTION_SUCCEEDED 2 close " + door);
                    assertTrue(events.subList(opening + 1, closing).stream()
                            .anyMatch(event -> event.startsWith("NPC_EVENT WALK_ARRIVED ")
                                    && !event.equals("NPC_EVENT WALK_ARRIVED " + arrival)));
                    assertTrue(host.has("NPC_EVENT WORLD_RELEASED"));
                    if (observer != null) observer.await("NPC_EVENT CHARACTER_DEPARTED " + body[0] + "\n", SESSION);
                }
            }
            server.command("quit");
            assertEquals(0, server.exit(SESSION));
        }
    }

    @Test
    void sharedBrainRunsAutonomousRoaming() throws Exception {
        prepare();
        try (var server = server("server", firstKey, secondKey, true, "11416,6876,0");
             var ingress = awaitIngress(server);
             var host = bot("brain-roam", firstKey, "engine", 30, LOOPBACK, "roam")) {
            host.await("NPC_EVENT BRAIN_READY companion-roam", SESSION);
            host.await("NPC_EVENT BRAIN_MODULE_CHANGED none walking", SESSION);
            host.await("NPC_EVENT BRAIN_MOVE_STARTED", SESSION);
            host.await("NPC_EVENT NATIVE_STRIDE_ACTIVE", SESSION);
            host.await("NPC_EVENT COMPANION_MOVEMENT_ACCEPTED", SESSION);
            host.await("NPC_EVENT BRAIN_MOVE_FINISHED SUCCEEDED", SESSION);
            assertEquals(0, host.exit(SESSION));
            assertTrue(host.has("NPC_EVENT BRAIN_RELEASED"));
            server.command("quit");
            assertEquals(0, server.exit(SESSION));
        }
    }

    @Test
    void bundledALifeDecisionLoopMovesAnAdmittedCompanion() throws Exception {
        verifyALifeCompanionRules();
    }

    @Test
    void bundledALifeMovesTwoPlayerSlotsOnOneConnection() throws Exception {
        companionSlots = 2;
        orderFixture = true;
        prepare();
        Path trace = run.resolve("alife-roster.log");
        try (var server = server("server", firstKey, secondKey, "11415,6878,0", "11416,6876,0");
             var ingress = awaitIngress(server)) {
            ingress.enableSelectiveMovementBlock();
            try (var host = bot("alife-roster", firstKey, "engine", 180, LOOPBACK, "alife")) {
                host.await("NPC_EVENT COMPANION_ROSTER_READY 2", SESSION);
                var actors = Files.readAllLines(trace).stream().filter(line -> line.startsWith(ACTOR_ADMITTED))
                        .map(line -> line.substring(ACTOR_ADMITTED.length()).split(" ")).toList();
                assertEquals(2, actors.size());
                assertNotEquals(actors.get(0)[0], actors.get(1)[0]);
                assertNotEquals(actors.get(0)[1], actors.get(1)[1]);
                assertEquals("slot=0", actors.get(0)[5]);
                assertEquals("slot=1", actors.get(1)[5]);
                String leader = actors.get(0)[0];
                String follower = actors.get(1)[0];
                host.await("NPC_EVENT ALIFE_STATE movement follow actor=" + follower, SESSION);
                awaitRosterTrace(trace, events -> movingAfter(events, leader, 0) && movingAfter(events, follower, 0),
                        "both companions to move on the server");

                int separationStart = Files.readAllLines(trace).size();
                ingress.blockMovementFor(Short.parseShort(follower));
                // The scavenger can take longer open-ground routes than area patrol.
                String control = host.awaitEventLine("NPC_EVENT ALIFE_CONTROL_READY ", SESSION)
                        .substring("NPC_EVENT ALIFE_CONTROL_READY ".length());
                host.command("profile scavenger");
                host.await("NPC_EVENT ALIFE_CONTROL_APPLIED " + control + " profile", SESSION);
                var separated = awaitRosterTrace(trace, events -> {
                    String correction = "NPC_EVENT COMPANION_MOVEMENT_CORRECTED " + follower + " ";
                    String hold = "NPC_EVENT ALIFE_STATE idle hold_position actor=" + leader;
                    var phase = events.subList(Math.min(separationStart, events.size()), events.size());
                    var lead = lastRosterPosition(events, leader);
                    var tail = lastRosterPosition(events, follower);
                    return lead != null && tail != null && lead.distance(tail) > 9
                            && phase.stream().anyMatch(line -> line.startsWith(correction))
                            && phase.reversed().stream().filter(line -> line.startsWith("NPC_EVENT ALIFE_STATE ")
                                    && line.endsWith(" actor=" + leader)).findFirst().filter(hold::equals).isPresent();
                }, "slot 0 to hold after the blocked follower falls behind");
                var waitingPosition = lastRosterPosition(separated, leader);
                int releaseAt = separated.size();
                ingress.releaseMovementBlock();

                var regrouped = awaitRosterTrace(trace, events -> {
                    var rejoined = regroupIndex(events, follower, waitingPosition, releaseAt);
                    return rejoined >= 0 && movingAfter(events, leader, rejoined + 1);
                }, "the follower to return within six tiles and slot 0 to resume moving");
                int joinedAt = regroupIndex(regrouped, follower, waitingPosition, releaseAt);
                assertFalse(movingAfter(regrouped.subList(0, joinedAt), leader, releaseAt),
                        "Slot 0 must stay put until the follower regroups");
                assertEquals(2L, regrouped.stream().filter(line -> line.startsWith(ACTOR_ADMITTED)).count());
                assertEquals(1L, regrouped.stream().filter(line -> line.startsWith(AUTHORIZED)).count());
                assertHealthyALife(host);
                host.abort();
            }
            server.awaitCount("NPC_COMPANION_ACTOR_RELEASED keyId=fixture-one ", 2, SESSION);
            server.command("quit");
            assertEquals(0, server.exit(SESSION));
        }
    }

    private record RosterPosition(double x, double y, double z, double speed) {
        double distance(RosterPosition other) {
            return z == other.z ? Math.hypot(x - other.x, y - other.y) : Double.POSITIVE_INFINITY;
        }

        static RosterPosition read(String line, String actor) {
            String accepted = "NPC_EVENT COMPANION_MOVEMENT_ACCEPTED " + actor + " ";
            String corrected = "NPC_EVENT COMPANION_MOVEMENT_CORRECTED " + actor + " ";
            if (!line.startsWith(accepted) && !line.startsWith(corrected)) return null;
            boolean movingSample = line.startsWith(accepted);
            var fields = line.substring((movingSample ? accepted : corrected).length()).split(" ");
            return new RosterPosition(Double.parseDouble(fields[0]), Double.parseDouble(fields[1]),
                    Double.parseDouble(fields[2]), movingSample ? Double.parseDouble(fields[3]) : 0);
        }
    }

    @Test
    void bundledALifeRunsHavenRoutinesOnIsoPlayer() throws Exception {
        orderFixture = true;
        prepare();
        try (var server = server("server", firstKey, secondKey, "11415,6878,0", "11416,6876,0");
             var ingress = awaitIngress(server);
             var host = bot("alife-haven", firstKey, "engine", 150, LOOPBACK, "alife")) {
            String id = host.awaitEventLine(ACTOR_ADMITTED, SESSION).split(" ")[2];
            String hold = "NPC_EVENT ALIFE_STATE idle hold_position actor=" + id;
            order(host, "hold", 1);
            host.await(hold, SESSION);

            String anchor = "11416,6874,0";
            host.command("routine return_base " + anchor);
            String started = "NPC_EVENT ALIFE_ROUTINE_STARTED return_base " + anchor;
            host.await(started, SESSION);
            host.await("NPC_EVENT ALIFE_STATE movement activity_haven actor=" + id, SESSION);
            String arrived = "NPC_EVENT ALIFE_STATE idle haven_arrived actor=" + id;
            host.await(arrived, SESSION);
            var trace = Files.readAllLines(run.resolve("alife-haven.log"));
            var approach = trace.subList(trace.indexOf(started), trace.indexOf(arrived));
            assertTrue(movingAfter(approach, id, 0));
            var lastStep = lastRosterPosition(approach, id);
            assertNotNull(lastStep);
            assertTrue(lastStep.distance(new RosterPosition(11416.5, 6874.5, 0, 0)) <= 2.5,
                    "The server must accept the companion's arrival inside the haven radius");

            host.command("routine haven_idle " + anchor);
            host.await("NPC_EVENT ALIFE_ROUTINE_STARTED haven_idle " + anchor, SESSION);
            host.await("NPC_EVENT ALIFE_STATE idle haven_idle actor=" + id, SESSION);
            order(host, "hold", 2);
            host.awaitCount(hold, 2, SESSION);
            host.command("status");
            host.await("routine=none routineResult=cancelled", SESSION);
            assertHealthyALife(host);
            host.abort();
            server.await("NPC_COMPANION_ACTOR_RELEASED keyId=fixture-one", SESSION);
            finishActionServer(server);
        }
    }

    private static RosterPosition lastRosterPosition(List<String> events, String actor) {
        for (int index = events.size() - 1; index >= 0; index--) {
            var sample = RosterPosition.read(events.get(index), actor);
            if (sample != null) return sample;
        }
        return null;
    }

    private static boolean movingAfter(List<String> events, String actor, int index) {
        return events.stream().skip(index).map(line -> RosterPosition.read(line, actor))
                .anyMatch(sample -> sample != null && sample.speed() > 0);
    }

    private static int regroupIndex(List<String> events, String follower, RosterPosition leader, int start) {
        for (int index = start; index < events.size(); index++) {
            var sample = RosterPosition.read(events.get(index), follower);
            if (sample != null && sample.speed() > 0 && sample.distance(leader) <= 6) return index;
        }
        return -1;
    }

    private static List<String> awaitRosterTrace(Path trace, java.util.function.Predicate<List<String>> expected,
                                                 String finding) throws Exception {
        long deadline = System.nanoTime() + SESSION.toNanos();
        do {
            var events = Files.readAllLines(trace);
            if (expected.test(events)) return events;
            Thread.sleep(100);
        } while (System.nanoTime() < deadline);
        return fail("Timed out waiting for " + finding + " in " + trace);
    }

    @Test
    void bundledALifeDecisionLoopMovesAPersistentCompanion() throws Exception {
        fixturePostgres = System.getenv("NPC_IT_ISOLATED_POSTGRES_URL");
        org.junit.jupiter.api.Assumptions.assumeTrue(fixturePostgres != null,
                "An isolated PostgreSQL companion_fixture database is required");
        if (!fixturePostgres.matches("jdbc:postgresql://127\\.0\\.0\\.1:[0-9]+/companion_fixture(?:\\?.*)?")) {
            throw new IllegalArgumentException("Use an isolated loopback companion_fixture database");
        }
        verifyALifeCompanionRules();
    }

    private void verifyALifeCompanionRules() throws Exception {
        cycleFixture = true;
        prepare();
        try (var server = server("server", firstKey, secondKey, true, "11416,6876,0");
             var ingress = awaitIngress(server)) {
            if (fixturePostgres != null) {
                server.command("adduser " + fixtureUsername + " " + password);
                server.await("User " + fixtureUsername + " created", SESSION);
            }
            verifyALifePatrol(server);
            server.command("quit");
            assertEquals(0, server.exit(SESSION));
        }
    }

    private void verifyALifePatrol(Child server) throws Exception {
        try (var host = bot("alife-brain", firstKey, "engine", 35, LOOPBACK, "alife")) {
            String id = host.awaitEventLine(ACTOR_ADMITTED, SESSION).substring(ACTOR_ADMITTED.length()).split(" ")[0];
            host.await("NPC_EVENT ALIFE_READY " + id, SESSION);
            host.await("NPC_EVENT ALIFE_DECISION_LOOP_READY", SESSION);
            host.await("NPC_EVENT ALIFE_STATE movement patrol", SESSION);
            host.await("NPC_EVENT ALIFE_MOVE_STARTED", SESSION);
            host.await("NPC_EVENT NATIVE_STRIDE_ACTIVE", SESSION);
            host.await("NPC_EVENT COMPANION_MOVEMENT_ACCEPTED " + id, SESSION);
            host.await("NPC_EVENT ALIFE_MOVE_FINISHED SUCCEEDED", SESSION);
            host.await("NPC_FIXTURE_CLIENT_READ_BACK 0.375 true", SESSION);
            assertEquals(0, host.exit(SESSION));
            server.await("NPC_COMPANION_ACTOR_RELEASED keyId=fixture-one", SESSION);
            assertTrue(host.has("NPC_EVENT ALIFE_RELEASED"));
            assertFalse(host.has("NPC_EVENT ALIFE_CLEANUP_FAILED"));
            String log = Files.readString(run.resolve("alife-brain.log"));
            String decisionLog = log.substring(log.indexOf("NPC_EVENT ALIFE_READY"));
            assertFalse(decisionLog.contains("KahluaThread.luaMainloop> Exception thrown"),
                    "A-Life must avoid recurring protected-call errors on the actual game runtime");
        }
    }

    @Test
    void bundledALifeOpensRouteDoorAndResumesAfterConfirmation() throws Exception {
        routeDoorFixture = true;
        prepare();
        org.junit.jupiter.api.Assumptions.assumeFalse(steam, "The ordinary observer uses non-Steam RakNet");
        try (var server = server("server", firstKey, secondKey, true, "11416,6876,0");
             var ingress = awaitIngress(server)) {
            for (String username : List.of("fixtureanchor", "fixtureobserver")) {
                server.command("adduser " + username + " " + password);
                server.await("User " + username + " created", SESSION);
            }
            try (var anchor = ordinaryBot("door-anchor", "stream-world", 45, "fixtureanchor")) {
                anchor.await("NPC_EVENT WORLD_READY ", SESSION);
                Files.writeString(serverMods.resolve("fixture/42/route-door.txt"), "stage\n");
                server.command("reloadlua NpcCompanionRouteDoors.lua");
                server.await("NPC_FIXTURE_ROUTE_DOORS_READY", SESSION);
            }
            try (var observer = ordinaryBot("door-observer", "stream-world", 240)) {
                observer.await("NPC_EVENT WORLD_READY ", SESSION);
                try (var host = bot("alife-door", firstKey, "engine", 45, LOOPBACK, "alife")) {
                    String id = host.awaitEventLine(ACTOR_ADMITTED, SESSION).split(" ")[2];
                    host.await("NPC_EVENT ALIFE_STATE movement patrol", SESSION);
                    String queued = "NPC_EVENT ALIFE_DOOR_QUEUED ";
                    String[] fields = host.awaitEventLine(queued, SESSION).substring(queued.length()).split(" ", 2);
                    String operation = fields[0], door = fields[1];
                    String opened = "NPC_COMPANION_DOOR_APPLIED actor=" + id + " door=" + door + " open=true";
                    String completed = "NPC_EVENT ALIFE_DOOR_COMPLETED " + operation;
                    server.await(opened, SESSION);
                    observer.await("NPC_EVENT DOOR_SYNCED " + door + " true", SESSION);
                    host.await(completed + "\n", SESSION);
                    host.await("NPC_EVENT ALIFE_MOVE_FINISHED SUCCEEDED", SESSION);
                    assertEquals(0, host.exit(SESSION));
                    var trace = Files.readAllLines(run.resolve("alife-door.log"));
                    int running = trace.indexOf("NPC_EVENT ALIFE_DOOR_RUNNING " + operation);
                    int confirmation = trace.indexOf(completed);
                    assertTrue(running >= 0 && confirmation > running);
                    String accepted = "NPC_EVENT COMPANION_MOVEMENT_ACCEPTED " + id + " ";
                    assertTrue(trace.subList(running, confirmation).stream().noneMatch(line -> line.startsWith(accepted)));
                    assertTrue(trace.subList(confirmation + 1, trace.size()).stream().anyMatch(line -> line.startsWith(accepted)));
                    assertEquals(1, Files.readAllLines(run.resolve("server.log")).stream().filter(line -> line.contains(opened)).count());
                }
            }
            server.command("quit");
            assertEquals(0, server.exit(SESSION));
        }
    }

    @Test
    void bundledALifeAcceptsLocalOrdersAndRestoresProfileAndAnchor() throws Exception {
        orderFixture = true;
        prepare();
        org.junit.jupiter.api.Assumptions.assumeFalse(steam, "The follow leader uses non-Steam RakNet");
        try (var server = server("server", firstKey, secondKey, true, "11416,6874,0");
             var ingress = awaitIngress(server)) {
            server.command("adduser fixtureleader " + password);
            server.await("User fixtureleader created", SESSION);
            String ready = "NPC_EVENT ALIFE_CONTROL_READY ";
            String applied = "NPC_EVENT ALIFE_CONTROL_APPLIED ";
            String status = "NPC_EVENT ALIFE_CONTROL_STATUS ";
            String firstGeneration;
            try (var host = bot("ordered", firstKey, "engine", 180, LOOPBACK, "alife")) {
                firstGeneration = host.awaitEventLine(ready, SESSION).substring(ready.length());
                host.await("NPC_EVENT ALIFE_STATE movement patrol", SESSION);
                host.await("NPC_EVENT ALIFE_GAIT_ACCEPTED ", SESSION);
                host.command("hold");
                host.await(applied + firstGeneration + " hold", SESSION);
                host.await("NPC_EVENT ALIFE_STATE idle hold_position", SESSION);
                host.await(" IDLE 0.0", SESSION);
                host.command("profile manhunt");
                host.await("NPC_EVENT ALIFE_CONTROL_REJECTED invalid_command", SESSION);
                host.command("patrol 11419,6878,0");
                host.await(applied + firstGeneration + " patrol", SESSION);
                host.awaitCount("NPC_EVENT ALIFE_STATE movement patrol", 2, SESSION);
                host.command("status");
                host.await(status + firstGeneration + " profile=patrol order=patrol active=patrol module=orders", SESSION);
                host.command("profile roam");
                host.await(applied + firstGeneration + " profile", SESSION);
                host.command("resume");
                host.await(applied + firstGeneration + " resume", SESSION);
                host.command("status");
                host.await(status + firstGeneration + " profile=roam order=resume active=auto", SESSION);
                host.command("hold");
                host.awaitCount(applied + firstGeneration + " hold", 2, SESSION);
                host.abort();
            }
            server.await("NPC_COMPANION_ACTOR_RELEASED keyId=fixture-one", SESSION);
            try (var host = bot("restored-orders", firstKey, "engine", 180, LOOPBACK, "alife")) {
                String generation = host.awaitEventLine(ready, SESSION).substring(ready.length());
                assertNotEquals(firstGeneration, generation);
                host.await(status + generation + " profile=roam order=hold active=hold", SESSION);
                assertTrue(host.has("anchor=11419,6878,0"));
                host.await("NPC_EVENT ALIFE_STATE idle hold_position", SESSION);
                host.command("follow fixtureleader");
                host.await(applied + generation + " follow", SESSION);
                try (var leader = ordinaryBot("follow-leader", "join", 120, "fixtureleader")) {
                    leader.awaitAdmission(SESSION);
                    host.await("NPC_EVENT ALIFE_STATE movement follow", SESSION);
                    host.command("status");
                    host.await(status + generation + " profile=roam order=follow active=follow module=orders", SESSION);
                    host.await("NPC_EVENT COMPANION_MOVEMENT_ACCEPTED ", SESSION);
                    leader.abort();
                }
                host.awaitCount("NPC_EVENT ALIFE_STATE idle hold_position", 2, SESSION);
                host.command("status");
                host.await(status + generation + " profile=roam order=follow active=hold", SESSION);
                host.abort();
            }
            server.command("quit");
            assertEquals(0, server.exit(SESSION));
        }
    }

    @Test
    void bundledALifeSneakIsPresentedToOrdinaryObserver() throws Exception {
        gaitFixture = true;
        prepare();
        org.junit.jupiter.api.Assumptions.assumeFalse(steam, "The gait observer uses non-Steam RakNet");
        try (var server = server("server", firstKey, secondKey, true, "11416,6876,0");
             var ingress = awaitIngress(server)) {
            server.command("adduser fixtureobserver " + password);
            server.await("User fixtureobserver created", SESSION);
            try (var observer = ordinaryBot("gait-observer", "join", 240)) {
                observer.awaitAdmission(SESSION);
                // The upstream stealth roll for NPC-fixture-two selects sneak in its first patrol slot.
                try (var host = bot("alife-sneak", secondKey, "engine", 22, LOOPBACK, "alife")) {
                    String id = host.awaitEventLine(ACTOR_ADMITTED, SESSION).split(" ")[2];
                    host.await("NPC_EVENT ALIFE_STATE movement patrol", SESSION);
                    host.await("NPC_EVENT ALIFE_GAIT_ACCEPTED " + id + " SNEAK ", SESSION);
                    observer.await("gait=SNEAK", SESSION);
                    assertTrue(Files.readAllLines(run.resolve("gait-observer.log")).stream().anyMatch(line ->
                            line.startsWith("NPC_EVENT PLAYER_PREDICTION_OBSERVED " + id + " ") && line.endsWith(" gait=SNEAK")));
                    host.await("NPC_EVENT ALIFE_GAIT_ACCEPTED " + id + " IDLE ", SESSION);
                    assertEquals(0, host.exit(SESSION));
                }
            }
            server.command("quit");
            assertEquals(0, server.exit(SESSION));
        }
    }

    @Test
    void bundledALifeRetreatsFromADelegatedZombie() throws Exception {
        threatFixture = true;
        prepare();
        try (var server = server("server", firstKey, secondKey, true, "11416,6876,0");
             var ingress = awaitIngress(server);
             var host = bot("alife-threat", firstKey, "engine", 45, LOOPBACK, "alife")) {
            String id = host.awaitEventLine(ACTOR_ADMITTED, SESSION).split(" ")[2];
            host.await("NPC_EVENT ALIFE_STATE movement patrol", SESSION);
            host.await("NPC_EVENT ALIFE_GAIT_ACCEPTED " + id + " WALK ", SESSION);
            String accepted = "NPC_EVENT COMPANION_MOVEMENT_ACCEPTED " + id + " ";
            String[] position = host.awaitEventLine(accepted, SESSION).substring(accepted.length()).split(" ");
            Path trigger = serverMods.resolve("fixture/42/alife-threat.txt");
            Files.writeString(trigger, id + " " + position[0] + " " + position[1] + " " + position[2] + "\n");
            server.command("reloadlua NpcCompanionThreat.lua");
            String spawned = "NPC_FIXTURE_ZOMBIE_SPAWNED ";
            String[] zombie = server.awaitEventLine(spawned, SESSION).substring(spawned.length()).split(" ");
            server.await("NPC_COMPANION_ZOMBIE_GRANTED actor=" + id + " zombie=" + zombie[0] + " ", SESSION);
            host.await("NPC_EVENT ALIFE_CONTACT z:" + zombie[0] + ":", SESSION);
            host.await("NPC_EVENT ALIFE_MOVE_CANCELLED movement patrol", SESSION);
            host.await("NPC_EVENT ALIFE_STATE retreat ", SESSION);
            Path logPath = run.resolve("alife-threat.log");
            assertAcceptedRetreatStep(logPath, accepted, Double.parseDouble(zombie[1]), Double.parseDouble(zombie[2]));
            Files.writeString(trigger, "remove\n");
            server.command("reloadlua NpcCompanionThreat.lua");
            server.await("NPC_FIXTURE_ZOMBIE_REMOVED " + zombie[0], SESSION);
            host.await("NPC_EVENT ALIFE_CONTACT_CLEARED z:" + zombie[0] + ":", SESSION);
            host.awaitCount("NPC_EVENT ALIFE_STATE movement patrol", 2, SESSION);
            assertEquals(0, host.exit(SESSION));
            String log = Files.readString(logPath);
            String decisionLog = log.substring(log.indexOf("NPC_EVENT ALIFE_READY"));
            assertFalse(decisionLog.contains("KahluaThread.luaMainloop> Exception thrown"));
            assertTrue(log.lines().anyMatch(line -> line.startsWith("NPC_EVENT ALIFE_CONTACT z:" + zombie[0] + ":")
                    && line.endsWith(" LEASE_ZOMBIE")), "Lua must see the fixture zombie as delegated");
            server.command("quit");
            assertEquals(0, server.exit(SESSION));
        }
    }

    private static void assertAcceptedRetreatStep(Path log, String accepted, double zx, double zy) throws Exception {
        long deadline = System.nanoTime() + Duration.ofSeconds(10).toNanos();
        while (System.nanoTime() < deadline) {
            String trace = Files.readString(log);
            String retreat = trace.substring(trace.indexOf("NPC_EVENT ALIFE_STATE retreat "));
            var steps = retreat.lines().filter(line -> line.startsWith(accepted))
                    .map(line -> line.substring(accepted.length()).split(" ")).toList();
            if (steps.size() >= 2) {
                var first = steps.getFirst();
                double start = Math.hypot(Double.parseDouble(first[0]) - zx, Double.parseDouble(first[1]) - zy);
                if (steps.stream().anyMatch(move -> Float.parseFloat(move[3]) > Wire.Gait.WALK.speedLimit()
                        && Math.hypot(Double.parseDouble(move[0]) - zx, Double.parseDouble(move[1]) - zy) > start + 0.35)) return;
            }
            Thread.sleep(100);
        }
        fail("The server did not accept a retreat step faster than walking and away from the fixture zombie");
    }

    @Test
    void bundledALifeFacesAndReceivesNativeZombieDamageDuringBlockedEscape() throws Exception {
        threatFixture = true;
        prepare();
        try (var server = server("server", firstKey, secondKey, "11423,6874,0", "11416,6876,0");
             var ingress = awaitIngress(server)) {
            ingress.blockMovement(true);
            try (var host = bot("alife-attack", firstKey, "engine", 120, LOOPBACK, "alife")) {
                String[] admission = host.awaitEventLine(ACTOR_ADMITTED, SESSION).split(" ");
                String id = admission[2];
                host.await("NPC_EVENT COMPANION_MOVEMENT_CORRECTED", SESSION);
                Path trigger = serverMods.resolve("fixture/42/alife-threat.txt");
                Files.writeString(trigger, id + " " + admission[4] + " " + admission[5] + " " + admission[6] + " attack\n");
                server.command("reloadlua NpcCompanionThreat.lua");
                String zombie = server.awaitEventLine("NPC_FIXTURE_ZOMBIE_SPAWNED ", SESSION).split(" ")[1];
                server.await("NPC_COMPANION_ZOMBIE_GRANTED actor=" + id + " zombie=" + zombie + " ", SESSION);
                host.await("NPC_EVENT ZOMBIE_SIMULATED " + zombie, SESSION);
                host.await("NPC_EVENT ALIFE_STATE recovering", SESSION);
                host.await("NPC_EVENT ALIFE_FACE_CONFIRMED", SESSION);
                Files.writeString(trigger, "wake\n");
                server.command("reloadlua NpcCompanionThreat.lua");
                server.await("reason=targeted_contact", SESSION);
                host.await("NPC_EVENT ZOMBIE_RELEASED " + zombie, SESSION);
                host.await("SERVER_ZOMBIE", SESSION);
                server.await("outcome=native_damage=", SESSION);
                Path log = run.resolve("alife-attack.log");
                long deadline = System.nanoTime() + Duration.ofSeconds(15).toNanos();
                while (System.nanoTime() < deadline && !hasObservedWound(log)) Thread.sleep(100);
                assertTrue(hasObservedWound(log), "A-Life must receive the real native wound");
                Files.writeString(trigger, "inspect\n");
                server.command("reloadlua NpcCompanionThreat.lua");
                String[] wound = server.awaitEventLine("NPC_FIXTURE_ZOMBIE_WOUND ", SESSION).split(" ");
                assertEquals(0.375, Double.parseDouble(wound[2]), 0.00001,
                        "Native damage must preserve the companion's existing thirst");
                assertTrue(Integer.parseInt(wound[3]) > 0, "Server must have a wounded native body part");
                Files.writeString(trigger, "remove\n");
                server.command("reloadlua NpcCompanionThreat.lua");
                server.await("NPC_FIXTURE_ZOMBIE_REMOVED " + zombie, SESSION);
                ingress.blockMovement(false);
                host.await("NPC_EVENT ALIFE_CONTACT_CLEARED", SESSION);
                host.await("NPC_EVENT ALIFE_GAIT_ACCEPTED " + id + " WALK ", SESSION);
                String trace = Files.readString(log);
                assertFalse(trace.contains("KahluaThread.luaMainloop> Exception thrown"));
                assertFalse(trace.contains("ALIFE_LUA_PROTECTED_ERROR"));
            }
            server.command("quit");
            assertEquals(0, server.exit(SESSION));
        }
    }

    @Test
    void bundledALifeTreatsAndConsumesThenInterruptsRest() throws Exception {
        prepareActionFixture();
        try (var server = actionServer("server"); var ingress = awaitIngress(server);
             var host = actionHost("alife-care")) {
            bindHeldActor(server, host);
            action(server, "care", "CARE_READY");
            host.await("NPC_EVENT ALIFE_SELF_CARE_RESULT BANDAGE 1 COMPLETED", SESSION);
            action(server, "advance 7", "CLOCK_ADVANCED");
            host.await("NPC_EVENT ALIFE_SELF_CARE_RESULT DRINK 2 COMPLETED", SESSION);
            assertEquals("0.5 true true false", action(server, "inspect-care", "CARE_STATE"),
                    "A timed drink must use exactly one serving and a bandage must be consumed");

            action(server, "food", "FOOD_READY");
            action(server, "advance 7", "CLOCK_ADVANCED");
            host.await("NPC_EVENT ALIFE_SELF_CARE_RESULT EAT 3 COMPLETED", SESSION);
            host.await("NPC_EVENT ALIFE_SELF_CARE_RESULT DRINK 4 COMPLETED", SESSION);
            host.await("NPC_EVENT ALIFE_SELF_CARE_RESULT REST 5 RUNNING", SESSION);
            action(server, "target", "ACTION_TARGET");
            host.await("NPC_EVENT ALIFE_SELF_CARE_RESULT REST 5 CANCELLED", SESSION);
            assertEquals("0.25 true true true", action(server, "inspect-care", "CARE_STATE"));
            assertFalse(host.has("REST 5 COMPLETED"), "The interrupted rest must not apply relief");
            assertHealthyALife(host);
            finishActionServer(server);
        }
    }

    @Test
    void bundledALifeRestoresNeedReliefAfterSaveAndServerRestart() throws Exception {
        fixturePostgres = System.getenv("NPC_IT_ISOLATED_POSTGRES_URL");
        org.junit.jupiter.api.Assumptions.assumeTrue(fixturePostgres != null,
                "An isolated PostgreSQL companion_fixture database is required");
        if (!fixturePostgres.matches("jdbc:postgresql://127\\.0\\.0\\.1:[0-9]+/companion_fixture(?:\\?.*)?")) {
            throw new IllegalArgumentException("Use an isolated loopback companion_fixture database");
        }
        prepareActionFixture();
        double thirstAfterDrink;
        try (var server = actionServer("cycle-server"); var ingress = awaitIngress(server)) {
            server.command("adduser " + fixtureUsername + " " + password);
            server.await("User " + fixtureUsername + " created", SESSION);
            try (var host = actionHost("alife-needs")) {
                bindHeldActor(server, host);
                double before = need(action(server, "inspect-needs", "NEEDS"), 1);
                assertTrue(before < 50, "The companion must start below the drink threshold");
                action(server, "care", "CARE_READY");
                host.await("NPC_EVENT ALIFE_SELF_CARE_RESULT BANDAGE 1 COMPLETED", SESSION);
                action(server, "advance 7", "CLOCK_ADVANCED");
                host.await("NPC_EVENT ALIFE_SELF_CARE_RESULT DRINK 2 COMPLETED", SESSION);
                thirstAfterDrink = need(action(server, "inspect-needs", "NEEDS"), 1);
                assertEquals(before + 7 * 6.5 - 45, thirstAfterDrink, 2.0);
                host.abort();
                server.await("NPC_COMPANION_ACTOR_RELEASED keyId=fixture-one", SESSION);
            }
            finishActionServer(server);
        }
        try (var server = actionServer("restored-server"); var ingress = awaitIngress(server)) {
            action(server, "advance 24", "CLOCK_ADVANCED");
            try (var host = actionHost("alife-needs-restored")) {
                bindHeldActor(server, host);
                assertEquals(thirstAfterDrink, need(action(server, "inspect-needs", "NEEDS"), 1), 2.0,
                        "A fresh lease must restore relief without charging the day the actor was absent");
                assertFalse(host.has("NPC_EVENT ALIFE_SELF_CARE_RESULT DRINK"));
                assertHealthyALife(host);
            }
            finishActionServer(server);
        }
    }

    @Test
    void bundledALifeLandsOneMeleeHitAndRelaysTheAttack() throws Exception {
        prepareActionFixture();
        try (var server = actionServer("server"); var ingress = awaitIngress(server);
             var observer = actionObserver(server); var host = actionHost("alife-melee")) {
            observer.awaitAdmission(SESSION);
            String id = bindHeldActor(server, host);
            String distant = action(server, "target", "ACTION_TARGET").split(" ")[0];
            host.await("NPC_EVENT ALIFE_CONTACT z:" + distant + ":", SESSION);
            action(server, "remove-target", "ACTION_TARGET_REMOVED");
            host.await("NPC_EVENT ALIFE_CONTACT_CLEARED z:" + distant + ":", SESSION);
            assertFalse(host.has("NPC_EVENT ALIFE_MELEE_ACCEPTED"), "An out-of-range zombie must not be hit");

            action(server, "melee", "ACTION_TARGET");
            host.await("NPC_EVENT ALIFE_MELEE_ACCEPTED 1", SESSION);
            String[] damage = server.awaitEventLine("NPC_FIXTURE_MELEE_DAMAGE ", SESSION).split(" ");
            assertTrue(Double.parseDouble(damage[2]) < Double.parseDouble(damage[1]));
            observer.await("NPC_EVENT PLAYER_ATTACK_OBSERVED " + id, SESSION);
            host.awaitCount("NPC_EVENT ALIFE_CONTACT_CLEARED ", 2, SESSION);
            assertFalse(host.has("NPC_EVENT ALIFE_MELEE_ACCEPTED 2"), "Removing the target must stop further strikes");
            assertHealthyALife(host);
            finishActionServer(server);
        }
    }

    @Test
    void bundledALifeSwitchesShovesRetargetsAndRetreats() throws Exception {
        prepareActionFixture();
        String name = "alife-advanced-melee";
        try (var server = actionServer("server"); var ingress = awaitIngress(server);
             var host = actionHost(name)) {
            String actor = bindHeldActor(server, host);
            action(server, "equip loaded", "FIREARM_READY");
            String first = action(server, "advanced-melee-stage", "ADVANCED_READY");
            order(host, "resume", 1);

            server.await("NPC_COMPANION_MELEE_PICKUP actor=" + actor + " item=Base.Crowbar", SESSION);
            host.await("NPC_EVENT ALIFE_OUTDOOR_RESULT melee_equip equipped actor=" + actor, SESSION);
            server.await("NPC_FIXTURE_ADVANCED_SWITCH Base.Crowbar", SESSION);
            String shove = host.awaitEventLine("NPC_EVENT ALIFE_SHOVE_ACCEPTED ", SESSION);
            assertTrue(shove.endsWith("target=" + first), shove);
            String stagger = server.awaitEventLine("NPC_FIXTURE_ADVANCED_STAGGER " + first + " ", SESSION);
            assertEquals(10.0, Double.parseDouble(stagger.split(" ")[3]), .001,
                    "A shove must stagger the native zombie without reducing its health");
            String footwork = "NPC_EVENT ALIFE_STATE combat melee_footwork actor=" + actor;
            host.await(footwork, SESSION);
            String[] replacement = server.awaitEventLine("NPC_FIXTURE_ADVANCED_REPLACEMENT ", SESSION).split(" ");
            String second = replacement[2];
            assertNotEquals(first, second);
            assertTrue(Double.parseDouble(replacement[3]) >= .65,
                    "The native actor must step back before the replacement joins");

            String retarget = "NPC_EVENT ALIFE_MELEE_RETARGET " + first + " " + second;
            host.await(retarget, SESSION);
            var trace = run.resolve(name + ".log");
            var duel = awaitRosterTrace(trace, lines -> lines.stream().anyMatch(line ->
                    line.startsWith("NPC_EVENT ALIFE_MELEE_ACCEPTED ") && line.endsWith("target=" + second)),
                    "the server to accept a strike against the replacement");
            assertTrue(duel.indexOf(shove) < duel.indexOf(footwork) && duel.indexOf(footwork) < duel.indexOf(retarget),
                    "Shove, footwork and retarget must occur in order");

            int crowdStart = duel.size();
            String[] crowd = action(server, "advanced-melee-crowd", "ADVANCED_CROWD").split(" ");
            for (String zombie : crowd) host.await("NPC_EVENT ALIFE_CONTACT " + zombie + " ", SESSION);
            String retreat = "NPC_EVENT ALIFE_STATE retreat retreat actor=" + actor;
            awaitRosterTrace(trace, lines -> {
                if (lines.size() <= crowdStart) return false;
                int nextRetreat = lines.subList(crowdStart, lines.size()).indexOf(retreat);
                return nextRetreat >= 0 && movingAfter(lines, actor, crowdStart + nextRetreat);
            }, "the companion to retreat with server-accepted movement after the crowd arrives");
            assertHealthyALife(host);
            finishActionServer(server);
        }
    }

    @Test
    void bundledALifeSettlesFirearmResultsReloadAndAimCleanup() throws Exception {
        prepareActionFixture();
        try (var server = actionServer("server"); var ingress = stationaryActionIngress(server);
             var observer = actionObserver(server); var host = actionHost("alife-firearm")) {
            observer.awaitAdmission(SESSION);
            String id = bindHeldActor(server, host);
            action(server, "equip loaded", "FIREARM_READY");
            host.await("NPC_EVENT ALIFE_FIREARM_EQUIPMENT 0 true ", SESSION);
            awaitServerOwnedTarget(server, host);
            order(host, "resume", 1);

            host.await("NPC_EVENT ALIFE_FIREARM_RESULT AIM 1 RESOLVED", SESSION);
            observer.await("NPC_EVENT PLAYER_POSE_OBSERVED " + id + " AIM Enter", SESSION);
            String shot = host.awaitEventLine("NPC_EVENT ALIFE_FIREARM_RESULT FIRE 2 ", SESSION);
            assertTrue(shot.endsWith(" HIT") || shot.endsWith(" MISS"), shot);
            observer.await("NPC_EVENT PLAYER_ATTACK_OBSERVED " + id, SESSION);
            host.await("NPC_EVENT ALIFE_FIREARM_EQUIPMENT 0 false ", SESSION);
            String[] spent = action(server, "inspect-firearm", "FIREARM_STATE").split(" ");
            assertEquals("0", spent[0]);
            assertEquals("false", spent[1]);
            assertEquals(shot.endsWith(" HIT"), Double.parseDouble(spent[4]) < 10.0);
            action(server, "remove-target", "ACTION_TARGET_REMOVED");
            observer.await("NPC_EVENT PLAYER_POSE_OBSERVED " + id + " AIM Exit", SESSION);
            order(host, "hold", 2);

            restock(server, host);
            awaitServerOwnedTarget(server, host);
            order(host, "resume", 2);
            host.awaitCount("NPC_EVENT ALIFE_FIREARM_RELOAD_PENDING ", 1, SESSION);
            observer.await("NPC_EVENT PLAYER_POSE_OBSERVED " + id + " ACTION Enter", SESSION);
            order(host, "hold", 3);
            assertTrue(host.awaitEventLine("NPC_EVENT ALIFE_FIREARM_RESULT CANCEL_RELOAD ", SESSION)
                    .endsWith(" CANCELLED"));
            observer.await("NPC_EVENT PLAYER_POSE_OBSERVED " + id + " ACTION Exit", SESSION);
            assertTrue(action(server, "inspect-firearm", "FIREARM_STATE").startsWith("0 false true "));

            order(host, "resume", 3);
            host.awaitCount("NPC_EVENT ALIFE_FIREARM_RELOAD_PENDING ", 2, SESSION);
            String reload = host.awaitEventLine("NPC_EVENT ALIFE_FIREARM_RESULT RELOAD ", SESSION);
            assertTrue(reload.endsWith(" RESOLVED"), reload);
            host.await("NPC_EVENT ALIFE_FIREARM_EQUIPMENT 2 true ", SESSION);
            observer.awaitCount("NPC_EVENT PLAYER_POSE_OBSERVED " + id + " ACTION Exit", 2, SESSION);
            order(host, "hold", 4);
            assertEquals(1, countEvents("alife-firearm", "NPC_EVENT ALIFE_FIREARM_RESULT RELOAD "));
            assertEquals("false", action(server, "inspect-firearm", "FIREARM_STATE").split(" ")[2],
                    "The server must remove the source magazine when the reload commits");

            restock(server, host);
            order(host, "resume", 4);
            host.awaitCount("NPC_EVENT ALIFE_FIREARM_RELOAD_PENDING ", 3, SESSION);
            assertHealthyALife(host);
            host.abort();
            server.await("NPC_COMPANION_ACTOR_RELEASED keyId=fixture-one", SESSION);
            assertTrue(action(server, "inspect-firearm", "FIREARM_STATE").startsWith("0 false true "),
                    "An abandoned reload must leave the source magazine and empty weapon intact");
            finishActionServer(server);
        }
    }

    private void prepareActionFixture() throws Exception {
        alifeActionsFixture = true;
        prepare();
        org.junit.jupiter.api.Assumptions.assumeFalse(steam, "A-Life action fixtures use non-Steam RakNet");
    }

    @Test
    void bundledALifeWaitsForOwnedWeaponEquipObservationBeforeAiming() throws Exception {
        prepareActionFixture();
        try (var server = actionServer("server"); var ingress = stationaryActionIngress(server);
             var observer = actionObserver(server)) {
            observer.awaitAdmission(SESSION);
            ingress.withholdFirearm(true);
            try (var host = actionHost("alife-equip")) {
                String id = bindHeldActor(server, host);
                String weaponId = action(server, "stash-firearm loaded", "FIREARM_READY").split(" ")[0];
                String before = action(server, "inspect-equip", "EQUIP_STATE");
                assertFalse(before.startsWith(weaponId + " "), "The fixture starts with the weapon in inventory");
                awaitServerOwnedTarget(server, host);
                order(host, "resume", 1);

                host.await("NPC_EVENT ALIFE_FIREARM_RESULT EQUIP 1 RESOLVED", SESSION);
                assertTrue(ingress.awaitWithheldEquipment(SESSION), "The host must receive fresh masked observations");
                assertEquals(weaponId + " true true", action(server, "inspect-equip", "EQUIP_STATE"));
                assertFalse(host.has("NPC_EVENT ALIFE_FIREARM_QUEUED AIM"));
                assertFalse(host.has("NPC_EVENT ALIFE_FIREARM_QUEUED FIRE"));
                assertFalse(host.has("NPC_EVENT ALIFE_FIREARM_QUEUED RELOAD"));
                assertFalse(observer.has("NPC_EVENT PLAYER_ATTACK_OBSERVED " + id));

                ingress.withholdFirearm(false);
                host.await("NPC_EVENT ALIFE_FIREARM_RESULT AIM 2 RESOLVED", SESSION);
                observer.await("NPC_EVENT PLAYER_POSE_OBSERVED " + id + " AIM Enter", SESSION);
                observer.await("NPC_EVENT PLAYER_ATTACK_OBSERVED " + id, SESSION);
                var trace = Files.readAllLines(run.resolve("alife-equip.log"));
                int observation = trace.stream().filter(line -> line.contains("ALIFE_FIREARM_EQUIPMENT ")
                        && line.endsWith(" weapon=" + weaponId)).findFirst().map(trace::indexOf).orElse(-1);
                int aim = trace.stream().filter(line -> line.contains("ALIFE_FIREARM_QUEUED AIM 2"))
                        .findFirst().map(trace::indexOf).orElse(-1);
                assertTrue(observation >= 0 && aim > observation, "AIM must follow observation of the exact weapon ID");
                assertEquals(1, countEvents("alife-equip", "NPC_EVENT ALIFE_FIREARM_RESULT EQUIP "));
                assertHealthyALife(host);
            }
            finishActionServer(server);
        }
    }

    private Child actionServer(String name) throws Exception {
        actionServerLog = name;
        return server(name, firstKey, secondKey, "11423,6874,0", "11370,6874,0");
    }

    @Test
    void bundledALifeDrivesAndExitsWithTwoSlotsOnOneConnection() throws Exception {
        companionSlots = 2;
        prepareActionFixture();
        String name = "alife-vehicle";
        try (var server = server("server", firstKey, secondKey, "11415,6878,0", "11416,6876,0");
             var ingress = awaitIngress(server); var host = actionHost(name)) {
            actionServerLog = "server";
            host.await("NPC_EVENT COMPANION_ROSTER_READY 2", SESSION);
            var trace = run.resolve(name + ".log");
            var actors = Files.readAllLines(trace).stream().filter(line -> line.startsWith(ACTOR_ADMITTED))
                    .map(line -> line.substring(ACTOR_ADMITTED.length()).split(" ")).toList();
            assertEquals(2, actors.size());
            var driver = actors.get(0);
            var passenger = actors.get(1);
            assertEquals("slot=0", driver[5]);
            assertEquals("slot=1", passenger[5]);
            assertNotEquals(driver[0], passenger[0]);

            host.command("slot 0 hold");
            host.command("slot 1 hold");
            host.await("NPC_EVENT ALIFE_STATE idle hold_position actor=" + driver[0], SESSION);
            host.await("NPC_EVENT ALIFE_STATE idle hold_position actor=" + passenger[0], SESSION);
            String[] route = action(server, "vehicle-setup " + vehicleFixtureActor(driver) + " "
                    + vehicleFixtureActor(passenger), "VEHICLE_READY").split(" ");

            vehicleRoutine(host, 0, driver[0], "vehicle_enter", route[0], "boarded");
            vehicleRoutine(host, 1, passenger[0], "vehicle_passenger", route[0], "boarded");
            String boarded = action(server, "vehicle-state BOARDED", "VEHICLE_BOARDED");
            assertTrue(boarded.startsWith("true true false false "), boarded);

            vehicleRoutine(host, 1, passenger[0], "vehicle_drive", route[1], "failed");
            vehicleRoutine(host, 0, driver[0], "vehicle_drive", route[1], "arrived");
            String[] stopped = action(server, "vehicle-state STOPPED", "VEHICLE_STOPPED").split(" ");
            assertEquals(List.of("true", "true", "false", "false"), List.of(stopped).subList(0, 4));
            assertTrue(Double.parseDouble(stopped[4]) >= 3, "The native vehicle must travel at least three tiles");
            assertTrue(Double.parseDouble(stopped[5]) < 1, "The vehicle must stop before exit");
            assertEquals("true", stopped[6], "Both bodies must have moved with the car");

            vehicleRoutine(host, 0, driver[0], "vehicle_exit", stopped[7], "exited");
            vehicleRoutine(host, 1, passenger[0], "vehicle_exit", stopped[7], "exited");
            String exited = action(server, "vehicle-state EXITED", "VEHICLE_EXITED");
            assertTrue(exited.startsWith("false false true true "), exited);
            assertEquals(2, countEvents(name, ACTOR_ADMITTED));
            assertHealthyALife(host);
            host.abort();
            server.awaitCount("NPC_COMPANION_ACTOR_RELEASED ", 2, SESSION);
            finishActionServer(server);
        }
    }

    private static String vehicleFixtureActor(String[] admission) {
        return String.join(" ", admission[0], admission[2], admission[3], admission[4]);
    }

    private static void vehicleRoutine(Child host, int slot, String actor, String routine, String anchor, String result)
            throws Exception {
        host.command("slot " + slot + " routine " + routine + " " + anchor);
        host.await("NPC_EVENT ALIFE_OUTDOOR_RESULT " + routine + " " + result + " actor=" + actor, SESSION);
    }

    @Test
    void bundledALifeBoardsOneWindowWithOwnedMaterials() throws Exception {
        prepareActionFixture();
        try (var server = actionServer("server"); var ingress = awaitIngress(server);
             var host = actionHost("alife-fortify")) {
            bindHeldActor(server, host);
            String anchor = action(server, "fortify-setup", "FORTIFY_READY");
            host.command("routine fortify " + anchor);
            host.await("NPC_EVENT ALIFE_OUTDOOR_RESULT fortify failed", SESSION);
            assertEquals("0 true true false true", action(server, "fortify-state", "FORTIFY_STATE"));

            action(server, "fortify-stock", "FORTIFY_STOCKED");
            host.command("routine fortify " + anchor);
            host.await("NPC_EVENT ALIFE_OUTDOOR_RESULT fortify built", SESSION);
            assertEquals("1 false false false true", action(server, "fortify-state", "FORTIFY_STATE"));
            assertHealthyALife(host);
            host.abort();
            server.await("NPC_COMPANION_ACTOR_RELEASED keyId=fixture-one", SESSION);
            finishActionServer(server);
        }
    }

    @Test
    void bundledALifeObservesContainerContentsChangeAtTheSameIdentity() throws Exception {
        prepareActionFixture();
        try (var server = actionServer("server"); var ingress = stationaryActionIngress(server);
             var host = actionHost("alife-nearby-world")) {
            bindHeldActor(server, host);
            String roomId = action(server, "world-stage", "WORLD_READY");
            String original = awaitContainerStatus(host, "", null);
            assertTrue(original.contains(" complete=true "), original);
            String containerId = field(original, "id");
            long before = Long.parseLong(field(original, "revision"));
            if (!roomId.equals("-1")) {
                assertEquals(roomId, field(original, "room"));
                assertTrue(host.has("NPC_EVENT ALIFE_WORLD_ROOM id=" + roomId + " revision="));
            }

            String item = action(server, "world-add", "WORLD_ITEM_ADDED") + ":Base.Bandage";
            String populated = awaitContainerStatus(host, item, null);
            assertEquals(containerId, field(populated, "id"));
            long added = Long.parseLong(field(populated, "revision"));
            assertTrue(added > before, "Adding the item must advance the container revision");
            String unchanged = awaitContainerStatus(host, item, field(populated, "sample"));
            assertEquals(field(populated, "revision"), field(unchanged, "revision"),
                    "Reading an unchanged container must preserve its revision");

            action(server, "world-remove", "WORLD_ITEM_REMOVED");
            String emptied = awaitContainerStatus(host, "", null);
            assertEquals(containerId, field(emptied, "id"));
            assertTrue(Long.parseLong(field(emptied, "revision")) > added,
                    "Returning to the original contents must still advance the revision");
            assertHealthyALife(host);
            finishActionServer(server);
        }
    }

    @Test
    void bundledALifeWalksToAContainerAndUsesTheScavengedBandage() throws Exception {
        prepareActionFixture();
        try (var server = actionServer("server"); var ingress = awaitIngress(server);
             var host = actionHost("alife-scavenge")) {
            bindHeldActor(server, host);
            action(server, "world-stage-scavenge", "WORLD_READY");
            action(server, "world-add", "WORLD_ITEM_ADDED");
            action(server, "scavenge-wound", "SCAVENGE_WOUNDED");
            Path trace = run.resolve("alife-scavenge.log");
            long deadline = System.nanoTime() + Duration.ofSeconds(15).toNanos();
            while (!hasObservedWound(trace) && System.nanoTime() < deadline) Thread.sleep(100);
            assertTrue(hasObservedWound(trace), "The host must observe the wound before the scavenging run");
            assertEquals("3 false false", action(server, "scavenge-state", "SCAVENGE_STATE"));
            order(host, "resume", 1);
            host.await("NPC_EVENT ALIFE_CONTAINER_RESULT TAKE 1 APPLIED", SESSION);
            host.await("NPC_EVENT ALIFE_SELF_CARE_RESULT BANDAGE 1 COMPLETED", SESSION);
            String[] state = action(server, "scavenge-state", "SCAVENGE_STATE").split(" ");
            assertEquals("true", state[1], "The native wound must be bandaged");
            assertEquals("true", state[2], "The source must no longer contain the original item");
            assertEquals(1, countEvents("alife-scavenge", "NPC_EVENT ALIFE_CONTAINER_RESULT TAKE "));
            assertHealthyALife(host);
            finishActionServer(server);
        }
    }

    @Test
    void bundledALifeExploresAnotherRoomAndTakesNeededSupplies() throws Exception {
        prepareActionFixture();
        try (var server = actionServer("server"); var ingress = awaitIngress(server);
             var host = actionHost("alife-room-exploration")) {
            bindHeldActor(server, host);
            String[] stage = action(server, "explore-stage", "EXPLORE_READY").split(" ");
            assertNotEquals(stage[0], stage[1], "Supplies must be in a different room");
            action(server, "explore-stock", "EXPLORE_STOCKED");
            action(server, "scavenge-wound", "SCAVENGE_WOUNDED");
            Path trace = run.resolve("alife-room-exploration.log");
            long deadline = System.nanoTime() + Duration.ofSeconds(15).toNanos();
            while (!hasObservedWound(trace) && System.nanoTime() < deadline) Thread.sleep(100);
            assertTrue(hasObservedWound(trace), "The host must observe the need before exploration");
            order(host, "resume", 1);
            host.await("NPC_EVENT ALIFE_CONTAINER_RESULT TAKE 1 APPLIED", SESSION);
            host.await("NPC_EVENT ALIFE_SELF_CARE_RESULT BANDAGE 1 COMPLETED", SESSION);
            String[] state = action(server, "explore-state", "EXPLORE_STATE").split(" ");
            assertEquals("true", state[2], "The original supply must leave its source");
            assertEquals(stage[1], state[3], "The source must remain in the destination room");
            assertTrue(!stage[2].equals(state[4]) || !stage[3].equals(state[5]),
                    "The companion must move from its starting square");
            assertEquals(1, countEvents("alife-room-exploration", "NPC_EVENT ALIFE_CONTAINER_RESULT TAKE "));
            assertHealthyALife(host);
            finishActionServer(server);
        }
    }

    @Test
    void bundledALifeInvestigatesNativeWorldSound() throws Exception {
        prepareActionFixture();
        try (var server = actionServer("server"); var ingress = awaitIngress(server);
             var host = actionHost("alife-sound-clue")) {
            bindHeldActor(server, host);
            action(server, "knowledge-sound", "KNOWLEDGE_SOUND");
            awaitKnowledgeStatus(host, "alife-sound-clue", line -> line.contains("kind=sound"));
            order(host, "resume", 1);
            awaitKnowledgeStatus(host, "alife-sound-clue", line ->
                    line.contains("soundLeads=") && Double.parseDouble(field(line, "soundLeads")) >= 1);
            host.await("NPC_EVENT ALIFE_MOVE_STARTED", SESSION);
            assertHealthyALife(host);
            finishActionServer(server);
        }
    }

    @Test
    void bundledALifeSearchesRoomsOfAnObservedBuilding() throws Exception {
        prepareActionFixture();
        try (var server = actionServer("server"); var ingress = awaitIngress(server);
             var host = actionHost("alife-building-clue")) {
            bindHeldActor(server, host);
            String building = action(server, "knowledge-building", "KNOWLEDGE_BUILDING");
            awaitKnowledgeStatus(host, "alife-building-clue",
                    line -> line.contains("ALIFE_WORLD_BUILDING id=" + building + " "));
            order(host, "resume", 1);
            awaitKnowledgeStatus(host, "alife-building-clue", line ->
                    line.contains("clueSearches=") && Double.parseDouble(field(line, "clueSearches")) >= 1
                            && Double.parseDouble(field(line, "clueRooms")) >= 2);
            assertHealthyALife(host);
            finishActionServer(server);
        }
    }

    private void awaitKnowledgeStatus(Child host, String log, java.util.function.Predicate<String> expected)
            throws Exception {
        String marker = "NPC_EVENT ALIFE_CONTROL_STATUS ";
        long deadline = System.nanoTime() + Duration.ofSeconds(75).toNanos();
        while (System.nanoTime() < deadline) {
            int before = Math.toIntExact(countEvents(log, marker));
            host.command("status");
            host.awaitCount(marker, before + 1, SESSION);
            String status = host.awaitEventLine(marker, SESSION);
            if (expected.test(status)) {
                return;
            }
            // World details are emitted immediately after the status line.
            List<String> lines = Files.readAllLines(run.resolve(log + ".log"));
            for (int index = Math.max(0, lines.size() - 100); index < lines.size(); index++) {
                if (expected.test(lines.get(index))) {
                    return;
                }
            }
            Thread.sleep(250);
        }
        fail("A-Life did not report the expected world knowledge state");
    }

    private String awaitContainerStatus(Child host, String items, String previousSample) throws Exception {
        return awaitContainerStatus(host, line -> line.endsWith(" items=" + items)
                && !field(line, "sample").equals(previousSample));
    }

    @Test
    void bundledALifeScavengesAndDrinksWater() throws Exception {
        verifyScavengedSupply(true);
    }

    @Test
    void bundledALifeScavengesAndEatsFood() throws Exception {
        verifyScavengedSupply(false);
    }

    @Test
    void bundledALifeScavengesEatsAndReturnsToConfiguredHaven() throws Exception {
        prepareActionFixture();
        String name = "alife-autonomous-haven";
        try (var server = actionServer("server"); var ingress = awaitIngress(server)) {
            ingress.recordNeeds();
            try (var host = actionHost(name)) {
                String id = bindHeldActor(server, host);
                String anchor = action(server, "world-stage-autonomous-food", "AUTONOMOUS_HAVEN");
                host.command("haven " + anchor);
                order(host, "haven " + anchor, "haven", 1);
                action(server, "scavenge-stock food", "SCAVENGE_STOCKED");
                action(server, "scavenge-owned-water", "SCAVENGE_STOCKED");
                action(server, "advance 7", "CLOCK_ADVANCED");
                host.await("NPC_EVENT ALIFE_SELF_CARE_RESULT DRINK 1 COMPLETED", SESSION);
                action(server, "advance 5", "CLOCK_ADVANCED");
                awaitScavengeWish(host, name, "food");
                var hungry = ingress.latestNeeds();
                assertNotNull(hungry);
                assertTrue(hungry.hunger() >= 55, "The server must report hunger before the supply trip");
                assertEquals("1 0 -1", action(server, "scavenge-supply-state", "SCAVENGE_SUPPLY"));

                order(host, "resume", 1);
                String take = "NPC_EVENT ALIFE_CONTAINER_RESULT TAKE 1 APPLIED";
                String ate = "NPC_EVENT ALIFE_SELF_CARE_RESULT EAT 2 COMPLETED";
                String returning = "NPC_EVENT ALIFE_STATE movement activity_haven actor=" + id;
                String arrived = "NPC_EVENT ALIFE_STATE idle haven_arrived actor=" + id;
                String idle = "NPC_EVENT ALIFE_STATE idle haven_idle actor=" + id;
                String takenEvent = host.awaitEventLine(take, SESSION);
                host.await(ate, SESSION);
                host.await(returning, SESSION);
                host.await(arrived, SESSION);
                host.await(idle, SESSION);

                var healthy = ingress.latestNeeds();
                assertNotNull(healthy);
                assertTrue(healthy.hunger() < 55 && healthy.hunger() < hungry.hunger(),
                        "The server must report relief before the companion settles at the haven");
                var trace = Files.readAllLines(run.resolve(name + ".log"));
                int tookAt = trace.indexOf(takenEvent), ateAt = trace.indexOf(ate);
                int returnAt = trace.indexOf(returning), arrivalAt = trace.indexOf(arrived);
                int idleAt = trace.indexOf(idle);
                assertTrue(tookAt >= 0 && tookAt < ateAt && ateAt < returnAt && returnAt < arrivalAt && arrivalAt < idleAt,
                        "Expected one food transfer, then eating, return, arrival and haven idle in order");
                var returnLeg = trace.subList(returnAt, arrivalAt);
                assertTrue(movingAfter(returnLeg, id, 0), "The server must accept movement on the return leg");
                var position = lastRosterPosition(returnLeg, id);
                var fields = anchor.split(",");
                assertNotNull(position);
                assertEquals(Integer.parseInt(fields[2]), position.z());
                assertTrue(position.distance(new RosterPosition(Integer.parseInt(fields[0]) + .5,
                        Integer.parseInt(fields[1]) + .5, Integer.parseInt(fields[2]), 0)) <= 2.5,
                        "The accepted return position must be inside the haven radius");
                assertEquals("0 0 -1", action(server, "scavenge-supply-state consumed", "SCAVENGE_SUPPLY_CONSUMED"));
                assertEquals(1, countEvents(name, "NPC_EVENT ALIFE_CONTAINER_RESULT TAKE "));

                long startedRoutes = countEvents(name, "NPC_EVENT ALIFE_MOVE_STARTED ");
                Thread.sleep(2500);
                assertEquals(startedRoutes, countEvents(name, "NPC_EVENT ALIFE_MOVE_STARTED "),
                        "The companion must stay idle across a haven evaluation interval");
                assertHealthyALife(host);
                finishActionServer(server);
            }
        }
    }

    private void verifyScavengedSupply(boolean water) throws Exception {
        prepareActionFixture();
        try (var server = actionServer("server"); var ingress = awaitIngress(server);
             var host = actionHost("alife-scavenge-supply")) {
            bindHeldActor(server, host);
            action(server, "world-stage-scavenge", "WORLD_READY");
            action(server, water ? "scavenge-stock water" : "scavenge-stock food", "SCAVENGE_STOCKED");
            if (!water) action(server, "scavenge-owned-water", "SCAVENGE_STOCKED");
            action(server, "advance 7", "CLOCK_ADVANCED");
            if (!water) {
                host.await("NPC_EVENT ALIFE_SELF_CARE_RESULT DRINK 1 COMPLETED", SESSION);
                action(server, "advance 5", "CLOCK_ADVANCED");
            }
            String wish = water ? "drink" : "food";
            awaitScavengeWish(host, "alife-scavenge-supply", wish);
            assertEquals(water ? "1 0 0.75" : "1 0 -1", action(server, "scavenge-supply-state", "SCAVENGE_SUPPLY"));
            order(host, "resume", 1);
            host.await("NPC_EVENT ALIFE_CONTAINER_RESULT TAKE 1 APPLIED", SESSION);
            host.await("NPC_EVENT ALIFE_SELF_CARE_RESULT " + (water ? "DRINK 1" : "EAT 2") + " COMPLETED", SESSION);
            assertEquals(water ? "0 1 0.5" : "0 0 -1", action(server, "scavenge-supply-state", "SCAVENGE_SUPPLY"));
            assertEquals(1, countEvents("alife-scavenge-supply", "NPC_EVENT ALIFE_CONTAINER_RESULT TAKE "));
            assertHealthyALife(host);
            finishActionServer(server);
        }
    }

    private void awaitScavengeWish(Child host, String name, String wish) throws Exception {
        String marker = "NPC_EVENT ALIFE_CONTROL_STATUS ";
        long deadline = System.nanoTime() + Duration.ofSeconds(15).toNanos();
        while (System.nanoTime() < deadline) {
            int before = Math.toIntExact(countEvents(name, marker));
            host.command("status");
            host.awaitCount(marker, before + 1, SESSION);
            if (host.awaitEventLine(marker, SESSION).contains(" need=" + wish + " ")) return;
            Thread.sleep(100);
        }
        fail("A-Life did not observe the " + wish + " need");
    }

    private String awaitContainerStatus(Child host, java.util.function.Predicate<String> expected) throws Exception {
        String marker = "NPC_EVENT ALIFE_WORLD_CONTAINER type=npc_observation_fixture ";
        String viewMarker = "NPC_EVENT ALIFE_WORLD_VIEW ";
        Path trace = run.resolve("alife-nearby-world.log");
        long deadline = System.nanoTime() + SESSION.toNanos();
        while (System.nanoTime() < deadline) {
            var previous = Files.readAllLines(trace);
            int count = Math.toIntExact(previous.stream().filter(line -> line.contains(viewMarker)).count());
            host.command("status");
            host.awaitCount(viewMarker, count + 1, SESSION);
            var current = Files.readAllLines(trace);
            for (String line : current.subList(previous.size(), current.size())) {
                if (line.startsWith(marker) && expected.test(line)) return line;
            }
            Thread.sleep(100);
        }
        throw new AssertionError("A-Life did not report the expected fixture container state");
    }

    @Test
    void bundledALifeRejectsStaleContainerTransfersAndReplaysWithoutDuplicatingItems() throws Exception {
        prepareActionFixture();
        try (var server = actionServer("server"); var ingress = stationaryActionIngress(server);
             var host = actionHost("alife-container-actions")) {
            bindHeldActor(server, host);
            action(server, "world-stage-unopened", "WORLD_READY");
            String closed = awaitContainerStatus(host, line -> line.contains(" complete=false "));
            String id = field(closed, "id");
            host.command("container open " + id + " " + field(closed, "revision"));
            String opened = host.awaitEventLine("NPC_EVENT ALIFE_CONTAINER_RESULT OPEN 1 APPLIED revision=", SESSION);
            assertTrue(Long.parseLong(field(opened, "revision")) > Long.parseLong(field(closed, "revision")));
            server.await("NPC_FIXTURE_WORLD_LOOT_FILLED ", SESSION);
            host.command("container retry");
            host.awaitCount(opened, 2, SESSION);
            assertEquals(1, countEvents(actionServerLog, "NPC_FIXTURE_WORLD_LOOT_FILLED "));
            awaitContainerStatus(host, line -> line.contains(" complete=true ")
                    && line.contains(":Base.Pencil")
                    && field(line, "revision").equals(field(opened, "revision")));

            String itemId = action(server, "world-add", "WORLD_ITEM_ADDED");
            String advertised = awaitContainerStatus(host, line -> line.contains(itemId + ":Base.Bandage"));
            String staleRevision = field(advertised, "revision");
            String otherId = action(server, "world-add-other", "WORLD_OTHER_ADDED");
            host.command("container take " + id + " " + staleRevision + " " + itemId);
            String stale = host.awaitEventLine("NPC_EVENT ALIFE_CONTAINER_RESULT TAKE 2 STALE revision=", SESSION);
            assertTrue(Long.parseLong(field(stale, "revision")) > Long.parseLong(staleRevision));
            assertEquals("1 0", action(server, "world-transfer-state", "WORLD_TRANSFER_STATE"));

            String refreshed = awaitContainerStatus(host, line -> line.contains(otherId + ":Base.RippedSheets")
                    && field(line, "revision").equals(field(stale, "revision")));
            assertEquals(id, field(refreshed, "id"));
            host.command("container take " + id + " " + field(refreshed, "revision") + " " + itemId);
            String applied = host.awaitEventLine("NPC_EVENT ALIFE_CONTAINER_RESULT TAKE 3 APPLIED revision=", SESSION);
            assertEquals("0 1", action(server, "world-transfer-state", "WORLD_TRANSFER_STATE"));

            host.command("container retry");
            host.awaitCount(applied, 2, SESSION);
            assertEquals("0 1", action(server, "world-transfer-state", "WORLD_TRANSFER_STATE"));
            awaitContainerStatus(host, line -> line.contains(otherId + ":Base.RippedSheets")
                    && !line.contains(itemId + ":Base.Bandage")
                    && field(line, "revision").equals(field(applied, "revision")));
            assertHealthyALife(host);
            finishActionServer(server);
        }
    }

    private static String field(String line, String name) {
        String prefix = name + "=";
        for (String token : line.split(" ")) {
            if (token.startsWith(prefix)) return token.substring(prefix.length());
        }
        throw new AssertionError("Missing " + name + " in " + line);
    }

    private Child actionHost(String name) throws Exception {
        return bot(name, firstKey, "engine", 180, LOOPBACK, "alife");
    }

    private CompanionTestIngress stationaryActionIngress(Child server) throws Exception {
        var ingress = awaitIngress(server);
        ingress.blockMovement(true);
        return ingress;
    }

    private void awaitServerOwnedTarget(Child server, Child host) throws Exception {
        String target = action(server, "target", "ACTION_TARGET").split(" ")[0];
        assertTrue(host.awaitEventLine("NPC_EVENT ALIFE_CONTACT z:" + target + ":", SESSION)
                .endsWith(" SERVER_ZOMBIE"));
    }

    private void restock(Child server, Child host) throws Exception {
        String magazine = action(server, "restock", "FIREARM_RESTOCK");
        host.await("NPC_EVENT ALIFE_FIREARM_EQUIPMENT 0 false " + magazine, SESSION);
    }

    private Child actionObserver(Child server) throws Exception {
        server.command("adduser fixtureobserver " + password);
        server.await("User fixtureobserver created", SESSION);
        // Relevant to companion packets while the east-side targets are beyond the zombie ownership radius.
        return ordinaryBot("action-observer", "join", 180);
    }

    private String bindHeldActor(Child server, Child host) throws Exception {
        String[] actor = host.awaitEventLine(ACTOR_ADMITTED, SESSION).split(" ");
        host.await("NPC_EVENT ALIFE_CONTROL_READY ", SESSION);
        order(host, "hold", 1);
        host.await("NPC_EVENT ALIFE_STATE idle hold_position", SESSION);
        assertEquals(actor[2], action(server, "bind " + actor[2] + " " + actor[4] + " " + actor[5] + " " + actor[6],
                "ACTION_ACTOR"));
        return actor[2];
    }

    private static void order(Child host, String order, int occurrence) throws Exception {
        order(host, order, order, occurrence);
    }

    private static void order(Child host, String command, String eventOrder, int occurrence) throws Exception {
        String generation = host.awaitEventLine("NPC_EVENT ALIFE_CONTROL_READY ", SESSION)
                .substring("NPC_EVENT ALIFE_CONTROL_READY ".length());
        host.command(command);
        host.awaitCount("NPC_EVENT ALIFE_CONTROL_APPLIED " + generation + " " + eventOrder, occurrence, SESSION);
    }

    private String action(Child server, String command, String event) throws Exception {
        String marker = "NPC_FIXTURE_" + event + " ";
        long previous = countEvents(actionServerLog, marker);
        Path trigger = serverMods.resolve("fixture/42/alife-actions.txt");
        Files.writeString(trigger, command + "\n");
        try {
            server.command("reloadlua NpcCompanionActions.lua");
            server.awaitCount(marker, Math.toIntExact(previous + 1), SESSION);
            return server.awaitEventLine(marker, SESSION).substring(marker.length());
        } finally {
            Files.writeString(trigger, "");
        }
    }

    private long countEvents(String child, String marker) throws IOException {
        try (var lines = Files.lines(run.resolve(child + ".log"))) {
            return lines.filter(line -> line.contains(marker)).count();
        }
    }

    private static double need(String fields, int index) { return Double.parseDouble(fields.split(" ")[index]); }

    private static void assertHealthyALife(Child host) throws IOException {
        assertFalse(host.has("ALIFE_LUA_PROTECTED_ERROR"));
        assertFalse(host.has("KahluaThread.luaMainloop> Exception thrown"));
    }

    private static void finishActionServer(Child server) throws Exception {
        server.command("quit");
        assertEquals(0, server.exit(SESSION));
    }

    private static boolean hasObservedWound(Path log) throws IOException {
        return Files.readAllLines(log).stream().filter(line -> line.startsWith("NPC_EVENT ALIFE_VITALS "))
                .map(line -> line.split(" ")).anyMatch(parts -> Double.parseDouble(parts[3]) > 0);
    }

    @Test
    void streamsNewWindowAfterAcceptedChunkCrossing() throws Exception {
        prepare();
        try (var server = server("server", firstKey, secondKey, "11415,6878,0", "11416,6876,0");
             var ingress = awaitIngress(server);
             var host = bot("moving-window", firstKey, "engine", 55)) {
            host.await("NPC_EVENT WORLD_READY chunks=169", Duration.ofSeconds(180));
            host.await("NPC_EVENT WORLD_RECENTERED ", SESSION);
            host.await("NPC_EVENT ENGINE_MOVEMENT_COMPLETE", SESSION);
            assertEquals(0, host.exit(SESSION));

            var events = Files.readAllLines(run.resolve("moving-window.log"));
            String accepted = "NPC_EVENT COMPANION_MOVEMENT_ACCEPTED ";
            var shifts = events.stream().filter(line -> line.startsWith("NPC_EVENT WORLD_RECENTERED ")).toList();
            assertEquals(List.of("NPC_EVENT WORLD_RECENTERED 1426 859 1427 859 retained=156 added=13",
                    "NPC_EVENT WORLD_RECENTERED 1427 859 1427 860 retained=156 added=13"), shifts);
            for (String shift : shifts) {
                String[] fields = shift.split(" ");
                String[] crossing = events.subList(0, events.indexOf(shift)).stream().filter(line -> line.startsWith(accepted))
                        .reduce((first, second) -> second).orElseThrow().split(" ");
                assertEquals(new Wire.ChunkPosition(Integer.parseInt(fields[4]), Integer.parseInt(fields[5])),
                        Wire.ChunkPosition.at(Float.parseFloat(crossing[3]), Float.parseFloat(crossing[4])));
            }
            int index = events.indexOf(shifts.getLast());
            var oldCenter = new Wire.ChunkPosition(1427, 859);
            var newCenter = new Wire.ChunkPosition(1427, 860);
            String loaded = "NPC_EVENT CHUNK_LOADED ";
            String unloaded = "NPC_EVENT CHUNK_UNLOADED ";
            assertEquals(13, events.subList(0, events.indexOf(shifts.getFirst())).stream()
                    .filter(line -> line.startsWith(unloaded)).count());
            var entered = events.subList(index + 1, events.size()).stream().filter(line -> line.startsWith(loaded))
                    .map(line -> line.split(" ")).map(parts -> new Wire.ChunkPosition(Integer.parseInt(parts[2]), Integer.parseInt(parts[3])))
                    .filter(chunk -> newCenter.contains(chunk) && !oldCenter.contains(chunk)).distinct().count();
            assertEquals(13, entered);
            assertTrue(events.subList(index + 1, events.size()).stream().anyMatch(line -> line.startsWith(accepted)),
                    "Expected accepted movement after the window shifted");
            assertTrue(host.has("NPC_EVENT WORLD_RELEASED"));
            server.command("quit");
            assertEquals(0, server.exit(SESSION));
        }
    }

    @Test
    void reconcilesMovementRejectedByServerOccupancy() throws Exception {
        prepare();
        org.junit.jupiter.api.Assumptions.assumeFalse(steam, "Uses an ordinary non-Steam player to block the route");
        try (var server = server("server", firstKey, secondKey, true, "11417,6877,0");
             var ingress = awaitIngress(server)) {
            server.command("adduser fixtureobserver " + password);
            server.await("User fixtureobserver created", SESSION);
            try (var blocker = ordinaryBot("movement-blocker", "join", 240)) {
                blocker.awaitAdmission(SESSION);
                try (var host = bot("movement-correction", firstKey, "engine", 35)) {
                    String id = host.awaitEventLine(ACTOR_ADMITTED, SESSION).substring(ACTOR_ADMITTED.length()).split(" ")[0];
                    String accepted = "NPC_EVENT COMPANION_MOVEMENT_ACCEPTED " + id + " ";
                    host.await(accepted, Duration.ofSeconds(180));
                    String correction = "NPC_EVENT COMPANION_MOVEMENT_CORRECTED " + id + " ";
                    String position = host.awaitEventLine(correction, SESSION).substring(correction.length());
                    host.await("NPC_EVENT WALK_CORRECTED " + position + "\n", SESSION);
                    host.await("NPC_EVENT ACTION_FAILED 1 server-correction", SESSION);
                    blocker.await("NPC_EVENT PLAYER_UPDATE_OBSERVED " + id + " " + position, SESSION);
                    assertEquals(0, host.exit(SESSION));
                    String log = Files.readString(run.resolve("movement-correction.log"));
                    int corrected = log.indexOf(correction);
                    String before = log.substring(0, corrected);
                    String after = log.substring(corrected);
                    assertTrue(before.substring(before.lastIndexOf(accepted)).startsWith(accepted + position + " "));
                    assertFalse(after.contains(accepted), "The interrupted route should stop sending movement");
                    assertTrue(after.contains("NPC_EVENT WORLD_SYNCED "), "World streaming should continue after correction");
                    assertTrue(after.contains("NPC_EVENT COMPANION_CLOSED"));
                    assertTrue(after.contains("NPC_EVENT WORLD_RELEASED"));
                    blocker.await("NPC_EVENT CHARACTER_DEPARTED " + id + "\n", SESSION);
                }
            }
            server.command("quit");
            assertEquals(0, server.exit(SESSION));
        }
    }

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
    void interruptedContentResumesAndKeepsHeartbeatDuringCacheWait() throws Exception {
        prepare();
        Path archiveDir = run.resolve("companion-content-cache/archives");
        try (var server = server("server", firstKey, secondKey);
             var ingress = awaitIngress(server)) {
            ingress.interruptNextDownload();
            String digest;
            long size;
            try (var interrupted = bot("content-interrupted", firstKey, "validate-content", 0)) {
                String[] offer = interrupted.awaitEventLine("NPC_EVENT CONTENT_OFFERED ", SESSION).split(" ");
                digest = offer[2];
                size = Long.parseLong(offer[3]);
                assertTrue(size > Wire.CONTENT_BLOCK_SIZE);
                interrupted.await("NPC_EVENT CONTENT_PROGRESS " + Wire.CONTENT_BLOCK_SIZE + " ", SESSION);
                assertEquals(1, interrupted.exit(SESSION));
                assertFalse(interrupted.has("NPC_EVENT CONTENT_VALIDATED"));
            }
            server.await("NPC_COMPANION_RELEASED session=", SESSION);
            Path partial = archiveDir.resolve(digest + ".part");
            assertEquals(Wire.CONTENT_BLOCK_SIZE, Files.size(partial));
            Path lockPath = archiveDir.resolve(digest + ".lock");
            try (var channel = java.nio.channels.FileChannel.open(lockPath, java.nio.file.StandardOpenOption.WRITE);
                 var lock = channel.lock();
                 var resumed = bot("content-resumed", firstKey, "validate-content", 0)) {
                resumed.await("NPC_EVENT CONTENT_OFFERED ", SESSION);
                // Eight successful 2-second heartbeat polls exceed the 15-second server idle deadline.
                resumed.awaitCount("NPC_EVENT COMPANION_WORK_HEARTBEAT", 8, Duration.ofSeconds(35));
                assertTrue(resumed.alive());
                assertFalse(resumed.has("NPC_EVENT CONTENT_RESUMED"));
                lock.release();
                resumed.await("NPC_EVENT CONTENT_RESUMED " + Wire.CONTENT_BLOCK_SIZE + " " + size, SESSION);
                resumed.await("NPC_EVENT CONTENT_DOWNLOADED ", SESSION);
                resumed.await("NPC_EVENT CONTENT_VALIDATED ", SESSION);
                assertEquals(0, resumed.exit(SESSION));
                Path eventLog = Path.of(resumed.awaitEventLine("NPC_EVENT EVENT_LOG ", SESSION)
                        .substring("NPC_EVENT EVENT_LOG ".length()));
                String events = Files.readString(eventLog);
                assertTrue(events.contains("NPC_EVENT CONTENT_RESUMED " + Wire.CONTENT_BLOCK_SIZE));
                assertTrue(events.contains("NPC_EVENT COMPANION_WORK_HEARTBEAT"));
                assertTrue(events.contains("NPC_EVENT CONTENT_VALIDATED "));
            }
            assertFalse(Files.exists(partial));
            assertEquals(size, Files.size(archiveDir.resolve(digest + ".zip")));
            assertEquals(digest, GameBuild.sha256(archiveDir.resolve(digest + ".zip")));
            try (var warm = bot("content-resume-warm", secondKey, "validate-content", 0)) {
                warm.await("NPC_EVENT CONTENT_CACHE_HIT " + digest, SESSION);
                warm.await("NPC_EVENT CONTENT_VALIDATED ", SESSION);
                assertEquals(0, warm.exit(SESSION));
                assertFalse(warm.has("NPC_EVENT CONTENT_DOWNLOADED"));
            }
            Path archive = archiveDir.resolve(digest + ".zip");
            byte[] wrongPrefix;
            try (var input = Files.newInputStream(archive)) {
                wrongPrefix = input.readNBytes(Wire.CONTENT_BLOCK_SIZE);
            }
            wrongPrefix[0] ^= 1;
            // Only mutate this test's isolated cache, after both preceding clients have exited.
            Files.delete(archive);
            Files.write(partial, wrongPrefix);
            try (var retry = bot("content-corrupt-resume", firstKey, "validate-content", 0)) {
                retry.await("NPC_EVENT CONTENT_RESUMED " + Wire.CONTENT_BLOCK_SIZE, SESSION);
                retry.await("NPC_EVENT CONTENT_DOWNLOAD_RETRY " + digest, SESSION);
                retry.await("NPC_EVENT CONTENT_VALIDATED " + digest, SESSION);
                assertEquals(0, retry.exit(SESSION));
            }
            assertFalse(Files.exists(partial));
            assertEquals(digest, GameBuild.sha256(archive));
            server.command("quit");
            assertEquals(0, server.exit(SESSION));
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
            var payload = new ByteArrayOutputStream();
            new DataOutputStream(payload).writeShort(768);
            Wire.send(new DataOutputStream(peer.getOutputStream()), Wire.Kind.WORLD_BOOTSTRAP, generation, 2, payload.toByteArray());
            assertEquals(-1, peer.getInputStream().read());
        }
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
            first.await("NPC_EVENT LOCAL_ACTOR_READY ", Duration.ofSeconds(180));
            second.await("NPC_EVENT LOCAL_ACTOR_READY ", Duration.ofSeconds(180));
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
        return server(name, primary, secondary, steam, "11417,6877,0");
    }

    private Child server(String name, ApiKey primary, ApiKey secondary, boolean fixedSpawn, String ordinarySpawn) throws Exception {
        return server(name, primary, secondary, fixedSpawn ? "11417,6877,0" : null, ordinarySpawn);
    }

    private Child server(String name, ApiKey primary, ApiKey secondary, String companionSpawn, String ordinarySpawn) throws Exception {
        var cache = Files.createDirectories(run.resolve(((cycleFixture || alifeActionsFixture) && name.equals("restored-server") ? "cycle-server" : name) + "-cache"));
        var settings = Files.createDirectories(cache.resolve("Server"));
        serverMods = cache.resolve("mods");
        VanillaServerIT.stageMod(serverMods, "0.25");
        Path serverLua = Files.createDirectories(serverMods.resolve("fixture/42/media/lua/server"));
        Files.writeString(serverLua.resolve("NpcCompanionDoor.lua"), """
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
        if (cycleFixture) installCycleMod(serverLua);
        if (threatFixture) installThreatMod(serverLua);
        if (routeDoorFixture) installRouteDoorMod(serverLua);
        if (alifeActionsFixture) {
            try (var source = getClass().getResourceAsStream("/companion/NpcCompanionActions.lua")) {
                assertNotNull(source, "Missing A-Life server fixture Lua");
                Files.copy(source, serverLua.resolve("NpcCompanionActions.lua"),
                        java.nio.file.StandardCopyOption.REPLACE_EXISTING);
            }
        }
        if (threatFixture || gaitFixture || orderFixture || alifeActionsFixture) {
            Files.writeString(settings.resolve("npc-bridge-fixture_SandboxVars.lua"),
                    "SandboxVars = {VERSION = 6, Zombies = 4, ZombieConfig = {PopulationMultiplier = 0, "
                            + "PopulationStartMultiplier = 0, PopulationPeakMultiplier = 0}}\n");
        }
        var dependent = Files.createDirectories(serverMods.resolve("dependent/common"));
        Files.createDirectories(dependent.resolve("media/AnimSets"));
        Files.createDirectories(dependent.resolve("media/actiongroups"));
        byte[] multiBlock = new byte[Wire.CONTENT_BLOCK_SIZE + 4096];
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
                PauseEmpty=false
                UPnP=false
                Open=false
                Mods=npc-dependent-mod
                WorkshopItems=
                SteamVAC=false
                AntiCheatPlayer=3
                Map=Muldraugh, KY
                SpawnPoint=%s
                MaxPlayers=4
                RCONPort=0
                DefaultPort=%d
                UDPPort=%d
                """.formatted(ordinarySpawn, port, udp));
        var command = javaCommand("2g");
        if (companionSpawn != null) command.add("-Dapocbr.npcCompanion.spawn=" + companionSpawn);
        if (threatFixture) command.add("-Dapocbr.npc.logLevel=DEBUG");
        if (fixturePostgres != null) {
            command.add("-Dapocbr.npcCompanion.accounts=fixture-one=" + fixtureUsername);
            command.add("-Dapocbr.postgres.serverId=8001");
        }
        command.addAll(List.of("-Dzomboid.steam=" + (steam ? 1 : 0),
                "-javaagent:" + agentJar, "-Dpz.server.gui.textures=false",
                "-Dapocbr.postgres.enabled=" + (fixturePostgres != null), "-Dapocbr.lua.enabled=false", "-Dapocbr.npc.enabled=true",
                "-Dapocbr.npc.persistence.enabled=false",
                "-Dapocbr.telemetry.endpoint=http://127.0.0.1:1", "-Dapocbr.bridge.enabled=false",
                "-Dapocbr.steamPeer.enabled=false",
                "-Dapocbr.npcCompanion.port=0", "-cp", gameJar.toString(), "zombie.network.GameServer",
                "-cachedir=" + cache, "-servername", "npc-bridge-fixture", "-ip", LOOPBACK, "-debuglog=Network",
                "-adminusername", "fixtureadmin", "-adminpassword", password));
        if (!steam) command.add("-nosteam");
        var variables = new java.util.HashMap<String, String>();
        variables.put("APOCBR_NPC_COMPANION_API_KEYS", credential(primary) + "," + credential(secondary));
        if (fixturePostgres != null) variables.put("APOCBR_POSTGRES_URL", fixturePostgres);
        return child(name, command, variables);
    }

    private static void installRouteDoorMod(Path serverLua) throws IOException {
        Files.writeString(serverLua.resolve("NpcCompanionRouteDoors.lua"), """
                local trigger = getModFileReader("npc-fixture-mod", "route-door.txt")
                if not trigger then return end
                trigger:close()
                local cell = getCell()
                local x, y, z = 11417, 6877, 0
                local center = assert(cell:getGridSquare(x, y, z))
                local count = 0
                for _, edge in ipairs({{1,0}, {0,1}, {-1,0}, {0,-1}}) do
                    local dx, dy = edge[1], edge[2]
                    local other = cell:getGridSquare(x + dx, y + dy, z)
                    if other and not center:testCollideAdjacentAdvanced(dx, dy, 0, false)
                            and center:getDoorTo(other) == nil then
                        local north = dy ~= 0
                        local square = (dx > 0 or dy > 0) and other or center
                        local sprite = getSprite(north and "fixtures_doors_01_1" or "fixtures_doors_01_0")
                        local door = IsoDoor.new(cell, square, sprite, north)
                        door:setLocked(false)
                        door:setLockedByKey(false)
                        square:AddSpecialObject(door)
                        square:RecalcAllWithNeighbours(true)
                        assert(not door:isOpen() and center:getDoorTo(other) == door)
                        count = count + 1
                    end
                end
                assert(count > 0)
                print("NPC_FIXTURE_ROUTE_DOORS_READY " .. count)
                """);
    }

    private static void installThreatMod(Path serverLua) throws IOException {
        Files.writeString(serverLua.resolve("NpcCompanionThreat.lua"), """
                local trigger = getModFileReader("npc-fixture-mod", "alife-threat.txt")
                if not trigger then return end
                local command = trigger:readLine()
                trigger:close()
                if command == "remove" then
                    local zombie = assert(NpcFixtureThreat)
                    local id = zombie:getOnlineID()
                    zombie:removeFromWorld()
                    zombie:removeFromSquare()
                    NpcFixtureThreat = nil
                    print("NPC_FIXTURE_ZOMBIE_REMOVED " .. id)
                    return
                end
                if command == "wake" then
                    local zombie, actor = assert(NpcFixtureThreat), assert(NpcFixtureVictim)
                    actor:getStats():set(CharacterStat.THIRST, 0.375)
                    zombie:setUseless(false)
                    zombie:faceThisObject(actor)
                    zombie:setTarget(actor)
                    return
                end
                if command == "inspect" then
                    local actor = assert(NpcFixtureVictim)
                    local parts, wounded = actor:getBodyDamage():getBodyParts(), 0
                    for i=0,parts:size()-1 do
                        local part = parts:get(i)
                        if part:getHealth() < 100 or part:bleeding() or part:bitten() or part:scratched()
                                or part:isCut() or part:isDeepWounded() or part:getFractureTime() > 0 then
                            wounded = wounded + 1
                        end
                    end
                    print("NPC_FIXTURE_ZOMBIE_WOUND " .. actor:getBodyDamage():getOverallBodyHealth()
                        .. " " .. actor:getStats():get(CharacterStat.THIRST) .. " " .. wounded)
                    return
                end
                local attack = string.sub(command, -7) == " attack"
                if attack then command = string.sub(command, 1, -8) end
                local id, x, y, z = string.match(command, "^(%d+) ([%d.]+) ([%d.]+) ([%d.]+)$")
                id, x, y, z = tonumber(id), math.floor(tonumber(x)), math.floor(tonumber(y)), tonumber(z)
                local cell, actor = getCell(), nil
                for dy = -2, 2 do
                    for dx = -2, 2 do
                        local square = cell:getGridSquare(x + dx, y + dy, z)
                        if square then
                            local bodies = square:getMovingObjects()
                            for i = 0, bodies:size() - 1 do
                                local body = bodies:get(i)
                                if instanceof(body, "IsoPlayer") and body:getOnlineID() == id then actor = body end
                            end
                        end
                    end
                end
                assert(actor, "Cannot locate the patrolling fixture companion")
                local heading = actor:getDirectionAngleRadians()
                local best, bestScore
                local squareX, squareY = math.floor(actor:getX()), math.floor(actor:getY())
                local function clearApproach(dx, dy)
                    if dx ~= 0 and dy ~= 0 then return false end
                    local stepX = dx == 0 and 0 or (dx > 0 and 1 or -1)
                    local stepY = dy == 0 and 0 or (dy > 0 and 1 or -1)
                    local previous = actor:getCurrentSquare()
                    for i=1,math.max(math.abs(dx),math.abs(dy)) do
                        local nextSquare = cell:getGridSquare(squareX + i*stepX, squareY + i*stepY, z)
                        if not nextSquare or not nextSquare:isFree(true) or nextSquare:HasStairs()
                                or previous:testCollideAdjacentAdvanced(stepX,stepY,0,false)
                                or previous:getDoorTo(nextSquare) ~= nil then return false end
                        previous = nextSquare
                    end
                    return true
                end
                local radius = 4
                for dy = -radius, radius do
                    for dx = -radius, radius do
                        local distance = math.sqrt(dx * dx + dy * dy)
                        if distance >= 3 and distance < 3.7 then
                            local square = cell:getGridSquare(squareX + dx, squareY + dy, z)
                            local sight = tostring(LosUtil.lineClear(cell, squareX, squareY, z,
                                squareX + dx, squareY + dy, z, false))
                            local score = -(dx * math.cos(heading) + dy * math.sin(heading)) / distance
                            if square and square:isFree(true) and not square:HasStairs()
                                    and (sight == "Clear" or sight == "ClearThroughOpenDoor"
                                    or sight == "ClearThroughWindow")
                                    and (not attack or (sight == "Clear" and clearApproach(dx,dy)))
                                    and (bestScore == nil or score > bestScore) then
                                best, bestScore = square, score
                            end
                        end
                    end
                end
                assert(best, "Cannot locate a free nearby zombie fixture square")
                local zombies = addZombiesInOutfit(best:getX(), best:getY(), z, 1, "Generic01", 50)
                NpcFixtureThreat = zombies:get(0)
                NpcFixtureThreat:setUseless(true)
                NpcFixtureThreat:setLastX(NpcFixtureThreat:setNextX(NpcFixtureThreat:setX(best:getX() + 0.5)))
                NpcFixtureThreat:setLastY(NpcFixtureThreat:setNextY(NpcFixtureThreat:setY(best:getY() + 0.5)))
                if attack then
                    NpcFixtureVictim = actor
                end
                print("NPC_FIXTURE_ZOMBIE_SPAWNED " .. NpcFixtureThreat:getOnlineID()
                    .. " " .. NpcFixtureThreat:getX() .. " " .. NpcFixtureThreat:getY())
                """);
    }

    private static void installCycleMod(Path serverLua) throws IOException {
        Files.writeString(serverLua.resolve("NpcCompanionCycle.lua"), """
                local serverTick = 0
                local writeTick = {}
                Events.EveryOneMinute.Add(function() serverTick = serverTick + 1 end)
                local function state(player)
                    return tostring(player:getStats():get(CharacterStat.THIRST)) .. " "
                        .. tostring(player:getInventory():containsType("Pencil"))
                end
                ApocBRCompanionCommands = { FixtureCycle = {
                    read = function(player, payload) return state(player) end,
                    write = function(player, payload)
                        if payload ~= "fixture" then return nil end
                        player:getStats():set(CharacterStat.THIRST, 0.375)
                        writeTick[player:getOnlineID()] = serverTick
                        if not player:getInventory():containsType("Pencil") then
                            player:getInventory():AddItem("Base.Pencil")
                        end
                        return state(player)
                    end,
                    tick = function(player, payload) return tostring(serverTick) end,
                    readBack = function(player, payload)
                        local writtenAt = writeTick[player:getOnlineID()]
                        if writtenAt and serverTick <= writtenAt then return "" end
                        return state(player)
                    end
                }}
                """);
        var clientLua = Files.createDirectories(serverLua.resolveSibling("shared"));
        Files.writeString(clientLua.resolve("NpcCompanionCycleClient.lua"), """
                if not isClient() then return end
                local step = "missing"
                local waiting = false
                local firstTick = true
                Events.OnTick.Add(function()
                    if not ApocBRCompanionSendCommand or step == "done" then return end
                    if firstTick then
                        firstTick = false
                        local player = getPlayer()
                        print("NPC_FIXTURE_CLIENT_BODY " .. player:getUsername() .. " "
                            .. tostring(player:getStats():get(CharacterStat.THIRST)) .. " "
                            .. tostring(player:getInventory():containsType("Pencil")))
                    end
                    if not waiting then waiting = ApocBRCompanionSendCommand("FixtureCycle", step, "fixture") end
                end)
                Events.OnServerCommand.Add(function(module, command, args)
                    if module ~= "FixtureCycle" or command ~= step then return end
                    waiting = false
                    if command == "missing" and not args.accepted then
                        print("NPC_FIXTURE_CLIENT_REJECTED")
                        step = "read"
                    elseif command == "read" and args.accepted then
                        if args.payload == "0.375 true" then
                            print("NPC_FIXTURE_CLIENT_RESTORED " .. args.payload)
                            step = "tick"
                        else step = "write" end
                    elseif command == "write" and args.accepted then
                        print("NPC_FIXTURE_CLIENT_COMMITTED " .. args.payload)
                        step = "tick"
                    elseif command == "tick" and args.accepted and tonumber(args.payload) > 0 then
                        print("NPC_FIXTURE_CLIENT_SERVER_TICK " .. args.payload)
                        step = "readBack"
                    elseif command == "readBack" and args.accepted and args.payload ~= "" then
                        print("NPC_FIXTURE_CLIENT_READ_BACK " .. args.payload)
                        step = "done"
                    end
                end)
                """);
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
        return bot(name, key, action, hold, hostname, "door-probe");
    }

    private Child bot(String name, ApiKey key, String action, int hold, String hostname, String behavior) throws Exception {
        var command = javaCommand("2g");
        command.addAll(List.of("-Djavax.net.ssl.trustStore=" + store("client-trust"),
                "-Djavax.net.ssl.trustStorePassword=" + password, "-cp", botJar + SEP + gameJar, "cloud.apocalipse.pz.npc.Main"));
        if (!action.isEmpty()) command.add(action);
        var environment = new java.util.HashMap<>(Map.of("NPC_TRANSPORT", "companion", "NPC_HOST", hostname,
                "NPC_PORT", Integer.toString(bridgePort), "NPC_HOLD_SECONDS", Integer.toString(hold),
                "NPC_COMPANION_API_KEY", credential(key), "NPC_CACHE_DIR", run.resolve("companion-content-cache").toString(),
                "NPC_COMPANION_BEHAVIOR", behavior));
        if (orderFixture || alifeActionsFixture) environment.put("NPC_ALIFE_CONSOLE", "true");
        environment.put("NPC_COMPANION_SLOTS", Integer.toString(companionSlots));
        return child(name, command, environment);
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

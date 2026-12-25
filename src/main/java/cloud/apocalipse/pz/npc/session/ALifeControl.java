package cloud.apocalipse.pz.npc.session;

import cloud.apocalipse.pz.companion.ObservationWire;
import cloud.apocalipse.pz.npc.bootstrap.ConnectionConfig.Companion;
import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.AtomicMoveNotSupportedException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.Locale;
import java.util.Properties;
import java.util.StringJoiner;
import java.util.UUID;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.function.IntFunction;
import se.krka.kahlua.vm.KahluaTable;

/** The launching operator's stdin feeds one lease. Only its native owner applies commands. */
final class ALifeControl implements AutoCloseable {
    enum Kind { HOLD, PATROL, FOLLOW, PROFILE, RESUME, STATUS, CONTAINER, TALK, ROUTINE, HAVEN }

    record Anchor(int x, int y, int z) {
        static Anchor parse(String value) {
            String[] fields = value.split(",", -1);
            if (fields.length != 3) throw new IllegalArgumentException();
            return new Anchor(Integer.parseInt(fields[0]), Integer.parseInt(fields[1]), Integer.parseInt(fields[2]));
        }

        @Override public String toString() { return x + "," + y + "," + z; }
    }

    record Command(Kind kind, String argument, Anchor anchor) {

        static Command parse(String line) {
            String[] parts = line.strip().split("\\s+", 2);
            Kind kind = Kind.valueOf(parts[0].toUpperCase(Locale.ROOT));
            String value = parts.length == 2 ? parts[1] : null;
            return switch (kind) {
                case PATROL -> new Command(kind, null, Anchor.parse(required(value)));
                case HAVEN -> new Command(kind, null, "clear".equals(value) ? null : Anchor.parse(required(value)));
                case FOLLOW, TALK -> new Command(kind, player(value), null);
                case ROUTINE -> {
                    String[] routine = required(value).split("\s+", 2);
                    if (routine.length != 2
                            || !java.util.Set.of("return_base", "haven_idle", "fish", "hunt", "fortify", "vehicle_enter",
                                    "vehicle_passenger", "vehicle_drive", "vehicle_exit").contains(routine[0])) {
                        throw new IllegalArgumentException();
                    }
                    yield new Command(kind, routine[0], Anchor.parse(routine[1]));
                }
                case PROFILE -> new Command(kind, profile(value), null);
                case CONTAINER -> new Command(kind, required(value), null);
                default -> {
                    if (value != null) throw new IllegalArgumentException();
                    yield new Command(kind, null, null);
                }
            };
        }
    }

    private record State(String profile, Kind order, Anchor anchor, String leader, Anchor haven) {
        State apply(Command command) {
            return switch (command.kind()) {
                case HOLD -> new State(profile, Kind.HOLD, anchor, null, haven);
                case PATROL -> new State(profile, Kind.PATROL, command.anchor(), null, haven);
                case FOLLOW -> new State(profile, Kind.FOLLOW, anchor, command.argument(), haven);
                case PROFILE -> new State(command.argument(), order, anchor, leader, haven);
                case RESUME -> new State(profile, Kind.RESUME, anchor, null, haven);
                case HAVEN -> new State(profile, order, anchor, leader, command.anchor());
                case STATUS, CONTAINER, TALK, ROUTINE -> this;
            };
        }
    }

    private record TargetedCommand(int slot, Command command) { }

    private static final int MAX_LINE = 256;
    private final ALifeBrain brain;
    private final Path path;
    private final long generation;
    private final int slot;
    private final String initialProfile;
    private final ArrayBlockingQueue<TargetedCommand> commands = new ArrayBlockingQueue<>(16);
    private State state;
    private Thread reader;

    ALifeControl(ALifeBrain brain, Companion config, long generation, int slot, boolean roster) throws IOException {
        this.brain = brain;
        this.generation = generation;
        this.slot = slot;
        initialProfile = roster ? brain.randomProfile() : "patrol";
        String identity = config.host().toLowerCase(Locale.ROOT) + "\n" + config.port() + "\n" + config.apiKey().id()
                + (slot == 0 ? "" : "\nslot=" + slot);
        this.path = config.cache().resolve("alife-control")
                .resolve(UUID.nameUUIDFromBytes(identity.getBytes(StandardCharsets.UTF_8)) + ".properties");
        state = load();
        if (config.alifeProfile() != null) state = state.apply(new Command(Kind.PROFILE, profile(config.alifeProfile()), null));
        if (state.anchor() != null && !brain.validAnchor(state.anchor(), false)) {
            LoginSession.event("ALIFE_CONTROL_REJECTED", "saved_anchor_unavailable");
            state = new State(state.profile(), Kind.HOLD, null, null, state.haven());
        }
        apply(state);
        brain.configureHaven(state.haven());
        if (config.alifeConsole() && slot == 0) {
            LoginSession.event("ALIFE_CONTROL_READY", "generation=" + generation);
            reader = Thread.ofVirtual().name("npc-alife-console").start(this::readCommands);
        }
        status();
    }

    private void readCommands() {
        var input = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8));
        try {
            var line = new StringBuilder(MAX_LINE);
            boolean tooLong = false;
            for (int ch; !Thread.currentThread().isInterrupted() && (ch = input.read()) >= 0;) {
                if (ch == '\n') {
                    if (tooLong) LoginSession.event("ALIFE_CONTROL_REJECTED", "command_too_long");
                    else if (!line.toString().isBlank()) enqueue(line.toString());
                    line.setLength(0);
                    tooLong = false;
                } else if (line.length() == MAX_LINE) {
                    tooLong = true;
                } else {
                    line.append((char) ch);
                }
            }
        } catch (IOException failed) {
            if (!Thread.currentThread().isInterrupted()) LoginSession.event("ALIFE_CONTROL_REJECTED", "stdin_unavailable");
        }
    }

    private void enqueue(String line) {
        try {
            String command = line.strip();
            int target = slot;
            if (command.startsWith("slot ")) {
                String[] fields = command.split("\\s+", 3);
                if (fields.length != 3) throw new IllegalArgumentException();
                target = Integer.parseInt(fields[1]);
                if (target < 0 || target >= 4) throw new IllegalArgumentException();
                command = fields[2];
            }
            offer(new TargetedCommand(target, Command.parse(command)));
        } catch (IllegalArgumentException invalid) {
            LoginSession.event("ALIFE_CONTROL_REJECTED", "invalid_command");
        }
    }

    private void offer(TargetedCommand command) {
        if (!commands.offer(command)) LoginSession.event("ALIFE_CONTROL_REJECTED", "queue_full");
    }

    void tick(IntFunction<ALifeControl> controls) throws IOException {
        var request = commands.poll();
        if (request == null) return;
        if (request.slot() != slot) {
            var target = controls.apply(request.slot());
            if (target == null) LoginSession.event("ALIFE_CONTROL_REJECTED", "slot_unavailable");
            else target.offer(request);
            return;
        }
        var command = request.command();
        if (command.kind() == Kind.STATUS) {
            status();
            return;
        }
        if (command.kind() == Kind.TALK) {
            try {
                if (!brain.talk(command.argument())) LoginSession.event("ALIFE_DIALOGUE_RESULT", "unavailable");
            } catch (IOException failure) {
                LoginSession.event("ALIFE_DIALOGUE_RESULT", "lua_error", failure.getMessage());
            }
            return;
        }
        if (command.kind() == Kind.CONTAINER) {
            if (!brain.queueContainer(command.argument())) LoginSession.event("ALIFE_CONTAINER_REJECTED", "unavailable_or_invalid");
            return;
        }
        if (command.kind() == Kind.ROUTINE) {
            boolean accepted = brain.startRoutine(command.argument(), command.anchor());
            LoginSession.event(accepted ? "ALIFE_ROUTINE_STARTED" : "ALIFE_ROUTINE_REJECTED",
                    command.argument(), command.anchor().toString());
            return;
        }
        if (command.anchor() != null && !brain.validAnchor(command.anchor(), true)) {
            LoginSession.event("ALIFE_CONTROL_REJECTED", command.kind() == Kind.HAVEN
                    ? "haven_anchor_unavailable" : "patrol_anchor_unavailable");
            return;
        }
        if (command.kind() == Kind.FOLLOW && brain.isSelf(command.argument())) {
            LoginSession.event("ALIFE_CONTROL_REJECTED", "follow_self");
            return;
        }
        State next = state.apply(command);
        try {
            save(next);
        } catch (IOException failed) {
            LoginSession.event("ALIFE_CONTROL_REJECTED", "state_write_failed");
            return;
        }
        if (command.kind() == Kind.HAVEN) brain.configureHaven(next.haven());
        else apply(next);
        state = next;
        LoginSession.event("ALIFE_CONTROL_APPLIED", "generation=" + generation,
                command.kind().name().toLowerCase(Locale.ROOT));
    }

    private void apply(State next) throws IOException {
        brain.applyControl(next.profile(), next.order(), next.anchor(), next.leader());
    }

    private void status() throws IOException {
        var runtime = brain.controlStatus();
        LoginSession.event("ALIFE_CONTROL_STATUS", "generation=" + generation, "profile=" + state.profile(),
                "order=" + state.order().name().toLowerCase(Locale.ROOT), "active=" + runtime.rawget("active"),
                "module=" + runtime.rawget("module"), "state=" + runtime.rawget("kind"), "intent=" + runtime.rawget("intent"),
                "action=" + runtime.rawget("action"), "anchor=" + (state.anchor() == null ? "admission" : state.anchor()),
                "leader=" + (state.leader() == null ? "none" : state.leader()),
                "haven=" + (state.haven() == null ? "none" : state.haven()),
                "autonomousRoutine=" + runtime.rawget("autonomousRoutine"),
                "need=" + runtime.rawget("needWish"),
                "routine=" + runtime.rawget("routine"), "routineResult=" + runtime.rawget("routineResult"),
                "clueSearches=" + runtime.rawget("clueSearches"), "clueRooms=" + runtime.rawget("clueRooms"),
                "soundLeads=" + runtime.rawget("soundLeads"));
        worldStatus();
    }

    private void worldStatus() throws IOException {
        var view = brain.worldObserved();
        if (view == null) {
            LoginSession.event("ALIFE_WORLD_VIEW", "unavailable");
            return;
        }
        var rooms = (KahluaTable) view.rawget("rooms");
        var knowledge = (KahluaTable) view.rawget("knowledge");
        if (knowledge != null) {
            var buildings = (KahluaTable) knowledge.rawget("buildings");
            var clues = (KahluaTable) knowledge.rawget("clues");
            for (int index = 1; buildings.rawget((double) index) instanceof KahluaTable building; index++) {
                LoginSession.event("ALIFE_WORLD_BUILDING", "id=" + building.rawget("id"),
                        "revision=" + building.rawget("revision"));
            }
            for (int index = 1; clues.rawget((double) index) instanceof KahluaTable clue; index++) {
                LoginSession.event("ALIFE_WORLD_CLUE", "kind=" + clue.rawget("kind"),
                        "id=" + clue.rawget("id"), "building=" + clue.rawget("buildingId"));
            }
        }
        for (int index = 1; rooms.rawget((double) index) instanceof KahluaTable room; index++) {
            LoginSession.event("ALIFE_WORLD_ROOM", "id=" + room.rawget("id"), "revision=" + room.rawget("revision"),
                    "name=" + room.rawget("name"));
        }
        var containers = (KahluaTable) view.rawget("containers");
        for (int index = 1; containers.rawget((double) index) instanceof KahluaTable container; index++) {
            var items = (KahluaTable) container.rawget("items");
            var inventory = new StringJoiner(",");
            for (int itemIndex = 1; items.rawget((double) itemIndex) instanceof KahluaTable item; itemIndex++) {
                inventory.add(item.rawget("id") + ":" + item.rawget("type"));
            }
            LoginSession.event("ALIFE_WORLD_CONTAINER", "type=" + container.rawget("type"),
                    "id=" + container.rawget("id"), "revision=" + container.rawget("revision"),
                    "room=" + container.rawget("roomId"), "complete=" + container.rawget("contentsComplete"),
                    "sample=" + view.rawget("sample"),
                    "items=" + inventory);
        }
        LoginSession.event("ALIFE_WORLD_VIEW", "complete=" + view.rawget("complete"));
    }

    private State load() {
        var defaults = new State(initialProfile, Kind.RESUME, null, null, null);
        if (!Files.exists(path)) return defaults;
        try {
            if (Files.size(path) > 2048) throw new IOException("Control state exceeds its bound");
            var properties = new Properties();
            try (var input = Files.newBufferedReader(path)) { properties.load(input); }
            var order = Kind.valueOf(required(properties.getProperty("order")));
            var anchorText = properties.getProperty("anchor");
            var anchor = anchorText == null ? null : Anchor.parse(anchorText);
            if (order == Kind.PROFILE || order == Kind.STATUS || order == Kind.CONTAINER || order == Kind.TALK || order == Kind.ROUTINE || order == Kind.HAVEN
                    || order == Kind.PATROL && anchor == null) {
                throw new IllegalArgumentException();
            }
            // An old manual formation is replaced by the connection's automatic team.
            if (order == Kind.FOLLOW && properties.containsKey("formationSlot")) order = Kind.RESUME;
            var havenText = properties.getProperty("haven");
            return new State(profile(properties.getProperty("profile")), order, anchor,
                    order == Kind.FOLLOW ? player(properties.getProperty("leader")) : null,
                    havenText == null ? null : Anchor.parse(havenText));
        } catch (IOException | IllegalArgumentException invalid) {
            LoginSession.event("ALIFE_CONTROL_REJECTED", "saved_state_invalid");
            return defaults;
        }
    }

    private void save(State next) throws IOException {
        Files.createDirectories(path.getParent());
        Path temporary = Files.createTempFile(path.getParent(), "control-", ".tmp");
        try {
            var properties = new Properties();
            properties.setProperty("profile", next.profile());
            properties.setProperty("order", next.order().name());
            if (next.anchor() != null) properties.setProperty("anchor", next.anchor().toString());
            if (next.haven() != null) properties.setProperty("haven", next.haven().toString());
            if (next.leader() != null) properties.setProperty("leader", next.leader());
            try (var output = Files.newBufferedWriter(temporary)) { properties.store(output, null); }
            try {
                Files.move(temporary, path, StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE);
            } catch (AtomicMoveNotSupportedException unavailable) {
                Files.move(temporary, path, StandardCopyOption.REPLACE_EXISTING);
            }
        } finally {
            Files.deleteIfExists(temporary);
        }
    }

    private static String required(String value) {
        if (value == null || value.isBlank()) throw new IllegalArgumentException();
        return value;
    }

    private static String profile(String value) {
        if ("patrol".equals(value) || "roam".equals(value) || "scavenger".equals(value)) return value;
        throw new IllegalArgumentException("Supported A-Life profiles are patrol, roam and scavenger");
    }

    private static String player(String value) {
        if (!ObservationWire.validPlayerName(value)) throw new IllegalArgumentException();
        return value;
    }

    @Override public void close() {
        if (reader != null) reader.interrupt();
        commands.clear();
    }
}

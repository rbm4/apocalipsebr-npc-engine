package cloud.apocalipse.pz.npc.session;

import cloud.apocalipse.pz.companion.Wire;
import cloud.apocalipse.pz.companion.ModWire;
import cloud.apocalipse.pz.companion.ObservationWire;
import cloud.apocalipse.pz.companion.ActionWire;
import cloud.apocalipse.pz.companion.SelfCareWire;
import cloud.apocalipse.pz.companion.MeleeWire;
import cloud.apocalipse.pz.companion.FirearmWire;
import cloud.apocalipse.pz.companion.ContainerActionWire;
import se.krka.kahlua.vm.JavaFunction;
import cloud.apocalipse.pz.companion.ZombieWire;
import cloud.apocalipse.pz.npc.bootstrap.ConnectionConfig.CompanionBehavior;
import cloud.apocalipse.pz.npc.bootstrap.ConnectionConfig.Companion;
import cloud.apocalipse.pz.npc.transport.MovementTransport;
import cloud.apocalipse.pz.npc.world.WorldBootstrap;
import cloud.apocalipse.pz.npc.world.WorldStream;
import java.io.DataInputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import zombie.core.network.ByteBufferReader;
import zombie.Lua.LuaEventManager;
import zombie.network.packets.character.PlayerPacket;

/** One actor-bound native view. Every network response is applied on its owning session thread. */
public final class CompanionWorldSession implements AutoCloseable {
    private static final class Chunk {
        final int x;
        final int y;
        String digest = "";
        Chunk(int x, int y) { this.x = x; this.y = y; }
    }

    private final Wire.ActorBaseline actor;
    private final long generation;
    private final CharacterAdmission.Spawn spawn;
    private final CharacterAdmission.Profile profile;
    private final WorldStream world;
    private final int slot;
    private final List<CompanionWorldSession> localViews;
    private int teamSize = 1;
    private final List<Chunk> chunks = new ArrayList<>();
    private Wire.ChunkPosition center;
    private volatile WalkingSession localActor;
    private GameplaySession gameplay;
    private CompanionBrain brain;
    private ALifeBrain alifeBrain;
    private ALifeControl alifeControl;
    private CoexistenceSession coexistence;
    private long ticks;
    private volatile ModWire.Command pendingMod;
    private Object previousModSender;
    private JavaFunction modSender;
    private volatile Wire.MovementRequest pendingMovement;
    // Native-owner only: the newest position on the same straight leg, or its exact corner/final stop.
    private Wire.MovementRequest deferredMovement;
    private Wire.MovementRequest alifeStop;
    private Wire.Gait lastAcceptedGait = Wire.Gait.IDLE;
    private volatile Wire.DoorRequest pendingDoor;
    private int cursor;
    private int changed;
    private boolean waiting;
    private volatile long sweepStarted = System.nanoTime();

    public CompanionWorldSession(Wire.ActorBaseline actor, long generation, DataInputStream baseline, int slot,
                                 CompanionWorldSession primary) throws IOException {
        this.slot = slot;
        localViews = primary == null ? new ArrayList<>() : primary.localViews;
        this.actor = actor;
        this.generation = generation;
        if (baseline.readShort() != actor.onlineId()) throw new IOException("World baseline belongs to another actor");
        String map = baseline.readUTF();
        int version = baseline.readInt();
        int bareHands = baseline.readInt();
        byte[] nativeWorld = Wire.readBytes(baseline, Wire.MAX_CHUNK_BYTES);
        byte[] nativeProfile = Wire.readBytes(baseline, Wire.MAX_CHUNK_BYTES);
        Wire.requireEnd(baseline);
        if (map.isBlank() || version != zombie.iso.IsoWorld.getWorldVersion() || nativeWorld.length == 0 || nativeProfile.length == 0
                || zombie.iso.IsoChunkMap.chunkGridWidth != 2 * Wire.WORLD_RADIUS + 1) {
            throw new IOException("Incompatible companion world or actor baseline");
        }
        if (primary == null) WorldBootstrap.readServerWorld(map, new ByteBufferReader(ByteBuffer.wrap(nativeWorld)));
        spawn = new CharacterAdmission.Spawn(actor.x(), actor.y(), actor.z(), actor.onlineId(), bareHands);
        profile = new CharacterAdmission.Profile(version, ByteBuffer.wrap(nativeProfile));
        int tileX = (int) Math.floor(actor.x());
        int tileY = (int) Math.floor(actor.y());
        world = new WorldStream(tileX, tileY, true, slot, primary == null ? null : primary.world);
        localViews.add(this);
        center = Wire.ChunkPosition.at(actor.x(), actor.y());
        int cx = center.x();
        int cy = center.y();
        chunks.add(new Chunk(cx, cy));
        for (int dy = -Wire.WORLD_RADIUS; dy <= Wire.WORLD_RADIUS; dy++) {
            for (int dx = -Wire.WORLD_RADIUS; dx <= Wire.WORLD_RADIUS; dx++) {
                if (dx != 0 || dy != 0) chunks.add(new Chunk(cx + dx, cy + dy));
            }
        }
        LoginSession.event("WORLD_BASELINE_LOADED", "actor=" + actor.onlineId(), "chunks=" + chunks.size());
    }

    public Wire.ChunkQuery query() {
        var next = chunks.get(cursor);
        return new Wire.ChunkQuery(actor.onlineId(), next.x, next.y, next.digest);
    }

    public boolean ready() { return localActor != null; }
    public long sweepStarted() { return sweepStarted; }

    public void startCycles(boolean gameplayEnabled, Companion config, boolean roster) throws IOException {
        var behavior = config.behavior();
        if (roster) teamSize = config.actorSlots();
        if (gameplayEnabled) {
            localActor.enableCompanionLocomotion(behavior == CompanionBehavior.ALIFE);
            if (behavior == CompanionBehavior.DOOR_PROBE) {
                gameplay = new GameplaySession(world, localActor, request -> pendingDoor = request);
            } else if (behavior == CompanionBehavior.ALIFE) {
                localActor.enableRouteDoors(world::hasObjectBaseline);
                alifeBrain = new ALifeBrain(localActor, new ALifeMemory(config, slot));
                alifeControl = new ALifeControl(alifeBrain, config, generation, slot, roster);
            } else {
                brain = new CompanionBrain(localActor);
            }
            if (slot == 0) {
                coexistence = CoexistenceSession.companion(world, localActor);
            } else {
                zombie.network.GameClient.connection.setPlayerAt(slot, localActor.actor());
            }
        }
        if (slot != 0) return;
        var env = zombie.Lua.LuaManager.env;
        previousModSender = env.rawget("ApocBRCompanionSendCommand");
        modSender = (frame, count) -> {
            if (count != 3 || pendingMod != null
                    || !(frame.get(0) instanceof String module) || !(frame.get(1) instanceof String command)
                    || !(frame.get(2) instanceof String payload)) return frame.push(false);
            try {
                pendingMod = new ModWire.Command(actor.onlineId(), module, command, payload);
                return frame.push(true);
            } catch (IllegalArgumentException invalid) {
                return frame.push(false);
            }
        };
        env.rawset("ApocBRCompanionSendCommand", modSender);
    }

    public void tickCycles() throws IOException {
        var previous = zombie.characters.IsoPlayer.getInstance();
        zombie.characters.IsoPlayer.setInstance(localActor.actor());
        try {
            tickActor();
        } finally {
            zombie.characters.IsoPlayer.setInstance(previous);
        }
    }

    private void tickActor() throws IOException {
        if (coexistence != null) coexistence.tickCompanion();
        var player = localActor.actor();
        float x = player.getX(), y = player.getY();
        MovementTransport movement = update -> queueMovement(movementSample(update));
        if (pendingDoor == null) {
            if (alifeBrain != null) {
                alifeControl.tick(target -> {
                    for (var member : localViews) {
                        if (member.slot == target) return member.alifeControl;
                    }
                    return null;
                });
                alifeBrain.tick(movement, update -> {
                    // Replace speculative movement from the cancelled route. Wait for the stop to
                    // settle before publishing any samples from its replacement.
                    alifeStop = movementSample(update);
                    queueMovement(alifeStop);
                }, alifeStop != null, pendingMovement == null, slot, teamSize, this::teamMember);
            } else if (pendingMovement == null) {
                if (gameplay != null) gameplay.tick(movement);
                if (brain != null) brain.tick(movement);
            } else if (localActor.moving()) {
                // Locomotion stays on its 50 ms owner clock while IO is in flight. The
                // walking controller limits speculation and pauses at unconfirmed corners.
                localActor.tick(movement);
            }
        }
        if (player.getX() != x || player.getY() != y) LuaEventManager.triggerEvent("OnPlayerMove", player);
        LuaEventManager.triggerEvent("OnPlayerUpdate", player);
        if (slot == 0) LuaEventManager.triggerEvent("OnTick", (double) ++ticks);
    }

    private ObservationWire.Snapshot teamMember(int memberSlot) {
        // localViews is shared only by the server-admitted worlds on this socket.
        for (var member : localViews) {
            if (member.slot == memberSlot && member.alifeBrain != null) return member.alifeBrain.freshTeamMember();
        }
        return null;
    }

    public ZombieWire.Request zombieReport() {
        return coexistence == null ? new ZombieWire.Request(actor.onlineId(), List.of()) : coexistence.companionReport();
    }

    public void applyZombies(ZombieWire.Result result, long sentAt) throws IOException {
        if (coexistence != null) coexistence.applyCompanionGrants(result, sentAt);
        else if (!result.grants().isEmpty()) throw new IOException("Unexpected secondary slot zombie grant");
    }

    public void applyObservation(ObservationWire.Exchange result, long observedGeneration, long sentAt) throws IOException {
        if (observedGeneration != generation || result.zombies().actorId() != actor.onlineId() || alifeBrain == null) {
            throw new IOException("Companion observation belongs to another actor lease");
        }
        var snapshot = result.snapshot();
        if (alifeBrain.vehiclePositionPending(sentAt) && snapshot != null && snapshot.alive()
                && world.cell().getGridSquare(snapshot.x(), snapshot.y(), snapshot.z()) != null) {
            localActor.reconcilePosition(snapshot.x(), snapshot.y(), snapshot.z());
            recenter(Wire.ChunkPosition.at(snapshot.x(), snapshot.y()));
            alifeBrain.vehiclePositionApplied();
        }
        applyZombies(result.zombies(), sentAt);
        alifeBrain.observe(result.snapshot(), result.needs(), result.selfCare(), result.meleeEquipment(),
                result.firearmEquipment(), result.equipCandidate(), result.nearbyWorld(), Long.toString(generation), sentAt);
    }

    private Wire.MovementRequest movementSample(PlayerPacket update) {
        var prediction = update.prediction;
        return new Wire.MovementRequest(actor.onlineId(), prediction.type, prediction.x, prediction.y,
                prediction.z, prediction.direction, prediction.moveDirection, prediction.speed, prediction.distance,
                update.booleanVariables);
    }

    private void queueMovement(Wire.MovementRequest sample) {
        if (pendingMovement == null) pendingMovement = sample;
        else deferredMovement = sample;
    }

    public ModWire.Command pendingMod() {
        var speech = alifeBrain == null ? null : alifeBrain.pendingDialogue();
        if (speech != null) return speech;
        var outdoor = alifeBrain == null ? null : alifeBrain.pendingOutdoor();
        return outdoor == null ? pendingMod : outdoor;
    }

    public void confirmMod(ModWire.Command command, ModWire.Result result) throws IOException {
        if (alifeBrain != null && "ALifeRoutine".equals(command.module())) {
            alifeBrain.confirmOutdoor(command, result);
            return;
        }
        if (alifeBrain != null && command == alifeBrain.pendingDialogue()) {
            alifeBrain.confirmDialogue(result);
            return;
        }
        if (command != pendingMod) throw new IOException("Unexpected companion mod reply");
        pendingMod = null;
        var args = zombie.Lua.LuaManager.platform.newTable();
        args.rawset("accepted", result.accepted());
        args.rawset("payload", result.payload());
        LuaEventManager.triggerEvent("OnServerCommand", command.module(), command.command(), args);
    }

    public Wire.MovementRequest pendingMovement() { return pendingMovement; }
    public boolean hasQueuedAction() { return alifeBrain != null && alifeBrain.hasQueuedDoor(); }
    public ActionWire.Request dispatchAction() { return alifeBrain.dispatchDoor(); }

    public boolean hasQueuedContainer() { return alifeBrain != null && alifeBrain.hasQueuedContainer(); }

    public ContainerActionWire.Request dispatchContainer() {
        return alifeBrain == null ? null : alifeBrain.dispatchContainer();
    }

    public void confirmContainer(ContainerActionWire.Request request, ContainerActionWire.Result result) throws IOException {
        if (alifeBrain == null) throw new IOException("Unexpected companion container result");
        alifeBrain.confirmContainer(request, result);
    }

    /** Returns whether a self-care request is ready for transport. */
    public boolean hasQueuedSelfCare() { return alifeBrain != null && alifeBrain.hasQueuedSelfCare(); }

    public boolean hasQueuedMelee() { return alifeBrain != null && alifeBrain.hasQueuedMelee(); }

    public MeleeWire.Request dispatchMelee() {
        return alifeBrain == null ? null : alifeBrain.dispatchMelee();
    }

    public void confirmMelee(MeleeWire.Request request, boolean accepted) throws IOException {
        if (alifeBrain == null) throw new IOException("Unexpected companion melee result");
        alifeBrain.confirmMelee(request, accepted);
    }

    public boolean hasQueuedFirearm() { return alifeBrain != null && alifeBrain.hasQueuedFirearm(); }

    public FirearmWire.Request dispatchFirearm() throws IOException {
        return alifeBrain == null ? null : alifeBrain.dispatchFirearm();
    }

    public void confirmFirearm(FirearmWire.Request request, FirearmWire.Result result) throws IOException {
        if (alifeBrain == null) throw new IOException("Unexpected companion firearm result");
        alifeBrain.confirmFirearm(request, result);
    }

    /** Dispatches a self-care request on the native owner thread. */
    public SelfCareWire.Request dispatchSelfCare() {
        return alifeBrain == null ? null : alifeBrain.dispatchSelfCare();
    }

    /** Confirms a self-care result on the native owner thread. */
    public void confirmSelfCare(SelfCareWire.Request request, SelfCareWire.Result result) throws IOException {
        if (alifeBrain == null) throw new IOException("Unexpected companion self-care result");
        alifeBrain.confirmSelfCare(request, result);
    }

    public void confirmAction(ActionWire.Request request, ActionWire.Result result) throws IOException {
        if (result.operation() != request.operation()) throw new IOException("Companion action result has the wrong operation");
        if (result.completed()) world.applyCompanionDoor(request.door(), result.doorState());
        alifeBrain.confirmDoor(request, result.completed());
    }


    public Wire.DoorRequest pendingDoor() { return pendingDoor; }

    public void confirmDoor(byte[] state) throws IOException {
        var request = pendingDoor;
        if (request == null) throw new IOException("Unexpected companion door result");
        if (state.length != 0) world.applyCompanionDoor(request, state);
        gameplay.confirmCompanionDoor(state.length != 0);
        pendingDoor = null;
    }

    public void confirmMovement(Wire.MovementResult result) throws IOException {
        var sent = pendingMovement;
        if (sent == null || result.actorId() != actor.onlineId()) throw new IOException("Unexpected companion movement result");
        if (result.status() == Wire.MovementStatus.CORRECTED) {
            if (world.cell().getGridSquare(result.x(), result.y(), result.z()) == null) {
                throw new IOException("Movement correction is outside the streamed world");
            }
            LoginSession.event("COMPANION_MOVEMENT_CORRECTED", Short.toString(actor.onlineId()),
                    Float.toString(result.x()), Float.toString(result.y()), Float.toString(result.z()));
            localActor.reconcilePosition(result.x(), result.y(), result.z());
            localActor.reportCorrection();
            acceptedGait(Wire.Gait.IDLE, 0);
            if (gameplay != null) gameplay.interrupt("server-correction");
            recenter(Wire.ChunkPosition.at(result.x(), result.y()));
            deferredMovement = null;
            alifeStop = null;
            pendingMovement = null;
            return;
        }
        if (result.x() != sent.x() || result.y() != sent.y() || result.z() != sent.z()) {
            throw new IOException("Accepted companion movement does not match the requested position");
        }
        LoginSession.event("COMPANION_MOVEMENT_ACCEPTED", Short.toString(actor.onlineId()), Float.toString(result.x()),
                Float.toString(result.y()), Float.toString(result.z()), Float.toString(sent.speed()));
        localActor.acknowledgeMovement(result.x(), result.y());
        acceptedGait(Wire.Gait.fromMovement(sent.speed(), sent.booleanVariables()), sent.speed());
        recenter(Wire.ChunkPosition.at(result.x(), result.y()));
        if (localActor.arrived() && sent.speed() == 0 && deferredMovement == null) LoginSession.event("ENGINE_MOVEMENT_COMPLETE");
        if (sent == alifeStop) alifeStop = null;
        pendingMovement = deferredMovement;
        deferredMovement = null;
    }

    private void acceptedGait(Wire.Gait gait, float speed) {
        if (alifeBrain == null || gait == null || gait == lastAcceptedGait) return;
        lastAcceptedGait = gait;
        LoginSession.event("ALIFE_GAIT_ACCEPTED", Short.toString(actor.onlineId()), gait.name(), Float.toString(speed));
    }

    private void recenter(Wire.ChunkPosition next) throws IOException {
        if (center.equals(next)) return;
        if (coexistence != null) coexistence.dropOutside(next);
        world.recenterCompanion(next);
        var retained = new HashSet<Wire.ChunkPosition>();
        for (int i = 0; i < chunks.size();) {
            var chunk = chunks.get(i);
            var position = new Wire.ChunkPosition(chunk.x, chunk.y);
            if (next.contains(position)) {
                retained.add(position);
                i++;
            } else {
                chunks.remove(i);
                if (i < cursor) cursor--;
            }
        }
        // Insert the new edge ahead of the remaining sweep while keeping its current progress.
        int nextCursor = cursor;
        for (int y = next.y() - Wire.WORLD_RADIUS; y <= next.y() + Wire.WORLD_RADIUS; y++) {
            for (int x = next.x() - Wire.WORLD_RADIUS; x <= next.x() + Wire.WORLD_RADIUS; x++) {
                if (!retained.contains(new Wire.ChunkPosition(x, y))) chunks.add(nextCursor++, new Chunk(x, y));
            }
        }
        LoginSession.event("WORLD_RECENTERED", center.x() + " " + center.y() + " " + next.x() + " " + next.y(),
                "retained=" + retained.size(), "added=" + (chunks.size() - retained.size()));
        center = next;
    }

    public boolean apply(Wire.ChunkQuery query, DataInputStream response) throws IOException {
        if (response.readInt() != query.x() || response.readInt() != query.y()) {
            throw new IOException("Unexpected world chunk coordinates");
        }
        // Accepted movement may have moved the streaming window while the reply was in flight.
        var chunk = chunks.stream().filter(candidate -> candidate.x == query.x() && candidate.y == query.y())
                .findFirst().orElse(null);
        if (chunk == null) return false;
        var status = Wire.ChunkStatus.read(response.readUnsignedByte());
        switch (status) {
            case WAITING -> waiting = true;
            case UNCHANGED -> {
                if (chunk.digest.isEmpty()) throw new IOException("Server omitted a required chunk baseline");
            }
            case MISSING -> {
                if (coexistence != null) coexistence.dropChunk(chunk.x, chunk.y);
                world.applyCompanionMissing(chunk.x, chunk.y);
                if (!chunk.digest.isEmpty()) changed++;
                chunk.digest = "";
            }
            case SNAPSHOT -> {
                String digest = response.readUTF();
                byte[] bytes = Wire.readBytes(response, Wire.MAX_CHUNK_BYTES + 64 * 1024);
                byte[] objects = Wire.readBytes(response, Wire.MAX_OBJECT_BYTES);
                var attached = new ArrayList<WalkingSession>();
                for (var view : localViews) {
                    if (view.coexistence != null) view.coexistence.dropChunk(chunk.x, chunk.y);
                    if (view.localActor != null) {
                        var body = view.localActor.actor();
                        if (Wire.ChunkPosition.at(body.getX(), body.getY()).equals(new Wire.ChunkPosition(chunk.x, chunk.y))) {
                            attached.add(view.localActor);
                        }
                    }
                }
                attached.forEach(WalkingSession::detachForWorldRefresh);
                world.applyCompanionSnapshot(chunk.x, chunk.y, digest, bytes, objects);
                for (var walking : attached) walking.reattachAfterWorldRefresh();
                chunk.digest = digest;
                changed++;
            }
        }
        Wire.requireEnd(response);
        if (world.ready() && localActor == null) {
            localActor = new WalkingSession(world.cell(), actor.name(), spawn, profile, null, slot);
            LoginSession.event("LOCAL_ACTOR_READY", Short.toString(actor.onlineId()));
        }
        if (chunk == chunks.get(cursor) && ++cursor == chunks.size()) {
            cursor = 0;
            if (!waiting && ready()) {
                LoginSession.event("WORLD_SYNCED", "chunks=" + world.loadedChunks().size(), "changed=" + changed);
                sweepStarted = System.nanoTime();
                changed = 0;
                return true;
            }
            waiting = false;
            changed = 0;
        }
        return false;
    }

    public void applyClock(DataInputStream response) throws IOException {
        var reader = new ByteBufferReader(ByteBuffer.wrap(response.readAllBytes()));
        zombie.GameTime.getInstance().load(reader);
        if (reader.remaining() != 0) throw new IOException("Trailing world clock data");
        LoginSession.event("WORLD_TIME_SYNCED", Double.toString(zombie.GameTime.getInstance().getWorldAgeHours()));
    }

    @Override public void close() {
        if (modSender != null && zombie.Lua.LuaManager.env.rawget("ApocBRCompanionSendCommand") == modSender) {
            zombie.Lua.LuaManager.env.rawset("ApocBRCompanionSendCommand", previousModSender);
        }
        pendingMod = null;
        try {
            try {
                if (brain != null) brain.close();
                if (alifeControl != null) alifeControl.close();
                if (alifeBrain != null) alifeBrain.close();
                if (gameplay != null) gameplay.close();
            } finally {
                try {
                    if (coexistence != null) coexistence.close();
                } finally {
                    if (localActor != null) {
                        if (slot != 0 && zombie.network.GameClient.connection != null) {
                            zombie.network.GameClient.connection.setPlayerAt(slot, null);
                        }
                        localActor.close();
                    }
                }
            }
        } finally {
            localViews.remove(this);
            world.close();
            LoginSession.event("WORLD_RELEASED");
        }
    }
}

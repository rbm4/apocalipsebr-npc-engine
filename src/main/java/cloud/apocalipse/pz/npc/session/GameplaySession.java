package cloud.apocalipse.pz.npc.session;

import cloud.apocalipse.pz.npc.bootstrap.ConnectionConfig.PathTarget;
import cloud.apocalipse.pz.companion.Wire;
import cloud.apocalipse.pz.npc.transport.MovementTransport;
import cloud.apocalipse.pz.npc.world.WorldStream;
import java.io.IOException;
import java.time.Duration;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.function.Consumer;
import se.krka.kahlua.vm.JavaFunction;
import se.krka.kahlua.vm.KahluaTable;
import zombie.Lua.LuaManager;
import zombie.core.properties.IsoPropertyType;
import zombie.core.ActionManager;
import zombie.ZomboidFileSystem;
import zombie.characters.CharacterTimedActions.BaseAction;
import zombie.characters.CharacterTimedActions.LuaTimedActionNew;
import zombie.iso.IsoGridSquare;
import zombie.iso.objects.IsoDoor;

/** Owns a bounded one-command workflow and the native action on the admitted session thread. */
final class GameplaySession implements AutoCloseable {
    private static final long TICK = Duration.ofMillis(50).toNanos();
    private static final long TIMEOUT = Duration.ofSeconds(25).toNanos();
    private static final int SEARCH_RADIUS = 12;
    private final WorldStream world;
    private final WalkingSession walking;
    private final Consumer<Wire.DoorRequest> companionDoor;
    private State state = State.SEARCHING;
    private long deadline = System.nanoTime() + TIMEOUT;
    private long nextTick;
    private long nextSearch;
    private long nextCommand;
    private long command;
    private IsoDoor door;
    private int doorIndex;
    private int doorX, doorY, doorZ, doorOpenSprite;
    private PathTarget near;
    private PathTarget far;
    private BaseAction nativeAction;
    private KahluaTable nativeDoorAction;
    private boolean desiredOpen;
    private long revision;

    GameplaySession(WorldStream world, WalkingSession walking) throws IOException {
        this(world, walking, null);
    }

    GameplaySession(WorldStream world, WalkingSession walking, Consumer<Wire.DoorRequest> companionDoor) throws IOException {
        this.world = world;
        this.walking = walking;
        this.companionDoor = companionDoor;
        LuaManager.RunLua(ZomboidFileSystem.instance.getString("media/lua/client/TimedActions/ISTimedActionQueue.lua"));
        if (LuaManager.getFunctionObject("ISTimedActionQueue.add") == null
                || LuaManager.getFunctionObject("ISOpenCloseDoor.new") == null) {
            throw new IOException("Native door action or timed-action queue failed to load");
        }
        LoginSession.event("ENGINE_READY");
    }

    void tick(MovementTransport transport) throws IOException {
        long now = System.nanoTime();
        if (now < nextTick || state == State.IDLE) return;
        nextTick = now + TICK;
        if (now >= deadline) {
            interrupt("deadline-exceeded");
            return;
        }
        walking.tick(transport);
        switch (state) {
            case SEARCHING -> {
                if (now >= nextSearch) {
                    selectDoor();
                    nextSearch = now + Duration.ofSeconds(1).toNanos();
                }
            }
            case APPROACHING -> {
                if (walking.finished()) {
                    if (!walking.arrived()) interrupt("approach-blocked");
                    else beginDoorAction(true);
                }
            }
            case CROSSING -> {
                if (walking.finished()) {
                    if (!walking.arrived()) interrupt("crossing-blocked");
                    else beginDoorAction(false);
                }
            }
            case RUNNING, AWAITING_CONFIRMATION -> advanceDoorAction();
            case IDLE -> { }
        }
    }

    private void selectDoor() {
        var actor = walking.actor();
        int x = actor.getXi();
        int y = actor.getYi();
        int z = actor.getZi();
        var doors = new ArrayList<IsoDoor>();
        for (int dy = -SEARCH_RADIUS; dy <= SEARCH_RADIUS; dy++) {
            for (int dx = -SEARCH_RADIUS; dx <= SEARCH_RADIUS; dx++) {
                var square = world.cell().getGridSquare(x + dx, y + dy, z);
                if (square == null) continue;
                for (var object : square.getObjects()) {
                    if (object instanceof IsoDoor candidate && !candidate.isOpen() && !candidate.isBarricaded()
                            && !candidate.getSprite().getProperties().has(IsoPropertyType.GARAGE_DOOR)
                            && !candidate.getSprite().getProperties().has(IsoPropertyType.DOUBLE_DOOR)
                            && (companionDoor == null || candidate.getObjectIndex() <= 255 && candidate.getOpenSprite() != null)
                            && world.hasObjectBaseline(candidate)) {
                        doors.add(candidate);
                    }
                }
            }
        }
        doors.sort(Comparator.comparingDouble(candidate -> Math.hypot(candidate.getX() - x, candidate.getY() - y)));
        for (var candidate : doors) {
            var a = candidate.getSquare();
            var b = world.cell().getGridSquare(a.x - (candidate.isNorth() ? 0 : 1),
                    a.y - (candidate.isNorth() ? 1 : 0), z);
            if (b == null || !b.TreatAsSolidFloor() || b.isSolid() || b.isSolidTrans()) continue;
            if (walking.canReach(target(a))) {
                near = target(a);
                far = target(b);
            } else if (walking.canReach(target(b))) {
                near = target(b);
                far = target(a);
            } else continue;
            door = candidate;
            doorIndex = candidate.getObjectIndex();
            doorX = a.x;
            doorY = a.y;
            doorZ = a.z;
            if (companionDoor != null) doorOpenSprite = candidate.getOpenSprite().getID();
            var last = world.doorUpdate(door);
            revision = last == null ? 0 : last.revision();
            command = ++nextCommand;
            LoginSession.event("ACTION_QUEUED", command + " open " + identity());
            walking.start(near);
            transition(State.APPROACHING);
            return;
        }
    }

    private void beginDoorAction(boolean open) throws IOException {
        if (!validDoor() || door.isOpen() == open) {
            interrupt("door-state-changed");
            return;
        }
        var square = walking.actor().getCurrentSquare();
        if (square == null || square.z != doorZ || !target(square).equals(near) && !target(square).equals(far)) {
            interrupt("not-adjacent");
            return;
        }
        desiredOpen = open;
        var last = world.doorUpdate(door);
        if (companionDoor == null && (last == null ? 0 : last.revision()) != revision) {
            interrupt("door-changed-while-queued");
            return;
        }
        var actionClass = LuaManager.get("ISOpenCloseDoor");
        var result = LuaManager.caller.protectedCall(LuaManager.thread,
                LuaManager.getFunctionObject("ISOpenCloseDoor.new"), actionClass, walking.actor(), door);
        if (!result.isSuccess() || !(result.getFirst() instanceof KahluaTable action)) {
            throw new IOException("Could not construct the native ISOpenCloseDoor action");
        }
        if (companionDoor != null) {
            var create = action.rawget("create");
            action.rawset("create", (JavaFunction) (frame, count) -> {
                var created = LuaManager.caller.protectedCall(LuaManager.thread, create, action);
                if (!created.isSuccess() || !(action.rawget("action") instanceof LuaTimedActionNew nativeDoor)) {
                    throw new IllegalStateException("Could not create the companion door timed action");
                }
                nativeDoor.setCustomRemoteTimedActionSync(true);
                return 0;
            });
            nativeDoorAction = action;
        }
        transition(State.RUNNING);
        var queued = LuaManager.caller.protectedCall(LuaManager.thread,
                LuaManager.getFunctionObject("ISTimedActionQueue.add"), action);
        if (!queued.isSuccess() || walking.actor().getCharacterActions().isEmpty()) {
            throw new IOException("Native timed action failed to enter the player queue");
        }
        nativeAction = walking.actor().getCharacterActions().getFirst();
        LoginSession.event("ACTION_RUNNING", command + " " + identity());
    }

    private void advanceDoorAction() throws IOException {
        if (!validDoor()) {
            interrupt("door-invalidated");
            return;
        }
        if (nativeAction != null) {
            if (companionDoor != null && door.isOpen() == desiredOpen) {
                interrupt("door-state-changed");
                return;
            }
            if (!nativeAction.valid()) {
                interrupt("native-action-invalid");
                return;
            }
            if (!nativeAction.isStarted()) nativeAction.waitToStart();
            else nativeAction.update();
            if (nativeAction.forceStop) {
                interrupt("native-action-rejected");
                return;
            }
            if (nativeAction.finished() || nativeAction.forceComplete) {
                nativeAction.perform();
                walking.actor().getCharacterActions().remove(nativeAction);
                nativeAction = null;
                nativeDoorAction = null;
                transition(State.AWAITING_CONFIRMATION);
                LoginSession.event("ACTION_AWAITING_CONFIRMATION", Long.toString(command));
                if (companionDoor != null) {
                    companionDoor.accept(new Wire.DoorRequest(walking.actor().getOnlineID(), doorX, doorY, doorZ,
                            doorIndex, door.getSprite().getID(), desiredOpen));
                    return;
                }
            }
        }
        var update = world.doorUpdate(door);
        if (update != null && update.revision() > revision && update.actorId() != walking.actor().getOnlineID()) {
            interrupt("door-changed-by-other-actor");
            return;
        }
        if (nativeAction != null || update == null || update.revision() <= revision) return;
        if (update.open() != desiredOpen) {
            interrupt("server-did-not-change-door");
            return;
        }
        LoginSession.event("ACTION_SUCCEEDED", command + " " + (desiredOpen ? "open " : "close ") + identity());
        if (desiredOpen) {
            if (!walking.canStepTo(far)) {
                state = State.IDLE;
                LoginSession.event("ENGINE_WORKFLOW_FAILED", "opened-door-crossing-blocked");
                return;
            }
            revision = update.revision();
            command = ++nextCommand;
            LoginSession.event("ACTION_QUEUED", command + " close " + identity());
            walking.start(far);
            transition(State.CROSSING);
        } else {
            state = State.IDLE;
            if (walking.canStepTo(near)) {
                LoginSession.event("ENGINE_WORKFLOW_FAILED", "closed-door-collision-not-restored");
                return;
            }
            LoginSession.event("ENGINE_DOOR_SEQUENCE_COMPLETE", identity());
        }
    }

    private boolean validDoor() {
        if (companionDoor != null) {
            var square = world.cell().getGridSquare(doorX, doorY, doorZ);
            if (square == null || doorIndex >= square.getObjects().size()
                    || !(square.getObjects().get(doorIndex) instanceof IsoDoor current)
                    || current.getOpenSprite() == null || current.getOpenSprite().getID() != doorOpenSprite
                    || !world.hasObjectBaseline(current)) return false;
            door = current;
            if (nativeDoorAction != null) nativeDoorAction.rawset("item", door);
            return true;
        }
        return door != null && door.getSquare() != null && door.getObjectIndex() == doorIndex
                && world.cell().getGridSquare(door.getSquare().x, door.getSquare().y, door.getSquare().z) == door.getSquare();
    }

    private String identity() {
        return doorX + " " + doorY + " " + doorZ + " " + doorIndex;
    }

    void confirmCompanionDoor(boolean accepted) throws IOException {
        if (state != State.AWAITING_CONFIRMATION) throw new IOException("Unexpected door confirmation");
        if (accepted) advanceDoorAction();
        else interrupt("server-did-not-change-door");
    }

    private static PathTarget target(IsoGridSquare square) { return new PathTarget(square.x, square.y); }

    private void transition(State next) {
        state = next;
        deadline = System.nanoTime() + TIMEOUT;
    }

    void interrupt(String reason) {
        if (state == State.IDLE) return;
        boolean uncertain = (state == State.RUNNING || state == State.AWAITING_CONFIRMATION)
                && !"server-did-not-change-door".equals(reason);
        if (nativeAction != null) {
            walking.actor().StopAllActionQueue();
            nativeAction = null;
            nativeDoorAction = null;
        }
        walking.cancel();
        if (command == 0) LoginSession.event("ENGINE_IDLE", reason);
        else LoginSession.event("ACTION_FAILED", command + " " + reason + (uncertain ? " outcome-uncertain" : ""));
        state = State.IDLE;
    }

    @Override public void close() {
        if (state != State.IDLE && command != 0) {
            walking.cancel();
            // Transport may already be closed; never send a late cancellation.
            walking.actor().getCharacterActions().clear();
            LoginSession.event("ACTION_CANCELLED", command + " session-ended"
                    + (state == State.RUNNING || state == State.AWAITING_CONFIRMATION ? " outcome-uncertain" : ""));
        }
        if (LuaManager.get("ISTimedActionQueue") instanceof KahluaTable queueClass
                && queueClass.rawget("queues") instanceof KahluaTable queues) {
            queues.rawset(walking.actor(), null);
        }
        ActionManager.clear();
        state = State.IDLE;
    }

    private enum State { SEARCHING, APPROACHING, RUNNING, AWAITING_CONFIRMATION, CROSSING, IDLE }
}

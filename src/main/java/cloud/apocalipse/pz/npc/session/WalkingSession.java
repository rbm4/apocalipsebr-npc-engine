package cloud.apocalipse.pz.npc.session;

import cloud.apocalipse.pz.npc.bootstrap.ConnectionConfig.PathTarget;
import cloud.apocalipse.pz.npc.transport.MovementTransport;
import java.io.IOException;
import java.time.Duration;
import java.util.ArrayDeque;
import java.util.HashMap;
import java.util.Map;
import zombie.DummySoundManager;
import zombie.Lua.LuaEventManager;
import zombie.SoundManager;
import zombie.characters.IsoPlayer;
import zombie.characters.NetworkPlayerVariables;
import zombie.core.Core;
import zombie.core.network.ByteBufferReader;
import zombie.core.skinnedmodel.ModelManager;
import zombie.core.skinnedmodel.population.BeardStyles;
import zombie.core.skinnedmodel.population.HairStyles;
import zombie.core.skinnedmodel.population.PopTemplateManager;
import zombie.iso.IsoCell;
import zombie.iso.IsoGridSquare;
import zombie.network.GameClient;
import zombie.network.packets.character.PlayerPacket;

/** Same-floor walking over native square collision, with one owner for the actor and route. */
final class WalkingSession implements AutoCloseable {
    private static final int MAX_VISITED = 24 * 24;
    private static final float SPEED = 1.5f;
    private static final float STEP = SPEED / 20;
    private static final long TICK = Duration.ofMillis(50).toNanos();
    private static final int SEND_INTERVAL = 2;
    private static final int[][] DIRECTIONS = {{1, 0}, {0, 1}, {-1, 0}, {0, -1}};
    private final IsoCell cell;
    private final IsoPlayer actor;
    private PathTarget target;
    private String outcome;
    private final PlayerPacket update = new PlayerPacket();
    private final ArrayDeque<Tile> route = new ArrayDeque<>();
    private Tile from;
    private long nextTick;
    private int sendCounter;
    private boolean finished;

    WalkingSession(IsoCell cell, String username, CharacterAdmission.Spawn spawn,
            CharacterAdmission.Profile profile, PathTarget target) throws IOException {
        this.cell = cell;
        this.target = target;
        Core.soundDisabled = true;
        SoundManager.instance = new DummySoundManager();
        if (!ModelManager.instance.isCreated()) {
            HairStyles.init();
            BeardStyles.init();
            PopTemplateManager.instance.init();
        }
        LuaEventManager.triggerEvent("OnGameBoot");
        actor = new IsoPlayer(cell);
        try {
            actor.load(profile.data(), profile.version());
            actor.setUsername(username);
            actor.setOnlineID(spawn.onlineId());
            actor.bareHands.setID(spawn.bareHandsId());
            setPosition(spawn.x(), spawn.y(), spawn.z());
            if (!walkable(actor.getCurrentSquare()) || actor.isDead() || actor.isOnFloor() || actor.isAsleep()) {
                throw new IOException("Admitted profile is not standing on a supported streamed floor");
            }
            IsoPlayer.players[0] = actor;
            IsoPlayer.setInstance(actor);
            GameClient.IDToPlayerMap.put(spawn.onlineId(), actor);
            from = tile(actor.getX(), actor.getY());
            update.player.set(actor);
            update.hitVehicleId.set(null);
            if (target != null) {
                LoginSession.event("WALK_STARTED", coordinates());
            }
        } catch (IOException | RuntimeException error) {
            close();
            throw error;
        }
    }

    boolean finished() { return finished; }
    boolean moving() { return target != null && !finished; }
    boolean arrived() { return "WALK_ARRIVED".equals(outcome); }

    boolean canReach(PathTarget destination) {
        from = tile(actor.getX(), actor.getY());
        Tile tile = new Tile(destination.x(), destination.y());
        if (from.equals(tile)) return true;
        plan(tile, false);
        boolean found = !route.isEmpty();
        route.clear();
        return found;
    }

    boolean canStepTo(PathTarget destination) {
        var current = tile(actor.getX(), actor.getY());
        var next = new Tile(destination.x(), destination.y());
        return Math.abs(current.x() - next.x()) + Math.abs(current.y() - next.y()) == 1 && canCross(current, next);
    }

    void start(PathTarget destination) {
        if (moving()) throw new IllegalStateException("A route is already active");
        from = tile(actor.getX(), actor.getY());
        route.clear();
        target = destination;
        finished = false;
        outcome = null;
        LoginSession.event("WALK_STARTED", coordinates());
    }

    void cancel() {
        route.clear();
        target = null;
        finished = true;
        actor.setMoving(false);
    }

    IsoPlayer actor() { return actor; }

    void publishStationary(MovementTransport transport) throws IOException {
        sendPosition(transport, false, 0);
    }

    void tick(MovementTransport transport) throws IOException {
        long now = System.nanoTime();
        if (!moving() || now < nextTick) {
            return;
        }
        nextTick = now + TICK;
        if (route.isEmpty()) {
            Tile destination = new Tile(target.x(), target.y());
            if (from.equals(destination)) {
                finish(transport, "WALK_ARRIVED");
                return;
            }
            plan(destination, true);
            if (route.isEmpty()) {
                finish(transport, "WALK_BLOCKED");
                return;
            }
        }
        Tile next = route.getFirst();
        if (!canCross(from, next)) {
            // A server update may close an edge after planning. Keep the last accepted position.
            finish(transport, "WALK_BLOCKED");
            return;
        }
        float dx = next.x() + 0.5f - actor.getX();
        float dy = next.y() + 0.5f - actor.getY();
        float distance = (float) Math.hypot(dx, dy);
        actor.setForwardDirection(dx / distance, dy / distance);
        boolean atWaypoint = distance <= STEP;
        if (atWaypoint) {
            setPosition(next.x() + 0.5f, next.y() + 0.5f, actor.getZ());
            from = route.removeFirst();
            LoginSession.event("WALK_TILE", from.x() + " " + from.y());
        } else {
            setPosition(actor.getX() + STEP * dx / distance, actor.getY() + STEP * dy / distance, actor.getZ());
        }
        if (atWaypoint && route.isEmpty()) {
            finish(transport, "WALK_ARRIVED");
        } else if (atWaypoint || ++sendCounter >= SEND_INTERVAL) {
            sendPosition(transport, !atWaypoint, atWaypoint ? 0 : Math.max(0, distance - STEP));
            sendCounter = 0;
        }
    }

    private void plan(Tile destination, boolean publish) {
        if (!walkable(square(destination))) {
            return;
        }
        var open = new ArrayDeque<Tile>();
        Map<Tile, Tile> parent = new HashMap<>();
        open.add(from);
        parent.put(from, from);
        while (!open.isEmpty() && parent.size() <= MAX_VISITED) {
            Tile current = open.removeFirst();
            if (current.equals(destination)) {
                while (!current.equals(from)) {
                    route.addFirst(current);
                    current = parent.get(current);
                }
                if (publish) LoginSession.event("WALK_ROUTE", Integer.toString(route.size()));
                return;
            }
            for (int[] direction : DIRECTIONS) {
                Tile next = new Tile(current.x() + direction[0], current.y() + direction[1]);
                if (!parent.containsKey(next) && canCross(current, next)) {
                    parent.put(next, current);
                    open.addLast(next);
                }
            }
        }
    }

    private boolean canCross(Tile source, Tile destination) {
        IsoGridSquare square = square(source);
        return walkable(square) && walkable(square(destination))
                && !square.testCollideAdjacentAdvanced(destination.x() - source.x(), destination.y() - source.y(), 0, false);
    }

    private IsoGridSquare square(Tile tile) {
        return cell.getGridSquare(tile.x(), tile.y(), actor.getZi());
    }

    private static boolean walkable(IsoGridSquare square) {
        return square != null && square.TreatAsSolidFloor() && !square.isSolid() && !square.isSolidTrans() && !square.HasStairs();
    }

    private void setPosition(float x, float y, float z) {
        var next = cell.getGridSquare(x, y, z);
        var previous = actor.getCurrentSquare();
        if (previous != next && previous != null) {
            previous.getMovingObjects().remove(actor);
        }
        actor.setLastX(actor.getX());
        actor.setLastY(actor.getY());
        actor.setLastZ(actor.getZ());
        actor.setX(x);
        actor.setY(y);
        actor.setZ(z);
        actor.setCurrent(next);
        actor.setSquare(next);
        if (next != null && !next.getMovingObjects().contains(actor)) {
            next.getMovingObjects().add(actor);
        }
    }

    void detachForWorldRefresh() {
        var square = actor.getCurrentSquare();
        if (square != null) square.getMovingObjects().remove(actor);
        actor.setCurrent(null);
        actor.setSquare(null);
    }

    void reattachAfterWorldRefresh() throws IOException {
        setPosition(actor.getX(), actor.getY(), actor.getZ());
        if (actor.getCurrentSquare() == null) throw new IOException("Actor square disappeared from the companion view");
    }

    private void sendPosition(MovementTransport transport, boolean moving, float remaining) throws IOException {
        actor.setMoving(moving);
        var prediction = update.prediction;
        prediction.x = actor.getX();
        prediction.y = actor.getY();
        prediction.z = actor.getZ();
        prediction.direction = actor.getDirectionAngleRadians();
        prediction.moveDirection = prediction.direction;
        prediction.distance = moving ? (byte) Math.min(2, (int) (remaining * 8)) : 0;
        prediction.type = (byte) (prediction.distance > 0 ? 1 : 0);
        prediction.speed = moving ? SPEED : 0;
        var flags = NetworkPlayerVariables.getBooleanVariables(actor);
        flags.set(NetworkPlayerVariables.Flags.hasDeferredMovement, moving);
        update.booleanVariables = flags.asShort();
        transport.sendMovement(update);
    }

    boolean receiveCorrection(MovementTransport transport, ByteBufferReader packet) throws IOException {
        if (packet.getShort() != actor.getOnlineID()) {
            return false;
        }
        reconcilePosition(packet.getFloat(), packet.getFloat(), packet.getFloat());
        publishStationary(transport);
        reportCorrection();
        return true;
    }

    void reconcilePosition(float x, float y, float z) throws IOException {
        if (!Float.isFinite(x) || !Float.isFinite(y) || !Float.isFinite(z)) {
            throw new IOException("Server sent a non-finite movement correction");
        }
        setPosition(x, y, z);
        finishRoute(target == null ? "PLAYER_CORRECTED" : "WALK_CORRECTED");
        actor.setMoving(false);
    }

    void reportCorrection() {
        LoginSession.event(outcome, coordinates());
    }

    private void finish(MovementTransport transport, String outcome) throws IOException {
        finishRoute(outcome);
        publishStationary(transport);
        LoginSession.event(outcome, coordinates());
    }

    private void finishRoute(String outcome) {
        route.clear();
        finished = true;
        this.outcome = outcome;
    }

    private String coordinates() {
        return actor.getX() + " " + actor.getY() + " " + actor.getZ();
    }

    @Override public void close() {
        if (actor.getCurrentSquare() != null) {
            actor.getCurrentSquare().getMovingObjects().remove(actor);
        }
        cell.getObjectList().remove(actor);
        cell.getAddList().remove(actor);
        GameClient.IDToPlayerMap.remove(actor.getOnlineID(), actor);
        if (IsoPlayer.players[0] == actor) {
            IsoPlayer.players[0] = null;
            IsoPlayer.setInstance(null);
        }
    }

    private static Tile tile(float x, float y) {
        return new Tile((int) Math.floor(x), (int) Math.floor(y));
    }

    private record Tile(int x, int y) { }
}

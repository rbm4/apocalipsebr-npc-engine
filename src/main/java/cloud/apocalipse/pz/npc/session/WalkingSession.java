package cloud.apocalipse.pz.npc.session;

import cloud.apocalipse.pz.agent.features.npc.movement.MovementGrid;
import cloud.apocalipse.pz.agent.features.npc.movement.MovementPrediction;
import cloud.apocalipse.pz.locomotion.NativeHumanStride;
import cloud.apocalipse.pz.locomotion.HumanStairGeometry;
import cloud.apocalipse.pz.agent.features.npc.walking.WalkingPattern;
import cloud.apocalipse.pz.npc.bootstrap.ConnectionConfig.PathTarget;
import cloud.apocalipse.pz.npc.transport.MovementTransport;
import cloud.apocalipse.pz.companion.Wire;
import java.io.IOException;
import java.time.Duration;
import java.util.ArrayDeque;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.function.Predicate;
import zombie.DummySoundManager;
import zombie.Lua.LuaEventManager;
import zombie.SoundManager;
import zombie.characters.IsoPlayer;
import zombie.characters.NetworkPlayerVariables;
import zombie.core.Core;
import zombie.core.properties.IsoPropertyType;
import zombie.core.network.ByteBufferReader;
import zombie.core.skinnedmodel.ModelManager;
import zombie.core.skinnedmodel.population.BeardStyles;
import zombie.core.skinnedmodel.population.HairStyles;
import zombie.core.skinnedmodel.population.PopTemplateManager;
import zombie.iso.IsoCell;
import zombie.iso.IsoGridSquare;
import zombie.iso.LosUtil;
import zombie.iso.objects.IsoDoor;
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
    private NativeHumanStride companionStride;
    private boolean alifeGaits;
    private Predicate<IsoDoor> doorBaseline;
    private Wire.DoorRequest waitingDoor;
    private long companionStepTime, lastPublication;
    private float acknowledgedX, acknowledgedY, publishedX, publishedY;
    private float cornerX, cornerY;
    private boolean awaitingCorner, nativeStrideReported;
    // Keep coalesced straight samples within one tile of the last acknowledgment.
    private static final double COMPANION_LEAD = 0.99;
    private Wire.Gait companionGait = Wire.Gait.WALK;
    private HumanStairGeometry stairFlight;
    private PathTarget floorGoal;
    private boolean stairAscending, onStairs;
    private float stairProgress;
    private Wire.Gait floorGait;

    /** Plan a flat approach to a validated flight, retaining the requested floor goal. */
    boolean startAcrossFloors(double x, double y, int z, Wire.Gait gait) {
        if (moving() || !Double.isFinite(x) || !Double.isFinite(y) || Math.abs(z - actor.getZi()) > 8
                || Math.hypot(x - actor.getX(), y - actor.getY()) > 24) return false;
        if (z == actor.getZi()) return false;
        boolean up = z > actor.getZi();
        HumanStairGeometry best = null;
        double bestCost = Double.POSITIVE_INFINITY;
        int cx = (int)Math.floor(actor.getX()), cy = (int)Math.floor(actor.getY()), floor = actor.getZi();
        for (int sx = cx - 24; sx <= cx + 24; sx++) {
            for (int sy = cy - 24; sy <= cy + 24; sy++) {
                var flight = HumanStairGeometry.atTop(cell, cell.getGridSquare(sx, sy, up ? floor : floor - 1));
                if (flight == null) continue;
                int entry = up ? 0 : 4, exit = up ? 4 : 0;
                double cost = Math.hypot(flight.squareX(entry) - cx, flight.squareY(entry) - cy)
                        + Math.hypot(flight.squareX(exit) - x, flight.squareY(exit) - y);
                if (cost >= bestCost) continue;
                var entryTarget = new PathTarget(flight.squareX(entry), flight.squareY(entry));
                if (!canReach(entryTarget)) continue;
                best = flight;
                bestCost = cost;
            }
        }
        if (best == null) return false;
        int entry = up ? 0 : 4;
        start(new PathTarget(best.squareX(entry), best.squareY(entry)), gait);
        stairFlight = best;
        stairAscending = up;
        floorGoal = new PathTarget((int)Math.floor(x), (int)Math.floor(y));
        floorGoalZ = z;
        floorGait = gait;
        return true;
    }

    java.util.List<PathTarget> downstairsLandings() {
        var candidates = new java.util.ArrayList<PathTarget>();
        int lower = actor.getZi() - 1;
        int cx = actor.getXi(), cy = actor.getYi();
        for (int sx = cx - 12; sx <= cx + 12; sx++) {
            for (int sy = cy - 12; sy <= cy + 12; sy++) {
                var flight = HumanStairGeometry.atTop(cell, cell.getGridSquare(sx, sy, lower));
                if (flight == null) continue;
                int x = flight.squareX(0), y = flight.squareY(0);
                if (walkable(cell.getGridSquare(x, y, lower))) candidates.add(new PathTarget(x, y));
            }
        }
        return candidates;
    }

    private int floorGoalZ;
    boolean crossingStairs() { return onStairs; }

    WalkingSession(IsoCell cell, String username, CharacterAdmission.Spawn spawn,
            CharacterAdmission.Profile profile, PathTarget target) throws IOException {
        this(cell, username, spawn, profile, target, 0);
    }

    WalkingSession(IsoCell cell, String username, CharacterAdmission.Spawn spawn,
            CharacterAdmission.Profile profile, PathTarget target, int slot) throws IOException {
        this.cell = cell;
        this.target = target;
        Core.soundDisabled = true;
        SoundManager.instance = new DummySoundManager();
        if (!ModelManager.instance.isCreated()) {
            HairStyles.init();
            BeardStyles.init();
            PopTemplateManager.instance.init();
        }
        if (slot == 0) LuaEventManager.triggerEvent("OnGameBoot");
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
            actor.playerIndex = slot;
            IsoPlayer.players[slot] = actor;
            if (slot == 0) IsoPlayer.setInstance(actor);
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

    WalkingPattern.World walkingWorld() {
        return new WalkingPattern.World() {
            public boolean walkable(MovementGrid.Tile tile) {
                return WalkingSession.walkable(square(new WalkingSession.Tile(tile.x(), tile.y())));
            }
            public boolean connected(MovementGrid.Tile from, MovementGrid.Tile to) {
                return canCross(new WalkingSession.Tile(from.x(), from.y()), new WalkingSession.Tile(to.x(), to.y()));
            }
            public Predicate<MovementGrid.Tile> buildingScope(MovementGrid.Tile home) {
                return tile -> false; // Building identity has not been reconstructed by the companion.
            }
        };
    }

    void enableCompanionLocomotion(boolean alifeGaits) {
        companionStride = new NativeHumanStride(actor, true);
        this.alifeGaits = alifeGaits;
        acknowledgedX = publishedX = actor.getX();
        acknowledgedY = publishedY = actor.getY();
    }

    void enableRouteDoors(Predicate<IsoDoor> hasBaseline) {
        doorBaseline = hasBaseline;
    }

    Wire.DoorRequest waitingDoor() { return waitingDoor; }

    boolean settleRouteDoor(boolean confirmed) {
        if (waitingDoor == null) return false;
        waitingDoor = null;
        if (confirmed && !route.isEmpty() && canCross(from, route.getFirst())) return true;
        finishRoute("WALK_BLOCKED");
        LoginSession.event(outcome, coordinates());
        return false;
    }

    void acknowledgeMovement(float x, float y) {
        acknowledgedX = x;
        acknowledgedY = y;
        if (awaitingCorner && cornerX == x && cornerY == y) awaitingCorner = false;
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

    boolean tacticalRoute(double fromX, double fromY, double fromZ,
            double toX, double toY, double toZ) {
        int steps = tacticalSteps(fromX, fromY, fromZ, toX, toY, toZ);
        if (steps < 0 || !tacticalSquaresLoaded(fromX, fromY, toX, toY, steps, true)) return false;
        try {
            if (LosUtil.lineClear(cell, (int)Math.floor(fromX), (int)Math.floor(fromY), actor.getZi(),
                    (int)Math.floor(toX), (int)Math.floor(toY), actor.getZi(), false)
                    != LosUtil.TestResults.Clear) return false;
            int previousX = (int)Math.floor(fromX);
            int previousY = (int)Math.floor(fromY);
            IsoGridSquare previous = cell.getGridSquare(previousX, previousY, actor.getZi());
            for (int index = 1; index <= steps; index++) {
                double fraction = (double)index / steps;
                int nextX = (int)Math.floor(fromX + (toX - fromX) * fraction);
                int nextY = (int)Math.floor(fromY + (toY - fromY) * fraction);
                if (nextX == previousX && nextY == previousY) continue;
                IsoGridSquare next = cell.getGridSquare(nextX, nextY, actor.getZi());
                if (previous.getDoorTo(next) instanceof IsoDoor
                        || previous.testCollideAdjacentAdvanced(nextX - previousX, nextY - previousY, 0, false)) {
                    return false;
                }
                previousX = nextX;
                previousY = nextY;
                previous = next;
            }
            return true;
        } catch (RuntimeException | LinkageError failure) {
            return false;
        }
    }

    String tacticalSight(double fromX, double fromY, double fromZ,
            double toX, double toY, double toZ) {
        int steps = tacticalSteps(fromX, fromY, fromZ, toX, toY, toZ);
        if (steps < 0 || !tacticalSquaresLoaded(fromX, fromY, toX, toY, steps, false)) return null;
        try {
            var result = LosUtil.lineClear(cell, (int)Math.floor(fromX), (int)Math.floor(fromY), actor.getZi(),
                    (int)Math.floor(toX), (int)Math.floor(toY), actor.getZi(), false);
            if (result == LosUtil.TestResults.Blocked
                    || result == LosUtil.TestResults.ClearThroughClosedDoor) return "blocked";
            return result == LosUtil.TestResults.Clear ? "clear" : null;
        } catch (RuntimeException | LinkageError failure) {
            return null;
        }
    }

    private int tacticalSteps(double fromX, double fromY, double fromZ,
            double toX, double toY, double toZ) {
        if (!Double.isFinite(fromX) || !Double.isFinite(fromY) || !Double.isFinite(fromZ)
                || !Double.isFinite(toX) || !Double.isFinite(toY) || !Double.isFinite(toZ)
                || fromZ != actor.getZi() || toZ != actor.getZi()) return -1;
        double distance = Math.hypot(toX - fromX, toY - fromY);
        if (!Double.isFinite(distance) || distance > 18) return -1;
        return Math.max(1, (int)Math.ceil(distance * 4));
    }

    private boolean tacticalSquaresLoaded(double fromX, double fromY, double toX, double toY,
            int steps, boolean requireWalkable) {
        for (int index = 0; index <= steps; index++) {
            double fraction = (double)index / steps;
            IsoGridSquare square = cell.getGridSquare(
                    (int)Math.floor(fromX + (toX - fromX) * fraction),
                    (int)Math.floor(fromY + (toY - fromY) * fraction), actor.getZi());
            if (square == null || requireWalkable && !walkable(square)) return false;
        }
        return true;
    }

    void start(PathTarget destination) {
        start(destination, Wire.Gait.WALK);
    }

    void start(PathTarget destination, Wire.Gait gait) {
        if (moving()) throw new IllegalStateException("A route is already active");
        companionPace(gait);
        from = tile(actor.getX(), actor.getY());
        route.clear();
        target = destination;
        finished = false;
        outcome = null;
        companionStepTime = 0;
        awaitingCorner = false;
        LoginSession.event("WALK_STARTED", coordinates());
    }

    void companionPace(Wire.Gait gait) {
        companionGait = gait;
        lastCompanionSpeed = gait.fallbackSpeed();
    }

    boolean startRoute(List<MovementGrid.Tile> planned) {
        if (moving() || planned.size() < 2) return false;
        var current = tile(actor.getX(), actor.getY());
        if (planned.getFirst().x() != current.x() || planned.getFirst().y() != current.y()) return false;
        var path = new ArrayDeque<Tile>();
        for (var step : planned.subList(1, planned.size())) {
            var next = new Tile(step.x(), step.y());
            if (Math.abs(current.x() - next.x()) + Math.abs(current.y() - next.y()) != 1 || !canCross(current, next)) {
                return false;
            }
            path.add(next);
            current = next;
        }
        start(new PathTarget(current.x(), current.y()));
        route.addAll(path);
        LoginSession.event("WALK_ROUTE", Integer.toString(route.size()));
        return true;
    }

    void cancel() {
        route.clear();
        waitingDoor = null;
        if (onStairs) {
            floorGoal = null;
            stairAscending = stairProgress >= 2;
            stopCompanionStride();
            return;
        }
        target = null;
        finished = true;
        awaitingCorner = false;
        stairFlight = null;
        floorGoal = null;
        onStairs = false;
        stopCompanionStride();
        actor.setMoving(false);
    }

    IsoPlayer actor() { return actor; }

    void publishStationary(MovementTransport transport) throws IOException {
        sendPosition(transport, false, 0);
    }

    void tick(MovementTransport transport) throws IOException {
        if (companionStride != null) {
            tickCompanion(transport);
            return;
        }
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

    /** Advance the native stride on the simulation owner, with a bounded lead over accepted position. */
    private void tickCompanion(MovementTransport transport) throws IOException {
        long now = System.nanoTime();
        if (!moving() || waitingDoor != null || now < nextTick) return;
        nextTick = now + TICK;
        float elapsed = companionStepTime == 0 ? 0.05F : (float)Math.clamp((now - companionStepTime) / 1e9, 0, 0.15);
        companionStepTime = now;
        if (awaitingCorner) return;
        if (stairFlight != null && (onStairs || from.equals(new Tile(target.x(), target.y())))) {
            tickStairs(transport, elapsed);
            return;
        }
        if (route.isEmpty()) {
            Tile destination = new Tile(target.x(), target.y());
            if (from.equals(destination)) { finish(transport, "WALK_ARRIVED"); return; }
            plan(destination, true);
            if (route.isEmpty()) { finish(transport, "WALK_BLOCKED"); return; }
        }
        double lead = COMPANION_LEAD - Math.hypot(actor.getX() - acknowledgedX, actor.getY() - acknowledgedY);
        if (lead <= 0.001) {
            publishCompanionProgress(transport, now, false, 0);
            return;
        }
        Tile first = route.getFirst();
        face(first);
        actor.setMoving(true);
        applyCompanionGait(companionGait);
        String animationState = switch (companionGait) {
            case RUN -> "run";
            case SPRINT -> "sprint";
            default -> "movement";
        };
        double stride = companionStride.distance(animationState, elapsed, companionGait.fallbackSpeed());
        if (companionStride.usedNativeDisplacement() && !nativeStrideReported) {
            nativeStrideReported = true;
            LoginSession.event("NATIVE_STRIDE_ACTIVE");
        }
        float speed = elapsed > 0 ? (float)Math.min(stride / elapsed, companionGait.speedLimit()) : 0;
        double remaining = Math.min(lead, speed * elapsed);
        boolean force = false;
        while (remaining > 0.0001 && !route.isEmpty()) {
            Tile next = route.getFirst();
            if (!canCross(from, next)) {
                var door = routeDoor(from, next);
                if (door == null) finish(transport, "WALK_BLOCKED");
                else {
                    var square = door.getSquare();
                    waitingDoor = new Wire.DoorRequest(actor.getOnlineID(), square.x, square.y, square.z,
                            door.getObjectIndex(), door.getSprite().getID(), true);
                    stopCompanionStride();
                    publishStationary(transport);
                }
                return;
            }
            float dx = next.x() + 0.5F - actor.getX(), dy = next.y() + 0.5F - actor.getY();
            double distance = Math.hypot(dx, dy);
            double step = Math.min(remaining, distance);
            if (distance > 0.0001) {
                face(next);
                if (step < distance) {
                    setPosition((float)(actor.getX() + dx * step / distance), (float)(actor.getY() + dy * step / distance), actor.getZ());
                    break;
                }
            }
            setPosition(next.x() + 0.5F, next.y() + 0.5F, actor.getZ());
            Tile previous = from;
            from = route.removeFirst();
            LoginSession.event("WALK_TILE", from.x() + " " + from.y());
            remaining -= step;
            if (route.isEmpty()) {
                if (stairFlight != null) publishCompanionProgress(transport, now, true, speed);
                else finish(transport, "WALK_ARRIVED");
                return;
            }
            Tile following = route.getFirst();
            if (next.x() - previous.x() != following.x() - next.x() || next.y() - previous.y() != following.y() - next.y()) {
                // Preserve the exact corner in the authoritative stream; never coalesce across a turn.
                cornerX = actor.getX();
                cornerY = actor.getY();
                awaitingCorner = cornerX != acknowledgedX || cornerY != acknowledgedY;
                face(following);
                force = true;
                break;
            }
        }
        publishCompanionProgress(transport, now, force, speed);
    }

    private void tickStairs(MovementTransport transport, float elapsed) throws IOException {
        if (actor.getX() != acknowledgedX || actor.getY() != acknowledgedY) {
            if (publishedX != actor.getX() || publishedY != actor.getY()) {
                sendPrediction(transport, true, 2, 0);
                publishedX = actor.getX();
                publishedY = actor.getY();
            }
            return;
        }
        if (!onStairs) {
            companionPace(Wire.Gait.WALK);
            int entry = stairAscending ? 0 : 4;
            float entryX = stairFlight.squareX(entry) + .5F;
            float entryY = stairFlight.squareY(entry) + .5F;
            float dx = entryX - actor.getX(), dy = entryY - actor.getY();
            float distance = (float)Math.hypot(dx, dy);
            if (distance > .001F) {
                float fraction = Math.min(1, 2 * elapsed / distance);
                actor.setDirectionAngle((float)Math.toDegrees(Math.atan2(dy, dx)));
                setPosition(actor.getX() + dx * fraction, actor.getY() + dy * fraction, actor.getZ());
                sendPrediction(transport, true, 2, 0);
                publishedX = actor.getX();
                publishedY = actor.getY();
                return;
            }
            onStairs = true;
            stairProgress = stairAscending ? 0 : 4;
        }
        float end = stairAscending ? 4 : 0;
        if (stairProgress == end) {
            onStairs = false;
            stairFlight = null;
            PathTarget goal = floorGoal;
            int goalZ = floorGoalZ;
            Wire.Gait gait = floorGait;
            floorGoal = null;
            if (goal == null) {
                finish(transport, "WALK_BLOCKED");
                return;
            }
            from = tile(actor.getX(), actor.getY());
            route.clear();
            target = null;
            if (actor.getZi() != goalZ) {
                if (!startAcrossFloors(goal.x(), goal.y(), goalZ, gait)) finish(transport, "WALK_BLOCKED");
            } else {
                start(goal, gait);
            }
            return;
        }
        float step = Math.min(.15F, 2 * elapsed);
        float next = stairAscending ? Math.min(end, stairProgress + step) : Math.max(end, stairProgress - step);
        var position = stairFlight.position(cell, next);
        if (position == null) {
            finish(transport, "WALK_BLOCKED");
            return;
        }
        actor.setDirectionAngle((float)Math.toDegrees(Math.atan2(
                stairFlight.dy() * (stairAscending ? 1 : -1), stairFlight.dx() * (stairAscending ? 1 : -1))));
        setPosition(position.x(), position.y(), position.z(), position.square());
        stairProgress = next;
        sendPrediction(transport, true, 2, 0);
        publishedX = actor.getX();
        publishedY = actor.getY();
    }

    private void face(Tile destination) {
        double dx = destination.x() + 0.5 - actor.getX(), dy = destination.y() + 0.5 - actor.getY();
        if (Math.hypot(dx, dy) > 0.0001) actor.setDirectionAngle((float)Math.toDegrees(Math.atan2(dy, dx)));
    }

    private float lastCompanionSpeed = Wire.Gait.WALK.fallbackSpeed();

    private void publishCompanionProgress(MovementTransport transport, long now, boolean force, float speed) throws IOException {
        if (speed > 0) lastCompanionSpeed = speed;
        if (publishedX == actor.getX() && publishedY == actor.getY()) return;
        if (!force && now - lastPublication < TICK) return;
        int units = companionPredictionUnits(lastCompanionSpeed);
        sendPrediction(transport, true, lastCompanionSpeed, units);
        publishedX = actor.getX();
        publishedY = actor.getY();
        lastPublication = now;
    }

    private int companionPredictionUnits(float speed) {
        Tile first = route.peekFirst();
        if (first == null || !canCross(from, first)) return 0;
        double dx = first.x() + 0.5 - actor.getX(), dy = first.y() + 0.5 - actor.getY();
        double distance = Math.hypot(dx, dy);
        if (distance < 0.0001) return 0;
        double headingX = dx / distance, headingY = dy / distance;
        Tile previous = first;
        for (Tile next : route) {
            if (next.equals(first)) continue;
            if ((next.x() - previous.x()) * headingX + (next.y() - previous.y()) * headingY < 0.999
                    || !canCross(previous, next)) break;
            distance += 1;
            previous = next;
            if (distance >= speed + 0.15) break;
        }
        return MovementPrediction.units(distance, speed, MovementPrediction.COMPANION_MAX_UNITS);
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
                if (!parent.containsKey(next) && (canCross(current, next) || routeDoor(current, next) != null)) {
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

    private IsoDoor routeDoor(Tile source, Tile destination) {
        if (doorBaseline == null) return null;
        var near = square(source);
        var far = square(destination);
        if (!walkable(near) || !walkable(far) || !(near.getDoorTo(far) instanceof IsoDoor door)
                || door.isOpen() || door.isBarricaded() || door.getSprite() == null || door.getOpenSprite() == null
                || door.getObjectIndex() < 0 || door.getObjectIndex() > 255) return null;
        var properties = door.getSprite().getProperties();
        return !properties.has(IsoPropertyType.GARAGE_DOOR) && !properties.has(IsoPropertyType.DOUBLE_DOOR)
                && doorBaseline.test(door) ? door : null;
    }

    private IsoGridSquare square(Tile tile) {
        return cell.getGridSquare(tile.x(), tile.y(), actor.getZi());
    }

    boolean walkablePosition(double x, double y, double z) {
        return Double.isFinite(x) && Double.isFinite(y) && z == actor.getZi()
                && walkable(cell.getGridSquare((int) Math.floor(x), (int) Math.floor(y), actor.getZi()));
    }

    private static boolean walkable(IsoGridSquare square) {
        return square != null && square.TreatAsSolidFloor() && !square.isSolid() && !square.isSolidTrans() && !square.HasStairs();
    }

    private void setPosition(float x, float y, float z) {
        setPosition(x, y, z, cell.getGridSquare(x, y, z));
    }

    private void setPosition(float x, float y, float z, IsoGridSquare next) {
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
        sendPrediction(transport, moving, moving ? SPEED : 0, moving ? Math.min(2, (int)(remaining * 8)) : 0);
    }

    private void sendPrediction(MovementTransport transport, boolean moving, float speed, int units) throws IOException {
        actor.setMoving(moving);
        if (alifeGaits) applyCompanionGait(moving ? companionGait : Wire.Gait.IDLE);
        var prediction = update.prediction;
        prediction.x = actor.getX();
        prediction.y = actor.getY();
        prediction.z = actor.getZ();
        prediction.direction = actor.getDirectionAngleRadians();
        prediction.moveDirection = prediction.direction;
        prediction.distance = moving ? (byte)units : 0;
        prediction.type = (byte) (prediction.distance > 0 ? 1 : 0);
        prediction.speed = moving ? speed : 0;
        var flags = NetworkPlayerVariables.getBooleanVariables(actor);
        flags.set(NetworkPlayerVariables.Flags.hasDeferredMovement, moving);
        if (alifeGaits) {
            flags.set(NetworkPlayerVariables.Flags.isRunning, moving && companionGait == Wire.Gait.RUN);
            flags.set(NetworkPlayerVariables.Flags.isSprinting, moving && companionGait == Wire.Gait.SPRINT);
            flags.set(NetworkPlayerVariables.Flags.isSneaking, moving && companionGait == Wire.Gait.SNEAK);
        }
        update.booleanVariables = flags.asShort();
        transport.sendMovement(update);
    }

    private void applyCompanionGait(Wire.Gait gait) {
        actor.setRunning(gait == Wire.Gait.RUN);
        actor.setSprinting(gait == Wire.Gait.SPRINT);
        if (alifeGaits) {
            actor.setSneaking(gait == Wire.Gait.SNEAK);
            // The detached player never runs updateMovement to fill this blend input.
            actor.setVariable("WalkSpeed", gait == Wire.Gait.IDLE ? 0F : 1F);
        }
    }

    private void stopCompanionStride() {
        if (companionStride == null) return;
        companionStride.stop();
        applyCompanionGait(Wire.Gait.IDLE);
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
        acknowledgeMovement(x, y);
        publishedX = x;
        publishedY = y;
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
        waitingDoor = null;
        finished = true;
        awaitingCorner = false;
        stairFlight = null;
        floorGoal = null;
        onStairs = false;
        stopCompanionStride();
        this.outcome = outcome;
    }

    private String coordinates() {
        return actor.getX() + " " + actor.getY() + " " + actor.getZ();
    }

    @Override public void close() {
        if (companionStride != null) companionStride.close();
        if (actor.getCurrentSquare() != null) {
            actor.getCurrentSquare().getMovingObjects().remove(actor);
        }
        cell.getObjectList().remove(actor);
        cell.getAddList().remove(actor);
        GameClient.IDToPlayerMap.remove(actor.getOnlineID(), actor);
        if (IsoPlayer.players[actor.playerIndex] == actor) {
            IsoPlayer.players[actor.playerIndex] = null;
            if (IsoPlayer.getInstance() == actor) IsoPlayer.setInstance(IsoPlayer.players[0]);
        }
    }

    private static Tile tile(float x, float y) {
        return new Tile((int) Math.floor(x), (int) Math.floor(y));
    }

    private record Tile(int x, int y) { }
}

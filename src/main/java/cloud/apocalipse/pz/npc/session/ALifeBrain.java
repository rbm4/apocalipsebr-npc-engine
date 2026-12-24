package cloud.apocalipse.pz.npc.session;

import cloud.apocalipse.pz.companion.ObservationWire;
import cloud.apocalipse.pz.companion.ActionWire;
import cloud.apocalipse.pz.companion.SelfCareWire;
import cloud.apocalipse.pz.companion.Wire;
import cloud.apocalipse.pz.npc.bootstrap.ConnectionConfig.PathTarget;
import cloud.apocalipse.pz.npc.content.ALifeLua;
import cloud.apocalipse.pz.npc.transport.MovementTransport;
import java.io.IOException;
import java.nio.file.Path;
import java.util.Locale;
import java.util.function.Predicate;
import se.krka.kahlua.vm.JavaFunction;
import se.krka.kahlua.vm.KahluaTable;
import zombie.GameTime;

/** A-Life's scheduler and ledger choose actions; the companion transport owns execution. */
final class ALifeBrain implements AutoCloseable {
    private static final double[] RETREAT_SCALES = {1, 0.6, 0.35, 0.2};
    private final WalkingSession walking;
    private final ALifeLua lua;
    private final KahluaTable runtime;
    private final ALifeSelfCare selfCare;
    private final long started = System.nanoTime();
    private final int floor;
    private boolean routeActive;
    private boolean stopRequested;
    private Double requestedFacing;
    private Double pendingFacingConfirmation;
    private long lastFacingSentAt;
    private String lastVitals;
    private Wire.Gait requestedGait = Wire.Gait.WALK;
    private KahluaTable observation;
    private long observationSentAt;
    private final ALifeNeedsCache needs = new ALifeNeedsCache();
    private boolean careMovementConfirmed;
    private boolean hasObservationTimestamp;
    private String contactIdentity;
    private String routeStatus = "idle";
    private String lastState = "";
    private long nextOperation;
    private ActionWire.Request activeDoor;
    private volatile ActionWire.Request queuedDoor;

    ALifeBrain(WalkingSession walking) throws IOException {
        this.walking = walking;
        var actor = walking.actor();
        selfCare = new ALifeSelfCare(actor.getOnlineID());
        floor = actor.getZi();
        lua = new ALifeLua(Path.of("stdlib.lua"));
        var callbacks = lua.table();
        callbacks.rawset("start", (JavaFunction) (frame, count) -> frame.push(count == 4
                && frame.get(0) instanceof Double x && frame.get(1) instanceof Double y
                && frame.get(2) instanceof Double z && frame.get(3) instanceof String pace && start(x, y, z, pace)));
        callbacks.rawset("setPace", (JavaFunction) (frame, count) ->
                frame.push(count == 1 && frame.get(0) instanceof String pace && setPace(pace)));
        callbacks.rawset("status", (JavaFunction) (frame, count) -> frame.push(routeStatus));
        callbacks.rawset("face", (JavaFunction) (frame, count) -> frame.push(count == 2
                && frame.get(0) instanceof Double x && frame.get(1) instanceof Double y && face(x, y)));
        callbacks.rawset("cancel", (JavaFunction) (frame, count) -> {
            cancel();
            return frame.push(true);
        });
        callbacks.rawset("selfCare", (JavaFunction) (frame, count) -> {
            Object wishValue = count == 2 ? frame.get(0) : null;
            String wish = wishValue instanceof String value ? value : null;
            boolean safe = count == 2 && Boolean.TRUE.equals(frame.get(1))
                    && !walking.moving() && !routeActive && activeDoor == null && careMovementConfirmed;
            return frame.push(selfCare.tick(wish, safe, System.nanoTime()));
        });
        callbacks.rawset("retreatTarget", (JavaFunction) (frame, count) -> frame.push(
                count == 4 && frame.get(0) instanceof Double x && frame.get(1) instanceof Double y
                        && frame.get(2) instanceof Double threatX && frame.get(3) instanceof Double threatY
                        ? retreatTarget(x, y, threatX, threatY) : null));
        callbacks.rawset("loadedAt", (JavaFunction) (frame, count) -> frame.push(count == 3
                && frame.get(0) instanceof Double x && frame.get(1) instanceof Double y
                && frame.get(2) instanceof Double z && walking.walkablePosition(x, y, z)));
        runtime = (KahluaTable) lua.call(lua.require("HeadlessNPC/DecisionRuntime"),
                actor.getUsername(), (double) actor.getX(), (double) actor.getY(), (double) floor, callbacks,
                GameTime.getInstance().getWorldAgeHours(), (double) GameTime.getInstance().getMonth(),
                (double) GameTime.getInstance().getNightsSurvived(), (double) GameTime.getInstance().getTimeOfDay());
        LoginSession.event("ALIFE_READY", Short.toString(actor.getOnlineID()));
        LoginSession.event("ALIFE_DECISION_LOOP_READY");
        LoginSession.event("ENGINE_READY");
    }

    boolean validAnchor(ALifeControl.Anchor anchor, boolean limitDistance) {
        var actor = walking.actor();
        return walking.walkablePosition(anchor.x(), anchor.y(), anchor.z())
                && (!limitDistance || Math.hypot(anchor.x() + 0.5 - actor.getX(), anchor.y() + 0.5 - actor.getY()) <= 18);
    }

    boolean isSelf(String name) { return walking.actor().getUsername().equalsIgnoreCase(name); }

    void applyControl(String profile, ALifeControl.Kind order, ALifeControl.Anchor anchor, String leader) throws IOException {
        KahluaTable home = anchor == null ? null : point(anchor.x() + 0.5, anchor.y() + 0.5, anchor.z());
        if (!Boolean.TRUE.equals(lua.call(runtime.rawget("profile"), profile, home))) {
            throw new IOException("A-Life rejected the selected profile");
        }
        var actor = walking.actor();
        KahluaTable orderAnchor = order == ALifeControl.Kind.HOLD ? point(actor.getX(), actor.getY(), actor.getZ()) : home;
        if (!Boolean.TRUE.equals(lua.call(runtime.rawget("order"), order.name().toLowerCase(Locale.ROOT),
                orderAnchor, null, leader == null ? null : leader.toLowerCase(Locale.ROOT)))) {
            throw new IOException("A-Life rejected the selected order");
        }
    }

    KahluaTable controlStatus() throws IOException { return (KahluaTable) lua.call(runtime.rawget("status")); }

    private KahluaTable point(double x, double y, double z) {
        var point = lua.table();
        point.rawset("x", x);
        point.rawset("y", y);
        point.rawset("z", z);
        return point;
    }

    private static Wire.Gait routeGait(String pace) {
        return switch (pace) {
            case "walk" -> Wire.Gait.WALK;
            case "run" -> Wire.Gait.RUN;
            case "sprint" -> Wire.Gait.SPRINT;
            case "sneak" -> Wire.Gait.SNEAK;
            default -> null;
        };
    }

    private boolean start(double x, double y, double z, String pace) {
        var gait = routeGait(pace);
        if (gait == null) return false;
        if (!Double.isFinite(x) || !Double.isFinite(y) || z != floor || walking.moving()) return false;
        var actor = walking.actor();
        if (Math.hypot(x - actor.getX(), y - actor.getY()) > 24) return false;
        // Snap only to nearby walkable destinations. Java checks geometry and the server validates motion.
        var target = reachableTarget(x, y, 2, ignored -> true);
        if (target == null) return false;
        walking.start(target, gait);
        requestedGait = gait;
        routeActive = true;
        routeStatus = "running";
        LoginSession.event("ALIFE_MOVE_STARTED", target.x() + " " + target.y() + " " + floor);
        return true;
    }

    private boolean setPace(String pace) {
        var gait = routeGait(pace);
        if (gait == null || !routeActive || !walking.moving()) return false;
        if (gait != requestedGait) {
            // Flush the old gait before publishing any displacement under a different speed limit.
            requestedGait = gait;
            walking.companionPace(gait);
            stopRequested = true;
        }
        return true;
    }

    private boolean face(double x, double y) {
        if (!Double.isFinite(x) || !Double.isFinite(y) || Math.hypot(x, y) < 0.001 || walking.moving()) return false;
        requestedFacing = Math.atan2(y, x);
        return true;
    }

    private KahluaTable retreatTarget(double x, double y, double threatX, double threatY) {
        if (walking.moving()) return null;
        var actor = walking.actor();
        double dx = x - actor.getX(), dy = y - actor.getY();
        double length = Math.hypot(dx, dy);
        double separation = Math.hypot(actor.getX() - threatX, actor.getY() - threatY);
        if (!Double.isFinite(length) || !Double.isFinite(separation) || length < 0.1 || length > 24) return null;
        // Preserve A-Life's retreat bearing when the full destination falls behind a wall or
        // outside walkable geometry. Every fallback endpoint increases separation.
        Predicate<PathTarget> farther = tile ->
                Math.hypot(tile.x() + 0.5 - threatX, tile.y() + 0.5 - threatY) > separation + 0.5;
        PathTarget target = null;
        for (double scale : RETREAT_SCALES) {
            target = reachableTarget(actor.getX() + dx * scale, actor.getY() + dy * scale, 1, farther);
            if (target != null) break;
        }
        if (target == null) target = reachableTarget(actor.getX(), actor.getY(), 2, farther);
        if (target == null) return null;
        return point(target.x() + 0.5, target.y() + 0.5, floor);
    }

    private PathTarget reachableTarget(double x, double y, int maxRadius, Predicate<PathTarget> allowed) {
        var actor = walking.actor();
        int tileX = (int) Math.floor(x), tileY = (int) Math.floor(y);
        for (int radius = 0; radius <= maxRadius; radius++) {
            for (int dy = -radius; dy <= radius; dy++) {
                for (int dx = -radius; dx <= radius; dx++) {
                    if (Math.max(Math.abs(dx), Math.abs(dy)) != radius) continue;
                    var target = new PathTarget(tileX + dx, tileY + dy);
                    if (target.x() == actor.getXi() && target.y() == actor.getYi()) continue;
                    if (allowed.test(target) && walking.canReach(target)) return target;
                }
            }
        }
        return null;
    }

    private void cancel() {
        selfCare.tick(null, false, System.nanoTime());
        cancelDoor();
        if (routeActive || walking.moving()) {
            walking.cancel();
            routeActive = false;
            routeStatus = "failed";
            stopRequested = true;
            LoginSession.event("ALIFE_MOVE_CANCELLED", lastState);
        }
    }

    private void cancelDoor() {
        if (activeDoor == null) return;
        LoginSession.event("ALIFE_DOOR_CANCELLED", Long.toString(activeDoor.operation()));
        queuedDoor = null;
        activeDoor = null;
    }

    boolean hasQueuedDoor() { return queuedDoor != null; }

    ActionWire.Request dispatchDoor() {
        var request = queuedDoor;
        if (request == null) return null;
        if (!request.door().equals(walking.waitingDoor())) {
            cancelDoor();
            return null;
        }
        queuedDoor = null;
        LoginSession.event("ALIFE_DOOR_RUNNING", Long.toString(request.operation()));
        return request;
    }

    void confirmDoor(ActionWire.Request request, boolean completed) {
        if (request != activeDoor) return;
        activeDoor = null;
        boolean resumed = walking.settleRouteDoor(completed);
        LoginSession.event(resumed ? "ALIFE_DOOR_COMPLETED" : "ALIFE_DOOR_FAILED", Long.toString(request.operation()));
    }

    boolean hasQueuedSelfCare() { return selfCare.hasQueued(); }

    SelfCareWire.Request dispatchSelfCare() { return selfCare.dispatch(System.nanoTime()); }

    void confirmSelfCare(SelfCareWire.Request request, SelfCareWire.Result result) throws IOException {
        selfCare.confirm(request, result);
    }

    void observe(ObservationWire.Snapshot snapshot, ObservationWire.Needs needsSnapshot,
                 SelfCareWire.View selfCareView, String generation, long sentAt) {
        long now = System.nanoTime();
        long age = now - sentAt;
        if (age < 0 || age >= ObservationWire.MAX_AGE_MS * 1_000_000L
                || hasObservationTimestamp && sentAt <= observationSentAt) return;
        hasObservationTimestamp = true;
        observationSentAt = sentAt;
        observation = null;
        if (snapshot == null) return;
        if (!snapshot.alive()) {
            needs.clear();
            selfCare.invalidate(sentAt);
        } else if (needsSnapshot != null) {
            KahluaTable sample = lua.table();
            sample.rawset("hunger", (double) needsSnapshot.hunger());
            sample.rawset("thirst", (double) needsSnapshot.thirst());
            sample.rawset("fatigue", (double) needsSnapshot.fatigue());
            sample.rawset("stress", (double) needsSnapshot.stress());
            needs.accept(sample, sentAt);
        }
        if (snapshot.alive() && selfCareView != null) selfCare.observe(selfCareView, sentAt);
        var sample = lua.table();
        sample.rawset("generation", generation);
        sample.rawset("x", (double) snapshot.x());
        sample.rawset("y", (double) snapshot.y());
        sample.rawset("z", (double) snapshot.z());
        sample.rawset("health", (double) snapshot.health());
        sample.rawset("endurance", (double) snapshot.endurance());
        if (Float.isFinite(snapshot.direction())) sample.rawset("direction", (double) snapshot.direction());
        sample.rawset("alive", snapshot.alive());
        sample.rawset("asleep", snapshot.asleep());
        sample.rawset("onFloor", snapshot.onFloor());
        sample.rawset("gait", snapshot.gait().name().toLowerCase(Locale.ROOT));
        sample.rawset("complete", snapshot.complete());
        sample.rawset("woundedParts", (double) snapshot.woundedParts());
        sample.rawset("bleedingParts", (double) snapshot.bleedingParts());
        var contacts = lua.table();
        ObservationWire.Contact closest = null;
        int index = 1;
        for (var contact : snapshot.contacts()) {
            var view = lua.table();
            view.rawset("identity", contact.identity());
            view.rawset("id", (double) contact.id());
            view.rawset("kind", contact.kind().name());
            view.rawset("zombie", contact.zombie());
            if (contact.playerName() != null) view.rawset("playerKey", contact.playerName().toLowerCase(Locale.ROOT));
            view.rawset("x", (double) contact.x());
            view.rawset("y", (double) contact.y());
            view.rawset("z", (double) contact.z());
            if (Float.isFinite(contact.direction())) view.rawset("direction", (double) contact.direction());
            view.rawset("targetingActor", contact.targetingActor());
            contacts.rawset((double) index++, view);
            if (closest == null && contact.zombie()) closest = contact;
        }
        sample.rawset("contacts", contacts);
        observation = sample;
        if (closest != null) {
            String identity = closest.identity() + " " + closest.kind();
            if (!identity.equals(contactIdentity)) LoginSession.event("ALIFE_CONTACT", identity);
            contactIdentity = identity;
        } else if (snapshot.complete() && contactIdentity != null) {
            LoginSession.event("ALIFE_CONTACT_CLEARED", contactIdentity);
            contactIdentity = null;
        }
    }

    void tick(MovementTransport transport, MovementTransport stop, boolean awaitingStop, boolean movementConfirmed) throws IOException {
        careMovementConfirmed = movementConfirmed && !awaitingStop && !stopRequested;
        var actor = walking.actor();
        requestedFacing = null;
        if (actor.getZi() != floor || actor.getCurrentSquare() == null) {
            cancel();
        } else {
            if (routeActive && walking.finished()) {
                cancelDoor();
                routeActive = false;
                routeStatus = walking.arrived() ? "complete" : "failed";
                LoginSession.event("ALIFE_MOVE_FINISHED", walking.arrived() ? "SUCCEEDED" : "FAILED");
            }
            long now = System.nanoTime();
            double age = (now - observationSentAt) / 1_000_000.0;
            var fresh = age < ObservationWire.MAX_AGE_MS ? observation : null;
            KahluaTable freshNeeds = needs.fresh(now, fresh != null && Boolean.TRUE.equals(fresh.rawget("alive")));
            var clock = GameTime.getInstance();
            Object result = lua.call(runtime.rawget("tick"), (now - started) / 1_000_000.0, fresh,
                    fresh == null ? null : age, clock.getWorldAgeHours(), (double) clock.getMonth(),
                    (double) clock.getNightsSurvived(), (double) clock.getTimeOfDay(), freshNeeds);
            if (fresh != null) {
                String vitals = fresh.rawget("health") + " " + fresh.rawget("woundedParts") + " " + fresh.rawget("bleedingParts");
                if (!vitals.equals(lastVitals)) {
                    LoginSession.event("ALIFE_VITALS", vitals);
                    lastVitals = vitals;
                }
                if (pendingFacingConfirmation != null && fresh.rawget("direction") instanceof Double direction
                        && Math.abs(Math.IEEEremainder(direction - pendingFacingConfirmation, 2 * Math.PI)) < 0.02) {
                    LoginSession.event("ALIFE_FACE_CONFIRMED", Double.toString(direction));
                    pendingFacingConfirmation = null;
                }
            }
            if (result instanceof KahluaTable state) {
                String decision = state.rawget("kind") + " " + state.rawget("intent");
                if (!decision.equals(lastState)) {
                    lastState = decision;
                    LoginSession.event("ALIFE_STATE", decision);
                }
            }
        }
        // Facing is a stationary movement sample. Never replace an in-flight route or a stop.
        if (requestedFacing != null && !walking.moving() && movementConfirmed && !awaitingStop && !stopRequested
                && observationSentAt > lastFacingSentAt
                && observation != null && Boolean.TRUE.equals(observation.rawget("alive"))
                && !Boolean.TRUE.equals(observation.rawget("onFloor")) && !Boolean.TRUE.equals(observation.rawget("asleep"))) {
            double direction = observation.rawget("direction") instanceof Double value ? value : actor.getDirectionAngleRadians();
            if (Math.abs(Math.IEEEremainder(requestedFacing - direction, 2 * Math.PI)) > 0.02) {
                actor.setTargetAndCurrentDirection((float) Math.cos(requestedFacing), (float) Math.sin(requestedFacing));
                walking.publishStationary(transport);
                pendingFacingConfirmation = requestedFacing;
                lastFacingSentAt = System.nanoTime();
                LoginSession.event("ALIFE_FACE_REQUEST", Double.toString(requestedFacing));
            }
        }
        if (stopRequested) {
            stopRequested = false;
            walking.publishStationary(stop);
        } else if (!awaitingStop) {
            if (movementConfirmed && activeDoor == null && walking.waitingDoor() != null) {
                var door = walking.waitingDoor();
                activeDoor = new ActionWire.Request(++nextOperation, door);
                queuedDoor = activeDoor;
                LoginSession.event("ALIFE_DOOR_QUEUED", activeDoor.operation() + " "
                        + door.x() + " " + door.y() + " " + door.z() + " " + door.index());
            }
            walking.tick(transport);
        }
    }

    @Override public void close() {
        try {
            lua.call(runtime.rawget("close"));
        } catch (IOException failure) {
            LoginSession.event("ALIFE_CLEANUP_FAILED", failure.getMessage());
        } finally {
            cancel();
            LoginSession.event("ALIFE_RELEASED");
        }
    }
}

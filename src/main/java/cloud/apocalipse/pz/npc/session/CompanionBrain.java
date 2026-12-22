package cloud.apocalipse.pz.npc.session;

import cloud.apocalipse.pz.agent.features.npc.brain.HumanActuator;
import cloud.apocalipse.pz.agent.features.npc.brain.HumanModuleRuntime;
import cloud.apocalipse.pz.agent.features.npc.brain.HumanObservation;
import cloud.apocalipse.pz.agent.features.npc.brain.WalkingModule;
import cloud.apocalipse.pz.agent.features.npc.movement.MovementGrid.Tile;
import cloud.apocalipse.pz.agent.features.npc.profiles.HumanModuleBinding;
import cloud.apocalipse.pz.agent.features.npc.profiles.HumanModuleRegistry;
import cloud.apocalipse.pz.agent.features.npc.profiles.HumanProfile;
import cloud.apocalipse.pz.agent.features.npc.walking.MovementRequest;
import cloud.apocalipse.pz.agent.features.npc.walking.WalkingPattern;
import cloud.apocalipse.pz.agent.features.npc.walking.WalkingPatternRegistry;
import cloud.apocalipse.pz.agent.features.npc.walking.WalkingPatternSpec;
import cloud.apocalipse.pz.npc.transport.MovementTransport;
import java.io.IOException;
import java.util.List;
import java.util.Map;

/** Owns one profile's policy and its supported capabilities on the native simulation thread. */
final class CompanionBrain implements HumanActuator, AutoCloseable {
    private static final WalkingPatternSpec ROAM = new WalkingPatternSpec("background", "area-wander", 12, List.of());
    private final WalkingSession walking;
    private final Tile home;
    private final int floor;
    private final WalkingPattern pattern;
    private final WalkingPattern.World grid;
    private final HumanModuleRuntime behavior;
    private long sequence;
    private boolean routeActive;

    CompanionBrain(WalkingSession walking) {
        this.walking = walking;
        home = new Tile(walking.actor().getXi(), walking.actor().getYi());
        floor = walking.actor().getZi();
        grid = walking.walkingWorld();
        var profile = new HumanProfile("companion-roam", 1, "modules", Map.of(), "", "none", false, false,
                List.of(new HumanModuleBinding("walking", 100, 200, Map.of("pauseMs", 2000L))),
                8, 200, true, List.of(ROAM));
        var modules = new HumanModuleRegistry();
        modules.register("walking", (selected, binding) -> {
            if (!binding.parameters().keySet().equals(java.util.Set.of("pauseMs"))) {
                throw new IllegalArgumentException("Invalid walking profile parameters");
            }
        }, (selected, binding) -> WalkingModule.forPattern(ROAM.patternId(), binding.parameters().get("pauseMs")));
        behavior = modules.create(profile);
        pattern = WalkingPatternRegistry.builtins().create(profile.walkingPatterns().getFirst());
        LoginSession.event("BRAIN_READY", profile.id());
        LoginSession.event("ENGINE_READY");
    }

    void tick(MovementTransport transport) throws IOException {
        var actor = walking.actor();
        boolean available = !actor.isDead() && !actor.isOnFloor() && !actor.isAsleep()
                && actor.getZi() == floor && actor.getCurrentSquare() != null;
        if (!available) {
            if (routeActive) stopMoving();
            return;
        }
        // Coverage is unavailable until authoritative human/zombie perception is streamed.
        behavior.update(new HumanObservation(System.nanoTime(), List.of(), true), this);
        walking.tick(transport);
    }

    @Override public boolean startMovement(MovementRequest request, long now) {
        if (!(request instanceof MovementRequest.Pattern selected) || !ROAM.slot().equals(selected.slot())
                || walking.moving()) return false;
        var actor = walking.actor();
        var current = new Tile(actor.getXi(), actor.getYi());
        var route = pattern.plan(new WalkingPattern.Context(grid, current, home, floor, ++sequence));
        if (!walking.startRoute(route)) return false;
        var goal = route.getLast();
        routeActive = true;
        LoginSession.event("BRAIN_MOVE_STARTED", goal.x() + " " + goal.y() + " " + floor);
        return true;
    }

    @Override public MotionStatus updateMovement(long now) {
        if (!routeActive) return MotionStatus.FAILED;
        if (!walking.finished()) return MotionStatus.RUNNING;
        routeActive = false;
        boolean success = walking.arrived();
        pattern.completed(success);
        LoginSession.event("BRAIN_MOVE_FINISHED", success ? "SUCCEEDED" : "FAILED");
        return success ? MotionStatus.SUCCEEDED : MotionStatus.FAILED;
    }

    @Override public void stopMoving() {
        if (routeActive) {
            walking.cancel();
            pattern.completed(false);
            routeActive = false;
        }
    }

    @Override public void moduleChanged(String previous, String selected) {
        LoginSession.event("BRAIN_MODULE_CHANGED", previous, selected);
    }

    @Override public boolean face(HumanObservation.Identity visitor) { return false; }
    @Override public boolean startEmote(String name) { return false; }
    @Override public void stopEmote() { }
    @Override public boolean say(String text) { return false; }
    @Override public boolean returnHome() { return false; }

    @Override public void close() {
        behavior.stop(System.nanoTime(), this);
        LoginSession.event("BRAIN_RELEASED");
    }
}

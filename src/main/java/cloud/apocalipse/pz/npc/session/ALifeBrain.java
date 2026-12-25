package cloud.apocalipse.pz.npc.session;

import cloud.apocalipse.pz.companion.ObservationWire;
import cloud.apocalipse.pz.companion.NearbyWorldWire;
import cloud.apocalipse.pz.companion.WorldKnowledgeWire;
import cloud.apocalipse.pz.companion.ContainerActionWire;
import cloud.apocalipse.pz.companion.ActionWire;
import cloud.apocalipse.pz.companion.SelfCareWire;
import cloud.apocalipse.pz.companion.MeleeWire;
import cloud.apocalipse.pz.companion.FirearmWire;
import cloud.apocalipse.pz.companion.Wire;
import cloud.apocalipse.pz.companion.ModWire;
import cloud.apocalipse.pz.npc.bootstrap.ConnectionConfig.PathTarget;
import cloud.apocalipse.pz.npc.content.ALifeLua;
import cloud.apocalipse.pz.npc.transport.MovementTransport;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.Locale;
import java.util.function.Predicate;
import java.util.function.IntFunction;
import se.krka.kahlua.vm.JavaFunction;
import se.krka.kahlua.vm.KahluaTable;
import zombie.GameTime;
import zombie.characters.IsoPlayer;
import zombie.inventory.InventoryItem;
import zombie.inventory.ItemContainer;
import zombie.inventory.types.HandWeapon;
import zombie.network.GameServer;

/** A-Life's scheduler and ledger choose actions; the companion transport owns execution. */
final class ALifeBrain implements AutoCloseable {
    private record PendingFirearm(String id, String lease, String targetIdentity, FirearmWire.Request request) { }

    private static final long MELEE_COOLDOWN_NANOS = 1_000_000_000L;
    private static final int NATIVE_ITEM_WORLD_VERSION = 253;
    private static final double[] RETREAT_SCALES = {1, 0.6, 0.35, 0.2};
    private final WalkingSession walking;
    private final ALifeLua lua;
    private final KahluaTable runtime;
    private final ALifeSelfCare selfCare;
    private final long started = System.nanoTime();
    private int floor;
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
    private volatile MeleeWire.Request queuedMelee;
    private volatile PendingFirearm queuedFirearm;
    private MeleeWire.Request inFlightMelee;
    private volatile PendingFirearm inFlightFirearm;
    private volatile long reloadPollAt;
    private boolean reloadAcknowledged;
    private boolean inFlightFirearmRetired;
    private long meleeOperation;
    private long meleeCooldownStarted;
    private String lastAcceptedMeleeTarget;
    private boolean lastAcceptedMeleeShove;
    private ObservationWire.Snapshot meleeSnapshot;
    private ObservationWire.MeleeEquipment meleeEquipment;
    private ObservationWire.EquipCandidate equipCandidate;
    private record NearbySample(KahluaTable view, long sentAt, float x, float y, float z) { }
    private NearbySample nearbySample;
    private long nextContainerOperation;
    private volatile ContainerActionWire.Request queuedContainer;
    private ContainerActionWire.Request inFlightContainer;
    private ContainerActionWire.Request lastContainerRequest;
    private ContainerActionWire.Result lastContainerResult;
    private Long scavengeInventoryAfter;
    private boolean careActive;
    private HandWeapon firearmMirrorWeapon;
    private InventoryItem firearmMirrorMagazine;
    private byte[] firearmMirrorWeaponBytes;
    private byte[] firearmMirrorMagazineBytes;
    private int firearmMirrorActorInstance;

    private ModWire.Command dialogue;
    private volatile ModWire.Command outdoor;
    private long outdoorSequence;
    private String outdoorPhase;
    private String outdoorResult;
    private boolean vehicleSeated;
    private long vehiclePositionRequestedAt;

    ALifeBrain(WalkingSession walking, ALifeMemory memory) throws IOException {
        this.walking = walking;
        var actor = walking.actor();
        selfCare = new ALifeSelfCare(actor.getOnlineID());
        floor = actor.getZi();
        lua = new ALifeLua(Path.of("stdlib.lua"));
        var callbacks = lua.table();
        callbacks.rawset("outdoor", (JavaFunction) (frame, count) -> frame.push(count == 5
                && frame.get(0) instanceof String kind && frame.get(1) instanceof Double x
                && frame.get(2) instanceof Double y && frame.get(3) instanceof Double z
                && frame.get(4) instanceof Double sequence ? outdoor(kind, x, y, z, sequence.longValue()) : "failed"));
        callbacks.rawset("vehicleSeated", (JavaFunction) (frame, count) -> frame.push(vehicleSeated || vehiclePositionRequestedAt != 0));
        callbacks.rawset("cancelOutdoor", (JavaFunction) (frame, count) -> {
            outdoor = null;
            outdoorResult = null;
            outdoorSequence = 0;
            outdoorPhase = null;
            return 0;
        });
        callbacks.rawset("hasModule", (JavaFunction) (frame, count) ->
                frame.push(count == 1 && frame.get(0) instanceof String path
                        && path.matches("ProjectALife/Talk/Data/ALifeDialogue_[A-Za-z0-9_]+")
                        && ALifeLua.class.getResource("/lua/" + path + ".lua") != null));
        callbacks.rawset("knows", (JavaFunction) (frame, count) ->
                frame.push(count == 1 && frame.get(0) instanceof String key && memory.knows(key)));
        callbacks.rawset("remember", (JavaFunction) (frame, count) -> {
            try {
                return frame.push(count == 1 && frame.get(0) instanceof String key && memory.remember(key));
            } catch (IOException failure) {
                LoginSession.event("ALIFE_MEMORY_WRITE_FAILED", memory.id());
                return frame.push(false);
            }
        });
        callbacks.rawset("start", (JavaFunction) (frame, count) -> frame.push(count == 4
                && frame.get(0) instanceof Double x && frame.get(1) instanceof Double y
                && frame.get(2) instanceof Double z && frame.get(3) instanceof String pace && start(x, y, z, pace, 2)));
        callbacks.rawset("startExact", (JavaFunction) (frame, count) -> frame.push(count == 4
                && frame.get(0) instanceof Double x && frame.get(1) instanceof Double y
                && frame.get(2) instanceof Double z && frame.get(3) instanceof String pace && start(x, y, z, pace, 0)));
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
            careActive = selfCare.tick(wish, safe && queuedMelee == null && inFlightMelee == null
                    && !firearmBusy() && !containerBusy(), System.nanoTime());
            return frame.push(careActive);
        });
        callbacks.rawset("melee", (JavaFunction) (frame, count) -> frame.push(count == 1
                && frame.get(0) instanceof String identity && queueMelee(identity, false)));
        callbacks.rawset("meleeRetarget", (JavaFunction) (frame, count) -> {
            if (count == 2 && frame.get(0) instanceof String previous && frame.get(1) instanceof String next) {
                LoginSession.event("ALIFE_MELEE_RETARGET", previous, next);
            }
            return 0;
        });
        callbacks.rawset("shove", (JavaFunction) (frame, count) -> frame.push(count == 1
                && frame.get(0) instanceof String identity && queueMelee(identity, true)));
        callbacks.rawset("requestContainer", (JavaFunction) (frame, count) -> frame.push(count == 1
                && frame.get(0) instanceof String intent && queueContainer(intent)
                ? Long.toString(queuedContainer.operation()) : null));
        callbacks.rawset("containerResult", (JavaFunction) (frame, count) -> frame.push(containerResult()));
        callbacks.rawset("scavengeNeed", (JavaFunction) (frame, count) -> {
            String wish = count == 1 && frame.get(0) instanceof String value ? value : "";
            long now = System.nanoTime();
            if (scavengeInventoryAfter != null) {
                if (!selfCare.observedAfter(scavengeInventoryAfter)) {
                    return frame.push(now - scavengeInventoryAfter < 2_500_000_000L ? "waiting" : null);
                }
                scavengeInventoryAfter = null;
            }
            var kind = selfCare.scavengeNeed(wish, now);
            return frame.push(kind == null ? null : kind.name().toLowerCase(Locale.ROOT));
        });
        callbacks.rawset("cancelContainer", (JavaFunction) (frame, count) -> {
            var request = queuedContainer;
            if (request != null && count == 1 && Long.toString(request.operation()).equals(frame.get(0))) {
                queuedContainer = null;
                recordContainerResult(request, new ContainerActionWire.Result(
                        request.operation(), ContainerActionWire.Status.REJECTED, 0));
            }
            return 0;
        });
        callbacks.rawset("submitFirearm", (JavaFunction) (frame, count) -> frame.push(count == 5
                && frame.get(0) instanceof String id && frame.get(1) instanceof String lease
                && frame.get(2) instanceof String kind && frame.get(3) instanceof Double weaponId
                && queueFirearm(id, lease, kind, weaponId, frame.get(4))));
        callbacks.rawset("cancelFirearm", (JavaFunction) (frame, count) -> {
            if (count == 2 && frame.get(0) instanceof String id && frame.get(1) instanceof String lease) {
                cancelFirearm(id, lease);
            }
            return frame.push(true);
        });
        callbacks.rawset("nativePrimaryHandWeapon",
                (JavaFunction) (frame, count) -> frame.push(nativePrimaryHandWeapon()));
        callbacks.rawset("nativeReloadMagazine",
                (JavaFunction) (frame, count) -> frame.push(nativeReloadMagazine()));
        callbacks.rawset("retreatTarget", (JavaFunction) (frame, count) -> frame.push(
                count == 4 && frame.get(0) instanceof Double x && frame.get(1) instanceof Double y
                        && frame.get(2) instanceof Double threatX && frame.get(3) instanceof Double threatY
                        ? retreatTarget(x, y, threatX, threatY) : null));
        callbacks.rawset("loadedAt", (JavaFunction) (frame, count) -> frame.push(count == 3
                && frame.get(0) instanceof Double x && frame.get(1) instanceof Double y
                && frame.get(2) instanceof Double z && walking.walkablePosition(x, y, z)));
        callbacks.rawset("downstairsLandings", (JavaFunction) (frame, count) -> {
            var points = lua.table();
            int index = 0;
            int lower = walking.actor().getZi() - 1;
            for (var landing : walking.downstairsLandings()) {
                points.rawset((double) ++index, point(landing.x() + .5, landing.y() + .5, lower));
            }
            return frame.push(points);
        });
        callbacks.rawset("tacticalRoute", (JavaFunction) (frame, count) -> frame.push(count == 6
                && frame.get(0) instanceof Double fromX && frame.get(1) instanceof Double fromY
                && frame.get(2) instanceof Double fromZ && frame.get(3) instanceof Double toX
                && frame.get(4) instanceof Double toY && frame.get(5) instanceof Double toZ
                && walking.tacticalRoute(fromX, fromY, fromZ, toX, toY, toZ)));
        callbacks.rawset("tacticalSight", (JavaFunction) (frame, count) -> frame.push(count == 6
                && frame.get(0) instanceof Double fromX && frame.get(1) instanceof Double fromY
                && frame.get(2) instanceof Double fromZ && frame.get(3) instanceof Double toX
                && frame.get(4) instanceof Double toY && frame.get(5) instanceof Double toZ
                ? walking.tacticalSight(fromX, fromY, fromZ, toX, toY, toZ) : null));
        runtime = (KahluaTable) lua.call(lua.require("HeadlessNPC/DecisionRuntime"),
                actor.getUsername(), (double) actor.getX(), (double) actor.getY(), (double) floor, callbacks,
                GameTime.getInstance().getWorldAgeHours(), (double) GameTime.getInstance().getMonth(),
                (double) GameTime.getInstance().getNightsSurvived(), (double) GameTime.getInstance().getTimeOfDay(), memory.id());
        LoginSession.event("ALIFE_READY", Short.toString(actor.getOnlineID()));
        LoginSession.event("ALIFE_COMPANION_ID", Short.toString(actor.getOnlineID()), memory.id());
        LoginSession.event("ALIFE_DECISION_LOOP_READY");
        LoginSession.event("ENGINE_READY");
    }

    boolean validAnchor(ALifeControl.Anchor anchor, boolean limitDistance) {
        var actor = walking.actor();
        return walking.walkablePosition(anchor.x(), anchor.y(), anchor.z())
                && (!limitDistance || Math.hypot(anchor.x() + 0.5 - actor.getX(), anchor.y() + 0.5 - actor.getY()) <= 18);
    }

    boolean isSelf(String name) { return walking.actor().getUsername().equalsIgnoreCase(name); }

    void configureHaven(ALifeControl.Anchor anchor) throws IOException {
        var position = anchor == null ? null : point(anchor.x() + .5, anchor.y() + .5, anchor.z());
        if (!Boolean.TRUE.equals(lua.call(runtime.rawget("configureHaven"), position))) {
            throw new IOException("A-Life rejected the haven anchor");
        }
    }

    boolean startRoutine(String kind, ALifeControl.Anchor anchor) throws IOException {
        var actor = walking.actor();
        if (freshTeamMember() == null || anchor.z() != actor.getZi()) {
            return false;
        }
        if ("fortify".equals(kind) || kind.startsWith("vehicle_")) {
            if (Math.hypot(anchor.x() + .5 - actor.getX(), anchor.y() + .5 - actor.getY()) > 18
                    || actor.getCell().getGridSquare(anchor.x(), anchor.y(), anchor.z()) == null) return false;
        } else if (!validAnchor(anchor, true)) return false;
        return Boolean.TRUE.equals(lua.call(runtime.rawget("routine"), kind,
                point(anchor.x() + 0.5, anchor.y() + 0.5, anchor.z())));
    }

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

    boolean talk(String name) throws IOException {
        if (dialogue != null || freshTeamMember() == null) return false;
        Object result = lua.call(runtime.rawget("talk"), observation, name.toLowerCase(Locale.ROOT));
        if (!(result instanceof KahluaTable reply)) return false;
        var target = (String) reply.rawget("target");
        var text = (String) reply.rawget("text");
        if (text == null || target.length() + text.length() > ModWire.MAX_VALUE) {
            lua.call(runtime.rawget("dialogueResult"), false);
            return false;
        }
        dialogue = new ModWire.Command(walking.actor().getOnlineID(), "ALife", "dialogue", target + " " + text);
        return true;
    }

    ModWire.Command pendingDialogue() { return dialogue; }

    private String outdoor(String kind, double x, double y, double z, long operation) {
        if (outdoorSequence != operation || !kind.equals(outdoorPhase)) {
            outdoorSequence = operation;
            outdoorPhase = kind;
            outdoorResult = null;
        }
        if (outdoorResult != null) return outdoorResult;
        if (outdoor == null && careMovementConfirmed && !walking.moving() && !routeActive
                && !careActive && !firearmBusy() && !containerBusy()) {
            String payload = operation + " " + (int) Math.floor(x) + " " + (int) Math.floor(y) + " " + (int) z;
            outdoor = new ModWire.Command(walking.actor().getOnlineID(), "ALifeRoutine", kind, payload);
        }
        return "running";
    }

    ModWire.Command pendingOutdoor() { return outdoor; }

    void confirmOutdoor(ModWire.Command command, ModWire.Result result) {
        String outcome = result.accepted() ? result.payload() : "failed";
        if (command.command().startsWith("vehicle_") && ("boarded".equals(outcome) || "exited".equals(outcome))) {
            vehicleSeated = "boarded".equals(outcome);
            vehiclePositionRequestedAt = System.nanoTime();
        }
        if (command != outdoor) return;
        outdoor = null;
        switch (outcome) {
            case "running" -> { }
            case "caught", "empty", "hit", "miss", "built", "boarded", "exited", "arrived", "equipped", "failed" -> outdoorResult = outcome;
            default -> outdoorResult = "survey".equals(command.command()) && outcome.matches("window [0-9]+ [0-9]+")
                    ? outcome : "failed";
        }
        if (outdoorResult != null) {
            if (command.command().startsWith("vehicle_") || "melee_equip".equals(command.command())) {
                LoginSession.event("ALIFE_OUTDOOR_RESULT", command.command(), outdoorResult, "actor=" + command.actorId());
            } else {
                LoginSession.event("ALIFE_OUTDOOR_RESULT", command.command(), outdoorResult);
            }
        }
    }

    boolean vehiclePositionPending(long sentAt) {
        return (vehicleSeated || vehiclePositionRequestedAt != 0) && sentAt >= vehiclePositionRequestedAt;
    }

    void vehiclePositionApplied() { vehiclePositionRequestedAt = 0; }

    void confirmDialogue(ModWire.Result result) throws IOException {
        dialogue = null;
        lua.call(runtime.rawget("dialogueResult"), result.accepted());
        LoginSession.event("ALIFE_DIALOGUE_RESULT", result.accepted() ? "delivered" : "rejected");
    }

    String randomProfile() throws IOException { return (String) lua.call(runtime.rawget("randomProfile")); }

    KahluaTable controlStatus() throws IOException { return (KahluaTable) lua.call(runtime.rawget("status")); }

    KahluaTable worldObserved() throws IOException { return (KahluaTable) lua.call(runtime.rawget("worldObserved")); }

    private KahluaTable point(double x, double y, double z) {
        var point = lua.table();
        point.rawset("x", x);
        point.rawset("y", y);
        point.rawset("z", z);
        return point;
    }

    private KahluaTable nativePrimaryHandWeapon() {
        if (!firearmMirrorConfirmed()) {
            return null;
        }
        HandWeapon weapon = firearmMirrorWeapon;
        KahluaTable view = lua.table();
        view.rawset("id", (double) weapon.getID());
        view.rawset("fullType", weapon.getFullType());
        view.rawset("currentAmmo", (double) weapon.getCurrentAmmoCount());
        view.rawset("maxAmmo", (double) weapon.getMaxAmmo());
        view.rawset("magazineType", weapon.getMagazineType());
        view.rawset("containsClip", weapon.isContainsClip());
        view.rawset("roundChambered", weapon.isRoundChambered());
        view.rawset("hasChamber", weapon.haveChamber());
        return view;
    }

    private KahluaTable nativeReloadMagazine() {
        if (!firearmMirrorConfirmed() || firearmMirrorMagazine == null
                || findInventoryItem(walking.actor().getInventory(), firearmMirrorMagazine.getID())
                != firearmMirrorMagazine) {
            return null;
        }
        KahluaTable view = lua.table();
        view.rawset("id", (double) firearmMirrorMagazine.getID());
        view.rawset("fullType", firearmMirrorMagazine.getFullType());
        view.rawset("currentAmmo", (double) firearmMirrorMagazine.getCurrentAmmoCount());
        view.rawset("maxAmmo", (double) firearmMirrorMagazine.getMaxAmmo());
        return view;
    }

    private boolean firearmMirrorConfirmed() {
        long age = System.nanoTime() - observationSentAt;
        return !GameServer.server && hasObservationTimestamp && age >= 0
                && age < ObservationWire.MAX_AGE_MS * 1_000_000L && observation != null
                && Boolean.TRUE.equals(observation.rawget("firearmEquipmentConfirmed"))
                && firearmMirrorWeapon != null
                && walking.actor().getPrimaryHandItem() == firearmMirrorWeapon;
    }

    private boolean reconcileFirearmEquipment(ObservationWire.FirearmEquipment equipment) {
        if (GameServer.server) {
            return false;
        }
        if (equipment == null) {
            clearFirearmMirror();
            return false;
        }
        byte[] weaponBytes = equipment.weapon();
        byte[] magazineBytes = equipment.magazine();
        if (firearmMirrorWeapon != null && equipment.actorInstance() != firearmMirrorActorInstance) {
            clearFirearmMirror();
        }

        IsoPlayer actor = walking.actor();
        InventoryItem currentPrimary = actor.getPrimaryHandItem();
        if (currentPrimary != null && currentPrimary != firearmMirrorWeapon) {
            clearFirearmMirror();
            return false;
        }
        if (firearmMirrorWeapon != null && Arrays.equals(firearmMirrorWeaponBytes, weaponBytes)
                && Arrays.equals(firearmMirrorMagazineBytes, magazineBytes)) {
            return reuseFirearmMirror(actor);
        }

        HandWeapon weapon;
        InventoryItem magazine = null;
        try {
            InventoryItem item = readNativeItem(weaponBytes);
            if (!(item instanceof HandWeapon decodedWeapon) || !decodedWeapon.isRanged()
                    || decodedWeapon.getID() == 0) {
                throw new IOException("Invalid companion firearm weapon");
            }
            String magazineType = decodedWeapon.getMagazineType();
            if (magazineType == null || magazineType.isBlank()) {
                throw new IOException("Companion firearm does not use a detachable magazine");
            }
            if (magazineBytes != null) {
                magazine = readNativeItem(magazineBytes);
                if (magazine.getID() == 0 || magazine.getID() == decodedWeapon.getID()
                        || !magazineType.equals(magazine.getFullType())) {
                    throw new IOException("Invalid companion firearm magazine");
                }
            }
            weapon = decodedWeapon;
        } catch (IOException | RuntimeException failure) {
            clearFirearmMirror();
            return false;
        }

        ItemContainer inventory = actor.getInventory();
        if (!firearmItemAvailable(inventory, weapon, firearmMirrorWeapon, firearmMirrorMagazine)
                || magazine != null && !firearmItemAvailable(
                        inventory, magazine, firearmMirrorWeapon, firearmMirrorMagazine)) {
            clearFirearmMirror();
            return false;
        }
        clearFirearmMirror();
        try {
            if (inventory.AddItem(weapon) != weapon) {
                return false;
            }
            if (magazine != null) {
                if (inventory.AddItem(magazine) != magazine) {
                    removeFirearmItem(inventory, weapon);
                    return false;
                }
            }
            actor.setPrimaryHandItem(weapon);
            if (actor.getPrimaryHandItem() != weapon) {
                removeFirearmItem(inventory, magazine);
                removeFirearmItem(inventory, weapon);
                return false;
            }
        } catch (RuntimeException failure) {
            try {
                if (actor.getPrimaryHandItem() == weapon) {
                    actor.setPrimaryHandItem(null);
                }
            } finally {
                removeFirearmItem(inventory, magazine);
                removeFirearmItem(inventory, weapon);
            }
            return false;
        }
        firearmMirrorWeapon = weapon;
        firearmMirrorMagazine = magazine;
        firearmMirrorWeaponBytes = weaponBytes;
        firearmMirrorMagazineBytes = magazineBytes;
        firearmMirrorActorInstance = equipment.actorInstance();
        LoginSession.event("ALIFE_FIREARM_EQUIPMENT", weapon.getCurrentAmmoCount() + " "
                + weapon.isRoundChambered() + " " + (magazine == null ? 0 : magazine.getID()) + " weapon=" + weapon.getID());
        return true;
    }

    private boolean reuseFirearmMirror(IsoPlayer actor) {
        ItemContainer inventory = actor.getInventory();
        if (!ensureFirearmItem(inventory, firearmMirrorWeapon)
                || firearmMirrorMagazine != null && !ensureFirearmItem(inventory, firearmMirrorMagazine)) {
            clearFirearmMirror();
            return false;
        }
        if (actor.getPrimaryHandItem() == null) {
            actor.setPrimaryHandItem(firearmMirrorWeapon);
        }
        if (actor.getPrimaryHandItem() != firearmMirrorWeapon) {
            clearFirearmMirror();
            return false;
        }
        return true;
    }

    private void clearFirearmMirror() {
        if (GameServer.server) {
            return;
        }
        IsoPlayer actor = walking.actor();
        HandWeapon weapon = firearmMirrorWeapon;
        InventoryItem magazine = firearmMirrorMagazine;
        if (weapon != null && actor.getPrimaryHandItem() == weapon) {
            actor.setPrimaryHandItem(null);
        }
        ItemContainer inventory = actor.getInventory();
        removeFirearmItem(inventory, magazine);
        removeFirearmItem(inventory, weapon);
        firearmMirrorWeapon = null;
        firearmMirrorMagazine = null;
        firearmMirrorWeaponBytes = null;
        firearmMirrorMagazineBytes = null;
        firearmMirrorActorInstance = 0;
    }

    private static InventoryItem readNativeItem(byte[] bytes) throws IOException {
        ByteBuffer input = ByteBuffer.wrap(bytes);
        InventoryItem item = InventoryItem.loadItem(input, NATIVE_ITEM_WORLD_VERSION);
        if (item == null || input.hasRemaining()) {
            throw new IOException("Invalid companion native firearm item payload");
        }
        return item;
    }

    private static boolean firearmItemAvailable(ItemContainer inventory, InventoryItem candidate,
                                                InventoryItem ownedWeapon, InventoryItem ownedMagazine) {
        InventoryItem existing = findInventoryItem(inventory, candidate.getID());
        return existing == null || existing == ownedWeapon || existing == ownedMagazine;
    }

    private static boolean ensureFirearmItem(ItemContainer inventory, InventoryItem item) {
        InventoryItem existing = findInventoryItem(inventory, item.getID());
        return existing == item || existing == null && inventory.AddItem(item) == item;
    }

    private static InventoryItem findInventoryItem(ItemContainer inventory, int itemId) {
        InventoryItem item = inventory.getItemWithID(itemId);
        return item == null ? inventory.getItemWithIDRecursiv(itemId) : item;
    }

    private static void removeFirearmItem(ItemContainer inventory, InventoryItem item) {
        if (item == null || findInventoryItem(inventory, item.getID()) != item) {
            return;
        }
        ItemContainer container = item.getContainer();
        if (container != null && container.getItemWithID(item.getID()) == item) {
            container.Remove(item);
        }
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

    private boolean start(double x, double y, double z, String pace, int snapRadius) {
        if (queuedMelee != null || inFlightMelee != null || firearmBusy() || containerBusy()) return false;
        var gait = routeGait(pace);
        if (gait == null) return false;
        if (!Double.isFinite(x) || !Double.isFinite(y) || !Double.isFinite(z)
                || z != Math.rint(z) || z < -32 || z > 31 || walking.moving()) return false;
        var actor = walking.actor();
        if (Math.hypot(x - actor.getX(), y - actor.getY()) > 24) return false;
        if (z != floor) {
            if (!walking.startAcrossFloors(x, y, (int)z, gait)) return false;
            requestedGait = gait;
            routeActive = true;
            routeStatus = "running";
            LoginSession.event("ALIFE_STAIR_ROUTE_STARTED", x + " " + y + " " + z);
            return true;
        }
        // Snap only to nearby walkable destinations. Java checks geometry and the server validates motion.
        var target = reachableTarget(x, y, snapRadius, ignored -> true);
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
        queuedMelee = null;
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

    private boolean canMelee(long now, boolean shove) {
        return meleeSnapshot != null && (shove || meleeEquipment != null) && meleeSnapshot.alive() && !meleeSnapshot.staggered()
                && !meleeSnapshot.asleep() && !meleeSnapshot.onFloor() && meleeSnapshot.z() == floor
                && now - observationSentAt < ObservationWire.MAX_AGE_MS * 1_000_000L
                && !careActive && !selfCare.hasQueued() && !walking.moving() && !routeActive
                && activeDoor == null && careMovementConfirmed && !stopRequested
                && !firearmBusy() && !containerBusy()
                && walking.actor().getZi() == floor && walking.actor().getCurrentSquare() != null;
    }

    private boolean queueMelee(String identity, boolean shove) {
        long now = System.nanoTime();
        if (!canMelee(now, shove)) return false;
        if (queuedMelee != null || inFlightMelee != null) return true;
        if (meleeOperation == Long.MAX_VALUE) return false;
        for (var target : meleeSnapshot.contacts()) {
            if ((target.kind() != ObservationWire.Kind.SERVER_ZOMBIE && target.kind() != ObservationWire.Kind.CLIENT_ZOMBIE)
                    || !target.identity().equals(identity)
                    || target.z() != meleeSnapshot.z()
                    || Math.hypot(target.x() - meleeSnapshot.x(), target.y() - meleeSnapshot.y()) > (shove ? .85 : 1)) continue;
            if (meleeOperation != 0 && now - meleeCooldownStarted < MELEE_COOLDOWN_NANOS) {
                return shove == lastAcceptedMeleeShove && identity.equals(lastAcceptedMeleeTarget);
            }
            queuedMelee = new MeleeWire.Request(++meleeOperation, walking.actor().getOnlineID(),
                    shove ? meleeSnapshot.actorInstance() : meleeEquipment.actorInstance(),
                    shove ? 0 : meleeEquipment.weaponId(), target.id(), target.instance());
            meleeCooldownStarted = now;
            return true;
        }
        return false;
    }

    boolean hasQueuedMelee() { return queuedMelee != null; }

    MeleeWire.Request dispatchMelee() {
        var request = queuedMelee;
        queuedMelee = null;
        if (request == null || inFlightMelee != null || !canMelee(System.nanoTime(), request.shove())) return null;
        return inFlightMelee = request;
    }

    void confirmMelee(MeleeWire.Request request, boolean accepted) throws IOException {
        if (inFlightMelee == null || !inFlightMelee.equals(request)) {
            throw new IOException("Companion melee operation mismatch");
        }
        inFlightMelee = null;
        meleeCooldownStarted = System.nanoTime();
        lastAcceptedMeleeTarget = accepted ? "z:" + request.zombieId() + ":" + request.zombieInstance() : null;
        lastAcceptedMeleeShove = request.shove();
        String kind = request.shove() ? "ALIFE_SHOVE" : "ALIFE_MELEE";
        LoginSession.event(kind + (accepted ? "_ACCEPTED" : "_REJECTED"), Long.toString(request.operation()),
                "target=z:" + request.zombieId() + ":" + request.zombieInstance());
    }

    private boolean queueFirearm(String id, String lease, String kindName, Double weaponValue,
                                 Object targetValue) {
        long operation = parseFirearmOperation(id);
        if (operation <= 0 || lease.isEmpty() || observation == null
                || !lease.equals(observation.rawget("generation"))) return false;
        FirearmWire.Kind kind = switch (kindName) {
            case "aim" -> FirearmWire.Kind.AIM;
            case "fire" -> FirearmWire.Kind.FIRE;
            case "reload" -> FirearmWire.Kind.RELOAD;
            case "equip" -> FirearmWire.Kind.EQUIP;
            default -> null;
        };
        if (kind == null || weaponValue == null || !Double.isFinite(weaponValue)
                || weaponValue <= 0 || weaponValue > Integer.MAX_VALUE
                || weaponValue != Math.rint(weaponValue) || firearmBusy() || containerBusy()
                || !stationaryActionReady(System.nanoTime())) return false;
        int weaponId = weaponValue.intValue();
        boolean equip = kind == FirearmWire.Kind.EQUIP;
        if (equip ? equipCandidate == null || equipCandidate.weaponId() != weaponId || targetValue != null
                : !firearmMirrorConfirmed() || firearmMirrorWeapon.getID() != weaponId) return false;

        short targetId = -1;
        int targetInstance = 0;
        String targetIdentity = null;
        if (kind == FirearmWire.Kind.RELOAD) {
            InventoryItem magazine = firearmMirrorMagazine;
            if (targetValue != null || magazine == null || magazine.getID() == 0
                    || magazine.getID() == weaponId
                    || findInventoryItem(walking.actor().getInventory(), magazine.getID()) != magazine) return false;
            targetInstance = magazine.getID();
        } else if (!equip) {
            if (!(targetValue instanceof String identity) || identity.isEmpty() || meleeSnapshot == null) return false;
            ObservationWire.Contact match = null;
            for (var contact : meleeSnapshot.contacts()) {
                if (contact.kind() != ObservationWire.Kind.SERVER_ZOMBIE || contact.z() != floor
                        || !contact.identity().equals(identity)) continue;
                if (match != null) return false;
                match = contact;
            }
            if (match == null || match.id() < 0) return false;
            targetId = match.id();
            targetInstance = match.instance();
            targetIdentity = identity;
        }

        short actorId = walking.actor().getOnlineID();
        if (actorId < 0) return false;
        int actorInstance = equip ? equipCandidate.actorInstance() : firearmMirrorActorInstance;
        var request = new FirearmWire.Request(operation, actorId, actorInstance,
                weaponId, kind, targetId, targetInstance);
        queuedFirearm = new PendingFirearm(id, lease, targetIdentity, request);
        return true;
    }

    private static long parseFirearmOperation(String id) {
        String prefix = "headless_firearm:";
        if (!id.startsWith(prefix)) return 0;
        String suffix = id.substring(prefix.length());
        if (suffix.isEmpty()) return 0;
        for (int index = 0; index < suffix.length(); index++) {
            if (suffix.charAt(index) < '0' || suffix.charAt(index) > '9') return 0;
        }
        try {
            return Long.parseLong(suffix);
        } catch (NumberFormatException invalid) {
            return 0;
        }
    }

    private boolean stationaryActionReady(long now) {
        return meleeSnapshot != null && meleeSnapshot.alive()
                && !meleeSnapshot.asleep() && !meleeSnapshot.onFloor() && meleeSnapshot.z() == floor
                && now - observationSentAt >= 0
                && now - observationSentAt < ObservationWire.MAX_AGE_MS * 1_000_000L
                && !walking.moving() && !routeActive && !stopRequested
                && requestedFacing == null && pendingFacingConfirmation == null
                && activeDoor == null && queuedDoor == null && walking.waitingDoor() == null
                && queuedMelee == null && inFlightMelee == null
                && !careActive && !selfCare.hasQueued() && careMovementConfirmed
                && walking.actor().getZi() == floor && walking.actor().getCurrentSquare() != null;
    }

    private boolean firearmTargetCurrent(PendingFirearm pending) {
        FirearmWire.Request request = pending.request();
        if (request.kind() == FirearmWire.Kind.EQUIP) {
            return equipCandidate != null && equipCandidate.actorInstance() == request.actorInstance()
                    && equipCandidate.weaponId() == request.weaponId();
        }
        if (!firearmMirrorConfirmed() || request.actorInstance() != firearmMirrorActorInstance
                || request.weaponId() != firearmMirrorWeapon.getID()) return false;
        if (request.kind() == FirearmWire.Kind.RELOAD) {
            InventoryItem magazine = firearmMirrorMagazine;
            return pending.targetIdentity() == null && request.targetId() == -1 && magazine != null
                    && request.reloadMagazineId() != 0 && request.reloadMagazineId() != request.weaponId()
                    && magazine.getID() == request.reloadMagazineId()
                    && findInventoryItem(walking.actor().getInventory(), magazine.getID()) == magazine;
        }
        if (pending.targetIdentity() == null || meleeSnapshot == null) return false;
        int matches = 0;
        for (var contact : meleeSnapshot.contacts()) {
            if (contact.kind() == ObservationWire.Kind.SERVER_ZOMBIE && contact.z() == floor
                    && contact.identity().equals(pending.targetIdentity())
                    && contact.id() == request.targetId() && contact.instance() == request.targetInstance()) {
                matches++;
            }
        }
        return matches == 1;
    }

    private void resolveFirearmInLua(PendingFirearm pending, String outcome, String detail) throws IOException {
        lua.call(runtime.rawget("resolveFirearm"), pending.id(), pending.lease(), outcome, detail);
    }

    boolean hasQueuedFirearm() {
        PendingFirearm pending = inFlightFirearm;
        return queuedFirearm != null || pending != null && pending.request().kind() == FirearmWire.Kind.RELOAD
                && System.nanoTime() - reloadPollAt >= 0;
    }

    FirearmWire.Request dispatchFirearm() throws IOException {
        long now = System.nanoTime();
        PendingFirearm active = inFlightFirearm;
        if (active != null) {
            var reload = active.request();
            if (reload.kind() != FirearmWire.Kind.RELOAD || now - reloadPollAt < 0) return null;
            return !inFlightFirearmRetired && stationaryActionReady(now) && firearmTargetCurrent(active)
                    ? reload : reload.withKind(FirearmWire.Kind.CANCEL_RELOAD);
        }
        PendingFirearm pending = queuedFirearm;
        if (pending == null) return null;
        queuedFirearm = null;
        FirearmWire.Request request = pending.request();
        if (observation == null
                || !pending.lease().equals(observation.rawget("generation"))
                || request.actorId() != walking.actor().getOnlineID()
                || !stationaryActionReady(now) || !firearmTargetCurrent(pending)) {
            resolveFirearmInLua(pending, "rejected", "dispatch_state_changed");
            return null;
        }
        inFlightFirearmRetired = false;
        reloadAcknowledged = false;
        reloadPollAt = now;
        inFlightFirearm = pending;
        LoginSession.event("ALIFE_FIREARM_QUEUED", request.kind() + " " + request.operation());
        return request;
    }

    private void cancelFirearm(String id, String lease) {
        PendingFirearm queued = queuedFirearm;
        if (queued != null && queued.id().equals(id) && queued.lease().equals(lease)) {
            queuedFirearm = null;
        }
        PendingFirearm inFlight = inFlightFirearm;
        if (inFlight != null && inFlight.id().equals(id) && inFlight.lease().equals(lease)) {
            inFlightFirearmRetired = true;
            reloadPollAt = System.nanoTime();
        }
    }

    void confirmFirearm(FirearmWire.Request request, FirearmWire.Result result) throws IOException {
        PendingFirearm pending = inFlightFirearm;
        boolean cancelReload = request.kind() == FirearmWire.Kind.CANCEL_RELOAD;
        var original = cancelReload ? request.withKind(FirearmWire.Kind.RELOAD) : request;
        if (pending == null || !pending.request().equals(original) || result.operation() != request.operation()) {
            throw new IOException("Companion firearm operation mismatch");
        }
        if (result.status() == FirearmWire.Status.PENDING) {
            if (request.kind() != FirearmWire.Kind.RELOAD) throw new IOException("Unexpected pending firearm result");
            if (!reloadAcknowledged) {
                reloadAcknowledged = true;
                LoginSession.event("ALIFE_FIREARM_RELOAD_PENDING", Long.toString(request.operation()));
            }
            reloadPollAt = System.nanoTime() + java.util.concurrent.TimeUnit.MILLISECONDS.toNanos(200);
            return;
        }
        try {
            LoginSession.event("ALIFE_FIREARM_RESULT", request.kind() + " " + request.operation() + " " + result.status());
            if (inFlightFirearmRetired) return;
            String outcome;
            String detail;
            switch (result.status()) {
                case RESOLVED -> { outcome = "resolved"; detail = "server_resolved"; }
                case HIT -> { outcome = "resolved"; detail = "hit"; }
                case MISS -> { outcome = "resolved"; detail = "miss"; }
                case EMPTY -> { outcome = "resolved"; detail = "empty"; }
                case UNSUPPORTED -> { outcome = "rejected"; detail = "unsupported"; }
                case REJECTED -> { outcome = "rejected"; detail = "server_rejected"; }
                case CANCELLED -> { outcome = "rejected"; detail = "server_cancelled"; }
                default -> throw new IOException("Unknown companion firearm result");
            }
            resolveFirearmInLua(pending, outcome, detail);
        } finally {
            inFlightFirearm = null;
            inFlightFirearmRetired = false;
        }
    }

    private boolean firearmBusy() {
        return queuedFirearm != null || inFlightFirearm != null;
    }

    boolean queueContainer(String intent) {
        if (intent == null || intent.length() > 128 || containerBusy() || firearmBusy()
                || !stationaryActionReady(System.nanoTime())) return false;
        String[] fields = intent.strip().split("\\s+");
        if (fields.length == 1 && fields[0].equals("retry")) {
            queuedContainer = lastContainerRequest;
            return queuedContainer != null;
        }
        if (nextContainerOperation == Long.MAX_VALUE) return false;
        try {
            var kind = ContainerActionWire.Kind.valueOf(fields[0].toUpperCase(Locale.ROOT));
            if (fields.length != (kind == ContainerActionWire.Kind.OPEN ? 3 : 4)) return false;
            long id = Long.parseLong(fields[1]);
            long revision = Long.parseLong(fields[2]);
            int item = kind == ContainerActionWire.Kind.OPEN ? 0 : Integer.parseInt(fields[3]);
            if (id <= 0 || revision <= 0 || kind == ContainerActionWire.Kind.TAKE && item == 0) return false;
            queuedContainer = new ContainerActionWire.Request(++nextContainerOperation,
                    walking.actor().getOnlineID(), kind, id, revision, item);
            return true;
        } catch (IllegalArgumentException invalid) {
            return false;
        }
    }

    private boolean containerBusy() { return queuedContainer != null || inFlightContainer != null; }

    boolean hasQueuedContainer() { return queuedContainer != null; }

    ContainerActionWire.Request dispatchContainer() {
        var request = queuedContainer;
        queuedContainer = null;
        if (request == null || inFlightContainer != null || firearmBusy() || !stationaryActionReady(System.nanoTime())) {
            if (request != null) recordContainerResult(request, new ContainerActionWire.Result(
                    request.operation(), ContainerActionWire.Status.REJECTED, 0));
            return null;
        }
        return inFlightContainer = request;
    }

    void confirmContainer(ContainerActionWire.Request request, ContainerActionWire.Result result) throws IOException {
        if (inFlightContainer == null || !inFlightContainer.equals(request) || result.operation() != request.operation()) {
            throw new IOException("Companion container operation mismatch");
        }
        inFlightContainer = null;
        recordContainerResult(request, result);
    }

    private void recordContainerResult(ContainerActionWire.Request request, ContainerActionWire.Result result) {
        if (request.kind() == ContainerActionWire.Kind.TAKE && result.status() == ContainerActionWire.Status.APPLIED) {
            scavengeInventoryAfter = System.nanoTime();
        }
        lastContainerRequest = request;
        lastContainerResult = result;
        LoginSession.event("ALIFE_CONTAINER_RESULT", request.kind() + " " + result.operation() + " "
                + result.status() + " revision=" + result.revision());
    }

    private KahluaTable containerResult() {
        if (lastContainerResult == null) return null;
        var result = lua.table();
        result.rawset("operation", Long.toString(lastContainerResult.operation()));
        result.rawset("containerId", Long.toString(lastContainerRequest.containerId()));
        result.rawset("kind", lastContainerRequest.kind().name().toLowerCase(Locale.ROOT));
        result.rawset("status", lastContainerResult.status().name().toLowerCase(Locale.ROOT));
        result.rawset("revision", Long.toString(lastContainerResult.revision()));
        return result;
    }

    SelfCareWire.Request dispatchSelfCare() { return selfCare.dispatch(System.nanoTime()); }

    void confirmSelfCare(SelfCareWire.Request request, SelfCareWire.Result result) throws IOException {
        selfCare.confirm(request, result);
        if (request.phase() == SelfCareWire.Phase.START || result.status() != SelfCareWire.Status.RUNNING) {
            LoginSession.event("ALIFE_SELF_CARE_RESULT", request.kind() + " " + request.operation() + " " + result.status());
        }
    }

    void observe(ObservationWire.Snapshot snapshot, ObservationWire.Needs needsSnapshot,
                 SelfCareWire.View selfCareView, ObservationWire.MeleeEquipment equipment,
                 ObservationWire.FirearmEquipment firearmEquipment,
                 ObservationWire.EquipCandidate equipCandidate, NearbyWorldWire.View nearbyWorld,
                 String generation, long sentAt) {
        long now = System.nanoTime();
        long age = now - sentAt;
        if (age < 0 || age >= ObservationWire.MAX_AGE_MS * 1_000_000L
                || hasObservationTimestamp && sentAt <= observationSentAt) return;
        hasObservationTimestamp = true;
        observationSentAt = sentAt;
        observation = null;
        queuedMelee = null;
        meleeSnapshot = snapshot;
        meleeEquipment = equipment;
        this.equipCandidate = equipCandidate;
        if (snapshot == null || !snapshot.alive()) {
            nearbySample = null;
        } else if (nearbyWorld != null) {
            nearbySample = new NearbySample(nearbyTable(nearbyWorld, sentAt), sentAt, snapshot.x(), snapshot.y(), snapshot.z());
        } else if (nearbySample != null && nearbySample.z() != snapshot.z()) {
            nearbySample = null;
        }
        boolean firearmConfirmed = snapshot != null && snapshot.alive()
                ? reconcileFirearmEquipment(firearmEquipment) : reconcileFirearmEquipment(null);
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
        sample.rawset("staggered", snapshot.staggered());
        sample.rawset("gait", snapshot.gait().name().toLowerCase(Locale.ROOT));
        sample.rawset("complete", snapshot.complete());
        sample.rawset("meleeEquipped", equipment != null);
        if (firearmConfirmed) {
            sample.rawset("firearmEquipmentConfirmed", true);
        }
        if (equipCandidate != null) sample.rawset("equipWeaponId", (double) equipCandidate.weaponId());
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
            view.rawset("staggered", contact.staggered());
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

    private KahluaTable nearbyTable(NearbyWorldWire.View world, long sentAt) {
        var view = lua.table();
        var rooms = lua.table();
        var containers = lua.table();
        view.rawset("complete", world.complete());
        view.rawset("sample", Long.toString(sentAt));
        view.rawset("rooms", rooms);
        view.rawset("containers", containers);
        view.rawset("knowledge", knowledgeTable(world.knowledge()));
        int index = 1;
        for (var room : world.rooms()) {
            var row = lua.table();
            row.rawset("id", Long.toString(room.id()));
            row.rawset("revision", Long.toString(room.revision()));
            row.rawset("name", room.name());
            row.rawset("minX", (double) room.minX());
            row.rawset("minY", (double) room.minY());
            row.rawset("maxX", (double) room.maxX());
            row.rawset("maxY", (double) room.maxY());
            row.rawset("z", (double) room.z());
            rooms.rawset((double) index++, row);
        }
        index = 1;
        for (var container : world.containers()) {
            var row = point(container.x(), container.y(), container.z());
            row.rawset("id", Long.toString(container.id()));
            row.rawset("revision", Long.toString(container.revision()));
            row.rawset("roomId", container.roomId() == NearbyWorldWire.NO_ROOM ? null : Long.toString(container.roomId()));
            row.rawset("type", container.type());
            row.rawset("explored", container.explored());
            row.rawset("itemCount", (double) container.itemCount());
            row.rawset("contentsComplete", container.contentsComplete());
            var items = lua.table();
            int itemIndex = 1;
            for (var item : container.items()) {
                var entry = lua.table();
                entry.rawset("id", Integer.toString(item.id()));
                entry.rawset("type", item.type());
                entry.rawset("count", (double) item.count());
                entry.rawset("uses", (double) item.uses());
                entry.rawset("use", item.use().name().toLowerCase(Locale.ROOT));
                items.rawset((double) itemIndex++, entry);
            }
            row.rawset("items", items);
            containers.rawset((double) index++, row);
        }
        return view;
    }

    private KahluaTable knowledgeTable(WorldKnowledgeWire.View knowledge) {
        KahluaTable result = lua.table();
        KahluaTable buildings = lua.table();
        KahluaTable squares = lua.table();
        KahluaTable clues = lua.table();
        result.rawset("buildings", buildings);
        result.rawset("squares", squares);
        result.rawset("clues", clues);
        int index = 1;
        for (WorldKnowledgeWire.Building building : knowledge.buildings()) {
            KahluaTable row = lua.table();
            KahluaTable goals = lua.table();
            row.rawset("id", Long.toString(building.id()));
            row.rawset("revision", Long.toString(building.revision()));
            row.rawset("minX", (double) building.minX());
            row.rawset("minY", (double) building.minY());
            row.rawset("maxX", (double) building.maxX());
            row.rawset("maxY", (double) building.maxY());
            row.rawset("goals", goals);
            int goalIndex = 1;
            for (WorldKnowledgeWire.Goal goal : building.goals()) {
                KahluaTable entry = point(goal.x(), goal.y(), goal.z());
                entry.rawset("roomId", Long.toString(goal.roomId()));
                goals.rawset((double) goalIndex++, entry);
            }
            buildings.rawset((double) index++, row);
        }
        index = 1;
        for (WorldKnowledgeWire.Square square : knowledge.squares()) {
            KahluaTable row = point(square.x(), square.y(), square.z());
            row.rawset("id", square.x() + ":" + square.y() + ":" + square.z());
            row.rawset("revision", Long.toString(square.revision()));
            row.rawset("roomId", square.roomId() == NearbyWorldWire.NO_ROOM ? null : Long.toString(square.roomId()));
            row.rawset("buildingId", square.buildingId() == NearbyWorldWire.NO_ROOM
                    ? null : Long.toString(square.buildingId()));
            row.rawset("walkable", square.walkable());
            squares.rawset((double) index++, row);
        }
        index = 1;
        for (WorldKnowledgeWire.Clue clue : knowledge.clues()) {
            KahluaTable row = point(clue.x(), clue.y(), clue.z());
            row.rawset("id", Long.toString(clue.eventId()));
            row.rawset("buildingId", clue.buildingId() == NearbyWorldWire.NO_ROOM
                    ? null : Long.toString(clue.buildingId()));
            row.rawset("kind", clue.kind().name().toLowerCase(Locale.ROOT));
            row.rawset("radius", (double) clue.radius());
            row.rawset("ageMs", (double) clue.ageMs());
            row.rawset("occluded", clue.occluded());
            clues.rawset((double) index++, row);
        }
        return result;
    }

    private KahluaTable freshNearbyWorld(KahluaTable body, long now) {
        if (body == null || nearbySample == null || now - nearbySample.sentAt() >= 2_500_000_000L) return null;
        if (!(body.rawget("x") instanceof Double x) || !(body.rawget("y") instanceof Double y)
                || !(body.rawget("z") instanceof Double z) || z != nearbySample.z()
                || Math.hypot(x - nearbySample.x(), y - nearbySample.y()) > 2) return null;
        return nearbySample.view();
    }

    ObservationWire.Snapshot freshTeamMember() {
        return hasObservationTimestamp && System.nanoTime() - observationSentAt < ObservationWire.MAX_AGE_MS * 1_000_000L
                ? meleeSnapshot : null;
    }

    private KahluaTable teamView(int slot, int size, IntFunction<ObservationWire.Snapshot> members) {
        if (size <= 1) return null;
        var view = lua.table();
        var roster = lua.table();
        view.rawset("slot", (double) slot);
        view.rawset("size", (double) size);
        view.rawset("members", roster);
        for (int index = 0; index < size; index++) {
            if (index == slot) continue;
            var snapshot = members.apply(index);
            if (snapshot == null) continue;
            var member = point(snapshot.x(), snapshot.y(), snapshot.z());
            member.rawset("alive", snapshot.alive());
            member.rawset("identity", "slot:" + index);
            if (Float.isFinite(snapshot.direction())) member.rawset("direction", (double) snapshot.direction());
            roster.rawset((double) (index + 1), member);
        }
        return view;
    }

    void tick(MovementTransport transport, MovementTransport stop, boolean awaitingStop, boolean movementConfirmed,
              int slot, int teamSize, IntFunction<ObservationWire.Snapshot> members) throws IOException {
        careMovementConfirmed = movementConfirmed && !awaitingStop && !stopRequested;
        var actor = walking.actor();
        if (walking.crossingStairs()) {
            if (stopRequested) {
                stopRequested = false;
                walking.publishStationary(stop);
            } else if (!awaitingStop) {
                walking.tick(transport);
            }
            return;
        }
        if (actor.getCurrentSquare() != null && !actor.getCurrentSquare().HasStairs()) floor = actor.getZi();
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
                    (double) clock.getNightsSurvived(), (double) clock.getTimeOfDay(), freshNeeds,
                    freshNearbyWorld(fresh, now), teamView(slot, teamSize, members));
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
                    LoginSession.event("ALIFE_STATE", decision, "actor=" + actor.getOnlineID());
                }
            }
        }
        // Facing is a stationary movement sample. Never replace an in-flight route or a stop.
        if (requestedFacing != null && queuedMelee == null && inFlightMelee == null && !firearmBusy() && !containerBusy()
                && !walking.moving() && movementConfirmed && !awaitingStop && !stopRequested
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
            queuedFirearm = null;
            inFlightFirearm = null;
            inFlightFirearmRetired = false;
            queuedContainer = null;
            inFlightContainer = null;
            try {
                clearFirearmMirror();
            } catch (RuntimeException failure) {
                LoginSession.event("ALIFE_CLEANUP_FAILED", "firearm mirror " + failure.getClass().getSimpleName());
            }
            cancel();
            LoginSession.event("ALIFE_RELEASED");
        }
    }
}

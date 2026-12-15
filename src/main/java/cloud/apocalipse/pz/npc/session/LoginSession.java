package cloud.apocalipse.pz.npc.session;

import static zombie.core.raknet.RakNetPeerInterface.*;

import cloud.apocalipse.pz.npc.bootstrap.ConnectionConfig;
import cloud.apocalipse.pz.npc.content.DefinitionLoader;
import cloud.apocalipse.pz.npc.content.HeadlessContent;
import cloud.apocalipse.pz.npc.content.ModCatalog;
import cloud.apocalipse.pz.npc.protocol.ConnectionDetailsDecoder;
import cloud.apocalipse.pz.npc.transport.RakNetTransport;
import cloud.apocalipse.pz.npc.world.WorldBootstrap;
import cloud.apocalipse.pz.npc.world.WorldStream;
import java.io.IOException;
import java.io.PrintStream;
import java.util.Set;
import java.util.concurrent.atomic.AtomicBoolean;
import zombie.core.Core;
import zombie.core.secure.PZcrypt;
import zombie.network.PacketTypes.PacketType;
import zombie.network.ServerWorldDatabase;
import zombie.network.fields.character.Prediction;
import zombie.network.packets.connection.QueuePacket.MessageType;
import zombie.network.packets.service.ChecksumPacket;

public final class LoginSession {
    private static final PrintStream EVENTS = System.out;
    private static final Set<String> DENIALS = Set.of("InvalidUsernamePassword", "UnknownUsername", "AlreadyConnected",
            "ServerFull", "AccessDenied", "Banned", "BannedReason", "ClientVersionMismatch", "WrongAuthenticationMethod",
            "InvalidUsername", "Ping", "UserPasswordRequired");
    private final ConnectionConfig config;
    private final ModCatalog mods;
    private final AtomicBoolean stopping;
    private final Goal goal;
    private final ConnectionDetailsDecoder details = new ConnectionDetailsDecoder();
    private Stage stage = Stage.CONNECTING;
    private long deadline;
    private long queueGrantedAt;
    private CharacterAdmission character;
    private WorldStream world;
    private WalkingSession walking;
    private boolean reloadingCenter;

    public LoginSession(ConnectionConfig config, ModCatalog mods, AtomicBoolean stopping, Goal goal) {
        this.config = config;
        this.mods = mods;
        this.stopping = stopping;
        this.goal = goal;
        if (goal == Goal.WALK && config.walkTarget() == null) {
            throw new IllegalArgumentException("Set NPC_WALK_TARGET to the destination tile x,y");
        }
    }

    public int run() throws IOException, InterruptedException {
        try (var transport = new RakNetTransport(config.localPort())) {
            event("PEER_READY");
            int status = transport.connect(config.host(), config.port(), config.serverPassword());
            if (status != 0) {
                return fail("TRANSPORT_REJECTED", "connect-status-" + status);
            }
            deadline = System.nanoTime() + config.timeout().toNanos();
            while (!stopping.get()) {
                if (System.nanoTime() >= deadline) {
                    if (stage == Stage.HOLDING) {
                        transport.disconnect();
                        event("DISCONNECTED");
                        return 0;
                    }
                    return fail(switch (stage) {
                        case CONNECTING -> "TRANSPORT_TIMEOUT";
                        case AUTHENTICATING -> "LOGIN_TIMEOUT";
                        case WAITING_FOR_QUEUE -> "QUEUE_TIMEOUT";
                        case VALIDATING_CONTENT -> "CHECKSUM_TIMEOUT";
                        case ADMITTING_CHARACTER -> "CHARACTER_TIMEOUT";
                        case STREAMING_WORLD -> "WORLD_TIMEOUT";
                        case WALKING -> "WALK_TIMEOUT";
                        case HOLDING -> throw new AssertionError(stage);
                    }, "deadline-exceeded");
                }
                if (stage == Stage.STREAMING_WORLD) {
                    world.tick(transport);
                }
                if (stage == Stage.WALKING) {
                    walking.tick(transport);
                    if (walking.finished()) {
                        hold();
                    }
                }
                var frame = transport.poll();
                if (frame == null) {
                    Thread.sleep(2);
                    continue;
                }
                Integer result = receive(transport, frame);
                if (result != null) {
                    return result;
                }
            }
            transport.disconnect();
            event("STOPPED");
            return 1;
        } finally {
            try {
                if (walking != null) {
                    walking.close();
                }
            } finally {
                if (world != null) {
                    world.close();
                }
            }
        }
    }

    private Integer receive(RakNetTransport transport, RakNetTransport.Frame frame) throws IOException {
        switch (frame.id()) {
            case ID_CONNECTION_REQUEST_ACCEPTED -> {
                if (stage == Stage.CONNECTING) {
                    transport.accept(frame.guid());
                    event("TRANSPORT_CONNECTED");
                    transport.send(PacketType.Login, packet -> {
                        packet.putUTF(config.username());
                        packet.putUTF(PZcrypt.hash(ServerWorldDatabase.encrypt(config.password())));
                        packet.putUTF(Core.getInstance().getVersionNumber());
                        packet.putInt(1); // Ordinary account/password authentication
                    });
                    stage = Stage.AUTHENTICATING;
                    deadline = System.nanoTime() + config.timeout().toNanos();
                    event("LOGIN_SENT");
                }
            }
            case ID_CONNECTION_ATTEMPT_FAILED -> {
                if (stage == Stage.CONNECTING) {
                    return fail("TRANSPORT_TIMEOUT", "connection-attempt-failed");
                }
            }
            case ID_ALREADY_CONNECTED, ID_CONNECTION_BANNED, ID_INVALID_PASSWORD, ID_NO_FREE_INCOMING_CONNECTIONS,
                 ID_INCOMPATIBLE_PROTOCOL_VERSION -> {
                if (stage == Stage.CONNECTING) {
                    return fail("TRANSPORT_REJECTED", "raknet-" + frame.id());
                }
            }
            case ID_DISCONNECTION_NOTIFICATION, ID_CONNECTION_LOST, ID_REMOTE_CONNECTION_LOST,
                 ID_REMOTE_DISCONNECTION_NOTIFICATION -> {
                if (transport.owns(frame)) {
                    transport.remoteClosed();
                    return fail("CONNECTION_LOST", "raknet-" + frame.id());
                }
            }
            case ID_USER_PACKET_ENUM -> {
                if (transport.owns(frame)) {
                    return receiveUserPacket(transport, frame);
                }
            }
            default -> { /* Native traffic outside the admission handshake. */ }
        }
        return null;
    }

    private Integer receiveUserPacket(RakNetTransport transport, RakNetTransport.Frame frame) throws IOException {
        var payload = frame.payload();
        PacketType type = PacketType.getById(payload.getShort());
        if (type == PacketType.AccessDenied) {
            String reason = payload.getUTF().split("##", 2)[0];
            return fail("LOGIN_DENIED", DENIALS.contains(reason) ? reason : "server-denied");
        }
        if (type == PacketType.GoogleAuthRequest && stage == Stage.AUTHENTICATING) {
            return fail("LOGIN_DENIED", "second-factor-required");
        }
        if (type == PacketType.Kicked) {
            return fail(stage == Stage.ADMITTING_CHARACTER ? "CHARACTER_REJECTED" : "SERVER_KICKED", "server-kick");
        }
        if (type == PacketType.RequestData && stage == Stage.AUTHENTICATING) {
            var update = details.receive(payload);
            if (update.acknowledge()) {
                transport.send(PacketType.RequestData, ConnectionDetailsDecoder::writeAcknowledgement);
            }
            if (update.details() != null) {
                event("ACCOUNT_ADMITTED");
                var requiredIds = update.details().requirements().stream().map(ConnectionDetailsDecoder.RequiredMod::id).toList();
                try {
                    var ordered = mods.resolve(requiredIds);
                    event("CONTENT_RESOLVED", Integer.toString(ordered.size()));
                    if (goal != Goal.CONNECTION) {
                        HeadlessContent.load(config.cache(), ordered);
                        event("MODS_LOADED", Integer.toString(ordered.size()));
                        if (goal.streamsWorld()) {
                            WorldBootstrap.readServerWorld(update.details());
                        }
                    } else if (!ordered.isEmpty()) {
                        event("DEFINITIONS_PARSED", Integer.toString(DefinitionLoader.load(ordered).size()));
                    }
                } catch (ModCatalog.ContentException error) {
                    String id = error.modId().matches("[a-zA-Z0-9._-]{1,128}") ? error.modId() : "invalid-mod-id";
                    return fail(error.reason().equals("missing") ? "CONTENT_MISSING" : "CONTENT_INCOMPATIBLE", id);
                }
                event("CHECKSUM_PENDING");
                transport.send(PacketType.LoginQueueRequest, packet -> { });
                stage = Stage.WAITING_FOR_QUEUE;
                deadline = System.nanoTime() + config.timeout().toNanos();
                event("QUEUE_REQUESTED");
            }
        }
        if (type == PacketType.LoginQueueRequest && stage == Stage.WAITING_FOR_QUEUE) {
            var message = payload.getEnum(MessageType.class);
            if (message == MessageType.PlaceInQueue) {
                event("QUEUED", Integer.toString(payload.getByte() & 255));
            } else if (message == MessageType.ConnectionImmediate) {
                queueGrantedAt = System.nanoTime();
                event("QUEUE_GRANTED");
                if (goal != Goal.CONNECTION) {
                    var checksum = new ChecksumPacket();
                    checksum.setPacketTotalChecksum();
                    transport.send(PacketType.Checksum, checksum::write);
                    stage = Stage.VALIDATING_CONTENT;
                    deadline = System.nanoTime() + config.timeout().toNanos();
                    event("CHECKSUM_SENT");
                } else {
                    hold();
                }
            }
        }
        if (type == PacketType.Checksum && stage == Stage.VALIDATING_CONTENT) {
            if (payload.getShort() != 1) {
                return fail("CHECKSUM_REJECTED", "unexpected-response");
            }
            boolean lua = payload.getBoolean();
            boolean scripts = payload.getBoolean();
            boolean animations = payload.getBoolean();
            if (!lua || !scripts || !animations) {
                return fail("CHECKSUM_REJECTED", "lua=" + lua + " scripts=" + scripts + " animations=" + animations);
            }
            event("CONTENT_VALIDATED");
            if (goal == Goal.CHARACTER || goal.streamsWorld()) {
                character = new CharacterAdmission(config.username(), queueGrantedAt, goal.streamsWorld(), goal == Goal.WALK);
                character.start(transport);
                stage = Stage.ADMITTING_CHARACTER;
                deadline = System.nanoTime() + config.timeout().toNanos();
            } else {
                hold();
            }
        }
        if (world != null) {
            world.receive(transport, type, payload);
            if (stage == Stage.STREAMING_WORLD && world.ready()) {
                if (config.reloadCenter() && !reloadingCenter) {
                    world.reloadCenter();
                    reloadingCenter = true;
                    deadline = System.nanoTime() + config.timeout().toNanos();
                } else {
                    if (reloadingCenter) {
                        event("WORLD_RELOADED");
                    }
                    if (goal == Goal.WALK) {
                        walking = new WalkingSession(world.cell(), config.username(), character.spawn(), character.profile(), config.walkTarget());
                        stage = Stage.WALKING;
                        deadline = System.nanoTime() + config.timeout().toNanos();
                    } else {
                        hold();
                    }
                }
            }
        }
        if (type == PacketType.Teleport && walking != null && walking.receiveCorrection(transport, payload)
                && stage == Stage.WALKING) {
            hold();
        }
        if (type == PacketType.PlayerUpdateReliable && goal == Goal.CHARACTER && stage == Stage.HOLDING) {
            short id = payload.getShort();
            var prediction = new Prediction();
            prediction.parse(payload, null);
            event("PLAYER_UPDATE_OBSERVED", id + " " + prediction.x + " " + prediction.y + " " + prediction.z);
        }
        if (character != null && (stage == Stage.ADMITTING_CHARACTER || stage == Stage.HOLDING)) {
            switch (character.receive(transport, type, payload)) {
                case ADVANCED -> deadline = System.nanoTime() + config.timeout().toNanos();
                case ADMITTED -> {
                    if (goal.streamsWorld()) {
                        var spawn = character.spawn();
                        int x = (int) Math.floor(spawn.x());
                        int y = (int) Math.floor(spawn.y());
                        event("WORLD_SPAWN", x + " " + y);
                        world = new WorldStream(x, y);
                        stage = Stage.STREAMING_WORLD;
                        deadline = System.nanoTime() + config.timeout().toNanos();
                    } else {
                        hold();
                    }
                }
                case NONE -> { }
            }
        }
        return null;
    }

    private void hold() {
        stage = Stage.HOLDING;
        deadline = System.nanoTime() + config.hold().toNanos();
    }

    public static void event(String event, String... details) {
        EVENTS.println("NPC_EVENT " + event + (details.length == 0 ? "" : " " + String.join(" ", details)));
    }

    private static int fail(String event, String reason) {
        event(event, reason);
        return 1;
    }

    public enum Goal {
        CONNECTION, CONTENT, CHARACTER, WORLD, WALK;

        public boolean streamsWorld() { return this == WORLD || this == WALK; }
    }

    private enum Stage { CONNECTING, AUTHENTICATING, WAITING_FOR_QUEUE, VALIDATING_CONTENT, ADMITTING_CHARACTER, STREAMING_WORLD, WALKING, HOLDING }
}

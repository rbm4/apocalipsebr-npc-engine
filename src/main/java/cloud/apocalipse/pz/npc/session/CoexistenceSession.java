package cloud.apocalipse.pz.npc.session;

import cloud.apocalipse.pz.companion.Wire;
import cloud.apocalipse.pz.companion.ZombieWire;
import cloud.apocalipse.pz.npc.transport.NativeConnection;
import cloud.apocalipse.pz.npc.transport.RakNetTransport;
import cloud.apocalipse.pz.npc.world.WorldBootstrap;
import cloud.apocalipse.pz.npc.world.WorldStream;
import java.io.IOException;
import java.time.Duration;
import java.nio.ByteBuffer;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;
import zombie.GameTime;
import zombie.VirtualZombieManager;
import zombie.characters.IsoPlayer;
import zombie.characters.IsoZombie;
import zombie.core.network.ByteBufferReader;
import zombie.core.raknet.UdpConnection;
import zombie.iso.IsoCamera;
import zombie.iso.IsoChunkMap;
import zombie.iso.LosUtil;
import zombie.iso.areas.isoregion.IsoRegions;
import zombie.network.GameClient;
import zombie.network.PacketTypes.PacketType;
import zombie.network.packets.character.DeadPlayerPacket;
import zombie.network.packets.character.PlayerDamagePacket;
import zombie.network.packets.character.ZombieListPacket;
import zombie.network.packets.character.ZombieSimulationReliablePacket;
import zombie.pathfind.nativeCode.PathfindNative;
import zombie.pathfind.PolygonalMap2;
import zombie.popman.NetworkZombieSimulator;
import zombie.vehicles.Clipper;
import zombie.vehicles.VehicleManager;

/** Runs the original client zombie actors on the session thread while the server delegates them. */
final class CoexistenceSession implements AutoCloseable {
    private static final long TICK = Duration.ofMillis(50).toNanos();
    private static final long ZOMBIE_SEND = Duration.ofMillis(200).toNanos();
    private static final long PLAYER_SEND = Duration.ofSeconds(1).toNanos();
    private static final long ACQUIRE_TIMEOUT = Duration.ofSeconds(10).toNanos();
    private static final long COMPANION_TTL = Duration.ofSeconds(1).toNanos();
    private final UdpConnection connection;
    private final Map<Short, Long> companionGrants = new HashMap<>();
    private long companionExpires;
    private final WalkingSession player;
    private final NetworkZombieSimulator simulator = NetworkZombieSimulator.getInstance();
    private final Set<Short> authorized = new TreeSet<>();
    private final Map<Short, Position> firstPositions = new HashMap<>();
    private final Set<Short> reportedMovement = new TreeSet<>();
    private final Map<Short, Long> awaitingSnapshot = new HashMap<>();
    private final ZombieSimulationReliablePacket updates = new ZombieSimulationReliablePacket();
    private long nextTick;
    private long nextZombieSend;
    private long nextPlayerSend;
    private boolean pathfinderStarted;
    private boolean polygonalMapStarted;
    private boolean regionsStarted;
    private boolean dead;

    CoexistenceSession(WorldStream world, WalkingSession player, RakNetTransport transport) throws IOException {
        this(world, player, new NativeConnection(transport));
    }

    static CoexistenceSession companion(WorldStream world, WalkingSession player) throws IOException {
        // Native client AI requires a local owner object. Companion exchanges carry only typed movement.
        return new CoexistenceSession(world, player, new UdpConnection(null, 0, 0) {
            @Override public boolean isFullyConnected() { return GameClient.connection == this; }
            @Override public void endPacket(int priority, int reliability, byte ordering) { cancelPacket(); }
            @Override public void endPacketUnreliable() { cancelPacket(); }
        });
    }

    private CoexistenceSession(WorldStream world, WalkingSession player, UdpConnection connection) throws IOException {
        this.player = player;
        this.connection = connection;
        connection.setPlayerAt(0, player.actor());
        connection.setReady(true);
        GameClient.connection = connection;
        IsoCamera.setCameraCharacter(player.actor());
        VehicleManager.instance = new VehicleManager();
        try {
            LosUtil.init(IsoChunkMap.chunkWidthInTiles, IsoChunkMap.chunkWidthInTiles);
            Clipper.init();
            PathfindNative.init();
            var chunks = world.loadedChunks();
            var metaGrid = WorldBootstrap.initializeStreamMetadata(chunks);
            PolygonalMap2.instance.init(metaGrid);
            polygonalMapStarted = true;
            PathfindNative.instance.init(metaGrid);
            pathfinderStarted = true;
            chunks.forEach(PolygonalMap2.instance::addChunkToWorld);
            chunks.forEach(PathfindNative.instance::addChunkToWorld);
            IsoRegions.init();
            regionsStarted = true;
            LoginSession.event("COEXIST_READY", Short.toString(player.actor().getOnlineID()));
        } catch (IOException | RuntimeException | LinkageError error) {
            try {
                close();
            } catch (RuntimeException | LinkageError cleanup) {
                error.addSuppressed(cleanup);
            }
            throw error;
        }
    }

    void tick(RakNetTransport transport) throws IOException {
        long now = System.nanoTime();
        if (!tickSimulation(now)) return;
        if (now >= nextZombieSend) {
            sendZombieState(transport, now);
            nextZombieSend = now + ZOMBIE_SEND;
        }
        if (!player.moving() && now >= nextPlayerSend) {
            player.publishStationary(transport);
            nextPlayerSend = now + PLAYER_SEND;
        }
        ((NativeConnection) connection).checkSendFailure();
    }

    private boolean tickSimulation(long now) {
        if (dead || now < nextTick) return false;
        nextTick = now + TICK;
        GameTime.instance.fpsMultiplier = 3;
        IsoRegions.update();
        PolygonalMap2.instance.updateMain();
        PathfindNative.instance.updateMain();
        for (short id : authorized) {
            var zombie = GameClient.getZombie(id);
            if (zombie != null && zombie.getOwner() == connection && !zombie.isDead()) {
                // Once a roaming replica reaches the handoff boundary, report its last
                // step and wait for the server's encounter controller to take over.
                // RakNet-owned zombies keep the ordinary native simulation path.
                if (companionGrants.containsKey(id) && Math.hypot(zombie.getX() - player.actor().getX(),
                        zombie.getY() - player.actor().getY()) <= ZombieWire.CONTACT_DISTANCE) continue;
                player.actor().TestZombieSpotPlayer(zombie);
                // Native footstep events can register FMOD parameters even with a dummy emitter.
                zombie.getFMODParameters().parameterList.clear();
                zombie.preupdate();
                zombie.update();
                zombie.postupdate();
            }
        }
        return true;
    }

    void tickCompanion() {
        expireCompanionGrants();
        if (tickSimulation(System.nanoTime())) VirtualZombieManager.instance.update();
    }

    ZombieWire.Request companionReport() {
        expireCompanionGrants();
        var moves = new ArrayList<ZombieWire.Movement>(companionGrants.size());
        for (var entry : companionGrants.entrySet()) {
            var zombie = GameClient.getZombie(entry.getKey());
            if (zombie == null || zombie.getOwner() != connection || zombie.isDead() || zombie.getCurrentSquare() == null) continue;
            moves.add(new ZombieWire.Movement(entry.getKey(), entry.getValue(), zombie.getX(), zombie.getY(), zombie.getZ(),
                    zombie.getDirectionAngleRadians()));
            recordMovement(zombie);
        }
        return new ZombieWire.Request(player.actor().getOnlineID(), moves);
    }

    void applyCompanionGrants(ZombieWire.Result result, long sentAt) throws IOException {
        if (result.actorId() != player.actor().getOnlineID()) throw new IOException("Unexpected zombie actor");
        if (System.nanoTime() - sentAt >= COMPANION_TTL) {
            expireCompanionGrants();
            return;
        }
        var next = new TreeSet<Short>();
        for (var grant : result.grants()) next.add(grant.id());
        for (short id : List.copyOf(companionGrants.keySet())) {
            if (!next.contains(id)) dropCompanionZombie(id);
        }
        for (var grant : result.grants()) {
            var current = companionGrants.get(grant.id());
            if (grant.baseline().length == 0) {
                // A chunk replacement or expired timer may already have removed this replica.
                if (current != null && current != grant.generation()) throw new IOException("Missing zombie baseline");
                continue;
            }
            if (current != null) dropCompanionZombie(grant.id());
            var body = ByteBuffer.wrap(grant.baseline());
            if (body.remaining() < Short.BYTES || body.getShort(0) != grant.id()) {
                throw new IOException("Zombie snapshot ID does not match its grant");
            }
            var packet = ByteBuffer.allocate(Short.BYTES + body.remaining());
            packet.putShort((short) 1).put(body).flip();
            var reader = new ByteBufferReader(packet);
            simulator.receivePacket(reader, connection);
            if (reader.remaining() != 0) throw new IOException("Trailing zombie snapshot bytes");
            var zombie = GameClient.getZombie(grant.id());
            if (zombie != null) {
                if (zombie.getOwner() != connection) simulator.becomeLocal(zombie);
                // A server-selected pursuit can arrive before a native path goal has
                // been published. Resume that known target through the native pathfinder.
                if (zombie.getTarget() == player.actor() && !zombie.isUseless()
                        && zombie.getPathFindBehavior2().isGoalNone()) zombie.pathToCharacter(player.actor());
                companionGrants.put(grant.id(), grant.generation());
                authorized.add(grant.id());
                LoginSession.event("ZOMBIE_ASSIGNED", Short.toString(grant.id()));
            }
        }
        // Keep the native simulator authorization in sync, including its set used by becomeLocal.
        var ids = ByteBuffer.allocate(Short.BYTES * (authorized.size() + 1));
        ids.putShort((short) authorized.size());
        for (short id : authorized) ids.putShort(id);
        receiveAuthority(new ByteBufferReader(ids.flip()));
        companionExpires = sentAt + COMPANION_TTL;
    }

    void dropOutside(Wire.ChunkPosition center) {
        for (short id : List.copyOf(companionGrants.keySet())) {
            var zombie = GameClient.getZombie(id);
            if (zombie == null || !center.contains(Wire.ChunkPosition.at(zombie.getX(), zombie.getY()))) dropCompanionZombie(id);
        }
    }

    void dropChunk(int x, int y) {
        var chunk = new Wire.ChunkPosition(x, y);
        for (short id : List.copyOf(companionGrants.keySet())) {
            var zombie = GameClient.getZombie(id);
            if (zombie == null || chunk.equals(Wire.ChunkPosition.at(zombie.getX(), zombie.getY()))) dropCompanionZombie(id);
        }
    }

    private void expireCompanionGrants() {
        if (!companionGrants.isEmpty() && System.nanoTime() - companionExpires >= 0) {
            for (short id : List.copyOf(companionGrants.keySet())) dropCompanionZombie(id);
        }
    }

    private void dropCompanionZombie(short id) {
        companionGrants.remove(id);
        authorized.remove(id);
        firstPositions.remove(id);
        reportedMovement.remove(id);
        var zombie = GameClient.getZombie(id);
        if (zombie != null) {
            simulator.becomeRemote(zombie);
            VirtualZombieManager.instance.removeZombieFromWorld(zombie);
            simulator.remove(zombie);
            // Pooling may happen later, after a new baseline has reused the ID.
            zombie.onlineId = -1;
        }
        LoginSession.event("ZOMBIE_RELEASED", Short.toString(id));
    }

    private void sendZombieState(RakNetTransport transport, long now) throws IOException {
        var missing = new ArrayList<Short>();
        for (short id : authorized) {
            var zombie = GameClient.getZombie(id);
            if (zombie == null) {
                Long beganWaiting = awaitingSnapshot.putIfAbsent(id, now);
                if (beganWaiting != null && now - beganWaiting >= ACQUIRE_TIMEOUT) {
                    throw new IOException("No usable streamed snapshot for delegated zombie " + id);
                }
                if (missing.size() < NetworkZombieSimulator.MAX_ZOMBIES_PER_UPDATE) {
                    missing.add(id);
                }
            } else if (zombie.getOwner() == connection) {
                awaitingSnapshot.remove(id);
                updates.sendQueue.add(zombie);
                recordMovement(zombie);
                if (updates.sendQueue.size() == NetworkZombieSimulator.MAX_ZOMBIES_PER_UPDATE) {
                    transport.send(PacketType.ZombieSimulationUnreliable, updates::write);
                }
            }
        }
        if (!updates.sendQueue.isEmpty()) {
            transport.send(PacketType.ZombieSimulationUnreliable, updates::write);
        }
        if (!missing.isEmpty()) {
            transport.send(PacketType.ZombieRequest, writer -> {
                writer.putShort(missing.size());
                for (short id : missing) {
                    writer.putShort(id);
                }
            });
        }
    }

    private void recordMovement(IsoZombie zombie) {
        short id = zombie.onlineId;
        var position = new Position(zombie.getX(), zombie.getY());
        var first = firstPositions.putIfAbsent(id, position);
        if (first == null) {
            LoginSession.event("ZOMBIE_SIMULATED", Short.toString(id), Float.toString(position.x()), Float.toString(position.y()));
        } else if (Math.hypot(position.x() - first.x(), position.y() - first.y()) >= 0.15 && reportedMovement.add(id)) {
            LoginSession.event("ZOMBIE_MOVED", Short.toString(id), Float.toString(position.x()), Float.toString(position.y()));
        }
    }

    void receive(PacketType type, ByteBufferReader payload) throws IOException {
        switch (type) {
            case ZombieList -> receiveAuthority(payload);
            case NetTimedAction, GeneralAction, ZombieSynchronizationReliable, ZombieSynchronizationUnreliable, ZombieControl,
                 ZombieDeleteOnClient, ZombieDeath, ZombieHitPlayer, PlayerUpdateReliable, PlayerUpdateUnreliable,
                 PlayerTimeout, IsoRegionServerPacket -> receiveNative(type, payload);
            case ConnectedPlayer -> {
                if (payload.bb.getShort(payload.position()) >= 0) {
                    receiveNative(type, payload);
                }
            }
            case PlayerDamage -> {
                if (payload.bb.getShort(payload.position()) == player.actor().getOnlineID()) {
                    new PlayerDamagePacket().parse(payload, connection);
                    LoginSession.event("PLAYER_DAMAGE", Float.toString(player.actor().getBodyDamage().getHealth()));
                }
            }
            case PlayerDeath -> {
                var packet = new LocalDeath();
                packet.parse(payload, connection);
                if (packet.isFor(player.actor())) {
                    dead = true;
                    packet.processClient(connection);
                    LoginSession.event("PLAYER_DIED", Short.toString(player.actor().getOnlineID()));
                }
            }
            default -> { }
        }
    }

    private void receiveNative(PacketType type, ByteBufferReader payload) throws IOException {
        try {
            type.onClientPacket(payload);
        } catch (Exception error) {
            throw new IOException("Native client could not process " + type, error);
        }
    }

    private void receiveAuthority(ByteBufferReader payload) throws IOException {
        var duplicate = new ByteBufferReader(payload.bb.duplicate());
        int count = duplicate.getShort();
        if (count < 0 || count * Short.BYTES != duplicate.remaining()) {
            throw new IOException("Invalid zombie authorization list");
        }
        Set<Short> next = new TreeSet<>();
        for (int i = 0; i < count; i++) {
            short id = duplicate.getShort();
            if (id < 0 || !next.add(id)) {
                throw new IOException("Invalid zombie ID in authorization list");
            }
        }
        new ZombieListPacket().parse(payload, connection);
        simulator.unknownZombies.clear();
        authorized.stream().filter(id -> !next.contains(id))
                .forEach(id -> LoginSession.event("ZOMBIE_RELEASED", id.toString()));
        next.stream().filter(id -> !authorized.contains(id))
                .forEach(id -> LoginSession.event("ZOMBIE_ASSIGNED", id.toString()));
        authorized.clear();
        authorized.addAll(next);
        firstPositions.keySet().retainAll(next);
        reportedMovement.retainAll(next);
        awaitingSnapshot.keySet().retainAll(next);
    }

    boolean dead() { return dead; }

    @Override public void close() {
        try {
            for (var zombie : List.copyOf(player.actor().getCell().getZombieList())) {
                simulator.becomeRemote(zombie);
                VirtualZombieManager.instance.removeZombieFromWorld(zombie);
            }
        } finally {
            authorized.forEach(id -> LoginSession.event("ZOMBIE_DROPPED", id.toString()));
            LoginSession.event("ZOMBIE_CLEANUP", Integer.toString(authorized.size()));
            authorized.clear();
            companionGrants.clear();
            updates.sendQueue.clear();
            simulator.reset();
            GameClient.IDToZombieMap.clear();
            GameClient.IDToPlayerMap.clear();
            GameClient.connection = null;
            VehicleManager.instance = null;
            IsoCamera.clearCameraCharacter();
            if (regionsStarted) {
                IsoRegions.reset();
            }
            if (pathfinderStarted) {
                PathfindNative.instance.stop();
            }
            if (polygonalMapStarted) {
                PolygonalMap2.instance.stop();
            }
        }
    }

    private record Position(float x, float y) { }

    private static final class LocalDeath extends DeadPlayerPacket {
        boolean isFor(IsoPlayer player) { return getCharacter() == player; }
    }
}

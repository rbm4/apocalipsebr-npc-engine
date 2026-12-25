package cloud.apocalipse.pz.npc.world;

import cloud.apocalipse.pz.npc.session.LoginSession;
import cloud.apocalipse.pz.companion.Wire;
import cloud.apocalipse.pz.npc.transport.RakNetTransport;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashSet;
import java.util.IdentityHashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.zip.DataFormatException;
import java.util.zip.Inflater;
import zombie.PersistentOutfits;
import zombie.core.network.ByteBufferReader;
import zombie.entity.GameEntityManager;
import zombie.iso.IsoCell;
import zombie.iso.IsoChunk;
import zombie.iso.IsoChunkMap;
import zombie.iso.IsoObject;
import zombie.iso.IsoWorld;
import zombie.iso.WorldReuserThread;
import zombie.iso.SpriteDetails.IsoFlagType;
import zombie.iso.objects.IsoDoor;
import zombie.network.PacketTypes.PacketType;
import zombie.network.packets.NotRequiredInZipPacket.Result;

/** Owns one bounded window of native chunks for the primary character. */
public final class WorldStream implements AutoCloseable {
    private static final int WIDTH = 8;
    private static final int MAX_EXPANDED = 8 * 1024 * 1024;
    private static final int MAX_IN_FLIGHT = 24;
    private static final int MAX_OBJECT_PAYLOAD = 64 * 1024;

    private final IsoCell cell;
    private final IsoChunkMap map;
    private Position center;
    private final boolean fullWindow;
    private final int slot;
    private final List<WorldStream> views;
    private final Set<IsoChunk> published;
    private final Map<Position, Transfer> window = new LinkedHashMap<>();
    private final List<Deferred> deferred = new ArrayList<>();
    private final Map<IsoDoor, DoorUpdate> doorUpdates = new IdentityHashMap<>();
    private long doorRevision;
    private int nextId;
    private boolean ready;

    public WorldStream(int tileX, int tileY, boolean fullWindow) throws IOException {
        this(tileX, tileY, fullWindow, 0, null);
    }

    public WorldStream(int tileX, int tileY, boolean fullWindow, int slot, WorldStream primary) throws IOException {
        this.fullWindow = fullWindow;
        this.slot = slot;
        views = primary == null ? new ArrayList<>() : primary.views;
        published = primary == null ? Collections.newSetFromMap(new IdentityHashMap<>()) : primary.published;
        center = Position.atTile(tileX, tileY);
        int radius = fullWindow ? IsoChunkMap.chunkGridWidth / 2 : 1;
        if (center.x() < Short.MIN_VALUE + radius || center.x() > Short.MAX_VALUE - radius
                || center.y() < Short.MIN_VALUE + radius || center.y() > Short.MAX_VALUE - radius) {
            throw new IOException("Character position is outside the chunk-state protocol range");
        }
        cell = primary == null ? WorldBootstrap.initialize(center.x(), center.y()) : primary.cell;
        if (fullWindow && primary == null) {
            PersistentOutfits.instance.init();
            GameEntityManager.Init(IsoWorld.getWorldVersion());
        }
        map = cell.getChunkMap(slot);
        map.worldX = center.x();
        map.worldY = center.y();
        map.ignore = false;
        if (slot != 0) {
            map.SwapChunkBuffers();
            zombie.characters.IsoPlayer.numPlayers = Math.max(zombie.characters.IsoPlayer.numPlayers, slot + 1);
        }
        views.add(this);
        window.put(center, new Transfer(center));
        for (int dy = -radius; dy <= radius; dy++) {
            for (int dx = -radius; dx <= radius; dx++) {
                var position = new Position(center.x() + dx, center.y() + dy);
                window.putIfAbsent(position, new Transfer(position));
            }
        }
    }

    public boolean ready() { return ready; }

    public IsoCell cell() { return cell; }

    public List<IsoChunk> loadedChunks() {
        return window.values().stream().map(transfer -> transfer.chunk).filter(java.util.Objects::nonNull).toList();
    }

    public void recenterCompanion(Wire.ChunkPosition next) throws IOException {
        for (var iterator = window.values().iterator(); iterator.hasNext();) {
            var transfer = iterator.next();
            var position = transfer.position;
            if (next.contains(new Wire.ChunkPosition(position.x(), position.y()))) continue;
            if (transfer.chunk != null) {
                unload(transfer.chunk);
                LoginSession.event("CHUNK_UNLOADED", position.x() + " " + position.y());
            }
            iterator.remove();
        }

        center = new Position(next.x(), next.y());
        map.worldX = next.x();
        map.worldY = next.y();
        // Reset the native map's cached tile bounds without starting vanilla chunk generation.
        map.SwapChunkBuffers();
        for (var transfer : window.values()) {
            if (transfer.chunk != null && !map.setChunkDirect(transfer.chunk, false)) {
                throw new IOException("Native cell could not retain chunk " + transfer.position);
            }
        }
        doorUpdates.clear();
        for (int y = next.y() - Wire.WORLD_RADIUS; y <= next.y() + Wire.WORLD_RADIUS; y++) {
            for (int x = next.x() - Wire.WORLD_RADIUS; x <= next.x() + Wire.WORLD_RADIUS; x++) {
                window.computeIfAbsent(new Position(x, y), Transfer::new);
            }
        }
    }

    public void reloadCenter() throws IOException {
        doorUpdates.clear();
        unload(window.get(center).chunk);
        if (cell.getChunk(center.x(), center.y()) != null) {
            throw new IOException("Native cell retained the unloaded center chunk");
        }
        window.put(center, new Transfer(center));
        ready = false;
        LoginSession.event("CHUNK_UNLOADED", center.x() + " " + center.y());
    }

    public void tick(RakNetTransport transport) throws IOException {
        long now = System.nanoTime();
        long slots = MAX_IN_FLIGHT - window.values().stream().filter(transfer -> transfer.wire.id() != 0).count();
        var requests = new ArrayList<Transfer>();
        for (var transfer : window.values()) {
            if (transfer.chunk != null || transfer.missing || !transfer.wire.due(now)) {
                continue;
            }
            if (transfer.wire.id() != 0) {
                transport.send(PacketType.NotRequiredInZip, packet -> {
                    packet.putInt(1);
                    packet.putInt(transfer.wire.id());
                });
                retry(transfer, "timeout");
                slots++;
            } else if (slots > 0) {
                transfer.wire.start(++nextId, now);
                requests.add(transfer);
                slots--;
            }
        }
        if (!requests.isEmpty()) {
            transport.send(PacketType.RequestZipList, packet -> {
                packet.putInt(requests.size());
                for (var request : requests) {
                    packet.putInt(request.wire.id());
                    packet.putInt(request.position.x());
                    packet.putInt(request.position.y());
                    packet.putLong(0); // The bot has no cached chunk to compare with the server.
                }
            });
            LoginSession.event("CHUNKS_REQUESTED", Integer.toString(requests.size()));
        }
    }

    public void receive(RakNetTransport transport, PacketType type, ByteBufferReader packet) throws IOException {
        if (type == PacketType.SentChunk) {
            var transfer = find(packet.getInt());
            if (transfer != null) {
                receivePart(transport, packet, transfer);
            }
        } else if (type == PacketType.ChunkNotReady) {
            var transfer = find(packet.getInt());
            if (transfer != null) {
                retry(transfer, "server-not-ready");
            }
        } else if (type == PacketType.NotRequiredInZip) {
            int count = packet.getInt();
            if (count < 0 || count > packet.remaining() / 5) {
                throw new IOException("Invalid count in chunk status response");
            }
            for (int i = 0; i < count; i++) {
                var transfer = find(packet.getInt());
                var result = packet.getEnum(Result.class);
                if (transfer != null) {
                    if (result == Result.None && !center.equals(transfer.position)) {
                        transfer.missing = true;
                        transfer.wire.clear();
                    } else {
                        retry(transfer, result.name());
                    }
                }
            }
        } else if (type == PacketType.ChunkObjectStateResponse) {
            objectState(packet);
        } else if (type == PacketType.SyncIsoObject) {
            objectDelta(packet);
        }
        if (!ready && window.values().stream().allMatch(transfer -> transfer.chunk != null || transfer.missing)) {
            publishReady();
        }
    }

    private Transfer find(int id) {
        if (id != 0) {
            for (var transfer : window.values()) {
                if (transfer.wire.matches(id)) {
                    return transfer;
                }
            }
        }
        return null;
    }

    private static void retry(Transfer transfer, String cause) throws IOException {
        if (!transfer.wire.retry(System.nanoTime())) {
            throw new IOException("Could not load server chunk " + transfer.position + " after "
                    + ChunkTransfer.MAX_ATTEMPTS + " attempts (" + cause + ")");
        }
        LoginSession.event("CHUNK_RETRY", transfer.position.x() + " " + transfer.position.y() + " " + cause);
    }

    private void receivePart(RakNetTransport transport, ByteBufferReader packet, Transfer transfer) throws IOException {
        byte[] compressed = transfer.wire.receivePart(packet, System.nanoTime());
        if (compressed != null) {
            byte[] data;
            try {
                data = inflate(compressed);
            } catch (DataFormatException error) {
                retry(transfer, "invalid-compression");
                return;
            }
            var position = transfer.position;
            var buffer = ByteBuffer.wrap(data);
            if (!IsoChunk.validateByteBufferHeader(buffer)) {
                retry(transfer, "invalid-chunk-header");
                return;
            }
            var chunk = decode(position, buffer);
            if (chunk == null) {
                if (Math.abs(position.x() - center.x()) <= 1 && Math.abs(position.y() - center.y()) <= 1) {
                    retry(transfer, "native-decode");
                } else if (!transfer.wire.retry(System.nanoTime())) {
                    transfer.missing = true;
                    LoginSession.event("CHUNK_UNAVAILABLE", position.x() + " " + position.y() + " native-decode");
                }
                return;
            }
            install(transfer, chunk);
            transfer.wire.clear();
            requestObjectState(transport, position);
            LoginSession.event("CHUNK_LOADED", position.x() + " " + position.y() + " " + data.length);
        }
    }

    private IsoChunk decode(Position position, ByteBuffer buffer) {
        var chunk = new IsoChunk(cell);
        chunk.assignLoadID();
        if (!chunk.LoadFromBuffer(position.x(), position.y(), buffer)) {
            chunk.resetForStore();
            return null;
        }
        chunk.loadInWorldStreamerThread();
        return chunk;
    }

    private void install(Transfer transfer, IsoChunk chunk) throws IOException {
        chunk.refs.add(map);
        if (!map.setChunkDirect(chunk, false)) throw new IOException("Native cell could not integrate chunk " + transfer.position);
        transfer.chunk = chunk;
    }

    /** Apply a companion snapshot containing the same native chunk and object-state bodies as RakNet. */
    public void applyCompanionSnapshot(int x, int y, String digest, byte[] compressed, byte[] objects) throws IOException {
        var transfer = window.get(new Position(x, y));
        if (transfer == null) throw new IOException("Snapshot outside local view");
        for (var view : views) {
            var shared = view.window.get(transfer.position);
            if (shared != null && shared.chunk != null && digest.equals(shared.digest)) {
                if (transfer.chunk != shared.chunk) {
                    if (transfer.chunk != null) unload(transfer.chunk);
                    install(transfer, shared.chunk);
                }
                transfer.digest = digest;
                transfer.companionObjects = shared.companionObjects;
                transfer.objectBaseline = shared.objectBaseline;
                transfer.missing = false;
                completeCompanionWindow();
                return;
            }
        }
        byte[] data;
        try {
            data = inflate(compressed);
        } catch (DataFormatException failure) {
            throw new IOException("Invalid companion chunk compression", failure);
        }
        if (!Wire.chunkDigest(data, objects).equals(digest)) throw new IOException("Companion chunk digest mismatch");
        var buffer = ByteBuffer.wrap(data);
        if (!IsoChunk.validateByteBufferHeader(buffer)) throw new IOException("Invalid native chunk header");
        var chunk = decode(transfer.position, buffer);
        if (chunk == null) throw new IOException("Native chunk decode failed at " + transfer.position);
        boolean replacing = transfer.chunk != null;
        var oldDoors = ready && replacing ? doors(transfer.chunk) : Map.<DoorKey, Boolean>of();
        for (var view : views) {
            var shared = view.window.get(transfer.position);
            if (shared == null || (shared != transfer && shared.chunk == null)) continue;
            view.doorUpdates.clear();
            if (shared.chunk != null) view.unload(shared.chunk);
            view.install(shared, chunk);
            shared.digest = digest;
            shared.missing = false;
            shared.companionObjects = objects;
            shared.objectBaseline = false;
        }
        if (views.stream().anyMatch(view -> view.ready)) {
            publishChunk(transfer);
            for (var door : doors(chunk).entrySet()) {
                Boolean before = oldDoors.get(door.getKey());
                if (before != null && !before.equals(door.getValue())) {
                    var key = door.getKey();
                    LoginSession.event("DOOR_SYNCED", key.x() + " " + key.y() + " " + key.z() + " " + key.index() + " " + door.getValue());
                }
            }
            if (replacing) LoginSession.event("CHUNK_REFRESHED", x + " " + y);
            else LoginSession.event("CHUNK_LOADED", x + " " + y + " " + data.length);
        } else {
            LoginSession.event("CHUNK_LOADED", x + " " + y + " " + data.length);
        }
        completeCompanionWindow();
    }

    public void applyCompanionMissing(int x, int y) throws IOException {
        var position = new Position(x, y);
        var transfer = window.get(position);
        if (transfer == null || position.equals(center)) throw new IOException("Missing required companion chunk " + position);
        if (transfer.chunk != null) {
            unload(transfer.chunk);
            transfer.chunk = null;
            doorUpdates.clear();
        }
        if (!transfer.missing) LoginSession.event("CHUNK_UNAVAILABLE", x + " " + y);
        transfer.missing = true;
        transfer.objectBaseline = false;
        transfer.companionObjects = null;
        completeCompanionWindow();
    }

    private void completeCompanionWindow() throws IOException {
        if (!ready && window.values().stream().allMatch(t -> t.chunk != null || t.missing)) publishReady();
    }

    private void applyCompanionObjects(Transfer transfer) throws IOException {
        if (transfer.companionObjects == null) return;
        transfer.chunk.loadObjectState(ChunkObjectBaseline.readMatched(ByteBuffer.wrap(transfer.companionObjects), transfer.chunk));
        transfer.companionObjects = null;
        transfer.objectBaseline = true;
    }

    private static Map<DoorKey, Boolean> doors(IsoChunk chunk) {
        var result = new LinkedHashMap<DoorKey, Boolean>();
        for (int z = chunk.getMinLevel(); z <= chunk.getMaxLevel(); z++) {
            for (int y = 0; y < WIDTH; y++) {
                for (int x = 0; x < WIDTH; x++) {
                    var square = chunk.getGridSquare(x, y, z);
                    if (square == null) continue;
                    for (int i = 0; i < square.getObjects().size(); i++) {
                        if (square.getObjects().get(i) instanceof IsoDoor door) {
                            result.put(new DoorKey(square.x, square.y, z, i), door.isOpen());
                        }
                    }
                }
            }
        }
        return result;
    }

    private record DoorKey(int x, int y, int z, int index) { }

    private static byte[] inflate(byte[] compressed) throws DataFormatException, IOException {
        var inflater = new Inflater();
        try {
            inflater.setInput(compressed);
            var out = new ByteArrayOutputStream();
            byte[] scratch = new byte[8192];
            while (!inflater.finished()) {
                int length = inflater.inflate(scratch);
                if (length == 0 && !inflater.finished() || out.size() + length > MAX_EXPANDED) {
                    throw new DataFormatException("Incomplete or oversized native chunk");
                }
                out.write(scratch, 0, length);
            }
            if (inflater.getRemaining() != 0 || out.size() < 17) {
                throw new IOException("Unexpected native chunk envelope");
            }
            return out.toByteArray();
        } finally {
            inflater.end();
        }
    }

    private static void requestObjectState(RakNetTransport transport, Position position) throws IOException {
        transport.send(PacketType.ChunkObjectStateRequest, packet -> {
            packet.putInt(2);
            packet.putShort((short) position.x());
            packet.putShort((short) position.y());
        });
    }

    private void publishChunk(Transfer transfer) throws IOException {
        if (published.add(transfer.chunk)) transfer.chunk.loadInMainThread();
        applyCompanionObjects(transfer);
        for (var view : views) {
            var shared = view.window.get(transfer.position);
            if (shared != null && shared.chunk == transfer.chunk) {
                shared.objectBaseline = transfer.objectBaseline;
                shared.companionObjects = null;
            }
        }
    }

    private void publishReady() throws IOException {
        for (var transfer : window.values()) {
            if (transfer.chunk != null) publishChunk(transfer);
        }
        ready = true;
        for (var update : deferred) {
            var payload = new ByteBufferReader(ByteBuffer.wrap(update.payload()));
            if (update.type() == PacketType.ChunkObjectStateResponse) {
                objectState(payload);
            } else {
                objectDelta(payload);
            }
        }
        deferred.clear();
        int chunks = 0;
        int floors = 0;
        int walls = 0;
        int doors = 0;
        DoorLocation sample = null;
        for (var transfer : window.values()) {
            var chunk = transfer.chunk;
            if (chunk == null) {
                continue;
            }
            chunks++;
            for (int z = chunk.getMinLevel(); z <= chunk.getMaxLevel(); z++) {
                for (int y = 0; y < WIDTH; y++) {
                    for (int x = 0; x < WIDTH; x++) {
                        var square = cell.getGridSquare(chunk.wx * WIDTH + x, chunk.wy * WIDTH + y, z);
                        if (square == null) {
                            continue;
                        }
                        if (square.getFloor() != null) {
                            floors++;
                        }
                        if (square.getProperties().has(IsoFlagType.cutN) || square.getProperties().has(IsoFlagType.cutW)) {
                            walls++;
                        }
                        for (int index = 0; index < square.getObjects().size(); index++) {
                            if (square.getObjects().get(index) instanceof IsoDoor door) {
                                doors++;
                                if (sample == null && z == 0) {
                                    sample = new DoorLocation(square.x, square.y, z, index, door.isOpen());
                                }
                            }
                        }
                    }
                }
            }
        }
        if (cell.getChunk(center.x(), center.y()) != window.get(center).chunk || floors == 0) {
            throw new IOException("Native world lookup could not resolve the downloaded spawn area");
        }
        LoginSession.event("WORLD_READY", "chunks=" + chunks + " floors=" + floors + " walls=" + walls + " doors=" + doors);
        if (sample != null) {
            LoginSession.event("WORLD_DOOR", sample.x() + " " + sample.y() + " " + sample.z() + " " + sample.index() + " " + sample.open());
        }
    }

    private void objectState(ByteBufferReader packet) throws IOException {
        int start = packet.position();
        int x = packet.getShort();
        int y = packet.getShort();
        var transfer = window.get(new Position(x, y));
        if (transfer == null) {
            return;
        }
        if (!ready) {
            defer(PacketType.ChunkObjectStateResponse, packet, start);
        } else if (transfer.chunk != null) {
            transfer.chunk.loadObjectState(ChunkObjectBaseline.read(packet.bb, transfer.liveDoors));
            transfer.objectBaseline = true;
            LoginSession.event("CHUNK_OBJECT_STATE", x + " " + y);
        }
    }

    public record DoorUpdate(long revision, boolean open, short actorId) { }
    public DoorUpdate doorUpdate(IsoDoor door) { return doorUpdates.get(door); }

    public void applyCompanionDoor(Wire.DoorRequest request, byte[] bytes) throws IOException {
        if (bytes.length != Wire.DOOR_STATE_BYTES) throw new IOException("Invalid companion door state size");
        var buffer = ByteBuffer.wrap(bytes);
        if (buffer.getInt(0) != request.x() || buffer.getInt(4) != request.y() || buffer.getInt(8) != request.z()
                || Byte.toUnsignedInt(buffer.get(12)) != request.index() || buffer.get(13) != 1
                || buffer.get(16) != (request.open() ? 1 : 0) || buffer.getShort(25) != request.actorId()
                || buffer.get(27) != 0) {
            throw new IOException("Companion door state did not match the request");
        }
        var packet = new ByteBufferReader(buffer);
        objectDelta(packet);
        if (packet.remaining() != 0) throw new IOException("Could not apply companion door state");
    }
    public boolean hasObjectBaseline(IsoDoor door) {
        var transfer = window.get(Position.atTile((int)door.getX(), (int)door.getY()));
        return transfer != null && transfer.objectBaseline;
    }

    private void objectDelta(ByteBufferReader packet) throws IOException {
        int start = packet.position();
        int x = packet.getInt();
        int y = packet.getInt();
        int z = packet.getInt();
        int index = packet.getByte() & 255;
        int exists = packet.getByte();
        byte state = packet.getByte();
        byte classId = packet.getByte();
        var transfer = window.get(Position.atTile(x, y));
        if (exists != 1 || transfer == null) {
            return;
        }
        if (!ready) {
            defer(PacketType.SyncIsoObject, packet, start);
            return;
        }
        var square = cell.getGridSquare(x, y, z);
        if (square == null || index >= square.getObjects().size()) {
            return;
        }
        if (square.getObjects().get(index) instanceof IsoDoor door && IsoObject.factoryGetClassID(door.getObjectName()) == classId) {
            boolean before = door.isOpen();
            short actorId = packet.bb.getShort(packet.position() + 9);
            door.syncIsoObject(true, state, null, packet);
            short localSquare = (short) (Math.floorMod(x, WIDTH) + Math.floorMod(y, WIDTH) * WIDTH + z * WIDTH * WIDTH);
            transfer.liveDoors.add(ChunkObjectBaseline.slot(localSquare, index));
            doorUpdates.put(door, new DoorUpdate(++doorRevision, door.isOpen(), actorId));
            if (before != door.isOpen()) {
                LoginSession.event("DOOR_SYNCED", x + " " + y + " " + z + " " + index + " " + door.isOpen());
            }
        }
    }

    private void defer(PacketType type, ByteBufferReader packet, int start) throws IOException {
        if (deferred.size() >= 32 + 2 * window.size() || packet.limit() - start > MAX_OBJECT_PAYLOAD) {
            throw new IOException("Too much object state arrived before its chunks were integrated");
        }
        byte[] data = new byte[packet.limit() - start];
        packet.bb.get(start, data);
        deferred.add(new Deferred(type, data));
    }

    @Override public void close() {
        try {
            for (var transfer : window.values()) {
                var chunk = transfer.chunk;
                if (chunk != null) {
                    unload(chunk);
                }
            }
            deferred.clear();
            doorUpdates.clear();
            window.clear();
        } finally {
            views.remove(this);
            if (slot == 0) {
                WorldReuserThread.instance.stop();
                if (fullWindow) GameEntityManager.Reset();
                IsoWorld.instance.currentCell = null;
                zombie.characters.IsoPlayer.numPlayers = 1;
            }
        }
    }

    private void unload(IsoChunk chunk) {
        var chunks = map.getChunks();
        int index = (chunk.wy - map.getWorldYMin()) * IsoChunkMap.chunkGridWidth + chunk.wx - map.getWorldXMin();
        chunks[index] = null;
        chunk.refs.remove(map);
        if (chunk.refs.isEmpty()) {
            published.remove(chunk);
            chunk.resetForStore();
        }
    }

    private record Position(int x, int y) {
        static Position atTile(int x, int y) {
            return new Position(Math.floorDiv(x, WIDTH), Math.floorDiv(y, WIDTH));
        }
    }

    private record DoorLocation(int x, int y, int z, int index, boolean open) { }
    private record Deferred(PacketType type, byte[] payload) { }

    private static final class Transfer {
        private final Position position;
        private final ChunkTransfer wire = new ChunkTransfer();
        private final Set<Integer> liveDoors = new HashSet<>();
        private boolean missing;
        private boolean objectBaseline;
        private byte[] companionObjects;
        private String digest;
        private IsoChunk chunk;

        private Transfer(Position position) { this.position = position; }
    }
}

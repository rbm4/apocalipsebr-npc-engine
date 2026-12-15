package cloud.apocalipse.pz.npc.world;

import java.io.IOException;
import java.time.Duration;
import java.util.BitSet;
import zombie.core.network.ByteBufferReader;

/** A bounded transfer for one chunk, keyed by the active vanilla request number. */
final class ChunkTransfer {
    static final int MAX_ATTEMPTS = 3;
    private static final int PART_SIZE = 1000;
    private static final int MAX_COMPRESSED = 2 * 1024 * 1024;
    private static final long RETRY_DELAY = Duration.ofMillis(350).toNanos();
    private static final long ATTEMPT_TIMEOUT = Duration.ofSeconds(5).toNanos();
    private final BitSet parts = new BitSet();
    private int id;
    private int attempts;
    private long deadline;
    private byte[] compressed;

    int id() { return id; }
    boolean due(long now) { return now >= deadline; }
    boolean matches(int requestId) { return requestId != 0 && id == requestId; }

    void start(int requestId, long now) {
        id = requestId;
        attempts++;
        deadline = now + ATTEMPT_TIMEOUT;
    }

    boolean retry(long now) {
        clear();
        deadline = now + RETRY_DELAY;
        return attempts < MAX_ATTEMPTS;
    }

    byte[] receivePart(ByteBufferReader packet, long now) throws IOException {
        int totalParts = packet.getInt();
        int index = packet.getInt();
        int size = packet.getInt();
        int offset = packet.getInt();
        int length = packet.getInt();
        if (size <= 0 || size > MAX_COMPRESSED || totalParts != (size + PART_SIZE - 1) / PART_SIZE
                || index < 0 || index >= totalParts || offset != index * PART_SIZE
                || length != Math.min(PART_SIZE, size - offset) || length > packet.remaining()
                || (compressed != null && size != compressed.length)) {
            throw new IOException("Invalid bounds in chunk fragment for request " + id);
        }
        if (compressed == null) {
            compressed = new byte[size];
        }
        if (!parts.get(index)) {
            packet.bb.get(compressed, offset, length);
            parts.set(index);
            deadline = now + ATTEMPT_TIMEOUT;
        }
        return parts.cardinality() == totalParts ? compressed : null;
    }

    void clear() {
        id = 0;
        parts.clear();
        compressed = null;
    }
}

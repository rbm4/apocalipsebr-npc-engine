package cloud.apocalipse.pz.npc.world;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.util.Set;

/** Preserves live door updates when the requested object snapshot arrives later. */
final class ChunkObjectBaseline {
    private static final int MAX_BYTES = 64 * 1024;

    private ChunkObjectBaseline() { }

    static int slot(short square, int index) {
        return (square & 0xffff) << 16 | index & 0xffff;
    }

    /** A companion snapshot and its native object state were captured on the same server tick. */
    static ByteBuffer readMatched(ByteBuffer input, zombie.iso.IsoChunk chunk) throws IOException {
        var baseline = read(input, Set.of());
        if (baseline.remaining() != input.remaining()) throw new IOException("Trailing companion object-state bytes");
        var check = baseline.duplicate();
        for (short slot = check.getShort(); slot != -1; slot = check.getShort()) {
            int index = check.getShort();
            int hash = check.getInt();
            int length = check.getShort();
            if (slot < 0 || index < 0) throw new IOException("Invalid companion object-state slot");
            int z = slot / 64;
            var square = chunk.getGridSquare(slot % 8, (slot % 64) / 8, z);
            if (square == null || index >= square.getObjects().size()
                    || square.getObjects().get(index).getObjectName().hashCode() != hash) {
                throw new IOException("Companion object-state baseline does not match reconstructed chunk " + chunk.wx + " " + chunk.wy);
            }
            check.position(check.position() + length);
        }
        return baseline;
    }

    static ByteBuffer read(ByteBuffer input, Set<Integer> liveDoors) throws IOException {
        var source = input.slice();
        source.limit(Math.min(source.remaining(), MAX_BYTES));
        var filtered = liveDoors.isEmpty() ? null : ByteBuffer.allocate(source.remaining());
        while (source.remaining() >= Short.BYTES) {
            int start = source.position();
            short square = source.getShort();
            if (square == -1) {
                return filtered == null ? input.slice().limit(source.position()) : filtered.putShort((short) -1).flip();
            }
            if (source.remaining() < Short.BYTES + Integer.BYTES + Short.BYTES) {
                break;
            }
            int index = source.getShort();
            source.getInt(); // Object class hash.
            int length = source.getShort();
            if (length < 0 || length > source.remaining()) {
                break;
            }
            source.position(source.position() + length);
            if (filtered != null && !liveDoors.contains(slot(square, index))) {
                filtered.put(source.duplicate().limit(source.position()).position(start));
            }
        }
        throw new IOException("Invalid chunk object snapshot bounds");
    }
}

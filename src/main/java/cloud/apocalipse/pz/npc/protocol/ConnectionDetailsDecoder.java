package cloud.apocalipse.pz.npc.protocol;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.util.ArrayList;
import java.util.BitSet;
import java.util.List;
import zombie.characters.Role;
import zombie.core.network.ByteBufferReader;
import zombie.core.network.ByteBufferWriter;
import zombie.network.RequestDataManager;
import zombie.network.packets.RequestDataPacket.RequestID;

/** Reassembles RequestData/ConnectionDetails and transfers ownership of its world payload. */
public final class ConnectionDetailsDecoder {
    private static final int FULL = 2;
    private static final int PART = 3;
    private static final int ACK = 4;
    private static final int MAX_MODS = 4096;
    private byte[] data;
    private final BitSet pieces = new BitSet();
    private int received;
    private int sinceAck;

    public Update receive(ByteBufferReader packet) throws IOException {
        int type = packet.getByte() & 255;
        int request = packet.getByte() & 255;
        if (request != RequestID.ConnectionDetails.ordinal()) {
            return new Update(null, false);
        }
        if (type == FULL && data == null) {
            var buffer = ByteBuffer.allocate(packet.remaining());
            buffer.put(packet.bb).flip();
            return new Update(readDetails(new ByteBufferReader(buffer)), false);
        }
        if (type != PART) {
            throw new IOException("Unexpected connecting-details request type " + type);
        }
        int total = packet.getInt();
        int offset = packet.getInt();
        int length = packet.getInt();
        int partSize = RequestDataManager.smallFileSize;
        if (total <= 0 || total > RequestDataManager.maxLargeFileSize || offset < 0 || offset >= total
                || offset % partSize != 0 || length != Math.min(partSize, total - offset)
                || length > packet.bb.remaining() || (data != null && total != data.length)) {
            throw new IOException("Invalid connecting-details transfer bounds");
        }
        if (data == null) {
            data = new byte[total];
        }
        if (!pieces.get(offset / partSize)) {
            packet.bb.get(data, offset, length);
            pieces.set(offset / partSize);
            received += length;
            sinceAck += length;
        }
        if (received == total) {
            var details = readDetails(new ByteBufferReader(ByteBuffer.wrap(data)));
            data = null;
            return new Update(details, false);
        }
        boolean ack = sinceAck >= RequestDataManager.packSize;
        if (ack) {
            sinceAck = 0;
        }
        return new Update(null, ack);
    }

    public static void writeAcknowledgement(ByteBufferWriter packet) {
        packet.putByte(ACK);
        packet.putEnum(RequestID.ConnectionDetails);
    }

    private static Details readDetails(ByteBufferReader packet) throws IOException {
        packet.getBoolean(); // Coop host flag
        packet.getInt(); // Server player limit
        if (packet.getBoolean()) {
            throw new IOException("Steam co-op details are unsupported in non-Steam mode");
        }
        packet.getByte(); // Reserved connection slot
        new Role("").parse(packet);
        String map = packet.getUTF();
        int count = packet.getInt();
        if (count < 0 || count > MAX_MODS) {
            throw new IOException("Invalid connecting-details mod count " + count);
        }
        var required = new ArrayList<RequiredMod>(count);
        for (int i = 0; i < count; i++) {
            required.add(new RequiredMod(packet.getUTF(), packet.getUTF(), packet.getUTF()));
        }
        return new Details(map, List.copyOf(required), packet);
    }

    public record RequiredMod(String id, String workshopId, String name) { }
    public record Details(String map, List<RequiredMod> requirements, ByteBufferReader worldData) { }
    public record Update(Details details, boolean acknowledge) { }
}

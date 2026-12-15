package cloud.apocalipse.pz.npc.world;

import static org.junit.jupiter.api.Assertions.*;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.util.Set;
import org.junit.jupiter.api.Test;

class ChunkObjectBaselineTest {
    @Test
    void lateSnapshotRetainsOtherObjectsAndSkipsTheUpdatedDoor() throws IOException {
        var packet = ByteBuffer.allocate(32);
        writeRecord(packet, (short) 3, (short) 1, (byte) 0);
        writeRecord(packet, (short) 3, (short) 2, (byte) 7);
        packet.putShort((short) -1).flip();

        var state = ChunkObjectBaseline.read(packet, Set.of(ChunkObjectBaseline.slot((short) 3, 1)));
        assertEquals(3, state.getShort());
        assertEquals(2, state.getShort());
        assertEquals(42, state.getInt());
        assertEquals(1, state.getShort());
        assertEquals(7, state.get());
        assertEquals(-1, state.getShort());
        assertFalse(state.hasRemaining());
    }

    private static void writeRecord(ByteBuffer out, short square, short index, byte value) {
        out.putShort(square).putShort(index).putInt(42).putShort((short) 1).put(value);
    }
}

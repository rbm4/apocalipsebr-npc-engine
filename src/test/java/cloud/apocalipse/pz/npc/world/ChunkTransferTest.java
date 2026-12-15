package cloud.apocalipse.pz.npc.world;

import static org.junit.jupiter.api.Assertions.*;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.time.Duration;
import java.util.Arrays;
import org.junit.jupiter.api.Test;
import zombie.core.network.ByteBufferReader;

class ChunkTransferTest {
    @Test
    void retriesAnIncompleteTransferWithAFreshRequestNumber() throws IOException {
        var transfer = new ChunkTransfer();
        transfer.start(21, 0);
        assertNull(transfer.receivePart(fragment(0, (byte) 7), 0));
        long expired = Duration.ofSeconds(5).toNanos();
        assertFalse(transfer.due(expired - 1));
        assertTrue(transfer.due(expired));
        assertTrue(transfer.retry(expired));
        assertFalse(transfer.matches(21));
        assertFalse(transfer.due(expired));

        long retryAt = expired + Duration.ofSeconds(1).toNanos();
        assertTrue(transfer.due(retryAt));
        transfer.start(22, retryAt);
        assertTrue(transfer.matches(22));
        assertFalse(transfer.matches(21));
        assertNull(transfer.receivePart(fragment(1, (byte) 2), retryAt));
        assertNull(transfer.receivePart(fragment(1, (byte) 9), retryAt));
        byte[] expected = new byte[1010];
        Arrays.fill(expected, 0, 1000, (byte) 1);
        Arrays.fill(expected, 1000, 1010, (byte) 2);
        assertArrayEquals(expected, transfer.receivePart(fragment(0, (byte) 1), retryAt));
    }

    private static ByteBufferReader fragment(int index, byte value) {
        int length = index == 0 ? 1000 : 10;
        var bytes = ByteBuffer.allocate(20 + length);
        bytes.putInt(2).putInt(index).putInt(1010).putInt(index * 1000).putInt(length);
        byte[] data = new byte[length];
        Arrays.fill(data, value);
        bytes.put(data).flip();
        return new ByteBufferReader(bytes);
    }
}

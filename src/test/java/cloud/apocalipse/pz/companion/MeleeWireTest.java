package cloud.apocalipse.pz.companion;

import static org.junit.jupiter.api.Assertions.*;

import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.util.Arrays;
import org.junit.jupiter.api.Test;

class MeleeWireTest {
    private static final MeleeWire.Request REQUEST =
            new MeleeWire.Request(7, (short) 3, 51, -42, (short) 200, 64);

    @Test
    void roundTripsFixedIdentityLayout() throws IOException {
        byte[] bytes = encode(REQUEST);
        assertEquals(MeleeWire.REQUEST_BYTES, bytes.length);
        assertArrayEquals(ByteBuffer.allocate(24).putLong(7).putShort((short) 3)
                .putInt(51).putInt(-42).putShort((short) 200).putInt(64).array(), bytes);
        assertEquals(REQUEST, decode(bytes));
    }

    @Test
    void rejectsTruncationTrailingClaimsAndInvalidIdentity() throws IOException {
        byte[] bytes = encode(REQUEST);
        assertThrows(IOException.class, () -> decode(Arrays.copyOf(bytes, bytes.length - 1)));
        assertThrows(IOException.class, () -> decode(Arrays.copyOf(bytes, bytes.length + Float.BYTES)));
        assertThrows(IOException.class, () -> decode(ByteBuffer.wrap(bytes).putLong(0, 0).array()));
        assertThrows(IOException.class, () -> encode(new MeleeWire.Request(7, (short) 3, 51, 0, (short) 8, 64)));
    }

    private static byte[] encode(MeleeWire.Request request) throws IOException {
        var bytes = new ByteArrayOutputStream();
        request.write(new DataOutputStream(bytes));
        return bytes.toByteArray();
    }

    private static MeleeWire.Request decode(byte[] bytes) throws IOException {
        return MeleeWire.Request.read(new DataInputStream(new ByteArrayInputStream(bytes)));
    }
}

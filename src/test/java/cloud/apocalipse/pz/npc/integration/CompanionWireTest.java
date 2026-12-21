package cloud.apocalipse.pz.npc.integration;

import cloud.apocalipse.pz.companion.Wire;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.HexFormat;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class CompanionWireTest {
    static final Wire.Build REFERENCE = new Wire.Build("42.23.0",
            "88987df1947615122ef2e565f16ea61ad8c090e32107efed7511416ca45e436f");
    private static final Wire.ApiKey EXAMPLE_KEY = new Wire.ApiKey("example", "A".repeat(43));

    static byte[] goldenHello() throws IOException {
        try (var input = CompanionWireTest.class.getResourceAsStream("/companion/hello-v4.hex")) {
            assertNotNull(input);
            return HexFormat.of().parseHex(new String(input.readAllBytes(), StandardCharsets.US_ASCII)
                    .replaceAll("\\s", ""));
        }
    }

    @Test void helloMatchesGoldenBytesAndRoundTrips() throws Exception {
        var hello = new Wire.Hello(Wire.VERSION, Wire.VERSION, REFERENCE, EXAMPLE_KEY);
        var payload = new ByteArrayOutputStream();
        hello.write(new DataOutputStream(payload));
        var frameBytes = new ByteArrayOutputStream();
        Wire.send(new DataOutputStream(frameBytes), Wire.Kind.HELLO, 0, 1, payload.toByteArray());
        assertArrayEquals(goldenHello(), frameBytes.toByteArray());

        var input = stream(goldenHello());
        var frame = Wire.readHeader(input);
        assertTrue(frame.matches(Wire.Kind.HELLO, 0, 1));
        assertEquals(hello, Wire.Hello.read(Wire.payload(input, frame)));
        assertFalse(hello.toString().contains(EXAMPLE_KEY.secret()));
        Wire.requireEnd(input);
    }

    @Test void frameRejectsOversizedAndTruncatedPayload() throws Exception {
        byte[] oversized = goldenHello();
        ByteBuffer.wrap(oversized).putInt(8, Integer.MAX_VALUE);
        assertThrows(IOException.class, () -> Wire.readHeader(stream(oversized)));

        var input = stream(java.util.Arrays.copyOf(goldenHello(), 40));
        var frame = Wire.readHeader(input);
        assertThrows(IOException.class, () -> Wire.payload(input, frame));
    }

    private static DataInputStream stream(byte[] bytes) {
        return new DataInputStream(new ByteArrayInputStream(bytes));
    }
}

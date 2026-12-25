package cloud.apocalipse.pz.npc.transport;

import cloud.apocalipse.pz.companion.Wire;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.io.PipedInputStream;
import java.io.PipedOutputStream;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;

import static cloud.apocalipse.pz.companion.Wire.Kind.*;
import static org.junit.jupiter.api.Assertions.*;

class CompanionRepliesTest {
    @Test
    void delayedChunkDoesNotBlockMovementAndCombatForOtherSlots() throws Exception {
        try (var pipe = new PipedInputStream();
             var server = new DataOutputStream(new PipedOutputStream(pipe))) {
            var replies = new CompanionReplies(new DataInputStream(pipe));
            var chunk = replies.expect(WORLD_CHUNK_STATE, 100, 2);
            for (int slot = 0; slot < 4; slot++) {
                long sequence = slot + 3;
                long generation = 100 + slot;
                var kind = slot % 2 == 0 ? ACTOR_MOVEMENT_RESULT : ACTOR_MELEE_RESULT;
                var foreground = replies.expect(kind, generation, sequence);
                assertThrows(IOException.class, () -> replies.expect(PONG, 100, 10));
                var body = new byte[kind == ACTOR_MOVEMENT_RESULT ? 15 : 1];
                body[0] = (byte) slot;
                Wire.send(server, kind, generation, sequence, body);
                assertEquals(slot, foreground.get(2, TimeUnit.SECONDS).payload().readUnsignedByte());
                assertFalse(chunk.isDone());
            }
            Wire.send(server, WORLD_CHUNK_STATE, 100, 2, new byte[]{42});
            assertEquals(42, chunk.get(2, TimeUnit.SECONDS).payload().readUnsignedByte());
        }
    }

    @Test
    void wrongSlotFailsAllOutstandingRequests() throws Exception {
        try (var pipe = new PipedInputStream();
             var server = new DataOutputStream(new PipedOutputStream(pipe))) {
            var replies = new CompanionReplies(new DataInputStream(pipe));
            var chunk = replies.expect(WORLD_CHUNK_STATE, 100, 2);
            var movement = replies.expect(ACTOR_MOVEMENT_RESULT, 101, 3);
            Wire.send(server, ACTOR_MOVEMENT_RESULT, 102, 3);
            assertInstanceOf(IOException.class,
                    assertThrows(ExecutionException.class, () -> movement.get(2, TimeUnit.SECONDS)).getCause());
            assertInstanceOf(IOException.class,
                    assertThrows(ExecutionException.class, () -> chunk.get(2, TimeUnit.SECONDS)).getCause());
        }
    }
}

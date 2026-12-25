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
            var movement = new java.util.ArrayList<java.util.concurrent.CompletableFuture<CompanionReplies.Reply>>();
            for (int slot = 0; slot < Wire.ACTOR_SLOTS; slot++) {
                movement.add(replies.expect(ACTOR_MOVEMENT_RESULT, 100 + slot, 3 + slot));
            }
            var melee = replies.expect(ACTOR_MELEE_RESULT, 100, 3 + Wire.ACTOR_SLOTS);
            Wire.send(server, ACTOR_MELEE_RESULT, 100, 3 + Wire.ACTOR_SLOTS, new byte[]{1});
            assertEquals(1, melee.get(2, TimeUnit.SECONDS).payload().readUnsignedByte());
            for (int slot = 0; slot < Wire.ACTOR_SLOTS; slot++) {
                Wire.send(server, ACTOR_MOVEMENT_RESULT, 100 + slot, 3 + slot,
                        new byte[Wire.MOVEMENT_RESULT_BYTES]);
                assertEquals(100 + slot, movement.get(slot).get(2, TimeUnit.SECONDS).frame().generation());
            }
            assertFalse(chunk.isDone());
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

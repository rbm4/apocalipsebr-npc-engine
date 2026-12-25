package cloud.apocalipse.pz.npc.transport;

import cloud.apocalipse.pz.companion.Wire;
import cloud.apocalipse.pz.companion.ActionWire;
import cloud.apocalipse.pz.companion.ContainerActionWire;
import cloud.apocalipse.pz.companion.FirearmWire;
import cloud.apocalipse.pz.companion.ModWire;
import cloud.apocalipse.pz.companion.ObservationWire;
import cloud.apocalipse.pz.companion.SelfCareWire;
import cloud.apocalipse.pz.companion.ZombieWire;
import java.io.DataInputStream;
import java.io.IOException;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.CompletableFuture;

/** Sole reader for the gameplay connection. The scheduler owns all writes. */
final class CompanionReplies {
    record Reply(Wire.Frame frame, DataInputStream payload) {}
    private record Pending(Wire.Kind kind, long generation, CompletableFuture<Reply> result) {}

    private final Map<Long, Pending> pending = new HashMap<>();
    private IOException failure;

    CompanionReplies(DataInputStream input) {
        Thread.ofVirtual().name("npc-companion-replies").start(() -> read(input));
    }

    synchronized CompletableFuture<Reply> expect(Wire.Kind kind, long generation, long request) throws IOException {
        if (failure != null) throw failure;
        if (pending.size() >= 2 + Wire.ACTOR_SLOTS || pending.containsKey(request)) {
            throw new IOException("Companion reply window exceeded");
        }
        var result = new CompletableFuture<Reply>();
        pending.put(request, new Pending(kind, generation, result));
        return result;
    }

    static Reply readPayload(DataInputStream input, Wire.Frame frame) throws IOException {
        int size = frame.size();
        boolean valid = switch (frame.kind()) {
            case PONG, CLOSED -> size == 0;
            case ACTOR_MOVEMENT_RESULT -> size == Wire.MOVEMENT_RESULT_BYTES;
            case ZOMBIE_RESULT -> size <= ZombieWire.RESULT_BYTES;
            case OBSERVE_RESULT -> size <= ObservationWire.RESULT_BYTES;
            case ACTOR_ACTION_RESULT -> size <= ActionWire.RESULT_BYTES;
            case ACTOR_SELF_CARE_RESULT -> size <= SelfCareWire.RESULT_BYTES;
            case ACTOR_MELEE_RESULT -> size == 1;
            case ACTOR_FIREARM_RESULT -> size == FirearmWire.RESULT_BYTES;
            case ACTOR_CONTAINER_RESULT -> size == ContainerActionWire.RESULT_BYTES;
            case MOD_RESULT -> size <= ModWire.MAX_RESULT_BYTES;
            default -> true;
        };
        if (!valid) throw new IOException("Invalid companion payload size for " + frame.kind());
        return new Reply(frame, Wire.payload(input, frame));
    }

    private void read(DataInputStream input) {
        try {
            while (true) {
                var frame = Wire.readHeader(input);
                Pending expected;
                synchronized (this) {
                    expected = pending.get(frame.request());
                }
                if (expected == null || !frame.matches(expected.kind(), expected.generation(), frame.request())) {
                    throw new IOException("Unexpected companion reply");
                }
                var reply = readPayload(input, frame);
                synchronized (this) {
                    pending.remove(frame.request());
                    expected.result().complete(reply);
                }
            }
        } catch (IOException error) {
            synchronized (this) {
                failure = error;
                pending.values().forEach(request -> request.result().completeExceptionally(error));
                pending.clear();
            }
        }
    }
}

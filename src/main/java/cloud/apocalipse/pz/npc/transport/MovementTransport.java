package cloud.apocalipse.pz.npc.transport;

import java.io.IOException;
import zombie.network.packets.character.PlayerPacket;

/** Consumes a native player movement update on the simulation thread before returning. */
@FunctionalInterface
public interface MovementTransport {
    void sendMovement(PlayerPacket update) throws IOException;
}

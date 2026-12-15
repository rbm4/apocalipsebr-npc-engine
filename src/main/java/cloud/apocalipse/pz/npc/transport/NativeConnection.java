package cloud.apocalipse.pz.npc.transport;

import java.io.IOException;
import java.io.UncheckedIOException;
import zombie.core.network.ByteBufferWriter;
import zombie.core.raknet.RakNetPeerInterface;
import zombie.core.raknet.UdpConnection;

/** Lets native gameplay packets use the session's existing RakNet peer. */
public final class NativeConnection extends UdpConnection {
    private final RakNetTransport transport;
    private IOException sendFailure;
    private ByteBufferWriter frame;

    public NativeConnection(RakNetTransport transport) {
        super(null, transport.guid(), 0);
        this.transport = transport;
        setReady(true);
    }

    @Override public RakNetPeerInterface getPeer() { return transport.peer(); }

    @Override public boolean isFullyConnected() { return transport.guid() != 0; }

    @Override public int getMTUSize() { return getPeer().GetMTUSize(getConnectedGUID()); }

    @Override public ByteBufferWriter startPacket() {
        frame = super.startPacket();
        return frame;
    }

    @Override public void endPacket(int priority, int reliability, byte ordering) {
        try {
            frame.flip();
            transport.sendNative(frame.bb, priority, reliability, ordering);
        } catch (IOException error) {
            sendFailure = error;
            throw new UncheckedIOException(error);
        } finally {
            cancelPacket();
        }
    }

    public void checkSendFailure() throws IOException {
        if (sendFailure != null) {
            throw sendFailure;
        }
    }
}

package cloud.apocalipse.pz.npc.transport;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.util.Arrays;
import zombie.core.network.ByteBufferReader;
import zombie.core.network.ByteBufferWriter;
import zombie.core.raknet.RakNetPeerInterface;
import zombie.core.secure.PZcrypt;
import zombie.network.PacketTypes.PacketType;
import zombie.network.packets.character.PlayerPacket;

/** All Java-side peer and buffer operations belong to the session thread. */
public final class RakNetTransport implements AutoCloseable, MovementTransport {
    private final RakNetPeerInterface peer;
    private final ByteBufferReader incoming = new ByteBufferReader(ByteBuffer.allocate(1_000_000));
    private final ByteBufferWriter outgoing = new ByteBufferWriter(ByteBuffer.allocate(65_536));
    private long guid;

    public RakNetTransport(int localPort) throws IOException {
        System.loadLibrary("RakNet64");
        System.loadLibrary("ZNetNoSteam64");
        RakNetPeerInterface.init();
        peer = new RakNetPeerInterface();
        peer.Init(false);
        try {
            peer.SetMaximumIncomingConnections(0);
            peer.SetClientPort(localPort);
            peer.SetOccasionalPing(true);
            int status = peer.Startup(1);
            if (status != 0) {
                throw new IOException("RakNet peer startup failed with status " + status);
            }
        } catch (IOException | RuntimeException | LinkageError error) {
            peer.Shutdown();
            throw error;
        }
    }

    public int connect(String host, int port, String serverPassword) {
        return peer.Connect(host, port, PZcrypt.hash(serverPassword, true), false);
    }

    public Frame poll() {
        if (!peer.Receive(incoming.bb)) {
            return null;
        }
        return new Frame(incoming.getByte() & 255, peer.getGuidOfPacket(), incoming);
    }

    public void accept(long connectionGuid) {
        guid = connectionGuid;
    }

    long guid() { return guid; }

    RakNetPeerInterface peer() { return peer; }

    public boolean owns(Frame frame) {
        return guid != 0 && frame.guid() == guid;
    }

    public void send(PacketType type, PacketWriter write) throws IOException {
        outgoing.clear();
        try {
            outgoing.putByte(RakNetPeerInterface.ID_USER_PACKET_ENUM);
            outgoing.putShort(type.getId());
            write.write(outgoing);
            outgoing.flip();
            sendNative(outgoing.bb, type.packetPriority, type.packetReliability, type.orderingChannel);
        } finally {
            Arrays.fill(outgoing.bb.array(), 0, outgoing.bb.limit(), (byte) 0);
        }
    }

    @Override public void sendMovement(PlayerPacket update) throws IOException {
        send(PacketType.PlayerUpdateReliable, update::write);
    }

    void sendNative(ByteBuffer frame, int priority, int reliability, byte ordering) throws IOException {
        if (guid == 0 || peer.Send(frame, priority, reliability, ordering, guid, false) <= 0) {
            throw new IOException("RakNet could not send a game packet");
        }
    }

    @FunctionalInterface
    public interface PacketWriter {
        void write(ByteBufferWriter packet) throws IOException;
    }

    public void disconnect() {
        if (guid != 0) {
            peer.disconnect(guid, "headless-client-exit");
            guid = 0;
        }
    }

    public void remoteClosed() {
        guid = 0;
    }

    @Override public void close() {
        try {
            disconnect();
        } finally {
            peer.Shutdown();
        }
    }

    /** Payload is valid only until the next call to poll. */
    public record Frame(int id, long guid, ByteBufferReader payload) { }
}

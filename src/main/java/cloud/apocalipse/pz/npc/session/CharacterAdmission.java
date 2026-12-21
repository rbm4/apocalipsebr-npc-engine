package cloud.apocalipse.pz.npc.session;

import cloud.apocalipse.pz.npc.transport.RakNetTransport;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.util.concurrent.TimeUnit;
import zombie.GameTime;
import zombie.characters.CharacterGender;
import zombie.characters.SurvivorDesc;
import zombie.core.network.ByteBufferReader;
import zombie.network.PacketTypes.PacketType;

/** Requests the server's primary profile and admits it without constructing a local world actor. */
final class CharacterAdmission {
    private static final int PRIMARY_SLOT = 0;
    private static final int CHUNK_GRID_WIDTH = 13;
    private final String username;
    private final long queueGrantedAt;
    private final boolean readWorldPosition;
    private final boolean restoreProfile;
    private State state;
    private boolean creationRequested;
    private Spawn spawn;
    private Profile profile;

    CharacterAdmission(String username, long queueGrantedAt, boolean readWorldPosition, boolean restoreProfile) {
        this.username = username;
        this.queueGrantedAt = queueGrantedAt;
        this.readWorldPosition = readWorldPosition;
        this.restoreProfile = restoreProfile;
    }

    void start(RakNetTransport transport) throws IOException {
        requestProfile(transport);
    }

    Progress receive(RakNetTransport transport, PacketType type, ByteBufferReader packet) throws IOException {
        if (type == PacketType.LoadPlayerProfile && state == State.PROFILE_REQUESTED) {
            receiveProfile(transport, packet);
            return Progress.ADVANCED;
        }
        if (type == PacketType.CreatePlayer && state == State.CREATION_REQUESTED) {
            requirePrimarySlot(packet);
            if (packet.remaining() == 0) {
                throw new IOException("Empty character creation response");
            }
            requestProfile(transport);
            return Progress.ADVANCED;
        }
        if (type == PacketType.LoginQueueDone && state == State.QUEUE_RELEASE_REQUESTED) {
            packet.getLong();
            transport.send(PacketType.PlayerConnect, writer -> {
                writer.putByte(PRIMARY_SLOT);
                writer.putByte(CHUNK_GRID_WIDTH);
            });
            state = State.CONNECT_SENT;
            LoginSession.event("PLAYER_CONNECT_SENT");
            return Progress.ADVANCED;
        }
        if (type == PacketType.ConnectedPlayer && (state == State.CONNECT_SENT || state == State.ADMITTED)) {
            int player = packet.getShort();
            if (player >= 0) {
                LoginSession.event("CHARACTER_OBSERVED", Integer.toString(player));
            } else if (player == -1 && state == State.CONNECT_SENT) {
                requirePrimarySlot(packet);
                int onlineId = packet.getShort();
                if (onlineId < 0) {
                    throw new IOException("Server returned an invalid online player ID");
                }
                if (readWorldPosition) {
                    GameTime.getInstance().load(packet);
                    int bareHandsId = packet.getInt();
                    float x = packet.getFloat();
                    float y = packet.getFloat();
                    float z = packet.getFloat();
                    if (!Float.isFinite(x) || !Float.isFinite(y) || !Float.isFinite(z)) {
                        throw new IOException("Server assigned an invalid character position");
                    }
                    spawn = new Spawn(x, y, z, (short) onlineId, bareHandsId);
                }
                state = State.ADMITTED;
                LoginSession.event("CHARACTER_ADMITTED", Integer.toString(onlineId));
                return Progress.ADMITTED;
            }
        }
        if (type == PacketType.PlayerTimeout && state == State.ADMITTED && packet.remaining() == Short.BYTES) {
            LoginSession.event("CHARACTER_DEPARTED", Short.toString(packet.bb.getShort(packet.position())));
        }
        return Progress.NONE;
    }

    Spawn spawn() { return spawn; }
    Profile profile() { return profile; }

    private void receiveProfile(RakNetTransport transport, ByteBufferReader packet) throws IOException {
        boolean exists = packet.getBoolean();
        requirePrimarySlot(packet);
        if (exists) {
            float x = packet.getFloat();
            float y = packet.getFloat();
            float z = packet.getFloat();
            int worldVersion = packet.getInt();
            boolean dead = packet.getBoolean();
            packet.getUTF(); // Account name reported by the profile.
            int size = packet.getInt();
            if (!Float.isFinite(x) || !Float.isFinite(y) || !Float.isFinite(z) || worldVersion <= 0
                    || size <= 0 || size > packet.remaining()) {
                throw new IOException("Invalid server character profile");
            }
            if (!dead) {
                if (restoreProfile) {
                    byte[] saved = new byte[size];
                    packet.bb.get(saved);
                    profile = new Profile(worldVersion, ByteBuffer.wrap(saved));
                }
                LoginSession.event("PROFILE_AVAILABLE", creationRequested ? "created" : "existing");
                transport.send(PacketType.LoginQueueDone,
                        writer -> writer.putLong(TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - queueGrantedAt)));
                state = State.QUEUE_RELEASE_REQUESTED;
                return;
            }
        }
        if (creationRequested) {
            throw new IOException("The server did not return a live profile after character creation");
        }
        createCharacter(transport);
    }

    private void requestProfile(RakNetTransport transport) throws IOException {
        transport.send(PacketType.LoadPlayerProfile, packet -> packet.putByte(PRIMARY_SLOT));
        state = State.PROFILE_REQUESTED;
        LoginSession.event("PROFILE_REQUESTED");
    }

    private void createCharacter(RakNetTransport transport) throws IOException {
        var descriptor = new SurvivorDesc(true);
        descriptor.setForename(username);
        descriptor.setSurname("Bot");
        descriptor.setTorso("Male");
        descriptor.setCharacterGender(CharacterGender.MALE);
        descriptor.setVoicePrefix("VoiceMale");
        descriptor.getHumanVisual().setBodyHairIndex(0);
        descriptor.getHumanVisual().setSkinTextureIndex(0);
        transport.send(PacketType.CreatePlayer, packet -> {
            packet.putByte(PRIMARY_SLOT);
            packet.putUTF(""); // Leave spawn selection to the server.
            descriptor.save(packet.bb);
            descriptor.getWornItems().save(packet.bb);
            descriptor.getHumanVisual().save(packet.bb);
            packet.putShort(0); // No extra traits.
        });
        creationRequested = true;
        state = State.CREATION_REQUESTED;
        LoginSession.event("CHARACTER_CREATE_SENT");
    }

    private static void requirePrimarySlot(ByteBufferReader packet) throws IOException {
        if (packet.getByte() != PRIMARY_SLOT) {
            throw new IOException("Server replied for a different character slot");
        }
    }

    enum Progress { NONE, ADVANCED, ADMITTED }

    record Spawn(float x, float y, float z, short onlineId, int bareHandsId) { }
    record Profile(int version, ByteBuffer data) { }

    private enum State { PROFILE_REQUESTED, CREATION_REQUESTED, QUEUE_RELEASE_REQUESTED, CONNECT_SENT, ADMITTED }
}

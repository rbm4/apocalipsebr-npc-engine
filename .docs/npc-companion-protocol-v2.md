# NPC companion protocol, version 2

The engine uses TLS 1.3 and Java's default trust to verify the managed ingress, including the configured endpoint name or IP. The ingress forwards the byte stream over IPv4 loopback to the patched dedicated server on the same host. The engine sends a service-issued API key inside the TLS connection. The server verifies its secret against the configured key ID. Each valid key ID grants one concurrent companion session and one future bot allowance. Independent key IDs hold separate session UUIDs and generations.

The protocol uses exact equality of the Project Zomboid version string and the original JAR SHA-256. The engine verifies its runtime JAR against its own package metadata. The agent verifies its runtime JAR against its own build fingerprint before opening the listener. Different platform archives need an explicit, separately verified compatibility contract.

## Framing

All integers use big-endian byte order. The fixed header is 36 bytes.

| Field | Width | Value |
| --- | --- | --- |
| Magic | 4 | ASCII `NPCB` |
| Frame format | 2 | Unsigned 2 |
| Kind | 2 | Unsigned message type |
| Payload length | 4 | 0–256 bytes |
| Generation | 8 | 0 before acceptance, positive afterward |
| Request ID | 8 | Positive correlation ID |
| Sequence | 8 | Positive message sequence |

Version 2 uses one request in flight per session. Hello uses request and sequence 1. Subsequent requests increment both values by one. Replies echo both. The listener rejects a stale generation, a duplicated or out-of-order sequence, an unexpected kind, or an invalid payload. Frames with unknown format, unknown kind, or invalid header bounds close the transport. Both implementations validate the size before allocating payload memory.

A token is a one-byte length followed by 1–64 ASCII characters from `[A-Za-z0-9_.-]`. A runtime build is a version token followed by its 32-byte raw SHA-256 digest. UUIDs are two 64-bit words, most significant word first.

| Code | Kind | Direction | Payload, in order |
| ---: | --- | --- | --- |
| 1 | Hello | Host → server | Minimum and maximum supported application versions (two unsigned 16-bit integers), runtime build, API key ID token, API key secret token |
| 2 | Welcome | Server → host | Negotiated application version (unsigned 16-bit), session UUID, server runtime build, native Steam flag (byte, 0 or 1), content status (byte, 0 = unavailable), future actor allowance (byte, 1), heartbeat and idle limit in milliseconds (two unsigned 16-bit integers), authorized bot key token |
| 3 | Reject | Server → host | Reason code (byte) |
| 4 | Ping | Host → server | Empty |
| 5 | Pong | Server → host | Empty |
| 6 | Close | Host → server | Empty |
| 7 | Closed | Server → host | Empty |

API key IDs use 1–64 characters from `[A-Za-z0-9_-]`. Secrets are 32 cryptographically random bytes encoded as 43 unpadded Base64url characters. The external configuration represents these two fields as a single `id.secret` value. Reject codes are 1 for application version mismatch, 2 for build mismatch, 3 for an occupied key slot, 4 for a malformed Hello, and 5 for an unknown key or incorrect secret. The agent verifies the key before checking compatibility or allocating a session. Welcome assigns a fresh positive generation and returns the authenticated key ID in the future bot key field. Content synchronization reports unavailable.

The [golden Hello frame](../src/test/resources/companion/hello-v2.hex) uses the reference Windows build and a synthetic key. The codec unit test checks the exact bytes. The packaged server fixture authenticates through one-way TLS termination using freshly generated keys.

## Lifecycle and bounds

The listener opens after the native `GameServer.startServer()` call succeeds. Up to 32 distinct configured keys each allow one active session. The accepted socket limit and requested backlog equal the configured key count plus four. Each peer processes one bounded control frame at a time. The loopback listener enforces a 10-second negotiation deadline, including partial frames. The ingress separately bounds the TLS handshake. Authorized hosts ping every five seconds. The listener closes the peer after 15 seconds without a valid exchange. The engine bounds connection, negotiation, and control exchanges independently of application activity.

An orderly client close releases the registered session before the acknowledgement. A lost transport releases the session as its worker exits. Entry to the native `ServerMap.QueuedQuit()` closes the listener and peer sockets before the native save and teardown. Native game and Lua references stay on the game side of that boundary. The listener uses detached build and session metadata, with no native packet dispatch and no gameplay work queued to the simulation thread.

## Native capability ledger

These entries describe the reference original archive, Project Zomboid 42.23.0, Steam build 27379912, Windows amd64, SHA-256 `88987df1947615122ef2e565f16ea61ad8c090e32107efed7511416ca45e436f`. Future adapters need their own owner-thread and byte-level fixtures before enablement. For variable native payloads the table identifies the relevant wire boundaries.

| Capability | Reference boundary and wire considerations | Ownership, validation and evidence |
| --- | --- | --- |
| Startup and shutdown | `GameServer.startServer()` creates the native UDP engine in the initialized Steam mode. `ServerMap.QueuedQuit()` saves, shuts down UDP, and then shuts down Steam. | Companion startup reads native mode on the startup thread, and the quit hook stops detached workers at method entry. `CompanionServerIT` observes both original-class hooks through the packaged agent. |
| Ordinary login and content | `LoginPacket.processServer` checks the native Steam connection identity. `ConnectionDetails.write` adds a short Workshop item count and 16 bytes per item in Steam mode before the variable mod list. | Original native login uses RakNet. Companion authentication uses Hello and Welcome. Server manifest and native checksum comparison belong to M2. |
| Profile and presentation | `LoadPlayerProfilePacket.processServer` selects a Steam co-op or username persistence identity. `CreatePlayerPacket.processServer` and `GameServer.receivePlayerConnect` depend on native player slots and connection metadata. `ConnectedPacket` inserts an 8-byte Steam ID. `ScoreboardUpdatePacket` inserts an 8-byte Steam ID before each 2-byte ping in Steam mode. | Actor lookup and persistence ownership, Steam observer metadata, ordinary scoreboard visibility, and exact byte consumption require M3 fixtures. |
| Chunk and object view | `PlayerDownloadServer.update` and its worker serve native chunk requests and `GameServer` applies connection relevance for chunk object state. The NPC engine's `ChunkTransfer` and `ChunkObjectBaseline` cover native decode boundaries. | M3 must establish actor-centric relevance and order detached chunk/object baselines before deltas. `ChunkTransferTest` and `ChunkObjectBaselineTest` exercise existing client codecs. |
| Movement and door operation | `PlayerPacket` and the native object state path remain connection and relevance sensitive. The engine currently uses `WalkingSession` and the original door timed action. | M4 needs explicit lease, live-view, movement, target reachability and revision checks on the server owner, followed by native observer replication. The vanilla fixture exercises the existing path. |
| Zombie ownership | `NetworkZombieManager` and `NetworkZombiePacker` use native connection authority. The engine currently runs delegated entities through `CoexistenceSession`. | M5 needs per-entity exclusive grant generations, owner-validated updates, handoff, and revocation. The vanilla fixture covers the existing authority boundary. |

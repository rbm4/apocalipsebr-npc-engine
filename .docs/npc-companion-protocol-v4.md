# NPC companion protocol, version 4

The engine uses TLS 1.3 and Java's default trust to verify the managed ingress, including the configured endpoint name or IP. The ingress forwards the byte stream over IPv4 loopback to the patched dedicated server on the same host. The engine sends a service-issued API key inside the TLS connection. Each valid key ID grants one concurrent companion session and one temporary actor when the server's native NPC runtime is enabled. Independent key IDs hold separate session UUIDs and generations.

The protocol uses exact equality of the Project Zomboid version string and the original JAR SHA-256. The engine verifies its runtime JAR against its own package metadata. The agent verifies its runtime JAR against its own build fingerprint before opening the listener. Different platform archives need an explicit, separately verified compatibility contract.

## Framing

All integers use big-endian byte order. The fixed header is 36 bytes.

| Field | Width | Value |
| --- | --- | --- |
| Magic | 4 | ASCII `NPCB` |
| Frame format | 2 | Unsigned 4 |
| Kind | 2 | Unsigned message type |
| Payload length | 4 | 0 to 1,048,576 bytes |
| Generation | 8 | 0 before acceptance, positive afterward |
| Request ID | 8 | Positive correlation ID |
| Sequence | 8 | Positive message sequence |

Version 4 uses one request in flight per session. Hello uses request and sequence 1. Subsequent requests increment both values by one. Replies echo both. The listener rejects a stale generation, a duplicated or out-of-order sequence, an unexpected kind, or an invalid payload. Frames with unknown format, unknown kind, or invalid header bounds close the transport. Both implementations validate the size before allocating payload memory.

A token is a one-byte length followed by 1–64 ASCII characters from `[A-Za-z0-9_.-]`. A runtime build is a version token followed by its 32-byte raw SHA-256 digest. UUIDs are two 64-bit words, most significant word first.

| Code | Kind | Direction | Payload, in order |
| ---: | --- | --- | --- |
| 1 | Hello | Host → server | Minimum and maximum supported application versions (two unsigned 16-bit integers), runtime build, API key ID token, API key secret token |
| 2 | Welcome | Server → host | Negotiated application version (unsigned 16-bit), session UUID, server runtime build, native Steam flag (byte, 0 or 1), content status (byte, 1 = required), actor allowance (byte, 0 or 1), heartbeat and idle limit in milliseconds (two unsigned 16-bit integers), authorized bot key token |
| 3 | Reject | Server → host | Reason code (byte) |
| 4 | Ping | Host → server | Empty |
| 5 | Pong | Server → host | Empty |
| 6 | Close | Host → server | Empty |
| 7 | Closed | Server → host | Empty |
| 8 | ActorAcquire | Host → server | Empty. Requests the actor for the authenticated API key and returns its current state. Repeating this in the same session is idempotent. |
| 9 | ActorState | Server → host | Status byte (0 = waiting for spawn, 1 = active, 2 = unavailable). Active adds a signed 16-bit native online ID, the API key ID token, and three IEEE 754 single-precision coordinates in x/y/z order. |
| 10 | ContentManifest | Host to server | Empty. Polls the snapshot of the loaded mod registry. |
| 11 | ContentOffer | Server to host | Status byte (0 = preparing, 1 = ready, 2 = failed). Ready adds the digest as a Java modified UTF string and archive length as a signed 64-bit integer. |
| 12 | ContentFetch | Host to server | Offered digest (modified UTF), then archive offset (signed 64-bit integer). |
| 13 | ContentBytes | Server to host | Up to 1 MiB of immutable ZIP bytes starting at the requested offset. |
| 14 | ContentReady | Host to server | Offered digest, native Lua, script and animation checksums, each a modified UTF string. |
| 15 | ContentResult | Server to host | One byte, 1 = accepted, 0 = rejected (session closes). |

API key IDs use 1–64 characters from `[A-Za-z0-9_-]`. Secrets are 32 cryptographically random bytes encoded as 43 unpadded Base64url characters. The external configuration represents these two fields as a single `id.secret` value. Reject codes are 1 for application version mismatch, 2 for build mismatch, 3 for an occupied key slot, 4 for a malformed Hello, and 5 for an unknown key or incorrect secret. The agent verifies the key before checking compatibility or allocating a session. Welcome assigns a fresh positive generation and returns the authenticated key ID. Content synchronization is required before actor admission. Actor admission uses a server-chosen native body and sends the detached actor baseline.

The [golden Hello frame](../src/test/resources/companion/hello-v4.hex) uses the reference Windows build and a synthetic key. The codec unit test checks the exact bytes. The packaged server fixture authenticates through one-way TLS termination using freshly generated keys.

## Content synchronization

The native server startup hook captures the effective `ZomboidFileSystem.getModIDs()` order, selected common and version directories, and the native server Lua, script and animation checksums. A dedicated worker packages the selected trees into an immutable ZIP snapshot. `order.bin` contains a signed 32-bit mod count followed by pairs of modified UTF strings (mod ID and selected version directory name). Each mod's files are stored under `mods/<zero-based-order>/common/` and `mods/<zero-based-order>/<selected-version>/` with deterministic entry ordering and timestamps. The SHA-256 of the entire ZIP identifies the manifest and all its contents. The snapshot is shared by sessions until server restart; changes to deployed content require a restart to publish a new snapshot and reload the native registries.

The host downloads only the offered digest and verifies its length and SHA-256 before atomically installing it in the content cache. Cached artifacts are verified again before reuse. Extraction uses a fresh staging directory, rejects escaping, duplicate and invalid paths, and bounds archive size (32 GiB), extracted bytes (64 GiB) and entry count (1,000,000). The existing native mod catalog must reproduce the exact server order and selected versions. The archive is extracted directly into an isolated native mod cache. The existing headless content initializer loads the native scripts, shared Lua and CPU animation resources, and computes native checksums. The server compares all three against its recorded values. Actor acquisition closes a session without an accepted content proof. An authenticated `connect` probe may omit content initialization. The `validate-content` command completes content validation and closes without acquiring an actor.

The host maintains heartbeats during local archive verification, extraction and native loading. Transfers use one bounded block and one request in flight. Server control requests are limited to 256 bytes for Hello, 80 bytes for fetch, 1024 bytes for proof, and zero for empty control messages. An archive is removed when the companion service stops; the client cache retains verified content by digest. Native writable caches are separate from the archive. The engine releases its staged mod tree on session close and retains native diagnostic logs.

## Lifecycle and bounds

The listener opens after the native `GameServer.startServer()` call succeeds. Up to 32 distinct configured keys each allow one active session. The accepted socket limit and requested backlog equal the configured key count plus four. Each peer processes one bounded control frame at a time. The loopback listener enforces a 10-second negotiation deadline, including partial frames. The ingress separately bounds the TLS handshake. Authorized hosts ping every five seconds. The listener closes the peer after 15 seconds without a valid exchange. The engine bounds connection, negotiation, and control exchanges independently of application activity.

An orderly close releases the registered session before acknowledgement. A lost transport releases the session as its worker exits. The next owner-thread update disposes the expired body's presentation. The adapter processes leases before `ServerMap.postupdate()` so it can retain the body's native server cell. It uses the existing NPC runtime for native presentation and removes bodies on the native owner-thread exit path. The socket workers exchange detached snapshots and never hold a native actor reference.

## Native capability ledger

These entries describe the reference original archive, Project Zomboid 42.23.0, Steam build 27379912, Windows amd64, SHA-256 `88987df1947615122ef2e565f16ea61ad8c090e32107efed7511416ca45e436f`. Future adapters need their own owner-thread and byte-level fixtures before enablement. For variable native payloads the table identifies the relevant wire boundaries.

| Capability | Reference boundary and wire considerations | Ownership, validation and evidence |
| --- | --- | --- |
| Startup and shutdown | `GameServer.startServer()` creates the native UDP engine in the initialized Steam mode. `ServerMap.QueuedQuit()` saves, shuts down UDP, and then shuts down Steam. | Companion startup reads native mode on the startup thread, and the quit hook stops detached workers at method entry. `CompanionServerIT` observes both original-class hooks through the packaged agent. |
| Ordinary login and content | `LoginPacket.processServer` checks the native Steam connection identity. `ConnectionDetails.write` adds a short Workshop item count and 16 bytes per item in Steam mode before the variable mod list. | Original native login uses RakNet. Companion authentication uses Hello and Welcome. M2 captures the active mod registry and requires all three native checksums to match before actor admission. |
| Profile and presentation | `GameServer.sendPlayerConnected` publishes a companion through the existing server NPC viewer adapter. `ConnectedPacket` writes the 8-byte Steam ID in Steam mode. `PlayerTimeoutPacket` carries the 2-byte presentation ID on removal. | Companions use Steam ID zero and the actor-reserved ID pool. They occupy no UDP slot or Steam account. The server announces them to relevant ordinary clients and keeps them outside the native connection scoreboard and profile store. |
| Chunk and object view | `PlayerDownloadServer.update` and its worker serve native chunk requests and `GameServer` applies connection relevance for chunk object state. The NPC engine's `ChunkTransfer` and `ChunkObjectBaseline` cover native decode boundaries. | M3 must establish actor-centric relevance and order detached chunk/object baselines before deltas. `ChunkTransferTest` and `ChunkObjectBaselineTest` exercise existing client codecs. |
| Movement and door operation | `PlayerPacket` and the native object state path remain connection and relevance sensitive. The engine currently uses `WalkingSession` and the original door timed action. | M4 needs explicit lease, live-view, movement, target reachability and revision checks on the server owner, followed by native observer replication. The vanilla fixture exercises the existing path. |
| Zombie ownership | `NetworkZombieManager` and `NetworkZombiePacker` use native connection authority. The engine currently runs delegated entities through `CoexistenceSession`. | M5 needs per-entity exclusive grant generations, owner-validated updates, handoff, and revocation. The vanilla fixture covers the existing authority boundary. |

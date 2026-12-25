# NPC companion protocol, version 11

The engine uses TLS 1.3 and Java's default trust to verify the managed ingress, including the configured endpoint name or IP. The ingress forwards the byte stream over IPv4 loopback to the patched dedicated server on the same host. The engine sends a service-issued API key inside the TLS connection. Each valid key ID grants one concurrent companion session and one actor when the server's native NPC runtime is enabled. Independent key IDs hold separate session UUIDs and generations.

The protocol uses exact equality of the Project Zomboid version string and the original JAR SHA-256. The engine verifies its runtime JAR against its own package metadata. The agent verifies its runtime JAR against its own build fingerprint before opening the listener. Different platform archives need an explicit, separately verified compatibility contract.

## Advanced melee in version 25

Use matching v25 engine and agent builds. Observation format 13 adds the authoritative actor instance after the contact list and uses body flag bit 3 for stagger or hit reaction. The contact byte uses bit 0 for targeting the companion and bit 1 for stagger or knockdown. A melee request with weapon ID zero is a shove. The request keeps the same actor, target and operation identifiers as a weapon strike, including the shared replay and cooldown checks.

## Framing (version 11 baseline)

All integers use big-endian byte order. The fixed header is 36 bytes.

| Field | Width | Value |
| --- | --- | --- |
| Magic | 4 | ASCII `NPCB` |
| Frame format | 2 | Unsigned 11 |
| Kind | 2 | Unsigned message type |
| Payload length | 4 | 0 to 8,519,680 bytes |
| Generation | 8 | 0 before acceptance, positive afterward |
| Request ID | 8 | Positive correlation ID |
| Sequence | 8 | Positive message sequence |

Hello uses request and sequence 1. Subsequent requests increment both values by one. Replies echo both. Version 25 gameplay allows one outstanding `WorldChunk` request across the roster alongside one foreground exchange. Chunk replies may arrive before or after foreground replies. The host matches each reply by request ID, generation and expected kind. Content synchronization remains sequential. The listener rejects a stale generation, duplicated or out-of-order request sequence, unexpected kind, or invalid payload. Frames with unknown format, unknown kind, or invalid header bounds close the transport.

The host checks every actor for movement and combat before scheduling background work. Chunk requests rotate across admitted actors. The server reserves every fourth owner scheduling opportunity for pending chunk work and otherwise gives movement and combat precedence over chunks. Chunk encoding runs outside the simulation owner. The host applies snapshots on its native owner and discards replies for chunks retired by intervening movement. A chunk frame already being written can still occupy the shared TCP stream until that frame finishes.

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
| 8 | ActorAcquire | Host → server | Empty for legacy control or one byte (1) for A-Life control. Requests the actor for the authenticated API key and returns its current state. Repeating the same mode in the session is idempotent. |
| 9 | ActorState | Server → host | Status byte (0 = waiting for spawn, 1 = active, 2 = unavailable). Active adds a signed 16-bit native online ID, the API key ID token, the canonical username as modified UTF, and three IEEE 754 single-precision coordinates in x/y/z order. |
| 10 | ContentManifest | Host to server | Empty. Polls the snapshot of the loaded mod registry. |
| 11 | ContentOffer | Server to host | Status byte (0 = preparing, 1 = ready, 2 = failed). Ready adds the digest as a Java modified UTF string and archive length as a signed 64-bit integer. |
| 12 | ContentFetch | Host to server | Offered digest (modified UTF), then archive offset (signed 64-bit integer). |
| 13 | ContentBytes | Server to host | Up to 1 MiB of immutable ZIP bytes starting at the requested offset. |
| 14 | ContentReady | Host to server | Offered digest, native Lua, script and animation checksums, each a modified UTF string. |
| 15 | ContentResult | Server to host | One byte, 1 = accepted, 0 = rejected (session closes). |
| 16 | WorldBootstrap | Host to server | Signed 16-bit admitted actor ID. |
| 17 | WorldBaseline | Server to host | Actor ID (short), map (modified UTF), world version (int), bare-hands item ID (int), native world data and native player profile (each int length followed by bytes). |
| 18 | WorldChunk | Host to server | Actor ID (short), chunk x/y (two ints), previous snapshot SHA-256 (modified UTF; empty for first request). |
| 19 | WorldChunkState | Server to host | Chunk x/y (two ints), status byte (0 preparing, 1 absent, 2 unchanged, 3 snapshot). Snapshot adds digest (modified UTF), zlib-compressed native chunk and native object baseline (each int length followed by bytes). |
| 20 | WorldTime | Host to server | Admitted actor ID (short). |
| 21 | WorldTimeState | Server to host | Native `GameTime.saveToPacket` body. |
| 22 | ActorMovement | Host to server | Actor online ID (short), native `Prediction` body for type 0 or 1 (26 bytes), native `PlayerPacket.booleanVariables` (short). |
| 23 | ActorMovementResult | Server to host | Actor online ID (short), status (byte, 0 accepted, 1 corrected), authoritative x/y/z (three floats). |
| 24 | ActorDoor | Host to server | Actor ID (short), square x/y/z (three ints), unsigned object slot (byte), expected current sprite ID (int), desired open state (byte, 0 or 1). |
| 25 | ActorDoorResult | Server to host | Empty on rejection. On commit, the native 28-byte single-door `SyncIsoObject` body, including server state and performing actor ID. |

API key IDs use 1–64 characters from `[A-Za-z0-9_-]`. Secrets are 32 cryptographically random bytes encoded as 43 unpadded Base64url characters. The external configuration represents these two fields as a single `id.secret` value. Reject codes are 1 for application version mismatch, 2 for build mismatch, 3 for an occupied key slot, 4 for a malformed Hello, and 5 for an unknown key or incorrect secret. The agent verifies the key before checking compatibility or allocating a session. Welcome assigns a fresh positive generation and returns the authenticated key ID. Content synchronization is required before actor admission. Actor admission sends the detached native body baseline. With account bindings configured, the listener uses the operator-mapped username and slot zero. The server waits for a new character's ordinary player creation receipt before publishing active admission. Restored bodies use the existing relational profile and its stable identity.

The [golden Hello frame](../src/test/resources/companion/hello-v11.hex) uses the reference Windows build and a synthetic key. The codec unit test checks the exact bytes. The packaged server fixture authenticates through one-way TLS termination using freshly generated keys.

The first ActorAcquire after content validation fixes the control mode for that session generation. A different mode on a subsequent request closes the session. The engine sends mode 1 only when it will run the A-Life gameplay scheduler. On admission, the server skips its recurring NPC activity and custom physiology updates for that body, whether the companion has a player account or uses an account-free fixture. The server continues to validate movement, handle native damage and maintain presentation and persistence. Use the updated server agent with the updated A-Life engine. Older agents accept only the empty request and reject A-Life acquisition before spawning a body.

## A-Life observations

An A-Life engine uses message 30 (`ObserveExchange`) in place of the regular zombie exchange. It sends the same zombie movement report. Message 31 (`ObserveResult`) echoes the request, sequence and lease generation through the existing frame header. Its payload is an observation version byte (4), a presence byte (0 unavailable, 1 present), the snapshot when present, and the ordinary complete zombie result, including its actor ID. Legacy gameplay clients retain the original zombie exchange. Deploy the matching v11 engine and agent for facing and named follow. Observation decoding still supports versions 1–3 with facing unavailable. Protocol v10 peers are rejected before actor admission.

| Snapshot field | Encoding |
| --- | --- |
| Position | Three floats in x/y/z order, in tiles |
| Health and endurance | Two normalized floats in the 0–1 range |
| Direction | One float in radians, read from the server IsoPlayer forward direction |
| Condition and gait | Bits 0–2 are alive, asleep and on floor. Bit 4 is complete contact coverage. Bits 5–7 encode idle (0), walk (1), run (2), sprint (3) or sneak (4). Version 1 uses bit 3 for walking. |
| Wounds | Counts of wounded and bleeding body parts, each an unsigned byte |
| Contacts | Unsigned byte count up to 16, followed by contacts in nearest-first order |

A contact contains a kind byte, a signed 16-bit online ID, a signed 32-bit native instance ID, three position floats, one facing angle in radians and one boolean indicating that the server zombie targets this actor. Kinds are 0 player, 1 server zombie, 2 ordinary-client zombie, 3 this lease's zombie and 4 another companion lease's zombie. In version 3, a player contact adds the server username as modified UTF with at most 68 UTF-16 code units. The server scans the streamed same-floor area out to five tiles and applies native line-of-sight checks. Contact identity combines entity type, online ID and native instance ID. Follow resolves the operator's requested username from those observations. Zombie grants continue to control simulation.

The native session owner applies replies for its current actor and generation. The Lua bridge supplies the generation as a string and observation age in milliseconds, measured from sending the request to account for time spent waiting on the server. It treats observations aged 1,250 ms or more and absent snapshots as unavailable. A fresh, complete empty result clears the visible threat. Incomplete coverage with no visible zombie does not start a new decision. Movement cancellation discards the superseded deferred sample and waits for the stationary confirmation before publishing replacement route movement.

## A-Life movement gaits

A-Life uses the native running, sprinting and sneaking flags in the existing `ActorMovement` packet. The speed caps in tiles per second are 2.5 for walk, 4.5 for run, 6.5 for sprint and 1.5 for sneak. The server checks the gait, native endurance for run and sprint, elapsed movement credit, the 0.75-tile sample bound, adjacency and collision. Accepted gait feeds the native observer packets and the observation reply. Pace changes confirm a stop before publishing motion at the new pace. Stationary facing uses the existing movement request with unchanged coordinates, zero speed and the requested native direction. The engine waits for the server observation before requesting another recovery turn. At the zombie contact boundary (2.5 tiles), a valid final delegated approach step is committed and the grant retired. The server NPC encounter controller assumes attack authority. The headless client pauses the replica at that boundary pending revocation.

## A-Life route actions

Message 32 (`ActorAction`) carries a positive signed 64-bit operation ID, a kind byte (1 open door), and the existing `ActorDoor` request with open set to true. Message 33 (`ActorActionResult`) echoes the operation ID, then a status byte (0 failed, 1 completed). Completion includes the same native 28-byte door state as `ActorDoorResult`. The frame still binds the request and result to the active generation. The legacy door probe uses messages 24 and 25.

The headless actuator queues the door operation once the server confirms its stationary approach. A-Life's movement ledger remains active while the door operation runs. The server validates the same actor, streamed square, door identity, adjacency, obstruction and native opening rules as the door probe. The client applies the confirmed state and crosses only once native collision permits the edge.

Operation IDs increase within a lease. Replaying the latest identical operation returns its original result. Older or conflicting operations fail without a second execution. A local cancellation removes a queued request. Once dispatched, the server may complete the request, and a late confirmation updates the local door view without resuming the cancelled route. Transport loss retires the lease and its operation history. The engine and server agent must both support this exchange.

## Content synchronization

The native server startup hook captures the effective `ZomboidFileSystem.getModIDs()` order, selected common and version directories, and the native server Lua, script and animation checksums. A dedicated worker packages the selected trees into an immutable ZIP snapshot. `order.bin` contains a signed 32-bit mod count followed by pairs of modified UTF strings (mod ID and selected version directory name). Each mod's files are stored under `mods/<zero-based-order>/common/` and `mods/<zero-based-order>/<selected-version>/` with deterministic entry ordering and timestamps. The SHA-256 of the entire ZIP identifies the manifest and all its contents. The snapshot is shared by sessions until server restart; changes to deployed content require a restart to publish a new snapshot and reload the native registries.

The host downloads only the offered digest and verifies its length and SHA-256 before atomically installing it in the content cache. Cached artifacts are verified again before reuse. Extraction uses a fresh staging directory, rejects escaping, duplicate and invalid paths, and bounds archive size (32 GiB), extracted bytes (64 GiB) and entry count (1,000,000). The existing native mod catalog must reproduce the exact server order and selected versions. The archive is extracted directly into an isolated native mod cache. The existing headless content initializer loads the native scripts, shared Lua and CPU animation resources, and computes native checksums. The server compares all three against its recorded values. Actor acquisition closes a session without an accepted content proof. An authenticated `connect` probe may omit content initialization. The `validate-content` command completes content validation and closes without acquiring an actor.

The host retains incomplete downloads in a digest-specific `.part` file. A new connection authenticates normally, reads the offered digest and resumes at the last complete 1 MiB block, truncating an incomplete last block. A completed partial must still match the offered length and SHA-256 before atomic publication. If a resumed prefix is corrupt, the host removes the invalid partial and retries the download once. Per-digest file locks serialize cache mutations across local processes. Wire fields and server timeouts are unchanged.

The host maintains heartbeats during local archive creation, cache-lock waits, block writes, verification, extraction and native loading. The connection owner waits for disk work on the native owner in two-second intervals and performs correlated PING/PONG exchanges when that work remains outstanding. Transfers use one bounded block and one request in flight. Event-file logging uses a separate bounded writer queue so a slow cache drive does not block the connection. Console logging is preserved; an overflowing file queue reports dropped records when disk writing resumes. Server control requests are limited to 256 bytes for Hello, 80 bytes for content fetch and chunk queries, 1024 bytes for proof, two bytes for world bootstrap and world time, 30 bytes for movement, and zero for empty control messages. An archive is removed when the companion service stops; the client cache retains verified content by digest. Native writable caches are separate from the archive. The engine releases its staged mod tree on session close and retains native diagnostic logs.

The isolated `CompanionServerIT#interruptedContentResumesAndKeepsHeartbeatDuringCacheWait` fixture interrupts the second content fetch, confirms that the first block remains on disk, holds the restarted client's cache lock for more than the 15-second server idle deadline, verifies heartbeat exchanges and resumed validation, verifies a warm cache hit, and exercises rejection and fresh retry of a corrupted prefix. `CompanionContentTest` covers corrupt artifacts, torn blocks, concurrent same-digest writers and unsafe extraction paths. `CompanionEventLogTest` verifies that blocked event-file writes do not block the producer.

Validation on Windows against the original 42.23.0 non-Steam dedicated-server fixture passed on 2026-12-23. Maven reported 31 unit tests and one focused server integration test (138.1 seconds), with zero failures, errors or skips. The restarted client recorded eight acknowledged heartbeats before resuming at offset 1,048,576 of 1,057,974 bytes. The server accepted the resumed, warm and corrupt-prefix retried content proofs and closed all three sessions cleanly. Evidence is in `target/server-bridge-integration/non-steam-5294793823050909589/` and the associated Failsafe report. The fixture validates interruption and retry semantics with a multi-block archive; it does not benchmark the production multi-GiB snapshot.

## Actor-bound world view (M3)

After content validation and actor admission, the host requests `WorldBootstrap`. The native server owner captures the same world setting fields written by `ConnectionDetails` (spawn, public options, sandbox, time, erosion, initial global objects, reset ID, berries and world dictionary) as well as a native save of the leased player profile. The client reuses `WorldBootstrap` to initialize the native tile registries and world dictionary, and `WorldStream` to construct an `IsoCell`. The saved player is restored through the existing actor initialization path after the view has been integrated. Content initialization, Lua events, chunk integration and actor restoration run on one native engine owner thread.

The configured view is 13 by 13 native chunks (104 by 104 tiles), initially centered on the actor's admitted chunk. The server retains the native cells covering this window while the lease and view remain active. An authenticated session can request chunks only inside that actor-bound window. Each request captures the native `IsoChunk.Save` bytes and `IsoChunk.saveObjectState` bytes on the server owner thread, bounded to one requested capture per tick across active leases. Hashing and compression run on the socket worker. The checksum is SHA-256 of a big-endian 32-bit uncompressed chunk length, the uncompressed native chunk and native object-state bytes. The engine validates it before applying a replacement chunk and verifies object-state indexes and class hashes against the reconstructed square. The native chunk header is also validated by the existing decoder.

The client continually sweeps the view, requesting each position with its last applied digest. Equal digests receive an unchanged response; changed chunks receive a complete new native baseline. Unknown/loading positions are retried on subsequent sweeps. The engine permits explicit missing outer chunks and requires the center chunk for a usable view. It recreates changed chunks using the same native chunk integration and cache lifecycle as initial streaming, reconnects the local player to its square and refreshes the native game clock after complete sweeps. `WORLD_READY` reports reconstructed native chunks, floors, walls and doors; `LOCAL_ACTOR_READY` reports the restored player. `WORLD_SYNCED` reports successful sweeps and the changed chunk count. Session generation and actor ID bind requests to one lease. A changed lease, invalid snapshot or expired synchronization deadline releases the local view.

M3 provides a rolling, eventually synchronized chunk and object view. Each sweep captures the 169 positions at successive server ticks. Complete sweep latency depends on native server ticks, network round trips and decode cost. Mobile view recentering, authority grants and live global object system deltas are subsequent capabilities. Content transfers still use 1 MiB blocks; world chunk bodies are bounded to 8 MiB expanded plus a 64 KiB native object baseline, with the frame bound allowing zlib overhead.

## Authoritative movement (M4.2b)

`ActorMovement` has a fixed 30-byte payload. The actor online ID replaces the connection-local player slot used in the native `PlayerPacket`. The native `Prediction` layout is type (byte), x/y/z, direction, moveDirection and speed (six floats), and distance (byte, native units of one eighth of a tile). Type 0 requires distance zero and permits a moving or stationary speed. Type 1 requires positive speed and distance 1–10. All floats must be finite and speed nonnegative. The remaining short contains native player flags. The server will derive accepted movement and presentation flags from the authorized operation and authoritative actor state.

`ActorMovementResult` has a fixed 15-byte payload. Accepted reports the committed position. Corrected reports the authoritative position to which the host must reconcile. The frame's generation and request/sequence identify the lease exchange and correlate the response. Invalid lease ownership and malformed requests follow the existing session rejection/closure rules.

The listener hands one detached movement request to the simulation owner, which checks lease identity, bootstrapped content, the current streamed window, a bounded elapsed-time walking budget and native same-floor collision and occupancy before committing the step. It publishes the authoritative actor using the existing native NPC movement presentation. The host advances the shared native stride on its 50 ms simulation clock. It has one in-flight movement and one replaceable straight-leg sample, with local position bounded to 0.65 tiles beyond the last accepted position. Exact corners and the final stop are retained until acknowledged. Chunk and zombie requests alternate between movement opportunities. The server accepts at most 2.5 tiles/second with a 0.75-tile credit cap, checks the submitted prediction in eighth-tile increments against loaded floor and collision, and broadcasts only the validated prediction. Native observer packets are published on accepted movement rather than replaying the same moving snapshot on the NPC brain tick. An actor without a movement update for 750 ms publishes a stationary authoritative snapshot. A correction restores the local actor's position and square membership on the native owner thread, stops the active route, and leaves the session streaming. Both repositories test the [golden movement frames](../src/test/resources/companion/movement-v11.hex) against their codecs and the original game's `Prediction` serialization.

The 13-by-13 window starts at admission. When the committed position crosses an 8-by-8 chunk boundary, the server updates its chunk bounds and map relevance before replying. The host uses the authoritative position in that reply to recenter before its next chunk query. It drops the trailing edge, retains overlapping native chunks and digests, and requests the leading edge with the existing chunk messages.

## Authoritative door actions (M4.4)

The host runs the native `ISOpenCloseDoor` timed action with custom remote synchronization and sends one door request after the local perform phase. The server owner resolves the object slot and expected sprite in a streamed chunk. It checks the leased actor's adjacency, door state, and native obstruction and opening rules before invoking `IsoDoor.ToggleDoor`. The native toggle updates collision and sends the existing observer packet. The reply carries the exact native state committed by the server. The host applies it through the existing object update path before crossing or confirming closure. A rejected action stops the current workflow. The supported targets are ordinary single-panel doors.

## Delegated zombie movement (M5)

| Code | Kind | Direction | Payload, in order |
| ---: | --- | --- | --- |
| 26 | ZombieExchange | Host to server | Actor ID (short), report count (unsigned byte), then up to 16 entries. Each entry contains zombie ID (short), grant generation (long), x/y/z and facing in radians (four floats). |
| 27 | ZombieResult | Server to host | Actor ID (short), grant count (unsigned byte), then up to 16 entries. Each entry contains zombie ID (short), grant generation (long), snapshot length (int), and up to 512 bytes of native `ZombiePacket`. |

Each result is the complete grant list for the actor. An omitted ID revokes authority. A verified server-native NPC combat encounter, corpse-drag acquisition or explicit vanilla owner transfer invalidates the companion grant before the new controller commits. A delayed report for the old generation is ignored. Native encounter and native handoff subjects remain ineligible for companion grants. A new or corrected grant sends a fresh native baseline and generation. An empty baseline acknowledges the submitted movement for the same generation. A host with a missing replica omits its report and receives a fresh baseline if the grant is still eligible. Requests require authenticated content, an admitted actor, and its bootstrapped world. This exchange shares the actor and world scheduler with movement, door, chunk and clock requests.

If the zombie owner request is still queued after 7.5 seconds, the listener cancels the pending work and returns a complete empty grant list for the admitted actor. The host continues the session and expires its delegated replicas independently. The server owner prunes expired grants and ignores cancelled queued requests. A slow exchange is logged with its request sequence. No wire layout changes are required.

The host runs the original client zombie simulation at 50 ms intervals and exchanges reports approximately every 200 ms. It drops replicas after a one-second response gap or when their local chunk is removed or replaced. The server expires grants after 1.25 seconds, revokes on disconnect, and re-evaluates the ordinary-player authority rules on the owner thread. Ordinary clients retain their existing native owners and can take over when they become relevant. Eligibility also excludes zombies with a server NPC encounter or corpse-drag owner. The server limits grants to 16 per actor and 64 per world.

The server accepts same-floor position and facing under elapsed-time speed, collision, actor-distance and streamed-chunk limits. The server owns all hit, health, death, target, and world-object state. Companion zombie movement stays outside the bot's contact range. Native client Lua receives the original zombie callbacks and the companion publishes `OnPlayerMove`, `OnPlayerUpdate`, and `OnTick` on its native owner. The explicit Lua command channel below runs on the same simulation owners.

## Mod commands

| Code | Kind | Direction | Payload, in order |
| ---: | --- | --- | --- |
| 28 | ModCommand | Host to server | Actor ID (short), module, command, and payload (modified UTF). Names contain 1–48 ASCII letters, digits, hyphens or underscores. The payload has at most 256 Java characters. |
| 29 | ModResult | Server to host | Status (byte, 0 rejected or 1 accepted), then the result string (modified UTF, at most 256 characters, empty on rejection). |

A server mod explicitly exports functions under `ApocBRCompanionCommands[module][command]`. Each function receives the server's leased `IsoPlayer` and the supplied string. Returning a string succeeds. Unknown routes, handler errors, and other return values reject the command. The game owner dispatches at most one world, movement, zombie or mod request per server tick through the existing round-robin session scheduler. The host runs client Lua on its world owner and exposes `ApocBRCompanionSendCommand(module, command, payload)`, which returns whether the single outstanding slot accepted the request. The correlated reply triggers `OnServerCommand(module, command, {accepted, payload})`. Disconnects discard outstanding replies. Retries require a new client request. Handlers that need retry-safe mutations must implement their own idempotency contract. The headless host executes shared Lua, so use a shared script with an `isClient()` guard for headless-compatible client callbacks.

## Lifecycle and bounds

The listener opens after the native `GameServer.startServer()` call succeeds. Up to 32 distinct configured keys each allow one active session. The accepted socket limit and requested backlog equal the configured key count plus four. Each peer processes one bounded control frame at a time. The loopback listener enforces a 10-second negotiation deadline, including partial frames. The ingress separately bounds the TLS handshake. Authorized hosts ping every five seconds. The listener closes the peer after 15 seconds without a valid exchange. The engine bounds connection, negotiation, and control exchanges independently of application activity.

An orderly close releases the registered session before acknowledgement. A lost transport releases the session as its worker exits. The next owner-thread update disposes the expired body's presentation. The adapter processes leases before `ServerMap.postupdate()` so it can retain the body's native server cell. It uses the existing NPC runtime for native presentation and removes bodies on the native owner-thread exit path. The socket workers exchange detached snapshots and never hold a native actor reference.

## Native capability ledger

These entries describe the reference original archive, Project Zomboid 42.23.0, Steam build 27379912, Windows amd64, SHA-256 `88987df1947615122ef2e565f16ea61ad8c090e32107efed7511416ca45e436f`. Future adapters need their own owner-thread and byte-level fixtures before enablement. For variable native payloads the table identifies the relevant wire boundaries.

| Capability | Reference boundary and wire considerations | Ownership, validation and evidence |
| --- | --- | --- |
| Startup and shutdown | `GameServer.startServer()` creates the native UDP engine in the initialized Steam mode. `ServerMap.QueuedQuit()` saves, shuts down UDP, and then shuts down Steam. | Companion startup reads native mode on the startup thread, and the quit hook stops detached workers at method entry. `CompanionServerIT` observes both original-class hooks through the packaged agent. |
| Ordinary login and content | `LoginPacket.processServer` checks the native Steam connection identity. `ConnectionDetails.write` adds a short Workshop item count and 16 bytes per item in Steam mode before the variable mod list. | Original native login uses RakNet. Companion authentication uses Hello and Welcome. M2 captures the active mod registry and requires all three native checksums to match before actor admission. |
| Profile and presentation | `GameServer.sendPlayerConnected` publishes a companion through the existing server NPC viewer adapter. `ConnectedPacket` writes the 8-byte Steam ID in Steam mode. `PlayerTimeoutPacket` carries the 2-byte presentation ID on removal. | Companions use Steam ID zero and the actor-reserved ID pool. They occupy no UDP slot or Steam account. Bound usernames use the ordinary relational player profile with a separate observer presentation ID. |
| Chunk and object view | `PlayerDownloadServer.update` and its worker serve native chunk requests and `GameServer` applies connection relevance for chunk object state. The NPC engine's `ChunkTransfer` and `ChunkObjectBaseline` cover native decode boundaries. | M3 captures native chunks and object state on the server owner, verifies digests and refreshes changed chunks within the leased actor view. `ChunkTransferTest` and `ChunkObjectBaselineTest` exercise existing client codecs. |
| Movement and door operation | `PlayerPacket` and the native object state path remain connection and relevance sensitive. The engine currently uses `WalkingSession` and the original door timed action. | M4 needs explicit lease, live-view, movement, target reachability and revision checks on the server owner, followed by native observer replication. The vanilla fixture exercises the existing path. |
| Zombie ownership | `NetworkZombieManager` and `NetworkZombiePacker` use native connection authority. The engine currently runs delegated entities through `CoexistenceSession`. | M5 uses an owner-thread grant registry and reuses native zombie snapshots and client simulation. Codec and hook checks cover packaging. Live ordinary-player handoff remains a runtime acceptance scenario. |

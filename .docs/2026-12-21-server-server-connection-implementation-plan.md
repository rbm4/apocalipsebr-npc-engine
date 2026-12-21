# Server-to-server NPC connection implementation plan

December 21, 2026 · Proposed implementation plan

## Objective and milestone order

Enable the headless NPC engine on a Linux VPS to connect to the ApocalipseBR dedicated server through an authenticated server-to-server endpoint. The production server continues running its Steam-enabled game listener for ordinary players. The NPC host reconstructs a streamed view of that authoritative world, executes local actor behavior and explicitly delegated zombie simulation, and exchanges validated gameplay updates through the new endpoint.

This plan extends [the headless client design, section 15](../2026-12-15-headless-bot-client-design.md#15-steam-and-non-steam-connection-feasibility) and [section 20](../2026-12-15-headless-bot-client-design.md#20-future-cross-steam-integration-authenticated-bot-host), as well as the [engine completion roadmap](2026-12-15-engine-completion-roadmap.md). Prioritize production connectivity and content synchronization before container, equipment and additional mod actions.

The first deliverable is a real authenticated connection from a packaged NPC engine to a dedicated server running the patched runtime, with negotiated protocol and game versions, a server-owned content manifest identity and deterministic disconnect. A subsequently admitted bot must use the same local simulation model already exercised in the non-Steam client.

New modules, settings, messages and test profiles described below are proposed implementation targets.

## 1. Starting point and build compatibility

| Repository | Current capability | Relevant source |
| --- | --- | --- |
| `apocalipsebr-npc-engine` | Non-Steam RakNet transport, vanilla account admission, profile restoration, mod metadata and checksums | [RakNetTransport](../src/main/java/cloud/apocalipse/pz/npc/transport/RakNetTransport.java), [LoginSession](../src/main/java/cloud/apocalipse/pz/npc/session/LoginSession.java), [CharacterAdmission](../src/main/java/cloud/apocalipse/pz/npc/session/CharacterAdmission.java) |
| `apocalipsebr-npc-engine` | Persistent autonomous session, walking, native door timed actions, native chunks and door replication, delegated zombie simulation | [GameplaySession](../src/main/java/cloud/apocalipse/pz/npc/session/GameplaySession.java), [WalkingSession](../src/main/java/cloud/apocalipse/pz/npc/session/WalkingSession.java), [CoexistenceSession](../src/main/java/cloud/apocalipse/pz/npc/session/CoexistenceSession.java), [WorldStream](../src/main/java/cloud/apocalipse/pz/npc/world/WorldStream.java) |
| `apocalipsebr-zomboid-patches` | Original-game hook registration, installation verification, server-native NPC identity and presentation, zombie authority integration | [Agent architecture](../../apocalipsebr-zomboid-patches/.docs/architecture/README.md), [NPC engine guide](../../apocalipsebr-zomboid-patches/.docs/features/npc-engine.md) |
| Both | Isolated dedicated-server JVM integration harnesses | [NPC client fixture](../src/test/java/cloud/apocalipse/pz/npc/integration/VanillaServerIT.java), [Agent integration guide](../../apocalipsebr-zomboid-patches/.docs/validation/server-integration.md) |

The non-Steam client has already opened, crossed and closed a door using the original timed action, including a run with delegated zombies active. Use this as the gameplay reference scenario for the new adapter.

The installed Windows archive inspected for this plan is Project Zomboid **42.23.0**, SHA-256 `88987df1947615122ef2e565f16ea61ad8c090e32107efed7511416ca45e436f`. The native source references use its [matching Vineflower snapshot](../decompiled/vineflower-1.11.2-88987df1947615122ef2e565f16ea61ad8c090e32107efed7511416ca45e436f/zombie).

The patches repository currently declares 42.23.0-RC1 and its architecture guide records archive SHA-256 `08bcbefe2c0e1b6ef7993571593d8a8c389a0f9db0765f9d1e3a61df9bf49ee9`. Its NPC guide also contains earlier 42.22.2 evidence. Rebuild and verify its active hooks against the selected installed archive before interpreting cross-repository results. Record the actual game version, Steam build ID when available, platform, Java version, game JAR digest, bot artifact digest and agent artifact digest. Same-runtime fixtures should use the same original archive in both processes. A production combination with platform-specific archives needs an explicitly verified compatibility pair.

## 2. Topology and ownership

```mermaid
flowchart LR
    Player[Ordinary Steam client] <-->|Vanilla Steam and RakNet| Native[Native game listener]
    Host[NPC engine on Linux VPS] <-->|Authenticated host protocol| Bridge[NPC host listener]
    Host <-->|Authorized content transfers| Content[Server content service]
    subgraph Server[Patched dedicated server - Steam enabled]
        Native <--> World[Authoritative world]
        Bridge <--> Adapters[Native actor and world adapters]
        Adapters <--> World
        Content --> Mods[Resolved loaded mod registry]
    end
    Host --> Cache[Verified content cache]
    Host --> Sim[Local streamed world and simulation]
```

The new listener is a server-side agent feature with its own host authenticator, protocol, limits, sessions and shutdown. Ordinary players continue using the existing Steam listener and its authorization and packet serialization.

The server owns actor identity, physical existence, persistence, relevant-area selection, accepted positions, inventory and shared world mutations. The remote host owns its policy, local prediction, native objects reconstructed from baselines, and simulation of entities with explicit delegated authority. Each side owns its own JVM's live Java and Lua references. Protocol messages and cross-thread work contain immutable data or bounded owned byte buffers.

Start with one host session, one bot and one subscribed world. Native client singleton state makes one bot per process a valid initial deployment. Multiplexing and shared world-cache references require separate verification before increasing density.

## 3. Native Steam boundaries and packet contracts

The following transport and wire changes were verified from the selected game archive. Extend this audit as each gameplay capability is integrated. Each proposed adapter still requires a test of its selected native call and owner-thread context. Source paths in this table are relative to the decompiled `zombie/` directory identified in section 1.

| Native boundary | Steam-specific behavior or wire difference | Companion implementation and evidence |
| --- | --- | --- |
| `core/znet/SteamUtils.java`, initialization, and `core/raknet/UdpEngine.java:56` | Steam mode selects native libraries and initializes the peer with that mode. The server uses a global mode. | Bind the independent agent listener and prove it is usable alongside the native Steam peer. Keep native game initialization in the configured server mode. |
| `network/packets/connection/LoginPacket.java:122`, `processServer` | Obtains Steam identity through native transport. Steam mode rejects missing Steam sessions before ordinary admission. | Authenticate the configured NPC host through its own protocol and authorization. Native player admission continues through its existing checks. |
| `network/ConnectionDetails.java:25–32,72–81`, `write` | After server details and map, Steam mode writes a short Workshop count followed by pairs of long Workshop ID and timestamp. Then both modes write an int mod count and UTF mod ID, Workshop ID and name tuples. A separate Steam co-op flag governs optional host details. | Define explicit versioned companion server/content fields. Preserve reusable world payloads with identified codecs. The current non-Steam decoder expects the mod count immediately after the map, so a Steam payload would misalign it. |
| `network/packets/connection/LoadPlayerProfilePacket.java:168–180` | Steam co-op uses a distinct identity for profile lookup. Dedicated non-co-op profile loading uses account identity. | Select a stable bot persistence key and profile format. Restore through an owned actor/profile service with an authenticated lease. Verify create/rejoin and save ownership. |
| `network/packets/character/CreatePlayerPacket.java:291`, `network/GameServer.java:2707–2780`, `receivePlayerConnect` | Creation assigns Steam ID from the connection. Admission checks Steam identity and Lua checksum, allocates connection-local slots, registers maps and calls `SteamGameServer.BUpdateUserData` and player-list publication. | Create an authoritative actor after lease and content checks. Define native registration, identity, role, persistence and publication with independent actor leases. Audit Steam listing and cleanup call sites before registration. |
| `network/packets/connection/ConnectedPacket.java:151,274` (wire `ConnectedPlayer`) | Steam mode inserts a long Steam ID before safety, cheats, role and extra player information. The native reader expects that field in Steam mode. | Use an explicit actor baseline for the NPC host. Emit correctly formatted native presentation packets to ordinary observers. Determine and test the native representation of an NPC without a Steam user. |
| `network/packets/service/ScoreboardUpdatePacket.java:46,65,110` | Each entry contains username, display name, optional long Steam ID, then short ping. The server builds entries from fully connected UDP peers subject to capabilities and visibility settings. | Provide a scoped actor list if bot policy needs it. Decide ordinary scoreboard visibility for remote bots explicitly and verify subsequent entry alignment, permissions, late joins and removal. Preserve native visibility rules. |
| `network/IConnection.java`, `network/PacketTypes.java:763`, `onServerPacket` | Some game APIs accept IConnection; dispatch and many handlers concretely require UdpConnection, player slots, relevance, rates, validator and authorization. The interface has permissive defaults such as `isChecksumDone()`. | Audit reusable service methods and codecs separately from dispatch. Every companion operation explicitly enforces lease ownership, content readiness, relevance, authorization and validation before invoking native services. |

The current client-side [NativeConnection](../src/main/java/cloud/apocalipse/pz/npc/transport/NativeConnection.java) adapts native client sends to RakNet. It provides evidence about reachable client-side serialization. Server admission and ownership need their own verified mapping.

Maintain a capability ledger for profile, chunk streaming, object updates, movement, door interaction and zombie delegation. For each entry record the game fingerprint, native class/method, wire fields and size, Steam conditions, actor lookup, validation, game-thread owner, authoritative mutation/reply and test ID. Distinguish a reusable codec from the handler consuming it. The companion will accept defined protocol message types with explicit handlers.

## 4. Protocol and connection design

### Transport selection

Use a dedicated, configurable TLS-protected TCP listener as the initial candidate. The JDK provides this transport, it can be tested on Windows and Linux, and it avoids initializing a second game-native peer. Use reliable framing for handshake, lifecycle, baselines and actions. Investigate alternative delivery channels for replaceable movement and zombie updates after measuring latency, throughput and slow-peer behavior.

Define a fixed-size frame header with version, message kind, payload length, session generation, request correlation ID and sequence number when applicable. Verify bounds before allocating memory. Specify encoding, endian convention, maximum control-frame size and bounded fragmentation for large baselines before implementation. Use per-host bounded queues by item count and bytes. Coalesce replaceable snapshots by actor/entity and sequence. Preserve reliable event ordering for baselines, authority and confirmed action results. Resynchronize or close slow hosts when resource limits are exceeded.

Use a separate authorized bulk transfer channel so mod archives cannot stall host liveness or gameplay messages. Native serialized payloads may appear as opaque bytes within explicitly versioned, bounded companion messages.

### Authentication and lifecycle

Configure the endpoint through the agent configuration. Bind to loopback and a test-selected port for fixtures. Production uses an encrypted connection on the intended service interface. Mutual TLS with per-host certificate identities is the proposed first authenticator. Map each host principal to authorized bot keys, active-actor limits and content/operation scopes. Test certificate provisioning, expiry, rotation and rejection in the isolated fixture.

Use a fresh session identifier and generation bound to the authenticated transport. Establish handshake and heartbeat/idle deadlines (five-second heartbeat and fifteen-second liveness limit are provisional values to exercise and tune). Reject stale generations, enforce sequence freshness, correlate command results and publish readiness only after the relevant checks.

```mermaid
sequenceDiagram
    participant H as NPC host
    participant A as Companion listener
    participant S as Server simulation owner
    H->>A: TLS host authentication
    H->>A: Hello (protocol, runtime fingerprints)
    A-->>H: Welcome (session generation, limits, manifest identity)
    H->>A: Request content manifest
    A-->>H: Resolved build and mod manifest
    H->>A: Request missing content by digest
    A-->>H: Content resources
    H->>H: Verify files and load native content
    H->>A: ContentReady (manifest identity, native checksums)
    A->>S: Validate content and request bot lease
    S-->>H: Actor baseline and lease
    H->>S: Subscribe to actor view
    S-->>H: Chunk and object baselines
    H->>S: Baseline applied
    S-->>H: View live / permitted authority grants
```

| State machine | Proposed progression |
| --- | --- |
| Host | DISCONNECTED → CONNECTING → AUTHENTICATING → NEGOTIATING → AUTHORIZED → DRAINING → CLOSED |
| Content | REQUIRED → DOWNLOADING → VERIFIED → NATIVE_LOADED → ACCEPTED or REJECTED |
| Actor lease | UNASSIGNED → ASSIGNED → RESTORING → ACTIVE → REVOKED or RETIRED |
| View | REQUESTED → BASELINING → LIVE → RESYNC_REQUIRED → RELEASED |
| Delegated entity | REMOTE → GRANTED → BASELINE_READY → SIMULATING → REVOKED |

Host authorization grants access only to permitted operations. Actor commands require an active lease and matching live view. Loss of the session invalidates pending requests, subscriptions, actors and delegated ownership according to the cleanup policy.

### Initial application messages

Names are descriptive proposals. Assign explicit type codes and versioned fields in the wire specification.

| Message family | Initial fields and semantics |
| --- | --- |
| `Hello` / `Welcome` / `Reject` | Supported versions, game version/archive fingerprint, negotiated format, generation, capabilities and limits, manifest identity, structured reason codes |
| `Ping` / `Pong` / `Close` | Correlation, liveness and orderly session closure |
| `ContentManifest` / `ContentFetch` / `ContentReady` | Immutable manifest identity, digest-addressed permitted resources, acquired content version, native checksum values and readiness result |
| `ActorAcquire` / `ActorBaseline` / `ActorRelease` | Authorized stable bot key, lease token, native online presentation ID, profile version, position, health, equipment, profile data and content generation |
| `ViewSubscribe` / `ChunkBaseline` / `ObjectDelta` / `ViewLive` | Subscription ID/generation, chunk coordinates, object identities/revisions, baseline and delta sequences, completion acknowledgment |
| `ActorMovement` / `ActorCorrection` | Lease, actor ID, view generation, sequence, native-compatible movement fields and authoritative correction |
| `ActionRequest` / `ActionResult` | Command ID, lease, target identity, expected baseline, supported action, accepted/rejected/uncertain/confirmed outcome |
| `AuthorityGrant` / `ZombieBaseline` / `ZombieUpdate` / `AuthorityRevoke` | Entity ID, exclusive grant generation, actor/view identity, simulation baseline and owner-validated updates |

The first connection milestone needs only hello, welcome/reject, liveness, close and manifest request/response metadata. Later messages enter with their capability fixtures.

## 5. Mod synchronization

Use the actual loaded mod registry as the source of the host manifest. The vanilla server installs Workshop items at startup, resolves server mod IDs and invokes ZomboidFileSystem.loadMods. Inspect GameServer.doMinimumInit, ServerMods, WorkshopItems, ZomboidFileSystem.getModIDs/getModDir and ChooseGameInfo.Mod to derive the effective order and selected directories.

The immutable manifest should contain:

- Game version, archive fingerprint, resolved load order and content generation.
- Each mod ID, name, Workshop ID and installed timestamp when known, local provenance, dependencies and selected Build 42 version directory.
- Digest, size and normalized relative path of distributable resources from the selected common and versioned trees, including locally modified content and files used in native checksums.
- A digest identifying the manifest and permitted artifacts. Changes produce a new generation; active sessions must avoid mixing generations.

Capture detached paths and generation on the server owner, then package and hash immutable snapshots off-thread. Detect changes during capture and republish. Serve only resources in the authorized manifest. Enforce extraction limits, relative-path checks, digest verification and atomic installation. Cache verified artifacts by digest across bot processes and keep their writable native caches separate.

Reuse [ModCatalog](../src/main/java/cloud/apocalipse/pz/npc/content/ModCatalog.java) and [HeadlessContent](../src/main/java/cloud/apocalipse/pz/npc/content/HeadlessContent.java) for dependency resolution, native filesystem staging, registry/definition loading and checksum calculation. Add a server-backed content provider in companion mode and preserve the local directory provider for vanilla fixtures.

Compare the host's loaded order, manifest generation, native Lua/scripts/animation checksum values against active server values. Trace `ChecksumPacket`, the Lua checksum manager, ScriptManager and animation registries to establish the exact comparison. Manifest hashes establish downloaded bytes; native checksums establish content interpreted by the game. Preserve client/server/shared Lua checksum contributions. Continue restricted headless script execution until each gameplay action has a tested compatibility record.

If content changes, reject admission with a structured stale-manifest or content-mismatch result. Synchronization may take minutes, so use independent transfer deadlines and heartbeat handling.

# Server-to-server NPC connection implementation plan

December 21, 2026 · Proposed implementation plan

## Objective and milestone order

Enable the headless NPC engine on a Linux VPS to connect to the ApocalipseBR dedicated server through an authenticated server-to-server endpoint. The production server continues running its Steam-enabled game listener for ordinary players. The NPC host reconstructs a streamed view of that authoritative world, executes local actor behavior and explicitly delegated zombie simulation, and exchanges validated gameplay updates through the new endpoint.

This plan extends [the headless client design, section 15](../2026-12-15-headless-bot-client-design.md#15-steam-and-non-steam-connection-feasibility) and [section 20](../2026-12-15-headless-bot-client-design.md#20-future-cross-steam-integration-authenticated-bot-host), as well as the [engine completion roadmap](2026-12-15-engine-completion-roadmap.md). Prioritize production connectivity and content synchronization before container, equipment and additional mod actions.

The first deliverable is a real authenticated connection from a packaged NPC engine to a dedicated server running the patched runtime, with negotiated protocol and game versions, explicit content readiness and deterministic disconnect. A subsequently admitted bot must use the same local simulation model already exercised in the non-Steam client.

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
    A->>S: Validate content
    S-->>H: Content accepted
    H->>A: ActorAcquire
    A->>S: Request authorized bot lease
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

The first connection milestone needs only hello, welcome/reject, liveness, close and content capability/readiness metadata. The welcome may report content synchronization as unavailable until M2. Include a manifest identity once a real immutable manifest exists. Later messages enter with their capability fixtures.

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

## 6. Work breakdown by repository

### Server agent — apocalipsebr-zomboid-patches

Create a new agent feature namespace, proposed `cloud.apocalipse.pz.agent.features.npchost`, owning the companion endpoint. Build and package it with the existing shared agent pipeline. The existing server-owned NPC module provides relevant native implementation examples and retains separate simulation ownership.

| Work item | Implementation locations and expectations |
| --- | --- |
| Register module | [AgentModules.java](../../apocalipsebr-zomboid-patches/src/main/java/cloud/apocalipse/pz/agent/AgentModules.java), [AgentConfiguration.java](../../apocalipsebr-zomboid-patches/src/main/java/cloud/apocalipse/pz/agent/config/AgentConfiguration.java), resource configuration, new module. Explicit feature enablement, disabled reason, config validation and required hook checks. Default disabled until accepted. |
| Lifecycle and listener | Follow agent lifecycle and [NpcServerLoopVisitor](../../apocalipsebr-zomboid-patches/src/main/java/cloud/apocalipse/pz/agent/features/npc/NpcServerLoopVisitor.java) owner-thread pattern. Start when the dedicated runtime and world are ready. Socket workers perform I/O, authentication and framing. The server simulation owner drains bounded accepted-command queues. Stop admission first, release native resources on the owner at world replacement and quit, then join workers and close the endpoint. |
| Protocol and registry | Implement versioned messages, limits, session generations, host authorization, actor leases and capability dispatch. Accept protocol messages with explicit handler registration and validation. |
| Mod content service | Snapshot the effective mod registry, publish hashes/manifests and serve permitted resources through authenticated bulk requests. Record server content readiness and native checksum comparison. |
| Actor and interest adapters | Inspect [ServerHumanFactory](../../apocalipsebr-zomboid-patches/src/main/java/cloud/apocalipse/pz/agent/features/npc/ServerHumanFactory.java), [NpcActorRuntime](../../apocalipsebr-zomboid-patches/src/main/java/cloud/apocalipse/pz/agent/features/npc/NpcActorRuntime.java), [ServerHumanTransport](../../apocalipsebr-zomboid-patches/src/main/java/cloud/apocalipse/pz/agent/features/npc/ServerHumanTransport.java) and PlayerDataRequest hooks. Reserve a collision-free presentation ID in coordination with existing allocation policy (the documented native NPC pool is 768–1023). Keep logical bot identity separate from lease and native ID. Integrate world membership, observer relevance, profile ownership and removal with explicit owner-thread lifecycle. |
| Gameplay adapter | Map each supported companion operation to verified native services, including movement correction, exact door-object resolution, reachability, action validation and replication. Reuse native observer serialization with the server's real Steam mode and correct NPC identity metadata. |
| Zombie authority adapter | Audit NetworkZombieManager, NetworkZombiePacker and the agent's authority hooks. Maintain one authoritative owner per zombie, explicit grant/revoke and baseline, accepted movement/update rules, normal-client handoff and cleanup on loss. Preserve server-owned simulation for ungranted entities. |
| Verification | Add protocol unit and golden-frame tests, hook installation checks, behavior assertions in the isolated patched server and feature documentation in the patches repository. |

Server-native NPC registration currently constructs original IsoPlayer actors, maintains an independent presentation identity pool and publishes them with native player packets. Its ownership and membership scheme differs from ordinary connected players. Reuse relevant mechanics after tracing them for a remotely simulated actor. Each remote bot must have one simulation owner even when features from the existing server NPC module are enabled.

#### Server thread and resource ownership

The server loop hook in the existing NPC feature executes after LoginQueue.update in the active simulation branch of GameServer.main. Confirm the chosen companion tick runs in the appropriate world and shutdown boundaries for the current build. Network I/O can authenticate and validate message shape, sequence and size outside this tick. Actor lookup, authoritative validation, native mutation, lease changes, snapshot capture and observer publication occur on the server owner. Apply a bounded work/time budget per tick. Publish detached results to the I/O workers. File hashing, packaging and bulk transfer execute independently of simulation.

During disconnect, revoke grants and subscriptions, stop intake, retire or checkpoint the actor according to the selected persistence policy, remove its native presentation and retire its lease. World generation changes invalidate all associated ownership. Orderly quit must reach the owner-thread cleanup before native world teardown.

### Client — apocalipsebr-npc-engine

Add companion mode alongside the existing non-Steam mode. Preserve the testing shell and vanilla integration profile.

| Work item | Implementation locations and expectations |
| --- | --- |
| Bootstrap | Extend [ConnectionConfig](../src/main/java/cloud/apocalipse/pz/npc/bootstrap/ConnectionConfig.java) and [Main](../src/main/java/cloud/apocalipse/pz/npc/Main.java) with explicit transport selection, host endpoint and credential references. Normal engine startup initiates the selected transport automatically. Preserve ordinary account credentials and defaults for non-Steam fixture runs. |
| Protocol transport | Put TLS session connection, frame codec, correlation, heartbeat and close handling under transport/protocol packages. Workers exchange immutable messages. The session simulation thread owns native client state. |
| Session split | Keep legacy admission through LoginSession and CharacterAdmission. Add a companion session coordinator with host/content/actor/view readiness. Identify common simulation entry points and a narrow boundary for the resources and capabilities they consume. |
| Content provider | Acquire and verify manifest artifacts, maintain persistent content cache and stage selected directories for the existing native loader. Return actionable missing-resource, incompatible-build, digest and checksum errors. |
| World and actor | Reuse native chunk decoding and integration in WorldStream where payload contracts match. Restore local IsoPlayer from an explicit actor baseline. Map view/object revisions before marking world ready. Provide detached typed observations and commands. |
| Actions and movement | Keep autonomous policy and native movement/timed-action tick ownership independent of transport. Map the supported door lifecycle and movement to companion commands, with authoritative results and corrections reconciled locally. |
| Delegated zombies | Reuse the native CPU update path in CoexistenceSession after mapping its currently RakNet-coupled connection assumptions. Process grants/revocations, verify ownership generation and publish only authorized updates. |
| Recovery | Invalidate action references and views on disconnect, stop delegated ticks immediately, release local resources, reconnect with bounded backoff for recoverable failures, and restore fresh baselines before issuing further actions. |

Keep one authoritative versioned wire specification with golden byte fixtures consumed by both repositories. A future shared protocol artifact should be small, versioned, reproducibly built and free of game-native classes. Either runtime can be built independently against its original JAR. Cross-repository integration tests consume both packaged artifacts explicitly.

## 7. Patched integration testing flow

The production server runtime is the original game archive plus Byte Buddy instrumentation from the patches agent. The patches [build and launch instructions](../../apocalipsebr-zomboid-patches/README.md) and [ServerTestContext](../../apocalipsebr-zomboid-patches/src/test/java/cloud/apocalipse/pz/agent/integration/ServerTestContext.java) already implement isolated original-JAR plus `-javaagent` startup. Extend that approach for cross-project testing.

### Test lanes

| Lane | Server process | Client process | Acceptance |
| --- | --- | --- | --- |
| V — vanilla control | Original JAR, `-Dzomboid.steam=0 -nosteam`, agent absent | Existing non-Steam engine | Retain working login, content validation, door workflow, walking, zombie handoff and death scenarios. |
| P — patched non-Steam | Same matched original JAR plus agent, `-Dzomboid.steam=0 -nosteam`, isolated companion enabled | Companion engine; optional ordinary non-Steam observer | Exercise real agent installation, host protocol, content and later gameplay in a repeatable local live-world fixture. |
| S — patched Steam | Matched original JAR plus agent, Steam initialization enabled and confirmed, companion endpoint | Companion engine without Steam account; real authorized ordinary Steam client in observer scenarios | Verify coexistence of listeners, Steam-specific content and identity branches, correct observer packets and normal Steam admission/disconnect. |
| L — Linux deployment | Matched Linux runtime, agent, production-like configuration in an isolated environment | Packaged Linux engine on a separate process/host | Verify libraries, actual endpoint configuration, content caching, restart, recovery and bounded resource operation. |

Keep V for regression coverage. P provides repeatable implementation feedback. S is mandatory for Steam deployment acceptance. L is production-target validation. The current agent integration fixture is deliberately non-Steam. Introduce Steam as an explicit opt-in configuration with authorized Steam availability and appropriate Workshop content. Verify the actual initialized server mode in evidence.

### Build and launch

1. Resolve the original game JAR and matching native/resource installation. Record the build fingerprint in both repositories.
2. Build the shaded agent artifact against the selected original archive. Run feature contract tests and hook installation checks.
3. Build the NPC engine against the matching archive. Run unit and wire golden-frame tests.
4. Extend the NPC engine integration harness with an explicit patched-server fixture accepting a packaged agent path, server mode, runtime path, game JAR, companion endpoint settings and test credentials. Proposed Maven profile `server-bridge-integration`, proposed property `pz.it.agent.jar`, explicit Steam test mode. Validate inputs and fail early for missing/incompatible artifacts. Reuse agent integration launch conventions and hook checks.
5. Launch the original game server with the shaded agent, matching working directory and libraries, temporary configuration/cache/world, independent test ports and feature-selected agent configuration. Wait for native server readiness, companion hook readiness and endpoint readiness. Start the bot afterward.
6. Launch the packaged engine in companion mode with the fixture endpoint, authorized host credentials and initially empty content cache. Where an observer is required, launch a separate ordinary client process and account.
7. Observe host, actor and world results in the server's production code and client. Retain logs, authoritative state, native packet contract evidence, deadlines, artifact fingerprints and shutdown/cleanup results. Redact credentials and private caches in exported artifacts.

The patched non-Steam child JVM includes `-javaagent:/absolute/path/to/apocbr-agent.jar -Dzomboid.steam=0` and passes `-nosteam` to `zombie.network.GameServer`. The patched Steam child includes the same agent argument, uses `-Dzomboid.steam=1` and omits `-nosteam`. Both use the matching original game archive on the classpath and the appropriate native library path, with the companion endpoint enabled by fixture configuration. Verify the loaded agent hooks and observed Steam mode in each child log.

Representative proposed build invocation after the profile is implemented:

```sh
# apocalipsebr-zomboid-patches
mvn clean package -Dpz.game.jar=/absolute/path/to/projectzomboid.jar

# apocalipsebr-npc-engine
mvn verify -Pserver-bridge-integration \
  -Dpz.game.jar=/absolute/path/to/projectzomboid.jar \
  -Dpz.it.home=/absolute/path/to/game/runtime \
  -Dpz.it.agent.jar=/absolute/path/to/apocalipsebr-zomboid-patches/target/apocbr-agent.jar
```

The agent repository retains its standalone integration suite. CI should consume the agent artifact from a specified revision and the matching bot artifact, fail on incompatible fingerprints, and record both revisions and digests. Fixture worlds, configurations, database instances, caches and accounts are independent of production. Use selected external Steam credentials only in the deliberately authorized Steam lane. CI can run V and P without ordinary Steam clients; full S may require a controlled host and a real Steam-connected observer.

### Acceptance scenarios

| Scenario | Required assertions |
| --- | --- |
| Listener and native networking | Feature disabled leaves no companion listener. Feature enabled binds one independently configured endpoint. Ordinary connection and server shutdown remain correct, including Steam mode. |
| Host handshake | Authorized host negotiates a protocol/build combination, receives manifest identity and completes a round trip. Unknown credentials, incompatible protocol/build, malformed/oversized frames, replayed generation and unauthorized operations are rejected. |
| Mod acquisition | Empty cache receives selected mod order and manifest; download dependencies and versioned trees, native loader produces three matching checksums. Warm-cache reuse succeeds. Reject stale generation, corrupt archive and checksum mismatch. Use deterministic local content in P and actual server-installed Workshop content in S. |
| One bot identity | Acquire an authorized key, restore a valid profile, allocate unique online identity, reject duplicate lease and foreign key, demonstrate normal slot allocation. Separate observer verifies registration and removal. |
| Initial world view | Reconstruct a valid chunk window and exact native square/door identities. Verify baseline-before-delta handling, stale-view rejection and resynchronization after invalidation. |
| Walking | Publish actual local movement, server accepts legal steps and relays them to an ordinary observer. Rejected or corrected movement reconciles the local actor. |
| Door action | Through the companion, approach, operate and confirm opening, cross and confirm closure of the same native door. Test inaccessible/locked door, external change while queued, interruption before committed effect and disconnect with uncertain effect. |
| Steam packet contracts | Encode and decode selected contracts for both native modes. Assert exact field consumption, especially consecutive scoreboard entries and ConnectedPlayer metadata after the optional Steam ID. In S, a genuine Steam observer sees the bot appear, move, act and disappear. Preserve native visibility permissions and verify selected scoreboard behavior. |
| Delegated zombies | Acquire an identified zombie baseline, simulate motion locally while walking and acting, publish accepted updates, transfer ownership to/from an ordinary player, verify exclusive ownership and cleanup on host loss. |
| Operational recovery | Drop during handshake, transfer, view baseline and running action. Reconnect with fresh generations, reject old commands, restore expected state without duplicate actors/effects, release authority and stop cleanly on server quit. |

For each scenario assert authoritative server state and client outcomes separately. A successful connection or host log establishes only the corresponding stage. Steam contract fixtures exercise native serializers with correct role and identity metadata while maintaining the native process mode.

## 8. Ordered implementation milestones

Each milestone ends at an independently verifiable result. The initial handshake can be delivered before implementing future gameplay handlers.

| Milestone | Server-agent work | NPC-engine work | Completion gate |
| --- | --- | --- | --- |
| M0 — Runtime and protocol contracts | Match current archive, verify existing hook contracts, audit Steam/native ownership and write initial message specification. | Record current behavior and transport dependencies, establish golden frames and runtime compatibility rules. | Both builds use selected archives; ledger and protocol contract identify first supported messages and Steam boundaries. |
| M1 — Authenticated host connection | Independent listener module, configuration, TLS identity, lifecycle, bounded framing, content capability/readiness and host session registry. | Companion connector and startup selection, hello/welcome/reject, heartbeat and orderly close. | Packaged engine automatically establishes one authorized session with patched dedicated server in P. Invalid credentials and protocol/build mismatches fail cleanly. Independent listener connectivity with actual Steam initialization is demonstrated in S. |
| M2 — Server-driven content | Snapshot active mod registry, manifest, authorized downloads and checksum readiness. | Empty-cache download, atomic verify/install, native loading and content handshake. | Local fixture and Workshop fixture synchronize exactly, warm cache works, changed content fails admission until reconciled. |
| M3 — Actor lease and one subscribed view | Explicit bot registration, profile, online identity, observer announcements, subscription and world state. | Restore local actor/native view with generation-bound readiness. | One authoritative bot and reconstructed streamed view; duplicate lease and resync cases pass; ordinary observer can see the bot appear and disappear. |
| M4 — Existing gameplay loop | Validated movement and door operation adapter; server-correlated state/result messages. | Reuse the autonomous session, movement and door behavior with companion transport. | Walking, opening, crossing and closing the same door are server-confirmed and Steam-observable; rejection and interruption cases pass. |
| M5 — Delegated zombie coexistence | Explicit grants/handoff, accepted updates, ordinary client coexistence and owner cleanup. | Bind native zombie simulation to granted entities and publish validated updates while walking and interacting. | Server-confirmed motion with exclusive delegation, handoff and cleanup under simultaneous ordinary-player activity. |
| M6 — Recovery and deployment | Reconnect/drain policy, persistent profile and effect reconciliation, metrics and resource limits. | Supervision, cache reuse, Linux runtime, fresh baselines and safe shutdown. | Repeat gameplay on Linux against a patched Steam-enabled server and recover from host/server loss within agreed resource limits. |

### M5 implementation and acceptance

[Companion protocol v10](npc-companion-protocol-v10.md) carries an actor-bound exchange of zombie movement reports and a complete authority list. The client reuses `CoexistenceSession` for native snapshot loading, pathfinding and zombie updates. The patched server registers exclusive, expiring grants and checks its actual native owner, the streamed view and each proposed step before applying movement. Native ordinary-player relevance takes priority. Server-side NPC encounters and combat stay under existing server authority. Active client gameplay emits local movement, player update, tick and native zombie callbacks. The connected server continues running its own mod loop.

The remaining live M5 gate exercises server-confirmed zombie displacement as the bot opens and crosses a door, then brings an ordinary client into relevance to verify handoff, omission of the old grant, rejection of stale updates, and native observer motion. Move that player out of relevance and exercise a fresh grant. Repeat with a closed socket, a timed-out host, an unloaded chunk and orderly shutdown. Inspect the authoritative zombie ID and coordinates on the server in addition to the companion's movement and release events.

### Bot accounts and mod cycle parity

1. **Account admission.** Configure a server-owned binding from API key ID to a dedicated account username. The agent resolves the canonical username and checks its role in the ordinary account registry. Dedicated bot usernames are reserved for the companion transport, and slot 0 is the persistent player slot. The actor's native online ID is scoped to its lease.
2. **Player persistence.** The companion uses the existing `PlayerRuntime`, `PlayerSync`, and `PlayerMutations` path. It reconstructs existing bodies from relational profiles and waits for the ordinary creation receipt for a new life. Live observation shares the native player mutation traversal budget. Retiring the body stages a final snapshot through the player journal, and reconnects honor the pending-write gate.
3. **Mod cycles.** The v10 command exchange routes a bounded Lua request to an explicitly registered server handler with the leased player. The correlated result arrives through the client `OnServerCommand` callback. The isolated fixture runs an idle streamed client, verifies a rejected route, observes an independently advanced server tick, mutates thirst and inventory on the server, force-stops the host, and checks the restore after a dedicated server restart with the same world and PostgreSQL database. It also exercises the reserved native username and a host key with no account binding.
The isolated `verifiesModCyclesAndRestoresPlayerAccount` fixture passed on Windows with original Build 42.23.0, Java 25 and a non-Steam dedicated server backed by temporary PostgreSQL 14. It exercised a forced host loss and a restart of the same server world. A query with the engine database role returned the same slot-zero character UUID before and after restart, with thirst `0.375` and one `Base.Pencil`. The restored client observed both values in its native profile and through the Lua command round trip.

4. **Gameplay gate.** With the isolated checks passing, exercise the live door and zombie acceptance scenarios against the patched runtime. Steam observation, handoff under simultaneous ordinary-player activity, and Linux deployment remain runtime acceptance lanes. Additional gameplay subsystems follow those checks.

## References

- [Headless bot client design, section 15](../2026-12-15-headless-bot-client-design.md#15-steam-and-non-steam-connection-feasibility) and [section 20](../2026-12-15-headless-bot-client-design.md#20-future-cross-steam-integration-authenticated-bot-host)
- [NPC engine completion roadmap](2026-12-15-engine-completion-roadmap.md)
- [Patches agent architecture and original-JAR development](../../apocalipsebr-zomboid-patches/.docs/architecture/README.md)
- [Patches NPC engine ownership and integration guide](../../apocalipsebr-zomboid-patches/.docs/features/npc-engine.md)
- [Patches Steam peer messaging](../../apocalipsebr-zomboid-patches/.docs/features/steam-peer-messaging.md) — existing Steam-native transport and worker/owner-thread patterns
- [Patches server integration suite](../../apocalipsebr-zomboid-patches/.docs/validation/server-integration.md)
- [NPC engine runtime and fixture instructions](../README.md)

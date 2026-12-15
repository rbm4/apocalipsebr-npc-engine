# Standalone headless bot client: architecture and delivery plan

Date: 2026-12-15

Status: proposed design based on source analysis. No standalone client has been
implemented, compiled or executed as part of this report.

## 1. Objective

Build a separate Maven Java application that runs on a Linux VPS without a
display server or graphics context, connects to a Project Zomboid multiplayer
server as an ordinary client, and eventually hosts a machine-controlled player.

The application will use the original game libraries and native libraries where
practical. Decompiled source is a read-only implementation reference, not the
application's source distribution.

Start with connection establishment. Add character admission, replicated world,
local simulation and bot behavior as independently verifiable capabilities.

### Target reference

- Analyzed snapshot:
  `decompiled/vineflower-1.11.2-c01e7275185421bf7f772853fc33024b111f6dac51ff8d5fa7e2dfc02943cb16/`.
- The existing NPC guide identifies this hash as 42.23.0-RC4.
- Repository defaults and Maven dependency metadata still reference RC1.
- Select and fingerprint the actual runtime archive before implementation.
  Dependency labels alone are not compatibility evidence.
- The current repository uses Java release 25. Use an exact-build-compatible
  Linux JDK and record the selected version; do not change the existing agent's
  runtime merely to create this application.

## 2. Decisions

| Topic | Decision | Reason |
| --- | --- | --- |
| Deployment | Separate JVM/application | Isolate native state, static registries, workers and failures. |
| Runtime | Client, not another dedicated server | A second server does not become a replicated client of the first. |
| Instrumentation | No Byte Buddy requirement | Prefer public APIs, composition and narrowly scoped orchestration. |
| Network | Preserve the normal multiplayer protocol | Avoid requiring a custom server protocol for ordinary gameplay. |
| Starting point | Use `FakeClientManager` as a flow/reference implementation | It already demonstrates standalone RakNet client connections. |
| Game dependencies | Original JAR and matching external libraries | Avoid distributing or shading engine classes into the application. |
| World representation | Investigate native world reuse first | Preserve object identity and compatibility with native gameplay code. |
| Bot policy | New observation/action boundary | Keep decisions independent of packets and native mutable objects. |
| Concurrency | One simulation owner per process initially | Native client singletons do not establish independent multi-session safety. |
| Graphics | No display, Xvfb, EGL or OpenGL-context requirement | An unattended graphical client does not satisfy the VPS requirement. |
| Physics | Capability-driven native reuse, with explicit acceptance gates | Neither a packet sender nor disabled rendering establishes simulation parity. |
| Mods | Declared compatibility tiers | Loading scripts does not prove arbitrary client-mod compatibility. |
| Delivery | Connection first, no implied gameplay readiness | Prevent an expanding simulation scope from blocking the first milestone. |

Do not shadow original game classes with copied decompiled replacements.
Where a required native path is inaccessible or graphics-coupled, investigate
an accessible alternative or implement a small original adapter. Record the
compatibility cost. Do not quietly introduce instrumentation or graphics support.

## 3. Source evidence and limits

Paths in this section are relative to the selected snapshot.

| Source | Evidence |
| --- | --- |
| `zombie/network/FakeClientManager.java:380-439` | Standalone bootstrap, native networking libraries and scenario clients without normal graphical startup. |
| `zombie/network/FakeClientManager.java:906-1063` | Session progression and a deliberately limited incoming packet dispatcher. |
| `zombie/network/FakeClientManager.java:1070-1156` | Login, profile lookup, character creation and player-connect serialization. |
| `zombie/network/FakeClientManager.java:1195-1218` | Movement serialization through `PlayerPacket`. |
| `zombie/network/FakeClientManager.java:675-731` | Chunk-part bookkeeping without constructing playable world chunks. |
| `zombie/network/FakeClientManager.java:1322-1341` | Narrow item-ID/equip handling, not a normal inventory implementation. |
| `zombie/network/FakeClientManager.java:1747-1789` | RakNet peer startup and non-Steam-oriented connection configuration. |
| `zombie/network/FakeClientManager.java:2599-2697` | Simplified zombie movement, targeting and synthetic combat. |
| `zombie/iso/WorldStreamer.java:235-282` | Normal received-chunk decompression and integration lifecycle. |
| `zombie/network/GameClient.java:310-375,555-579` | Client update queues and main-loop packet application. |
| `zombie/network/packets/character/PlayerPacket.java:182-217` | Server movement intake, relevance update and observer relay. |
| `zombie/GameWindow.java:931-983` | Normal startup mixes graphics initialization with native systems, mods and Lua. |

These observations establish a useful protocol starting point. They do not
establish Linux startup, Steam authentication, native-world embedding, physics
parity or arbitrary mod compatibility.

## 4. Architecture

```text
                Bot policy / behavior modules
                           |
                 Detached observations
                 Commands and action results
                           |
          Local actor and action execution services
                           |
       Replicated world + simulation capability services
                           |
         Session and version-specific protocol adapter
                           |
              Original RakNet/native transport
                           |
                 Actual multiplayer server
```

Packet handlers update replicated state on the owner thread. They do not directly
run arbitrary bot behavior on the receiver thread.

The server remains authoritative wherever the native protocol assigns it
authority. Client-owned simulation must satisfy the same protocol and validation
contracts as an ordinary client. Do not disable anti-cheat or grant administrative
permissions to conceal an incomplete implementation.

The client knows its streamed interest area, not the entire server world.
Unloaded or stale information must be represented as unknown or historical.

## 5. Independent state machines

The following machines have separate owners and completion criteria. Names are
proposed application states, not claims about exact native enum names. Exact
handshake ordering must follow the selected build.

### SM-01: Process lifecycle

```text
NEW -> VALIDATING_RUNTIME -> BOOTSTRAPPING -> RUNNING
RUNNING -> STOPPING -> TERMINATED
Any active state -> FAILED -> STOPPING
```

- Owner: application supervisor.
- Inputs: configuration, dependency checks, native initialization, signals.
- Output: a usable runtime, or a specific bootstrap failure.
- Invariant: no session starts before required native dependencies are ready.
- Cleanup: stop admissions, stop sessions, drain bounded work, release owned
  native resources and join application-owned threads.
- Initial scope: required from the first runnable application.

### SM-02: Transport connection

```text
IDLE -> STARTING_PEER -> CONNECTING -> CONNECTED
CONNECTING -> REJECTED / TIMED_OUT
CONNECTED -> LOST / DISCONNECTING -> CLOSED
```

- Owner: transport service; receiver threads publish bounded events.
- Inputs: RakNet system events and transport deadlines.
- Output: connection identity and connection/loss events.
- Invariant: a connected socket/peer is not an authenticated game session.
- Cleanup: release peer resources supported by the actual API and stop reception.
- Initial scope: first network milestone.

### SM-03: Authentication and admission

```text
IDLE -> LOGIN_SENT -> QUEUED -> ADMITTED
LOGIN_SENT / QUEUED -> DENIED / TIMED_OUT
Any active state -> ABORTED
```

- Owner: session coordinator on the client owner thread.
- Inputs: login responses, queue messages, access denial and connection loss.
- Output: permission to proceed with character admission.
- Invariant: transport identity, account identity and character identity differ.
- Configuration: server address/password, account credentials and authentication
  mode, without credentials in logs or command-line diagnostics.
- Initial scope: first useful connection flow.
- Caveat: explicitly support only the validated authentication mode. The fake
  client's non-Steam bootstrap does not prove Steam-server compatibility.

### SM-04: Content compatibility and bootstrap

```text
UNRESOLVED -> RESOLVING -> LOADING_DEFINITIONS -> VALIDATING -> READY
Any active state -> INCOMPATIBLE / FAILED
```

- Owner: content coordinator.
- Inputs: selected build, server content requirements, mod order and checksums.
- Output: usable definitions and a compatibility result.
- Invariant: configured checksum strings are not proof of loaded compatible data.
- Ordering: some work precedes login; some depends on server-provided data.
  Do not impose a single global order without tracing the real handshake.
- Initial scope: report requirements and fail explicitly; full mod execution is
  deferred beyond the initial connection milestone.

### SM-05: Character admission

```text
NONE -> PROFILE_REQUESTED -> PROFILE_AVAILABLE / CREATION_REQUIRED
CREATION_REQUIRED -> CREATE_SENT -> PROFILE_REQUESTED
PROFILE_AVAILABLE -> PLAYER_CONNECT_SENT -> ACCEPTED
Any active state -> REJECTED / ABORTED
```

- Owner: character session service.
- Inputs: profile responses, creation responses and connected-player identity.
- Output: admitted character identity and initialization data.
- Invariant: profile existence is not full local-player restoration.
- Preserve dead-character behavior and server-assigned identity.
- Initial scope: phase after authentication, before world/gameplay claims.

### SM-06: World synchronization, per chunk

```text
ABSENT -> REQUESTED -> RECEIVING -> ASSEMBLED -> DECODED
DECODED -> INTEGRATING -> READY -> EVICTING -> ABSENT
Active transfer -> RETRY_PENDING / FAILED
```

- Owner: world service; decoding workers may handle detached buffers only where
  the native decoder's thread safety and dependencies have been established.
- Inputs: chunk parts, cancellation, not-required responses, retries and interest.
- Output: owner-thread-integrated chunks and valid object lookups.
- Invariant: received bytes, decoded data and usable world state are distinct.
- Apply object-state updates in a verified order; defer bounded updates for
  not-yet-integrated chunks and recover if a baseline cannot be established.
- Cleanup: remove memberships and references before native reuse/pooling.
- Initial scope: bookkeeping may be reused early; integration is a later gate.

### SM-07: Local actor lifecycle

```text
UNBOUND -> RESTORING -> WAITING_FOR_WORLD -> ACTIVE
ACTIVE -> DEAD / SUSPENDED
Any bound state -> DETACHING -> UNBOUND
```

- Owner: local actor service.
- Inputs: admitted character, restored data, world readiness and death.
- Output: a valid locally simulated player.
- Invariant: a published online ID does not establish a functioning local actor.
- Initial scope: absent from connection-only implementation.

### SM-08: Action execution, per action

```text
REQUESTED -> VALIDATING -> WAITING_FOR_REQUIREMENTS -> RUNNING
RUNNING -> SUCCEEDED / FAILED / CANCELLED
```

- Owner: action scheduler on the simulation thread.
- Inputs: bot commands, world changes, timers, native events and confirmations.
- Output: stable result with a reason and any confirmed effects.
- Invariant: sending a packet is not action success.
- Dependencies: relevant world, actor, equipment and capability readiness.
- Cancellation: release reservations and stop local execution without inventing
  a rollback for an effect the server already accepted.
- Initial scope: deferred; first action should be bounded walking.

### SM-09: Delegated entity authority, per zombie/entity

```text
UNKNOWN -> REMOTE -> ACQUIRING -> LOCAL -> RELEASING -> REMOTE
Any known state -> REMOVED
```

- Owner: authority service integrated with native entity simulation.
- Inputs: authorization lists, entity snapshots and removal/loss events.
- Output: exactly the simulation and updates assigned to this client.
- Invariant: never emit owned simulation after authority is lost.
- Initial scope: do not preserve the fake client's simplified zombie simulator
  as production behavior. Connection tests must use an isolated scenario that
  does not require unsupported zombie simulation.
- Gate: actual zombie ownership may arrive before bot gameplay is otherwise
  ready; detect it and fail/leave the test session explicitly if unsupported.

### SM-10: Recovery and reconnect

```text
HEALTHY -> LOST -> INVALIDATING -> BACKOFF -> RECONNECTING
RECONNECTING -> RESYNCHRONIZING -> HEALTHY
Repeated failure -> STOPPED
```

- Owner: session supervisor.
- Invalidate session generation, packet references, authority and active actions.
- Rebuild identity and world baselines; do not resume old native references.
- Use bounded retries and backoff. Distinguish permanent denial from transient
  transport failure.
- Initial scope: explicit disconnect handling first; automatic reconnect later.

### Readiness is a capability set

Do not expose a single ambiguous `connected` flag.

```text
transportConnected
accountAdmitted
contentCompatible
characterAdmitted
worldReadyAt(position)
localActorReady
authoritySimulationReady
actionSupported(type)
```

An action checks the exact capabilities it needs. Reconnect clears readiness
before accepting new commands.

## 6. Physics and simulation scope

Graphics-free does not mean simulation-free. Retain gameplay-relevant mechanics
even if no pixels are produced. Do not initialize a rendering context merely
to satisfy an incidental code path.

| Capability | Needed for | Design and acceptance boundary |
| --- | --- | --- |
| Chunk geometry and object flags | Any meaningful navigation | Decode native squares/objects and verify against the server map. |
| Collision queries | Walking and interaction approaches | Respect walls, solid objects, doors and dynamic blocking state. |
| Native pathfinding services | Routes beyond direct unobstructed travel | Initialize matching native dependencies and verify worker callbacks/cleanup. |
| Character movement integration | Correct displacement | Establish simulation cadence, speed, collision resolution and stop semantics. |
| Floors, stairs and support | Multilevel navigation | Preserve height, floor support, stair transitions and falling behavior. |
| Dynamic occupancy | Characters passing/blocking | Define supported player/zombie/body occupancy and stale-state handling. |
| Animation-driven gameplay events | Attacks, climbing and some interactions | Reuse nonvisual animation where possible; verify event timing and interruption. |
| Combat geometry and state | Attacking and receiving hits | Validate line/range, weapon state, reactions and confirmed damage paths. |
| Physiology | Sustained survival | Advance required local systems and reconcile server-originated effects. |
| Zombie simulation | Delegated ownership | Correct native-compatible targeting, movement, attacks and handoff. |
| Vehicle rigid-body simulation | Driving and vehicle collisions | Separate optional milestone; verify native physics dependencies on Linux. |
| Environmental perception | Credible observations | Trace visibility, hearing and lighting dependencies; never equate rendering with perception. |

Not every capability requires a general-purpose rigid-body solver. Walking may
depend on tile/object collision and character integration, while vehicles need a
different native physics subsystem. Determine dependencies per capability.

Native lighting, animation, physics and pathfinding initialization remain
investigation items, not proven graphics-free services. A headless-incompatible
dependency blocks that capability until adapted; it must not silently become a
no-op that changes gameplay semantics.

## 7. Mod compatibility tiers

1. Content discovery: enabled mods, dependencies and deterministic load order.
2. Definitions: scripts for items, recipes and other selected data.
3. Lua runtime: shared/client scripts and supported lifecycle/events.
4. Gameplay behavior: local actors, timed actions and services used by each mod.
5. UI/render behavior: outside baseline scope; explicitly unsupported unless a
   nonvisual adaptation has been designed and tested.

Server-only scripts remain server-side. Do not execute them in the bot process
merely because their files are available.

Do not claim arbitrary mod compatibility. Maintain a tested compatibility list
and distinguish discovery, load success and successful behavior.
Assets and animation data can still be required without rendering.

## 8. Protocol and concurrency rules

- Preserve packet identifiers, field widths/order, version checks and native
  connection/player identity rules.
- Reuse serializers only after checking dependencies on live global registries.
- Classify received packets as handled, intentionally irrelevant, deferred or
  unsupported-required. Unknown packets need bounded diagnostics, not log spam.
- Copy or transfer buffer ownership explicitly before native pools reuse data.
- Apply mutable world and actor state on one registered owner thread.
- Keep queues, deferred packets, chunk requests and caches bounded.
- Run policy/planning workers on detached observations, not live native objects.
- Use session generations to reject stale callbacks and queued work.
- Preserve native worker ownership where required; do not move arbitrary decoder
  or engine calls to a worker based only on their method names.
- Track game time, monotonic deadlines and network clock estimates separately.

## 9. Application structure and packaging

Proposed package responsibilities:

```text
bootstrap/       Runtime validation, services and shutdown
compatibility/   Game fingerprints and supported-build contracts
transport/       RakNet integration and buffer ownership
session/         Authentication, admission, identities and reconnect
protocol/        Version-specific dispatch and wire adapters
content/         Game resources, mod order, scripts and checksums
world/           Chunk lifecycle, object identity and replicated state
simulation/      Actor updates, collision and delegated authority
actions/         Capability executors and action scheduling
observations/    Detached bot-facing snapshots and deltas
bot/             Policy and behavior, independent of the transport
```

Start as one application with clear packages. Do not create multiple Maven
modules before there is a concrete separation to enforce.

### Vanilla source assets and API contract

Adopt the existing root `pom.xml` pattern: Maven's `generate-sources` phase
decompiles the explicitly selected vanilla archive with Vineflower. The new
application must use this mechanism too, independently of Byte Buddy.

The same `pz.game.jar` input must supply both the compilation dependency and the
decompilation input. Do not compile against one build while consulting sources
generated from another.

```text
Selected current vanilla projectzomboid.jar
                    |
            SHA-256 fingerprint
                    |
          +---------+----------+
          |                    |
 Original binary API     Vineflower reference assets
          |                    |
  Java compilation       Source tracing / adapter design
          +---------+----------+
                    |
        Exact-build compatibility validation
```

Required Maven behavior:

- Accept an absolute `-Dpz.game.jar=...` override and explicit platform defaults.
  "Most recent" means the intended current vanilla archive supplied by the
  operator, not an unrelated older JAR selected by a hardcoded version label.
- Generate ignored reference sources under
  `decompiled/vineflower-${vineflower.version}-${pz.jar.hash}/`.
- Key the cache by both decompiler version and actual archive SHA-256.
- Reuse a cache only after successful completion and checks for required client
  reference files, including `FakeClientManager.java` and `GameClient.java`.
- Fail the build when the selected archive is missing or decompilation fails.
  Do not silently fall back to stale reference sources.
- Set the completion marker only after successful generation and validation.
  Prevent concurrent builds from publishing an incomplete shared cache.
- Keep generated vanilla sources outside application compilation source roots.
  They are inspectable development assets, not replacement engine classes.
- Compile owned Java code against the original archive's exposed binary API.
  Decompiled source does not make private or package-private members public.
- Include the original archive's required external Java dependencies explicitly;
  decompiling the archive does not resolve its runtime classpath.
- Record the selected archive hash, reported build where available, decompiler
  version and Java version in build evidence.

The existing POM's `maven-antrun-plugin` and Vineflower plugin dependency are a
concrete implementation reference. Adapt its output validation to client
subsystems instead of copying its server-only sentinel unchanged.

### Upgrade and runtime contract

When the supplied vanilla JAR changes, its hash selects fresh source assets and
the application recompiles against that binary contract. This automatically
exposes many direct API signature changes as compiler errors. It does not
automatically repair code or prove protocol compatibility.

For each new engine build:

1. Select the current intended vanilla archive explicitly.
2. Generate its hash-matched source assets through Maven.
3. Reconcile compilation failures and inspect changed networking/lifecycle paths.
4. Verify packet serialization, dispatch and any reflective/native assumptions.
5. Run the current milestone's isolated server acceptance checks.
6. Publish an application build with the validated engine fingerprint.

At launch, compare the runtime engine fingerprint with the build's validated
fingerprint before starting native services. Reject a mismatch with actionable
diagnostics rather than running an unverified binary pairing.

Do not automatically update game installations or download a moving "latest"
release during a normal build. Updating the selected input is deliberate; source
asset regeneration follows automatically. Production VPS startup consumes the
validated application and runtime dependencies, not a decompilation job.

This creates three distinct contracts: compile-time API compatibility, validated
wire/lifecycle behavior, and the exact runtime dependency set. All three matter.

The eventual Maven build should:

- Compile against an explicitly supplied original game archive.
- Keep game classes and native libraries outside the application artifact.
- Package only owned code and permitted application dependencies.
- Provide reproducible tests for the selected protocol/build.
- Separate ordinary tests from opt-in real-server connection tests.
- Avoid inheriting server-agent instrumentation by accident.

## 10. Linux VPS operating contract

- Run without `DISPLAY`, a display server, virtual framebuffer or GPU context.
- `java.awt.headless=true` may be appropriate but is not proof that LWJGL/native
  graphics initialization has been eliminated.
- Supply matching Linux native libraries, architecture, dependent system
  libraries, game resources and compatible JDK.
- Do not try to use the Windows libraries named in a local installation.
- Disable optional VOIP/audio initialization initially. Gameplay-relevant sound
  observations/events are a separate concern from audio-device output.
- Use a dedicated writable cache/save directory and an unprivileged OS account.
- Keep credentials in protected configuration/environment or secret files.
- Support graceful termination and bounded startup/shutdown deadlines.
- Define UDP connectivity and ports explicitly; multiple clients need deliberate
  local-port allocation.
- Record JAR/native/content fingerprints and redacted startup diagnostics.
- Measure CPU, heap, native memory, chunk counts and tick latency on the VPS.
  No density or memory-budget claim is established yet.

## 11. Delivery phases and acceptance

### Phase 0: Runtime feasibility

Scope: SM-01 and the native prerequisites of SM-02.

Acceptance:

- Maven application compiles against the selected external archive.
- Maven generates hash-matched vanilla source assets and does not compile them
  as application classes; changing the selected archive selects a new cache.
- Linux process starts without graphics/display support.
- Networking native libraries initialize; clear errors identify missing inputs.
- Shutdown releases application-owned services without a stuck process.

### Phase 1: Simple connection flow

Scope: SM-02 and SM-03, plus minimal process lifecycle.

Implement only:

- Explicit configuration and redacted diagnostics.
- Peer startup, connect, login and queue/admission processing.
- Timeout, rejection, connection-loss and graceful-disconnect paths.
- Required handshake dispatch established from the exact game build.

Acceptance:

- Disposable server shows the expected connection/admission evidence.
- Client records distinct transport-connected and account-admitted states.
- Invalid credentials, unreachable server and server disconnect are distinguishable.
- No claim of character admission, world readiness or gameplay.
- If the protocol requires progression beyond admission, stop at the last
  verified boundary rather than pretending the session is fully active.

No automatic reconnect, mod execution, world integration, movement or bot brain
is required for this phase. Report required server content honestly rather than
spoofing compatibility.

### Phase 2: Character connection and compatibility

Scope: SM-04 and SM-05.

Acceptance:

- Resolve required compatible content for the selected test setup.
- Load/create a character and receive its assigned identity.
- Verify the normal server/client connection sequence.
- Observe the admitted character from an ordinary client where applicable.
- Still no world-aware movement or survival claim.

### Phase 3: Native world foundation

Scope: SM-06.

Acceptance:

- Assemble, decode and integrate a real chunk without graphics initialization.
- Resolve a wall, floor and door from native world objects.
- Apply a server-originated door-state change.
- Retry incomplete transfer and safely unload/reload the chunk.
- Keep buffers, deferred updates and memory bounded.

### Phase 4: Local player and walking

Scope: SM-07 and first SM-08 executor.

Acceptance:

- Restore sufficient native actor state for supported movement.
- Walk around a wall, stop at an obstruction and handle a server correction.
- Add stairs/falling only with explicit multilevel tests.
- Ordinary client observes coherent movement.
- Cancellation and connection loss stop action execution.

### Phase 5: Safe entity coexistence

Scope: SM-09, incoming damage and minimum combat/health integration.

Acceptance:

- Verify zombie acquisition, simulation and handoff with an ordinary client.
- Verify bot-only proximity and loss of connection while owning entities.
- Verify incoming damage/death behavior.
- Do not graduate the fake client's synthetic zombie simulator to production.

### Phase 6: Actions, mods and bot policy

Scope: selected SM-08 actions and supported mod tiers.

Acceptance:

- Execute a door action and a container/item action with confirmed outcomes.
- Run one selected non-UI gameplay mod and verify its actual behavior.
- Introduce bot observations and commands without exposing mutable engine state.
- Add physiology, treatment, combat, crafting and vehicles as separate capabilities.

### Phase 7: Recovery and operations

Scope: SM-10 and sustained execution.

Acceptance:

- Reconnect creates a fresh session baseline and invalidates old work.
- Character persistence and restoration meet explicitly tested guarantees.
- Bounded retries, VPS resource measurements and graceful service shutdown.

## 12. Carry-forward gap register

All items are open unless a later implementation report records evidence.

| ID | Gap | Primary owner / milestone |
| --- | --- | --- |
| FC-01 | Actual chunk integration | SM-06 / phase 3 |
| FC-02 | Live world-object replication | SM-06 / phase 3, expanded per capability |
| FC-03 | Collision and pathfinding | Simulation / phase 4 |
| FC-04 | Vertical movement and corrections | Simulation / phase 4 extension |
| FC-05 | Native local-player simulation | SM-07 / phase 4 |
| FC-06 | General action execution | SM-08 / phases 4 and 6 |
| FC-07 | Gameplay-relevant animation/state events | Simulation / capability-specific |
| FC-08 | Inventory and equipment | Actions and character / phase 6 |
| FC-09 | Incoming damage and health | Actor simulation / phase 5 |
| FC-10 | Proper outgoing combat | Actions / phase 6 |
| FC-11 | Survival and physiology | Actor simulation / phase 6 |
| FC-12 | Doors, windows, fences and furniture | Actions / phase 6 |
| FC-13 | Looting, crafting and treatment | Actions / phase 6 |
| FC-14 | Vehicle gameplay and physics | Optional separate milestone |
| FC-15 | Chat, trade and social interactions | Protocol and actions / selected scope |
| FC-16 | World-aware perception | Observations / phases 4 and 6 |
| FC-17 | Correct delegated zombie simulation | SM-09 / phase 5 |
| FC-18 | Full required character restoration | SM-05 and SM-07 |
| FC-19 | Persistence lifecycle | Character and recovery / phase 7 |
| FC-20 | Production authentication | SM-03 / phase 1 for selected mode |
| FC-21 | Real content compatibility | SM-04 / phase 2 onward |
| FC-22 | Packet coverage and resynchronization | Protocol / every phase |
| FC-23 | Bot control/observation API | Bot boundary / phase 6 |
| FC-24 | Production lifecycle and isolation | SM-01 and SM-10 / every phase |

## 13. Verification and unresolved questions

Use original-JAR signature checks and focused tests for codecs, session
transitions, deadlines, loss, duplicate responses and stale session events.
Then use an isolated server for real handshake and replication evidence.
Unit doubles alone cannot prove native startup or wire compatibility.

Open feasibility questions:

- Which native world initialization path is usable without rendering?
- Which native collision/pathfinding/animation services can run independently?
- Which packet classes are reusable without full `GameClient` global state?
- Which Linux native dependencies require additional system libraries?
- What exact content bootstrap and handshake ordering does this build require?
- Is the deployment server Steam-enabled, and what supported authentication path
  is available for this standalone runtime?
- Which client/shared mods are essential for the first useful bot scenario?

The first implementation should answer only the questions necessary for phase 0
and phase 1. World, physics and mod work remains explicitly tracked rather than
being implied by a successful connection.

## 14. Relationship to the current NPC agent

The existing NPC implementation remains unchanged and is a behavioral reference.
Its server-owned actor, synthetic presentation transport and authority hooks do
not transfer directly to a connected local client.

Reuse engine-independent policy concepts where justified. Keep server persistence
policy and server-only native adapters out of the new client dependency graph.

Completion of the connection application does not complete an NPC migration.
Each later capability needs its own native integration, protocol handling,
lifecycle cleanup and runtime acceptance evidence.

## 15. Steam and non-Steam connection feasibility

### Immediate scope: validate with `-nosteam`

The first connection implementation and validation use a disposable dedicated
server launched with `-nosteam` and `-Dzomboid.steam=0`, and a non-Steam bot
transport. This is the selected design, not a temporary test failure workaround.
Steam-distributed server files remain the runtime input.

Cross-Steam enablement, mixed-mode server fixtures and authenticated Steam-client
bootstrap are deferred. They are not prerequisites for phases 0-6 in the
non-Steam validation lane. Revisit them only when production Steam connectivity
becomes an explicit milestone. Keep ordinary account authentication and content
validation intact in the meantime.

### Missing-Steam-session denial map

All source paths below are relative to the selected decompiled snapshot.

| Boundary | Exact source | Condition / effect | Initial non-Steam treatment |
| --- | --- | --- | --- |
| Login identity acquisition | `zombie/network/packets/connection/LoginPacket.java`, `processServer`, Steam branch preceding line 122 | Reads client/owner Steam IDs from `GameServer.udpEngine`, not from a user-supplied login identity field. | Steam branch inactive; retain ordinary account credentials. |
| Login denial | Same file, lines 122-126 | `SteamUtils.isSteamModeEnabled() && connection.getSteamId() <= 0L`; sends `AccessDenied` and disconnects with `access-denied-no-steam-session`. | Guard inactive when server runs non-Steam. No code patch needed. |
| Player admission denial | `zombie/network/GameServer.java:2707-2716`, `receivePlayerConnect` | `SteamUtils.isSteamModeEnabled() && !coop && connection.getSteamId() <= 0L`; kicks with `no-steam-session`, disconnects and returns false. | Guard inactive when server runs non-Steam. No code patch needed. |
| Native transport/session boundary | `zombie/core/raknet/UdpEngine.java:56`, `zombie/core/znet/SteamUtils.java:38-99` | Peer mode and loaded native networking implementation determine underlying Steam-session behavior. | Initialize the non-Steam peer and matching native library. |

The two denial branches are confirmed Java rejection points for a missing
validated Steam session. This is not a claim that every native rejection is
visible in Java.

Adjacent Steam authorization callbacks are mapped for later investigation:

- `SteamUtils.clientInitiateConnectionCallback(long)` at lines 215-221 consults
  `ServerWorldDatabase.authClient(steamID)` or coop host/invite membership.
- `SteamUtils.validateOwnerCallback(long,long)` at lines 224-230 consults
  `ServerWorldDatabase.authOwner(steamID, ownerID)` outside coop.
- These callbacks can reject authorization, but are not the same as the explicit
  missing-session guards. Their native caller behavior and Steam ticket/session
  validation remain outside the Java-only evidence.

Initial validation must confirm the actual non-Steam runtime mode and then test
ordinary admission. It must not alter these guards, fabricate Steam IDs or add a
server authentication exception.

### Verified source constraints

In the selected vanilla snapshot:

- `zombie/core/znet/SteamUtils.java:38-73` selects Steam mode through
  `zomboid.steam=1` and loads different networking libraries for the two modes.
- `zombie/core/raknet/UdpEngine.java:56` initializes its peer with that mode.
  Its connection code at lines 377-400 supports different destinations, but
  connecting by IP does not disable the server's Steam authentication.
- `zombie/network/GameServer.java:540-541` handles `-nosteam` by setting
  `zomboid.steam=0`.
- `zombie/network/packets/connection/LoginPacket.java` obtains Steam identity
  from the server transport when Steam is enabled and rejects a normal
  dedicated-server login with no validated Steam session before account
  authentication can admit it.
- `zombie/network/GameServer.java:2707-2716` independently rejects player
  connection without a validated Steam session when Steam is enabled and the
  server is not in the separate coop path.

Consequently, a non-Steam fake-client-derived application cannot be assumed to
join the current unchanged Steam-enabled dedicated server. A username/password,
admin account, IP connection or a claimed numeric Steam ID is not a replacement
for the validated transport/session identity.

`SteamVAC=false`, `Public=false` and account admission settings do not remove
the explicit Steam-session checks above. SteamCMD downloading a server also
does not determine the networking mode with which that server is later launched.

### Supported choices and scope

| Lane | Server | Client | Meaning |
| --- | --- | --- | --- |
| Initial CI | Steam-distributed files, launched non-Steam | Non-Steam native transport | Validates real protocol and selected gameplay without Steam authentication. |
| Production-target acceptance | Steam-enabled dedicated server | Properly authenticated Steam client runtime | Required to claim connection compatibility with the current deployment. |
| Alternative deployment | Dedicated server deliberately launched non-Steam | Non-Steam client | Different server deployment; not a transparent compatibility setting for the existing Steam server. |

A single native server listener accepting both modes is not established by this
analysis. Do not design a mixed-mode fixture on that assumption.

The selected initial approach is the first lane. It unblocks connection work
without changing production. It must not be reported as proof of the second lane.

For the production-target lane, investigate the actual Steam client bootstrap,
native authentication callbacks, account/session requirements and Linux headless
support. Anonymous SteamCMD installation of app `380870` is server distribution,
not a logged-in player client identity or proof of entitlement. Determine whether
the dedicated-server distribution contains every required client resource/native
component; obtain additional client inputs through legitimate supported means if
needed. Do not put reusable Steam account sessions in public CI artifacts.

A server-side agent exception for unauthenticated bot sessions would be a new
authentication design, not a fixture or ordinary-client compatibility. It is
outside this plan. Removing the two Java rejection branches alone would not
establish native transport compatibility or a secure admission path. Do not
modify them as a shortcut.

## 16. Existing GitHub Actions infrastructure

The current project already has relevant building blocks:

- `.github/actions/setup-pz-integration/action.yml`: installs JDK 25 and Linux
  prerequisites, downloads SteamCMD, installs dedicated-server app `380870`,
  validates the installed Steam build ID and original Linux JAR SHA-256, and
  exports `PZ_HOME`, `PZ_GAME_JAR` and `LD_LIBRARY_PATH`.
- `.github/workflows/server-integration-scenario.yml`: reusable scenario job,
  artifact intake, runtime setup, bounded execution and diagnostic upload.
- `tools/run-server-integration-ci.sh`: existing scenario command entry point;
  inspect its supported arguments before adding a connectivity scenario.
- `src/test/java/cloud/apocalipse/pz/agent/integration/ServerTestContext.java`:
  isolated directories, allocated test ports, child-server lifecycle, readiness
  observation and console shutdown.
- `.docs/validation/server-integration.md`: fixture guarantees and limitations.

Download the complete runtime, not an isolated `.jar`: the server and future
client need matching resources and native libraries.

The existing setup installs graphics-related shared libraries. Their presence
does not imply a graphics context is required or created. The new bot must still
run with no display or context. Audit library dependencies and do not install
Xvfb as a workaround for a failing headless client.

## 17. Connectivity fixture needed in this repository

Prepare an explicit opt-in network scenario in the current agent project before
claiming end-to-end bot connectivity. Do not replace normal integration startup
or enable production services.

### Current fixture gaps

`ServerTestContext` currently:

- Launches with both `-Dzomboid.steam=0` and `-nosteam`, so it already provides
  the intended initial server mode.
- Uses `Open=false`; a new ordinary bot account is not automatically admitted.
- Starts the production agent and test observer agent. It is not a vanilla-only
  control and should not be described as one.
- Records allocated ports in its runtime manifest, but a client scenario needs a
  deliberate launcher interface to consume endpoint and account information.
- Recognizes `*** SERVER STARTED ****`; this is startup evidence, not successful
  client authentication or character admission.

Existing population/streaming/player doubles or inserted test actors do not
substitute for an actual network-connected client.

### Proposed fixture responsibilities

Add a separately registered `ServerAssertion` for the real network scenario,
following the existing provider mechanism. It should use the shared server
lifecycle rather than launch another server for every assertion.

Required support:

1. Expose the run-owned loopback endpoint, allocated ports and run directory
   through a narrow test context API. Never discover arbitrary server processes.
2. Provision a unique ordinary test account through a supported console/account
   path with confirmed completion. Keep `Open=false` by default. Alternatively,
   explicitly select open registration only in a dedicated disposable fixture.
   Do not make the bot an administrator to bypass missing protocol behavior.
3. Launch the packaged bot in a second child JVM with its own cache, local UDP
   port, output capture and deadline. Do not load game client native singletons
   into the JUnit JVM or share them with the server child.
4. Expose a small test launch contract: application artifact, external runtime,
   endpoint, account input, selected authentication mode and expected milestone.
   The future standalone Maven project should own this contract.
5. Collect client state transitions and a terminal result as detached, redacted
   structured evidence. Do not rely on matching only a free-form success log.
6. Verify server-side ordinary admission through observable account/connection
   state on the server owner thread or another supported authoritative boundary.
   Any observer needed for this stays test-only.
7. Exercise rejection and disconnect paths, including wrong credentials on the
   pre-created account and a controlled client disconnect. Bound queue waits.
8. Stop the bot first, confirm connection removal, then let the existing fixture
   stop its own server. On failure, preserve evidence and terminate only children
   created by the scenario.

Start with the phase-1 result: account admission. Add character admission only
when SM-05 is implemented. Neither result implies chunks or local simulation.

Configure an empty/controlled zombie scenario before gameplay is available, and
reject unsupported delegated authority explicitly rather than emitting synthetic
zombie movement.

### Vanilla and agent test lanes

The agent repository's scenario proves compatibility with that packaged agent.
Also provide a vanilla server control when the standalone client integration
harness is created, using the same downloaded archive and isolated configuration
without production agent behavior.

Do not retrofit the existing hook-assertion suite to skip its expected hooks just
to label a run vanilla. Use a deliberate launch mode or a separate process harness
with its own acceptance contract. Shared launcher utilities can be factored only
where doing so preserves the existing agent tests.

## 18. Planned GitHub workflow execution

Add an opt-in reusable connectivity scenario, initially runnable through
`workflow_dispatch` and a deliberate `workflow_call`. Exact filenames and Maven
profile names are implementation decisions; the sequence below is the contract.

1. Check out the exact server-agent and bot revisions. Until the bot lives in
   this repository, select its repository/ref explicitly and use least-privilege
   access. Do not accept an unverified arbitrary downloaded executable.
2. Use the existing SteamCMD setup action to download the full Linux runtime.
   Install app `380870` anonymously on the selected branch, then verify the
   expected build ID and JAR hash.
3. Select the same archive as the bot's `pz.game.jar`. Run Maven verification,
   including hash-keyed decompilation and compilation. Build the agent as needed
   for the agent lane; the standalone bot has no agent requirement.
4. Create a fresh server cache/config/world with non-Steam mode, private
   discovery settings, no production database/API endpoints and no Workshop
   downloads for the baseline scenario.
5. Start the dedicated-server child and wait for bounded startup readiness.
   Verify that Steam is actually disabled. A log line alone is not login proof.
6. Provision the scenario account and launch the real bot child through the
   fixture. Use loopback and the fixture's actual ports.
7. Assert transport connection, account admission, server-side confirmation,
   explicit client disconnect and server-side cleanup.
8. Add negative cases with distinguishable results: unreachable endpoint,
   wrong account credentials and interrupted connection. Verify reasons at the
   milestone supported by the current client, not an assumed later state.
9. Always attempt ordered shutdown and upload redacted logs, JUnit/Failsafe
   reports, both process outcomes, runtime fingerprints, transition evidence and
   the scenario configuration without credentials.

Keep Steam downloads out of public build artifacts. Cache runtime inputs only
where distribution/access rules permit, verify hashes after cache restoration,
and do not upload saves or account databases containing credentials.

### Version movement and reproducibility

Reuse the repository's discovery/pinned-validation distinction:

- A deliberate discovery job resolves the intended latest branch build and hash.
- Dependent build/scenario jobs consume those exact values.
- If Steam advances the branch between downloads, fail the mismatch and rerun
  discovery; do not silently test two different engine builds.

SteamCMD branch installation plus digest checking validates what was received;
it does not guarantee an old build remains downloadable after the branch moves.
Record this as an infrastructure/version-input failure rather than a bot defect.

### Steam-enabled acceptance lane

Add this lane only after a supported headless Steam client path is established.
Use controlled credentials and appropriate runners, with manual/protected
execution when external account services are involved. Never expose secrets to
untrusted pull-request code.

A Steam-enabled server plus non-Steam bot is a negative compatibility case in
this build, not the expected successful configuration. Native transport may
reject it before Java login, so assert bounded non-admission rather than requiring
one exact Java rejection message.

## 19. Additional acceptance gates and status

| Gate | Required evidence | Current status |
| --- | --- | --- |
| CI runtime distribution | Full Linux install, build ID and JAR digest | Existing setup action implements download/verification; not executed in this session. |
| Non-Steam server mode | Isolated process with confirmed mode | Existing fixture selects it; no new connectivity run performed. |
| Test account admission | Ordinary account admitted through real network | Fixture/client scenario still needed. |
| Bot process isolation | Separate packaged bot child with cleanup | Not implemented. |
| Vanilla protocol control | Successful non-Steam vanilla-server connection | Not implemented. |
| Agent compatibility | Same connection against packaged-agent server | Not implemented. |
| Steam production connectivity | Validated Steam identity and successful join | Open feasibility gate; non-Steam tests cannot prove it. |

No workflows, authentication hooks or fixtures were changed for this report.
The source inspection confirms rejection checks and existing fixture settings;
it does not establish a completed Linux connection or a successful Steam login.

## 20. Future cross-Steam integration: authenticated bot host

Status: future integration direction. The initial `-nosteam` connection
milestones remain unchanged. This section does not authorize implementation of
an authentication exception or change the current server networking.

### Topology and purpose

Use a dedicated authenticated server-to-server path between a headless bot host
and a companion installed on the actual game server. Normal players retain
their ordinary Steam-enabled connections.

```text
Steam players -> Vanilla Steam/RakNet networking ----+
                                                    |
                                             Game server world
                                                    |
                                           Server companion
                                                    |
                                     Authenticated host session
                                                    |
                                              Bot host
                                        +-----+-----+-----+
                                        |           |    |
                                      Bot A       Bot B  Bot C
```

This avoids representing bots as fabricated Steam sessions. It is a custom
integration requiring the companion, not compatibility with an unchanged
Steam-enabled vanilla server.

One logical host session multiplexes multiple bot identities. Do not model an
unbounded bot population as local-player slots on one ordinary vanilla
connection. A logical session may eventually use multiple physical channels;
transport/channel count is not a requirement at this stage.

### Simulation decision: client-like local simulation

The selected future model is a remote simulation host, not merely a remote
decision service commanding server-simulated NPCs.

Each bot operates against the locally reconstructed, currently loaded map area
in its view. The host advances local actor behavior, relevant world systems and
delegated entities in a client-like manner, then exchanges the required state
and actions with the actual server.

This follows vanilla client ownership expectations, not a claim that a vanilla
client independently owns or authoritatively simulates the entire world:

- The actual server remains the authoritative shared-world coordinator.
- The bot host reconstructs chunks and replicated objects within subscribed
  interest areas; it does not receive omniscient world state.
- Local prediction, interaction execution and simulation use the loaded view.
- Zombie simulation is performed only for explicitly delegated entities, with
  acquisition, handoff and revocation. Visibility alone does not grant authority.
- Server-owned systems remain server-owned unless a later capability explicitly
  introduces and validates delegation.
- Unloaded or stale areas are unknown/historical, not silently simulated as live.
- Actions requiring unavailable geometry or state wait, request data or fail
  explicitly rather than inventing a world result.

Before implementing each capability, trace the equivalent vanilla client/server
ownership boundary and document the companion mapping. Do not adopt the current
server NPC implementation's authority model merely because it already exists.

### Multiple bots and overlapping views

Represent interest per bot and subscription generation. Shared chunks may be
decoded/stored once per host where native ownership permits, while bot
observations and relevance remain scoped to their respective views.

Do not assume separate native `IsoWorld` instances can coexist in one JVM.
Initially select one native world/session per host process and investigate
multi-actor support within it. Native local-player arrays, global player context
and per-player chunk windows may constrain this design even with a new transport.
Use additional host processes if necessary instead of treating those constraints
as solved by multiplexing.

For overlapping interest areas:

- Maintain one consistent replicated object identity and mutation order.
- Assign one simulation owner per delegated entity, not one per observing bot.
- Attribute actor-specific commands and observations to the correct bot.
- Unload shared chunks only after all subscriptions and simulation references
  release them.
- Bound the union of loaded areas and apply backpressure/admission limits.

### Reuse gameplay machinery selectively

The principle is to leverage whatever native machinery is reachable and usable,
not to require every existing subsystem to become a reusable library.

Inspect candidate services at their actual call sites and classify them:

| Classification | Treatment |
| --- | --- |
| Accessible and independently usable | Call the original implementation and validate its lifecycle/thread requirements. |
| Accessible but coupled to native global state | Reuse only after initializing and preserving its required context. |
| Useful behavior beneath a packet handler | Prefer the reachable gameplay service over fabricating a player connection. |
| Serializer requiring native object registries | Reuse only with valid identity/context; otherwise write a small explicit adapter. |
| Private, inseparable or graphics-coupled orchestration | Find another reachable boundary or implement the minimum owned orchestration. |
| Incompatible with the bot-host ownership model | Replace that boundary with an explicit companion operation, preserving required gameplay semantics. |

Reachable does not mean safe: check access, inputs, globals, owner thread,
allocation/lifetime, native initialization and side effects. Do not use reflection
or class shadowing simply to pretend an unsuitable subsystem is reusable.

In particular, do not assume ordinary client packets can be forwarded unchanged.
Their handlers may resolve actors from a native connection's player slots,
assume a local-player singleton, mutate registries or perform transport-specific
authorization. A fabricated `UdpConnection` is not a general engine adapter.

The future protocol may reuse suitable payload codecs and chunk formats without
reusing vanilla login, transport envelopes or actor-resolution rules. Where
native reuse is impractical, implement narrowly scoped original adapters rather
than copying whole decompiled classes.

Maintain a per-capability reuse ledger with:

- Original class/method and exact game fingerprint.
- Reachability and required runtime context.
- Vanilla authority and thread owner.
- Chosen native call or owned adapter.
- Unsupported behavior and cancellation/cleanup requirements.
- Compatibility tests and live integration evidence.

### Companion responsibilities

The companion owns the trusted boundary into the real game server:

1. Authenticate a host and authorize its permitted bot population/operations.
2. Allocate bot actor identities independent of Steam identity and native
   connection-local player slots.
3. Publish chunk baselines, object changes and relevant entity state for each
   subscribed view, with recovery/resynchronization semantics.
4. Grant and revoke simulation ownership explicitly, including zombies.
5. Validate actor/host/session ownership, state freshness and permitted updates.
6. Apply accepted operations on the server simulation thread and use reachable
   native machinery to publish results to ordinary clients.
7. Clean up subscriptions, authority and actors on loss/reconnect according to
   an explicit policy, rather than leaving orphaned simulation owners.

The companion must not become a second independently authoritative world.
Client-like simulation is not permission to accept arbitrary positions, damage
or inventory mutations without validation.

### Future protocol and transport

Separate internal bot observations/actions from both transport adapters:

```text
Bot policy -> View + simulation + actions
                          |
                +---------+----------+
                |                    |
       Vanilla-client adapter   Bot-host adapter
       Non-Steam validation     Companion protocol
```

Define application messages with host session generation, actor/entity identity,
message type, sequence/version and correlation where required. Distinguish:

- Reliable lifecycle, subscriptions, baselines and actions.
- Replaceable high-frequency state updates.
- Confirmed results versus local prediction.
- Authority grants/revocations and baseline recovery.

Do not select `RakNet64` solely because the engine uses it. Verify whether its
wrapper can support an additional peer/listener safely alongside existing native
networking. A conventional transport is also a candidate. Select based on actual
delivery, latency, backpressure and deployment requirements.

API keys may identify hosts later, but use encrypted transport, scoped
permissions, rotation and session/replay protection. Never infer bot trust from a
username prefix, source IP alone or synthetic Steam ID.

### Additional future state machines

Keep these separate from vanilla account admission:

| Machine | Proposed progression |
| --- | --- |
| Host authentication | DISCONNECTED -> AUTHENTICATING -> AUTHORIZED -> DRAINING -> CLOSED |
| Actor lease | UNASSIGNED -> ASSIGNED -> RESTORING -> ACTIVE -> REVOKED / RETIRED |
| View subscription | REQUESTED -> BASELINING -> LIVE -> RESYNC_REQUIRED -> RELEASED |
| Delegated simulation | REMOTE -> GRANTED -> BASELINE_READY -> SIMULATING -> REVOKED |

Host authentication must not automatically mark any actor, view or simulation
authority as ready. Tie grants and messages to session generations so stale work
cannot survive reconnect.

### Deferred acceptance milestones

After the non-Steam foundation:

1. Establish a real authenticated companion connection with one bot identity.
2. Reconstruct one subscribed map area locally and apply incremental changes.
3. Simulate one local actor against that view and publish validated updates.
4. Observe that actor from a normal Steam-connected client.
5. Verify zombie delegation/handoff and loss of the host during simulation.
6. Add multiple actors and overlapping/non-overlapping views, then measure load.

A remotely commanded server-simulated actor may be used as a limited transport
smoke test, but it does not satisfy the selected local-simulation architecture.
Likewise, successful non-Steam client tests do not prove companion integration.

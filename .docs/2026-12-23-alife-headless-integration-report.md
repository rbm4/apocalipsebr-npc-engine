# Project A-Life decision runtime integration

## Objective

Maintain a source fork of Project A-Life (Vice, upstream 1.5.6, minimum game build 42.21.0) inside the standalone NPC engine. The author has granted permission to reuse the Lua code. Java and the native game runtime supply actor identity, observation, locomotion and authoritative gameplay adapters. Lua owns behavioral selection, action intent and the decision state machine of the headless companion.

The original workshop installation remains read-only. The fork is bundled with our Maven artifact, independent of the server mod list and native content checksums. Kahlua compiles the selected source modules at runtime on the session owner. This uses the compiler and interpreter supplied by the same original game archive as the rest of the engine.

## Source import and build

- Source root `src/main/lua/ProjectALife/`. Upstream metadata is preserved in `upstream-mod.info`.
- Retained the static Lua `require` dependency closure of the upstream decision loop, client executor, behavior profiles and companion rules. These are the source reference for subsequent ports. Shared Lua takes precedence for duplicate module paths. The original archive had 6,464 files (382 MB); the retained import has 295 files (9.73 MB), including metadata. Removed the Workshop layout, UI assets, audio assets, animations, scripts and unrelated Lua from the source tree. The original copied tree was relocated to the ignored build directory `target/alife-original-import` for recovery; the Workshop installation was not changed.
- One dynamically assembled dialogue module prefix (`ProjectALife/Talk/Data/ALifeDialogue_`) cannot be closed by static `require` analysis. Optional runtime modules and data referenced through global tables also need explicit dependency audits when enabling their features. The retained closure is a starting point and does not establish that the complete upstream decision loop can boot.
- The upstream `orders` evaluator was extracted from `Behaviours/ALifeModuleTravel.lua` into `Behaviours/ALifeModuleOrders.lua` with its evaluator body preserved. Travel now requires that module. This permits incremental loading without pulling the full zombie-shell combat and group runtime into the initial capability.
- Maven copies the Lua source tree into the JAR under `lua/`. No game JAR or proprietary game standard library is bundled. `ALifeLua` compiles resources with the original game's Kahlua compiler and native standard library (`stdlib.lua`). An actor-owned environment and module cache keep the fork's `ProjectALife` globals separate from server-provided shared Lua and ordinary mod loading. Only explicit required modules execute.
- Select the runtime with `NPC_COMPANION_BEHAVIOR=alife` and the existing companion `engine` command. `roam` remains the default Java brain. `door-probe` remains the native timed-action fixture.

## Architecture and ownership

| Concern | Headless application | Dedicated server |
| --- | --- | --- |
| Behavioral policy | A-Life Lua modules and decision state | Companion lease and authority validation |
| Body | Reconstructed native `IsoPlayer` and detached observations | Authoritative `IsoPlayer`, square membership, presentation |
| Movement | Route planning, Lua intent and existing Java stride | Existing movement limits, native geometry and occupancy validation |
| Physiology | Read authoritative stats and derive behavior priorities | Native physiology scheduler to implement |
| Inventory and combat | Selection and action requests | Native mutation, validation, results and persistence |
| Zombies | Existing delegated native zombie lifecycle | Existing ownership grants, combat and damage authority |
| Persistence | Semantic behavioral memory to implement | Existing player profile and mutation system |

Upstream A-Life uses zombie shells and delegates the decision loop to client owners. The fork preserves the decision algorithms and progressively replaces shell-specific execution with our player adapter. Native game types and direct Lua APIs must be checked for availability before each module is enabled. A-Life's client delegation demonstrates a suitable ownership model, but does not guarantee that its `IsoZombie` methods or full client globals are available for a detached `IsoPlayer` in the headless process.

## First production slice

`CompanionWorldSession.startCycles` creates `ALifeBrain` only in the opt-in mode. That brain loads `HeadlessNPC/Bootstrap.lua` from the shaded artifact. The Lua bootstrap requires the upstream module registry, module rules, switch definitions, behavior profiles and extracted orders module. It builds an actor and evaluates the real upstream order module through `ModuleRegistry.evaluate`. An actor without a feasible destination receives the upstream hold intent. A feasible destination is supplied by the existing Java area-wander planning policy. A Lua move result matching that validated route starts `WalkingSession` and is transmitted through the existing authenticated companion movement exchange.

The first slice exercised order selection with Java-generated route candidates. The standalone `HeadlessNPC/Bootstrap.lua` remains covered as an orders-only regression fixture. Production now uses the decision runtime described below.

## Second production slice — upstream scheduler and decision loop

`ALifeBrain` now requires `HeadlessNPC/DecisionRuntime.lua`. This loads the actual `ALifeDecisionLoop` and its static dependencies, creates and activates the leased actor using the upstream `ActorRegistry`, binds a player observation facade using `Watchdog`, configures native upstream subsystems, and advances `ActionLedger.tick(1)` followed by `DecisionLoop.tick(1)` on the session owner. The Lua actor registry is session-local. The companion lease continues to own the real player body.

The Java area-wander planner is no longer used for A-Life patrol selection. The upstream `Programs.destination` and `SquadTactics.patrolDestination` select goals and maintain patrol progress, while `Movement.begin` has an optional headless action adapter. The adapter submits a same-floor goal to the existing Java collision-aware walking controller, registers an upstream ledger action with a deadline, and reports completion, failure or cancellation. The host can snap a requested goal to a nearby reachable tile. Movement remains subject to native companion server validation. Walking currently supports one pace, so run and sprint intents retain walking execution until gait authority is implemented.

The observation facade exposes native replica coordinates, health and endurance, known standing state and local action status. It also exposes the server-synchronized game clock, including world age, month, nights survived and time of day. Java filters currently streamed zombie replicas by floor, distance (5 tiles) and native line of sight, and exposes the closest contact. `Perception.configure` supplies this contact to the original decision loop. A-Life's engagement policy and survival retreat behavior handle that threat. When combat would otherwise be selected, the headless capability adapter selects the upstream disengagement path. The fork's direct retreat geometry is extracted into a callable helper for the coordinate facade. Optional upstream `getCell()` calls receive an unavailable-cell result until read-only geometry observation is implemented. Native pathfinding and collision queries continue through Java. Ordinary players, non-streamed zombies, acoustic stimuli and authoritative remote injuries still lack observation ports.

`Endurance.tick` has an optional observation adapter. It reads the native `IsoPlayer` endurance and maps it into A-Life's configured endurance range, preserving behavior thresholds without synthetic drain/recovery. The companion currently reads the local replica's physiology, which is restored at admission. Continuous authoritative physiology and synchronization require a separate server and protocol milestone.

The headless runtime now consumes the detached self-care view from the same accepted needs observation. `ALifeSelfCare` prioritizes a bandage request for the lowest bleeding-part bit when an eligible dressing is carried, otherwise maps the Lua drink, food, or rest wish. It uses three-second view freshness, 200 ms polling, cancellation on unsafe movement or threat, and a newer-view gate after terminal results. The server validates the active lease, actor location, exact root item and bleeding body part before commit. DRINK uses native `DrinkFluid` for non-tainted pure water, up to 0.25 L per action; eligible Food drinks and EAT use native `Eat`. BANDAGE applies the native bandage state and one-use item removal; REST applies only the modeled Lua fatigue relief at commit. The runtime does not issue SLEEP or change native asleep/fatigue state.

Combat, other healing, scavenging, search actions that mutate world state, fortification and other gameplay operations require additional server capabilities. The headless runtime switches off the unsupported registered action modules, and its combat entry point refuses attacks before using the upstream native zombie-shell executor. The selected patrol profile, movement, retreat and the limited self-care actions above run through the decision and authority paths. Loading a module through `require` only establishes that it compiles and initializes in the isolated Kahlua environment; it does not establish gameplay readiness.

### Subsystem checks

| Subsystem | Integrated evidence | Remaining work |
| --- | --- | --- |
| Decision dependency loading | Original decision-loop module and recursive `require` load in Kahlua | Audit optional globals and dynamic content when enabling further features |
| Actor lifecycle | Registry creation, activation, watchdog generation binding and decision state lookup | Persist semantic memory and support richer admission metadata |
| Scheduling and programs | Native `DecisionLoop.tick`, `Programs.destination`, and patrol destination selection | Group, assault, scavenging and home programs require their observations/executors |
| Movement and action ledger | Patrol goal, ledger registration, completion, failed routes, rejected-goal patrol advancement, and hold-order cancellation; four autonomous routes completed on the dedicated server | Validate more complex movement, traversal and gait options |
| Perception and survival | Contact input interrupts a patrol, cancels the active ledger action and selects an upstream retreat goal in Kahlua | A controlled live zombie-threat scenario and additional entities, sound, remembered targets and cover |
| Endurance observation | Native-normalized observation drives the original configured maximum without custom metabolism | Continuous native server vitals synchronization |
| Self-care | Deterministic `ALifeSelfCareTest`; fixture coverage for needs relief, replay history and wire observations | Live server acceptance; native sleep/wake and other healing actions remain unsupported |
| Lifecycle cleanup | Upstream decision state forgotten and watchdog unbound in Kahlua; live companion released without cleanup error | Persist semantic memory and extend cancellation to future action types |
| Combat and other action modules | Capability guards, source loading | Native validated attack, equip, loot, other healing and world mutation ports |

## Progress ledger

| Milestone | Status | Required evidence |
| --- | --- | --- |
| Fork source import, Maven packaging and isolated Kahlua loader | Implemented | Package contains actual Lua sources, load errors are reported and actor environments are isolated |
| Upstream registry and order module connected to movement | Implemented and verified on dedicated server | Lua selects move/hold; packaged headless actor receives authoritative movement acceptance |
| Upstream patrol-rest and companion need algorithms | Tested in Kahlua | Scheduled vs. fresh-contact rest, seed duration, need progression, sleep and decision priorities |
| Full decision loop and module dependency audit | Scheduler wired and verified on dedicated server; static dependencies loaded | Integrated patrol, retreat, registry and ledger tests passed; dynamic dependencies and unsupported action capabilities remain pending |
| Native player physiology | Pending | Validate vanilla `calculateStats`, `Nutrition.update`, `BodyDamage.Update`, bandages, fitness and sleep dependencies/order on the server, including movement and game-clock multipliers. Use one update owner, avoid duplicate endurance progression and unsafe UDP-dependent side effects. |
| Authoritative observations | Partial | Native local health/endurance and visible streamed zombie contact wired; stream authoritative vitals, injuries, inventory, nearby players and remaining zombies, sound and combat signals |
| Survival and native action execution | Pending | A-Life survival policy chooses food, drink, rest and treatment; server validates and performs each action and returns authoritative state |
| Combat and tactics | Pending | Evaluate fear, retreat, cover, melee and firearm decisions in Lua; resolve attacks with the server's native authority |
| Social and group behavior | Pending | Multiple companion actors, faction policy, formation, dialogue and persisted semantic memories |
| Advanced world and vehicle capabilities | Pending | Scavenging, fortification, vehicle access and driving through measured, validated actions |

## Verification

`ALifeLuaTest` loads the production packaged resources through the same `ALifeLua` interpreter used by `ALifeBrain`. Tests execute real upstream algorithms and assert order selection, generation and expiry checks, follow catch-up pace, registry disabling, patrol-rest timing, companion needs and interpreter isolation. They do not grant gameplay authority to the Lua test inputs.

Run on Windows using the configured original game installation:

```powershell
mvn -Dtest=ALifeLuaTest test
mvn package
mvn verify -Pserver-bridge-integration '-Dit.test=CompanionServerIT#bundledALifeDecisionLoopMovesAnAdmittedCompanion' '-Dpz.it.agent.jar=Z:/git/Github/apocalipsebr-zomboid-patches/target/apocbr-agent.jar'
```

The opt-in `CompanionServerIT` scenario uses the existing isolated dedicated-server fixture and checks packaged host admission, A-Life initialization, Lua-selected movement, native stride, server acceptance, route completion and release. The tests target the original 42.23.0 archive (`88987df1947615122ef2e565f16ea61ad8c090e32107efed7511416ca45e436f`).

### Initial results

- Focused Kahlua suite: 4 passed.
- Full Maven unit suite: 23 passed.
- Shaded JAR: built successfully, with 296 Lua source files and upstream metadata under `lua/`.
- Dedicated-server scenario: 1 passed, no failures, errors or skips (160.8 seconds, Windows, non-Steam isolated fixture).
- The companion initialized its bundled Lua brain, selected movement, used native stride, received server movement acceptance, reached multiple destinations, released its Lua controller and world, and shut down cleanly with the dedicated server.
- Evidence: `target/server-bridge-integration/non-steam-1598629357625876933/alife-brain.log`, `server.log` in the same run, and `target/failsafe-bridge-non-steam/TEST-cloud.apocalipse.pz.npc.integration.CompanionServerIT.xml`.
- At the initial milestone, persistent-account physiology and the complete upstream decision loop were still pending. The dedicated-server fixture exercised a lease-backed non-persistent companion and established the movement integration independently of the PostgreSQL account path.

### Upstream scheduler validation

- The expanded Kahlua suite validates the full decision-loop load, actor-registry binding, upstream autonomous patrol, action-ledger completion, failure and cancellation, rejected-goal patrol advancement, native endurance conversion, hold orders, and threat-triggered patrol interruption with retreat geometry. Existing source-algorithm assertions remain in the suite.
- First dedicated-server run `non-steam-8980871638688107315` passed its movement and release assertions (124.6 seconds). The native game log showed repeated protected-call exceptions from incomplete shell and clock observations, so this was insufficient as acceptance evidence. Added shell ground/locomotion observations, explicit unavailable-cell access and a server-clock facade. Tests now instrument the real Lua `pcall` to require zero caught exceptions in the exercised full-loop scenarios.
- Full Maven unit suite: 28 passed, including 9 real Kahlua tests, no failures or errors. Shaded JAR built successfully.
- The stricter real dedicated-server test `CompanionServerIT#bundledALifeDecisionLoopMovesAnAdmittedCompanion` passed (124.6 seconds, Windows, non-Steam isolated fixture). The packaged companion produced `ALIFE_DECISION_LOOP_READY`, transitioned between upstream patrol and idle states, received 106 accepted movement responses, completed four autonomous patrol routes and released its controller and streamed world. There were zero `KahluaThread.luaMainloop` exceptions after A-Life initialization and no cleanup failure.
- Evidence: `target/server-bridge-integration/non-steam-13649744372731128259/alife-brain.log`, `server.log` in the same run, and `target/failsafe-bridge-non-steam/TEST-cloud.apocalipse.pz.npc.integration.CompanionServerIT.xml`. The live scenario proves the patrol execution path. Retreat interruption is verified through the real scheduler with controlled Lua observations, rather than a forced live zombie encounter.

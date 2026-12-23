# Handoff: A-Life headless NPC behavior and gameplay integration

**Status:** The upstream A-Life decision scheduler is operational in the headless client. Walking is the only general-purpose physical action currently exposed to that scheduler. The next implementation stage should connect the remaining observation and gameplay capabilities while preserving the server as the authoritative owner of the companion character.

## 1. Project and runtime context

- Headless host: `Z:/git/Github/apocalipsebr-npc-engine`
- Dedicated-server agent: `Z:/git/Github/apocalipsebr-zomboid-patches`
- Target game: Project Zomboid B42.23.0, original archive SHA-256 `88987df1947615122ef2e565f16ea61ad8c090e32107efed7511416ca45e436f`.
- A-Life upstream: Project A-Life by Vice, version 1.5.6. The author has authorized reuse. The maintained fork is in `src/main/lua/ProjectALife` and is packaged by Maven under `lua/` in the shaded engine JAR. The installed Workshop mod remains untouched.
- Production selection: companion transport in `engine` mode with `NPC_COMPANION_BEHAVIOR=alife`. The local companion launches point their content cache to `Z:/ApocBR/NpcCompanion/content-cache`.
- Historical implementation details and evidence are in the [A-Life integration report](2026-12-23-alife-headless-integration-report.md). Networking and content contracts are in the [companion protocol guide](npc-companion-protocol-v10.md).

The current handoff covers the source state after the content-cache migration, resumable downloads and heartbeat changes. The latest cache log found for the user's current run, `npc-11956225465482015948.log`, was empty at inspection. The user's observation that the NPC walks is consistent with the source and the earlier dedicated-server acceptance test. No additional behavior from that particular live run was established by its logs.

## 2. What the NPC can do today

| Capability | Status in the connected headless NPC |
| --- | --- |
| Autonomous patrol | A-Life selects destinations around the admission location using its upstream patrol program. |
| Idle between patrols | A-Life owns the cooldown and state transitions. |
| Walking | Java checks the native geometry, follows the route and sends server-validated movement samples. |
| Route failures | Failed routes settle the upstream action ledger; rejected patrol goals advance the upstream patrol point. |
| Movement cancellation | An action may interrupt and cancel the current route; Java publishes a stationary prediction. |
| Zombie contact | The closest live, visible, same-floor streamed zombie inside five tiles supplies the threat observation. |
| Retreat | A-Life's engagement and survival logic can select a retreat destination and interrupt patrol. The controlled-observation Kahlua test passes; a forced live zombie encounter remains unverified. The physical retreat uses walking pace. |
| Look at condition and time | A-Life receives the local `IsoPlayer` replica's health/endurance and synchronized world clock. Those values do not establish complete ongoing physiological progression. |
| Orders | Upstream hold, patrol and follow policies are available. The Lua runtime exposes an `order` function; the production Java brain has no command ingress connected to it. |
| World interaction | Existing companion door/timed-action probe and typed door protocol work as separate capabilities. A-Life's action ledger has no door entry point. |
| Zombie coexistence | The connection separately executes the native update lifecycle for delegated zombies. This is a world simulation capability of the headless host. |

The current behavior can therefore be summarized as **autonomous area patrol, walking, idle, and limited threat-driven retreat**. The Lua brain already owns the choice of destination. Other human gameplay actions remain disconnected.

### Why walking dominates

The production runtime creates one actor with `profileId = "headless"`, `factionId = "headless"`, `memory.behaviorProfile = "patrol"`, a home anchor equal to the admission position, and `patrolRadius = 8`. The upstream patrol profile favors a route around that anchor. No actual faction, companion orders, inventory needs, supplies, sound stimuli or nearby players are supplied to it. The only physical callbacks from Java are `start`, `status` and `cancel` for movement. `canAttack = false` prevents native zombie-shell attack execution, and run/sprint requests currently use the walking actuator.

The following module IDs are explicitly switched off in `HeadlessNPC/DecisionRuntime.lua` because their required authority ports do not exist: `healing`, `medic`, `scavenge`, `activity`, `search`, `fortify`, `gunner`. Other registered overlays can also be disallowed by the patrol profile, lack of a primary doctrine, missing group membership, unavailable observations or absent context. Merely selecting `test_all` or enabling the module switches would expose unverified shell operations and would not deliver functional gameplay.

## 3. Actual execution flow and contracts

```mermaid
flowchart TD
    A[Companion session owner] --> B[ALifeBrain tick]
    B --> C[HeadlessNPC DecisionRuntime]
    C --> D[ActorRegistry and Watchdog]
    C --> E[ActionLedger tick]
    C --> F[ALifeDecisionLoop tick]
    F --> G[Profiles, modules, routines, tactics, survival]
    G --> H[Movement.begin adapter]
    H --> I[Java start/status/cancel callbacks]
    I --> J[WalkingSession]
    J --> K[Companion movement protocol]
    K --> L[Server movement validation and presentation]
```

| Boundary | Implementation and evidence |
| --- | --- |
| Select behavior | `ConnectionConfig.CompanionBehavior` parses `alife`; `CompanionWorldSession.startCycles()` creates `ALifeBrain`. |
| Isolated Lua runtime | `content/ALifeLua.java` uses the original game Kahlua compiler and standard library, bundled-resource `require`, and a per-actor environment/cache. It does not expose the global game Lua environment automatically. |
| Actor lifetime | `HeadlessNPC/DecisionRuntime.lua` creates, spawns and activates the real upstream `ActorRegistry` record; `Watchdog.bind` associates the observation facade and generation. |
| Decision tick | `ActionLedger.tick(1)` and `ALifeDecisionLoop.tick(1)` run on the native owner. The session currently gates brain ticks while a movement reply is outstanding; local predicted walking can continue in that interval. |
| Existing adapters | `Movement.configure().begin`, `Perception.configure().findThreat`, `Survival.directRetreatTarget`, `Endurance.configure().read`, `Decisions.configure().canAttack` and `immediateThreat`. These fork additions retain the default upstream paths for callers without the adapter. |
| Action state | The current Lua ledger action has a unique operation ID, deadline, status callback and cancel callback. Its recovery count is zero. `WalkingSession` reports completion/failure back into the Lua ledger. |
| Native movement | `ALifeBrain.start` accepts finite same-floor coordinates up to 24 tiles from current position, finds a reachable target within two tiles of the goal, then starts the Java walking controller. |
| Observation facade | Lua sees copied coordinates, health/endurance, route status, a private mod-data table, local animation-variable values, a read-only clock and at most one zombie contact. `getCell`, `getCurrentSquare`, `getSquare` and `getBuilding` return unavailable results at present. Lua variable writes remain inside the facade. |
| Shutdown | Cancel active ledger action, forget the upstream decision state, unbind Watchdog and cancel the walking controller. Semantic memory is session-local. |

Useful entry points on the Java side are [ALifeBrain.java](../src/main/java/cloud/apocalipse/pz/npc/session/ALifeBrain.java), [CompanionWorldSession.java](../src/main/java/cloud/apocalipse/pz/npc/session/CompanionWorldSession.java), [WalkingSession.java](../src/main/java/cloud/apocalipse/pz/npc/session/WalkingSession.java), [GameplaySession.java](../src/main/java/cloud/apocalipse/pz/npc/session/GameplaySession.java) and [ALifeLua.java](../src/main/java/cloud/apocalipse/pz/npc/content/ALifeLua.java).

On the Lua side start with [DecisionRuntime.lua](../src/main/lua/HeadlessNPC/DecisionRuntime.lua), [ALifeDecisionLoop.lua](../src/main/lua/ProjectALife/Decisions/ALifeDecisionLoop.lua), [ALifeModuleRegistry.lua](../src/main/lua/ProjectALife/Behaviours/ALifeModuleRegistry.lua), [ALifeActionLedger.lua](../src/main/lua/ProjectALife/Core/ALifeActionLedger.lua) and [ALifeBehaviorProfiles.lua](../src/main/lua/ProjectALife/Records/ALifeBehaviorProfiles.lua).

## 4. Server authority and physiology gap

The server application admits companions through `features/npcbridge/CompanionActors.java` and the existing `ServerHumanFactory.spawnCompanion`. The real `IsoPlayer` body is detached from the moving-object scheduler (`ServerHuman.initializePlayer` removes it from cell add/object lists and sets `remote = true`, `playerIndex = -1`). Companion map relevance, native viewer presentation, accepted movement, zombie strikes and persistence are maintained on the server owner thread.

The current factory update loop still maintains the detached body and performs server-side NPC presentation and supporting systems. Persistent player accounts bypass both `human.physiology.update(now)` and `human.activity.update(...)` in `ServerHumanFactory.tick`. Non-persistent companions take the other branch, so they can still run server NPC physiology/behavior infrastructure even though the headless client also controls them. This is a lifecycle/ownership issue to resolve independently of whether the account is backed by PostgreSQL. The companion spawn currently uses a stationary server profile.

Native player physiology is incomplete because the companion body is outside the vanilla `IsoPlayer.update()` lifecycle. `ServerHumanPhysiology` currently advances custom NPC endurance with zero hunger/thirst/fatigue progression, and its projection bypasses persistent accounts. Direct zombie attacks can invoke `BodyDamage.AddRandomDamageFromZombie` through `ServerHumanZombieVictims`, but the recurring native injury and metabolism routines are still missing. The headless Lua facade reads admission-restored local health and endurance, so those observations cannot be treated as current authoritative server vitals after a long session. `BodyDamage.Update`, `IsoPlayer.calculateStats`, `Nutrition.update`, `Fitness.update`, sleep and bandage routines must be evaluated against the exact vanilla 42.23.0 call order and server/client guards. Use a recurring companion-specific server lifecycle, with one owner for each native stat, before enabling needs-based simulation.

Existing V10 protocol capabilities are `ACTOR_MOVEMENT`, `ACTOR_DOOR`, `ZOMBIE_EXCHANGE`, `WORLD_CHUNK`, `WORLD_TIME`, and bounded allowlisted `MOD_COMMAND` requests. There is no general observation stream, typed player attack, item transfer, equipment, consumption, treatment, sleep or vehicle action protocol yet. The mod command bridge is useful for explicitly exported extension routes; it is not a generic authority for arbitrary Lua mutations.

Server-side reuse candidates in `apocalipsebr-zomboid-patches/src/main/java/cloud/apocalipse/pz/agent/features/npc/` include `ServerHumanMovement`, `ServerHumanPerception`, `ServerHumanCombat`, `ServerHumanCombatNetwork`, `ServerHumanInventory`, `ServerHumanHealing`, `ServerHumanZombieVictims`, `ServerHumanSeating`, `ServerHumanDialogue` and `ServerHumanTrading`. These are existing NPC implementations with their own assumptions. For example, `ServerHumanInventory` currently initializes a limited NPC combat loadout. Each adapter needs to be checked for persistent-player data, lease identity, native validation and mutation persistence before reuse. `features/postgres/player/PlayerRuntime` and `PlayerMutations` provide existing persistent player state tracking.

## 5. A-Life subsystem inventory and implementation backlog

The upstream fork contains the following decision logic worth reusing. Loading the modules and their static dependencies does not establish that their native zombie-shell actuator calls work with an `IsoPlayer` facade. Enable each capability only when its observation, action result and cancellation boundaries are connected. Some optional modules/data are outside the retained static dependency closure; recover the required upstream files from the original Workshop copy, with provenance, when necessary.

| Subsystem | Retained A-Life code and policy to reuse | Missing integration |
| --- | --- | --- |
| Orders and patrol profiles | `ALifeModuleOrders`, `ALifeModuleTravel`, `ALifeBehaviorProfiles`, `ALifeRoutines`, `ALifeSquadTactics` | Java order ingress, configurable stable profile, persisted anchor and direct orders. A-Life's `patrol`, `scavenger`, `squad`, `seek_destroy` and `manhunt` profiles already exist; choose only modes with supported capabilities. |
| Threat perception and memory | `ALifePerception`, `ALifeInvestigation`, `ALifeClues`, `ALifeKnowledge`, `ALifeCaution`, `ALifeRelations` | Authoritative visible/contact entities, world geometry, sound and damage observations, stable identities and disappearance/expiry. The current adapter returns one nearby zombie and no players. |
| Flight and tactical movement | `ALifeSurvival`, `ALifeEngagementPolicy`, `ALifeModuleFear`, `ALifeModuleHordeRetreat`, `ALifeModuleWithdraw`, `ALifeModuleCover`, `ALifeModuleStrafe` | Real feared/threatened state, crowd counts, target path and cover observations, pace/stance, safe same-floor escape, server-confirmed movement failures. |
| Traversal and presentation | `ALifeMovement`, `ALifeAnimations`, `ALifeModuleStances` | Walk/run/sprint/sneak and validated movement limits, doors, windows, stairs, turning, crouching, sitting, aiming and action animation. Reuse existing native stride and server presentation. |
| Physiology and needs | `ALifeCompanionRules.needWish`, `ALifeEndurance`, `ALifeModulePatrolRest` | Feed actual native player vitals, not A-Life's zombie-shell metabolism. Native stats, nutrition, body parts, injury and sleep updates plus authoritative snapshots. Distinguish patrol-rest policy from full native sleep. |
| Consumables and self-care | `ALifeCompanionRules`, `ALifeModuleHealing`, health/injury policies | Enumerate real inventory, choose food/drink/treatment, issue native timed actions with validated effect and consumption. Healing actions currently disabled. |
| Combat | `ALifeCombat`, `ALifeCombatCore`, `ALifeCombatApproach`, `ALifeCombatDiscipline`, `ALifeCombatFire`, `ALifeModuleGunner`, `ALifeModuleCover` | Target observations, weapon loadout, equipment, aim and stance, native player attack execution, server hit resolution, reload/ammo, damage/death feedback. `canAttack` currently false. |
| Scavenging and exploration | `ALifeScavenging`, `ALifeModuleScavengeRun`, `ALifeModuleSearch`, `ALifeClues` | Read-only squares/buildings/containers/items including stable IDs, open interactions, server-reserved transfer, full/changed/vanished outcomes, safe search plans. |
| Group and social behavior | `ALifeModuleTravel`, `ALifeSquadTactics`, `ALifeModuleLeader`, `ALifeRelations`, dialogue/knowledge modules | Multiple visible companions, stable identities, commands, group membership, faction relation policy, dialogue/trade actions, persistent social/semantic memory. |
| Activities, construction and travel | `ALifeModuleActivity`, `ALifeModuleFortify`, driving/route modules | Native action capability ports, materials/recipes, object revisions, vehicle state, enter/exit/drive validation. Lower priority than basic survival and combat. |

## 6. Recommended implementation order and acceptance gates

### P0. Clarify companion authority and expose live observations

**Owners:** both repos, server simulation owner, headless native owner.

1. Track headless-controlled ownership through the companion lease, independently of the persistent-account flag. Audit `ServerHumanFactory` and its lifecycle hooks for autonomous server activity, custom physiology, movement modifiers and presentation. Preserve ordinary player and existing server NPC behavior.
2. Add bounded versioned companion observations with authoritative physiology, alive/dead status, gait/condition and stable IDs of relevant players and zombies. Include server-owned and ordinary-client-owned zombies as observations without granting the headless host simulation ownership. Add incremental inventory and world-object views as their respective actions require them.
3. Pass observation age and actor generation through the Lua adapter. Distinguish an unavailable/expired observation from an observed empty area or safe, healthy state. Use actual current position and condition data and retain the Lua decision loop on the session's native owner.
4. Ensure action cancellation and new observations can be processed during network round trips without violating movement synchronization or the authoritative lease.

**Acceptance:** an admitted headless NPC with a persistent account and an account-free fixture both have the intended decision owner. Changes in health, wounds, endurance, visibility and zombie ownership arrive as correct snapshots. A deliberately stale generation or out-of-view entity is rejected. Build an isolated live test with a visible, nearby zombie to verify that a real patrol is cancelled, a retreat is selected, movement is accepted, and the companion stays responsive when the contact disappears. Verify zero recurring protected Lua errors.

### P1. Generalize the action ledger and movement execution

**Owners:** headless actuator and existing server companion bridge.

1. Introduce a typed action request/result lifecycle using the existing companion generation and operation identity. Reuse server action implementations where applicable. A single action must have an explicit accepted/running, complete, failed or cancelled outcome; retries must be idempotent; server validates current actor, generation, target, reachability, inventory/effects and timing.
2. Extend the `DecisionRuntime` callback table with capabilities by feature, while keeping upstream policy and `ActionLedger` able to schedule, cancel and settle them. Avoid mutating a detached Lua facade or its Java replica as proof of authoritative action success.
3. Connect run, sprint, sneak and stopping through the native locomotion and presentation paths with server-side speed validation. Add turn/face and door action requests, reusing the verified `GameplaySession`/`ACTOR_DOOR` path. Then allow stairs, windows and more complex traversal through existing server traversal adapters.
4. Connect the runtime `order` method to a trusted headless control channel. Add hold, patrol anchor, follow, and debug inspection of active profile/module/state. Keep order validation and action cancellation at the correct owner boundary. Configure profiles by explicit registered profile IDs.

**Acceptance:** a connected companion patrols at the requested supported gait, stops after an explicit hold/cancellation, opens a door using an upstream selected route, resumes beyond it, and shows correct presentation to a regular multiplayer observer. Rejections, disconnects and interrupted actions release ownership and cannot commit mutations twice.

### P2. Vanilla physiology and survival

**Owners:** dedicated server for physiological mutation, headless Lua for choices.

1. Trace the selected B42.23.0 vanilla code for movement-based endurance, `calculateStats`, `BodyDamage.Update`, nutrition, health, temperature, bandages, fitness and sleep, including server options, game-clock multipliers, update order and connection-sensitive effects. Implement the required recurring native routines on the detached headless body's server lifecycle with no double advancement. Audit the player persistence capture after native changes.
2. Stream authoritative vitals and inventory to the headless replica; expose the appropriate normalized values (and units) to A-Life. Keep A-Life's need thresholds and policy logic, adapting `ALifeCompanionRules.needWish` to native stats rather than calling its custom `needsAt` metabolism. Keep A-Life's `Endurance.read` observation adapter.
3. Provide validated native consume food/drink, rest/sleep and treatment actions. Use inventory item identity and server-side timed-action semantics so the physiological effect and consumed amount are committed together. Enable healing/medic/patrol-rest behaviors only for supported contexts.

**Acceptance:** a native hunger/thirst threshold triggers autonomous consumption, with a real inventory decrement and native stats/nutrition effect. A wounded NPC treats an actual body part and subsequent bleeding/bandage progression matches native rules. Endurance decreases/recoveries follow activity; fake client stats and duplicate requests do not mutate the server body. Restore the same character after disconnect and confirm persisted values. Compare deterministic, matched circumstances against a regular multiplayer `IsoPlayer`.

### P3. Combat and tactical behavior

**Owners:** headless decision loop, server-authoritative native attack executor.

1. Expose actual equipment, ammo, target identity/type, visibility, weapon range, attack cooldown and reaction observations. Connect equip, reload, attack, shove and other supported native actions to authoritative execution. Audit existing `ServerHumanCombat`/`CombatNetwork` and inventory logic against persistent `IsoPlayer` behavior before adapting.
2. Adapt the A-Life combat execution boundary before allowing `canAttack` or combat modules. Reuse engagement policy, fear, withdraw, approach, cover, gun discipline and weapon-selection rules. Retain headless authority for tactic selection and server authority over hits/injuries/death, including zombie ownership transitions. Use an explicit fallback when the requested action is unavailable.
3. Integrate animation events and attacker/victim state feedback to settle the Lua ledger. Permit tactical paths and poses only when implemented in the movement/action capabilities.

**Acceptance:** a real companion elects to attack a visible zombie that is within native validated range, equips and uses a real weapon, produces a single server-authoritative hit and appropriate observer animation; misses and invalid/duplicate requests do not alter health. Low endurance, obstruction or out-of-ammo conditions select the upstream disengagement path and cancel in-flight attacks. Add a firearm scenario after melee, including reload, ammunition and aiming validation.

### P4. Scavenging, group behavior and activities

**Owners:** Lua plans and server interaction services.

1. Add a bounded read-only spatial observation adapter for `getCell`/square/room/building/container semantics or explicit query functions that satisfy the upstream clue, search and scavenging planners. Stream identifiers, observed items and revisions, with server validation and transaction-safe inventory transfers.
2. Enable scavenger/search profiles with real container use, food/drink priorities and a persistent inventory. Add group identities and observations for multi-companion planning, faction policy, formation/regrouping, leader orders, dialogue and trade. Keep semantic memory persisted under the owner-defined companion identity and validate reloads.
3. Extend activity and fortification modules, then vehicle workflows, only as the relevant native validated actions and observations become available.

**Acceptance:** a scavenger detects and reaches a real container, obtains an item atomically, and updates its goal/inventory as the server changes the container. Two leased companions can follow a leader and regroup after separation while preserving individual action ownership. The same semantic memory survives reconnect without duplicating actions or inventory. Each further action gets an actual observer/server acceptance scenario.

## 7. Tests and evidence for the next engineer

Use Java 25 and the game's original JAR; do not stage test-only authority routes in production. The existing unit suite runs real Kahlua from the game archive and loads the same source packaged with the headless engine. `ALifeLuaTest` covers source dependency initialization, actor binding, autonomous patrol, order decisions, failed/rejected routes, ledger completion/cancellation, retreat under controlled contact, endurance observation, original patrol-rest/needs algorithms and interpreter isolation. It instruments protected calls in the full-loop scenarios to detect missing facade methods that the upstream Lua would otherwise catch and the native engine would log repeatedly.

The previously verified dedicated-server movement run was `target/server-bridge-integration/non-steam-13649744372731128259/` (106 accepted updates, four completed patrol routes, zero Kahlua mainloop exceptions after admission). Its test is `CompanionServerIT#bundledALifeDecisionLoopMovesAnAdmittedCompanion`. It demonstrates the packaged Lua scheduler with a real detached companion; it does not prove a persistent-account physiological lifecycle, retreat against a forced live threat, combat, looting or social behavior.

The latest Maven verification in this repository reported 31 unit tests and one isolated server integration test for resumable content, heartbeat behavior, corrupted-prefix retry and archive reuse. That fixture was `target/server-bridge-integration/non-steam-5294793823050909589/`. Current handoff inspection did not rerun the gameplay suite. Preserve both sets of evidence as separate scenarios; Failsafe's current summary may reflect only the most recent focused run.

```powershell
mvn -Dtest=ALifeLuaTest test
mvn package
mvn verify -Pserver-bridge-integration '-Dit.test=CompanionServerIT#bundledALifeDecisionLoopMovesAnAdmittedCompanion' '-Dpz.it.agent.jar=Z:/git/Github/apocalipsebr-zomboid-patches/target/apocbr-agent.jar'
```

Use each repository's own build and validation conventions. When adding a capability to the wire contract, update both the host and agent codecs and shared golden fixtures. Validate the transformed original game entry points in the agent repo and add a scoped live assertion. Reuse `CompanionServerIT`'s isolated server, fixture mod and packaged companion child, rather than connecting tests to the production account or database. Native and server mutation tests should validate actual gameplay state, not log markers alone.

## 8. Immediate handoff target

The next practical milestone is a **live, survival-aware companion** that independently perceives a real nearby zombie, retreats at an appropriate pace, and responds to genuine physiological needs. Begin with the authoritative observation/ownership changes (P0), then connect bounded movement/action execution (P1) and native physiology/consumables (P2). This gives A-Life useful decisions beyond patrol without replacing its existing Lua state machine or implementing unsupported zombie-shell actions locally. Combat (P3) then reuses the same observation, action ledger and server authority contract.

# A-Life NPC implementation milestones

This plan sequences the [A-Life brain handoff](2026-12-23-alife-npc-brain-handoff.md) into independently verifiable changes for the headless NPC engine and the dedicated-server agent. The bundled A-Life Lua fork selects behavior, the headless Java engine runs the Lua scheduler and actuators on its session owner, and the dedicated server owns the companion body, validates requests and commits gameplay mutations.

Implement one milestone at a time. Close each milestone with its acceptance evidence before starting the next. Keep upstream modules gated by the observations and actions verified for their supported contexts. The packaged patrol integration test is the starting baseline. Live retreat and native player physiology still have their own acceptance gates.

## 1. Companion lease owns behavior

**Scope.** In `apocalipsebr-zomboid-patches`, trace admission and release in `CompanionActors` through `ServerHumanFactory`. Represent headless control as part of the companion lifecycle for both persistent and account-free companions. Gate server autonomous activity and custom NPC physiology on control ownership. Audit movement and presentation hooks for competing behavior while preserving server-side zombie damage, presentation and persistence.

**Done when.** Persistent and account-free companions have one decision owner, ordinary player and server NPC behavior passes regression checks, and disconnect or lease replacement retires the old owner. A packaged A-Life companion still patrols with server-accepted movement. Native physiology is implemented in milestone 6.

**Verification.** Implemented through ActorAcquire control mode in both repos. The original B42.23.0 dedicated-server fixtures `bundledALifeDecisionLoopMovesAnAdmittedCompanion` and `bundledALifeDecisionLoopMovesAPersistentCompanion` both passed. Each completed an A-Life patrol with accepted movement, preserved a server-set thirst value through a game-clock tick, and released the actor on disconnect. The account-backed run used a disposable PostgreSQL database with the manager's runtime schema. The agent's focused hook and protocol suite also passed.

## 2. Authoritative observations and live retreat

**Scope.** Add a bounded, versioned observation contract across both repos. Feed the A-Life runtime server-confirmed position, live/dead state, available health, wound and endurance values, and visible contacts with stable IDs. Include visible zombies regardless of simulation owner. Carry lease generation and observation age into Lua, with distinct states for expired data and a fresh empty view. Keep observation delivery and cancellation responsive during movement acknowledgements.

**Done when.** A nearby live zombie interrupts a real patrol, Lua chooses a retreat at the currently supported walking pace, and the server accepts the route. Contact disappearance settles the threat state. Out-of-view contacts and old generations are excluded, available vitals reflect server changes, and the scenario runs without recurring protected Lua errors.

**Verification.** `CompanionServerIT#bundledALifeRetreatsFromADelegatedZombie` passed against the packaged agent and original B42.23.0 server in fixture `non-steam-15321249619665570973`. The server delegated the spawned zombie, A-Life interrupted an active patrol, and the server confirmed the stop followed by walking steps away. Removing the zombie cleared the contact and patrol resumed without recurring Kahlua errors. The wire and Lua tests cover stale generations, out-of-range or wrong-floor contact data, unavailable observations and supplied vitals. Ordinary-client-owned contacts and changing wounds still lack dedicated live scenarios.

## 3. Typed actions and door traversal

**Scope.** Extend the Java callbacks and upstream action ledger with lease-scoped operation IDs and accepted, running, completed, failed and cancelled results. Define retry, cancellation, timeout and reconnect behavior. Use an A-Life-selected route through a door as the first world-action integration, reusing `GameplaySession` and `ACTOR_DOOR` where their contracts fit.

**Done when.** A companion opens a real door and resumes the route beyond it. A regular multiplayer observer sees the interaction. Invalid, retried, interrupted and disconnected requests settle cleanly and the same operation can commit its effect at most once.

**Verification.** `CompanionServerIT#bundledALifeOpensRouteDoorAndResumesAfterConfirmation` passed against the packaged agent and original B42.23.0 server in fixture `non-steam-7414306859114534902`. The first patrol leg opened a fixture door and an existing map door, then finished on its original route. The regular RakNet observer received the native door updates. The agent replay test covers duplicate success and failure results and rejection of stale or conflicting IDs. Interruptions during a dispatched door request have no separate live scenario.

## 4. Gaits, facing and tactical retreat

**Scope.** Add supported walking, running, sprinting and sneaking through native locomotion, with server speed validation, stopping and observer presentation. Add facing and the stance inputs required by supported tactics. Extend threat observations with crowd counts and usable geometry as needed by retreat and cover policy. Connect stairs and windows through verified traversal adapters.

**Done when.** A visible threat drives A-Life to choose a supported faster retreat when appropriate. Movement limits and cancellation work at each supported gait, observer presentation matches accepted state, and stairs and windows each pass their own route scenario.

**Gait verification.** Both isolated B42.23.0 tests passed. In `non-steam-1441544540802558676`, the companion walked at 2.36 tiles per second, sprinted away from a delegated zombie at 6.35 tiles per second, then resumed patrol. In `non-steam-3978347005686961881`, an ordinary RakNet observer received the companion's sneak flag at 1.5 tiles per second. The Lua tests cover selecting a run for a more distant threat and transitioning from a sprint to a run. Server tests cover the native gait flags and the time and distance budgets for all four gaits. Stair and window traversal and cover tactics remain open.

## 5. Orders and behavior profile selection

**Scope.** Connect the existing Lua `order` entry point to trusted control ingress. Support hold, patrol anchor and follow. Select profiles by registered ID and supported capabilities. Establish how the configured profile, anchor and direct orders restore across reconnect. Expose the active order, profile, module and action state for inspection.

**Done when.** Hold stops an active route, a new anchor changes the patrol area, and follow tracks an eligible leader and handles loss of contact. An authorized reconnect restores the intended configuration and orders. Unsupported profiles and unauthorized or stale orders are rejected.

**Verification.** `CompanionServerIT#bundledALifeAcceptsLocalOrdersAndRestoresProfileAndAnchor` passed against the original B42.23.0 server in fixture `non-steam-7201795500283012653`. Local stdin stopped an active patrol, applied a new anchor, selected `roam`, and rejected an unsupported profile. A new lease restored the profile, anchor and hold order. The companion followed a regular multiplayer player with server-accepted movement, then held after the player disconnected. Lua tests cover retargeting as the observed leader moves. The control queue belongs to one local process and generation. The saved operator settings restore intentionally through the companion cache.

**Zombie-contact regression.** During post-milestone testing, a zombie attacking an A-Life companion produced recurring protected Kahlua errors. `ALifeLuaTest#injuredActorWithBlockedRetreatKeepsProcessingZombieContact` reproduced `Method name is null` in `forwardXY` when an injured companion could not retreat. The upstream recovery path tried native shell facing against the observation facade. Movement-only recovery now retries retreat from the authoritative contact view after its cooldown. Body unavailability also stops any active host route that survives watchdog-protected ledger cancellation. The regression covers a sustained blocked escape, a subsequently accepted route, movement failure, knockdown, threat disappearance and death. All 42 engine tests passed against B42.23.0. The packaged `bundledALifeRetreatsFromADelegatedZombie` scenario also passed in `non-steam-13765773487854272975`, with server-accepted sprint, threat removal and patrol resumption without recurring Kahlua errors. The server's existing native zombie victim damage path remains in use. A dedicated live attack scenario that asserts a real wound reaches Lua and exercises blocked escape is still required to close the incoming-damage verification gap before expanding physiology and combat.

**Facing and incoming combat follow-up.** Protocol v11 and observation v4 carry the native actor and contact facing angles and the server's zombie target flag. The Lua facade reads the server orientation and requests the existing native `IsoPlayer` rotation through a stationary movement sample. The server confirms the result in its next observation. Recovery uses the upstream nearest-zombie facing and pressure checks with the observed contact list. A movement-only companion respects the recovery cooldown even at contact range. Delegated zombie replicas resume a known native target through the native pathfinder and stop at the contact boundary pending revocation. The server accepts the validated final approach step before releasing the roaming grant, and releases already targeted nearby zombies to native encounter authority. A-Life admission uses an explicit vulnerable idle profile. The native damage projection preserves its other native stats. The prior God Mode default and the window-thumping fixture prevented the first live wound attempts from satisfying the acceptance gate. The direct Lua test now asserts actual facing toward the pursuing contact as well as route recovery. The full engine suite and the focused agent suite passed with the updated wire and profile contract.

**Incoming damage verification.** `CompanionServerIT#bundledALifeFacesAndReceivesNativeZombieDamageDuringBlockedEscape` passed against the original B42.23.0 archive and both packaged v11 artifacts in `non-steam-4926794829567219477`. The fixture denied locomotion through the real server movement validator while allowing stationary facing. Zombie 5811 was delegated to the headless simulator, then acquired a native target and transferred to server encounter authority. A native bite reduced the companion's body health to 94.4791, with one wounded and one bleeding part visible in the Lua tick. The server retained thirst at 0.375. The host confirmed successive native rotations, cleared the removed zombie contact, and resumed server-accepted walking at 2.36 tiles per second. The run contained neither protected Lua errors nor Kahlua stack-trace exceptions. A preceding long-duration attack produced repeated authoritative wounds and exposed an intermittent posture-expiry fault after the threat vanished. `ALifeLuaTest#woundedRecoveryResumesPatrolAfterZombieDisappears` reproduces the two protected calls made by posture expiry and now passes with aiming and inventory capability checks. All 44 engine tests and 24 focused agent tests passed. The close-range incoming damage acceptance gate is satisfied. Continuous delegated pursuit from beyond native encounter range and window traversal remain separate live verification cases.

## 6. Authoritative A-Life needs

**Scope.** Package only the A-Life needs subsystem in the dedicated-server agent. Advance hunger, thirst, fatigue and stress using server game time and the upstream 0-100 needs model. The server owns and persists the needs state; the headless A-Life brain reads lease-scoped snapshots and uses the upstream need-selection policy without running a second clock. Keep native health and wounds on their existing authoritative path. Vanilla metabolism parity, native endurance recovery and wound progression are not acceptance requirements for this milestone.

**Runtime split.** Each repository packages its own checked-in copy of `ALifeCompanionNeeds.lua` so either pipeline can build independently. Keep the copies in sync when changing the shared rules. The fixtures agent packages only this module, not the A-Life scheduler or behavior tree. Native wounds, health and endurance remain separate from the four simulated needs.

**Synchronization.** Piggyback an optional full needs sample on the existing `OBSERVE_EXCHANGE` response, which A-Life clients send unconditionally. Use v5 with a needs-presence byte; include a sample when due and omit it between refreshes. Follow vanilla's bounded replication approach, not its player-stat packets or update frequency. Do not add a connection, a message per simulation tick, a delta replay queue or a separate needs request. A fresh sample replaces the previous one. Omission preserves the last sample only while it is fresh and belongs to the current lease; a missing initial sample or expired sample disables needs-driven decisions until a valid sample arrives. Reject other observation versions. A stale sample does not block movement or threat handling.

**Timing and lifecycle.** Start with a one-second per-companion refresh and a three-second freshness limit, independent of game-clock scaling. Send the first eligible snapshot immediately. These are provisional budgets, not claims about vanilla packet timings; validate traffic and update cost in a named multi-companion workload before tuning. Advance needs only while the companion is active in the game world. Rebase the checkpoint on admission and game-clock rollback without charging absent time or applying negative elapsed time. Persistent actors restore values; account-free actors start fresh on a new lease. If needs are unavailable, suppress needs-driven decisions without interrupting movement or threat handling. No sleep-driven relief until a server sleep signal is verified; native sleep and consumption are not enabled by this milestone.

**Done when.** A packaged, isolated dedicated-server scenario advances the game clock and verifies the four needs against the upstream rules. The headless Lua brain observes a threshold crossing and reports the corresponding need without acting on it yet. A persistent companion reconnects with its saved needs without applying the same elapsed interval twice. Tests cover v5 samples present and absent, periodic omission, expiry, retired leases and rejection of other versions. The native bite regression still passes and ordinary player physiology is unchanged. Record measured needs traffic and server update cost for the named multi-companion workload.

**Implemented and verified locally.** The existing `ServerMap.postupdate` hook reaches `CompanionActors`, which settles needs for live, active A-Life bodies using server game time. `CompanionNeedsLua` loads the local packaged module in an isolated Kahlua environment and calls `needsAt` with sleep disabled. Persistent leases store the four values and checkpoint in world-owned `ApocBR.CompanionNeeds.v1` data keyed by companion identity. The server includes a v5 needs sample in existing `OBSERVE_EXCHANGE` replies when due and otherwise writes an absent-sample marker. Focused fixture Lua/tracker and v5 observation codec tests passed, and the shaded fixture JAR was checked to contain just the needs Lua module. These checks did not exercise a live world save or socket round trip.

**Headless prerequisite implemented.** The A-Life client uses `OBSERVE_EXCHANGE` unconditionally. A v5 needs sample is optional in each reply. The brain retains a sample for the current lease for up to three seconds and supplies it to Lua only with a fresh live body observation. Lua exposes `needWish` in status without dispatching an action. Focused Lua and codec tests passed, including a drink wish at thirst 60 and clearing the wish when needs are unavailable.

**Remaining acceptance.** The packaged socket path, live save/reconnect, native bite regression and multi-companion budget still need live verification.

## 7. Consumption, treatment and rest

**Scope.** Add inventory observations and typed player actions for food, drink and self-treatment, followed by supported rest and native sleep. Validate item identity, actual need or body-part state, action timing and persistence. Enable A-Life healing, medic and patrol-rest behavior only for contexts with verified operations.

**First slice.** Close the Milestone 6 headless needs path, then implement drinking as the first typed action. Lua chooses the need; the server resolves the item, validates the current lease and need, and owns both consumption and modeled need relief. Reuse the lease-scoped action result and replay contract. Do not enable food, treatment or rest from a successful drinking test.

**Done when.** An authoritative A-Life hunger or thirst threshold triggers autonomous consumption and the server records both the inventory decrement and the need relief. A wounded companion treats a real body part, subsequent bandage or bleeding progression follows native rules, and rest can be interrupted. Cancelled or duplicate requests cannot apply the same effect twice.

**Implementation status: partial.** The lockstep v12 companion wire carries a v6 observation with a bounded root-inventory view. Headless A-Life can request timed DRINK, EAT, BANDAGE and modeled REST; the dedicated-server owner validates and commits effects, with lease-scoped cancellation and replay. DRINK uses native `DrinkFluid` for non-tainted pure water with a finite positive amount, capped at 0.25 L per action, and retains native `Eat` for eligible Food drinks. Native SLEEP and wake, upstream medic/patrol-rest activation, packaged gameplay, and save/reconnect acceptance remain open. World scavenging is still milestone 10.

**Native sleep blocker (B42.23.0).** `IsoGameCharacter.setAsleep` only sets a flag. Although character update can call `IsoPlayer.processWakingUp`, the elapsed sleep counter and `SleepingEvent.update` are driven by `GameTime.update` for the local `IsoPlayer.players` slots, not the dedicated server player list. `SleepingEvent.setPlayerFallAsleep` initializes event and delay data, not a complete dedicated sleep lifecycle. `SleepingEvent.wakeUp` has a local-only UI/save branch, but the server's ordinary `WakeUpPlayerPacket` path only clears state and relays the result to clients. The dedicated loop also counts asleep players for global fast-forward. No isolated companion lifecycle was verified that owns bed eligibility, sleep progression, interruption and cleanup without affecting client UI or global time. Keep SLEEP unsupported; modeled REST is not native sleep and does not change native fatigue or asleep state.

## 8. Melee combat and disengagement

**Scope.** Expose equipment, target identity, visibility, range, cooldown and reaction data. Connect equip, melee attack and supported shove actions to native server resolution. Adapt the A-Life combat boundary before enabling attacks. Use verified movement and stance actions for approach and withdrawal.

**Done when.** A-Life elects to engage a visible zombie, equips a real weapon and lands a single authoritative hit with matching observer presentation. A miss or invalid attack leaves the target's health unchanged. Loss of range, obstruction or low endurance can trigger disengagement, and zombie ownership changes preserve correct resolution.

**Lone-zombie melee lifecycle.** The headless runtime uses A-Life's engagement policy to defend against a nearby or pursuing server-owned zombie. The server can equip an owned, usable crowbar from the companion's main inventory. A fresh equipment observation enables the next step. The Lua approach policy selects a reachable tile within the existing strike range, then the companion stops and awaits the stationary strike gate. A crowd, bleeding, low health or endurance, lost visibility, or a failed approach gives control back to the existing retreat policy. Direct orders allow close defense while suppressing autonomous pursuit. Verify equip, approach, strike and withdrawal together on a full runtime.

**Advanced melee.** Companion v25 carries server-observed body and contact stagger flags. At close range, the Lua policy can request a native, non-damaging shove against one standing zombie; the server rechecks identity, ownership, range, stationarity and line of attack. The policy uses confirmed stagger to create space with validated footwork and uses A-Life's retarget budget when the current target changes. At close range it can switch from a firearm to a usable owned melee weapon, or replace an unavailable melee weapon. The server mirrors A-Life's highest-max-damage preference over the main inventory. A crowd of active zombies still favors retreat. Native shove presentation, stagger timing and the full sequence require live acceptance with matching v25 builds.

**Live follow-up.** The v25 manual run reached retreat and incoming stagger, while equip and shove requests failed. Admission now reports the crowbar's inventory and condition status for restored companions. The server accepts shoves against zombies in a native-controller encounter with the requesting companion and pauses the encounter through the controller's hit-reaction path. Observer prediction uses accepted movement distance and elapsed time, with a short lookahead and no extrapolation across premature turns. Repeat the live run to verify inventory, shove acceptance and ordinary-client running presentation.

**Advanced melee acceptance.** `CompanionServerIT#bundledALifeSwitchesShovesRetargetsAndRetreats` starts with the companion holding a pistol, drops its crowbar on the current tile, and stages a single pursuing zombie. It checks ground pickup, native crowbar equipment, a shove without health loss, native stagger and backward displacement, a confirmed strike on a replacement target, and server-accepted retreat after two more zombies join. For John's manual run, drop a usable crowbar on his current tile while he has no usable root-inventory melee weapon. Pickup runs on the server observation path and leaves the regular melee equip decision in control. Use matching v25 engine and agent builds. Live execution remains pending.

```powershell
mvn verify -Pserver-bridge-integration "-Dit.test=CompanionServerIT#bundledALifeSwitchesShovesRetargetsAndRetreats" "-Dpz.it.home=/path/to/full/pzserver" "-Dpz.game.jar=/path/to/full/pzserver/java/projectzomboid.jar" "-Dpz.it.agent.jar=/path/to/apocbr-agent.jar"
```

## 9. Firearms and tactical positioning

**Scope.** Add validated aiming, firearm attacks, ammunition and reload actions. Feed server results into the Lua ledger, including misses and an empty weapon. Connect gun discipline, cover and tactical movement where the required geometry and action ports are available.

**Integration contract.** Keep the Lua shell as the adapter for upstream
A-Life call sites. Route the native operations they need through Java to the
current headless session's `IsoPlayer`, on its owner thread. Do not substitute
the upstream zombie body or expose a raw mutable Java object to Lua. The
dedicated server owns the authoritative `IsoPlayer`, validates and commits
actions, and persists inventory through the existing player mutation path.

**Implementation order.**

1. Verify which equipped-item and inventory fields vanilla actually syncs to
   the headless `IsoPlayer`. Fill only missing fields through the companion
   contract. Key observations by lease generation and native item identity;
   invalidate the client view on lease change or expiry.
2. Route the supported upstream equipped-item, inventory, and weapon reads
   through the shell's Java bindings. Read the synchronized native state;
   distinguish stale or unavailable state from a confirmed empty weapon or
   absent reload source. Do not use upstream shell `modData` as an ammo store.
3. Route action intents through `ALifeActionLedger` and the session owner.
   Match results to lease and operation identity, distinguish queued,
   rejected, and resolved, and arbitrate with movement, melee, and self-care.
   On timeout, reconcile authoritative state before retrying. Ignore late
   results for retired operations.
4. Verify the stock weapon's native timed reload and fire paths against the
   original archive. Validate the lease, actor, equipped item, and reload
   source before committing on the server. Reconcile both weapon and reserve
   state on the client; Lua does not spend ammunition.
5. Enable the upstream gun policy only for supported contexts. Reuse retreat
   when the weapon is unusable. Verify which upstream positioning calls can
   use the headless client's loaded geometry and movement APIs; keep cover
   disabled until the server-valid route and observer presentation are verified.

**Done when.** A companion aims, fires, reloads and responds to ammunition loss or obstruction. Each accepted shot resolves once, ammunition and presentation agree with the server, and A-Life can withdraw when the weapon is unusable.

**Scope handoff.** Verify Milestone 9 with a server-equipped firearm. Selecting and equipping a carried item belongs to Milestone 10; fresh companions continue to start with a crowbar.

## 10. Scavenging and exploration

**Scope.** Add a bounded, read-only spatial and inventory view for squares, rooms, buildings, containers and items. Expose stable identifiers and revisions. Connect open and transfer actions through validated, atomic server operations, then enable supported search and scavenging planners. Add sound, damage and world clues where the active planners consume them. Add selection and equip of an already-owned item by stable identity. A-Life waits for a server-confirmed native equipment update before using the item.

**First slice.** Observation v9 advertises one eligible carried firearm by native item ID and actor instance. When a visible threat is beyond melee range, an idle A-Life companion can request that weapon. The server validates the active actor, stationarity and ownership in the root inventory before equipping it. The action result acknowledges the request. Only a newer equipment observation of the same item makes it available for combat. `CompanionServerIT#bundledALifeWaitsForOwnedWeaponEquipObservationBeforeAiming` withholds equipment confirmation while continuing to deliver fresh body and contact observations.

**Nearby world observations.** Observation v10 adds a detached room and container view for visible, streamed squares within five tiles on the companion's floor. The server samples at most once per second per lease. Room IDs come from the native map definition. A world container instance keeps its assigned ID across observations and object-list reordering. A reconstructed or replaced instance gets a new ID. Revisions are scoped to the server world runtime and advance when the reported room metadata or container contents change. Lua receives IDs and revisions as strings to retain 64-bit precision.

The view carries up to 12 rooms, 8 containers, and 16 root items per container. An unexplored container has no item listing. Truncated contents are marked incomplete, so their revision describes the reported view. A-Life discards stale samples and samples more than two tiles from the current body. `CompanionServerIT#bundledALifeObservesContainerContentsChangeAtTheSameIdentity` adds and removes an item on the server and checks the Lua view via the A-Life console.

**Opening and taking items.** Protocol v21 adds `OPEN` and `TAKE` for an adjacent, observed world-object container. The simulation owner checks lease ownership, a stationary body, streamed reach and visibility, container access, and the current revision. `OPEN` uses the native loot-fill path for an unexplored container. `TAKE` requires a complete contents view and moves one whole item instance into the companion's root inventory after checking capacity. The server refreshes the view after each result. Exact retries of the latest operation return its recorded reply within the lease. Conflicting and older operations are fenced. This history covers live requests and retries. It has no durable transaction across a server crash and the independent world and player saves.

The A-Life runtime exposes `requestContainer` and `containerResult`. For the enabled A-Life console, use `container open <id> <revision>`, `container take <id> <revision> <itemId>`, and `container retry`.

**Autonomous scavenging.** A companion with an authoritative first-aid, hunger, or thirst need can search nearby observed containers when its fresh inventory view lacks a usable supply. Observation v11 includes the native server's self-care eligibility for each item, so the planner can distinguish a usable water bottle from an empty or tainted one. It prefers containers with a matching item and can open unexplored containers. It walks to an adjacent square and uses the latest revision for the transfer. A stale result waits for a fresh view before choosing again. A rejected container has a short retry delay, and a threat or direct order interrupts the approach and cancels a queued request. After taking an item, the companion waits for inventory confirmation before scavenging again, and the existing self-care path applies treatment or consumes the supply.

**Room exploration.** When no observed container can supply the current need, the planner can move toward another observed room or a nearby frontier. The movement owner checks reachability and handles supported doors. Exploration stays on the current floor, within 20 Manhattan tiles of its starting point, and keeps bounded, expiring goal history. A newly visible supply or unopened container interrupts exploration. Missing observations, direct orders, threats and changes in need stop the route. This slice uses visible geometry and local frontiers, so it does not guarantee discovery behind every wall or beyond the exploration budget.

`CompanionServerIT#bundledALifeExploresAnotherRoomAndTakesNeededSupplies` stages an initially obscured supply in a different room and checks movement, one transfer and native treatment. The fixture requires a reachable hidden room near the test spawn. Kahlua tests cover frontier selection, supply preemption, interruption and retry bounds. Live-server acceptance remains pending on a full matching installation.

`CompanionServerIT#bundledALifeWalksToAContainerAndUsesTheScavengedBandage` stages a container three tiles away and checks one autonomous transfer followed by native treatment. The Kahlua regression exercises a stale transfer, selecting a replacement item, and interruption of an active approach.

`CompanionServerIT#bundledALifeScavengesAndDrinksWater` and `CompanionServerIT#bundledALifeScavengesAndEatsFood` advance the server clock through each need, then verify the item leaves a nearby container once and is consumed. The water scenario also places an empty bottle in the source container.

**Building awareness and clues.** Protocol v23 and observation v12 add bounded building metadata, square identities and revisions, and native world-sound and visible-object clues. Buildings expose up to 12 same-floor room goals within 20 Manhattan tiles. The square view contains up to 32 visible squares, and the clue view contains up to eight sounds and eight visible world clues. Building revisions track map metadata, while the available goals depend on the observer's loaded area. Square IDs use world coordinates and revisions track room, building and walkability changes.

The headless bridge feeds sound into the original `ALifeInvestigation` policy with its age and wall occlusion. Active generators, barricades and player-built objects feed `ALifeClues` using native building IDs. The original zone selection, reservation and room selection policies drive bounded building searches through the movement owner. Orders, threats and self-care interrupt these routes. The sound collector samples the native world-sound list each server update while companions are active. Sounds that disappear between samples can be missed, and audio without a native world-sound event is outside this view.

`CompanionServerIT#bundledALifeInvestigatesNativeWorldSound` stages a native sound and checks investigation. `CompanionServerIT#bundledALifeSearchesRoomsOfAnObservedBuilding` stages a visible building clue and checks room visits and search completion. These fixtures require suitable loaded terrain near the configured spawn. The live scenarios require a full matching game installation and remain unrun on the JAR-only machine.

**Done when.** A scavenger identifies a real container, reaches it and obtains a needed item. It replans when contents change, vanish or no longer fit. Competing transfers and reconnects preserve inventory consistency.

## 11. Group behavior, social actions and memory

**Prerequisite.** Live multi-slot hosting is required for automatic formation acceptance. Start with two companions in one headless JVM on one companion connection. Each must have a distinct online actor and receive server-accepted movement on its own lease. Confirm that shared chunks remain available when the actors' streaming windows diverge, that disconnect releases every actor, and that four slots can be filled without changing the native player limit.

**Multi-slot implementation.** Companion wire v24 reserves up to four slot generations per connection. `NPC_COMPANION_SLOTS=2` starts the two-actor A-Life configuration. The headless client uses one native cell and a chunk map per occupied slot. Each actor has independent observations, decisions, movement and action state. Fresh account-free actors in the roster draw names from A-Life's name pool and start with a supported A-Life behavior profile. The primary slot retains the existing persistent account behavior when configured. Zombie delegation and the local command console run through slot 0. A changed lease currently ends the host connection. The packaged two-actor scenario requires a matching server runtime.

**Build verification.** The engine packaged with 105 tests passing. The server agent packaged with 75 focused companion tests passing, including four-slot routing and release on one connection and A-Life name draws using the original interpreter. `CompanionServerIT#bundledALifeMovesTwoPlayerSlotsOnOneConnection` covers distinct admissions and server-accepted movement from both actors. The scenario still needs a live run with matching Build 42.23.0 runtime resources and native libraries.

**Scope.** Add multi-companion identity and observation, group membership, faction relations, leader policy and formation/regrouping. Persist semantic memory under the companion identity. Connect dialogue and trade through the appropriate server services with the same lease and validation rules.

**Done when.** An NPC leader and follower hosted on the same connection regroup after separation using server-owned membership and automatic formation. Each retains independent action ownership. Reconnect restores semantic memory without replaying actions. Dialogue and trade each pass a live scenario, including atomic exchange for trade.

**Formation implementation.** The team consists of the admitted IsoPlayer companion leases on one headless connection. Slot 0 leads and the remaining slots determine formation positions. The host passes fresh server body snapshots from that roster to the A-Life leader policy, so ordinary players and other companion connections cannot join. The leader waits when a follower falls behind and resumes once the team is back in range. Followers can regroup around obstacles while the leader's snapshot remains fresh and hold when it expires. Each companion executes its own orders through its existing action ledger. Saved manual formation orders revert to automatic behavior on startup.

**Live formation test.** `CompanionServerIT#bundledALifeMovesTwoPlayerSlotsOnOneConnection` starts one headless JVM with two slots. After both actors move, the fixture makes the native server reject locomotion only for the follower. It requires a gap greater than nine tiles and an automatic hold from slot 0. After removing the block, it requires accepted follower movement within six tiles of the waiting leader, followed by accepted leader movement. It also checks that the same connection retained both online IDs and that disconnect released both leases.

Run from the engine workspace with the matching Build 42.23.0 runtime and a packaged v24 server agent. Replace the example paths with those from the test machine.

```powershell
mvn -Pserver-bridge-integration "-Dit.test=CompanionServerIT#bundledALifeMovesTwoPlayerSlotsOnOneConnection" "-Dpz.it.home=/opt/pzserver" "-Dpz.game.jar=/opt/pzserver/java/projectzomboid.jar" "-Dpz.it.agent.jar=/path/to/apocbr-agent.jar" verify
```

The fixture logs are under `target/server-bridge-integration` and Failsafe results are under `target/failsafe-bridge-non-steam`.

**Identity and social Lua.** A companion's durable ID is derived from the configured endpoint, admitted key ID and slot. The Lua record keeps it alongside the transient actor key. Introductions are stored in the host cache under that ID and restored on reconnect, with no action or dialogue replay. A-Life's faction and reputation policy determines the recipient stance. Headless companions start in the neutral `companions` faction. A-Life's dialogue policy selects and renders text. The bundled index can use greeting shards when present and falls back to short greetings when the corpus is absent.

With `NPC_ALIFE_CONSOLE=true`, use `talk PlayerName` from slot 0. The server validates the current lease and recipient instance, same floor, six-tile range and line of sight before delivering native chat. The Lua introduction is remembered only after delivery succeeds.

**Remaining acceptance.** Live formation, native dialogue delivery and reconnect memory still need a run with matching runtime resources and native libraries. Atomic trade is deferred.

## 12. Activities, construction and vehicles

**Scope.** Add supported routine activities and fortification, followed by vehicle entry, exit and driving. Use native validated actions with the applicable material, recipe, world-object revision and vehicle-state checks.

**Haven routines.** The headless IsoPlayer decision loop now feeds `return_base` and `haven_idle` through A-Life's existing activity module. The console supplies a same-floor anchor and the usual movement ledger owns the route. Returning completes inside the upstream arrival radius. Haven idle stays assigned until an operator order clears it. Missing or incomplete observations and nearby threats interrupt the routine route. The assignment can resume when the observation and threat gates allow it. Haven anchors are session-scoped. Inventory deposits, camp rendering, construction and vehicles require further native integration.

**Fishing and hunting.** The same module accepts `routine fish X,Y,Z` and `routine hunt X,Y,Z`. Lua routes the actor to the selected post and polls one lease-scoped attempt. The server rechecks actor state and the post at commit. Spear fishing checks equipped inventory and cardinal water adjacency, then rolls one modeled catch using A-Life's species table and publishes a native item on the shore. Hunting selects nearby adult wild prey, rejects obstructed shots or prey near ordinary players, revalidates the same animal instance, and uses the equipped firearm's ammunition, hit chance and native animal damage. Movement, combat, self-care and observation interruption can end an attempt. The first slice covers a single spear catch attempt or a single shot from the selected post. Rod tackle, prey stalking, reload orchestration and activity animations remain open.

**Outdoor acceptance.** Unit coverage exercises Lua scheduling and cancellation, server replay and the bundled species table. A full runtime is still required to verify native catches, animal damage and observer presentation using equipped companions at a real shore and hunting post.

**Window fortification.** `routine fortify X,Y,Z` uses A-Life's fortification policy with a server-surveyed exterior window and an interior work tile. The server binds the operation to the surveyed window instance, object index, sprite and health. It rechecks the opening, streamed squares, safehouse protection, actor position and root inventory before mounting one native barricade plank. A successful build consumes one plank and two loose nails. The hammer stays in inventory. Doors, already barricaded windows and A-Life-marked access points are excluded. Movement or a conflicting action interrupts the timed work, and replay returns the original result.

**Fortification acceptance.** `CompanionServerIT#bundledALifeBoardsOneWindowWithOwnedMaterials` checks that a missing nail leaves the window and inventory intact, then verifies the resulting plank and exact material use after stocking the second nail. Run with the `server-bridge-integration` profile and the same runtime and agent properties as Milestone 11. Native execution and presentation remain pending.

**Vehicle routines.** The headless A-Life car policy submits driver entry, passenger entry, driving and exit through the companion lease. The server resolves the vehicle from the boarding anchor, checks the actual door approach and reserves the native seat through native occupancy. The first driving slice takes short forward legs in a running vehicle, checks driver ownership and the streamed path, and applies bounded Bullet steering, propulsion and braking. Loss of the request heartbeat ends the leg. Seated companions follow authoritative positions through observations. Ignition, road routing and towing remain open.

**Vehicle acceptance.** `CompanionServerIT#bundledALifeDrivesAndExitsWithTwoSlotsOnOneConnection` stages a running, stopped vehicle on a clear lane. It checks native driver and passenger occupancy, rejects a drive request from slot 1, verifies displacement and a stop with both occupants aboard, then checks that both native seats are empty and both IsoPlayers are out. Run against the matching full B42 runtime and shaded server agent.

```powershell
mvn verify -Pserver-bridge-integration "-Dit.test=CompanionServerIT#bundledALifeDrivesAndExitsWithTwoSlotsOnOneConnection" "-Dpz.it.home=/path/to/full/pzserver" "-Dpz.game.jar=/path/to/full/pzserver/java/projectzomboid.jar" "-Dpz.it.agent.jar=/path/to/apocbr-agent.jar"
```

Logs are under `target/server-bridge-integration`. Live execution, blocked-route and disconnect braking, and ordinary-client presentation remain pending.

**Verification.** The Lua regression covers route start, interruption on incomplete observation, recovery, arrival and replacement with a direct order. `CompanionServerIT#bundledALifeRunsHavenRoutinesOnIsoPlayer` checks server-accepted approach, arrival within the haven radius and cancellation of haven idle. Run it with the `server-bridge-integration` profile and the same runtime and agent properties as Milestone 11. Live execution remains pending.

**Done when.** Each enabled activity has a dedicated live scenario that demonstrates its server-side effect, observer presentation and interruption behavior. Construction verifies material use and world state. Vehicle scenarios verify occupancy and movement authority.

## 13. Remaining A-Life adaptation and final acceptance

**Baseline.** Milestones 1–12 provide implementation slices for the server-owned IsoPlayer companion. Close their outstanding live acceptance on the matching Build 42 runtime before expanding the active module set. Record results for stairs, same-connection formation and release, dialogue delivery and reconnect memory, room exploration and world clues, and the haven, fishing, hunting, fortification and two-slot vehicle scenarios. Record observer behavior and interruption where the earlier milestones require them.

**Traversal and tactics.** Unassigned companions on upper floors can look for a lower landing between routes. The engine exposes nearby complete native stair flights, A-Life's FloorSeek ranks the lower landings, and the existing movement ledger runs the chosen stair route through the server validator. Orders, threats, competing activities and incomplete observations can interrupt the exploration. After a confirmed descent, autonomous patrol uses the lower landing as its session anchor. Ground-floor patrols do not seek basements. Verify autonomous descent, explicit ascent and interruption on a full runtime. Adapt window traversal and assess vaults and ladders against the native movement APIs. Extend the existing retreat geometry inputs for supported cover fighting, flanking and squad fire coordination. Where faction policy affects combat, supply authoritative contact relationships and target eligibility. Each enabled tactic needs a reachable route, a server-validated action and a safe fallback when observations expire or the route closes.

**Social policy and memory.** Build on durable identity, relation-aware greetings and remembered introductions. Connect encounter and relationship events to semantic memory and persist the facts needed by gossip and richer dialogue scenes. Verify reconnect restores the facts without replaying prior dialogue or actions. Keep atomic trade deferred as previously agreed. If it returns to scope, require a server-owned exchange that either commits both sides or changes neither.

**Autonomous activities and settlement.** The first slice uses A-Life’s needs thresholds and the existing scavenger to obtain food or water, then runs `return_base` and `haven_idle` once authoritative needs confirm relief. Use `haven X,Y,Z` to save a walkable same-floor haven per companion slot, or `haven clear` to remove it. This saves the anchor across reconnects. The supply trip and action state are session-scoped. Verify live supply acquisition, consumption, return, idle and interruption by an order or a threat. Extend activity selection to time and available world resources so companions can choose further expeditions and chores. Adapt foraging, fetching water, haven establishment, camp work and depot logistics from the activity catalog. Expand the existing spear catch, single hunting shot and window barricade slices where the upstream policies require rod tackle, prey stalking, reload orchestration or additional construction. Larger outpost construction needs server-owned build plans, material accounting and persistent world state. Verify that the companion selects and completes an activity with the expected resource or world effect and recovers from a missing resource or interruption.

**Vehicle lifecycle.** Extend native entry, exit and short driving legs with automatic vehicle selection and door approach, validated ignition and navigable road routes. Adapt longer crew travel and regrouping around the same-connection roster. Towing needs its own validation for vehicle and attachment state before enabling it. Verify a trip from approach through parking and exit with a driver and passenger, including braking if the route is blocked or the driver lease is lost.

**World simulation and presentation.** Evaluate faction populations, visitors, offline activity progression and outpost generation as server-owned world services. Adapt voice, gestures and activity presentation on observing clients where enabled. Use the native IsoPlayer lifecycle and replication for equivalent behavior. Retain zombie-shell mirroring, hit relays and shell-specific compatibility hooks with their original shell where the IsoPlayer implementation already supplies the capability.

**Autonomous food trip acceptance.** `CompanionServerIT#bundledALifeScavengesEatsAndReturnsToConfiguredHaven` stages one food item in a world container away from the haven and advances the server needs clock with the companion held. After resume, the fixture observes hungry and relieved server snapshots, checks the single transfer and consumption, and requires server-accepted return movement followed by sustained haven idle. Run with the matching full B42 runtime and shaded agent. Live execution remains pending.

```powershell
mvn verify -Pserver-bridge-integration "-Dit.test=CompanionServerIT#bundledALifeScavengesEatsAndReturnsToConfiguredHaven" "-Dpz.it.home=/path/to/full/pzserver" "-Dpz.game.jar=/path/to/full/pzserver/java/projectzomboid.jar" "-Dpz.it.agent.jar=/path/to/apocbr-agent.jar"
```

**Done when.** Each remaining capability above has a recorded disposition and each enabled behavior has a verified Lua decision path, a validated server effect and a live B42 acceptance result. Include ordinary-client presentation where applicable, reconnect behavior for persistent state, and cancellation or lease loss for ongoing actions. Keep upstream modules gated until their observations, actions and acceptance are in place.

## Verification across milestones

- The current companion wire is lockstep v22. Reload starts with a pending reply, receives observations between polls, and can commit only on a matching poll after the reload interval. A cancellation or retired lease ends presentation without consuming the source magazine. Aim presentation expires on the server and also clears when observations lose the target, movement resumes, or the lease is released.
- `CompanionServerIT` includes autonomous self-care, needs save/restart, melee, and firearm acceptance scenarios. Run them against the same 42.23.0 archive and the current shaded agent and engine in an isolated non-Steam installation. The needs restart scenario also requires `NPC_IT_ISOLATED_POSTGRES_URL` pointing to an isolated loopback `companion_fixture` database.

  ```powershell
  mvn verify -Pserver-bridge-integration '-Dit.test=CompanionServerIT#bundledALifeTreatsAndConsumesThenInterruptsRest+bundledALifeRestoresNeedReliefAfterSaveAndServerRestart+bundledALifeLandsOneMeleeHitAndRelaysTheAttack+bundledALifeSettlesFirearmResultsReloadAndAimCleanup+bundledALifeWaitsForOwnedWeaponEquipObservationBeforeAiming' '-Dpz.it.agent.jar=Z:/git/Github/apocalipsebr-zomboid-patches/target/apocbr-agent.jar'
  ```

  To run the nearby-world scenario by itself, use `-Dit.test=CompanionServerIT#bundledALifeObservesContainerContentsChangeAtTheSameIdentity` with the same profile and packaged agent.

  Use `-Dit.test=CompanionServerIT#bundledALifeRejectsStaleContainerTransfersAndReplaysWithoutDuplicatingItems` for native opening, stale revision rejection, and transfer retry coverage.

- Run the relevant Kahlua and Java tests with Java 25 and the original B42.23.0 game archive. Exercise the packaged Lua fork through the isolated `CompanionServerIT` harness when verifying gameplay.
- For wire changes, update both codecs and golden fixtures and verify the behavior of peers with different capability support.
- Assert server gameplay state and regular-client presentation where applicable. Record the scenario, result and any remaining unverified cases with each milestone.

Start with milestone 1. Milestones 1–4 establish live perception, retreat and reusable actuation. Milestone 7 completes the first companion that responds to both nearby threats and its own physiological needs.

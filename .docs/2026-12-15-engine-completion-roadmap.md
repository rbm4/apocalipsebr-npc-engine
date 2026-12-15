# NPC engine completion roadmap

December 15, 2026 · Planning report

Phase 6 should deliver the first complete gameplay loop for an ordinary non-Steam account. The bot approaches a door, operates it through a native timed action, takes one item from a container, equips it, uses an action supplied by a selected mod, and reports the server-confirmed results. Phase 7 should make the same loop recoverable and operable on a Linux VPS. Combat, survival, wider navigation, and Steam integration have separate acceptance gates so their scope can be decided when the baseline is ready.

This report starts where the current implementation leaves off and extends the [original architecture and delivery plan](../2026-12-15-headless-bot-client-design.md).

## Starting point

| Area | Evidence available today | Carry into phase 6 |
| --- | --- | --- |
| Admission and content | Ordinary non-Steam login, character creation and rejoin, required mod discovery, definition loading, shared Lua execution, and native checksum validation. Client and server Lua files contribute to the checksum. | Run the selected client gameplay scripts and their dependencies under headless conditions. Verify gameplay behavior separately from admission. |
| World and actor | Native chunks, tile collision, a same-floor walk, a server correction, door replication, and chunk reload. | Verify actor-initiated interaction, target identity, and movement to an interaction position in the same session. |
| Zombie coexistence | The stationary `coexist` session streams a 13×13 window. Disposable Windows tests demonstrated native zombie motion, ownership handoff and reassignment between headless clients on ordinary accounts, and server damage, death, and disconnect cleanup. | Exercise walking and timed actions alongside delegated simulation. Establish which actor state and animation updates each action actually needs. |
| Recovery | Explicit disconnection and resource cleanup exist for the exercised paths. | Add supervised reconnect, fresh baselines, and tested character and action recovery. |

The evidence above uses the installed Windows Project Zomboid 42.23.0 build 27379912. At implementation time, resolve the installed JAR again and use its matching natives, resources, and mod set in both fixture processes. Record the observed version and JAR digest with the results. [Runtime and fixture instructions](../README.md)

## Phase 6 · Native actions, selected mods, and bot control

### 6.1 Combine movement and interaction in one admitted session

- Reuse the restored native player and streamed world from the existing sessions. Put movement, timed actions, world updates, and delegated zombie ticks on the session's simulation thread. Advance the native action and animation paths each supported action requires.
- Add a bounded per-actor action queue with stable command IDs. Check actor readiness, the current session, the target's loaded chunk, and the action's requirements at submission and again just before execution. A command waiting for a required baseline needs a deadline and an explicit failure reason.
- Start with one mutable action at a time. Define how approach movement hands control to the native queue and how a server correction, injury that interrupts the action, chunk invalidation, death, or disconnect stops pending work. Publish an explicit outcome for each accepted command.
- Trace the installed build's native start, update, completion, and cancellation paths before binding them. Start with `ISBaseTimedAction` and `ISTimedActionQueue` in the installed Lua, then follow the relevant `NetTimedAction` and action-specific packets in the game JAR. Reuse the game's behavior and timing. Inspect which queue hooks call UI or input services and adapt only the presentation dependencies identified by the selected action.

| Action state | Meaning to the bot |
| --- | --- |
| Queued or waiting | The engine accepted the request and is resolving its prerequisites. No world effect has been confirmed. |
| Running | The native action has started. Progress can be observed and interruptions can cancel execution. |
| Awaiting confirmation | The local action has finished or sent its request. The relevant authoritative state still needs to be observed. |
| Succeeded | Authoritative state confirms the intended effect for the relevant actor, item, or world object. |
| Failed or cancelled | Execution stopped with a reason. An ambiguous interruption leaves the outcome unresolved until a fresh baseline establishes what the server accepted. |

### 6.2 Implement the inventory, equipment, and object slice

| Order | Initial action | Implementation and acceptance |
| --- | --- | --- |
| 1 | Open and close an ordinary door | Start with `ISOpenCloseDoor`. Resolve the exact door in a loaded square, approach a legal adjacent tile, and let the native action operate it. Confirm both transitions from server state and observe the resulting collision change. Exercise a locked or inaccessible door and a door changed by another player while the command is queued. The existing fixture's server-originated door toggle proves inbound replication only. |
| 2 | Transfer one item between a container and the player | Obtain the native container baseline and resolve the item by instance identity. Trace `ISInventoryTransferAction` and its native item transaction. That client Lua currently reaches inventory UI for some branches, so identify the specific headless adaptation before enabling it. Confirm source removal and destination addition for the same item. Cover a stale or absent item, capacity rejection, and interruption with a refresh of both sides. |
| 3 | Equip and unequip that item | Start with a supported primary-hand item using the installed equip and unequip actions. Verify the server and an ordinary observer see the intended slot, item identity, and empty slot after removal. Exercise an item that was moved away or rejected before equip. Add worn clothing as a separate capability with body-location and visual replication checks. |
| 4 | Combine walking, actions, and coexistence | Run the sequence through one regular admitted character. Add a nearby delegated zombie and another ordinary account on the same server. Confirm movement, action effects, zombie handoff, and cleanup remain coherent under shared activity. |

Use the installed packet definitions to establish the confirmation path. `SyncIsoObject`, container request and item-change packets, `PlayerInventory`, and `Equip` are useful places to start tracing. For each supported action, record its authority, the snapshots or updates that prove completion, and what the bot reports if the connection ends before confirmation. Native queue completion alone describes the local lifecycle.

### 6.3 Enable a selected gameplay mod and expose bot commands

- Keep required-mod resolution, version selection, and checksum comparison on the existing admission path. Add a compatibility record for one small non-UI gameplay mod with a visible timed action. Record its mod ID and version, required Lua files and events, definitions, dependencies, and what behavior the fixture proves. Let the server execute its own server Lua.
- Load the selected client action and its required dependencies in the game's order. Distinguish verified definitions, verified script loading, and verified multiplayer behavior in the compatibility record. Treat missing UI globals, native events, item registries, or unsupported dependencies as actionable compatibility failures.
- Use the mod's actual action from an ordinary bot command and check its gameplay result on the server. Seed the disposable fixture through server-side setup and use it to observe results. The bot should initiate the action through its ordinary connection.
- Publish detached observations with actor position and health, loaded or stale world information, item and equipment identities, nearby objects, and action outcomes. Accept typed commands with a target and the session generation they apply to. Keep live Lua tables, native objects, and raw packets inside the session. Begin with a scripted route-and-loot sequence to prove the policy interface.

### Phase 6 verification gate

Extend the existing Maven `server-integration` profile. Run the packaged client against a disposable non-Steam server using the current installed game build. Use an ordinary bot account, a second ordinary observer where replication matters, and separate vanilla and selected-mod runs. Seed the initial state, run the ordinary action path, and assert the authoritative result as well as the client result. Cover a rejected request, interruption before an effect, and disconnect after a request with an uncertain outcome. Retain the login, walking, zombie handoff, and death regressions.

A reviewer should be able to tell from the fixture evidence which item moved, what occupied the equipment slot, which door changed state, what the selected mod did, and how each failed or interrupted action ended. [Existing disposable fixture](../src/test/java/cloud/apocalipse/pz/npc/integration/VanillaServerIT.java)

## Phase 7 · Recovery, persistence, and operations

| Work | Acceptance |
| --- | --- |
| Session supervision | On loss, stop native actions and timers, release delegated authority and reservations, invalidate the session generation, and discard stale entity and action references. Reconnect with bounded backoff after transient loss and stop retrying when the server denies credentials, the build, or required content. |
| Baseline restoration | Rejoin through normal admission and rebuild actor, inventory, equipment, chunks, and world objects before declaring the relevant capabilities ready. Cover a server correction while connected, a network drop, a bot restart, and a server restart. |
| Persistence and uncertain effects | Define which profile data the server persists. Verify position, inventory identity and quantity, equipment, health or death, and any selected mod state claimed as persistent. Inject loss before a request, during the action, and after the server commits but before the bot receives confirmation. Reconcile against fresh state before issuing another command. Check for duplicated items, repeated effects, and stale action results. |
| Linux headless operation | Run the same supported action loop with matching JAR, Linux natives, JDK, and assets. Use a dedicated cache and unprivileged service account. Verify signal-driven shutdown within a measured deadline and collect redacted logs and build fingerprints. |
| Build upgrades and CI | Automate the disposable non-Steam scenarios against an identified Linux runtime. Check the native bindings and run the acceptance cases before promoting a new installed build. Retain the game fingerprint, selected mod versions, and action results so a failure can be reproduced. |
| Sustained operation | Measure CPU, Java heap, native memory, tick latency, chunk counts, queue sizes, and reconnect behavior over a defined soak. Start with one bot, then measure multiple isolated processes on the target VPS before choosing a supported density. |

The non-Steam baseline is ready for a first deployment review when an ordinary bot can repeat the phase 6 sequence, restart or reconnect safely, restore the expected state, and shut down cleanly on the target Linux build within the agreed resource budget.

## Remaining capabilities beyond the baseline

| Capability | What still needs implementation and verification |
| --- | --- |
| Broader traversal and perception | Stream and evict chunks as the actor moves, reconcile door changes while routing, and validate stairs, floor support, falling, and occupancy around players, zombies, and corpses. Define visibility, hearing, and stale observations for bot plans. |
| Survival, loot, crafting, and treatment | Add food, water, fatigue, and injury state as required by the intended bot behavior. Verify server effects for consumption, treatment, recipes, crafting inputs and outputs, and a complete loot run. Validate persistence for each selected state. |
| Combat | Build on verified incoming damage and death with native attack timing, equipment, range and collision checks, server-confirmed effects, reactions, and interruption scenarios. Treat outgoing combat as its own acceptance gate. |
| Additional interactables and social actions | Add each needed window, fence, furniture, lock, and multi-step interaction with its own prerequisites and confirmation. Define chat, trade, and social behavior when a bot role requires them. |
| Vehicles | Add driving only when a use case requires it. Verify native physics, seating, control ownership, and collisions on the target Linux build before accepting vehicle gameplay. |
| Steam-enabled deployment | Choose a supported authenticated Steam client path or the separately designed authenticated server companion. For the companion, first verify one bot identity, one subscribed view, authoritative action validation, and observation from a standard Steam-connected client. Then verify loss and authority cleanup before measuring multiple bots and overlapping views. [Companion design](../2026-12-15-headless-bot-client-design.md#20-future-cross-steam-integration-authenticated-bot-host) |

When work resumes, select the representative gameplay mod and the initial item and equipment slot. Then build the ordered door → container → equipment → mod sequence on the installed build. That sequence provides the acceptance scenario for phase 6 and the recovery workload for phase 7.

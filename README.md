# ApocalipseBR NPC Engine

A standalone Java 25 NPC engine for Project Zomboid. The authenticated companion protocol connects to a patched Steam-enabled dedicated server, synchronizes native content, admits a character and maintains a reconstructed world view. The original RakNet implementation supplies the headless world, walking and delegated simulation baseline. Project Zomboid and its native libraries are supplied by the local installation.

## Build against the installed game

Install the shared brain and native locomotion libraries from the matching sibling patches checkout, then package the engine. The VS Code build task does both.

```sh
mvn -f ../apocalipsebr-zomboid-patches/npc-shared/pom.xml install
mvn package
```

On Windows the default is `Z:/SteamLibrary/steamapps/common/ProjectZomboid/projectzomboid.jar`. Linux defaults to `/opt/pzserver/java/projectzomboid.jar`. Use `-Dpz.game.jar=/absolute/path/to/projectzomboid.jar` on both build commands for an installation in a different location. Maven reads the archive at that path on each run, so a game update selects a new decompilation cache automatically. `-Dpz.steam.build=<build-id>` optionally records the installation's Steam build ID.

Vineflower runs in `generate-sources`. Its cache under `decompiled/` is keyed by the Vineflower version and the original JAR's SHA-256. Compilation uses the binary API in that same JAR. The package contains owned Java classes and `pz-build.properties`. On startup, the bot checks the actual game archive on the classpath against the build's fingerprint. Rebuild and rerun integration tests when the installed game changes.

## Check local definitions

```sh
java -cp "$BOT_JAR:$PZ_GAME_JAR" cloud.apocalipse.pz.npc.Main check-content my-mod /path/to/mods
```

Pass roots whose immediate subdirectories are individual mods. The command uses the game's Build 42 metadata reader, expands required dependencies, and applies common and versioned script overrides. `check-content` runs the original parser and produces detached definition bodies. Use `validate-content` for a server-driven load of the actual game registries and checksum exchange.

## Connect to a server

The engine defaults to the RakNet transport. Set `NPC_TRANSPORT=companion` to use the patched server's dedicated TLS listener.

### Companion host connection

Set `NPC_HOST` and `NPC_PORT` to the service's managed TLS endpoint (default port 16271). Supply the service-issued key in `NPC_COMPANION_API_KEY` through the service environment. The engine verifies the ingress with Java's default TLS trust and sends the API key over that encrypted connection.

```sh
export NPC_TRANSPORT=companion
export NPC_HOST=npc-bridge.example.org
export NPC_PORT=16271
cd "$PZ_HOME"
export LD_LIBRARY_PATH="$PZ_HOME:$PZ_HOME/linux64:$PZ_HOME/java"
java --enable-native-access=ALL-UNNAMED --add-exports=java.base/jdk.internal.misc=ALL-UNNAMED \
  -Djava.awt.headless=true -Dzomboid.steam=0 "-Djava.library.path=$LD_LIBRARY_PATH" \
  -cp "$BOT_JAR:$PZ_GAME_JAR" cloud.apocalipse.pz.npc.Main
```

The default `engine` command authenticates, synchronizes and validates the server mod content, then automatically requests a character. It reports `COMPANION_ACTOR_WAITING` until the server can spawn it, then prints `COMPANION_ACTOR_ADMITTED` with its online ID, visible name and position. The engine reconstructs the native 13x13 chunk view, starts the shared brain with the `companion-roam` profile, and sends movement updates for authoritative validation and publication to nearby game clients. The profile uses the existing area-wander policy within 12 tiles of admission on the admitted floor. Companion movement uses the shared native animation stride and server-validated forward prediction, with bounded local progress while movement replies are in flight. Set `NPC_COMPANION_BEHAVIOR=door-probe` to run the existing one-door validation workflow. Use `connect` for a host-only probe, `validate-content` for content synchronization, and `stream-world` for bounded reconstruction of the local actor view. Both packages must use the same original game archive and companion v25. See the [wire contract](.docs/npc-companion-protocol-v10.md) and [server setup](../apocalipsebr-zomboid-patches/.docs/features/npc-companion.md).

Set `NPC_CACHE_DIR` in companion mode to choose the persistent archive and writable native content cache (default `~/.apocbr-npc-engine`). The local Windows companion launch configurations use `Z:/ApocBR/NpcCompanion/content-cache`. `NPC_CONTENT_TIMEOUT_SECONDS` bounds snapshot preparation, download and native initialization (default 3600 seconds). Use the matching game runtime directory and native library arguments as for RakNet. The first run downloads the server snapshot, retaining complete blocks in `archives/<sha256>.part` if interrupted. The next connection offering the same digest resumes at the last complete block (`CONTENT_RESUMED`). A verified ZIP is installed only after size and SHA-256 validation; a corrupt partial is discarded and retried once. Subsequent runs verify and reuse the ZIP while repeating native initialization in an isolated writable runtime directory. Content cache disk work runs on the native owner while the network thread continues heartbeat exchanges (`COMPANION_WORK_HEARTBEAT`). The staged mod files are released when the companion session closes. Each companion run writes timestamped `NPC_EVENT` messages asynchronously in `NPC_CACHE_DIR/run-logs/`; `NPC_EVENT EVENT_LOG` prints the exact path at startup.

A cold companion run reports the following readiness milestones. A warm run reports `CONTENT_CACHE_HIT` in place of `CONTENT_DOWNLOADED`.

```text
NPC_EVENT CONTENT_OFFERED <sha256> <bytes>
NPC_EVENT CONTENT_DOWNLOADED <sha256>
NPC_EVENT CONTENT_RESOLVED <mod-count>
NPC_EVENT MODS_LOADED <mod-count>
NPC_EVENT CONTENT_VALIDATED <sha256>
NPC_EVENT COMPANION_ACTOR_ADMITTED <online-id> <name> <x> <y> <z>
NPC_EVENT WORLD_BASELINE_LOADED actor=<online-id> chunks=169
NPC_EVENT WORLD_READY chunks=169 floors=<count> walls=<count> doors=<count>
NPC_EVENT LOCAL_ACTOR_READY <online-id>
NPC_EVENT WORLD_SYNCED chunks=169 changed=<count>
NPC_EVENT WORLD_TIME_SYNCED <world-age-hours>
```

`engine` starts world streaming after the server accepts all three native content checksums and admits the actor. `NPC_WORLD_TIMEOUT_SECONDS` bounds actor admission, world initialization and completed view sweeps (default 180). A positive `NPC_HOLD_SECONDS` starts after the local actor is ready. A zero hold keeps `engine` synchronized until shutdown; `stream-world` completes after reconstruction.

### Non-Steam RakNet connection

Set `NPC_HOST`, `NPC_USERNAME`, `NPC_PASSWORD`, and `NPC_CACHE_DIR` for a non-Steam server and an ordinary account. Optional variables are `NPC_PORT` (default 16261), `NPC_LOCAL_PORT` (OS-selected by default), `NPC_SERVER_PASSWORD`, `NPC_MOD_ROOTS` (platform path-list separator), `NPC_TIMEOUT_SECONDS` (25), and `NPC_HOLD_SECONDS` (0). Account and server passwords are read from the child environment.

### Non-Steam autonomous engine (baseline)

Start the application with no command arguments (or explicitly with `engine`). It logs in using the configured ordinary account, restores the character, streams the 13×13 spawn window and runs the local simulation and autonomous workflow on the same session thread. The initial workflow finds a nearby streamed ordinary door, approaches it, opens it with the native timed-action queue, crosses the opening, and closes it. Results are published only after the server confirms the door state. The connection and delegated zombie simulation continue after the workflow ends.

A zero or unset `NPC_HOLD_SECONDS` keeps the engine running until shutdown, death or connection loss. A positive value bounds the session for fixture runs. Start one process with a distinct account and cache per bot. The current engine covers the streamed spawn window and one autonomous door sequence per admission. A failed or unconfirmed action ends that workflow, with the simulation still running.

### Interactive shell

The `shell` command uses the selected transport. In companion mode it reads `NPC_COMPANION_API_KEY` or prompts for it, then offers `connect` for a bounded probe, `validate-content` for native content validation, `stream-world` for a bounded view reconstruction, and `engine` for content validation, actor admission and ongoing world synchronization. In RakNet mode it prompts for account credentials and offers the gameplay commands below. Use `help` to list commands and `exit` to quit. Each command runs in its own JVM.

### Local VS Code testing on Windows

1. For Steam, run **Start PZ Dedicated Server - original JAR servertest JDWP**, join its normal game port with your Steam client, and enter the world. Select **NPC Engine: Autonomous Companion (API key)** once the server logs `NPC_COMPANION_LISTENING`. With one observer online, the server selects an open tile nearby and announces `NPC-local-engine`. The launch reads the local credential and trust store from `%LOCALAPPDATA%\ApocBR\NpcCompanion`. For a ten-second trial, enter `engine` in **NPC Engine: Interactive Shell**. Each key supports one active session.
2. To run the existing movement and door workflow, stop the Steam task and run **Start Local PZ Server (NPC gameplay, non-Steam)**. It creates an isolated `npc-local` world and binds native RakNet to `127.0.0.1:26261`. This task also starts the local companion ingress.
3. After the local gameplay server is ready, run **Start Autonomous NPC Engine (local non-Steam)** or choose the matching Java launch profile. The engine signs in to a generated local account, creates or restores its character, and runs the autonomous workflow. Use **Launch PZ Client (local non-Steam)** to start the ordinary client. Add `127.0.0.1:26261` in its Join menu with a separate username and password. The isolated world spawns both nearby in Muldraugh.

Companion v11 synchronizes the server-selected common and versioned mod trees, runs native content initialization, admits a character, restores its local native player profile and maintains the actor-centered chunk and object view while exchanging movement. The companion door-probe profile opens, crosses, and closes a reachable single-panel door with server confirmation. The default roam profile emits `BRAIN_READY`, `BRAIN_MODULE_CHANGED`, `BRAIN_MOVE_STARTED` and `BRAIN_MOVE_FINISHED` as the shared scheduler runs. Companion gameplay reuses the native client zombie simulation for server-granted zombies. The RakNet launch continues to exercise vanilla delegation. The TLS certificate generated for this loopback workflow lives in local development state.

On Linux, set `PZ_HOME`, `PZ_GAME_JAR`, and `BOT_JAR` to absolute paths. Launch from the game runtime directory with the matching Linux libraries.

```sh
cd "$PZ_HOME"
export LD_LIBRARY_PATH="$PZ_HOME:$PZ_HOME/linux64:$PZ_HOME/java"
java --enable-native-access=ALL-UNNAMED --add-exports=java.base/jdk.internal.misc=ALL-UNNAMED \
  -Djava.awt.headless=true -Dzomboid.steam=0 "-Djava.library.path=$LD_LIBRARY_PATH" \
  -cp "$BOT_JAR:$PZ_GAME_JAR" cloud.apocalipse.pz.npc.Main
```

On Windows use `;` between classpath entries and point `java.library.path` at the Windows game directory. Append a command argument to exercise an individual milestone.

| Command | Completion |
| --- | --- |
| `engine` (default) | Persistent admitted simulation with shared roaming in companion mode and the door workflow in RakNet mode. |
| `connect` | Account admission and login-queue grant, with discovery of required local mod IDs. |
| `validate-content` | Native script registry and shared Lua load, then the server confirms matching Lua, script, and animation checksums. |
| `join` | Content validation followed by admission of the primary character. The client loads an existing live profile or creates a default unemployed character if the slot is empty or the previous character died. The server chooses its spawn and assigns the online player ID. |
| `stream-world` | Character admission followed by a 3×3 chunk window centered on the server-assigned spawn. The bot assembles and validates server chunks, then integrates native squares and objects into an `IsoCell`. |
| `walk` | Stream the spawn window, restore the admitted native player, and walk to the tile specified by `NPC_WALK_TARGET=x,y`. |
| `coexist` | Stream the spawn window, restore the admitted player, and run native simulation for zombies delegated to this connection. |

The RakNet milestone commands log in as the configured ordinary account and run their bounded scenarios. `walk` accepts an optional destination in `x,y` form; otherwise it uses `NPC_WALK_TARGET`.

The content runtime stages the selected local mods in a fresh directory under `NPC_CACHE_DIR`. It runs shared Lua and includes the client and server Lua files in the native checksum. Client UI Lua and server Lua execution stay outside the headless runtime. A character admission result is available as `NPC_EVENT CHARACTER_ADMITTED <online-id>`.

### Bundled A-Life decision runtime

Set `NPC_COMPANION_BEHAVIOR=alife` in companion `engine` mode to select the Lua brain. Maven bundles the maintained Project A-Life source fork from `src/main/lua` in the shaded JAR. The headless runtime executes it in an actor-owned Kahlua environment and sends validated movement and route-action requests to the server. See the [milestone plan](.docs/2026-12-23-alife-npc-implementation-milestones.md) for scope and verification.

Set `NPC_COMPANION_SLOTS=2` with A-Life engine mode to admit two companions on one connection. The default is one and the supported configuration range is one to four. Multi-slot mode draws fresh account-free names from A-Life and selects an initial `patrol` or `scavenger` profile. Slot 0 leads the team and the other admitted slots automatically take positions behind it. Console commands default to slot 0. Prefix a command with `slot N` to address another admitted companion on the same connection. Use matching v25 engine and agent builds.

Start `engine` directly with `NPC_ALIFE_CONSOLE=true` to send orders over its standard input. Wait for `ALIFE_CONTROL_READY`, then enter one command per line.

Headless A-Life can request melee against a visible native-server-authority zombie on the same floor within one tile. Observation version 7 supplies the equipped melee weapon ID and actor instance when the server confirms them; update both peers together. The engine allows one request in flight, rate limits attempts, and falls back to threat retreat when melee is unavailable or rejected. It does not predict damage. Non-native-authority zombie targets remain gated. Live-server combat acceptance has not been run.

| Command | Effect |
| --- | --- |
| `hold` | Cancels the current route and holds position. A-Life can still retreat from immediate danger. |
| `patrol 11419,6878,0` | Sets a nearby walkable same-floor anchor and patrols around it. |
| `follow PlayerName` | Follows the named player while they are visible in the server observation. Holds during contact loss and resumes if they return. |
| `talk PlayerName` | Asks slot 0 to greet a nearby player through native server chat. The companion remembers a delivered introduction when it reconnects with the same cache, endpoint, key ID and slot. |
| `haven X,Y,Z` or `haven clear` | Sets or clears the companion’s saved haven. After an autonomous food or water supply trip and confirmed relief, the companion returns to the haven and idles. Choose a nearby walkable tile on the same floor. |
| `routine return_base X,Y,Z` | Walks to a same-floor haven anchor and finishes on arrival. |
| `routine haven_idle X,Y,Z` | Walks back into range of the haven if needed and idles there. A direct order or `resume` clears the routine. |
| `routine fish X,Y,Z` | Walks to a shore tile and attempts one catch with an equipped fishing spear. A successful catch drops on the shore. |
| `routine hunt X,Y,Z` | Walks to a hunting post and attempts one shot at nearby eligible wild prey. Requires an equipped, chambered firearm. |
| `routine vehicle_enter X,Y,Z` | Boards the driver seat of the vehicle near the anchor. Stand beside the driver door before issuing the command. |
| `routine vehicle_passenger X,Y,Z` | Boards seat 1 from its adjacent door. |
| `routine vehicle_drive X,Y,Z` | Drives toward a point up to 12 tiles ahead via server physics. Requires the driver seat and a running, operational vehicle on a clear, streamed route. |
| `routine vehicle_exit X,Y,Z` | Exits a stopped vehicle through the occupied seat's clear exit. Use a nearby loaded tile on the same floor. |
| `routine fortify X,Y,Z` | Surveys the window on that tile and boards it from inside with one plank and two loose nails. A usable hammer and the supplies must be in the companion's main inventory. |
| `profile patrol` or `profile roam` | Selects a supported behavior profile. The direct order continues to take precedence until cleared. |
| `resume` | Clears the direct order and returns control to the selected profile and automatic team behavior. |
| `status` | Prints the lease generation, profile, desired and active order, module, decision, action status, anchor and leader. |

The engine restores the profile, patrol anchor and last direct order from `alife-control` under its companion cache, scoped to the server endpoint and API key ID. Set `NPC_ALIFE_PROFILE` to explicitly override the saved profile at startup. Follow resolves the username from fresh server observations after reconnect. The console belongs to the local engine process and requires no new server command endpoint.

`stream-world` uses the server's world dictionary and the installed game's tile definitions. It reports native floor, wall, and door counts at `WORLD_READY` and applies incoming chunk object state and door changes during `NPC_HOLD_SECONDS`. Set `NPC_RELOAD_CENTER=true` to evict and request the center chunk again before the hold starts. The server's ordinary player-update timeout still applies during the hold. The cell supports native square and object lookups for this window. Room and zone metadata, local procedural generation, and gameplay simulation remain outside this milestone.

`walk` routes within the loaded window on the player's current level and checks the game's square and object collision when planning and while moving. It sends native player updates as it walks. `WALK_ARRIVED`, `WALK_BLOCKED`, and `WALK_CORRECTED` each report the player position. An obstruction or server teleport ends the route. `NPC_HOLD_SECONDS` controls how long the client listens for updates after walking ends. Press Ctrl+C to cancel. Stairs, falling, dynamic actor collision, and streaming beyond the spawn window are outside this milestone.

`coexist` keeps a stationary player connected for `NPC_HOLD_SECONDS` (60 seconds when unset or zero). It streams the installed client's 13×13 interest window and loads the game's CPU animation assets and pathfinding data. A zombie requires both server authorization and a usable streamed snapshot before it can run locally. Revocation stops local updates for that zombie. Death and disconnect close the session and release its actors and pathfinding resources. Sessions that only stream or walk exit if the server assigns them a zombie.

## Test against a disposable vanilla server

```sh
mvn verify -Pserver-integration -Dpz.it.home=/absolute/path/to/full/dedicated-server
```

The Windows defaults already select the local Project Zomboid installation. The Linux `pz.it.home` default is `/opt/pzserver`. An explicit `pz.game.jar` must point to the JAR matching the selected runtime's resources and natives.

Failsafe starts a server and the packaged client as separate JVMs, provisions ordinary accounts in a disposable cache, and removes `DISPLAY` and `WAYLAND_DISPLAY` from both child environments. It verifies login, queue grant, denial, timeout, interruption, and disconnect. A modded scenario verifies checksums and character creation, rejoin, and observation by a second ordinary account. The world scenarios assert nine real chunks, native floor, wall, and door lookups, center-chunk eviction and reload, and a server-originated door change. The walking scenario checks a detour, an obstructed destination, a server teleport, and the server's relay of both a detour waypoint and the final position to another ordinary account. A unit test covers a missing fragment, retry, and out-of-order and duplicate fragment handling. Redacted fixture logs are under `target/server-integration/`. Keep the raw `server-cache` directories local because vanilla writes its own logs and account databases there.

The coexistence scenarios use fixture-only server Lua to spawn and retarget a zombie and to apply a known injury and death. They check native zombie movement, authority transfer between ordinary accounts, reassignment after the owner disconnects, and the local player's response to server damage and death packets.

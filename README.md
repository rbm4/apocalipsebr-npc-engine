# ApocalipseBR NPC Engine

A standalone Java 25 client for Project Zomboid multiplayer account admission, character admission, chunk streaming, walking, and delegated zombie simulation. It uses the original RakNet libraries in non-Steam mode. Project Zomboid and its native libraries are supplied by the local installation.

## Build against the installed game

Run `mvn package`. On Windows the default is `Z:/SteamLibrary/steamapps/common/ProjectZomboid/projectzomboid.jar`. Linux defaults to `/opt/pzserver/java/projectzomboid.jar`. Use `-Dpz.game.jar=/absolute/path/to/projectzomboid.jar` for an installation in a different location. Maven reads the archive at that path on each run, so a game update selects a new decompilation cache automatically. `-Dpz.steam.build=<build-id>` optionally records the installation's Steam build ID.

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
java -cp "$BOT_JAR:$PZ_GAME_JAR" cloud.apocalipse.pz.npc.Main
```

The default `engine` command opens one host session, reports `COMPANION_AUTHORIZED` with the content status, and sends heartbeats until shutdown or disconnection. A dedicated server can host concurrent sessions with distinct API keys. Use `connect` for a handshake probe with an orderly close. `NPC_HOLD_SECONDS` can keep the probe open and `NPC_TIMEOUT_SECONDS` controls the connection and handshake deadline. Protocol v2 reports content as unavailable. Both packages must use the same original game archive. See the [wire contract](.docs/npc-companion-protocol-v2.md) and [server setup](../apocalipsebr-zomboid-patches/.docs/features/npc-companion.md).

### Non-Steam RakNet connection

Set `NPC_HOST`, `NPC_USERNAME`, `NPC_PASSWORD`, and `NPC_CACHE_DIR` for a non-Steam server and an ordinary account. Optional variables are `NPC_PORT` (default 16261), `NPC_LOCAL_PORT` (OS-selected by default), `NPC_SERVER_PASSWORD`, `NPC_MOD_ROOTS` (platform path-list separator), `NPC_TIMEOUT_SECONDS` (25), and `NPC_HOLD_SECONDS` (0). Account and server passwords are read from the child environment.

### Autonomous engine

Start the application with no command arguments (or explicitly with `engine`). It logs in using the configured ordinary account, restores the character, streams the 13×13 spawn window and runs the local simulation and autonomous workflow on the same session thread. The initial workflow finds a nearby streamed ordinary door, approaches it, opens it with the native timed-action queue, crosses the opening, and closes it. Results are published only after the server confirms the door state. The connection and delegated zombie simulation continue after the workflow ends.

A zero or unset `NPC_HOLD_SECONDS` keeps the engine running until shutdown, death or connection loss. A positive value bounds the session for fixture runs. Start one process with a distinct account and cache per bot. The current engine covers the streamed spawn window and one autonomous door sequence per admission. A failed or unconfirmed action ends that workflow, with the simulation still running.

### Interactive shell

The `shell` command uses the selected transport. In companion mode it reads `NPC_COMPANION_API_KEY` or prompts for it, then offers `connect` for a bounded probe and `engine` for a persistent host connection. In RakNet mode it prompts for account credentials and offers the gameplay commands below. Use `help` to list commands and `exit` to quit. Each command runs in its own JVM.

### Local VS Code testing on Windows

1. For the Steam server, run the user task **Start PZ Dedicated Server - original JAR servertest JDWP**. It runs the existing dedicated-server configuration with the agent and a TLS ingress on `127.0.0.1:16271`. Wait for `NPC_COMPANION_LISTENING`, then launch **NPC Engine: Interactive Shell** and enter `connect`. The launcher loads the local credential and trust store from `%LOCALAPPDATA%\ApocBR\NpcCompanion`. A Steam client may join the usual game port alongside the host session.
2. To see an autonomous character in the world, stop the Steam task and run **Start Local PZ Server (NPC gameplay, non-Steam)**. It creates an isolated `npc-local` world and binds native RakNet to `127.0.0.1:26261`. This task also starts the local TLS ingress, so the companion shell works against the same server.
3. After the local gameplay server is ready, run **Start Autonomous NPC Engine (local non-Steam)** or choose the matching Java launch profile. The engine signs in to a generated local account, creates or restores its character, and runs the autonomous workflow. Use **Launch PZ Client (local non-Steam)** to start the ordinary client. Add `127.0.0.1:26261` in its Join menu with a separate username and password. The isolated world spawns both nearby in Muldraugh.

Companion v2 ends at host authorization. The gameplay launch exercises character admission, world loading and simulation through native RakNet. The TLS certificate generated for this loopback workflow lives in local development state.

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
| `engine` (default) | Persistent admitted simulation with the autonomous door workflow. |
| `connect` | Account admission and login-queue grant, with discovery of required local mod IDs. |
| `validate-content` | Native script registry and shared Lua load, then the server confirms matching Lua, script, and animation checksums. |
| `join` | Content validation followed by admission of the primary character. The client loads an existing live profile or creates a default unemployed character if the slot is empty or the previous character died. The server chooses its spawn and assigns the online player ID. |
| `stream-world` | Character admission followed by a 3×3 chunk window centered on the server-assigned spawn. The bot assembles and validates server chunks, then integrates native squares and objects into an `IsoCell`. |
| `walk` | Stream the spawn window, restore the admitted native player, and walk to the tile specified by `NPC_WALK_TARGET=x,y`. |
| `coexist` | Stream the spawn window, restore the admitted player, and run native simulation for zombies delegated to this connection. |

The individual milestone commands log in as the configured account and run their bounded scenarios. `walk` accepts an optional destination in `x,y` form; otherwise it uses `NPC_WALK_TARGET`.

The content runtime stages the selected local mods in a fresh directory under `NPC_CACHE_DIR`. It runs shared Lua and includes the client and server Lua files in the native checksum. Client UI Lua and server Lua execution stay outside the headless runtime. A character admission result is available as `NPC_EVENT CHARACTER_ADMITTED <online-id>`.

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

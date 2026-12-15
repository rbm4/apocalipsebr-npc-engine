# ApocalipseBR NPC Engine

A standalone Java 25 client for Project Zomboid multiplayer account and character admission. It uses the original RakNet libraries in non-Steam mode. Project Zomboid and its native libraries are supplied by the local installation.

## Build against the installed game

Run `mvn package`. On Windows the default is `Z:/SteamLibrary/steamapps/common/ProjectZomboid/projectzomboid.jar`. Linux defaults to `/opt/pzserver/java/projectzomboid.jar`. Use `-Dpz.game.jar=/absolute/path/to/projectzomboid.jar` for an installation in a different location. Maven reads the archive at that path on each run, so a game update selects a new decompilation cache automatically. `-Dpz.steam.build=<build-id>` optionally records the installation's Steam build ID.

Vineflower runs in `generate-sources`. Its cache under `decompiled/` is keyed by the Vineflower version and the original JAR's SHA-256. Compilation uses the binary API in that same JAR. The package contains owned Java classes and `pz-build.properties`. On startup, the bot checks the actual game archive on the classpath against the build's fingerprint. Rebuild and rerun integration tests when the installed game changes.

## Check local definitions

```sh
java -cp "$BOT_JAR:$PZ_GAME_JAR" cloud.apocalipse.pz.npc.Main check-content my-mod /path/to/mods
```

Pass roots whose immediate subdirectories are individual mods. The command uses the game's Build 42 metadata reader, expands required dependencies, and applies common and versioned script overrides. `check-content` runs the original parser and produces detached definition bodies. Use `validate-content` for a server-driven load of the actual game registries and checksum exchange.

## Connect to a server

Set `NPC_HOST`, `NPC_USERNAME`, `NPC_PASSWORD`, and `NPC_CACHE_DIR` for a non-Steam server and an ordinary account. Optional variables are `NPC_PORT` (default 16261), `NPC_LOCAL_PORT` (OS-selected by default), `NPC_SERVER_PASSWORD`, `NPC_MOD_ROOTS` (platform path-list separator), `NPC_TIMEOUT_SECONDS` (25), and `NPC_HOLD_SECONDS` (0). Account and server passwords are read from the child environment.

On Linux, set `PZ_HOME`, `PZ_GAME_JAR`, and `BOT_JAR` to absolute paths. Launch from the game runtime directory with the matching Linux libraries.

```sh
cd "$PZ_HOME"
export LD_LIBRARY_PATH="$PZ_HOME:$PZ_HOME/linux64:$PZ_HOME/java"
java --enable-native-access=ALL-UNNAMED --add-exports=java.base/jdk.internal.misc=ALL-UNNAMED \
  -Djava.awt.headless=true -Dzomboid.steam=0 "-Djava.library.path=$LD_LIBRARY_PATH" \
  -cp "$BOT_JAR:$PZ_GAME_JAR" cloud.apocalipse.pz.npc.Main connect
```

On Windows use `;` between classpath entries and point `java.library.path` at the Windows game directory. Choose the last argument for the desired milestone.

| Command | Completion |
| --- | --- |
| `connect` | Account admission and login-queue grant, with discovery of required local mod IDs. |
| `validate-content` | Native script registry and shared Lua load, then the server confirms matching Lua, script, and animation checksums. |
| `join` | Content validation followed by admission of the primary character. The client loads an existing live profile or creates a default unemployed character if the slot is empty or the previous character died. The server chooses its spawn and assigns the online player ID. |

The content runtime stages the selected local mods in a fresh directory under `NPC_CACHE_DIR`. It runs shared Lua and includes the client and server Lua files in the native checksum. Client UI Lua and server Lua execution stay outside the headless runtime. A character admission result is available as `NPC_EVENT CHARACTER_ADMITTED <online-id>`. The client can remain connected for `NPC_HOLD_SECONDS` and then disconnects. The server's ordinary player-update timeout still applies during the hold. Character admission is the last milestone, before local world initialization or gameplay.

## Test against a disposable vanilla server

```sh
mvn verify -Pserver-integration -Dpz.it.home=/absolute/path/to/full/dedicated-server
```

The Windows defaults already select the local Project Zomboid installation. The Linux `pz.it.home` default is `/opt/pzserver`. An explicit `pz.game.jar` must point to the JAR matching the selected runtime's resources and natives.

Failsafe starts a server and the packaged client as separate JVMs, provisions ordinary accounts in a disposable cache, and removes `DISPLAY` and `WAYLAND_DISPLAY` from both child environments. It verifies login, queue grant, denial, timeout, interruption, and disconnect. A modded scenario checks a registered item from shared Lua, requires all three checksums to match, and verifies that a changed mod script prevents character admission. The same scenario creates a character, reconnects with the persisted profile, and uses a second ordinary account to observe the first character's server-assigned ID. Redacted fixture logs are under `target/server-integration/`. Keep the raw `server-cache` directories local because vanilla writes its own logs and account databases there.

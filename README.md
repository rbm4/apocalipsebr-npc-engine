# ApocalipseBR NPC Engine

A standalone Java 25 client for the opening Project Zomboid multiplayer handshake. The client uses the original RakNet libraries in non-Steam mode and exits after receiving account admission and a login-queue grant. Project Zomboid and its native libraries are supplied by the local installation.

## Build against the installed game

Run `mvn package`. On Windows the default is `Z:/SteamLibrary/steamapps/common/ProjectZomboid/projectzomboid.jar`. Linux defaults to `/opt/pzserver/java/projectzomboid.jar`. Use `-Dpz.game.jar=/absolute/path/to/projectzomboid.jar` for an installation in a different location. Maven reads the archive at that path on each run, so a game update selects a new decompilation cache automatically. `-Dpz.steam.build=<build-id>` optionally records the installation's Steam build ID.

Vineflower runs in `generate-sources`. Its cache under `decompiled/` is keyed by the Vineflower version and the original JAR's SHA-256. Compilation uses the binary API in that same JAR. The package contains owned Java classes and `pz-build.properties`. On startup, the bot checks the actual game archive on the classpath against the build's fingerprint. Rebuild and rerun integration tests when the installed game changes.

## Check local definitions

```sh
java -cp "$BOT_JAR:$PZ_GAME_JAR" cloud.apocalipse.pz.npc.Main check-content my-mod /path/to/mods
```

Pass roots whose immediate subdirectories are individual mods. The command uses the game's Build 42 metadata reader, expands required dependencies, and applies common and versioned script overrides. The original script parser loads detached definition bodies. `check-content` exercises discovery and parsing without initializing gameplay registries or Lua. A native `ScriptManager` spike could parse the module, but the standalone item bucket raised load errors when asked to register the test item. Full registry bootstrap and content checksum validation remain later milestones.

## Run the handshake

Set `NPC_HOST`, `NPC_USERNAME`, `NPC_PASSWORD`, and `NPC_CACHE_DIR` for a non-Steam server and an ordinary account. Optional variables are `NPC_PORT` (default 16261), `NPC_LOCAL_PORT` (OS-selected by default), `NPC_SERVER_PASSWORD`, `NPC_MOD_ROOTS` (platform path-list separator), `NPC_TIMEOUT_SECONDS` (25), and `NPC_HOLD_SECONDS` (0). Account and server passwords are read from the child environment.

On Linux, set `PZ_HOME`, `PZ_GAME_JAR`, and `BOT_JAR` to absolute paths. Launch from the game runtime directory with the matching Linux libraries.

```sh
cd "$PZ_HOME"
export LD_LIBRARY_PATH="$PZ_HOME:$PZ_HOME/linux64:$PZ_HOME/java"
java --enable-native-access=ALL-UNNAMED --add-exports=java.base/jdk.internal.misc=ALL-UNNAMED \
  -Djava.awt.headless=true -Dzomboid.steam=0 "-Djava.library.path=$LD_LIBRARY_PATH" \
  -cp "$BOT_JAR:$PZ_GAME_JAR" cloud.apocalipse.pz.npc.Main connect
```

On Windows use `;` between classpath entries and point `java.library.path` at the Windows game directory. The `NPC_EVENT` output distinguishes transport, login, content requirements, queue status, and disconnect. A successful run ends before character admission. `CHECKSUM_PENDING` means checksum validation has not taken place.

## Test against a disposable vanilla server

```sh
mvn verify -Pserver-integration -Dpz.it.home=/absolute/path/to/full/dedicated-server
```

The Windows defaults already select the local Project Zomboid installation. The Linux `pz.it.home` default is `/opt/pzserver`. An explicit `pz.game.jar` must point to the JAR matching the selected runtime's resources and natives.

Failsafe starts a server and the packaged client as separate JVMs, provisions an ordinary account in a disposable cache, and removes `DISPLAY` and `WAYLAND_DISPLAY` from both child environments. It verifies login, queue grant and disconnect against the server's connection records, with additional denial, timeout, server interruption, and required-mod scenarios. Redacted fixture logs are under `target/server-integration/`. Keep the raw `server-cache` directories local because vanilla writes its own logs and account databases there.

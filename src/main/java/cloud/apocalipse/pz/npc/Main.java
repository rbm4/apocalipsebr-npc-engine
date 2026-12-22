package cloud.apocalipse.pz.npc;

import cloud.apocalipse.pz.npc.bootstrap.ConnectionConfig;
import cloud.apocalipse.pz.npc.compatibility.GameBuild;
import cloud.apocalipse.pz.npc.content.DefinitionLoader;
import cloud.apocalipse.pz.npc.content.ModCatalog;
import cloud.apocalipse.pz.npc.session.LoginSession;
import cloud.apocalipse.pz.npc.transport.CompanionConnection;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import zombie.ZomboidFileSystem;

public final class Main {
    private Main() { }

    public static void main(String[] args) {
        try {
            if (args.length == 0) args = new String[] {"engine"};
            if ("--help".equals(args[0])) {
                System.out.println("Usage: engine (default) | build-info | check-content <mod-id[,mod-id...]> <mods-root>... | shell | connect | validate-content | join | stream-world | walk | coexist");
                return;
            }
            GameBuild build = GameBuild.verify();
            switch (args[0]) {
                case "build-info" -> System.out.println(build);
                case "shell" -> {
                    try {
                        InteractiveShell.run();
                    } catch (InterruptedException error) {
                        Thread.currentThread().interrupt();
                        System.err.println("Shell interrupted.");
                        System.exit(1);
                    }
                }
                case "check-content" -> {
                    if (args.length < 3) {
                        throw new IllegalArgumentException("check-content requires mod IDs and at least one mods root");
                    }
                    var roots = Arrays.stream(args).skip(2).map(Path::of).toList();
                    var mods = ModCatalog.discover(roots).resolve(Arrays.asList(args[1].split(",")));
                    var definitions = DefinitionLoader.load(mods);
                    System.out.println("Resolved mods " + mods.stream().map(ModCatalog.Mod::id).toList());
                    System.out.println("Parsed definitions " + definitions.keySet().stream().sorted().toList());
                }
                case "connect", "validate-content", "join", "stream-world", "walk", "coexist", "engine" -> {
                    var goal = switch (args[0]) {
                        case "join" -> LoginSession.Goal.CHARACTER;
                        case "stream-world" -> LoginSession.Goal.WORLD;
                        case "walk" -> LoginSession.Goal.WALK;
                        case "coexist" -> LoginSession.Goal.COEXIST;
                        case "engine" -> LoginSession.Goal.ENGINE;
                        case "validate-content" -> LoginSession.Goal.CONTENT;
                        default -> LoginSession.Goal.CONNECTION;
                    };
                    int status = connect(build, goal, System.getenv());
                    // The game's asset loader owns non-daemon workers in the simulation process.
                    if (status != 0 || goal.simulatesZombies() || ((goal == LoginSession.Goal.CONTENT || goal == LoginSession.Goal.WORLD)
                            && ConnectionConfig.Transport.fromEnvironment(System.getenv()) == ConnectionConfig.Transport.COMPANION)) {
                        System.exit(status);
                    }
                }
                default -> throw new IllegalArgumentException("Unknown command. Run with --help for usage.");
            }
        } catch (IOException | IllegalArgumentException | LinkageError error) {
            System.err.println(error.getMessage());
            System.exit(1);
        }
    }

    static int connect(GameBuild build, LoginSession.Goal goal, Map<String, String> environment) {
        var stopping = new AtomicBoolean();
        var stopped = new CountDownLatch(1);
        Thread hook = new Thread(() -> {
            stopping.set(true);
            try {
                stopped.await(8, TimeUnit.SECONDS);
            } catch (InterruptedException error) {
                Thread.currentThread().interrupt();
            }
        }, "npc-shutdown");
        Runtime.getRuntime().addShutdownHook(hook);
        try {
            if (ConnectionConfig.Transport.fromEnvironment(environment) == ConnectionConfig.Transport.COMPANION) {
                if (goal != LoginSession.Goal.CONNECTION && goal != LoginSession.Goal.ENGINE && goal != LoginSession.Goal.CONTENT && goal != LoginSession.Goal.WORLD) {
                    throw new IllegalArgumentException("Companion mode currently supports engine, stream-world, validate-content and connect");
                }
                var config = ConnectionConfig.Companion.fromEnvironment(environment);
                LoginSession.openEventLog(config.cache());
                LoginSession.event("RUNTIME_VALIDATED", build.sha256(), "companion");
                new CompanionConnection(config, build, stopping).run(goal == LoginSession.Goal.ENGINE || goal == LoginSession.Goal.WORLD, goal != LoginSession.Goal.CONNECTION,
                        goal == LoginSession.Goal.ENGINE, goal == LoginSession.Goal.ENGINE && config.hold().isZero());
                return 0;
            }
            var config = ConnectionConfig.fromEnvironment(environment);
            if ("1".equals(System.getProperty("zomboid.steam"))) {
                throw new IOException("The supported transport mode is non-Steam");
            }
            Files.createDirectories(config.cache());
            ZomboidFileSystem.instance.setCacheDir(config.cache().toString());
            var catalog = ModCatalog.discover(config.modRoots());
            LoginSession.event("RUNTIME_VALIDATED", build.sha256(), "non-steam");
            return new LoginSession(config, catalog, stopping, goal).run();
        } catch (IOException | IllegalArgumentException | LinkageError error) {
            LoginSession.event("FAILED", error.getClass().getSimpleName());
            if (goal.simulatesZombies() && !(error instanceof IllegalArgumentException)) {
                error.printStackTrace(System.err);
            } else {
                System.err.println(error.getMessage());
            }
            return 1;
        } catch (RuntimeException error) {
            LoginSession.event("FAILED", error.getClass().getSimpleName());
            if (goal.streamsWorld()) {
                error.printStackTrace(System.err);
            }
            return 1;
        } catch (InterruptedException error) {
            Thread.currentThread().interrupt();
            LoginSession.event("STOPPED");
            return 1;
        } finally {
            LoginSession.closeEventLog();
            stopped.countDown();
            if (!stopping.get()) {
                try {
                    Runtime.getRuntime().removeShutdownHook(hook);
                } catch (IllegalStateException ignored) {
                    // Shutdown has already started.
                }
            }
        }
    }
}

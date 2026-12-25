package cloud.apocalipse.pz.npc.bootstrap;

import cloud.apocalipse.pz.companion.Wire.ApiKey;
import java.io.File;
import java.nio.file.Path;
import java.time.Duration;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import java.util.regex.Pattern;

public record ConnectionConfig(String host, int port, int localPort, String username, String password,
        String serverPassword, Path cache, List<Path> modRoots, Duration timeout, Duration hold, boolean reloadCenter,
        PathTarget walkTarget) {
    public enum Transport {
        RAKNET, COMPANION;

        public static Transport fromEnvironment(Map<String, String> env) {
            return switch (env.getOrDefault("NPC_TRANSPORT", "raknet")) {
                case "raknet" -> RAKNET;
                case "companion" -> COMPANION;
                default -> throw new IllegalArgumentException("NPC_TRANSPORT must be raknet or companion");
            };
        }
    }

    public enum CompanionBehavior {
        ROAM, DOOR_PROBE, ALIFE;

        static CompanionBehavior fromEnvironment(Map<String, String> env) {
            return switch (env.getOrDefault("NPC_COMPANION_BEHAVIOR", "roam")) {
                case "roam" -> ROAM;
                case "door-probe" -> DOOR_PROBE;
                case "alife" -> ALIFE;
                default -> throw new IllegalArgumentException("NPC_COMPANION_BEHAVIOR must be roam, door-probe or alife");
            };
        }
    }

    public record Companion(String host, int port, ApiKey apiKey, Duration timeout, Duration hold, Path cache,
                            Duration contentTimeout, Duration worldTimeout, CompanionBehavior behavior,
                            String alifeProfile, boolean alifeConsole, int actorSlots) {
        public static Companion fromEnvironment(Map<String, String> env) {
            return new Companion(required(env, "NPC_HOST"), number(env, "NPC_PORT", 16271, 1, 65535),
                    ApiKey.parse(required(env, "NPC_COMPANION_API_KEY")),
                    Duration.ofSeconds(number(env, "NPC_TIMEOUT_SECONDS", 10, 1, 300)),
                    Duration.ofSeconds(number(env, "NPC_HOLD_SECONDS", 0, 0, 300)),
                    (env.containsKey("NPC_CACHE_DIR") ? Path.of(required(env, "NPC_CACHE_DIR"))
                            : Path.of(System.getProperty("user.home"), ".apocbr-npc-engine")).toAbsolutePath(),
                    Duration.ofSeconds(number(env, "NPC_CONTENT_TIMEOUT_SECONDS", 3600, 30, 86400)),
                    Duration.ofSeconds(number(env, "NPC_WORLD_TIMEOUT_SECONDS", 180, 30, 600)),
                    CompanionBehavior.fromEnvironment(env), env.get("NPC_ALIFE_PROFILE"),
                    Boolean.parseBoolean(env.getOrDefault("NPC_ALIFE_CONSOLE", "false")),
                    number(env, "NPC_COMPANION_SLOTS", 1, 1, cloud.apocalipse.pz.companion.Wire.ACTOR_SLOTS));
        }
    }

    public static ConnectionConfig fromEnvironment(Map<String, String> env) {
        return new ConnectionConfig(required(env, "NPC_HOST"), number(env, "NPC_PORT", 16261, 1, 65535),
                number(env, "NPC_LOCAL_PORT", 0, 0, 65535), required(env, "NPC_USERNAME"),
                required(env, "NPC_PASSWORD"), env.getOrDefault("NPC_SERVER_PASSWORD", ""),
                Path.of(required(env, "NPC_CACHE_DIR")).toAbsolutePath(),
                Arrays.stream(env.getOrDefault("NPC_MOD_ROOTS", "").split(Pattern.quote(File.pathSeparator)))
                        .filter(root -> !root.isBlank()).map(Path::of).toList(),
                Duration.ofSeconds(number(env, "NPC_TIMEOUT_SECONDS", 25, 1, 300)),
                Duration.ofSeconds(number(env, "NPC_HOLD_SECONDS", 0, 0, 300)),
                Boolean.parseBoolean(env.getOrDefault("NPC_RELOAD_CENTER", "false")), PathTarget.parse(env.get("NPC_WALK_TARGET")));
    }

    private static String required(Map<String, String> env, String key) {
        String value = env.get(key);
        if (value == null || value.isBlank()) {
            throw new IllegalArgumentException("Set " + key);
        }
        return value;
    }

    private static int number(Map<String, String> env, String key, int fallback, int min, int max) {
        try {
            int value = Integer.parseInt(env.getOrDefault(key, Integer.toString(fallback)));
            if (value >= min && value <= max) {
                return value;
            }
        } catch (NumberFormatException ignored) {
            // Emit the variable name without echoing input.
        }
        throw new IllegalArgumentException(key + " must be between " + min + " and " + max);
    }

    @Override public String toString() {
        return "ConnectionConfig[port=" + port + ", localPort=" + localPort + ", timeout=" + timeout + "]";
    }

    public record PathTarget(int x, int y) {
        static PathTarget parse(String value) {
            if (value == null) {
                return null;
            }
            String[] tiles = value.split(",", -1);
            if (tiles.length == 2) {
                try {
                    return new PathTarget(Integer.parseInt(tiles[0].strip()), Integer.parseInt(tiles[1].strip()));
                } catch (NumberFormatException ignored) {
                    // Report configuration without echoing environment data.
                }
            }
            throw new IllegalArgumentException("NPC_WALK_TARGET requires two comma-separated tile coordinates");
        }
    }
}

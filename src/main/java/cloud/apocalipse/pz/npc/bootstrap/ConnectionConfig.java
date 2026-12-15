package cloud.apocalipse.pz.npc.bootstrap;

import java.io.File;
import java.nio.file.Path;
import java.time.Duration;
import java.util.Arrays;
import java.util.List;
import java.util.Map;
import java.util.regex.Pattern;

public record ConnectionConfig(String host, int port, int localPort, String username, String password,
        String serverPassword, Path cache, List<Path> modRoots, Duration timeout, Duration hold, boolean reloadCenter) {
    public static ConnectionConfig fromEnvironment(Map<String, String> env) {
        return new ConnectionConfig(required(env, "NPC_HOST"), number(env, "NPC_PORT", 16261, 1, 65535),
                number(env, "NPC_LOCAL_PORT", 0, 0, 65535), required(env, "NPC_USERNAME"),
                required(env, "NPC_PASSWORD"), env.getOrDefault("NPC_SERVER_PASSWORD", ""),
                Path.of(required(env, "NPC_CACHE_DIR")).toAbsolutePath(),
                Arrays.stream(env.getOrDefault("NPC_MOD_ROOTS", "").split(Pattern.quote(File.pathSeparator)))
                        .filter(root -> !root.isBlank()).map(Path::of).toList(),
                Duration.ofSeconds(number(env, "NPC_TIMEOUT_SECONDS", 25, 1, 300)),
                Duration.ofSeconds(number(env, "NPC_HOLD_SECONDS", 0, 0, 300)),
                Boolean.parseBoolean(env.getOrDefault("NPC_RELOAD_CENTER", "false")));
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
}

package cloud.apocalipse.pz.npc;

import cloud.apocalipse.pz.npc.bootstrap.ConnectionConfig.Transport;
import java.io.BufferedReader;
import java.io.Console;
import java.io.IOException;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;

/** Interactive command front end; each game session runs in an isolated JVM. */
final class InteractiveShell {
    private static final String[] COMMANDS = {
        "connect", "validate-content", "join", "stream-world", "walk", "coexist", "engine"
    };

    private InteractiveShell() { }

    static void run() throws IOException, InterruptedException {
        var console = System.console();
        var input = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8));
        System.out.println("NPC Engine interactive shell. Type help for commands or exit to quit.");
        var transport = Transport.fromEnvironment(System.getenv());
        Map<String, String> credentials;
        if (transport == Transport.COMPANION) {
            String apiKey = System.getenv("NPC_COMPANION_API_KEY");
            if (apiKey == null || apiKey.isBlank()) apiKey = readSecret(console, input, "API key: ");
            if (apiKey == null) return;
            credentials = Map.of("NPC_COMPANION_API_KEY", apiKey);
        } else {
            String username = readUsername(console, input);
            if (username == null) return;
            String password = readSecret(console, input, "Password: ");
            if (password == null) return;
            credentials = Map.of("NPC_USERNAME", username, "NPC_PASSWORD", password);
        }
        printHelp(transport);

        var active = new AtomicReference<Process>();
        Thread shutdownHook = new Thread(() -> {
            Process child = active.get();
            stopChild(child);
        }, "npc-shell-shutdown");
        Runtime.getRuntime().addShutdownHook(shutdownHook);
        try {
            commandLoop(input, transport, credentials, active);
        } finally {
            try {
                Runtime.getRuntime().removeShutdownHook(shutdownHook);
            } catch (IllegalStateException ignored) {
                // The JVM is already shutting down.
            }
            Process child = active.get();
            stopChild(child);
        }
    }

    private static String readUsername(Console console, BufferedReader input) throws IOException {
        while (true) {
            String username = console == null ? readLine(input, "Username: ") : console.readLine("Username: ");
            if (username == null) {
                return null;
            }
            username = username.trim();
            if (!username.isEmpty()) {
                return username;
            }
            System.out.println("Username cannot be empty.");
        }
    }

    private static String readSecret(Console console, BufferedReader input, String prompt) throws IOException {
        if (console == null) System.out.println("No terminal console detected; credential input will be visible.");
        while (true) {
            String password;
            if (console == null) {
                password = readLine(input, prompt);
            } else {
                char[] characters = console.readPassword("%s", prompt);
                if (characters == null) {
                    return null;
                }
                password = new String(characters);
                Arrays.fill(characters, '\0');
            }
            if (password == null) {
                return null;
            }
            if (!password.isBlank()) {
                return password;
            }
            System.out.println("Password cannot be empty.");
        }
    }

    private static String readLine(BufferedReader input, String prompt) throws IOException {
        System.out.print(prompt);
        System.out.flush();
        return input.readLine();
    }

    private static void commandLoop(BufferedReader input, Transport transport, Map<String, String> credentials,
            AtomicReference<Process> active)
            throws IOException, InterruptedException {
        while (true) {
            String line = readLine(input, "npc> ");
            if (line == null) {
                System.out.println();
                return;
            }
            String[] parts = line.trim().isEmpty() ? new String[0] : line.trim().split("\\s+");
            if (parts.length == 0) {
                continue;
            }
            if ("exit".equalsIgnoreCase(parts[0]) || "quit".equalsIgnoreCase(parts[0])) {
                return;
            }
            if ("help".equalsIgnoreCase(parts[0])) {
                printHelp(transport);
                continue;
            }
            Command command = parse(parts);
            if (command == null) {
                System.out.println("Unknown command or invalid arguments. Type help for available commands.");
                continue;
            }
            if (transport == Transport.COMPANION && !List.of("connect", "validate-content", "stream-world", "engine").contains(command.action())) {
                System.out.println("Companion commands are connect, validate-content, stream-world and engine. Use RakNet for character and world commands.");
                continue;
            }
            int status = execute(command, credentials, active);
            System.out.println("Command finished with status " + status + ".");
        }
    }

    static Command parse(String[] parts) {
        if (parts.length == 1) {
            for (String action : COMMANDS) {
                if (action.equalsIgnoreCase(parts[0])) {
                    return new Command(action, null);
                }
            }
        }
        if (parts.length == 2 && "walk".equalsIgnoreCase(parts[0])
                && parts[1].matches("-?\\d+,-?\\d+")) {
            return new Command("walk", parts[1]);
        }
        return null;
    }

    private static int execute(Command command, Map<String, String> credentials, AtomicReference<Process> active)
            throws IOException, InterruptedException {
        List<String> arguments = new ArrayList<>();
        arguments.add(Path.of(System.getProperty("java.home"), "bin", isWindows() ? "java.exe" : "java").toString());
        for (String argument : java.lang.management.ManagementFactory.getRuntimeMXBean().getInputArguments()) {
            if (!argument.startsWith("-agentlib:jdwp") && !argument.startsWith("-Xrunjdwp")) {
                arguments.add(argument);
            }
        }
        arguments.add("-cp");
        arguments.add(System.getProperty("java.class.path"));
        arguments.add(Main.class.getName());
        arguments.add(command.action());

        var builder = new ProcessBuilder(arguments).inheritIO();
        Map<String, String> environment = builder.environment();
        environment.putAll(credentials);
        if ("engine".equals(command.action())) {
            environment.putIfAbsent("NPC_HOLD_SECONDS", "60");
        }
        if (command.walkTarget() != null) {
            environment.put("NPC_WALK_TARGET", command.walkTarget());
        }
        Process child = builder.start();
        active.set(child);
        try {
            return child.waitFor();
        } catch (InterruptedException error) {
            stopChild(child);
            throw error;
        } finally {
            active.compareAndSet(child, null);
        }
    }

    private static void stopChild(Process child) {
        if (child == null || !child.isAlive()) {
            return;
        }
        child.destroy();
        try {
            if (!child.waitFor(5, TimeUnit.SECONDS)) {
                child.destroyForcibly();
            }
        } catch (InterruptedException error) {
            Thread.currentThread().interrupt();
            child.destroyForcibly();
        }
    }

    private static boolean isWindows() {
        return System.getProperty("os.name").toLowerCase(Locale.ROOT).contains("win");
    }

    private static void printHelp(Transport transport) {
        System.out.println("Commands:");
        if (transport == Transport.COMPANION) {
            System.out.println("  connect          Authenticate the NPC host and run a bounded TLS probe");
            System.out.println("  validate-content Synchronize and validate the server mods and native registries");
            System.out.println("  stream-world     Reconstruct and validate the actor's streamed world");
            System.out.println("  engine           Validate content, acquire a character and maintain its streamed world");
            System.out.println("  help             Show this help");
            System.out.println("  exit             Quit the shell");
            return;
        }
        System.out.println("  connect          Authenticate and verify account admission");
        System.out.println("  validate-content Load local required mods and validate checksums");
        System.out.println("  join             Load or create the primary character");
        System.out.println("  stream-world     Join and stream the spawn area");
        System.out.println("  walk [x,y]       Walk to a tile (or use NPC_WALK_TARGET)");
        System.out.println("  coexist          Run the stationary player/zombie simulation session");
        System.out.println("  engine           Test the autonomous door workflow and living simulation");
        System.out.println("  help             Show this help");
        System.out.println("  exit             Quit the shell");
        System.out.println("Each command starts a fresh game-session process using the configured NPC_* environment.");
    }

    record Command(String action, String walkTarget) { }
}

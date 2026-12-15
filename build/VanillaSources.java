import java.io.IOException;
import java.io.File;
import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.StandardOpenOption;
import java.security.DigestInputStream;
import java.security.MessageDigest;
import java.util.Comparator;
import java.util.HexFormat;
import java.util.List;
import java.util.Map;
import java.util.Properties;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.regex.Pattern;
import org.jetbrains.java.decompiler.main.decompiler.ConsoleDecompiler;
import org.jetbrains.java.decompiler.main.decompiler.PrintStreamLogger;

class VanillaSources {
    private static final List<String> REQUIRED = List.of("zombie/network/FakeClientManager.java",
            "zombie/network/GameClient.java", "zombie/network/ConnectionDetails.java",
            "zombie/gameStates/ConnectToServerState.java", "zombie/scripting/ScriptManager.java");

    public static void main(String[] args) throws Exception {
        Path jar = Path.of(args[0]);
        if (!jar.isAbsolute() || !Files.isRegularFile(jar)) {
            throw new IOException("Set -Dpz.game.jar to an absolute path to the original game JAR: " + jar);
        }
        String hash = sha256(jar);
        Path cache = Files.createDirectories(Path.of(args[1]));
        String key = "vineflower-" + args[3] + "-" + hash;
        Path sources = cache.resolve(key);
        try (var lockFile = FileChannel.open(cache.resolve(key + ".lock"),
                StandardOpenOption.CREATE, StandardOpenOption.WRITE); var lock = lockFile.lock()) {
            if (!Files.isRegularFile(sources.resolve(".complete")) || !hasReferences(sources)) {
                Path staging = Files.createTempDirectory(cache, ".staging-");
                try {
                    decompile(jar, staging);
                    if (!hasReferences(staging)) {
                        throw new IOException("Vineflower did not generate all required client references");
                    }
                    if (!hash.equals(sha256(jar))) {
                        throw new IOException("The original game JAR changed during decompilation. Rerun when the installation is stable.");
                    }
                    Files.createFile(staging.resolve(".complete"));
                    deleteTree(sources);
                    Files.move(staging, sources, StandardCopyOption.ATOMIC_MOVE);
                } finally {
                    deleteTree(staging);
                }
            }
        }
        var build = new Properties();
        build.setProperty("game.sha256", hash);
        build.setProperty("game.version", gameVersion(sources));
        build.setProperty("steam.build", args[4]);
        build.setProperty("vineflower.version", args[3]);
        build.setProperty("java.version", Runtime.version().toString());
        Path evidence = Path.of(args[2]);
        Files.createDirectories(evidence.getParent());
        try (var output = Files.newOutputStream(evidence)) {
            build.store(output, "Original game build inputs");
        }
        System.out.println("Vanilla references: " + sources);
    }

    private static String sha256(Path jar) throws Exception {
        var digest = MessageDigest.getInstance("SHA-256");
        try (var input = new DigestInputStream(Files.newInputStream(jar), digest)) {
            input.transferTo(java.io.OutputStream.nullOutputStream());
        }
        return HexFormat.of().formatHex(digest.digest());
    }

    private static void decompile(Path jar, Path output) throws IOException {
        var failed = new AtomicBoolean();
        var logger = new PrintStreamLogger(System.err) {
            @Override public void writeMessage(String message, Severity severity) {
                if (severity == Severity.ERROR) {
                    failed.set(true);
                }
                super.writeMessage(message, severity);
            }

            @Override public void writeMessage(String message, Severity severity, Throwable error) {
                if (severity == Severity.ERROR) {
                    failed.set(true);
                }
                super.writeMessage(message, severity, error);
            }
        };
        try (var decompiler = new FolderDecompiler(output.toFile(), logger)) {
            decompiler.addSource(jar.toFile());
            decompiler.addWhitelist("zombie/");
            decompiler.decompileContext();
        }
        if (failed.get()) {
            throw new IOException("Vineflower reported errors while decompiling " + jar);
        }
    }

    private static final class FolderDecompiler extends ConsoleDecompiler {
        private FolderDecompiler(File output, PrintStreamLogger logger) {
            super(output, Map.of("skip-extra-files", "1", "thread-count", "4", "log-level", "error"), logger, SaveType.FOLDER);
        }
    }

    private static String gameVersion(Path sources) throws IOException {
        var version = Pattern.compile("new GameVersion\\((\\d+), (\\d+), (\\d+), \"([^\"]*)\"\\)")
                .matcher(Files.readString(sources.resolve("zombie/core/Core.java")));
        return version.find() ? version.group(1) + "." + version.group(2) + "." + version.group(3) + version.group(4)
                : "unspecified";
    }

    private static boolean hasReferences(Path directory) {
        return Files.isRegularFile(directory.resolve("zombie/core/Core.java"))
                && REQUIRED.stream().allMatch(path -> Files.isRegularFile(directory.resolve(path)));
    }

    private static void deleteTree(Path directory) throws IOException {
        if (Files.exists(directory)) {
            try (var files = Files.walk(directory)) {
                for (Path path : files.sorted(Comparator.reverseOrder()).toList()) {
                    Files.delete(path);
                }
            }
        }
    }
}

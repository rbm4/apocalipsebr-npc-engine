package cloud.apocalipse.pz.npc.compatibility;

import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.URISyntaxException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.DigestInputStream;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.HexFormat;
import java.util.Properties;

public record GameBuild(String sha256, String gameVersion, String steamBuild, String decompiler, String buildJava) {
    public static GameBuild verify() throws IOException {
        var build = new Properties();
        try (InputStream input = GameBuild.class.getResourceAsStream("/pz-build.properties")) {
            if (input == null) {
                throw new IOException("Build fingerprint missing. Package the application with Maven.");
            }
            build.load(input);
        }
        var expected = new GameBuild(build.getProperty("game.sha256"), build.getProperty("game.version"),
                build.getProperty("steam.build"), build.getProperty("vineflower.version"), build.getProperty("java.version"));
        try {
            // Loading the class object does not initialize the engine.
            Path actualJar = Path.of(zombie.core.Core.class.getProtectionDomain().getCodeSource().getLocation().toURI());
            String actual = sha256(actualJar);
            if (!actual.equals(expected.sha256())) {
                throw new IOException("Game JAR fingerprint mismatch at " + actualJar + ". Expected " + expected.sha256()
                        + ", found " + actual);
            }
        } catch (URISyntaxException | NoClassDefFoundError error) {
            throw new IOException("Put the original game JAR on the runtime classpath", error);
        }
        return expected;
    }

    public static String sha256(Path file) throws IOException {
        try {
            var digest = MessageDigest.getInstance("SHA-256");
            try (var input = new DigestInputStream(Files.newInputStream(file), digest)) {
                input.transferTo(OutputStream.nullOutputStream());
            }
            return HexFormat.of().formatHex(digest.digest());
        } catch (NoSuchAlgorithmException error) {
            throw new IllegalStateException("SHA-256 is unavailable", error);
        }
    }
}

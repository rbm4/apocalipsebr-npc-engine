package cloud.apocalipse.pz.npc.session;

import cloud.apocalipse.pz.companion.ObservationWire;
import cloud.apocalipse.pz.npc.bootstrap.ConnectionConfig.Companion;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.util.Locale;
import java.util.Properties;
import java.util.UUID;

/** Durable semantic memory of one companion installation and slot. */
final class ALifeMemory {
    private static final int MAX_CONTACTS = 128;
    private final String id;
    private final Path file;
    private final Properties introductions = new Properties();

    ALifeMemory(Companion config, int slot) throws IOException {
        String scope = config.host().toLowerCase(Locale.ROOT) + "\n" + config.port() + "\n"
                + config.apiKey().id() + "\n" + slot;
        id = UUID.nameUUIDFromBytes(scope.getBytes(StandardCharsets.UTF_8)).toString();
        file = config.cache().resolve("alife-memory").resolve(id + ".properties");
        if (Files.exists(file)) {
            if (Files.size(file) > 64 * 1024) throw new IOException("Companion memory exceeds its size limit");
            try (var reader = Files.newBufferedReader(file)) {
                introductions.load(reader);
            }
            if (introductions.size() > MAX_CONTACTS || introductions.stringPropertyNames().stream()
                    .anyMatch(key -> !ObservationWire.validPlayerName(key) || !"true".equals(introductions.getProperty(key)))) {
                throw new IOException("Invalid companion semantic memory");
            }
        }
    }

    String id() { return id; }

    boolean knows(String key) { return introductions.containsKey(key); }

    boolean remember(String key) throws IOException {
        if (!ObservationWire.validPlayerName(key)) return false;
        if (knows(key)) return true;
        if (introductions.size() >= MAX_CONTACTS) return false;
        Files.createDirectories(file.getParent());
        Path temporary = Files.createTempFile(file.getParent(), "memory-", ".tmp");
        var saved = new Properties();
        saved.putAll(introductions);
        saved.setProperty(key, "true");
        try {
            try (var writer = Files.newBufferedWriter(temporary)) {
                saved.store(writer, null);
            }
            Files.move(temporary, file, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
            introductions.setProperty(key, "true");
            return true;
        } finally {
            Files.deleteIfExists(temporary);
        }
    }
}

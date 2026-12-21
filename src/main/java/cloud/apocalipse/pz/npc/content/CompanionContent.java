package cloud.apocalipse.pz.npc.content;

import cloud.apocalipse.pz.companion.Wire;
import cloud.apocalipse.pz.npc.compatibility.GameBuild;
import cloud.apocalipse.pz.npc.session.LoginSession;
import java.io.DataInputStream;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.StandardOpenOption;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.zip.ZipInputStream;
import zombie.core.skinnedmodel.advancedanimation.AdvancedAnimator;
import zombie.network.GameClient;
import zombie.scripting.ScriptManager;

/** Verified archive cache and native loading for a server-selected content generation. */
public final class CompanionContent implements AutoCloseable {
    private final Path cache;
    private final Wire.ContentOffer offer;
    private final Path archive;
    private Path runtimeCache;
    private boolean loading;
    private boolean closed;

    public CompanionContent(Path cache, Wire.ContentOffer offer) throws IOException {
        this.cache = Files.createDirectories(cache);
        this.offer = offer;
        archive = Files.createDirectories(cache.resolve("archives")).resolve(offer.digest() + ".zip");
    }

    public boolean cached() throws IOException {
        return Files.isRegularFile(archive) && Files.size(archive) == offer.size()
                && GameBuild.sha256(archive).equals(offer.digest());
    }

    public Path temporaryArchive() throws IOException {
        return Files.createTempFile(archive.getParent(), "download-", ".part");
    }

    public void install(Path partial) throws IOException {
        if (Files.size(partial) != offer.size() || !GameBuild.sha256(partial).equals(offer.digest())) {
            throw new IOException("Downloaded companion content does not match its SHA-256 offer");
        }
        try {
            Files.move(partial, archive, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
        } catch (IOException moveFailure) {
            // Another engine sharing this cache may already have installed the same verified artifact.
            if (!cached()) throw moveFailure;
            Files.deleteIfExists(partial);
        }
    }

    public Wire.Checksums load() throws IOException {
        Path staging;
        synchronized (this) {
            if (closed || loading || runtimeCache != null) throw new IOException("Companion content runtime already used");
            staging = Files.createTempDirectory(cache, "content-");
            runtimeCache = staging;
            loading = true;
        }
        try {
            extract(staging);
            var ids = new ArrayList<String>();
            var versions = new ArrayList<String>();
            try (var order = new DataInputStream(Files.newInputStream(staging.resolve("order.bin")))) {
                int count = order.readInt();
                if (count < 0 || count > 10_000) throw new IOException("Invalid mod order count");
                for (int i = 0; i < count; i++) {
                    String id = order.readUTF();
                    String version = order.readUTF();
                    if (id.isBlank() || !safeSegment(version)) throw new IOException("Invalid mod metadata");
                    ids.add(id);
                    versions.add(version);
                }
                Wire.requireEnd(order);
            }
            var ordered = ModCatalog.discover(List.of(staging.resolve("mods"))).resolve(ids);
            if (!ordered.stream().map(ModCatalog.Mod::id).toList().equals(ids)) {
                throw new IOException("Resolved mod order differs from the server's loaded registry");
            }
            for (int i = 0; i < ordered.size(); i++) {
                var mod = ordered.get(i);
                Path expected = staging.resolve("mods/" + i).resolve(versions.get(i));
                // A valid common-only B42 mod can have no physical version directory.
                if (!mod.version().toAbsolutePath().normalize().equals(expected.toAbsolutePath().normalize())) {
                    throw new IOException("Resolved mod version differs for " + mod.id());
                }
            }
            LoginSession.event("CONTENT_RESOLVED", Integer.toString(ordered.size()));
            HeadlessContent.loadStaged(staging, ordered, true);
            LoginSession.event("MODS_LOADED", Integer.toString(ordered.size()));
            return new Wire.Checksums(GameClient.checksum, ScriptManager.instance.getChecksum(), AdvancedAnimator.getChecksum());
        } catch (IOException | RuntimeException | LinkageError failure) {
            close();
            throw failure;
        } finally {
            synchronized (this) {
                loading = false;
                if (closed) close();
            }
        }
    }

    @Override public synchronized void close() {
        closed = true;
        if (loading) return;
        Path staging = runtimeCache;
        if (staging == null) return;
        runtimeCache = null;
        // Retain the native diagnostic logs, but release the potentially large per-process mod tree.
        Path mods = staging.resolve("mods");
        try {
            if (Files.exists(mods)) {
                try (var paths = Files.walk(mods)) {
                    for (Path path : paths.sorted(java.util.Comparator.reverseOrder()).toList()) {
                        try {
                            Files.deleteIfExists(path);
                        } catch (IOException busy) {
                            path.toFile().deleteOnExit();
                        }
                    }
                }
            }
            Files.deleteIfExists(staging.resolve("order.bin"));
            try {
                Files.deleteIfExists(staging);
            } catch (java.nio.file.DirectoryNotEmptyException logsRetained) {
                // Native diagnostics and runtime files are retained.
            }
        } catch (IOException failure) {
            System.err.println("Companion runtime content cleanup failed: " + failure.getMessage());
        }
    }

    private void extract(Path staging) throws IOException {
        long total = 0;
        int count = 0;
        var names = new HashSet<String>();
        byte[] buffer = new byte[64 * 1024];
        try (var zip = new ZipInputStream(Files.newInputStream(archive))) {
            for (var entry = zip.getNextEntry(); entry != null; entry = zip.getNextEntry()) {
                if (Thread.currentThread().isInterrupted()) throw new IOException("Content extraction interrupted");
                String name = entry.getName();
                String relative = entry.isDirectory() ? name.substring(0, name.length() - 1) : name;
                if (++count > Wire.MAX_ARCHIVE_ENTRIES || !(relative.equals("order.bin") || relative.equals("mods") || relative.startsWith("mods/"))
                        || !names.add(relative.toLowerCase(Locale.ROOT))) {
                    throw new IOException("Invalid or duplicate content archive entry");
                }
                for (String segment : relative.split("/", -1)) {
                    if (!safeSegment(segment)) throw new IOException("Unsafe content archive path");
                }
                Path target = staging.resolve(relative).normalize();
                if (!target.startsWith(staging)) throw new IOException("Content path escapes staging directory");
                if (entry.isDirectory()) {
                    if (zip.read() != -1) throw new IOException("Content archive directory has a data body");
                    Files.createDirectories(target);
                } else {
                    Files.createDirectories(target.getParent());
                    try (var output = Files.newOutputStream(target, StandardOpenOption.CREATE_NEW)) {
                        for (int size; (size = zip.read(buffer)) != -1;) {
                            total = Math.addExact(total, size);
                            if (total > Wire.MAX_EXTRACTED_BYTES) throw new IOException("Extracted content exceeds limit");
                            output.write(buffer, 0, size);
                        }
                    }
                }
                zip.closeEntry();
            }
        }
    }

    private static boolean safeSegment(String segment) {
        return !segment.isEmpty() && !segment.equals(".") && !segment.equals("..")
                && !segment.endsWith(".") && !segment.endsWith(" ") && !segment.matches(".*[\\\\/:*?\"<>|\\p{Cntrl}].*")
                && !segment.matches("(?i)(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\\..*)?");
    }
}

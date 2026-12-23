package cloud.apocalipse.pz.npc.content;

import cloud.apocalipse.pz.companion.Wire;
import cloud.apocalipse.pz.npc.compatibility.GameBuild;
import cloud.apocalipse.pz.npc.session.LoginSession;
import java.io.DataInputStream;
import java.io.IOException;
import java.nio.channels.FileChannel;
import java.nio.channels.FileLock;
import java.nio.channels.OverlappingFileLockException;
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
    private final Path partial;
    private final Path downloadLock;
    private Path runtimeCache;
    private boolean loading;
    private boolean closed;

    public CompanionContent(Path cache, Wire.ContentOffer offer) throws IOException {
        this.cache = Files.createDirectories(cache);
        this.offer = offer;
        archive = Files.createDirectories(cache.resolve("archives")).resolve(offer.digest() + ".zip");
        partial = archive.resolveSibling(offer.digest() + ".part");
        downloadLock = archive.resolveSibling(offer.digest() + ".lock");
    }

    public boolean cached() throws IOException {
        return verified(archive);
    }

    private boolean verified(Path path) throws IOException {
        return Files.isRegularFile(path) && Files.size(path) == offer.size()
                && GameBuild.sha256(path).equals(offer.digest());
    }

    /** Retain complete blocks across process exits. A torn last block is downloaded again. */
    public long resumeOffset() throws IOException, InterruptedException {
        return locked(() -> cached() ? offer.size() : alignedPartialSize());
    }

    public long append(long offset, byte[] bytes) throws IOException, InterruptedException {
        if (offset < 0 || offset >= offer.size() || offset % Wire.CONTENT_BLOCK_SIZE != 0
                || bytes.length != Math.min(Wire.CONTENT_BLOCK_SIZE, offer.size() - offset)) {
            throw new IOException("Invalid companion content block offset or length");
        }
        return locked(() -> {
            if (!Files.exists(partial) && cached()) return offer.size();
            long current = alignedPartialSize();
            // Another process may have advanced, installed or invalidated this digest while we fetched.
            if (current != offset) return current;
            try (var output = Files.newOutputStream(partial, StandardOpenOption.CREATE, StandardOpenOption.APPEND)) {
                output.write(bytes);
            }
            return offset + bytes.length;
        });
    }

    /** Publish only a complete verified archive. An invalid prefix must be fetched afresh. */
    public boolean finishDownload() throws IOException, InterruptedException {
        return locked(() -> {
            if (cached()) {
                Files.deleteIfExists(partial);
                return true;
            }
            if (alignedPartialSize() != offer.size()) return false;
            if (!verified(partial)) {
                Files.deleteIfExists(partial);
                return false;
            }
            publishVerified();
            return true;
        });
    }

    private long alignedPartialSize() throws IOException {
        if (!Files.exists(partial)) return 0;
        long size = Files.size(partial);
        if (size == offer.size()) return size;
        long aligned = size > offer.size() ? 0 : size - size % Wire.CONTENT_BLOCK_SIZE;
        if (size != aligned) {
            try (var channel = FileChannel.open(partial, StandardOpenOption.WRITE)) {
                channel.truncate(aligned);
            }
        }
        return aligned;
    }

    private void publishVerified() throws IOException {
        try {
            Files.move(partial, archive, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
        } catch (IOException moveFailure) {
            // Another engine sharing this cache may already have installed the same verified artifact.
            if (!cached()) throw moveFailure;
            Files.deleteIfExists(partial);
        }
    }

    @FunctionalInterface
    private interface DiskOperation<T> {
        T execute() throws IOException;
    }

    private <T> T locked(DiskOperation<T> operation) throws IOException, InterruptedException {
        // Keep the lock file itself stable so every process coordinates on the same filesystem object.
        try (var channel = FileChannel.open(downloadLock, StandardOpenOption.CREATE, StandardOpenOption.WRITE)) {
            while (true) {
                if (Thread.interrupted()) throw new InterruptedException("Content cache operation interrupted");
                FileLock lock = null;
                try {
                    lock = channel.tryLock();
                } catch (OverlappingFileLockException busy) {
                    // Another engine thread in this JVM has the same digest lock.
                }
                if (lock != null) {
                    try (FileLock held = lock) {
                        return operation.execute();
                    }
                }
                Thread.sleep(50);
            }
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

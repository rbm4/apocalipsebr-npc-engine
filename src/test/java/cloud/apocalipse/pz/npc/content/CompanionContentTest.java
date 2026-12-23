package cloud.apocalipse.pz.npc.content;

import cloud.apocalipse.pz.companion.Wire;
import cloud.apocalipse.pz.npc.compatibility.GameBuild;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;
import static org.junit.jupiter.api.Assertions.*;

class CompanionContentTest {
    @TempDir Path cache;

    @Test void corruptArtifactCannotBecomeAValidCacheHit() throws Exception {
        byte[] valid = {1, 2, 3};
        Path source = Files.write(cache.resolve("source.zip"), valid);
        var offer = new Wire.ContentOffer(GameBuild.sha256(source), valid.length);
        var content = new CompanionContent(cache, offer);
        assertEquals(3, content.append(0, new byte[]{1, 2, 4}));
        assertFalse(content.finishDownload());
        assertFalse(content.cached());
        assertEquals(0, content.resumeOffset());
        content.append(0, valid);
        assertTrue(content.finishDownload());
        assertTrue(content.cached());
        Files.write(cache.resolve("archives").resolve(offer.digest() + ".zip"), new byte[]{1, 2, 4});
        assertFalse(content.cached());
    }

    @Test void archiveCannotExtractOutsideItsStagingDirectory() throws Exception {
        Path source = cache.resolve("source.zip");
        try (var zip = new ZipOutputStream(Files.newOutputStream(source))) {
            zip.putNextEntry(new ZipEntry("mods/../../escaped.txt"));
            zip.write(1);
            zip.closeEntry();
        }
        var content = new CompanionContent(cache, new Wire.ContentOffer(GameBuild.sha256(source), Files.size(source)));
        content.append(0, Files.readAllBytes(source));
        assertTrue(content.finishDownload());
        assertThrows(IOException.class, content::load);
        assertFalse(Files.exists(cache.resolve("escaped.txt")));
    }

    @Test void interruptedAndTornBlocksResumeAtLastCompleteBoundary() throws Exception {
        byte[] bytes = new byte[Wire.CONTENT_BLOCK_SIZE * 2 + 5];
        new java.util.Random(42).nextBytes(bytes);
        Path source = Files.write(cache.resolve("source.zip"), bytes);
        var offer = new Wire.ContentOffer(GameBuild.sha256(source), bytes.length);
        try (var first = new CompanionContent(cache, offer)) {
            assertEquals(0, first.resumeOffset());
            assertEquals(Wire.CONTENT_BLOCK_SIZE, first.append(0, java.util.Arrays.copyOf(bytes, Wire.CONTENT_BLOCK_SIZE)));
        }
        Path partial = cache.resolve("archives").resolve(offer.digest() + ".part");
        Files.write(partial, new byte[]{4, 5, 6}, java.nio.file.StandardOpenOption.APPEND);
        try (var resumed = new CompanionContent(cache, offer)) {
            assertEquals(Wire.CONTENT_BLOCK_SIZE, resumed.resumeOffset());
            assertEquals(Wire.CONTENT_BLOCK_SIZE, Files.size(partial));
            assertEquals(Wire.CONTENT_BLOCK_SIZE * 2L, resumed.append(Wire.CONTENT_BLOCK_SIZE,
                    java.util.Arrays.copyOfRange(bytes, Wire.CONTENT_BLOCK_SIZE, Wire.CONTENT_BLOCK_SIZE * 2)));
            resumed.append(Wire.CONTENT_BLOCK_SIZE * 2L, java.util.Arrays.copyOfRange(bytes, Wire.CONTENT_BLOCK_SIZE * 2, bytes.length));
            assertEquals(bytes.length, resumed.resumeOffset());
            assertTrue(resumed.finishDownload());
            assertTrue(resumed.cached());
            assertFalse(Files.exists(partial));
        }
    }

    @Test void concurrentSessionsDoNotAppendDuplicateBlocks() throws Exception {
        byte[] bytes = new byte[Wire.CONTENT_BLOCK_SIZE + 3];
        new java.util.Random(42).nextBytes(bytes);
        Path source = Files.write(cache.resolve("source.zip"), bytes);
        var offer = new Wire.ContentOffer(GameBuild.sha256(source), bytes.length);
        var first = new CompanionContent(cache, offer);
        var second = new CompanionContent(cache, offer);
        byte[] block = java.util.Arrays.copyOf(bytes, Wire.CONTENT_BLOCK_SIZE);
        try (var threads = java.util.concurrent.Executors.newFixedThreadPool(2)) {
            var a = threads.submit(() -> first.append(0, block));
            var b = threads.submit(() -> second.append(0, block));
            assertEquals(Wire.CONTENT_BLOCK_SIZE, a.get());
            assertEquals(Wire.CONTENT_BLOCK_SIZE, b.get());
        }
        byte[] tail = java.util.Arrays.copyOfRange(bytes, Wire.CONTENT_BLOCK_SIZE, bytes.length);
        assertEquals(bytes.length, first.append(Wire.CONTENT_BLOCK_SIZE, tail));
        assertTrue(first.finishDownload());
        assertEquals(bytes.length, second.append(Wire.CONTENT_BLOCK_SIZE, tail));
        assertTrue(second.finishDownload());
        assertTrue(second.cached());
    }
}

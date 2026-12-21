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

    @Test void corruptArtifactCannotBecomeAValidCacheHit() throws IOException {
        byte[] valid = {1, 2, 3};
        Path source = Files.write(cache.resolve("source.zip"), valid);
        var offer = new Wire.ContentOffer(GameBuild.sha256(source), valid.length);
        var content = new CompanionContent(cache, offer);
        Path partial = content.temporaryArchive();
        Files.write(partial, new byte[]{1, 2, 4});
        assertThrows(IOException.class, () -> content.install(partial));
        assertFalse(content.cached());
        Files.write(partial, valid);
        content.install(partial);
        assertTrue(content.cached());
        Files.write(cache.resolve("archives").resolve(offer.digest() + ".zip"), new byte[]{1, 2, 4});
        assertFalse(content.cached());
    }

    @Test void archiveCannotExtractOutsideItsStagingDirectory() throws IOException {
        Path source = cache.resolve("source.zip");
        try (var zip = new ZipOutputStream(Files.newOutputStream(source))) {
            zip.putNextEntry(new ZipEntry("mods/../../escaped.txt"));
            zip.write(1);
            zip.closeEntry();
        }
        var content = new CompanionContent(cache, new Wire.ContentOffer(GameBuild.sha256(source), Files.size(source)));
        Path partial = content.temporaryArchive();
        Files.copy(source, partial, java.nio.file.StandardCopyOption.REPLACE_EXISTING);
        content.install(partial);
        assertThrows(IOException.class, content::load);
        assertFalse(Files.exists(cache.resolve("escaped.txt")));
    }
}

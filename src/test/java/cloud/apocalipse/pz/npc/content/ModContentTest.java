package cloud.apocalipse.pz.npc.content;

import static org.junit.jupiter.api.Assertions.*;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.io.TempDir;

class ModContentTest {
    @TempDir Path root;

    @Test
    void resolvesDependenciesAndLoadsVersionedDefinitionsWithoutGameStartup() throws IOException {
        write("base/common/mod.info", "name=NPC base\nid=npc-base\n");
        write("base/common/media/scripts/base.txt", "module Npc { item BaseItem { Weight = 0.1, } }");
        write("main/42/mod.info", "name=NPC main\nid=npc-main\nrequire=npc-base\n");
        write("main/common/media/scripts/sample.txt", "module Npc { item Overridden { Weight = 0.2, } }");
        Path selected = write("main/42/media/scripts/sample.txt", "module Npc { item Sample { Weight = 0.3, } }");
        write("main/99/mod.info", "name=Future NPC main\nid=npc-future\n");
        var mods = ModCatalog.discover(List.of(root)).resolve(List.of("npc-main"));
        assertEquals(List.of("npc-base", "npc-main"), mods.stream().map(ModCatalog.Mod::id).toList());
        var definitions = DefinitionLoader.load(mods);
        assertEquals(selected, definitions.get("item:Npc.Sample").source());
        assertTrue(definitions.get("item:Npc.Sample").script().contains("Weight = 0.3"));
        assertNotNull(definitions.get("item:Npc.BaseItem"));
        assertFalse(definitions.containsKey("item:Npc.Overridden"));
    }

    @Test
    void identifiesMissingDependency() throws IOException {
        write("main/42/mod.info", "name=NPC main\nid=npc-main\nrequire=npc-required\n");
        var catalog = ModCatalog.discover(List.of(root));
        var error = assertThrows(ModCatalog.ContentException.class, () -> catalog.resolve(List.of("npc-main")));
        assertEquals("npc-required", error.modId());
        assertEquals("missing", error.reason());
    }

    private Path write(String relative, String contents) throws IOException {
        Path path = root.resolve(relative);
        Files.createDirectories(path.getParent());
        return Files.writeString(path, contents);
    }
}

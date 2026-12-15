package cloud.apocalipse.pz.npc.content;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import zombie.scripting.ScriptParser;

/** Reads selected mod script definitions with the game's parser, without bootstrapping a world. */
public final class DefinitionLoader {
    private DefinitionLoader() { }

    public static Map<String, Definition> load(List<ModCatalog.Mod> mods) throws IOException {
        Map<String, Path> overlay = new LinkedHashMap<>();
        for (var mod : mods) {
            indexScripts(mod.common(), overlay);
            indexScripts(mod.version(), overlay);
        }
        Map<String, Definition> definitions = new LinkedHashMap<>();
        var order = Comparator.<String, Boolean>comparing(name -> !Path.of(name).getFileName().toString().startsWith("template_"))
                .thenComparing(Comparator.naturalOrder());
        for (String name : overlay.keySet().stream().sorted(order).toList()) {
            Path file = overlay.get(name);
            try {
                var root = ScriptParser.parse(ScriptParser.stripComments(Files.readString(file)));
                for (var module : root.children) {
                    if ("module".equals(module.type) && module.id != null) {
                        for (var block : module.children) {
                            if (block.id != null) {
                                var script = new StringBuilder();
                                block.prettyPrint(0, script);
                                definitions.put(block.type + ":" + module.id + "." + block.id,
                                        new Definition(block.type, module.id + "." + block.id, file, script.toString()));
                            }
                        }
                    }
                }
            } catch (RuntimeException error) {
                throw new IOException("Cannot parse mod definitions in " + file, error);
            }
        }
        return Map.copyOf(definitions);
    }

    private static void indexScripts(Path root, Map<String, Path> overlay) throws IOException {
        Path scripts = root.resolve("media/scripts");
        if (Files.isDirectory(scripts)) {
            try (var files = Files.walk(scripts)) {
                for (Path file : files.filter(Files::isRegularFile).sorted().toList()) {
                    String relative = scripts.relativize(file).toString().replace('\\', '/').toLowerCase(Locale.ROOT);
                    if (relative.endsWith(".txt")) {
                        overlay.put(relative, file);
                    }
                }
            }
        }
    }

    public record Definition(String type, String fullName, Path source, String script) { }
}

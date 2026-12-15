package cloud.apocalipse.pz.npc.content;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import zombie.ZomboidFileSystem;
import zombie.gameStates.ChooseGameInfo;

/** Local Build 42 content inventory, with required mods expanded in server order. */
public final class ModCatalog {
    private final Map<String, Mod> installed;

    private ModCatalog(Map<String, Mod> installed) {
        this.installed = Map.copyOf(installed);
    }

    public static ModCatalog discover(List<Path> roots) throws IOException {
        Map<String, Mod> installed = new LinkedHashMap<>();
        for (Path root : roots) {
            try (var folders = Files.list(root.toRealPath())) {
                for (Path folder : folders.filter(Files::isDirectory).sorted().toList()) {
                    if (folder.getFileName().toString().equalsIgnoreCase("examplemod")) {
                        continue;
                    }
                    String version = ZomboidFileSystem.instance.getModVersionDirName(folder);
                    if (!Files.isRegularFile(folder.resolve(version).resolve("mod.info"))
                            && !Files.isRegularFile(folder.resolve("common/mod.info"))) {
                        continue;
                    }
                    var fileLookup = ZomboidFileSystem.instance.ignoreActiveFileMap;
                    boolean previousLookup = fileLookup.get();
                    ChooseGameInfo.Mod metadata;
                    try {
                        // This path is already selected and absolute. The vanilla media map has not started.
                        fileLookup.set(true);
                        metadata = ChooseGameInfo.readModInfo(folder.toString());
                    } finally {
                        fileLookup.set(previousLookup);
                    }
                    if (metadata == null) {
                        throw new IOException("Invalid mod.info in " + folder);
                    }
                    var requires = metadata.getRequire() == null ? List.<String>of() : metadata.getRequire();
                    var mod = new Mod(metadata.getId(), Path.of(metadata.getCommonDir()),
                            Path.of(metadata.getVersionDir()), requires.stream().map(String::trim).toList(),
                            metadata.isAvailableSelf());
                    installed.putIfAbsent(mod.id(), mod);
                }
            }
        }
        return new ModCatalog(installed);
    }

    public List<Mod> resolve(List<String> requested) throws IOException {
        Map<String, Mod> ordered = new LinkedHashMap<>();
        Set<String> active = new HashSet<>();
        for (String id : requested) {
            append(id, null, ordered, active);
        }
        return List.copyOf(ordered.values());
    }

    private void append(String id, String dependent, Map<String, Mod> ordered, Set<String> active) throws IOException {
        if (ordered.containsKey(id)) {
            return;
        }
        Mod mod = installed.get(id);
        if (mod == null || !mod.available()) {
            throw new ContentException(id, mod == null ? "missing" : "incompatible-version", dependent);
        }
        if (!active.add(id)) {
            throw new ContentException(id, "cyclic-dependency", dependent);
        }
        for (String requirement : mod.requires()) {
            if (!requirement.isEmpty()) {
                append(requirement, id, ordered, active);
            }
        }
        active.remove(id);
        ordered.put(id, mod);
    }

    public record Mod(String id, Path common, Path version, List<String> requires, boolean available) { }

    public static final class ContentException extends IOException {
        private final String modId;
        private final String reason;

        private ContentException(String modId, String reason, String dependent) {
            super(reason + " mod " + modId + (dependent == null ? "" : " required by " + dependent));
            this.modId = modId;
            this.reason = reason;
        }

        public String modId() { return modId; }
        public String reason() { return reason; }
    }
}

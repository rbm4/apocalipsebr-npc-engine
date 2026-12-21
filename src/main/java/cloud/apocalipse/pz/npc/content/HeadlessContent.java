package cloud.apocalipse.pz.npc.content;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.logging.Handler;
import java.util.logging.Level;
import java.util.logging.LogRecord;
import java.util.logging.Logger;
import zombie.GameWindow;
import zombie.Lua.LuaManager;
import zombie.SandboxOptions;
import zombie.ZomboidFileSystem;
import zombie.characters.skills.CustomPerks;
import zombie.characters.skills.PerkFactory;
import zombie.core.Core;
import zombie.core.GameMode;
import zombie.core.Languages;
import zombie.core.Translator;
import zombie.core.physics.Bullet;
import zombie.core.skinnedmodel.ModelManager;
import zombie.core.skinnedmodel.advancedanimation.AdvancedAnimator;
import zombie.core.textures.NinePatchTexture;
import zombie.core.textures.NinePatchTextureAssetManager;
import zombie.core.textures.Texture;
import zombie.core.textures.TextureAssetManager;
import zombie.core.textures.TextureID;
import zombie.core.textures.TextureIDAssetManager;
import zombie.debug.DebugLog;
import zombie.iso.IsoWorld;
import zombie.network.GameClient;
import zombie.network.GameServer;
import zombie.sandbox.CustomSandboxOptions;
import zombie.scripting.ScriptManager;
import zombie.scripting.objects.ModRegistries;

/** Initializes vanilla definitions and shared Lua without starting the graphical client or a world. */
public final class HeadlessContent {
    private HeadlessContent() { }

    public static void load(Path cache, List<ModCatalog.Mod> mods, boolean simulateZombies) throws IOException {
        requireRuntimeDirectory();
        // The vanilla filesystem discovers local mods under its cache. Stage exactly the server's selection.
        Path contentCache = Files.createTempDirectory(cache, "content-");
        Path modRoot = Files.createDirectory(contentCache.resolve("mods"));
        for (int i = 0; i < mods.size(); i++) {
            var mod = mods.get(i);
            Path target = Files.createDirectory(modRoot.resolve(Integer.toString(i)));
            copyDirectory(mod.common(), target.resolve("common"));
            copyDirectory(mod.version(), target.resolve(mod.version().getFileName()));
        }

        initialize(contentCache, mods, simulateZombies);
    }

    /** The companion archive already contains the exact native mods directory. */
    static void loadStaged(Path contentCache, List<ModCatalog.Mod> mods, boolean simulateZombies) throws IOException {
        requireRuntimeDirectory();
        initialize(contentCache, mods, simulateZombies);
    }

    private static void requireRuntimeDirectory() throws IOException {
        if (!Files.isDirectory(Path.of("media/scripts")) || !Files.isDirectory(Path.of("media/lua"))) {
            throw new IOException("Start content loading from the matching game runtime directory");
        }
    }

    private static void initialize(Path contentCache, List<ModCatalog.Mod> mods, boolean simulateZombies) throws IOException {
        var fileSystem = ZomboidFileSystem.instance;
        fileSystem.setCacheDir(contentCache.toString());
        fileSystem.resetModCaches();
        fileSystem.setModFoldersOrder("mods");
        DebugLog.getInstance().init();
        fileSystem.init();
        var ordered = mods.stream().map(ModCatalog.Mod::id).toList();
        fileSystem.loadMods(ordered);
        if (!fileSystem.getModIDs().equals(ordered)) {
            throw new IOException("The game did not load the resolved mod order");
        }

        GameClient.client = true;
        Core.getInstance().setGameMode(GameMode.MULTIPLAYER);
        ModelManager.noOpenGL = true;
        Languages.instance.init();
        Translator.loadFiles();
        LuaManager.init();
        PerkFactory.init();
        CustomPerks.instance.init();
        CustomPerks.instance.initLua();
        CustomSandboxOptions.instance.init();
        CustomSandboxOptions.instance.initInstance(SandboxOptions.instance);
        ModRegistries.init();
        Bullet.init(); // The native vehicle-definition registry is used by ScriptManager.Load.
        TextureIDAssetManager.instance.create(TextureID.ASSET_TYPE, GameWindow.assetManagers);
        TextureAssetManager.instance.create(Texture.ASSET_TYPE, GameWindow.assetManagers);
        NinePatchTextureAssetManager.instance.create(NinePatchTexture.ASSET_TYPE, GameWindow.assetManagers);
        if (simulateZombies) {
            // The dedicated script loader avoids scheduling GPU icon uploads.
            GameServer.server = true;
            try {
                ScriptManager.instance.Load();
                HeadlessAnimation.load();
            } finally {
                GameServer.server = false;
            }
        } else {
            ScriptManager.instance.Load();
        }
        if (ScriptManager.instance.hasLoadErrors(true)) {
            throw new IOException("The game reported a critical script load error");
        }

        try {
            AdvancedAnimator.load();
            LuaManager.initChecksum();
            loadSharedLua();
            LuaManager.LoadDirBase("client", true);
            LuaManager.LoadDirBase("server", true);
            LuaManager.finishChecksum();
            ScriptManager.instance.LoadedAfterLua();
        } catch (Exception error) {
            throw new IOException("Could not complete the game's content or checksum bootstrap", error);
        }
        if (GameClient.checksum.isBlank() || ScriptManager.instance.getChecksum().isBlank()
                || AdvancedAnimator.getChecksum().isBlank()) {
            throw new IOException("The game did not produce all three content checksums");
        }
    }

    private static void loadSharedLua() throws Exception {
        var compilerLog = Logger.getLogger(LuaManager.class.getName());
        var executionLog = Logger.getLogger(IsoWorld.class.getName());
        var failures = new LuaFailures();
        compilerLog.addHandler(failures);
        executionLog.addHandler(failures);
        try {
            LuaManager.LoadDirBase("shared");
        } finally {
            compilerLog.removeHandler(failures);
            executionLog.removeHandler(failures);
        }
        if (failures.failed) {
            throw new IOException("The game reported an error loading shared Lua");
        }
    }

    private static void copyDirectory(Path source, Path target) throws IOException {
        if (!Files.isDirectory(source)) {
            return;
        }
        try (var files = Files.walk(source)) {
            var entries = files.iterator();
            while (entries.hasNext()) {
                Path entry = entries.next();
                Path destination = target.resolve(source.relativize(entry));
                if (Files.isSymbolicLink(entry)) {
                    throw new IOException("Mod content contains a symbolic link: " + entry);
                }
                if (Files.isDirectory(entry)) {
                    Files.createDirectories(destination);
                } else if (Files.isRegularFile(entry)) {
                    Files.copy(entry, destination);
                }
            }
        }
    }

    private static final class LuaFailures extends Handler {
        private boolean failed;

        @Override public void publish(LogRecord record) {
            if (record.getLevel().intValue() >= Level.SEVERE.intValue()) {
                failed = true;
            }
        }

        @Override public void flush() { }
        @Override public void close() { }
    }
}

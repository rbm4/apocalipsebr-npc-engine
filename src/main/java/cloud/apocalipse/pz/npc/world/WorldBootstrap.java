package cloud.apocalipse.pz.npc.world;

import cloud.apocalipse.pz.npc.protocol.ConnectionDetailsDecoder.Details;
import java.io.IOException;
import java.lang.reflect.InvocationTargetException;
import java.util.List;
import zombie.GameTime;
import zombie.Lua.LuaManager;
import zombie.SandboxOptions;
import zombie.ZomboidFileSystem;
import zombie.core.Core;
import zombie.core.skinnedmodel.ModelManager;
import zombie.erosion.ErosionConfig;
import zombie.erosion.ErosionGlobals;
import zombie.globalObjects.CGlobalObjects;
import zombie.iso.IsoCell;
import zombie.iso.IsoChunk;
import zombie.iso.IsoChunkMap;
import zombie.iso.IsoMetaCell;
import zombie.iso.IsoMetaGrid;
import zombie.iso.IsoWorld;
import zombie.iso.sprite.IsoSpriteManager;
import zombie.iso.weather.fx.WeatherFxMask;
import zombie.network.GameClient;
import zombie.network.ServerOptions;
import zombie.scripting.ScriptManager;
import zombie.world.WorldDictionary;
import zombie.world.WorldDictionaryException;

/** The world data needed by the native chunk decoder, without graphical or actor initialization. */
public final class WorldBootstrap {
    private static final List<TileFile> TILES = List.of(
            new TileFile("newtiledefinitions.tiles", 1), new TileFile("tiledefinitions_erosion.tiles", 2),
            new TileFile("tiledefinitions_overlays.tiles", 4), new TileFile("tiledefinitions_b42chunkcaching.tiles", 5),
            new TileFile("tiledefinitions_noiseworks.patch.tiles", -1), new TileFile("jumbo_trees_big.tiles", 6),
            new TileFile("jumbo_trees.tiles", 8));

    private WorldBootstrap() { }

    public static void readServerWorld(Details details) throws IOException {
        readServerWorld(details.map(), details.worldData());
    }

    public static void readServerWorld(String map, zombie.core.network.ByteBufferReader input) throws IOException {
        GameClient.gameMap = map;
        Core.gameMap(map);
        Core.gameSaveWorld("npc-stream");
        LuaManager.GlobalObject.createWorld(Core.gameSaveWorld());
        Core.getInstance().setNoSave(true);

        input.getInt(); // Suggested spawn coordinates are superseded by the admitted profile.
        input.getInt();
        input.getInt();
        int optionCount = input.getInt();
        if (optionCount < 0 || optionCount > 4096) {
            throw new IOException("Invalid server option count in connection details");
        }
        for (int i = 0; i < optionCount; i++) {
            ServerOptions.instance.putOption(input.getUTF(), input.getUTF());
        }
        SandboxOptions.instance.load(input.bb);
        SandboxOptions.instance.applySettings();
        SandboxOptions.instance.toLua();
        GameTime.getInstance().load(input);
        var erosion = new ErosionConfig();
        erosion.load(input);
        GameClient.instance.erosionConfig = erosion;
        CGlobalObjects.loadInitialState(input);
        input.getInt(); // Reset ID is only needed when persisting uploaded profile data.
        Core.getInstance().setPoisonousBerry(input.getUTF());
        Core.getInstance().setPoisonousMushroom(input.getUTF());
        int size = input.bb.getInt(input.position());
        if (size <= 0 || size > input.remaining() - Integer.BYTES) {
            throw new IOException("Invalid server world dictionary length");
        }
        WorldDictionary.loadDataFromServer(input);
    }

    public static IsoCell initialize(int chunkX, int chunkY) throws IOException {
        var world = IsoWorld.instance;
        var fileSystem = ZomboidFileSystem.instance;
        var sprites = IsoSpriteManager.instance;
        ModelManager.noOpenGL = true;
        for (TileFile tile : TILES) {
            world.LoadTileDefinitionsPropertyStrings(sprites, fileSystem.getMediaPath("tile_definitions/" + tile.name()), tile.number());
        }
        fileSystem.loadModTileDefPropertyStrings();
        call(world, "SetCustomPropertyValues", new Class<?>[0]);
        call(world, "GenerateTilePropertyLookupTables", new Class<?>[0]);
        for (TileFile tile : TILES) {
            world.LoadTileDefinitions(sprites, fileSystem.getMediaPath("tile_definitions/" + tile.name()), tile.number());
        }
        call(world, "registerFakeJumboTree", new Class<?>[]{IsoSpriteManager.class, int.class}, sprites, 7);
        fileSystem.loadModTileDefs();
        ScriptManager.instance.PostTileDefinitions();
        try {
            // Door updates invalidate the game's CPU-side weather masks, even without a renderer.
            WeatherFxMask.init();
        } catch (Exception error) {
            throw new IOException("Cannot initialize the native weather-mask state used by object updates", error);
        }
        ErosionGlobals.Boot(sprites);
        try {
            WorldDictionary.init();
        } catch (WorldDictionaryException error) {
            throw new IOException("Cannot initialize the server's world dictionary", error);
        }
        ScriptManager.instance.PostWorldDictionaryInit();
        // Chunk bodies arrive from the server. The local generation pipeline also runs server-only Lua.
        IsoChunkMap.setWorldStartPos(chunkX * 8, chunkY * 8);
        var cell = new IsoCell(IsoChunkMap.chunkWidthInTiles, IsoChunkMap.chunkWidthInTiles);
        var map = cell.getChunkMap(0);
        map.worldX = chunkX;
        map.worldY = chunkY;
        return cell;
    }

    /** Initializes bounded map metadata for collision and pathfinding over received chunks. */
    public static IsoMetaGrid initializeStreamMetadata(List<IsoChunk> chunks) throws IOException {
        var grid = IsoWorld.instance.getMetaGrid();
        for (var chunk : chunks) {
            int x = Math.floorDiv(chunk.wx, 32);
            int y = Math.floorDiv(chunk.wy, 32);
            grid.minX = Math.min(grid.minX, x);
            grid.maxX = Math.max(grid.maxX, x);
            grid.minY = Math.min(grid.minY, y);
            grid.maxY = Math.max(grid.maxY, y);
        }
        int width = grid.maxX - grid.minX + 1;
        int height = grid.maxY - grid.minY + 1;
        if (width < 1 || width > 2 || height < 1 || height > 2) {
            throw new IOException("Unexpected metadata bounds for the streamed chunk window");
        }
        try {
            initializeMetaField(grid, "width", width);
            initializeMetaField(grid, "height", height);
            initializeMetaField(grid, "grid", new IsoMetaCell[width][height]);
        } catch (ReflectiveOperationException error) {
            throw new IOException("Cannot initialize native metadata for the streamed chunk window", error);
        }
        return grid;
    }

    private static void initializeMetaField(IsoMetaGrid grid, String name, Object value) throws ReflectiveOperationException {
        var field = IsoMetaGrid.class.getDeclaredField(name);
        field.setAccessible(true);
        field.set(grid, value);
    }

    private static void call(IsoWorld world, String method, Class<?>[] parameters, Object... args) throws IOException {
        try {
            var callback = IsoWorld.class.getDeclaredMethod(method, parameters);
            callback.setAccessible(true);
            callback.invoke(world, args);
        } catch (InvocationTargetException error) {
            throw new IOException("Native tile initialization failed in " + method, error.getCause());
        } catch (ReflectiveOperationException error) {
            throw new IOException("The installed game lacks native tile initialization method " + method, error);
        }
    }

    private record TileFile(String name, int number) { }
}

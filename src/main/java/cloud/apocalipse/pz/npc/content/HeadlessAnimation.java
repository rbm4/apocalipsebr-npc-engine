package cloud.apocalipse.pz.npc.content;

import java.io.IOException;
import java.time.Duration;
import java.util.concurrent.locks.LockSupport;
import zombie.GameWindow;
import zombie.core.skinnedmodel.ModelManager;
import zombie.core.skinnedmodel.advancedanimation.AnimNodeAssetManager;
import zombie.core.skinnedmodel.model.AiSceneAsset;
import zombie.core.skinnedmodel.model.AiSceneAssetManager;
import zombie.core.skinnedmodel.model.AnimationAsset;
import zombie.core.skinnedmodel.model.AnimationAssetManager;
import zombie.core.skinnedmodel.model.MeshAssetManager;
import zombie.core.skinnedmodel.model.Model;
import zombie.core.skinnedmodel.model.ModelAssetManager;
import zombie.core.skinnedmodel.model.ModelMesh;
import zombie.core.skinnedmodel.model.jassimp.JAssImpImporter;
import zombie.core.skinnedmodel.population.BeardStyles;
import zombie.core.skinnedmodel.population.ClothingDecals;
import zombie.core.skinnedmodel.population.ClothingItem;
import zombie.core.skinnedmodel.population.ClothingItemAssetManager;
import zombie.core.skinnedmodel.population.HairStyles;
import zombie.core.skinnedmodel.population.OutfitManager;
import zombie.core.skinnedmodel.population.VoiceStyles;
import zombie.network.GameClient;
import zombie.network.GameServer;

/** Initializes the same CPU-only skeletal assets that the dedicated server loads. */
public final class HeadlessAnimation {
    private HeadlessAnimation() { }

    public static void load() throws IOException {
        var assets = GameWindow.assetManagers;
        AiSceneAssetManager.instance.create(AiSceneAsset.ASSET_TYPE, assets);
        AnimationAssetManager.instance.create(AnimationAsset.ASSET_TYPE, assets);
        AnimNodeAssetManager.instance.create(AnimationAsset.ASSET_TYPE, assets);
        ClothingItemAssetManager.instance.create(ClothingItem.ASSET_TYPE, assets);
        MeshAssetManager.instance.create(ModelMesh.ASSET_TYPE, assets);
        ModelAssetManager.instance.create(Model.ASSET_TYPE, assets);
        ClothingDecals.init();
        HairStyles.init();
        BeardStyles.init();
        OutfitManager.init();
        VoiceStyles.init();
        JAssImpImporter.Init();
        // ModelManager.create gates framebuffer allocation on the dedicated-server flag.
        boolean previousServer = GameServer.server;
        boolean previousClient = GameClient.client;
        GameServer.server = true;
        GameClient.client = false;
        try {
            ModelManager.noOpenGL = true;
            ModelManager.instance.create();
            long deadline = System.nanoTime() + Duration.ofSeconds(50).toNanos();
            while (GameWindow.fileSystem.hasWork()) {
                if (Thread.currentThread().isInterrupted() || System.nanoTime() >= deadline) {
                    throw new IOException("Native animation assets did not load before the deadline");
                }
                GameWindow.fileSystem.updateAsyncTransactions();
                LockSupport.parkNanos(1_000_000);
            }
        } finally {
            GameServer.server = previousServer;
            GameClient.client = previousClient;
        }
    }
}

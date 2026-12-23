package cloud.apocalipse.pz.npc.session;

import java.util.concurrent.TimeUnit;
import se.krka.kahlua.vm.KahluaTable;

/** Owned by one brain or lease. Omitted replies do not replace the sample. */
final class ALifeNeedsCache {
    private static final long FRESHNESS_NANOS = TimeUnit.SECONDS.toNanos(3);
    private KahluaTable sample;
    private long sentAt;

    void accept(KahluaTable sample, long sentAt) {
        this.sample = sample;
        this.sentAt = sentAt;
    }

    void clear() {
        sample = null;
    }

    KahluaTable fresh(long now, boolean liveObservation) {
        long age = now - sentAt;
        return liveObservation && sample != null && age >= 0 && age < FRESHNESS_NANOS ? sample : null;
    }
}

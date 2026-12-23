package cloud.apocalipse.pz.npc.session;

import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.Assertions;
import se.krka.kahlua.j2se.J2SEPlatform;
import se.krka.kahlua.vm.KahluaTable;

class ALifeNeedsCacheTest {
    private static final long SENT_AT = TimeUnit.SECONDS.toNanos(10);
    private static final long ONE_SECOND = TimeUnit.SECONDS.toNanos(1);
    private static final long THREE_SECONDS = TimeUnit.SECONDS.toNanos(3);

    @Nested
    @DisplayName("Needs cache lifecycle")
    class NeedsCacheLifecycle {
        @Test
        @DisplayName("Retains omitted samples only until their original deadline")
        void testFreshRetainsSampleUntilOriginalDeadline() {
            ALifeNeedsCache cache = new ALifeNeedsCache();
            KahluaTable sample = table();
            cache.accept(sample, SENT_AT);
            Assertions.assertSame(sample, cache.fresh(SENT_AT + ONE_SECOND, true), "Sample should remain fresh");
            Assertions.assertNull(cache.fresh(SENT_AT + ONE_SECOND, false), "Sample should require a live observation");
            Assertions.assertSame(sample, cache.fresh(SENT_AT + THREE_SECONDS - 1, true),
                    "Sample should remain fresh through the final nanosecond");
            Assertions.assertNull(cache.fresh(SENT_AT + THREE_SECONDS, true), "Sample should expire at three seconds");
        }

        @Test
        @DisplayName("Measures freshness from the replacement sample timestamp")
        void testFreshUsesReplacementTimestamp() {
            ALifeNeedsCache cache = new ALifeNeedsCache();
            KahluaTable firstSample = table();
            KahluaTable replacement = table();
            long replacementSentAt = SENT_AT + THREE_SECONDS + ONE_SECOND;
            cache.accept(firstSample, SENT_AT);
            cache.accept(replacement, replacementSentAt);
            Assertions.assertSame(replacement, cache.fresh(replacementSentAt + ONE_SECOND, true),
                    "Replacement sample should be fresh from its own timestamp");
        }

        @Test
        @DisplayName("Does not carry a sample into a replacement lease")
        void testFreshDoesNotCarrySampleIntoReplacementLease() {
            ALifeNeedsCache previousLease = new ALifeNeedsCache();
            KahluaTable sample = table();
            previousLease.accept(sample, SENT_AT);
            ALifeNeedsCache replacementLease = new ALifeNeedsCache();
            Assertions.assertNull(replacementLease.fresh(SENT_AT + ONE_SECOND, true),
                    "Replacement lease should begin without a sample");
            Assertions.assertSame(sample, previousLease.fresh(SENT_AT + ONE_SECOND, true),
                    "Previous lease should retain its own fresh sample");
        }

        @Test
        @DisplayName("Clears a sample immediately")
        void testClearInvalidatesSample() {
            ALifeNeedsCache cache = new ALifeNeedsCache();
            cache.accept(table(), SENT_AT);
            cache.clear();
            Assertions.assertNull(cache.fresh(SENT_AT, true), "Cleared sample should no longer be fresh");
        }
    }

    private static KahluaTable table() {
        return J2SEPlatform.getInstance().newTable();
    }
}

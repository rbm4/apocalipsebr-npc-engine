package cloud.apocalipse.pz.npc.session;

import cloud.apocalipse.pz.companion.SelfCareWire;
import java.io.IOException;
import java.util.List;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class ALifeSelfCareTest {
    private static final long POLL_NANOS = TimeUnit.MILLISECONDS.toNanos(200);
    private static final long FRESHNESS_NANOS = TimeUnit.SECONDS.toNanos(3);
    private static final SelfCareWire.View VIEW = new SelfCareWire.View(List.of(
            new SelfCareWire.Item(41, SelfCareWire.Kind.EAT),
            new SelfCareWire.Item(42, SelfCareWire.Kind.DRINK),
            new SelfCareWire.Item(43, SelfCareWire.Kind.DRINK)), 0, false, false);

    @Test
    void scavengingUsesTheFreshInventoryToFindMissingSupplies() {
        var care = new ALifeSelfCare((short) 7);
        assertNull(care.scavengeNeed("drink", 100));
        care.observe(new SelfCareWire.View(List.of(), 0, false, false), 100);
        assertEquals(SelfCareWire.Kind.DRINK, care.scavengeNeed("drink", 100));
        assertEquals(SelfCareWire.Kind.EAT, care.scavengeNeed("food", 100));
        assertNull(care.scavengeNeed("rest", 100));
        assertFalse(care.observedAfter(100));
        care.observe(VIEW, 200);
        assertTrue(care.observedAfter(100));
        assertNull(care.scavengeNeed("drink", 200));
        assertNull(care.scavengeNeed("food", 200));
        assertNull(care.scavengeNeed("drink", 200 + FRESHNESS_NANOS));
    }

    @Test
    void testEligibleWishesSelectFirstMatchingViewItem() {
        long now = 1_000_000;
        ALifeSelfCare drink = new ALifeSelfCare((short) 7);
        drink.observe(VIEW, now);
        assertTrue(drink.tick("drink", true, now));
        SelfCareWire.Request drinkStart = drink.dispatch(now);
        assertEquals(SelfCareWire.Kind.DRINK, drinkStart.kind());
        assertEquals(42, drinkStart.itemId());

        ALifeSelfCare food = new ALifeSelfCare((short) 7);
        food.observe(VIEW, now);
        assertTrue(food.tick("food", true, now));
        SelfCareWire.Request foodStart = food.dispatch(now);
        assertEquals(SelfCareWire.Kind.EAT, foodStart.kind());
        assertEquals(41, foodStart.itemId());
    }

    @Test
    void testNoStartWithoutFreshNeedsViewOrMatchingItem() {
        ALifeSelfCare care = new ALifeSelfCare((short) 7);
        assertFalse(care.tick("drink", true, 100));
        care.observe(VIEW, 100);
        assertFalse(care.tick(null, true, 100));
        assertFalse(care.tick("rest", true, 100));
        assertFalse(care.tick("drink", false, 100));
        assertFalse(care.tick("drink", true, 100 + FRESHNESS_NANOS));

        ALifeSelfCare omitted = new ALifeSelfCare((short) 7);
        omitted.observe(VIEW, 100);
        omitted.observe(null, 100 + TimeUnit.SECONDS.toNanos(2));
        assertFalse(omitted.tick("drink", true, 100 + FRESHNESS_NANOS));

        ALifeSelfCare noDrink = new ALifeSelfCare((short) 7);
        noDrink.observe(new SelfCareWire.View(
                List.of(new SelfCareWire.Item(41, SelfCareWire.Kind.EAT)), 0, false, false), 100);
        assertFalse(noDrink.tick("drink", true, 100));
        assertFalse(noDrink.hasQueued());
    }

    @Test
    void testBandageHasPriorityAndKeepsBodyPartThroughPollAndCancel() throws IOException {
        long now = 1_500_000;
        SelfCareWire.View bleedingView = new SelfCareWire.View(List.of(
                new SelfCareWire.Item(41, SelfCareWire.Kind.EAT),
                new SelfCareWire.Item(42, SelfCareWire.Kind.DRINK),
                new SelfCareWire.Item(44, SelfCareWire.Kind.BANDAGE)), (1 << 4) | (1 << 8), false, false);
        ALifeSelfCare care = new ALifeSelfCare((short) 7);
        care.observe(bleedingView, now);
        assertTrue(care.tick(null, true, now));
        SelfCareWire.Request start = care.dispatch(now);
        assertEquals(SelfCareWire.Kind.BANDAGE, start.kind());
        assertEquals(44, start.itemId());
        assertEquals(4, start.bodyPart());
        care.confirm(start, result(start, SelfCareWire.Status.RUNNING));

        assertTrue(care.tick("drink", true, now + POLL_NANOS));
        SelfCareWire.Request poll = care.dispatch(now + POLL_NANOS);
        assertEquals(SelfCareWire.Phase.POLL, poll.phase());
        assertEquals(4, poll.bodyPart());
        assertTrue(care.tick("drink", false, now + POLL_NANOS + 1));
        care.confirm(poll, result(poll, SelfCareWire.Status.RUNNING));
        SelfCareWire.Request cancel = care.dispatch(now + POLL_NANOS + 1);
        assertEquals(SelfCareWire.Phase.CANCEL, cancel.phase());
        assertEquals(start.operation(), cancel.operation());
        assertEquals(4, cancel.bodyPart());
    }

    @Test
    void testMissingDressingFallsBackToWishAndRestRequiresCanRest() {
        long now = 1_700_000;
        ALifeSelfCare fallback = new ALifeSelfCare((short) 7);
        fallback.observe(new SelfCareWire.View(
                List.of(new SelfCareWire.Item(42, SelfCareWire.Kind.DRINK)), 1 << 6, false, false), now);
        assertTrue(fallback.tick("drink", true, now));
        SelfCareWire.Request drink = fallback.dispatch(now);
        assertEquals(SelfCareWire.Kind.DRINK, drink.kind());
        assertEquals(42, drink.itemId());

        ALifeSelfCare rest = new ALifeSelfCare((short) 7);
        rest.observe(new SelfCareWire.View(List.of(), 0, false, false), now);
        assertFalse(rest.tick("rest", true, now));
        assertFalse(rest.tick("sleep", true, now));
        rest.observe(new SelfCareWire.View(List.of(), 0, true, false), now + 1);
        assertFalse(rest.tick("sleep", true, now + 1));
        assertTrue(rest.tick("rest", true, now + 1));
        SelfCareWire.Request restStart = rest.dispatch(now + 1);
        assertEquals(SelfCareWire.Kind.REST, restStart.kind());
        assertEquals(0, restStart.itemId());
        assertEquals(-1, restStart.bodyPart());
    }

    @Test
    void testUnsafeTickDiscardsUnsentStartLocally() {
        ALifeSelfCare care = new ALifeSelfCare((short) 7);
        care.observe(VIEW, 100);
        assertTrue(care.tick("drink", true, 100));
        assertTrue(care.hasQueued());
        assertFalse(care.tick("drink", false, 101));
        assertFalse(care.hasQueued());
        assertNull(care.dispatch(102));
    }

    @Test
    void testStartPollThrottleCompletionRequiresNewView() throws IOException {
        long startAt = 1_000_000;
        ALifeSelfCare care = new ALifeSelfCare((short) 7);
        care.observe(VIEW, startAt);
        assertTrue(care.tick("drink", true, startAt));
        SelfCareWire.Request start = care.dispatch(startAt + 1);
        assertEquals(SelfCareWire.Phase.START, start.phase());
        care.confirm(start, result(start, SelfCareWire.Status.RUNNING));

        assertTrue(care.tick("drink", true, startAt + 1 + POLL_NANOS - 1));
        assertFalse(care.hasQueued());
        assertTrue(care.tick("drink", true, startAt + 1 + POLL_NANOS));
        SelfCareWire.Request firstPoll = care.dispatch(startAt + 1 + POLL_NANOS);
        assertEquals(SelfCareWire.Phase.POLL, firstPoll.phase());
        assertTrue(care.tick("drink", true, startAt + 1 + POLL_NANOS + 50));
        assertFalse(care.hasQueued());
        care.confirm(firstPoll, result(firstPoll, SelfCareWire.Status.RUNNING));

        assertTrue(care.tick("drink", true, startAt + 1 + 2 * POLL_NANOS - 1));
        assertFalse(care.hasQueued());
        assertTrue(care.tick("drink", true, startAt + 1 + 2 * POLL_NANOS));
        SelfCareWire.Request finalPoll = care.dispatch(startAt + 1 + 2 * POLL_NANOS);
        care.confirm(finalPoll, result(finalPoll, SelfCareWire.Status.COMPLETED));

        assertFalse(care.tick("drink", true, startAt + 1 + 2 * POLL_NANOS + 1));
        care.observe(VIEW, startAt + 1 + 2 * POLL_NANOS + 2);
        assertTrue(care.tick("drink", true, startAt + 1 + 2 * POLL_NANOS + 2));
        SelfCareWire.Request nextStart = care.dispatch(startAt + 1 + 2 * POLL_NANOS + 2);
        assertEquals(SelfCareWire.Phase.START, nextStart.phase());
        assertTrue(nextStart.operation() > start.operation());
    }

    @Test
    void testUnsafeTickReplacesQueuedPollWithCancel() throws IOException {
        long now = 2_000_000;
        ALifeSelfCare care = new ALifeSelfCare((short) 7);
        care.observe(VIEW, now);
        assertTrue(care.tick("drink", true, now));
        SelfCareWire.Request start = care.dispatch(now);
        care.confirm(start, result(start, SelfCareWire.Status.RUNNING));
        assertTrue(care.tick("drink", true, now + POLL_NANOS));
        assertTrue(care.tick("drink", false, now + POLL_NANOS + 1));

        SelfCareWire.Request cancel = care.dispatch(now + POLL_NANOS + 1);
        assertEquals(SelfCareWire.Phase.CANCEL, cancel.phase());
        assertEquals(start.operation(), cancel.operation());
        care.confirm(cancel, result(cancel, SelfCareWire.Status.CANCELLED));
    }

    @Test
    void testCancelPreservesInFlightPollResultAndOperation() throws IOException {
        long now = 3_000_000;
        ALifeSelfCare care = new ALifeSelfCare((short) 7);
        care.observe(VIEW, now);
        assertTrue(care.tick("drink", true, now));
        SelfCareWire.Request start = care.dispatch(now);
        care.confirm(start, result(start, SelfCareWire.Status.RUNNING));
        assertTrue(care.tick("drink", true, now + POLL_NANOS));
        SelfCareWire.Request poll = care.dispatch(now + POLL_NANOS);
        assertTrue(care.tick("drink", false, now + POLL_NANOS + 1));
        care.confirm(poll, result(poll, SelfCareWire.Status.RUNNING));

        SelfCareWire.Request cancel = care.dispatch(now + POLL_NANOS + 2);
        assertEquals(SelfCareWire.Phase.CANCEL, cancel.phase());
        assertEquals(poll.operation(), cancel.operation());
        care.confirm(cancel, result(cancel, SelfCareWire.Status.CANCELLED));
    }

    @Test
    void testDeadObservationInvalidatesViewAndCancelsAction() throws IOException {
        long now = 4_000_000;
        ALifeSelfCare care = new ALifeSelfCare((short) 7);
        care.observe(VIEW, now);
        assertTrue(care.tick("drink", true, now));
        SelfCareWire.Request start = care.dispatch(now);
        care.confirm(start, result(start, SelfCareWire.Status.RUNNING));
        care.invalidate(now + 1);
        SelfCareWire.Request cancel = care.dispatch(now + 2);
        assertEquals(SelfCareWire.Phase.CANCEL, cancel.phase());
        care.confirm(cancel, result(cancel, SelfCareWire.Status.CANCELLED));
        assertFalse(care.tick("drink", true, now + 3));
    }

    private static SelfCareWire.Result result(SelfCareWire.Request request, SelfCareWire.Status status) {
        return new SelfCareWire.Result(request.operation(), status);
    }
}

package cloud.apocalipse.pz.npc.session;

import cloud.apocalipse.pz.companion.SelfCareWire;
import java.io.IOException;
import java.util.concurrent.TimeUnit;

final class ALifeSelfCare {
    private static final long FRESHNESS_NANOS = TimeUnit.SECONDS.toNanos(3);
    private static final long POLL_INTERVAL_NANOS = TimeUnit.MILLISECONDS.toNanos(200);
    private static final int BLEEDING_MASK = (1 << 17) - 1;

    private final short actorId;
    private long nextOperation;
    private SelfCareWire.View view;
    private long viewSentAt;
    private boolean hasView;
    private long latestObservationSentAt;
    private boolean hasObservationTimestamp;
    private long viewBarrierSentAt;
    private boolean requiresNewView;
    private SelfCareWire.Request activeStart;
    private volatile SelfCareWire.Request queued;
    private SelfCareWire.Request inFlight;
    private boolean cancelRequested;
    private long lastRequestSentAt;
    private boolean hasRequestSentAt;

    ALifeSelfCare(short actorId) {
        if (actorId < 0) throw new IllegalArgumentException("Actor ID must be nonnegative");
        this.actorId = actorId;
    }

    void observe(SelfCareWire.View view, long sentAt) {
        if (view == null || hasObservationTimestamp && sentAt <= latestObservationSentAt) return;
        this.view = view;
        viewSentAt = sentAt;
        hasView = true;
        latestObservationSentAt = sentAt;
        hasObservationTimestamp = true;
    }

    void invalidate(long sentAt) {
        if (hasObservationTimestamp && sentAt <= latestObservationSentAt) return;
        latestObservationSentAt = sentAt;
        hasObservationTimestamp = true;
        view = null;
        hasView = false;
        cancelActive();
    }

    boolean tick(String wish, boolean safe, long now) {
        boolean freshView = hasFreshView(now);
        if (activeStart != null) {
            if (!safe || !freshView) {
                cancelActive();
            } else if (!cancelRequested && queued == null && pollDue(now)) {
                queue(SelfCareWire.Phase.POLL);
            }
            return activeStart != null;
        }
        if (!safe || !freshView || requiresNewView && viewSentAt <= viewBarrierSentAt) return false;
        SelfCareWire.Kind kind = null;
        int itemId = 0;
        int bodyPart = -1;
        int bleedingParts = view.bleedingParts() & BLEEDING_MASK;
        if (bleedingParts != 0) {
            SelfCareWire.Item bandage = firstItem(SelfCareWire.Kind.BANDAGE);
            if (bandage != null) {
                kind = SelfCareWire.Kind.BANDAGE;
                itemId = bandage.id();
                bodyPart = Integer.numberOfTrailingZeros(bleedingParts);
            }
        }
        if (kind == null) {
            if (wish == null) return false;
            kind = kindFor(wish);
            if (kind == SelfCareWire.Kind.REST) {
                if (!view.canRest()) return false;
            } else if (kind == SelfCareWire.Kind.DRINK || kind == SelfCareWire.Kind.EAT) {
                SelfCareWire.Item item = firstItem(kind);
                if (item == null) return false;
                itemId = item.id();
            } else {
                return false;
            }
        }
        if (nextOperation == Long.MAX_VALUE) return false;
        activeStart = new SelfCareWire.Request(++nextOperation, actorId, kind, SelfCareWire.Phase.START,
                itemId, bodyPart);
        queued = activeStart;
        cancelRequested = false;
        requiresNewView = false;
        return true;
    }

    boolean hasQueued() {
        return queued != null;
    }

    boolean observedAfter(long timestamp) {
        return hasView && viewSentAt - timestamp > 0;
    }

    SelfCareWire.Kind scavengeNeed(String wish, long now) {
        if (!hasFreshView(now)) return null;
        if ((view.bleedingParts() & BLEEDING_MASK) != 0
                && firstItem(SelfCareWire.Kind.BANDAGE) == null) return SelfCareWire.Kind.BANDAGE;
        var kind = kindFor(wish);
        return (kind == SelfCareWire.Kind.DRINK || kind == SelfCareWire.Kind.EAT) && firstItem(kind) == null
                ? kind : null;
    }

    SelfCareWire.Request dispatch(long now) {
        if (inFlight != null) return null;
        SelfCareWire.Request request = queued;
        if (request == null) return null;
        if (activeStart == null || request.operation() != activeStart.operation()) {
            queued = null;
            return null;
        }
        queued = null;
        inFlight = request;
        lastRequestSentAt = now;
        hasRequestSentAt = true;
        return request;
    }

    void confirm(SelfCareWire.Request request, SelfCareWire.Result result) throws IOException {
        if (request == null || result == null || inFlight != request || activeStart == null
                || request.operation() != activeStart.operation() || result.operation() != request.operation()) {
            throw new IOException("Unexpected companion self-care result");
        }
        inFlight = null;
        if (result.status() == SelfCareWire.Status.RUNNING) {
            if (request.phase() == SelfCareWire.Phase.CANCEL) {
                cancelRequested = true;
                if (queued == null) queue(SelfCareWire.Phase.CANCEL);
            }
            return;
        }
        SelfCareWire.Request pending = queued;
        if (pending != null && pending.operation() == request.operation()) queued = null;
        activeStart = null;
        cancelRequested = false;
        requiresNewView = true;
        viewBarrierSentAt = hasObservationTimestamp ? latestObservationSentAt : viewSentAt;
    }

    private boolean hasFreshView(long now) {
        if (!hasView) return false;
        long age = now - viewSentAt;
        return age >= 0 && age < FRESHNESS_NANOS;
    }

    private boolean pollDue(long now) {
        return !hasRequestSentAt || now - lastRequestSentAt >= POLL_INTERVAL_NANOS;
    }

    private SelfCareWire.Item firstItem(SelfCareWire.Kind kind) {
        if (view == null || view.items() == null) return null;
        for (SelfCareWire.Item item : view.items()) {
            if (item != null && item.kind() == kind) return item;
        }
        return null;
    }

    private void cancelActive() {
        if (activeStart == null) return;
        if (inFlight == null && queued != null && queued.operation() == activeStart.operation()
                && queued.phase() == SelfCareWire.Phase.START) {
            queued = null;
            activeStart = null;
            cancelRequested = false;
            return;
        }
        if (cancelRequested) return;
        queue(SelfCareWire.Phase.CANCEL);
        cancelRequested = true;
    }

    private void queue(SelfCareWire.Phase phase) {
        queued = new SelfCareWire.Request(activeStart.operation(), actorId, activeStart.kind(), phase,
                activeStart.itemId(), activeStart.bodyPart());
    }

    private static SelfCareWire.Kind kindFor(String wish) {
        return switch (wish) {
            case "drink" -> SelfCareWire.Kind.DRINK;
            case "food" -> SelfCareWire.Kind.EAT;
            case "rest" -> SelfCareWire.Kind.REST;
            default -> null;
        };
    }
}

package cloud.apocalipse.pz.npc.transport;

import cloud.apocalipse.pz.companion.Wire;
import cloud.apocalipse.pz.companion.ActionWire;
import cloud.apocalipse.pz.companion.ModWire;
import cloud.apocalipse.pz.companion.ObservationWire;
import cloud.apocalipse.pz.companion.SelfCareWire;
import cloud.apocalipse.pz.companion.FirearmWire;
import cloud.apocalipse.pz.companion.ContainerActionWire;
import cloud.apocalipse.pz.companion.ZombieWire;
import cloud.apocalipse.pz.npc.bootstrap.ConnectionConfig.Companion;
import cloud.apocalipse.pz.npc.bootstrap.ConnectionConfig.CompanionBehavior;
import cloud.apocalipse.pz.npc.compatibility.GameBuild;
import cloud.apocalipse.pz.npc.content.CompanionContent;
import cloud.apocalipse.pz.npc.session.LoginSession;
import cloud.apocalipse.pz.npc.session.CompanionWorldSession;
import java.io.BufferedOutputStream;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.io.UncheckedIOException;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.util.concurrent.Callable;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.Future;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.TimeoutException;
import java.security.cert.CertificateException;
import java.security.cert.X509Certificate;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import javax.net.ssl.SSLSocket;
import javax.net.ssl.SSLSocketFactory;

import static cloud.apocalipse.pz.companion.Wire.Kind.*;

/** Secure companion host and actor lease session. The dedicated server owns the native body. */
public final class CompanionConnection {
    private final Companion config;
    private final Wire.Build build;
    private final AtomicBoolean stopping;
    private volatile long deadline;
    private volatile boolean authorized;
    private long nextRequest = 2;
    private CompanionContent sessionContent;
    private CompanionReplies replies;
    private ChunkExchange chunkExchange;
    private int nextChunkSlot;
    private int nextBackgroundSlot;

    private record ChunkExchange(ActorSlot slot, Wire.ChunkQuery query, long deadline,
                                 CompletableFuture<CompanionReplies.Reply> reply) {}
    private final java.util.List<ActorSlot> slots = new java.util.ArrayList<>();
    private final ScheduledExecutorService nativeOwner = Executors.newSingleThreadScheduledExecutor(
            Thread.ofPlatform().daemon().name("npc-native-owner").factory());

    public CompanionConnection(Companion config, GameBuild build, AtomicBoolean stopping) {
        this.config = config;
        this.build = new Wire.Build(build.gameVersion(), build.sha256());
        this.stopping = stopping;
    }

    public void run(boolean persistent, boolean synchronize, boolean gameplay, boolean indefinite) throws IOException, InterruptedException {
        var tls = (SSLSocketFactory) SSLSocketFactory.getDefault();
        try (var raw = new Socket();
             var timer = Executors.newSingleThreadScheduledExecutor(
                     Thread.ofPlatform().daemon().name("npc-companion-deadlines").factory())) {
            arm(config.timeout().toMillis());
            timer.scheduleAtFixedRate(() -> {
                if ((stopping.get() && !authorized) || System.nanoTime() - deadline >= 0) {
                    try {
                        raw.close();
                    } catch (IOException ignored) {
                        // The session is already being discarded.
                    }
                }
            }, 0, 100, TimeUnit.MILLISECONDS);
            raw.connect(new InetSocketAddress(config.host(), config.port()), (int) config.timeout().toMillis());
            try (var socket = (SSLSocket) tls.createSocket(raw, config.host(), config.port(), true)) {
                socket.setEnabledProtocols(new String[]{"TLSv1.3"});
                var parameters = socket.getSSLParameters();
                parameters.setEndpointIdentificationAlgorithm("HTTPS");
                socket.setSSLParameters(parameters);
                socket.startHandshake();
                try {
                    ((X509Certificate) socket.getSession().getPeerCertificates()[0]).checkValidity();
                } catch (CertificateException invalid) {
                    throw new IOException("Companion server certificate is outside its validity period", invalid);
                }
                negotiate(socket, persistent, synchronize, gameplay, indefinite);
            } finally {
                timer.shutdownNow();
            }
        } finally {
            try {
                for (var slot : slots.reversed()) {
                    if (slot.cycle != null) slot.cycle.cancel(false);
                    if (slot.world == null) continue;
                    try {
                        nativeOwner.submit(slot.world::close).get(10, TimeUnit.SECONDS);
                    } catch (ExecutionException | TimeoutException failure) {
                        System.err.println("Companion native world cleanup failed: " + failure.getMessage());
                    }
                }
            } finally {
                nativeOwner.shutdownNow();
                if (sessionContent != null) sessionContent.close();
            }
        }
    }

    private void negotiate(SSLSocket socket, boolean persistent, boolean synchronize, boolean gameplay, boolean indefinite) throws IOException, InterruptedException {
        var input = new DataInputStream(socket.getInputStream());
        var output = new DataOutputStream(new BufferedOutputStream(socket.getOutputStream(), 512));
        var hello = new ByteArrayOutputStream();
        new Wire.Hello(Wire.VERSION, Wire.VERSION, build, config.apiKey()).write(new DataOutputStream(hello));
        Wire.send(output, HELLO, 0, 1, hello.toByteArray());
        Wire.Frame frame = Wire.readHeader(input);
        if (frame.matches(REJECT, 0, 1)) {
            var payload = Wire.payload(input, frame);
            var reason = Wire.Rejection.read(payload);
            Wire.requireEnd(payload);
            LoginSession.event("COMPANION_REJECTED", reason.name());
            throw new IOException("Companion server rejected the session (" + reason + ")");
        }
        long generation = frame.generation();
        if (generation == 0 || !frame.matches(WELCOME, generation, 1)) {
            throw new IOException("Expected a companion welcome");
        }
        var welcome = Wire.Welcome.read(Wire.payload(input, frame));
        if (!build.equals(welcome.build())) throw new IOException("Companion welcome runtime does not match");
        if (!config.apiKey().id().equals(welcome.botKey())) {
            throw new IOException("Companion welcome does not match the configured API key ID");
        }
        arm(Wire.IDLE_MS);
        authorized = true;
        LoginSession.event("COMPANION_AUTHORIZED", welcome.session().toString(), Long.toString(generation), "content=REQUIRED",
                "actorAllowance=" + (welcome.actorAdmission() ? 1 : 0), "botKey=" + welcome.botKey(), "steam=" + welcome.steam());
        if (persistent && !welcome.actorAdmission()) {
            throw new IOException("The dedicated server has disabled companion actor admission");
        }
        if (synchronize) synchronizeContent(input, output, generation);
        maintain(input, output, generation, persistent, gameplay, indefinite);
    }

    private void synchronizeContent(DataInputStream input, DataOutputStream output, long generation)
            throws IOException, InterruptedException {
        long contentDeadline = System.nanoTime() + config.contentTimeout().toNanos();
        Wire.ContentOffer offer;
        while (true) {
            checkContentDeadline(contentDeadline);
            var response = contentExchange(input, output, generation, CONTENT_MANIFEST, CONTENT_OFFER, new byte[0]);
            int status = response.readUnsignedByte();
            if (status == 1) {
                offer = Wire.ContentOffer.read(response);
                break;
            }
            Wire.requireEnd(response);
            if (status != 0) throw new IOException("Server content snapshot is unavailable");
            Thread.sleep(1_000);
        }
        LoginSession.event("CONTENT_OFFERED", offer.digest(), Long.toString(offer.size()));
        var content = awaitContent(() -> new CompanionContent(config.cache(), offer), input, output, generation, contentDeadline);
        sessionContent = content;
        if (awaitContent(content::cached, input, output, generation, contentDeadline)) {
            LoginSession.event("CONTENT_CACHE_HIT", offer.digest());
        } else {
            download(content, offer, input, output, generation, contentDeadline);
            LoginSession.event("CONTENT_DOWNLOADED", offer.digest());
        }
        var proof = awaitContent(content::load, input, output, generation, contentDeadline);
        var payload = new ByteArrayOutputStream();
        var ready = new DataOutputStream(payload);
        ready.writeUTF(offer.digest());
        proof.write(ready);
        var result = contentExchange(input, output, generation, CONTENT_READY, CONTENT_RESULT, payload.toByteArray());
        int status = result.readUnsignedByte();
        Wire.requireEnd(result);
        if (status != 1) {
            LoginSession.event("CONTENT_REJECTED");
            throw new IOException("Server rejected native Lua, script or animation checksums");
        }
        LoginSession.event("CONTENT_VALIDATED", offer.digest());
    }

    private void download(CompanionContent content, Wire.ContentOffer offer, DataInputStream input,
            DataOutputStream output, long generation, long contentDeadline) throws IOException, InterruptedException {
        // The final digest detects a corrupted resumed prefix. Retry once with a fresh prefix.
        for (int attempt = 0; attempt < 2; attempt++) {
            long offset = awaitContent(content::resumeOffset, input, output, generation, contentDeadline);
            if (offset != 0) LoginSession.event("CONTENT_RESUMED", Long.toString(offset), Long.toString(offer.size()));
            while (offset < offer.size()) {
                checkContentDeadline(contentDeadline);
                var payload = new ByteArrayOutputStream();
                var request = new DataOutputStream(payload);
                request.writeUTF(offer.digest());
                request.writeLong(offset);
                var block = contentExchange(input, output, generation, CONTENT_FETCH, CONTENT_BYTES, payload.toByteArray());
                byte[] bytes = block.readAllBytes();
                if (bytes.length != Math.min(Wire.CONTENT_BLOCK_SIZE, offer.size() - offset)) {
                    throw new IOException("Invalid companion content block length");
                }
                long blockOffset = offset;
                offset = awaitContent(() -> content.append(blockOffset, bytes), input, output, generation, contentDeadline);
                if (offset == bytes.length || offset == offer.size() || offset % (64L * 1024 * 1024) == 0) {
                    LoginSession.event("CONTENT_PROGRESS", Long.toString(offset), Long.toString(offer.size()));
                }
            }
            if (awaitContent(content::finishDownload, input, output, generation, contentDeadline)) return;
            LoginSession.event("CONTENT_DOWNLOAD_RETRY", offer.digest());
        }
        throw new IOException("Downloaded companion content does not match its SHA-256 offer");
    }

    private <T> T awaitContent(Callable<T> work, DataInputStream input, DataOutputStream output, long generation,
            long contentDeadline) throws IOException, InterruptedException {
        // Keep the TLS session alive while hashing archives or initializing the native runtime.
        var future = nativeOwner.submit(work);
        try {
            while (true) {
                checkContentDeadline(contentDeadline);
                try {
                    return future.get(2, TimeUnit.SECONDS);
                } catch (TimeoutException pending) {
                    arm(Wire.HEARTBEAT_MS);
                    exchange(input, output, generation, nextRequest++, PING, PONG);
                    arm(Wire.IDLE_MS);
                    LoginSession.event("COMPANION_WORK_HEARTBEAT");
                } catch (ExecutionException failure) {
                    if (failure.getCause() instanceof IOException io) throw io;
                    if (failure.getCause() instanceof LinkageError linkage) throw linkage;
                    throw new IOException("Native companion content initialization failed: " + failure.getCause(), failure.getCause());
                }
            }
        } finally {
            future.cancel(true);
        }
    }

    private void checkContentDeadline(long contentDeadline) throws IOException, InterruptedException {
        if (stopping.get()) throw new InterruptedException("Content synchronization stopped");
        if (System.nanoTime() - contentDeadline >= 0) throw new IOException("Content synchronization deadline exceeded");
    }

    private DataInputStream contentExchange(DataInputStream input, DataOutputStream output, long generation,
            Wire.Kind command, Wire.Kind response, byte[] payload) throws IOException {
        arm(Wire.IDLE_MS);
        long request = nextRequest++;
        long started = System.nanoTime();
        try {
            var reply = request(input, output, command, response, generation, request, payload);
            var result = reply.payload();
            arm(Wire.IDLE_MS);
            long elapsed = TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - started);
            if (elapsed >= 1000) LoginSession.event("COMPANION_SLOW_REQUEST", command.name(), "sequence=" + request, "elapsedMs=" + elapsed);
            return result;
        } catch (IOException failure) {
            long elapsed = TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - started);
            LoginSession.event("COMPANION_REQUEST_FAILED", command.name(), "sequence=" + request,
                    "elapsedMs=" + elapsed, failure.getClass().getSimpleName());
            throw new IOException("Companion " + command + " sequence=" + request + " failed after " + elapsed + "ms", failure);
        }
    }

    SelfCareWire.Result exchangeSelfCare(DataInputStream input, DataOutputStream output, long generation,
            SelfCareWire.Request request) throws IOException {
        var bytes = new ByteArrayOutputStream();
        request.write(new DataOutputStream(bytes));
        SelfCareWire.Result result = SelfCareWire.Result.read(contentExchange(input, output, generation,
                ACTOR_SELF_CARE, ACTOR_SELF_CARE_RESULT, bytes.toByteArray()));
        if (result.operation() != request.operation()) {
            throw new IOException("Companion self-care operation mismatch");
        }
        return result;
    }

    private static final class ActorSlot {
        final int index;
        final long generation;
        long nextPoll;
        long nextZombieExchange;
        Future<Boolean> chunkApply;
        CompletableFuture<CompanionReplies.Reply> movementReply;
        long movementDeadline;
        boolean clockDue;
        Wire.ActorState actor;
        CompanionWorldSession world;
        ScheduledFuture<?> cycle;

        ActorSlot(int index, long hostGeneration) {
            this.index = index;
            generation = hostGeneration + index;
        }
    }

    private void maintain(DataInputStream input, DataOutputStream output, long generation, boolean persistent, boolean gameplay, boolean indefinite)
            throws IOException, InterruptedException {
        boolean alife = gameplay && config.behavior() == CompanionBehavior.ALIFE;
        int count = alife ? config.actorSlots() : 1;
        var actorControl = !alife ? Wire.ActorControl.DEFAULT
                : count == 1 ? Wire.ActorControl.ALIFE : Wire.ActorControl.ALIFE_ROSTER;
        for (int index = 0; index < count; index++) slots.add(new ActorSlot(index, generation));
        long finish = persistent ? Long.MAX_VALUE : System.nanoTime() + config.hold().toNanos();
        long worldDeadline = System.nanoTime() + config.worldTimeout().toNanos();
        long heartbeat = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(Wire.HEARTBEAT_MS);
        boolean allReady = false;
        replies = new CompanionReplies(input);
        while (!stopping.get() && (indefinite || System.nanoTime() - finish < 0)) {
            if (System.nanoTime() - heartbeat >= 0) {
                arm(Wire.HEARTBEAT_MS);
                exchange(input, output, generation, nextRequest++, PING, PONG);
                arm(Wire.IDLE_MS);
                heartbeat = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(Wire.HEARTBEAT_MS);
                LoginSession.event("COMPANION_HEARTBEAT");
            }
            boolean working = false;
            for (var slot : slots) {
                checkCycleTick(slot);
                var primary = slots.getFirst();
                if (persistent && System.nanoTime() - slot.nextPoll >= 0
                        && (slot.index == 0 || primary.world != null)) {
                    pollActor(slot, input, output, actorControl, worldDeadline);
                }
                if (slot.world == null) continue;
                working = true;
                pumpActor(slot, input, output);
                if (slot.world.ready() && slot.cycle == null && (slot.index == 0 || primary.cycle != null)) {
                    startCycles(slot, input, output, gameplay, count > 1);
                }
                if (slot.cycle == null && System.nanoTime() - worldDeadline >= 0) {
                    throw new IOException("Companion world synchronization deadline exceeded for slot " + slot.index);
                }
            }
            pollChunkReply();
            for (int offset = 0; offset < slots.size(); offset++) {
                int index = (nextBackgroundSlot + offset) % slots.size();
                var slot = slots.get(index);
                if (slot.world != null && pumpBackground(slot, input, output, gameplay)) {
                    nextBackgroundSlot = (index + 1) % slots.size();
                    break;
                }
            }
            dispatchChunk(input, output);
            if (!allReady && slots.stream().allMatch(slot -> slot.cycle != null)) {
                allReady = true;
                finish = System.nanoTime() + config.hold().toNanos();
                if (count > 1) LoginSession.event("COMPANION_ROSTER_READY", Integer.toString(count));
            }
            if (persistent && slots.stream().anyMatch(slot -> slot.world == null) && System.nanoTime() - worldDeadline >= 0) {
                throw new IOException("Companion actor admission deadline exceeded");
            }
            Thread.sleep(working ? 2 : 100);
        }
        for (var slot : slots) {
            checkCycleTick(slot);
            if (slot.cycle != null) slot.cycle.cancel(false);
        }
        arm(2_000);
        exchange(input, output, generation, nextRequest++, CLOSE, CLOSED);
        LoginSession.event("COMPANION_CLOSED");
    }

    private void pollActor(ActorSlot slot, DataInputStream input, DataOutputStream output, Wire.ActorControl control,
                           long worldDeadline) throws IOException, InterruptedException {
        arm(Wire.HEARTBEAT_MS);
        var state = acquire(input, output, slot.generation, nextRequest++, control);
        arm(Wire.IDLE_MS);
        if (state.status() == Wire.ActorStatus.UNAVAILABLE) {
            throw new IOException("The dedicated server could not admit companion slot " + slot.index);
        }
        var body = state.baseline();
        if (body != null && !config.apiKey().id().equals(body.keyId())) {
            throw new IOException("The companion actor does not belong to the configured API key");
        }
        if (!state.equals(slot.actor)) {
            if (slot.world != null) throw new IOException("Companion actor lease changed for slot " + slot.index);
            if (body == null) {
                LoginSession.event("COMPANION_ACTOR_WAITING", "slot=" + slot.index);
            } else {
                LoginSession.event("COMPANION_ACTOR_ADMITTED", Short.toString(body.onlineId()), body.name(),
                        Float.toString(body.x()), Float.toString(body.y()), Float.toString(body.z()), "slot=" + slot.index);
                var bytes = new ByteArrayOutputStream();
                new DataOutputStream(bytes).writeShort(body.onlineId());
                var baseline = contentExchange(input, output, slot.generation, WORLD_BOOTSTRAP, WORLD_BASELINE, bytes.toByteArray());
                var primary = slot.index == 0 ? null : slots.getFirst().world;
                slot.world = awaitContent(() -> new CompanionWorldSession(body, slot.generation, baseline, slot.index, primary),
                        input, output, slot.generation, worldDeadline);
            }
            slot.actor = state;
        }
        long delay = body == null ? 1_000 : Wire.HEARTBEAT_MS;
        slot.nextPoll = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(delay);
    }

    private void pumpActor(ActorSlot slot, DataInputStream input, DataOutputStream output)
            throws IOException, InterruptedException {
        var world = slot.world;
        long generation = slot.generation;
        var bytes = new ByteArrayOutputStream();
        if (slot.movementReply != null) {
            if (slot.movementReply.isDone()) {
                var result = Wire.MovementResult.read(completed(slot.movementReply).payload());
                awaitContent(() -> { world.confirmMovement(result); return null; }, input, output, generation,
                        System.nanoTime() + config.worldTimeout().toNanos());
                slot.movementReply = null;
            } else if (System.nanoTime() - slot.movementDeadline >= 0) {
                throw new IOException("Companion movement reply timed out for slot " + slot.index);
            }
        }
        var movement = world.pendingMovement();
        if (movement != null && slot.movementReply == null) {
            movement.write(new DataOutputStream(bytes));
            long request = nextRequest++;
            slot.movementReply = replies.expect(ACTOR_MOVEMENT_RESULT, generation, request);
            slot.movementDeadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(Wire.IDLE_MS);
            Wire.send(output, ACTOR_MOVEMENT, generation, request, bytes.toByteArray());
            bytes.reset();
        }
        var door = world.pendingDoor();
        if (door != null) {
            door.write(new DataOutputStream(bytes));
            var result = contentExchange(input, output, generation, ACTOR_DOOR, ACTOR_DOOR_RESULT, bytes.toByteArray());
            byte[] state = result.readNBytes(Wire.DOOR_STATE_BYTES + 1);
            awaitContent(() -> { world.confirmDoor(state); return null; }, input, output, generation,
                    System.nanoTime() + config.worldTimeout().toNanos());
            bytes.reset();
        }
        if (world.hasQueuedAction()) {
            long ownerDeadline = System.nanoTime() + config.worldTimeout().toNanos();
            var action = awaitContent(world::dispatchAction, input, output, generation, ownerDeadline);
            if (action != null) {
                action.write(new DataOutputStream(bytes));
                var result = ActionWire.Result.read(contentExchange(input, output, generation,
                        ACTOR_ACTION, ACTOR_ACTION_RESULT, bytes.toByteArray()));
                awaitContent(() -> { world.confirmAction(action, result); return null; }, input, output, generation, ownerDeadline);
                bytes.reset();
            }
        }
        if (world.hasQueuedSelfCare()) {
            long ownerDeadline = System.nanoTime() + config.worldTimeout().toNanos();
            SelfCareWire.Request care = awaitContent(world::dispatchSelfCare, input, output, generation,
                    ownerDeadline);
            if (care != null) {
                SelfCareWire.Result result = exchangeSelfCare(input, output, generation, care);
                awaitContent(() -> { world.confirmSelfCare(care, result); return null; }, input, output,
                        generation, ownerDeadline);
                bytes.reset();
            }
        }
        if (world.hasQueuedContainer()) {
            long ownerDeadline = System.nanoTime() + config.worldTimeout().toNanos();
            var container = awaitContent(world::dispatchContainer, input, output, generation, ownerDeadline);
            if (container != null) {
                container.write(new DataOutputStream(bytes));
                var result = ContainerActionWire.Result.read(contentExchange(input, output, generation,
                        ACTOR_CONTAINER, ACTOR_CONTAINER_RESULT, bytes.toByteArray()));
                awaitContent(() -> { world.confirmContainer(container, result); return null; },
                        input, output, generation, ownerDeadline);
                bytes.reset();
            }
        }
        if (world.hasQueuedFirearm()) {
            long ownerDeadline = System.nanoTime() + config.worldTimeout().toNanos();
            FirearmWire.Request firearm = awaitContent(world::dispatchFirearm, input, output, generation,
                    ownerDeadline);
            if (firearm != null) {
                firearm.write(new DataOutputStream(bytes));
                var result = FirearmWire.Result.read(contentExchange(input, output, generation,
                        ACTOR_FIREARM, ACTOR_FIREARM_RESULT, bytes.toByteArray()));
                awaitContent(() -> { world.confirmFirearm(firearm, result); return null; },
                        input, output, generation, ownerDeadline);
                bytes.reset();
            }
        }
        if (world.hasQueuedMelee()) {
            long ownerDeadline = System.nanoTime() + config.worldTimeout().toNanos();
            var melee = awaitContent(world::dispatchMelee, input, output, generation, ownerDeadline);
            if (melee != null) {
                melee.write(new DataOutputStream(bytes));
                var reply = contentExchange(input, output, generation, ACTOR_MELEE,
                        ACTOR_MELEE_RESULT, bytes.toByteArray());
                int accepted = reply.readUnsignedByte();
                Wire.requireEnd(reply);
                if (accepted > 1) throw new IOException("Invalid companion melee result");
                awaitContent(() -> { world.confirmMelee(melee, accepted == 1); return null; },
                        input, output, generation, ownerDeadline);
                bytes.reset();
            }
        }
        var mod = world.pendingMod();
        if (mod != null) {
            mod.write(new DataOutputStream(bytes));
            var result = ModWire.Result.read(contentExchange(input, output, generation, MOD_COMMAND, MOD_RESULT, bytes.toByteArray()));
            awaitContent(() -> { world.confirmMod(mod, result); return null; }, input, output, generation,
                    System.nanoTime() + config.worldTimeout().toNanos());
            bytes.reset();
        }
    }

    private boolean pumpBackground(ActorSlot slot, DataInputStream input, DataOutputStream output, boolean gameplay)
            throws IOException, InterruptedException {
        var world = slot.world;
        long generation = slot.generation;
        var bytes = new ByteArrayOutputStream();
        if (slot.chunkApply != null && slot.chunkApply.isDone()) {
            slot.clockDue = completed(slot.chunkApply);
            slot.chunkApply = null;
        }
        if (slot.clockDue) {
            slot.clockDue = false;
            new DataOutputStream(bytes).writeShort(slot.actor.baseline().onlineId());
            var clock = contentExchange(input, output, generation, WORLD_TIME, WORLD_TIME_STATE, bytes.toByteArray());
            awaitContent(() -> { world.applyClock(clock); return null; }, input, output, generation,
                    System.nanoTime() + config.worldTimeout().toNanos());
            return true;
        }
        if (gameplay && slot.cycle != null && System.nanoTime() - slot.nextZombieExchange >= 0) {
            long ownerDeadline = System.nanoTime() + config.worldTimeout().toNanos();
            var report = awaitContent(world::zombieReport, input, output, generation, ownerDeadline);
            report.write(new DataOutputStream(bytes));
            long sentAt = System.nanoTime();
            if (config.behavior() == CompanionBehavior.ALIFE) {
                var result = ObservationWire.Exchange.read(contentExchange(input, output, generation,
                        OBSERVE_EXCHANGE, OBSERVE_RESULT, bytes.toByteArray()));
                awaitContent(() -> { world.applyObservation(result, generation, sentAt); return null; },
                        input, output, generation, ownerDeadline);
            } else {
                var result = ZombieWire.Result.read(contentExchange(input, output, generation,
                        ZOMBIE_EXCHANGE, ZOMBIE_RESULT, bytes.toByteArray()));
                awaitContent(() -> { world.applyZombies(result, sentAt); return null; },
                        input, output, generation, ownerDeadline);
            }
            slot.nextZombieExchange = sentAt + TimeUnit.MILLISECONDS.toNanos(200);
            return true;
        }
        return false;
    }

    private void pollChunkReply() throws IOException, InterruptedException {
        var chunk = chunkExchange;
        if (chunk == null) return;
        if (!chunk.reply().isDone()) {
            if (System.nanoTime() - chunk.deadline() >= 0) throw new IOException("Companion chunk reply timed out");
            return;
        }
        var response = completed(chunk.reply()).payload();
        var slot = chunk.slot();
        slot.chunkApply = nativeOwner.submit(() -> slot.world.apply(chunk.query(), response));
        chunkExchange = null;
    }

    private void dispatchChunk(DataInputStream input, DataOutputStream output) throws IOException, InterruptedException {
        if (chunkExchange != null) return;
        for (int offset = 0; offset < slots.size(); offset++) {
            int index = (nextChunkSlot + offset) % slots.size();
            var slot = slots.get(index);
            if (slot.world == null || slot.chunkApply != null || slot.clockDue) continue;
            long generation = slot.generation;
            var query = awaitContent(slot.world::query, input, output, generation,
                    System.nanoTime() + config.worldTimeout().toNanos());
            var bytes = new ByteArrayOutputStream();
            query.write(new DataOutputStream(bytes));
            long request = nextRequest++;
            var reply = replies.expect(WORLD_CHUNK_STATE, generation, request);
            Wire.send(output, WORLD_CHUNK, generation, request, bytes.toByteArray());
            chunkExchange = new ChunkExchange(slot, query, System.nanoTime() + TimeUnit.SECONDS.toNanos(15), reply);
            nextChunkSlot = (index + 1) % slots.size();
            return;
        }
    }

    private static <T> T completed(Future<T> future) throws IOException, InterruptedException {
        try {
            return future.get();
        } catch (ExecutionException failure) {
            throw new IOException("Companion asynchronous work failed", failure.getCause());
        }
    }

    private void startCycles(ActorSlot slot, DataInputStream input, DataOutputStream output, boolean gameplay,
                             boolean roster) throws IOException, InterruptedException {
        var world = slot.world;
        awaitContent(() -> { world.startCycles(gameplay, config, roster); return null; }, input, output, slot.generation,
                System.nanoTime() + config.worldTimeout().toNanos());
        slot.cycle = nativeOwner.scheduleWithFixedDelay(() -> {
            try {
                world.tickCycles();
            } catch (IOException error) {
                throw new UncheckedIOException(error);
            }
        }, 0, 50, TimeUnit.MILLISECONDS);
    }

    private void checkCycleTick(ActorSlot slot) throws IOException, InterruptedException {
        if (slot.cycle == null || !slot.cycle.isDone()) return;
        try {
            slot.cycle.get();
        } catch (ExecutionException failure) {
            throw new IOException("Native companion cycle failed for slot " + slot.index, failure.getCause());
        }
    }

    private Wire.ActorState acquire(DataInputStream input, DataOutputStream output, long generation,
            long request, Wire.ActorControl actorControl) throws IOException {
        byte[] payload = actorControl.isALife() ? new byte[]{(byte) actorControl.ordinal()} : new byte[0];
        return Wire.ActorState.read(request(input, output, ACTOR_ACQUIRE, ACTOR_STATE, generation, request, payload).payload());
    }

    private void exchange(DataInputStream input, DataOutputStream output, long generation, long request,
            Wire.Kind command, Wire.Kind response) throws IOException {
        if (request(input, output, command, response, generation, request, new byte[0]).frame().size() != 0) {
            throw new IOException("Invalid companion response to " + command);
        }
    }

    private CompanionReplies.Reply request(DataInputStream input, DataOutputStream output, Wire.Kind command,
            Wire.Kind response, long generation, long sequence, byte[] payload) throws IOException {
        var expected = replies == null ? null : replies.expect(response, generation, sequence);
        Wire.send(output, command, generation, sequence, payload);
        if (expected == null) {
            var frame = Wire.readHeader(input);
            if (!frame.matches(response, generation, sequence)) throw new IOException("Unexpected companion reply");
            return CompanionReplies.readPayload(input, frame);
        }
        try {
            // The socket deadline closes the connection if the foreground reply stalls.
            return completed(expected);
        } catch (InterruptedException interrupted) {
            Thread.currentThread().interrupt();
            throw new IOException("Companion reply interrupted", interrupted);
        }
    }

    private void arm(long milliseconds) {
        deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(milliseconds);
    }
}

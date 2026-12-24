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
    private CompanionWorldSession world;
    private ScheduledFuture<?> cycleTick;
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
                if (cycleTick != null) cycleTick.cancel(false);
                if (world != null) {
                    try {
                        nativeOwner.submit(world::close).get(10, TimeUnit.SECONDS);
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
            Wire.send(output, command, generation, request, payload);
            var frame = Wire.readHeader(input);
            if (!frame.matches(response, generation, request)
                    || response == ZOMBIE_RESULT && frame.size() > ZombieWire.RESULT_BYTES
                    || response == OBSERVE_RESULT && frame.size() > ObservationWire.RESULT_BYTES
                    || response == ACTOR_ACTION_RESULT && frame.size() > ActionWire.RESULT_BYTES
                    || response == ACTOR_SELF_CARE_RESULT && frame.size() > SelfCareWire.RESULT_BYTES
                    || response == ACTOR_MELEE_RESULT && frame.size() != 1
                    || response == ACTOR_FIREARM_RESULT && frame.size() != FirearmWire.RESULT_BYTES
                    || response == ACTOR_CONTAINER_RESULT && frame.size() != ContainerActionWire.RESULT_BYTES
                    || response == MOD_RESULT && frame.size() > ModWire.MAX_RESULT_BYTES) {
                throw new IOException("Invalid companion response to " + command);
            }
            var result = Wire.payload(input, frame);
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

    private void maintain(DataInputStream input, DataOutputStream output, long generation, boolean persistent, boolean gameplay, boolean indefinite)
            throws IOException, InterruptedException {
        var actorControl = gameplay && config.behavior() == CompanionBehavior.ALIFE
                ? Wire.ActorControl.ALIFE : Wire.ActorControl.DEFAULT;
        long nextZombieExchange = System.nanoTime();
        boolean chunkDue = false;
        long finish = persistent ? Long.MAX_VALUE : System.nanoTime() + config.hold().toNanos();
        long worldDeadline = System.nanoTime() + config.worldTimeout().toNanos();
        boolean worldReady = false;
        long heartbeat = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(Wire.HEARTBEAT_MS);
        long nextActorPoll = System.nanoTime();
        Wire.ActorState actor = null;
        while (!stopping.get() && (indefinite || System.nanoTime() - finish < 0)) {
            checkCycleTick();
            if (persistent && System.nanoTime() - nextActorPoll >= 0) {
                arm(Wire.HEARTBEAT_MS);
                var state = acquire(input, output, generation, nextRequest++, actorControl);
                arm(Wire.IDLE_MS);
                if (state.status() == Wire.ActorStatus.UNAVAILABLE) {
                    throw new IOException("The dedicated server could not admit the companion actor");
                }
                if (state.baseline() != null && !config.apiKey().id().equals(state.baseline().keyId())) {
                    throw new IOException("The companion actor does not belong to the configured API key");
                }
                if (!state.equals(actor)) {
                    if (world != null) throw new IOException("Companion actor lease changed during world streaming");
                    if (state.baseline() == null) {
                        LoginSession.event("COMPANION_ACTOR_WAITING");
                    } else {
                        var body = state.baseline();
                        LoginSession.event("COMPANION_ACTOR_ADMITTED", Short.toString(body.onlineId()), body.name(),
                                Float.toString(body.x()), Float.toString(body.y()), Float.toString(body.z()));
                        var bytes = new ByteArrayOutputStream();
                        new DataOutputStream(bytes).writeShort(body.onlineId());
                        var baseline = contentExchange(input, output, generation, WORLD_BOOTSTRAP, WORLD_BASELINE, bytes.toByteArray());
                        world = awaitContent(() -> new CompanionWorldSession(body, generation, baseline), input, output, generation, worldDeadline);
                    }
                    actor = state;
                }
                long delay = state.baseline() == null ? 1_000 : Wire.HEARTBEAT_MS;
                nextActorPoll = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(delay);
            }
            if (System.nanoTime() - heartbeat >= 0) {
                arm(Wire.HEARTBEAT_MS);
                exchange(input, output, generation, nextRequest++, PING, PONG);
                arm(Wire.IDLE_MS);
                heartbeat = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(Wire.HEARTBEAT_MS);
                LoginSession.event("COMPANION_HEARTBEAT");
            }
            if (world != null) {
                var bytes = new ByteArrayOutputStream();
                var movement = world.pendingMovement();
                if (movement != null) {
                    movement.write(new DataOutputStream(bytes));
                    var result = Wire.MovementResult.read(contentExchange(input, output, generation, ACTOR_MOVEMENT,
                            ACTOR_MOVEMENT_RESULT, bytes.toByteArray()));
                    awaitContent(() -> { world.confirmMovement(result); return null; }, input, output, generation,
                            world.sweepStarted() + config.worldTimeout().toNanos());
                    bytes.reset();
                }
                var door = world.pendingDoor();
                if (door != null) {
                    door.write(new DataOutputStream(bytes));
                    var result = contentExchange(input, output, generation, ACTOR_DOOR, ACTOR_DOOR_RESULT, bytes.toByteArray());
                    byte[] state = result.readNBytes(Wire.DOOR_STATE_BYTES + 1);
                    awaitContent(() -> { world.confirmDoor(state); return null; }, input, output, generation,
                            world.sweepStarted() + config.worldTimeout().toNanos());
                    bytes.reset();
                }
                if (world.hasQueuedAction()) {
                    long ownerDeadline = world.sweepStarted() + config.worldTimeout().toNanos();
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
                    long ownerDeadline = world.sweepStarted() + config.worldTimeout().toNanos();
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
                    long ownerDeadline = world.sweepStarted() + config.worldTimeout().toNanos();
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
                    long ownerDeadline = world.sweepStarted() + config.worldTimeout().toNanos();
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
                    long ownerDeadline = world.sweepStarted() + config.worldTimeout().toNanos();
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
                            world.sweepStarted() + config.worldTimeout().toNanos());
                    bytes.reset();
                }
                // At most one background exchange between movement opportunities. Alternate
                // zombies and chunks when both are due, even under sustained movement traffic.
                if (!chunkDue && gameplay && cycleTick != null && System.nanoTime() - nextZombieExchange >= 0) {
                    long ownerDeadline = world.sweepStarted() + config.worldTimeout().toNanos();
                    var report = awaitContent(world::zombieReport, input, output, generation, ownerDeadline);
                    report.write(new DataOutputStream(bytes));
                    long sentAt = System.nanoTime();
                    if (actorControl == Wire.ActorControl.ALIFE) {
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
                    nextZombieExchange = sentAt + TimeUnit.MILLISECONDS.toNanos(200);
                    chunkDue = true;
                } else {
                    world.query().write(new DataOutputStream(bytes));
                    var response = contentExchange(input, output, generation, WORLD_CHUNK, WORLD_CHUNK_STATE, bytes.toByteArray());
                    boolean completedSweep = awaitContent(() -> world.apply(response), input, output, generation,
                            world.sweepStarted() + config.worldTimeout().toNanos());
                    chunkDue = false;
                    if (completedSweep) {
                        bytes.reset();
                        new DataOutputStream(bytes).writeShort(actor.baseline().onlineId());
                        var clock = contentExchange(input, output, generation, WORLD_TIME, WORLD_TIME_STATE, bytes.toByteArray());
                        awaitContent(() -> { world.applyClock(clock); return null; }, input, output, generation,
                                world.sweepStarted() + config.worldTimeout().toNanos());
                    }
                }
                if (world.ready() && !worldReady) {
                    worldReady = true;
                    awaitContent(() -> { world.startCycles(gameplay, config); return null; }, input, output, generation,
                            world.sweepStarted() + config.worldTimeout().toNanos());
                    cycleTick = nativeOwner.scheduleWithFixedDelay(() -> {
                        try {
                            world.tickCycles();
                        } catch (IOException error) {
                            throw new UncheckedIOException(error);
                        }
                    }, 0, 50, TimeUnit.MILLISECONDS);
                    finish = System.nanoTime() + config.hold().toNanos();
                }
                if (System.nanoTime() - world.sweepStarted() > config.worldTimeout().toNanos()) {
                    throw new IOException("Companion world synchronization deadline exceeded");
                }
            } else {
                if (persistent && System.nanoTime() - worldDeadline >= 0) throw new IOException("Companion actor admission deadline exceeded");
                Thread.sleep(100);
            }
        }
        checkCycleTick();
        if (cycleTick != null) cycleTick.cancel(false);
        arm(2_000);
        exchange(input, output, generation, nextRequest++, CLOSE, CLOSED);
        LoginSession.event("COMPANION_CLOSED");
    }

    private void checkCycleTick() throws IOException, InterruptedException {
        if (cycleTick == null || !cycleTick.isDone()) return;
        try {
            cycleTick.get();
        } catch (ExecutionException failure) {
            throw new IOException("Native companion cycle failed", failure.getCause());
        }
    }

    private static Wire.ActorState acquire(DataInputStream input, DataOutputStream output, long generation,
            long request, Wire.ActorControl actorControl) throws IOException {
        actorControl.acquire(output, generation, request);
        var frame = Wire.readHeader(input);
        if (!frame.matches(ACTOR_STATE, generation, request)) {
            throw new IOException("Invalid companion response to " + ACTOR_ACQUIRE);
        }
        return Wire.ActorState.read(Wire.payload(input, frame));
    }

    private static void exchange(DataInputStream input, DataOutputStream output, long generation, long request,
            Wire.Kind command, Wire.Kind response) throws IOException {
        Wire.send(output, command, generation, request);
        var frame = Wire.readHeader(input);
        if (frame.size() != 0 || !frame.matches(response, generation, request)) {
            throw new IOException("Invalid companion response to " + command);
        }
    }

    private void arm(long milliseconds) {
        deadline = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(milliseconds);
    }
}

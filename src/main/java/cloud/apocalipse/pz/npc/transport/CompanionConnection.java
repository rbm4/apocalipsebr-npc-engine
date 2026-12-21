package cloud.apocalipse.pz.npc.transport;

import cloud.apocalipse.pz.companion.Wire;
import cloud.apocalipse.pz.npc.bootstrap.ConnectionConfig.Companion;
import cloud.apocalipse.pz.npc.compatibility.GameBuild;
import cloud.apocalipse.pz.npc.content.CompanionContent;
import cloud.apocalipse.pz.npc.session.LoginSession;
import java.io.BufferedOutputStream;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.nio.file.Files;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.FutureTask;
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

    public CompanionConnection(Companion config, GameBuild build, AtomicBoolean stopping) {
        this.config = config;
        this.build = new Wire.Build(build.gameVersion(), build.sha256());
        this.stopping = stopping;
    }

    public void run(boolean persistent, boolean synchronize) throws IOException, InterruptedException {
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
                negotiate(socket, persistent, synchronize);
            } finally {
                timer.shutdownNow();
            }
        } finally {
            if (sessionContent != null) sessionContent.close();
        }
    }

    private void negotiate(SSLSocket socket, boolean persistent, boolean synchronize) throws IOException, InterruptedException {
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
        maintain(input, output, generation, persistent);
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
        var content = new CompanionContent(config.cache(), offer);
        sessionContent = content;
        if (awaitContent(content::cached, input, output, generation, contentDeadline)) {
            LoginSession.event("CONTENT_CACHE_HIT", offer.digest());
        } else {
            var partial = content.temporaryArchive();
            try {
                try (var file = Files.newOutputStream(partial)) {
                    for (long offset = 0; offset < offer.size();) {
                        checkContentDeadline(contentDeadline);
                        var payload = new ByteArrayOutputStream();
                        var request = new DataOutputStream(payload);
                        request.writeUTF(offer.digest());
                        request.writeLong(offset);
                        var block = contentExchange(input, output, generation, CONTENT_FETCH, CONTENT_BYTES, payload.toByteArray());
                        byte[] bytes = block.readAllBytes();
                        if (bytes.length != Math.min(Wire.MAX_PAYLOAD, offer.size() - offset)) {
                            throw new IOException("Invalid companion content block length");
                        }
                        file.write(bytes);
                        offset += bytes.length;
                        if (offset == bytes.length || offset == offer.size() || offset % (64L * 1024 * 1024) == 0) {
                            LoginSession.event("CONTENT_PROGRESS", Long.toString(offset), Long.toString(offer.size()));
                        }
                    }
                }
                awaitContent(() -> { content.install(partial); return null; }, input, output, generation, contentDeadline);
                LoginSession.event("CONTENT_DOWNLOADED", offer.digest());
            } finally {
                Files.deleteIfExists(partial);
            }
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

    private <T> T awaitContent(Callable<T> work, DataInputStream input, DataOutputStream output, long generation,
            long contentDeadline) throws IOException, InterruptedException {
        // Keep the TLS session alive while hashing archives or initializing the native runtime.
        var future = new FutureTask<>(work);
        Thread.ofPlatform().daemon().name("npc-content-owner").start(future);
        try {
            while (true) {
                checkContentDeadline(contentDeadline);
                try {
                    return future.get(2, TimeUnit.SECONDS);
                } catch (TimeoutException pending) {
                    arm(Wire.HEARTBEAT_MS);
                    exchange(input, output, generation, nextRequest++, PING, PONG);
                    arm(Wire.IDLE_MS);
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
        Wire.send(output, command, generation, request, payload);
        var frame = Wire.readHeader(input);
        if (!frame.matches(response, generation, request)) throw new IOException("Invalid companion response to " + command);
        var result = Wire.payload(input, frame);
        arm(Wire.IDLE_MS);
        return result;
    }

    private void maintain(DataInputStream input, DataOutputStream output, long generation, boolean persistent)
            throws IOException, InterruptedException {
        long finish = System.nanoTime() + config.hold().toNanos();
        boolean indefinite = persistent && config.hold().isZero();
        long heartbeat = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(Wire.HEARTBEAT_MS);
        long nextActorPoll = System.nanoTime();
        Wire.ActorState actor = null;
        while (!stopping.get() && (indefinite || System.nanoTime() - finish < 0)) {
            if (persistent && System.nanoTime() - nextActorPoll >= 0) {
                arm(Wire.HEARTBEAT_MS);
                var state = acquire(input, output, generation, nextRequest++);
                arm(Wire.IDLE_MS);
                if (state.status() == Wire.ActorStatus.UNAVAILABLE) {
                    throw new IOException("The dedicated server could not admit the companion actor");
                }
                if (state.baseline() != null && !config.apiKey().id().equals(state.baseline().keyId())) {
                    throw new IOException("The companion actor does not belong to the configured API key");
                }
                if (!state.equals(actor)) {
                    if (state.baseline() == null) {
                        LoginSession.event("COMPANION_ACTOR_WAITING");
                    } else {
                        var body = state.baseline();
                        LoginSession.event("COMPANION_ACTOR_ADMITTED", Short.toString(body.onlineId()), body.name(),
                                Float.toString(body.x()), Float.toString(body.y()), Float.toString(body.z()));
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
            Thread.sleep(100);
        }
        arm(2_000);
        exchange(input, output, generation, nextRequest++, CLOSE, CLOSED);
        LoginSession.event("COMPANION_CLOSED");
    }

    private static Wire.ActorState acquire(DataInputStream input, DataOutputStream output, long generation,
            long request) throws IOException {
        Wire.send(output, ACTOR_ACQUIRE, generation, request);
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

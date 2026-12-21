package cloud.apocalipse.pz.npc.transport;

import cloud.apocalipse.pz.companion.Wire;
import cloud.apocalipse.pz.npc.bootstrap.ConnectionConfig.Companion;
import cloud.apocalipse.pz.npc.compatibility.GameBuild;
import cloud.apocalipse.pz.npc.session.LoginSession;
import java.io.BufferedOutputStream;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.security.cert.CertificateException;
import java.security.cert.X509Certificate;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import javax.net.ssl.SSLSocket;
import javax.net.ssl.SSLSocketFactory;

import static cloud.apocalipse.pz.companion.Wire.Kind.*;

/** Host-only startup and control session. Native content and actor state are absent at this stage. */
public final class CompanionConnection {
    private final Companion config;
    private final Wire.Build build;
    private final AtomicBoolean stopping;
    private volatile long deadline;
    private volatile boolean authorized;

    public CompanionConnection(Companion config, GameBuild build, AtomicBoolean stopping) {
        this.config = config;
        this.build = new Wire.Build(build.gameVersion(), build.sha256());
        this.stopping = stopping;
    }

    public void run(boolean persistent) throws IOException, InterruptedException {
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
                negotiate(socket, persistent);
            } finally {
                timer.shutdownNow();
            }
        }
    }

    private void negotiate(SSLSocket socket, boolean persistent) throws IOException, InterruptedException {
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
        LoginSession.event("COMPANION_AUTHORIZED", welcome.session().toString(), Long.toString(generation), "content=UNAVAILABLE",
                "actorAllowance=1", "botKey=" + welcome.botKey(), "steam=" + welcome.steam());
        maintain(input, output, generation, persistent);
    }

    private void maintain(DataInputStream input, DataOutputStream output, long generation, boolean persistent)
            throws IOException, InterruptedException {
        long request = 2;
        long finish = System.nanoTime() + config.hold().toNanos();
        long heartbeat = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(Wire.HEARTBEAT_MS);
        while (!stopping.get() && (persistent || System.nanoTime() - finish < 0)) {
            if (System.nanoTime() - heartbeat >= 0) {
                arm(Wire.HEARTBEAT_MS);
                exchange(input, output, generation, request++, PING, PONG);
                arm(Wire.IDLE_MS);
                heartbeat = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(Wire.HEARTBEAT_MS);
                LoginSession.event("COMPANION_HEARTBEAT");
            }
            Thread.sleep(100);
        }
        arm(2_000);
        exchange(input, output, generation, request, CLOSE, CLOSED);
        LoginSession.event("COMPANION_CLOSED");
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

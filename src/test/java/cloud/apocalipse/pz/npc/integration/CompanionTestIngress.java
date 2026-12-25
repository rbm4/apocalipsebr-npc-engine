package cloud.apocalipse.pz.npc.integration;

import cloud.apocalipse.pz.companion.Wire;
import cloud.apocalipse.pz.companion.ObservationWire;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.ServerSocket;
import java.time.Duration;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLSocket;

/** Test-only TLS termination with a loopback upstream, matching the production ingress contract. */
final class CompanionTestIngress implements AutoCloseable {
    private final ServerSocket listener;
    private final SSLContext tls;
    private final InetSocketAddress upstream;
    private final Set<Socket> peers = ConcurrentHashMap.newKeySet();
    private final Thread acceptor;
    private final AtomicBoolean interruptDownload = new AtomicBoolean();
    private final AtomicBoolean blockMovement = new AtomicBoolean();
    private final AtomicInteger blockedActor = new AtomicInteger(-1);
    private volatile boolean selectiveMovementBlock;
    private volatile boolean recordNeeds;
    private volatile ObservationWire.Needs latestNeeds;
    private final AtomicBoolean withholdFirearm = new AtomicBoolean();
    private final CountDownLatch withheldEquipmentSamples = new CountDownLatch(2);

    CompanionTestIngress(SSLContext tls, int upstreamPort) throws IOException {
        upstream = new InetSocketAddress("127.0.0.1", upstreamPort);
        this.tls = tls;
        listener = new ServerSocket();
        listener.bind(new InetSocketAddress("127.0.0.1", 0));
        acceptor = Thread.ofPlatform().daemon().name("fixture-ingress-accept").start(this::accept);
    }

    int port() { return listener.getLocalPort(); }

    /** The next connection receives its first block, then loses transport before its second fetch. */
    void interruptNextDownload() { interruptDownload.set(true); }

    /** Force the real server validator to reject locomotion, but allow stationary rotations. */
    void blockMovement(boolean blocked) { blockMovement.set(blocked); }

    /** Enable frame inspection before opening the fixture connection. */
    void enableSelectiveMovementBlock() { selectiveMovementBlock = true; }

    void blockMovementFor(short actorId) { blockedActor.set(actorId); }

    void releaseMovementBlock() { blockedActor.set(-1); }

    void recordNeeds() { recordNeeds = true; }

    ObservationWire.Needs latestNeeds() { return latestNeeds; }

    void withholdFirearm(boolean withheld) { withholdFirearm.set(withheld); }

    boolean awaitWithheldEquipment(Duration timeout) throws InterruptedException {
        return withheldEquipmentSamples.await(timeout.toMillis(), TimeUnit.MILLISECONDS);
    }

    private void accept() {
        while (!listener.isClosed()) {
            try {
                var raw = listener.accept();
                peers.add(raw);
                Thread.ofPlatform().daemon().name("fixture-ingress-peer").start(() -> proxy(raw));
            } catch (IOException failure) {
                if (!listener.isClosed()) throw new java.io.UncheckedIOException(failure);
            }
        }
    }

    private void proxy(Socket raw) {
        var backend = new Socket();
        peers.add(backend);
        try (raw; backend; var client = (SSLSocket) tls.getSocketFactory().createSocket(raw,
                "127.0.0.1", raw.getPort(), false)) {
            client.setUseClientMode(false);
            client.setEnabledProtocols(new String[]{"TLSv1.3"});
            client.setSoTimeout(25_000);
            client.startHandshake();
            backend.connect(upstream, 5_000);
            backend.setSoTimeout(25_000);
            boolean interrupt = interruptDownload.getAndSet(false);
            Thread.ofPlatform().daemon().name("fixture-ingress-request").start(() -> forwardRequests(client, backend, interrupt));
            if (withholdFirearm.get() || recordNeeds) forwardObservations(backend, client);
            else backend.getInputStream().transferTo(client.getOutputStream());
        } catch (IOException disconnected) {
            // Authentication rejection and peer shutdown are part of the fixture.
        } finally {
            peers.remove(raw);
            peers.remove(backend);
        }
    }

    private void forwardObservations(Socket backend, SSLSocket client) throws IOException {
        var input = new DataInputStream(backend.getInputStream());
        var output = new DataOutputStream(client.getOutputStream());
        while (true) {
            var frame = Wire.readHeader(input);
            var payload = Wire.payload(input, frame).readAllBytes();
            if (frame.kind() == Wire.Kind.OBSERVE_RESULT) {
                var view = ObservationWire.Exchange.read(new DataInputStream(new ByteArrayInputStream(payload)));
                if (recordNeeds && view.needs() != null) latestNeeds = view.needs();
                if (!withholdFirearm.get()) {
                    Wire.send(output, frame.kind(), frame.generation(), frame.request(), payload);
                    continue;
                }
                var visible = new ObservationWire.Exchange(view.zombies(), view.snapshot(), view.needs(),
                        view.selfCare(), view.meleeEquipment(), null, view.equipCandidate(), view.nearbyWorld());
                var bytes = new ByteArrayOutputStream();
                visible.write(new DataOutputStream(bytes));
                Wire.send(output, frame.kind(), frame.generation(), frame.request(), bytes.toByteArray());
                if (view.firearmEquipment() != null) withheldEquipmentSamples.countDown();
            } else {
                Wire.send(output, frame.kind(), frame.generation(), frame.request(), payload);
            }
        }
    }

    private void forwardRequests(SSLSocket client, Socket backend, boolean interrupt) {
        try {
            if (interrupt || blockMovement.get() || selectiveMovementBlock) forwardFrames(client, backend, interrupt);
            else client.getInputStream().transferTo(backend.getOutputStream());
            backend.shutdownOutput();
        } catch (IOException disconnected) {
            try {
                backend.close();
            } catch (IOException ignored) {
                // The peer is already being discarded.
            }
        }
    }

    private void forwardFrames(SSLSocket client, Socket backend, boolean interrupt) throws IOException {
        var input = new DataInputStream(client.getInputStream());
        var output = new DataOutputStream(backend.getOutputStream());
        int fetches = 0;
        while (true) {
            var frame = Wire.readHeader(input);
            var payload = Wire.payload(input, frame).readAllBytes();
            if (interrupt && frame.kind() == Wire.Kind.CONTENT_FETCH && ++fetches == 2) {
                throw new IOException("Fixture interrupted the second content fetch");
            }
            int selected = blockedActor.get();
            boolean allBlocked = blockMovement.get();
            if ((allBlocked || selected >= 0) && frame.kind() == Wire.Kind.ACTOR_MOVEMENT) {
                var move = Wire.MovementRequest.read(new DataInputStream(new java.io.ByteArrayInputStream(payload)));
                if (move.speed() > 0 && (allBlocked || move.actorId() == selected)) {
                    var replacement = new Wire.MovementRequest(move.actorId(), move.type(), move.x(), move.y(), move.z(),
                            move.direction(), move.moveDirection(), 100, move.distance(), move.booleanVariables());
                    var bytes = new java.io.ByteArrayOutputStream();
                    replacement.write(new DataOutputStream(bytes));
                    payload = bytes.toByteArray();
                }
            }
            Wire.send(output, frame.kind(), frame.generation(), frame.request(), payload);
        }
    }

    @Override public void close() throws IOException, InterruptedException {
        listener.close();
        acceptor.join();
        for (Socket peer : peers) peer.close();
    }
}

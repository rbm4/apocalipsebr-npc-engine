package cloud.apocalipse.pz.npc.integration;

import cloud.apocalipse.pz.companion.Wire;
import java.io.DataInputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.ServerSocket;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicBoolean;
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
            backend.getInputStream().transferTo(client.getOutputStream());
        } catch (IOException disconnected) {
            // Authentication rejection and peer shutdown are part of the fixture.
        } finally {
            peers.remove(raw);
            peers.remove(backend);
        }
    }

    private void forwardRequests(SSLSocket client, Socket backend, boolean interrupt) {
        try {
            if (interrupt) forwardUntilSecondFetch(client, backend);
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

    private void forwardUntilSecondFetch(SSLSocket client, Socket backend) throws IOException {
        var input = new DataInputStream(client.getInputStream());
        var output = new DataOutputStream(backend.getOutputStream());
        int fetches = 0;
        while (true) {
            var frame = Wire.readHeader(input);
            var payload = Wire.payload(input, frame).readAllBytes();
            if (frame.kind() == Wire.Kind.CONTENT_FETCH && ++fetches == 2) {
                throw new IOException("Fixture interrupted the second content fetch");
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

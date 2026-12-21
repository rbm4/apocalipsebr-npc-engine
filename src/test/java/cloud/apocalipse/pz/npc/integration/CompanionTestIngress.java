package cloud.apocalipse.pz.npc.integration;

import java.io.IOException;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLServerSocket;
import javax.net.ssl.SSLSocket;

/** Test-only TLS termination with a loopback upstream, matching the production ingress contract. */
final class CompanionTestIngress implements AutoCloseable {
    private final SSLServerSocket listener;
    private final InetSocketAddress upstream;
    private final Set<Socket> peers = ConcurrentHashMap.newKeySet();
    private final Thread acceptor;

    CompanionTestIngress(SSLContext tls, int upstreamPort) throws IOException {
        upstream = new InetSocketAddress("127.0.0.1", upstreamPort);
        listener = (SSLServerSocket) tls.getServerSocketFactory().createServerSocket();
        listener.setEnabledProtocols(new String[]{"TLSv1.3"});
        listener.bind(new InetSocketAddress("127.0.0.1", 0));
        acceptor = Thread.startVirtualThread(this::accept);
    }

    int port() { return listener.getLocalPort(); }

    private void accept() {
        while (!listener.isClosed()) {
            try {
                var client = (SSLSocket) listener.accept();
                peers.add(client);
                Thread.startVirtualThread(() -> proxy(client));
            } catch (IOException failure) {
                if (!listener.isClosed()) throw new java.io.UncheckedIOException(failure);
            }
        }
    }

    private void proxy(SSLSocket client) {
        var backend = new Socket();
        peers.add(backend);
        try (client; backend) {
            client.setSoTimeout(25_000);
            client.startHandshake();
            backend.connect(upstream, 5_000);
            backend.setSoTimeout(25_000);
            Thread.startVirtualThread(() -> forwardRequests(client, backend));
            backend.getInputStream().transferTo(client.getOutputStream());
        } catch (IOException disconnected) {
            // Authentication rejection and peer shutdown are part of the fixture.
        } finally {
            peers.remove(client);
            peers.remove(backend);
        }
    }

    private void forwardRequests(SSLSocket client, Socket backend) {
        try {
            client.getInputStream().transferTo(backend.getOutputStream());
            backend.shutdownOutput();
        } catch (IOException disconnected) {
            try {
                backend.close();
            } catch (IOException ignored) {
                // The peer is already being discarded.
            }
        }
    }

    @Override public void close() throws IOException, InterruptedException {
        listener.close();
        acceptor.join();
        for (Socket peer : peers) peer.close();
    }
}

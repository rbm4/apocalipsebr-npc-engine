package cloud.apocalipse.pz.npc.session;

import java.io.BufferedWriter;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

/** Disk logging must not block the companion connection while its cache drive stalls. */
final class CompanionEventLog implements AutoCloseable {
    private final ArrayBlockingQueue<String> pending = new ArrayBlockingQueue<>(4096);
    private final AtomicInteger dropped = new AtomicInteger();
    private final Thread worker;
    private volatile boolean closing;

    CompanionEventLog(Path path) throws IOException {
        this(Files.newBufferedWriter(path));
    }

    CompanionEventLog(BufferedWriter writer) {
        worker = Thread.ofPlatform().daemon().name("npc-companion-event-log").start(() -> write(writer));
    }

    void append(String line) {
        if (!pending.offer(line)) dropped.incrementAndGet();
    }

    private void write(BufferedWriter writer) {
        try (writer) {
            while (!closing || !pending.isEmpty()) {
                String line = pending.poll(100, TimeUnit.MILLISECONDS);
                if (line != null) {
                    writer.write(line);
                    writer.newLine();
                    writer.flush();
                }
                int lost = dropped.getAndSet(0);
                if (lost != 0) {
                    writer.write("NPC_EVENT EVENT_LOG_DROPPED " + lost);
                    writer.newLine();
                    writer.flush();
                }
            }
        } catch (IOException failure) {
            System.err.println("Companion event log failed: " + failure.getMessage());
        } catch (InterruptedException interrupted) {
            Thread.currentThread().interrupt();
        }
    }

    @Override public void close() {
        closing = true;
        try {
            worker.join(10_000);
            if (worker.isAlive()) System.err.println("Companion event log did not flush before shutdown");
        } catch (InterruptedException interrupted) {
            Thread.currentThread().interrupt();
        }
    }
}

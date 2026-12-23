package cloud.apocalipse.pz.npc.session;

import java.io.BufferedWriter;
import java.io.IOException;
import java.io.StringWriter;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class CompanionEventLogTest {
    @Test void aBlockedLogDriveDoesNotBlockTheProducer() throws Exception {
        var entered = new CountDownLatch(1);
        var release = new CountDownLatch(1);
        var sink = new StringWriter();
        var writer = new BufferedWriter(sink) {
            @Override public void flush() throws IOException {
                entered.countDown();
                try {
                    if (!release.await(5, TimeUnit.SECONDS)) throw new IOException("Fixture log remained blocked");
                } catch (InterruptedException interrupted) {
                    Thread.currentThread().interrupt();
                    throw new IOException(interrupted);
                }
                super.flush();
            }
        };
        try (var log = new CompanionEventLog(writer); var executor = Executors.newSingleThreadExecutor()) {
            log.append("first");
            assertTrue(entered.await(2, TimeUnit.SECONDS));
            try {
                executor.submit(() -> log.append("heartbeat")).get(1, TimeUnit.SECONDS);
            } finally {
                release.countDown();
            }
        }
        assertEquals("first" + System.lineSeparator() + "heartbeat" + System.lineSeparator(), sink.toString());
    }
}

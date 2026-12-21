package cloud.apocalipse.pz.npc;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNull;

import org.junit.jupiter.api.Test;

class InteractiveShellTest {
    @Test
    void parsesSessionCommandsAndWalkTargets() {
        assertEquals(new InteractiveShell.Command("engine", null), InteractiveShell.parse(new String[] { "engine" }));
        assertEquals(new InteractiveShell.Command("join", null), InteractiveShell.parse(new String[] { "JOIN" }));
        assertEquals(new InteractiveShell.Command("walk", "-12,345"),
                InteractiveShell.parse(new String[] { "walk", "-12,345" }));
    }

    @Test
    void rejectsUnknownCommandsAndMalformedArguments() {
        assertNull(InteractiveShell.parse(new String[] { "dance" }));
        assertNull(InteractiveShell.parse(new String[] { "join", "extra" }));
        assertNull(InteractiveShell.parse(new String[] { "walk", "12,abc" }));
    }
}

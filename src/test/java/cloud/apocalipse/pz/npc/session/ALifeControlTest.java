package cloud.apocalipse.pz.npc.session;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.*;

class ALifeControlTest {
    @Test void semanticMemoryUsesTheSameIdentityOnReconnectAndIsIsolatedBySlot(
            @org.junit.jupiter.api.io.TempDir java.nio.file.Path cache) throws Exception {
        var config = cloud.apocalipse.pz.npc.bootstrap.ConnectionConfig.Companion.fromEnvironment(java.util.Map.of(
                "NPC_HOST", "localhost", "NPC_COMPANION_API_KEY", "fixture." + "a".repeat(43),
                "NPC_CACHE_DIR", cache.toString()));
        var first = new ALifeMemory(config, 0);
        assertTrue(first.remember("casey"));
        var resumed = new ALifeMemory(config, 0);
        assertEquals(first.id(), resumed.id());
        assertTrue(resumed.knows("casey"));
        var follower = new ALifeMemory(config, 1);
        assertNotEquals(first.id(), follower.id());
        assertFalse(follower.knows("casey"));
    }

    @Test void parsesOnlySupportedControlCommands() {
        assertEquals(ALifeControl.Kind.HOLD, ALifeControl.Command.parse("hold").kind());
        assertEquals(new ALifeControl.Anchor(100, 200, 0), ALifeControl.Command.parse("patrol 100,200,0").anchor());
        assertEquals("FixtureLeader", ALifeControl.Command.parse("follow FixtureLeader").argument());
        assertThrows(IllegalArgumentException.class, () -> ALifeControl.Command.parse("formation 2 Fixture Leader"));
        assertEquals(new ALifeControl.Command(ALifeControl.Kind.ROUTINE, "return_base",
                new ALifeControl.Anchor(100, 200, 0)), ALifeControl.Command.parse("routine return_base 100,200,0"));
        assertEquals("fish", ALifeControl.Command.parse("routine fish 100,200,0").argument());
        assertEquals("hunt", ALifeControl.Command.parse("routine hunt 100,200,0").argument());
        assertEquals("fortify", ALifeControl.Command.parse("routine fortify 100,200,0").argument());
        assertThrows(IllegalArgumentException.class, () -> ALifeControl.Command.parse("routine forage 100,200,0"));
        assertEquals("roam", ALifeControl.Command.parse("profile roam").argument());
        assertThrows(IllegalArgumentException.class, () -> ALifeControl.Command.parse("profile manhunt"));
        assertThrows(IllegalArgumentException.class, () -> ALifeControl.Command.parse("patrol 100,200"));
        assertThrows(IllegalArgumentException.class, () -> ALifeControl.Command.parse("hold 999"));
    }
}

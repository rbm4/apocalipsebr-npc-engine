package cloud.apocalipse.pz.npc.session;

import org.junit.jupiter.api.Test;

import static org.junit.jupiter.api.Assertions.*;

class ALifeControlTest {
    @Test void parsesOnlySupportedControlCommands() {
        assertEquals(ALifeControl.Kind.HOLD, ALifeControl.Command.parse("hold").kind());
        assertEquals(new ALifeControl.Anchor(100, 200, 0), ALifeControl.Command.parse("patrol 100,200,0").anchor());
        assertEquals("FixtureLeader", ALifeControl.Command.parse("follow FixtureLeader").argument());
        assertEquals("roam", ALifeControl.Command.parse("profile roam").argument());
        assertThrows(IllegalArgumentException.class, () -> ALifeControl.Command.parse("profile manhunt"));
        assertThrows(IllegalArgumentException.class, () -> ALifeControl.Command.parse("patrol 100,200"));
        assertThrows(IllegalArgumentException.class, () -> ALifeControl.Command.parse("hold 999"));
    }
}

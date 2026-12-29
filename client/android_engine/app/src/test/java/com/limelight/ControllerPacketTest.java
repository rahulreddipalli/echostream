package com.limelight;

import com.limelight.nvstream.input.ControllerPacket;
import org.junit.Test;

import static com.limelight.nvstream.input.ControllerPacket.*;
import static org.junit.Assert.assertEquals;

public class ControllerPacketTest {
    @Test
    public void switchLayoutSwapsBothFaceButtonPairs() {
        assertEquals(B_FLAG, ControllerPacket.invertFaceButtons(A_FLAG));
        assertEquals(A_FLAG, ControllerPacket.invertFaceButtons(B_FLAG));
        assertEquals(Y_FLAG, ControllerPacket.invertFaceButtons(X_FLAG));
        assertEquals(X_FLAG, ControllerPacket.invertFaceButtons(Y_FLAG));
    }

    @Test
    public void switchLayoutPreservesOtherButtonsAndChords() {
        int other = LB_FLAG | BACK_FLAG | PADDLE1_FLAG | UP_FLAG;
        assertEquals(other, ControllerPacket.invertFaceButtons(other));
        assertEquals(other | B_FLAG | Y_FLAG,
                ControllerPacket.invertFaceButtons(other | A_FLAG | X_FLAG));
        assertEquals(0, ControllerPacket.invertFaceButtons(0));
    }
}

package com.limelight.binding.input;

import android.os.Handler;

import com.limelight.nvstream.NvConnection;

import java.util.HashMap;
import java.util.Map;

import static com.limelight.nvstream.input.ControllerPacket.*;
import static com.limelight.nvstream.input.MouseButtonPacket.*;

/** Converts the embedded player's normalized physical controller reports to mouse input. */
final class EchoControllerMouse {
    private static final int FRAME_MS = 16;
    private static final long FACE_HOLD_MS = 350;
    private static final long CLICK_PULSE_MS = 45;

    private final Handler handler;
    private final NvConnection connection;
    private final Runnable exit;
    private final Map<Short, State> states = new HashMap<>();
    private final Runnable tick = this::sendMotion;
    private final Runnable holdFaceButton = () -> {
        faceRightClick = true;
        updateButtons(false);
    };
    private final Runnable releaseTap = () -> {
        faceLeftClick = false;
        updateButtons(false);
    };
    private boolean scheduled;
    private boolean left, right, back, forward, exitHeld;
    private boolean faceHeld, faceLeftClick, faceRightClick;
    private double x, y, scrollX, scrollY;

    EchoControllerMouse(Handler handler, NvConnection connection, Runnable exit) {
        this.handler = handler;
        this.connection = connection;
        this.exit = exit;
    }

    void update(short id, int buttons, short lx, short ly, short rx, short ry) {
        int actions = buttons & (A_FLAG | B_FLAG | LB_FLAG | RB_FLAG | LEFT_FLAG | RIGHT_FLAG);
        states.put(id, new State(actions, lx, ly, rx, ry));
        updateButtons(true);
        if (!scheduled && (lx != 0 || ly != 0 || rx != 0 || ry != 0)) {
            scheduled = true;
            handler.post(tick);
        }
    }

    void remove(short id) {
        states.remove(id);
        updateButtons(false);
    }

    void reset() {
        handler.removeCallbacks(tick);
        handler.removeCallbacks(exit);
        handler.removeCallbacks(holdFaceButton);
        handler.removeCallbacks(releaseTap);
        scheduled = false;
        states.clear();
        faceHeld = faceLeftClick = faceRightClick = false;
        updateButtons(false);
        x = y = scrollX = scrollY = 0;
    }

    private void updateButtons(boolean tapOnRelease) {
        int actions = 0;
        for (State state : states.values()) actions |= state.actions;
        boolean nextFace = (actions & A_FLAG) != 0;
        if (nextFace != faceHeld) {
            faceHeld = nextFace;
            if (faceHeld) {
                handler.postDelayed(holdFaceButton, FACE_HOLD_MS);
            } else {
                handler.removeCallbacks(holdFaceButton);
                if (!faceRightClick && tapOnRelease) {
                    faceLeftClick = true;
                    handler.removeCallbacks(releaseTap);
                    handler.postDelayed(releaseTap, CLICK_PULSE_MS);
                }
                faceRightClick = false;
            }
        }
        left = mouseButton(BUTTON_LEFT, left, faceLeftClick || (actions & LB_FLAG) != 0);
        right = mouseButton(BUTTON_RIGHT, right, faceRightClick || (actions & RB_FLAG) != 0);
        back = mouseButton(BUTTON_X1, back, (actions & LEFT_FLAG) != 0);
        forward = mouseButton(BUTTON_X2, forward, (actions & RIGHT_FLAG) != 0);
        boolean nextExit = (actions & B_FLAG) != 0;
        // Process after the key handler has recorded the down event for release.
        if (nextExit && !exitHeld) handler.post(exit);
        exitHeld = nextExit;
    }

    private boolean mouseButton(byte button, boolean before, boolean after) {
        if (before != after) {
            if (after) connection.sendMouseButtonDown(button);
            else connection.sendMouseButtonUp(button);
        }
        return after;
    }

    private void sendMotion() {
        int lx = 0, ly = 0, rx = 0, ry = 0;
        for (State state : states.values()) {
            lx = strongest(lx, state.lx);
            ly = strongest(ly, state.ly);
            rx = strongest(rx, state.rx);
            ry = strongest(ry, state.ry);
        }
        if (lx == 0 && ly == 0 && rx == 0 && ry == 0) {
            scheduled = false;
            x = y = scrollX = scrollY = 0;
            return;
        }
        x += speed(rx, 24);
        y -= speed(ry, 24);
        scrollX += speed(lx, 36);
        scrollY += speed(ly, 36);
        if ((int) x != 0 || (int) y != 0) connection.sendMouseMove((short) x, (short) y);
        if ((int) scrollX != 0) connection.sendMouseHighResHScroll((short) scrollX);
        if ((int) scrollY != 0) connection.sendMouseHighResScroll((short) scrollY);
        x -= (int) x;
        y -= (int) y;
        scrollX -= (int) scrollX;
        scrollY -= (int) scrollY;
        handler.postDelayed(tick, FRAME_MS);
    }

    private static int strongest(int first, int second) {
        return Math.abs(first) >= Math.abs(second) ? first : second;
    }

    private static double speed(int axis, double maximum) {
        double normalized = axis / 32768.0;
        return normalized * Math.abs(normalized) * maximum;
    }

    private static final class State {
        final int actions, lx, ly, rx, ry;

        State(int actions, int lx, int ly, int rx, int ry) {
            this.actions = actions;
            this.lx = lx;
            this.ly = ly;
            this.rx = rx;
            this.ry = ry;
        }
    }
}

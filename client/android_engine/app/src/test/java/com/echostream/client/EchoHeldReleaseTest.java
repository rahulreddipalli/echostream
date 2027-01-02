package com.echostream.client;

import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.InputDevice;
import android.view.KeyEvent;

import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.LooperMode;

import java.time.Duration;
import java.util.ArrayList;
import java.util.List;

import static org.junit.Assert.*;
import static org.robolectric.Shadows.shadowOf;

/** Check event identity and timing without invoking ControllerHandler, Thread.sleep or input devices. */
@RunWith(RobolectricTestRunner.class)
@Config(manifest = Config.NONE, sdk = 33)
@LooperMode(LooperMode.Mode.PAUSED)
public class EchoHeldReleaseTest {
    private static KeyEvent button(long down, long time, int code, int action, int repeat) {
        return new KeyEvent(down, time, action, code, repeat, 0, 1, 0, 0, InputDevice.SOURCE_GAMEPAD);
    }

    @Test public void changingActionDoesNotAgeStoredDown() {
        long t = SystemClock.uptimeMillis();
        KeyEvent down = button(t, t, KeyEvent.KEYCODE_BUTTON_A, KeyEvent.ACTION_DOWN, 0);
        advance(500);
        KeyEvent forced = KeyEvent.changeAction(down, KeyEvent.ACTION_UP);
        assertEquals(KeyEvent.ACTION_UP, forced.getAction());
        assertEquals(t, forced.getEventTime());
        assertEquals(t, forced.getDownTime());
        assertEquals(KeyEvent.ACTION_DOWN, down.getAction());
        KeyEvent repeat = button(t, t+450, KeyEvent.KEYCODE_BUTTON_A, KeyEvent.ACTION_DOWN, 1);
        KeyEvent repeated = KeyEvent.changeAction(repeat, KeyEvent.ACTION_UP);
        assertEquals(450L, repeated.getEventTime()-repeated.getDownTime());
        assertEquals(1, repeated.getRepeatCount());
    }

    @Test public void shortcutAlreadyStretchesQuickTapButRetainsRawEventDuration() {
        List<KeyEvent> events = new ArrayList<>();
        List<Long> dispatched = new ArrayList<>();
        EchoControllerShortcut shortcut = new EchoControllerShortcut(new Handler(Looper.getMainLooper()),
                e -> { events.add(e); dispatched.add(SystemClock.uptimeMillis()); },
                e -> { events.add(e); dispatched.add(SystemClock.uptimeMillis()); },
                (a,b) -> fail());
        long t = SystemClock.uptimeMillis();
        shortcut.handle(button(t, t, KeyEvent.KEYCODE_BUTTON_START, KeyEvent.ACTION_DOWN, 0), true);
        advance(5);
        shortcut.handle(button(t, t+5, KeyEvent.KEYCODE_BUTTON_START, KeyEvent.ACTION_UP, 0), true);
        advance(44);
        assertEquals(1, events.size());
        advance(1);
        assertEquals(2, events.size());
        assertEquals(45L, dispatched.get(1)-dispatched.get(0));
        assertEquals(5L, events.get(1).getEventTime()-events.get(1).getDownTime());
    }

    @Test public void canceledChordMustNotEscapeIntoAnotherSession() {
        List<KeyEvent> events = new ArrayList<>();
        EchoControllerShortcut shortcut = new EchoControllerShortcut(new Handler(Looper.getMainLooper()),
                events::add, events::add, (a,b) -> fail());
        long t = SystemClock.uptimeMillis();
        shortcut.handle(button(t,t,KeyEvent.KEYCODE_BUTTON_SELECT,KeyEvent.ACTION_DOWN,0),true);
        advance(90);
        shortcut.cancelAll(e -> events.add(e));
        advance(200);
        assertEquals(1,events.size());
    }

    private static void advance(long ms) {
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(ms));
    }
}

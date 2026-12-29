package com.echostream.client;

import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.InputDevice;
import android.view.KeyEvent;

import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.LooperMode;

import java.time.Duration;
import java.util.ArrayList;
import java.util.List;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;
import static org.robolectric.Shadows.shadowOf;

@RunWith(RobolectricTestRunner.class)
@Config(manifest = Config.NONE, sdk = 34)
@LooperMode(LooperMode.Mode.PAUSED)
public class EchoControllerShortcutTest {
    private static final int OPTIONS = KeyEvent.KEYCODE_BUTTON_START;
    private static final int VIEW = KeyEvent.KEYCODE_BUTTON_SELECT;
    private final List<String> events = new ArrayList<>();
    private EchoControllerShortcut shortcut;

    @Before public void prepare() {
        shortcut = new EchoControllerShortcut(new Handler(Looper.getMainLooper()),
                key -> events.add("down:" + key.getKeyCode()),
                key -> events.add("up:" + key.getKeyCode()),
                (first, second) -> {
                    events.add("overlay");
                    shortcut.cancelAll(key -> {});
                });
    }

    @Test public void quickTapProducesADistinctGameInputPulseForBothButtons() {
        for (int button : new int[]{OPTIONS, VIEW}) {
            key(1, button, KeyEvent.ACTION_DOWN, true);
            advance(20);
            assertTrue(events.isEmpty());
            key(1, button, KeyEvent.ACTION_UP, true);
            assertEquals(List.of("down:" + button), events);
            advance(30);
            assertEquals(List.of("down:" + button), events);
            advance(20);
            assertEquals(List.of("down:" + button, "up:" + button), events);
            events.clear();
        }
    }

    @Test public void heldButtonReachesTheGameBeforeItIsReleased() {
        key(1, VIEW, KeyEvent.ACTION_DOWN, true);
        advance(150);
        assertEquals(List.of("down:" + VIEW), events);
        advance(200);
        key(1, VIEW, KeyEvent.ACTION_UP, true);
        assertEquals(List.of("down:" + VIEW, "up:" + VIEW), events);
    }

    @Test public void pressingBothButtonsTogetherOnlyOpensTheOverlay() {
        key(1, OPTIONS, KeyEvent.ACTION_DOWN, true);
        advance(30);
        key(1, VIEW, KeyEvent.ACTION_DOWN, true);
        advance(250);
        key(1, OPTIONS, KeyEvent.ACTION_UP, true);
        key(1, VIEW, KeyEvent.ACTION_UP, true);
        assertEquals(List.of("overlay"), events);
    }

    @Test public void buttonsOnSeparateControllersDoNotOpenTheOverlay() {
        key(1, OPTIONS, KeyEvent.ACTION_DOWN, true);
        key(2, VIEW, KeyEvent.ACTION_DOWN, true);
        advance(150);
        assertEquals(List.of("down:" + OPTIONS, "down:" + VIEW), events);
    }

    @Test public void leavingGameplayCancelsAQueuedButton() {
        key(1, OPTIONS, KeyEvent.ACTION_DOWN, true);
        shortcut.cancelAll(key -> {});
        advance(200);
        assertTrue(events.isEmpty());
    }

    @Test public void overlayKeepsItsShortcutAndDoesNotForwardSingleButtons() {
        key(1, OPTIONS, KeyEvent.ACTION_DOWN, false);
        advance(200);
        key(1, OPTIONS, KeyEvent.ACTION_UP, false);
        assertTrue(events.isEmpty());

        key(1, OPTIONS, KeyEvent.ACTION_DOWN, false);
        advance(200);
        key(1, VIEW, KeyEvent.ACTION_DOWN, false);
        assertEquals(List.of("overlay"), events);
    }

    private void key(int device, int code, int action, boolean gameplay) {
        long now = SystemClock.uptimeMillis();
        shortcut.handle(new KeyEvent(now, now, action, code, 0, 0, device, 0, 0,
                InputDevice.SOURCE_GAMEPAD), gameplay);
    }

    private static void advance(long millis) {
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(millis));
    }
}

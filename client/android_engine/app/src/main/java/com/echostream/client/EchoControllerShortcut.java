package com.echostream.client;

import android.os.Handler;
import android.os.SystemClock;
import android.view.KeyEvent;

import java.util.HashMap;
import java.util.Map;
import java.util.function.BiConsumer;
import java.util.function.Consumer;

/** Resolves View + Options before forwarding either button to the game. */
final class EchoControllerShortcut {
    private static final long CHORD_WINDOW_MS = 110;
    private static final long MINIMUM_TAP_MS = 45;

    private final Handler handler;
    private final Consumer<KeyEvent> press;
    private final Consumer<KeyEvent> release;
    private final BiConsumer<KeyEvent, KeyEvent> shortcut;
    private final Map<Long, Press> presses = new HashMap<>();

    EchoControllerShortcut(Handler handler, Consumer<KeyEvent> press, Consumer<KeyEvent> release,
                           BiConsumer<KeyEvent, KeyEvent> shortcut) {
        this.handler = handler;
        this.press = press;
        this.release = release;
        this.shortcut = shortcut;
    }

    static boolean isShortcutButton(int code) {
        return code == KeyEvent.KEYCODE_BUTTON_START || code == KeyEvent.KEYCODE_BUTTON_SELECT;
    }

    private static long key(int device, int code) {
        return ((long) device << 32) | code;
    }

    void handle(KeyEvent event, boolean gameplay) {
        int code = event.getKeyCode();
        long key = key(event.getDeviceId(), code);
        Press current = presses.get(key);
        if (event.getAction() == KeyEvent.ACTION_UP || event.isCanceled()) {
            if (current != null && current.delayedRelease == null) end(current, event, gameplay);
            return;
        }
        if (event.getAction() != KeyEvent.ACTION_DOWN || event.getRepeatCount() != 0) return;
        if (current != null) {
            if (current.delayedRelease == null) return;
            // A second tap gets a fresh down edge even if it arrives during the first pulse.
            current.delayedRelease.run();
        }

        int otherCode = code == KeyEvent.KEYCODE_BUTTON_START
                ? KeyEvent.KEYCODE_BUTTON_SELECT : KeyEvent.KEYCODE_BUTTON_START;
        Press other = presses.get(key(event.getDeviceId(), otherCode));
        if (other != null && other.sentAt < 0) {
            shortcut.accept(other.down, event);
            return;
        }

        Press pending = new Press(key, event);
        presses.put(key, pending);
        if (gameplay) {
            pending.timeout = () -> sendDown(pending);
            handler.postDelayed(pending.timeout, CHORD_WINDOW_MS);
        }
    }

    private void sendDown(Press pending) {
        pending.sentAt = SystemClock.uptimeMillis();
        press.accept(pending.down);
    }

    private void end(Press pending, KeyEvent up, boolean gameplay) {
        if (pending.timeout != null) handler.removeCallbacks(pending.timeout);
        if (pending.sentAt < 0) {
            if (!gameplay || up.isCanceled()) {
                presses.remove(pending.key);
                return;
            }
            sendDown(pending);
        }

        long remaining = MINIMUM_TAP_MS - (SystemClock.uptimeMillis() - pending.sentAt);
        if (up.isCanceled() || remaining <= 0) {
            presses.remove(pending.key);
            release.accept(up);
        } else {
            pending.delayedRelease = () -> {
                handler.removeCallbacks(pending.delayedRelease);
                presses.remove(pending.key);
                release.accept(up);
            };
            handler.postDelayed(pending.delayedRelease, remaining);
        }
    }

    void cancelAll(Consumer<KeyEvent> swallow) {
        for (Press pending : presses.values()) {
            if (pending.timeout != null) handler.removeCallbacks(pending.timeout);
            if (pending.delayedRelease != null) handler.removeCallbacks(pending.delayedRelease);
            else swallow.accept(pending.down);
        }
        presses.clear();
    }

    private static final class Press {
        final long key;
        final KeyEvent down;
        long sentAt = -1;
        Runnable timeout;
        Runnable delayedRelease;

        Press(long key, KeyEvent down) {
            this.key = key;
            this.down = down;
        }
    }
}

package com.limelight.binding.input;

import android.os.Handler;
import android.os.Looper;

import com.limelight.nvstream.NvConnection;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.LooperMode;

import java.time.Duration;

import static com.limelight.nvstream.input.ControllerPacket.*;
import static com.limelight.nvstream.input.MouseButtonPacket.*;
import static org.mockito.Mockito.*;
import static org.robolectric.Shadows.shadowOf;

@RunWith(RobolectricTestRunner.class)
@Config(manifest = Config.NONE, sdk = 34)
@LooperMode(LooperMode.Mode.PAUSED)
public class EchoControllerMouseTest {
    private NvConnection connection;
    private EchoControllerMouse mouse;
    private Runnable exit;

    @Before public void prepare() {
        connection = mock(NvConnection.class);
        exit = mock(Runnable.class);
        mouse = new EchoControllerMouse(new Handler(Looper.getMainLooper()), connection, exit);
    }

    @Test public void alternateClickBindingsHoldUntilTheLastSourceReleases() {
        buttons(RB_FLAG | LB_FLAG);
        verify(connection).sendMouseButtonDown(BUTTON_LEFT);
        verify(connection).sendMouseButtonDown(BUTTON_RIGHT);

        buttons(A_FLAG | RB_FLAG | LB_FLAG);
        advance(350);
        buttons(A_FLAG | LB_FLAG);
        verifyNoMoreInteractions(connection);
        buttons(LB_FLAG);
        verify(connection).sendMouseButtonUp(BUTTON_RIGHT);
        verify(connection, never()).sendMouseButtonUp(BUTTON_LEFT);
        buttons(0);
        verify(connection).sendMouseButtonUp(BUTTON_LEFT);
        verifyNoMoreInteractions(connection);
    }

    @Test public void aTapLeftClicksAndAHoldRightClicksWithoutALeftClick() {
        buttons(A_FLAG);
        advance(80);
        verifyNoInteractions(connection);
        buttons(0);
        verify(connection).sendMouseButtonDown(BUTTON_LEFT);
        advance(44);
        verifyNoMoreInteractions(connection);
        advance(1);
        verify(connection).sendMouseButtonUp(BUTTON_LEFT);

        buttons(A_FLAG);
        advance(350);
        verify(connection).sendMouseButtonDown(BUTTON_RIGHT);
        buttons(0);
        verify(connection).sendMouseButtonUp(BUTTON_RIGHT);
        advance(60);
        verifyNoMoreInteractions(connection);
    }

    @Test public void resetReleasesMouseNavigationButtons() {
        buttons(A_FLAG | LEFT_FLAG | RIGHT_FLAG);
        verify(connection).sendMouseButtonDown(BUTTON_X1);
        verify(connection).sendMouseButtonDown(BUTTON_X2);
        mouse.reset();
        verify(connection).sendMouseButtonUp(BUTTON_X1);
        verify(connection).sendMouseButtonUp(BUTTON_X2);
        advance(400);
        verifyNoMoreInteractions(connection);
    }

    @Test public void bRequestsTheOverlayOnceAndSendsNoGameInput() {
        buttons(B_FLAG);
        buttons(B_FLAG);
        advance(0);
        verify(exit).run();
        buttons(0);
        mouse.reset();
        advance(0);
        verifyNoMoreInteractions(exit, connection);
    }

    @Test public void rightStickMovesThePointerWhileLeftStickScrolls() {
        mouse.update((short) 0, 0,
                (short) 0, (short) 16384, (short) 16384, (short) 0);
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ZERO);
        verify(connection).sendMouseMove((short) 6, (short) 0);
        verify(connection).sendMouseHighResScroll((short) 9);
        mouse.reset();
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(50));
        verifyNoMoreInteractions(connection);
    }

    private void buttons(int buttons) {
        mouse.update((short) 0, buttons, (short) 0, (short) 0, (short) 0, (short) 0);
    }

    private void advance(long millis) {
        shadowOf(Looper.getMainLooper()).idleFor(Duration.ofMillis(millis));
    }
}

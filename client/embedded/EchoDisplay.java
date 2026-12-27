package com.nightshift.gaming;

import android.app.Activity;
import android.graphics.Point;
import android.graphics.Rect;
import android.os.Build;
import android.view.Display;
import android.view.View;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.widget.FrameLayout;
import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowInsetsCompat;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** Fullscreen display measurements and window policy shared by the two players. */
final class EchoDisplay {
    static final String USE_CUTOUT = "nightshift.useCameraCutout";

    private EchoDisplay() {}

    static Map<String, Object> measure(Activity activity) {
        Map<String, Object> info = new HashMap<>();
        View decor = activity.getWindow().getDecorView();
        Display display = decor.getDisplay();
        if (display == null) return info;

        Point full = new Point();
        display.getRealSize(full);
        Display.Mode mode = display.getMode();
        info.put("width", full.x);
        info.put("height", full.y);
        info.put("physicalWidth", mode.getPhysicalWidth());
        info.put("physicalHeight", mode.getPhysicalHeight());
        info.put("display", display.getDisplayId() + ":" + display.getName());
        info.put("rotation", display.getRotation());

        // Do not infer a cutout from visible status bars, the IME or letterboxing.
        if (Build.VERSION.SDK_INT < 28) {
            info.put("safeInsets", Arrays.asList(0, 0, 0, 0));
            info.put("cutouts", new ArrayList<>());
            return info;
        }
        android.view.DisplayCutout cutout;
        if (Build.VERSION.SDK_INT >= 29) {
            cutout = display.getCutout();
        } else {
            WindowInsets insets = decor.getRootWindowInsets();
            if (insets == null) return info;
            cutout = insets.getDisplayCutout();
        }
        if (Build.VERSION.SDK_INT >= 30) {
            android.view.WindowMetrics maximum = activity.getWindowManager().getMaximumWindowMetrics();
            Rect bounds = maximum.getBounds();
            info.put("width", bounds.width());
            info.put("height", bounds.height());
            if (cutout == null) cutout = maximum.getWindowInsets().getDisplayCutout();
        }
        List<List<Integer>> bounds = new ArrayList<>();
        int left = 0, top = 0, right = 0, bottom = 0;
        if (cutout != null) {
            left = cutout.getSafeInsetLeft();
            top = cutout.getSafeInsetTop();
            right = cutout.getSafeInsetRight();
            bottom = cutout.getSafeInsetBottom();
            for (Rect rect : cutout.getBoundingRects()) {
                bounds.add(Arrays.asList(rect.left, rect.top, rect.right, rect.bottom));
            }
            // Before Android 11 the API only permits drawing on the short edges.
            boolean landscape = ((Integer) info.get("width")) >= ((Integer) info.get("height"));
            if (Build.VERSION.SDK_INT < 30 && (landscape ? top != 0 || bottom != 0 : left != 0 || right != 0)) {
                info.put("cutoutUnsupported", true);
            }
        }
        info.put("safeInsets", Arrays.asList(left, top, right, bottom));
        info.put("cutouts", bounds);
        return info;
    }

    static void apply(Window window, boolean fullscreen, boolean useCutout, int originalMode) {
        if (Build.VERSION.SDK_INT < 28) return;
        WindowManager.LayoutParams params = window.getAttributes();
        int mode = fullscreen
            ? (useCutout
                ? (Build.VERSION.SDK_INT >= 30
                    ? WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
                    : WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES)
                : WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_NEVER)
            : originalMode;
        if (params.layoutInDisplayCutoutMode != mode) {
            params.layoutInDisplayCutoutMode = mode;
            window.setAttributes(params);
        }
    }

    /** The native virtual pad keeps its established layout inside the safe area. */
    static FrameLayout safeControls(FrameLayout root) {
        FrameLayout layer = new FrameLayout(root.getContext()) {
            @Override protected void onLayout(boolean changed, int left, int top, int right, int bottom) {
                super.onLayout(changed, left, top, right, bottom);
                WindowInsetsCompat insets = ViewCompat.getRootWindowInsets(this);
                if (insets == null) return;
                Insets safe = insets.getInsets(WindowInsetsCompat.Type.displayCutout());
                for (int i = 0; i < getChildCount(); i++) {
                    View control = getChildAt(i);
                    int minX = safe.left;
                    int minY = safe.top;
                    int maxX = Math.max(minX, getWidth() - safe.right - control.getWidth());
                    int maxY = Math.max(minY, getHeight() - safe.bottom - control.getHeight());
                    int x = Math.max(minX, Math.min(control.getLeft(), maxX));
                    int y = Math.max(minY, Math.min(control.getTop(), maxY));
                    if (x != control.getLeft() || y != control.getTop())
                        control.layout(x, y, x + control.getWidth(), y + control.getHeight());
                }
            }
        };
        ViewCompat.setOnApplyWindowInsetsListener(layer, (view, insets) -> {
            view.requestLayout();
            return insets;
        });
        root.addView(layer, new FrameLayout.LayoutParams(
            FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT));
        return layer;
    }
}

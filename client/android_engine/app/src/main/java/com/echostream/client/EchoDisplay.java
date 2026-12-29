package com.echostream.client;

import android.app.Activity;
import android.graphics.Point;
import android.graphics.Rect;
import android.hardware.display.DisplayManager;
import android.os.Handler;
import android.view.Gravity;
import android.os.Build;
import android.view.Display;
import android.view.View;
import android.view.Window;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.widget.FrameLayout;
import androidx.core.content.ContextCompat;
import androidx.core.graphics.Insets;
import androidx.core.util.Consumer;
import androidx.window.java.layout.WindowInfoTrackerCallbackAdapter;
import androidx.window.layout.DisplayFeature;
import androidx.window.layout.FoldingFeature;
import androidx.window.layout.WindowInfoTracker;
import androidx.window.layout.WindowLayoutInfo;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowInsetsCompat;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** Fullscreen display measurements and window policy shared by the two players. */
final class EchoDisplay {
    static final String USE_CUTOUT = "echostream.useCameraCutout";

    static final String FOLDED_CUTOUT = USE_CUTOUT + ".folded";
    static final String UNFOLDED_CUTOUT = USE_CUTOUT + ".unfolded";

    private EchoDisplay() {}

    static boolean isUnfolded(WindowLayoutInfo layout) {
        for (DisplayFeature feature : layout.getDisplayFeatures()) {
            if (feature instanceof FoldingFeature) return true;
        }
        return false;
    }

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
        info.put("edgeToEdgeCutoutFit", Build.VERSION.SDK_INT >= 30);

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

    static boolean supportsCutoutFit() {
        return Build.VERSION.SDK_INT >= 30;
    }

    /** Repositions the existing surface view without changing its buffer size. */
    static final class PlaybackPlacement implements View.OnAttachStateChangeListener,
            View.OnLayoutChangeListener, DisplayManager.DisplayListener {
        private final Activity activity;
        private final View video;
        private final View root;
        private final DisplayManager displays;
        private boolean includeCutout;
        private final WindowInfoTrackerCallbackAdapter foldTracker;
        private final Consumer<WindowLayoutInfo> foldListener;
        private final FrameLayout.LayoutParams original;
        private final Runnable place = this::apply;
        private double aspect;

        PlaybackPlacement(Activity activity, View video, double aspect, boolean includeCutout) {
            this.activity = activity;
            this.video = video;
            this.root = (View) video.getParent();
            this.aspect = aspect;
            this.includeCutout = includeCutout;
            this.original = new FrameLayout.LayoutParams((FrameLayout.LayoutParams) video.getLayoutParams());
            this.displays = activity.getSystemService(DisplayManager.class);
            boolean folded = activity.getIntent().getBooleanExtra(FOLDED_CUTOUT, includeCutout);
            boolean unfolded = activity.getIntent().getBooleanExtra(UNFOLDED_CUTOUT, includeCutout);
            foldTracker = folded == unfolded ? null : new WindowInfoTrackerCallbackAdapter(
                WindowInfoTracker.getOrCreate(activity));
            foldListener = layout -> {
                if (activity.isInMultiWindowMode()) return;
                boolean next = isUnfolded(layout) ? unfolded : folded;
                if (this.includeCutout == next) return;
                this.includeCutout = next;
                refresh();
            };
            root.addOnAttachStateChangeListener(this);
            if (root.isAttachedToWindow()) onViewAttachedToWindow(root);
        }

        void updateAspect(double value) {
            if (value <= 0 || aspect == value) return;
            aspect = value;
            refresh();
        }

        void refresh() {
            root.removeCallbacks(place);
            root.post(place);
        }

        void close() {
            root.removeOnAttachStateChangeListener(this);
            onViewDetachedFromWindow(root);
        }

        @Override public void onViewAttachedToWindow(View view) {
            root.addOnLayoutChangeListener(this);
            if (displays != null) displays.registerDisplayListener(this, new Handler(activity.getMainLooper()));
            if (foldTracker != null) foldTracker.addWindowLayoutInfoListener(
                activity, ContextCompat.getMainExecutor(activity), foldListener);
            refresh();
        }

        @Override public void onViewDetachedFromWindow(View view) {
            root.removeOnLayoutChangeListener(this);
            root.removeCallbacks(place);
            if (displays != null) displays.unregisterDisplayListener(this);
            if (foldTracker != null) foldTracker.removeWindowLayoutInfoListener(foldListener);
        }

        @Override public void onLayoutChange(View view, int l, int t, int r, int b,
                int oldL, int oldT, int oldR, int oldB) {
            if (r - l != oldR - oldL || b - t != oldB - oldT) refresh();
        }

        @Override public void onDisplayAdded(int id) { }
        @Override public void onDisplayRemoved(int id) { }
        @Override public void onDisplayChanged(int id) {
            Display display = root.getDisplay();
            if (display != null && display.getDisplayId() == id) refresh();
        }

        @SuppressWarnings("unchecked")
        private void apply() {
            int width = root.getWidth(), height = root.getHeight();
            if (width <= 0 || height <= 0) return;
            if (activity.isInMultiWindowMode()) {
                setBounds(original);
                return;
            }
            Map<String, Object> geometry = measure(activity);
            Object w = geometry.get("width"), h = geometry.get("height");
            if (!(w instanceof Integer) || !(h instanceof Integer)) return;
            int fullWidth = (int) w, fullHeight = (int) h;
            // In a temporarily constrained window the native fit already applies
            // to its own viewport. Never use physical coordinates in that window.
            if (Math.abs((double) width / height - (double) fullWidth / fullHeight) > .01) {
                setBounds(original);
                return;
            }
            List<Integer> insets = (List<Integer>) geometry.get("safeInsets");
            List<List<Integer>> bounds = (List<List<Integer>>) geometry.get("cutouts");
            if (insets == null || bounds == null) return;
            double[][] cutouts = new double[bounds.size()][];
            for (int i = 0; i < cutouts.length; i++) cutouts[i] = coordinates(bounds.get(i));
            double[] safe = coordinates(insets);
            double[] fullFit = EchoVideoFit.fit(fullWidth, fullHeight, aspect, safe, cutouts, true, false);
            double[] fit = EchoVideoFit.fit(fullWidth, fullHeight, aspect, safe, cutouts, includeCutout, false);
            if (Arrays.equals(fit, fullFit)) {
                setBounds(original);
                return;
            }
            double x = (double) width / fullWidth, y = (double) height / fullHeight;
            int left = (int) Math.ceil(fit[0] * x), top = (int) Math.ceil(fit[1] * y);
            int right = (int) Math.floor(fit[2] * x), bottom = (int) Math.floor(fit[3] * y);
            if (right <= left || bottom <= top) return;
            FrameLayout.LayoutParams placement = new FrameLayout.LayoutParams(
                right - left, bottom - top, Gravity.TOP | Gravity.LEFT);
            placement.leftMargin = left;
            placement.topMargin = top;
            setBounds(placement);
        }

        private static double[] coordinates(List<Integer> values) {
            return new double[] { values.get(0), values.get(1), values.get(2), values.get(3) };
        }

        private void setBounds(FrameLayout.LayoutParams placement) {
            FrameLayout.LayoutParams current = (FrameLayout.LayoutParams) video.getLayoutParams();
            if (current.width != placement.width || current.height != placement.height ||
                    current.gravity != placement.gravity || current.leftMargin != placement.leftMargin ||
                    current.topMargin != placement.topMargin || current.rightMargin != placement.rightMargin ||
                    current.bottomMargin != placement.bottomMargin) {
                video.setLayoutParams(new FrameLayout.LayoutParams(placement));
            }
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

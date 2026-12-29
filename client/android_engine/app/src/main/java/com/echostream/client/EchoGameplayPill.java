package com.echostream.client;

import android.animation.ValueAnimator;
import android.app.Activity;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Rect;
import android.graphics.drawable.GradientDrawable;
import android.hardware.input.InputManager;
import android.view.Gravity;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;
import android.view.WindowInsets;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import com.limelight.R;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;

import androidx.core.graphics.Insets;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;

/** Native controls layered over the existing player without replacing its surface. */
public final class EchoGameplayPill extends LinearLayout implements InputManager.InputDeviceListener {
    private final Activity activity;
    private final FrameLayout root;
    private final View video;
    private final InputManager input;
    private final Runnable keyboard, gamepad, releaseGamepad, minimise;
    public interface MouseMode { void set(int mode); }
    public interface GamepadState { boolean isEnabled(); }

    private final MouseMode setMouse;
    private final GamepadState gamepadEnabled;
    private final int cell, clearance, slop;
    private boolean physical, pointerDown, dragging, ready, closed, vertical;
    private final Runnable hide = () -> animate().alpha(0).setDuration(220)
        .withEndAction(() -> { if (!pointerDown) setVisibility(INVISIBLE); }).start();
    private final View.OnLayoutChangeListener reposition =
        (v, l, t, r, b, ol, ot, or, ob) -> place();
    private int mouseMode, animatedLength;
    private float startX, startY, dragX, dragY;
    private float userX = 1, userY = 1;
    private ValueAnimator resize;
    private boolean fits = true, pendingRebuild;
    private boolean captured;
    private int selection;
    private final Map<Long, KeyEvent> gameplayKeys = new HashMap<>();
    private final Set<Long> consumedKeys = new HashSet<>();
    private final Map<Integer, Integer> directions = new HashMap<>();
    private final ArrayList<KeyEvent> shortcut = new ArrayList<>(2);
    private final Runnable forwardShortcut = this::flushShortcut;
    private final Runnable toggleShortcut = this::completeShortcut;
    private KeyDispatch dispatch;
    private Runnable releaseAxes;
    private View hint;
    private int lastController = -1;
    private final Runnable hideHint = this::dismissHint;

    public interface KeyDispatch { boolean send(KeyEvent event); }

    public EchoGameplayPill(Activity activity, FrameLayout root, View video,
            MouseMode setMouse, Runnable keyboard, Runnable gamepad,
            Runnable releaseGamepad, GamepadState gamepadEnabled, Runnable minimise) {
        super(activity);
        this.activity = activity;
        this.root = root;
        this.video = video;
        this.setMouse = setMouse;
        this.keyboard = keyboard;
        this.gamepad = gamepad;
        this.releaseGamepad = releaseGamepad;
        this.gamepadEnabled = gamepadEnabled;
        this.minimise = minimise;
        input = (InputManager) activity.getSystemService(Context.INPUT_SERVICE);
        cell = dp(72);
        clearance = dp(4);
        slop = ViewConfiguration.get(activity).getScaledTouchSlop();
        GradientDrawable capsule = new GradientDrawable();
        capsule.setColor(0xff303030);
        capsule.setCornerRadius(cell / 2f);
        setBackground(capsule);
        setClipToOutline(true);
        setAlpha(0);
        setVisibility(INVISIBLE);
        setClickable(true);
        setElevation(dp(3));
        mouseMode = activity.getSharedPreferences("echo-gameplay", 0).getInt("touch-mode", 0);
        setMouse.set(engineMode());
        physical = hasController(input);
        if (physical) releaseGamepad.run();
        userX = activity.getSharedPreferences("echo-gameplay", 0).getFloat("pill-x", 1);
        userY = activity.getSharedPreferences("echo-gameplay", 0).getFloat("pill-y", 1);
        animatedLength = length();
        root.addView(this, new FrameLayout.LayoutParams(cell, cell, android.view.Gravity.TOP | android.view.Gravity.LEFT));
        root.addOnLayoutChangeListener(reposition);
        video.addOnLayoutChangeListener(reposition);
        if (input != null) input.registerInputDeviceListener(this, null);
        rebuild();
    }

    public static boolean hasController(InputManager input) {
        return EchoControllerNavigation.firstController(input) != null;
    }

    private int dp(int value) { return Math.round(value * getResources().getDisplayMetrics().density); }
    public boolean hasPhysicalController() { return physical; }

    private int count() { return physical ? 3 : 4; }
    private int engineMode() { return mouseMode == 0 ? 2 : mouseMode == 1 ? 1 : 4; }

    public void connected() {
        if (closed) return;
        ready = true;
        place();
        showHint();
    }

    @Override public WindowInsets onApplyWindowInsets(WindowInsets insets) {
        post(this::place);
        return super.onApplyWindowInsets(insets);
    }

    public boolean allowsAbsoluteGesture(MotionEvent event) {
        if (mouseMode != 1) return true;
        int[] location = new int[2];
        video.getLocationOnScreen(location);
        float x = event.getRawX() - location[0], y = event.getRawY() - location[1];
        return x >= 0 && y >= 0 && x < video.getWidth() && y < video.getHeight();
    }

    public void pictureInPictureChanged(boolean inPip) {
        if (closed) return;
        if (!inPip) {
            if (ready) showHint();
            return;
        }
        suspendController();
        pointerDown = dragging = false;
        removeCallbacks(hide);
        animate().cancel();
        setAlpha(0);
        setVisibility(INVISIBLE);
    }

    public void observeTouch(MotionEvent event) {
        if (!ready || closed || (android.os.Build.VERSION.SDK_INT >= 26 && activity.isInPictureInPictureMode())) return;
        int action = event.getActionMasked();
        pointerDown = action != MotionEvent.ACTION_UP && action != MotionEvent.ACTION_CANCEL;
        if (!pointerDown && pendingRebuild) resizeControls();
        if (fits) reveal();
    }

    private void reveal() {
        removeCallbacks(hide);
        animate().cancel();
        setVisibility(VISIBLE);
        animate().alpha(.5f).setDuration(140).start();
        if (!pointerDown && !captured) postDelayed(hide, 3000);
    }

    private boolean fullscreenReady() {
        return ready && !closed &&
            (android.os.Build.VERSION.SDK_INT < 26 || !activity.isInPictureInPictureMode());
    }

    private static long keyId(KeyEvent event) {
        return ((long) event.getDeviceId() << 32) | event.getKeyCode();
    }

    public boolean controllerKey(KeyEvent event, KeyDispatch dispatch, Runnable releaseAxes) {
        InputDevice device = event.getDevice();
        if (device == null || device.isVirtual() ||
                !EchoControllerNavigation.controller(event.getSource())) return false;
        long id = keyId(event);
        boolean down = event.getAction() == KeyEvent.ACTION_DOWN;
        if (consumedKeys.contains(id)) {
            if (!down) consumedKeys.remove(id);
            return true;
        }
        if (!fullscreenReady()) return false;
        lastController = event.getDeviceId();
        this.dispatch = dispatch;
        this.releaseAxes = releaseAxes;
        int key = event.getKeyCode();
        int menuKey = faceButtonForMenu(device, key);
        if (menuKey == KeyEvent.KEYCODE_BUTTON_B && down && event.getRepeatCount() == 0 &&
                keyboardVisible(ViewCompat.getRootWindowInsets(root))) {
            WindowCompat.getInsetsController(activity.getWindow(), root)
                .hide(WindowInsetsCompat.Type.ime());
            consumedKeys.add(id);
            return true;
        }

        if (isShortcutKey(key)) {
            boolean pending = shortcut.stream().anyMatch(held -> keyId(held) == id);
            if (pending) {
                if (down) return true;
                flushShortcut();
                if (consumedKeys.remove(id)) return true;
            } else if (down && event.getRepeatCount() == 0 &&
                       (!captured || !gameplayKeys.containsKey(id))) {
                if (!shortcut.isEmpty()) {
                    KeyEvent first = shortcut.get(0);
                    if (shortcut.size() == 1 && first.getDeviceId() == lastController &&
                            isMenu(first.getKeyCode()) != isMenu(key)) {
                        shortcut.add(event);
                        removeCallbacks(forwardShortcut);
                        postDelayed(toggleShortcut, 320);
                        return true;
                    }
                    flushShortcut();
                }
                boolean chordAlreadyDown = consumedKeys.stream().anyMatch(held ->
                    (int) (held >> 32) == lastController && isShortcutKey((int) (long) held));
                if (!chordAlreadyDown) {
                    shortcut.add(event);
                    postDelayed(forwardShortcut, 140);
                    return true;
                }
                consumedKeys.add(id);
                return true;
            }
        }
        if (!captured) return sendGameplayKey(event);
        if (down) {
            consumedKeys.add(id);
            switch (menuKey) {
                case KeyEvent.KEYCODE_BUTTON_B: setCaptured(false); break;
                case KeyEvent.KEYCODE_DPAD_UP:
                case KeyEvent.KEYCODE_DPAD_LEFT: moveSelection(-1); break;
                case KeyEvent.KEYCODE_DPAD_DOWN:
                case KeyEvent.KEYCODE_DPAD_RIGHT: moveSelection(1); break;
                case KeyEvent.KEYCODE_BUTTON_A:
                case KeyEvent.KEYCODE_DPAD_CENTER:
                    if (fits && getChildCount() > 0) getChildAt(selection).performClick();
                    break;
                default: break;
            }
        }
        return true;
    }

    private int faceButtonForMenu(InputDevice device, int key) {
        if (key != KeyEvent.KEYCODE_BUTTON_A && key != KeyEvent.KEYCODE_BUTTON_B) return key;
        String layout = activity.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .getString("flutter.echo.controllerLayout", "auto");
        boolean switchLayout = "nintendo".equals(layout) ||
                ("auto".equals(layout) && "nintendo".equals(EchoControllerNavigation.family(device)));
        if (!switchLayout) return key;
        return key == KeyEvent.KEYCODE_BUTTON_A ? KeyEvent.KEYCODE_BUTTON_B : KeyEvent.KEYCODE_BUTTON_A;
    }

    private static boolean keyboardVisible(WindowInsetsCompat insets) {
        return insets != null && insets.isVisible(WindowInsetsCompat.Type.ime());
    }

    private static boolean isMenu(int key) {
        return key == KeyEvent.KEYCODE_BUTTON_START || key == KeyEvent.KEYCODE_MENU;
    }

    private static boolean isShortcutKey(int key) {
        return isMenu(key) || key == KeyEvent.KEYCODE_BUTTON_SELECT || key == KeyEvent.KEYCODE_BACK;
    }

    private boolean sendGameplayKey(KeyEvent event) {
        if (event.getAction() == KeyEvent.ACTION_DOWN)
            gameplayKeys.putIfAbsent(keyId(event), event);
        else gameplayKeys.remove(keyId(event));
        // Activity dispatch is already the final destination for these events.
        dispatch.send(event);
        return true;
    }

    private void flushShortcut() {
        removeCallbacks(forwardShortcut);
        removeCallbacks(toggleShortcut);
        if (captured) {
            for (KeyEvent key : shortcut) consumedKeys.add(keyId(key));
        } else {
            for (KeyEvent key : shortcut) sendGameplayKey(key);
        }
        shortcut.clear();
    }

    private void completeShortcut() {
        if (!fullscreenReady() || (!captured && !fits)) {
            flushShortcut();
            return;
        }
        for (KeyEvent key : shortcut) consumedKeys.add(keyId(key));
        shortcut.clear();
        setCaptured(!captured);
    }

    public boolean controllerMotion(MotionEvent event) {
        if (!fullscreenReady() || event.getActionMasked() != MotionEvent.ACTION_MOVE ||
                event.getDevice() == null || event.getDevice().isVirtual() ||
                !EchoControllerNavigation.controller(event.getSource())) return false;
        int id = event.getDeviceId();
        lastController = id;
        float x = event.getAxisValue(MotionEvent.AXIS_HAT_X);
        float y = event.getAxisValue(MotionEvent.AXIS_HAT_Y);
        if (x == 0 && y == 0) {
            x = event.getAxisValue(MotionEvent.AXIS_X);
            y = event.getAxisValue(MotionEvent.AXIS_Y);
        }
        int previous = directions.getOrDefault(id, 0);
        float axis = Math.abs(x) > Math.abs(y) ? x : y;
        int next = Math.abs(axis) >= (previous == 0 ? .56f : .35f) ? (axis < 0 ? -1 : 1) : 0;
        directions.put(id, next);
        if (captured && next != 0 && next != previous) moveSelection(next);
        return captured;
    }

    private void releaseGameplayKeys() {
        for (KeyEvent held : gameplayKeys.values()) {
            consumedKeys.add(keyId(held));
            dispatch.send(KeyEvent.changeAction(held, KeyEvent.ACTION_UP));
        }
        gameplayKeys.clear();
    }

    public void suspendController() {
        removeCallbacks(forwardShortcut);
        removeCallbacks(toggleShortcut);
        for (KeyEvent key : shortcut) consumedKeys.add(keyId(key));
        shortcut.clear();
        releaseGameplayKeys();
        setCaptured(false);
        dismissHint();
    }

    private void setCaptured(boolean enabled) {
        if (captured == enabled) return;
        captured = enabled;
        if (enabled) {
            releaseGameplayKeys();
            releaseAxes.run();
            dismissHint();
            selection = getChildCount() - 1;
            reveal();
        } else {
            removeCallbacks(hide);
            hide.run();
        }
        for (int i = 0; i < getChildCount(); i++) getChildAt(i).invalidate();
    }

    private void moveSelection(int delta) {
        if (getChildCount() == 0) return;
        getChildAt(selection).invalidate();
        selection = (selection + delta + getChildCount()) % getChildCount();
        getChildAt(selection).invalidate();
    }

    private void showHint() {
        dismissHint();
        InputDevice device = input == null ? null : input.getInputDevice(lastController);
        if (device == null) device = EchoControllerNavigation.firstController(input);
        if (device == null) return;
        String family = EchoControllerNavigation.family(device);
        boolean dualSense = device.getName().toLowerCase(java.util.Locale.ROOT).contains("dualsense");
        LinearLayout card = new LinearLayout(getContext());
        card.setGravity(Gravity.CENTER);
        card.setPadding(dp(14), dp(8), dp(14), dp(8));
        card.setElevation(dp(5));
        GradientDrawable glass = new GradientDrawable();
        glass.setColor(0xdc181d26);
        glass.setCornerRadius(dp(16));
        glass.setStroke(dp(1), 0x55d3e0f5);
        card.setBackground(glass);
        TextView hold = hintText("Hold");
        card.addView(hold);
        LinearLayout.LayoutParams icons = new LinearLayout.LayoutParams(dp(52), dp(20));
        icons.leftMargin = icons.rightMargin = dp(6);
        card.addView(shortcutGlyphs(family, dualSense), icons);
        card.addView(hintText("for player controls"));
        String buttons = "nintendo".equals(family) ? "Minus and Plus" :
            "playStation".equals(family) ? (dualSense ? "Create and Options" : "Share and Options") :
                "View and Menu";
        card.setContentDescription("Hold " + buttons + " for player controls");
        card.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_YES);
        for (int i = 0; i < card.getChildCount(); i++)
            card.getChildAt(i).setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);
        FrameLayout.LayoutParams position = new FrameLayout.LayoutParams(
            LayoutParams.WRAP_CONTENT, LayoutParams.WRAP_CONTENT, Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
        WindowInsetsCompat insets = ViewCompat.getRootWindowInsets(root);
        position.bottomMargin = dp(20) + (insets == null ? 0 : insets.getInsets(
            WindowInsetsCompat.Type.systemBars() | WindowInsetsCompat.Type.displayCutout()).bottom);
        hint = card;
        root.addView(card, position);
        card.setAlpha(0);
        card.animate().alpha(1).setDuration(180).start();
        postDelayed(hideHint, 3000);
    }

    private TextView hintText(String label) {
        TextView text = new TextView(getContext());
        text.setText(label);
        text.setTextColor(Color.WHITE);
        text.setTextSize(14);
        return text;
    }

    private void dismissHint() {
        removeCallbacks(hideHint);
        View card = hint;
        if (card == null) return;
        hint = null;
        card.animate().alpha(0).setDuration(180).withEndAction(() -> root.removeView(card)).start();
    }

    private LinearLayout shortcutGlyphs(String family, boolean dualSense) {
        int view = R.drawable.echo_prompt_xbox_view;
        int menu = R.drawable.echo_prompt_xbox_menu;
        if ("nintendo".equals(family)) {
            view = R.drawable.echo_prompt_switch_view;
            menu = R.drawable.echo_prompt_switch_menu;
        } else if ("playStation".equals(family)) {
            view = dualSense ? R.drawable.echo_prompt_ps_view : R.drawable.echo_prompt_ps4_view;
            menu = dualSense ? R.drawable.echo_prompt_ps_menu : R.drawable.echo_prompt_ps4_menu;
        }

        LinearLayout row = new LinearLayout(getContext());
        row.setGravity(Gravity.CENTER);
        row.addView(hintGlyph(view), new LinearLayout.LayoutParams(dp(16), dp(16)));
        TextView plus = hintText("+");
        plus.setGravity(Gravity.CENTER);
        row.addView(plus, new LinearLayout.LayoutParams(dp(20), dp(20)));
        row.addView(hintGlyph(menu), new LinearLayout.LayoutParams(dp(16), dp(16)));
        return row;
    }

    private ImageView hintGlyph(int icon) {
        ImageView view = new ImageView(getContext());
        view.setScaleType(ImageView.ScaleType.FIT_CENTER);
        view.setImageResource(icon);
        return view;
    }

    private void rebuild() {
        removeAllViews();
        addControl(mouseMode, new String[]{"Touchpad", "Touchscreen", "Touch mouse disabled"}[mouseMode], () -> {
            mouseMode = (mouseMode + 1) % 3;
            activity.getSharedPreferences("echo-gameplay", 0).edit().putInt("touch-mode", mouseMode).apply();
            setMouse.set(engineMode());
            rebuild();
        });
        addControl(3, "Keyboard", keyboard);
        if (!physical) addControl(gamepadEnabled.isEnabled() ? 5 : 4, "Virtual gamepad", () -> {
            gamepad.run();
            rebuild();
        });
        if (minimise != null) addControl(6, "Minimise", minimise);
        selection = Math.min(selection, getChildCount() - 1);
    }

    private void addControl(int icon, String label, Runnable click) {
        View button = new IconView(getContext(), icon);
        button.setContentDescription(label);
        button.setFocusable(false);
        button.setOnClickListener(v -> click.run());
        addView(button, new LinearLayout.LayoutParams(cell, cell));
    }

    @Override public boolean onInterceptTouchEvent(MotionEvent event) {
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                startX = event.getRawX(); startY = event.getRawY();
                dragX = getTranslationX(); dragY = getTranslationY();
                dragging = false;
                return false;
            case MotionEvent.ACTION_MOVE:
                dragging |= Math.hypot(event.getRawX() - startX, event.getRawY() - startY) >= slop;
                return dragging;
            default: return dragging;
        }
    }

    @Override public boolean onTouchEvent(MotionEvent event) {
        if (dragging && event.getActionMasked() == MotionEvent.ACTION_MOVE) {
            int width = Math.max(1, root.getWidth() - getWidth());
            int height = Math.max(1, root.getHeight() - getHeight());
            userX = Math.max(0, Math.min(1, (dragX + event.getRawX() - startX) / width));
            userY = Math.max(0, Math.min(1, (dragY + event.getRawY() - startY) / height));
            place();
        }
        if (event.getActionMasked() == MotionEvent.ACTION_UP ||
            event.getActionMasked() == MotionEvent.ACTION_CANCEL) {
            if (dragging && event.getActionMasked() == MotionEvent.ACTION_UP)
                activity.getSharedPreferences("echo-gameplay", 0).edit()
                    .putFloat("pill-x", userX).putFloat("pill-y", userY).apply();
            dragging = false;
        }
        return true;
    }

    private void controllerChanged() {
        if (closed) return;
        boolean connected = hasController(input);
        if (connected == physical) return;
        physical = connected;
        if (physical) releaseGamepad.run();
        else suspendController();
        if (pointerDown) pendingRebuild = true;
        else resizeControls();
    }

    private void resizeControls() {
        pendingRebuild = false;
        rebuild();
        if (getVisibility() != VISIBLE) {
            if (resize != null) resize.cancel();
            animatedLength = length();
            place();
            return;
        }
        if (resize != null) resize.cancel();
        resize = ValueAnimator.ofInt(animatedLength, length());
        resize.setDuration(180);
        resize.addUpdateListener(animation -> {
            animatedLength = (Integer) animation.getAnimatedValue();
            place();
        });
        resize.start();
    }

    private int length() { return cell * (count() - (minimise == null ? 1 : 0)); }
    @Override public void onInputDeviceAdded(int id) { controllerChanged(); }
    @Override public void onInputDeviceChanged(int id) { controllerChanged(); }
    @Override public void onInputDeviceRemoved(int id) {
        if (lastController == id || shortcut.stream().anyMatch(key -> key.getDeviceId() == id))
            suspendController();
        gameplayKeys.keySet().removeIf(key -> (int) (key >> 32) == id);
        consumedKeys.removeIf(key -> (int) (key >> 32) == id);
        directions.remove(id);
        controllerChanged();
    }

    private static int clamp(int n, int min, int max) { return Math.max(min, Math.min(max, n)); }

    private void place() {
        if (closed || root.getWidth() == 0 || video.getWidth() == 0) return;
        WindowInsetsCompat insets = ViewCompat.getRootWindowInsets(root);
        Insets bars = insets == null ? Insets.NONE : insets.getInsets(WindowInsetsCompat.Type.systemBars() |
            WindowInsetsCompat.Type.displayCutout() | WindowInsetsCompat.Type.ime());
        Rect safe = new Rect(bars.left, bars.top, root.getWidth() - bars.right, root.getHeight() - bars.bottom);
        int[] origin = new int[2], image = new int[2];
        root.getLocationInWindow(origin);
        video.getLocationInWindow(image);
        Rect rendered = new Rect(image[0] - origin[0], image[1] - origin[1],
                image[0] - origin[0] + video.getWidth(), image[1] - origin[1] + video.getHeight());
        Rect[] bands = {
            new Rect(rendered.right, safe.top, safe.right, safe.bottom),
            new Rect(safe.left, rendered.bottom, safe.right, safe.bottom),
            new Rect(safe.left, safe.top, rendered.left, safe.bottom),
            new Rect(safe.left, safe.top, safe.right, rendered.top),
        };
        Rect selected = null;
        double nearest = Double.POSITIVE_INFINITY;
        for (int i = 0; i < bands.length; i++) {
            boolean v = i % 2 == 0;
            Rect band = bands[i];
            if (!band.intersect(safe)) continue;
            if (band.width() < (v ? cell : length()) + 2 * clearance ||
                band.height() < (v ? length() : cell) + 2 * clearance) continue;
            int w = v ? cell : length(), h = v ? length() : cell;
            int x = clamp(Math.round(userX * (root.getWidth() - w)),
                band.left + clearance, band.right - w - clearance);
            int y = clamp(Math.round(userY * (root.getHeight() - h)),
                band.top + clearance, band.bottom - h - clearance);
            double distance = Math.hypot(x - userX * (root.getWidth() - w),
                y - userY * (root.getHeight() - h));
            if (distance < nearest) { nearest = distance; selected = band; vertical = v; }
        }
        if (selected == null) {
            selected = safe;
            vertical = safe.width() < length() + 2 * clearance;
        }
        boolean wasFitting = fits;
        fits = selected.width() >= (vertical ? cell : length()) + 2 * clearance &&
            selected.height() >= (vertical ? length() : cell) + 2 * clearance;
        if (!fits) {
            if (!keyboardVisible(insets)) setCaptured(false);
            animate().cancel();
            removeCallbacks(hide);
            setAlpha(0);
            setVisibility(INVISIBLE);
            return;
        }
        if (!wasFitting && captured) reveal();
        selected.inset(clearance, clearance);
        int availableLength = vertical ? selected.height() : selected.width();
        int visibleLength = Math.min(animatedLength, availableLength);
        int width = vertical ? cell : visibleLength, height = vertical ? visibleLength : cell;
        int left = clamp(Math.round(userX * (root.getWidth() - width)), selected.left, selected.right - width);
        int top = clamp(Math.round(userY * (root.getHeight() - height)), selected.top, selected.bottom - height);
        setOrientation(vertical ? VERTICAL : HORIZONTAL);
        FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) getLayoutParams();
        if (lp.width != width || lp.height != height) { lp.width = width; lp.height = height; setLayoutParams(lp); }
        setTranslationX(left);
        setTranslationY(top);
    }

    public void close() {
        if (closed) return;
        suspendController();
        closed = true;
        removeCallbacks(hide);
        animate().cancel();
        if (resize != null) resize.cancel();
        if (input != null) input.unregisterInputDeviceListener(this);
        root.removeOnLayoutChangeListener(reposition);
        video.removeOnLayoutChangeListener(reposition);
        releaseGamepad.run();
        root.removeView(this);
    }

    private final class IconView extends View {
        private final Paint pen = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final int icon;
        IconView(Context context, int icon) { super(context); this.icon = icon; }
        @Override protected void onDraw(Canvas canvas) {
            float size = dp(36) / 24f;
            canvas.save();
            canvas.translate((getWidth() - 24 * size) / 2, (getHeight() - 24 * size) / 2);
            canvas.scale(size, size);
            pen.setColor(Color.WHITE);
            pen.setStyle(Paint.Style.STROKE);
            pen.setStrokeWidth(1.6f);
            pen.setStrokeCap(Paint.Cap.ROUND);
            pen.setStrokeJoin(Paint.Join.ROUND);
            switch (icon) {
                case 0:
                    canvas.drawRoundRect(3, 4, 21, 20, 2, 2, pen);
                    canvas.drawLine(3, 15, 21, 15, pen); canvas.drawLine(12, 15, 12, 20, pen);
                    break;
                case 1:
                    path(canvas, 7, 21, 3, 14, 4, 12, 8, 15, 8, 4, 10, 2, 12, 4, 12, 10,
                        17, 10, 20, 13, 19, 19, 17, 22, 7, 21);
                    break;
                case 2:
                    canvas.drawRoundRect(6, 3, 18, 21, 6, 6, pen);
                    canvas.drawLine(12, 4, 12, 9, pen); canvas.drawLine(3, 3, 21, 21, pen);
                    break;
                case 3:
                    canvas.drawRoundRect(2, 5, 22, 19, 2, 2, pen);
                    for (int y : new int[]{9, 12}) for (int x = 6; x <= 18; x += 4)
                        canvas.drawLine(x, y, x + 1, y, pen);
                    canvas.drawLine(7, 15, 17, 15, pen);
                    break;
                case 4: case 5:
                    path(canvas, 6, 7, 18, 7, 21, 10, 22, 17, 19, 19, 15, 15, 9, 15,
                        5, 19, 2, 17, 3, 10, 6, 7);
                    canvas.drawLine(6, 11, 10, 11, pen); canvas.drawLine(8, 9, 8, 13, pen);
                    canvas.drawCircle(16, 11, 1, pen);
                    if (icon == 5) canvas.drawCircle(12, 11, 1, pen);
                    break;
                default:
                    path(canvas, 3, 8, 8, 8, 8, 3); path(canvas, 21, 8, 16, 8, 16, 3);
                    path(canvas, 3, 16, 8, 16, 8, 21); path(canvas, 21, 16, 16, 16, 16, 21);
            }
            canvas.restore();
            if (captured && getChildAt(selection) == this) {
                float inset = dp(3);
                pen.setStrokeWidth(dp(2));
                canvas.drawRoundRect(inset, inset, getWidth() - inset, getHeight() - inset,
                    getWidth() / 2f, getHeight() / 2f, pen);
            }
        }
        private void path(Canvas canvas, float... vertices) {
            Path path = new Path();
            path.moveTo(vertices[0], vertices[1]);
            for (int i = 2; i < vertices.length; i += 2) path.lineTo(vertices[i], vertices[i + 1]);
            canvas.drawPath(path, pen);
        }
    }
}

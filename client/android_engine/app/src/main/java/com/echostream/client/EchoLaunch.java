package com.echostream.client;

import android.app.Activity;
import android.app.ActivityManager;
import android.content.Context;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.os.Build;
import android.view.View;
import android.view.ViewGroup;
import android.graphics.Color;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.SweepGradient;
import android.graphics.Matrix;
import android.os.SystemClock;
import android.graphics.drawable.ColorDrawable;
import androidx.core.view.OneShotPreDrawListener;
import androidx.core.view.WindowCompat;
import androidx.core.view.WindowInsetsCompat;
import androidx.core.view.WindowInsetsControllerCompat;
import android.view.animation.AccelerateDecelerateInterpolator;
import android.widget.ImageView;
import java.io.File;
import java.io.IOException;
import android.os.Handler;
import android.os.Looper;
import java.lang.ref.WeakReference;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import com.limelight.Game;
import io.flutter.plugin.common.EventChannel;
import io.flutter.plugin.common.MethodChannel;

/** Reports one startup outcome from the native activities to the Flutter launcher. */
public final class EchoLaunch {
    public static final String RESUME_ONLY = "com.echostream.client.RESUME_ONLY";
    public static final String HOST_RESUME = "com.echostream.client.HOST_RESUME";
    private static final String RETURN_TO_DETAIL = "com.echostream.client.RETURN_TO_DETAIL";
    private static final String EXTRA = "com.echostream.client.LAUNCH_ATTEMPT";
    private static final String ARTWORK = "com.echostream.client.LAUNCH_ARTWORK";
    private static final String CINEMATIC = "com.echostream.client.CINEMATIC_LAUNCH";
    private static final String REDUCED_MOTION = "com.echostream.client.REDUCED_MOTION";
    private static final Handler MAIN = new Handler(Looper.getMainLooper());
    private static String pendingId;
    private static MethodChannel.Result pending;
    private static Activity owner;

    private static final Set<EventChannel.EventSink> PLAYBACK_LISTENERS = new HashSet<>();
    private static WeakReference<Activity> player = new WeakReference<>(null);

    private static Map<String, Object> playbackState() {
        Activity active = player.get();
        if (active == null || active.isFinishing() || active.isDestroyed()) return null;
        Intent session = active.getIntent();
        String host = session.getStringExtra(Game.EXTRA_PC_UUID);
        int id = session.getIntExtra(Game.EXTRA_APP_ID, 0);
        String uuid = session.getStringExtra(Game.EXTRA_APP_UUID);
        if (host == null || (id <= 0 && (uuid == null || uuid.isEmpty()))) return null;
        Map<String, Object> result = new HashMap<>();
        result.put("hostUuid", host);
        result.put("appId", id);
        result.put("appUuid", uuid);
        return result;
    }

    static void addPlaybackListener(EventChannel.EventSink listener) {
        PLAYBACK_LISTENERS.add(listener);
        listener.success(playbackState());
    }

    static void removePlaybackListener(EventChannel.EventSink listener) {
        PLAYBACK_LISTENERS.remove(listener);
    }

    private static void publishPlaybackState() {
        Map<String, Object> state = playbackState();
        for (EventChannel.EventSink listener : PLAYBACK_LISTENERS) listener.success(state);
    }

    public static void playbackStarted(Activity activity) {
        if (!isManaged(activity)) return;
        MAIN.post(() -> {
            if (activity.isFinishing() || activity.isDestroyed()) return;
            player = new WeakReference<>(activity);
            publishPlaybackState();
        });
    }

    public static void playbackEnded(Activity activity) {
        MAIN.post(() -> {
            if (player.get() == activity) {
                player.clear();
                publishPlaybackState();
            }
        });
    }

    static boolean resume(Activity caller, String host, Integer id, String uuid,
                          boolean checkOnly, boolean seamlessHandoff) {
        Activity active = player.get();
        Map<String, Object> session = playbackState();
        if (active == null || session == null || host == null || !host.equals(session.get("hostUuid")))
            return false;
        String activeUuid = (String) session.get("appUuid");
        boolean sameGame = uuid != null && !uuid.isEmpty() && activeUuid != null &&
            !activeUuid.isEmpty() ? uuid.equals(activeUuid) : id != null && id > 0 &&
            id.equals(session.get("appId"));
        if (!sameGame) return false;

        // Bring forward the task already holding this player. Never dispatch another launch.
        ActivityManager manager = (ActivityManager) caller.getSystemService(Context.ACTIVITY_SERVICE);
        if (manager == null) return false;
        for (ActivityManager.AppTask task : manager.getAppTasks()) {
            ActivityManager.RecentTaskInfo info = task.getTaskInfo();
            if ((Build.VERSION.SDK_INT >= 29 ? info.taskId : info.id) == active.getTaskId() && active.getComponentName().equals(info.topActivity)) {
                if (!checkOnly) {
                    if (seamlessHandoff) active.getIntent().putExtra(RETURN_TO_DETAIL, true);
                    task.moveToFront();
                    if (seamlessHandoff) caller.overridePendingTransition(0, 0);
                }
                return true;
            }
        }
        return false;
    }

    private EchoLaunch() {}

    // EchoActivity's method channel runs on the main thread.
    public static boolean begin(Activity activity, Intent intent, MethodChannel.Result result) {
        if (pending != null) {
            result.error("launch_busy", "A game is already connecting.", null);
            return false;
        }
        pendingId = UUID.randomUUID().toString();
        pending = result;
        owner = activity;
        intent.putExtra(EXTRA, pendingId);
        return true;
    }

    public static boolean isManaged(Activity activity) {
        return activity.getIntent().hasExtra(EXTRA);
    }

    public static boolean isCinematic(Intent intent) {
        return intent.getBooleanExtra(CINEMATIC, false);
    }

    public static void coverWindow(Activity activity) {
        if (!isCinematic(activity.getIntent())) return;
        activity.getWindow().setBackgroundDrawable(new ColorDrawable(Color.BLACK));
        WindowInsetsControllerCompat bars = WindowCompat.getInsetsController(
            activity.getWindow(), activity.getWindow().getDecorView());
        bars.setSystemBarsBehavior(WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE);
        bars.hide(WindowInsetsCompat.Type.systemBars());
    }

    public static void applyEnglish(Activity activity) {
        android.content.res.Configuration config =
            new android.content.res.Configuration(activity.getResources().getConfiguration());
        config.setLocale(java.util.Locale.ENGLISH);
        activity.getResources().updateConfiguration(config, activity.getResources().getDisplayMetrics());
    }

    public static boolean usesCameraCutout(Activity activity) {
        return isManaged(activity) && activity.getIntent().getBooleanExtra(EchoDisplay.USE_CUTOUT, false);
    }

    public static void applyPlaybackCutout(Activity activity, boolean fullscreen) {
        if (!isManaged(activity)) return;
        boolean includeWindowCutout = fullscreen &&
            (usesCameraCutout(activity) || EchoDisplay.supportsCutoutFit());
        EchoDisplay.apply(activity.getWindow(), fullscreen, includeWindowCutout,
            android.view.WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_DEFAULT);
        if (includeWindowCutout) {
            WindowCompat.setDecorFitsSystemWindows(activity.getWindow(), false);
            activity.getWindow().setBackgroundDrawable(new ColorDrawable(Color.BLACK));
        }
    }

    public static final class PlaybackViewport {
        private final EchoDisplay.PlaybackPlacement placement;
        private final com.limelight.ui.StreamContainer video;
        private double aspect;

        private PlaybackViewport(Activity activity, com.limelight.ui.StreamContainer video, double aspect) {
            this.video = video;
            this.aspect = aspect;
            this.placement = new EchoDisplay.PlaybackPlacement(activity, video, aspect,
                usesCameraCutout(activity));
        }

        public void formatChanged(int width, int height) {
            if (width <= 0 || height <= 0) return;
            double next = (double) width / height;
            if (aspect == next) return;
            aspect = next;
            video.setDesiredAspectRatio(aspect);
            placement.updateAspect(aspect);
        }

        public void refresh() { placement.refresh(); }
        public void close() { placement.close(); }
    }

    public static PlaybackViewport playbackViewport(Activity activity, boolean fullscreen,
            com.limelight.ui.StreamContainer stream, double aspect) {
        if (!fullscreen || !isManaged(activity) || !EchoDisplay.supportsCutoutFit()) return null;
        return new PlaybackViewport(activity, stream, aspect);
    }

    public static android.widget.FrameLayout virtualControlParent(Activity activity,
            android.widget.FrameLayout root) {
        return isManaged(activity) && (usesCameraCutout(activity) || EchoDisplay.supportsCutoutFit())
            ? EchoDisplay.safeControls(root) : root;
    }

    public static void inherit(Activity from, Intent to) {
        String id = from.getIntent().getStringExtra(EXTRA);
        if (id == null) return;
        to.putExtra(EXTRA, id);
        to.putExtra(RESUME_ONLY, from.getIntent().getBooleanExtra(RESUME_ONLY, false));
        to.putExtra(EchoDisplay.USE_CUTOUT, usesCameraCutout(from));
        for (String key : new String[] { EchoDisplay.FOLDED_CUTOUT, EchoDisplay.UNFOLDED_CUTOUT }) {
            if (from.getIntent().hasExtra(key))
                to.putExtra(key, from.getIntent().getBooleanExtra(key, false));
        }
        to.putExtra(CINEMATIC, isCinematic(from.getIntent()));
        to.putExtra(HOST_RESUME, from.getIntent().getBooleanExtra(HOST_RESUME, false));
        to.putExtra(ARTWORK, from.getIntent().getStringExtra(ARTWORK));
        to.putExtra(REDUCED_MOTION, from.getIntent().getBooleanExtra(REDUCED_MOTION, false));
    }

    public static void attachArtwork(Activity activity, Intent intent, String path, boolean reduceMotion, boolean cinematic) {
        intent.putExtra(REDUCED_MOTION, reduceMotion);
        intent.putExtra(CINEMATIC, cinematic);
        if (path == null) return;
        try {
            File root = new File(activity.getFilesDir(), "echo-catalog-v1").getCanonicalFile();
            File file = new File(path).getCanonicalFile();
            if (root.equals(file.getParentFile()) && file.getName().startsWith("art-") &&
                file.isFile() && file.length() <= 10 * 1024 * 1024) {
                intent.putExtra(ARTWORK, file.getPath());
            }
        } catch (IOException ignored) {
            // The cache may be cleared between selecting and launching the game.
        }
    }

    /** A window-level overlay on top of the existing Artemis rendering surface. */
    public static final class PlaybackArtwork {
        private final Activity activity;
        private final ImageView overlay;
        private final long duration;
        private final boolean cinematic;
        private final boolean hostResume;
        private final ResumeLight resumeLight;
        private Bitmap artworkBitmap;
        private boolean presented;
        private boolean revealed;
        private boolean closing;
        private boolean disposed;

        private PlaybackArtwork(Activity activity, ViewGroup content) {
            this.activity = activity;
            cinematic = isCinematic(activity.getIntent());
            hostResume = activity.getIntent().getBooleanExtra(HOST_RESUME, false);
            duration = activity.getIntent().getBooleanExtra(REDUCED_MOTION, false) ||
                (Build.VERSION.SDK_INT >= 26 && !android.animation.ValueAnimator.areAnimatorsEnabled()) ? 0 : 500;
            overlay = new ImageView(activity);
            overlay.setScaleType(ImageView.ScaleType.CENTER_CROP);
            overlay.setBackgroundColor(cinematic ? Color.BLACK : 0xff101726);
            overlay.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            overlay.setFocusable(false);
            overlay.setClickable(cinematic);
            content.addView(overlay, new ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
            resumeLight = hostResume ? new ResumeLight(activity, duration != 0) : null;
            if (resumeLight != null) {
                content.addView(resumeLight, new ViewGroup.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
            }
        }

        public static PlaybackArtwork show(Activity activity) {
            if (!isManaged(activity) || Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return null;
            ViewGroup content = activity.findViewById(android.R.id.content);
            if (content == null) return null;
            PlaybackArtwork artwork = new PlaybackArtwork(activity, content);
            String path = activity.getIntent().getStringExtra(ARTWORK);
            if (path != null) artwork.load(path);
            return artwork;
        }

        private void load(String path) {
            new Thread(() -> {
                BitmapFactory.Options options = new BitmapFactory.Options();
                options.inJustDecodeBounds = true;
                BitmapFactory.decodeFile(path, options);
                if (options.outWidth <= 0 || options.outHeight <= 0 ||
                    options.outWidth > 8192 || options.outHeight > 8192) return;
                options.inJustDecodeBounds = false;
                options.inSampleSize = 1;
                while (Math.max(options.outWidth, options.outHeight) / options.inSampleSize > 1920) {
                    options.inSampleSize *= 2;
                }
                Bitmap bitmap = BitmapFactory.decodeFile(path, options);
                if (bitmap != null) MAIN.post(() -> {
                    if (disposed) bitmap.recycle();
                    else {
                        artworkBitmap = bitmap;
                        if (!cinematic || closing) overlay.setImageBitmap(bitmap);
                    }
                });
            }, "EchoStream artwork").start();
        }

        public void firstFrame() {
            if (presented || disposed || closing) return;
            presented = true;
            if (hostResume) report(activity.getIntent(), "connected", null);
            if (cinematic) {
                coverWindow(activity);
                // Wait for the native fullscreen layout traversal after the codec frame.
                OneShotPreDrawListener.add(overlay, this::reveal);
                overlay.requestLayout();
                return;
            }
            reveal();
        }

        public boolean blocksInput() {
            return cinematic && !disposed && !closing && !revealed;
        }

        private void uncover() {
            if (resumeLight != null) resumeLight.setVisibility(View.GONE);
            overlay.setVisibility(View.INVISIBLE);
            overlay.setClickable(false);
            revealed = true;
        }

        private void reveal() {
            if (disposed || closing) return;
            if (resumeLight != null) resumeLight.setVisibility(View.GONE);
            if (duration == 0) {
                uncover();
                return;
            }
            overlay.animate().alpha(0).setDuration(hostResume ? 110 : duration)
                .setInterpolator(new AccelerateDecelerateInterpolator())
                .withEndAction(this::uncover).start();
        }

        public boolean beforeFinish(Runnable finish) {
            if (closing) return true;
            if (!presented || disposed || duration == 0 ||
                (Build.VERSION.SDK_INT >= 26 && activity.isInPictureInPictureMode())) return false;
            closing = true;
            overlay.animate().cancel();
            final boolean detailHandoff = hostResume ||
                activity.getIntent().getBooleanExtra(RETURN_TO_DETAIL, false);
            if (detailHandoff) {
                overlay.setBackgroundColor(Color.BLACK);
                overlay.setImageDrawable(null);
            } else if (cinematic) {
                overlay.setBackgroundColor(0xff101726);
                overlay.setImageBitmap(artworkBitmap);
            }
            overlay.setVisibility(View.VISIBLE);
            overlay.animate().alpha(1).setDuration(detailHandoff ? 130 : duration)
                .setInterpolator(new AccelerateDecelerateInterpolator())
                .withEndAction(() -> {
                    finish.run();
                    if (detailHandoff) activity.overridePendingTransition(0, 0);
                }).start();
            return true;
        }

        public void dispose() {
            disposed = true;
            if (resumeLight != null) resumeLight.setVisibility(View.GONE);
            overlay.animate().cancel();
            overlay.setImageDrawable(null);
            artworkBitmap = null;
        }
    }

    /** Native counterpart of the Host loading ring while the decoder is covered. */
    private static final class ResumeLight extends View {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Matrix rotation = new Matrix();
        private final SweepGradient highlight = new SweepGradient(0, 0,
            new int[] {0x0098e7bd, 0xff98e7bd, 0x0098e7bd, 0x0098e7bd},
            new float[] {0, .17f, .24f, 1});
        private final long started = SystemClock.uptimeMillis();
        private final float density;
        private final boolean moving;

        ResumeLight(Context context, boolean moving) {
            super(context);
            density = getResources().getDisplayMetrics().density;
            this.moving = moving;
            setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
            paint.setStyle(Paint.Style.STROKE);
        }

        @Override protected void onDraw(Canvas canvas) {
            if (!isShown()) return;
            final float x = getWidth() / 2f;
            final float y = getHeight() / 2f;
            final float radius = 19 * density;
            paint.setShader(null);
            paint.setStrokeWidth(1.6f * density);
            paint.setColor(0x4598e7bd);
            canvas.drawCircle(x, y, radius, paint);
            if (!moving) return;
            rotation.setRotate((SystemClock.uptimeMillis() - started) % 2800 * 360f / 2800 - 90);
            rotation.postTranslate(x, y);
            highlight.setLocalMatrix(rotation);
            paint.setColor(Color.WHITE);
            paint.setShader(highlight);
            paint.setAlpha(35);
            paint.setStrokeWidth(5 * density);
            canvas.drawCircle(x, y, radius, paint);
            paint.setAlpha(230);
            paint.setStrokeWidth(1.6f * density);
            canvas.drawCircle(x, y, radius, paint);
            postInvalidateOnAnimation();
        }
    }

    public static void report(Activity activity, String outcome, String message) {
        final Intent intent = activity.getIntent();
        if ("connected".equals(outcome) && intent.getBooleanExtra(HOST_RESUME, false)
                && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) return;
        report(intent, outcome, message);
    }

    public static void report(Intent intent, String outcome, String message) {
        String id = intent.getStringExtra(EXTRA);
        if (id == null) return;
        if (Looper.myLooper() == Looper.getMainLooper()) finish(id, outcome, message);
        else MAIN.post(() -> finish(id, outcome, message));
    }

    public static void dispose(Activity activity) {
        if (owner == activity) finish(pendingId, "cancelled", null);
    }

    private static void finish(String id, String outcome, String message) {
        if (pending == null || !id.equals(pendingId)) return;
        MethodChannel.Result result = pending;
        pending = null;
        pendingId = null;
        owner = null;
        if ("failed".equals(outcome)) result.error("launch_failed", message, null);
        else result.success(outcome);
    }
}

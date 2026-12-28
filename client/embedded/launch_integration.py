"""Report startup outcomes without changing Artemis playback."""
from pathlib import Path
import shutil
from host_integration import once

DIR = Path(__file__).resolve().parent


def patch_launch(artemis: Path) -> None:
    java = artemis / "app/src/main/java/com/limelight"
    shutil.copyfile(DIR / "EchoLaunch.java", java.parent / "nightshift/gaming/EchoLaunch.java")
    shutil.copyfile(DIR / "EchoDisplay.java", java.parent / "nightshift/gaming/EchoDisplay.java")
    shutil.copyfile(DIR / "EchoVideoFit.java", java.parent / "nightshift/gaming/EchoVideoFit.java")
    shutil.copyfile(DIR / "EchoGameplayPill.java", java.parent / "nightshift/gaming/EchoGameplayPill.java")

    server = java / "utils/ServerHelper.java"
    anchor = "        gameIntent.putExtra(Game.EXTRA_HOST,"
    server.write_text(once(server.read_text(), anchor,
        "        com.nightshift.gaming.EchoLaunch.inherit(parent, gameIntent);\n" + anchor))

    shortcut = java / "ShortcutTrampoline.java"
    source = shortcut.read_text()
    anchor = "public class ShortcutTrampoline extends AppCompatActivity {"
    source = once(source, anchor, anchor + """
    private boolean echoHandedOff;

    private void echoStartActivities(Intent[] intents) {
        try {
            startActivities(intents);
            if (com.nightshift.gaming.EchoLaunch.isCinematic(getIntent()))
                overridePendingTransition(0, 0);
            echoHandedOff = true;
        } catch (RuntimeException error) {
            if (!com.nightshift.gaming.EchoLaunch.isManaged(this)) throw error;
            com.nightshift.gaming.EchoLaunch.report(this, "failed", "Could not open the streaming player.");
        }
    }

    private void echoStartupError(String title, String message, boolean finishAfterDismiss) {
        com.nightshift.gaming.EchoLaunch.report(this, "failed", message);
        Dialog.displayDialog(this, title, message, finishAfterDismiss);
    }

    @Override protected void onDestroy() {
        if (!echoHandedOff && !isChangingConfigurations())
            com.nightshift.gaming.EchoLaunch.report(this, "cancelled", null);
        super.onDestroy();
    }
""")
    start = "startActivities(intentStack.toArray(new Intent[]{}));"
    error = "Dialog.displayDialog(ShortcutTrampoline.this,"
    if source.count(start) != 3 or source.count(error) != 13:
        raise ValueError("Artemis shortcut launch paths changed")
    source = source.replace(start, "echoStartActivities(intentStack.toArray(new Intent[]{}));")
    source = source.replace(error, "echoStartupError(")
    anchor = "        super.onCreate(savedInstanceState);"
    source = once(source, anchor, anchor +
        "\n        com.nightshift.gaming.EchoLaunch.coverWindow(this);")
    anchor = "        blockingLoadSpinner = SpinnerDialog.displayDialog(this,"
    source = once(source, anchor,
        "        if (!com.nightshift.gaming.EchoLaunch.isCinematic(getIntent()))\n    " + anchor)
    shortcut.write_text(source)

    connection = java / "nvstream/NvConnection.java"
    source = connection.read_text()
    anchor = "    protected boolean quitAndLaunch("
    source = once(source, anchor, """    private boolean echoResumeOnly;

    public void setEchoResumeOnly(boolean resumeOnly) { echoResumeOnly = resumeOnly; }

    """ + anchor.lstrip())
    anchor = "        // If there's a game running, resume it"
    source = once(source, anchor, """        if (echoResumeOnly && (!h.isEchoGameRunning(serverInfo) ||
                (h.getCurrentGame(serverInfo) != app.getAppId() &&
                 (app.getAppUUID() == null || !app.getAppUUID().equals(h.getCurrentGameUUID(serverInfo)))))) {
            context.connListener.displayMessage("The requested game is no longer running");
            return false;
        }

""" + anchor)
    connection.write_text(source)

    game = java / "Game.java"
    source = game.read_text()
    anchor = "        controllerHandler = new ControllerHandler(this, conn, this, prefConfig);"
    source = once(source, anchor, """        conn.setEchoResumeOnly(getIntent().getBooleanExtra(com.nightshift.gaming.EchoLaunch.RESUME_ONLY, false));
""" + anchor)
    source = once(source, "        setContentView(R.layout.activity_game);",
        """        setContentView(R.layout.activity_game);
        com.nightshift.gaming.EchoLaunch.coverWindow(this);
        echoArtwork = com.nightshift.gaming.EchoLaunch.PlaybackArtwork.show(this);""")
    source = once(source, "// --- Force tight thresholds (prefConfig.forceTightThresholds) ---",
        """        if (echoArtwork != null) decoderRenderer.setEchoFirstFrameListener(echoArtwork::firstFrame);

// --- Force tight thresholds (prefConfig.forceTightThresholds) ---""")
    anchor = "    public void onBackPressed() {"
    index = source.index(anchor)
    annotation = source.rfind("    @Override", 0, index)
    source = source[:annotation] + """    private com.nightshift.gaming.EchoLaunch.PlaybackArtwork echoArtwork;

    @Override public void finish() {
        if (echoArtwork == null || !echoArtwork.beforeFinish(() -> super.finish()))
            super.finish();
    }

""" + source[annotation:]
    started = "public void connectionStarted() {"
    source = once(source, started, started +
        '\n        runOnUiThread(() -> { if (echoPill != null) echoPill.connected(); });'
        '\n        com.nightshift.gaming.EchoLaunch.playbackStarted(this);'
        '\n        com.nightshift.gaming.EchoLaunch.report(this, "connected", null);')
    destroyed = "protected void onDestroy() {"
    source = once(source, destroyed, destroyed + """
        com.nightshift.gaming.EchoLaunch.playbackEnded(this);
        if (echoArtwork != null) echoArtwork.dispose();
        if (echoPill != null) echoPill.close();
        if (!isChangingConfigurations())
            com.nightshift.gaming.EchoLaunch.report(this, "cancelled", null);
""")
    terminated = "public void connectionTerminated(final int errorCode) {"
    source = once(source, terminated, terminated + """
        com.nightshift.gaming.EchoLaunch.playbackEnded(this);
        runOnUiThread(() -> { if (echoPill != null) echoPill.close(); });
        if (errorCode == MoonBridge.ML_ERROR_GRACEFUL_TERMINATION)
            com.nightshift.gaming.EchoLaunch.report(this, "cancelled", null);
        else
            com.nightshift.gaming.EchoLaunch.report(this, "failed", "The stream disconnected while connecting.");
""")
    # Some stage failures are retried by the engine. Report only the terminal branch.
    start = source.index("public boolean stageFailed(")
    terminal = source.index("        runOnUiThread(new Runnable()", start)
    source = source[:terminal] + (
        '        com.nightshift.gaming.EchoLaunch.report(this, "failed", "Could not start the stream.");\n'
    ) + source[terminal:]
    anchor = "        spinner = SpinnerDialog.displayDialog(this,"
    source = once(source, anchor,
        "        if (!com.nightshift.gaming.EchoLaunch.isCinematic(getIntent()))\n    " + anchor)
    anchor = "            spinner.setMessage(getResources().getString(R.string.unlocking_or_starting));"
    source = once(source, anchor, "            if (spinner != null)\n    " + anchor)
    for method in ("onKeyDown", "onKeyUp"):
        anchor = f"    public boolean {method}(int keyCode, KeyEvent event) {{"
        source = once(source, anchor, anchor + """
        if (echoArtwork != null && echoArtwork.blocksInput() && keyCode != KeyEvent.KEYCODE_BACK)
            return true;""")
    anchor = "    public boolean onGenericMotionEvent(MotionEvent event) {"
    source = once(source, anchor, anchor + """
        if (echoArtwork != null && echoArtwork.blocksInput()) return true;""")
    anchor = "        prefConfig = PreferenceConfiguration.readPreferences(this);"
    source = once(source, anchor, anchor + """
        if (com.nightshift.gaming.EchoLaunch.isManaged(this)) {
            // Apply Echo's streaming presentation without changing saved engine preferences.
            prefConfig.renderMode = 0;
            prefConfig.videoScaleMode = PreferenceConfiguration.ScaleMode.FIT;
            prefConfig.resolutionScaleFactor = 100;
            prefConfig.alignDisplayTopCenter = false;
            prefConfig.autoInvertVideoResolution = prefConfig.width > prefConfig.height;
            prefConfig.enforceDisplayMode = false;
            prefConfig.reduceRefreshRate = true;
            prefConfig.enableBatteryReport = true;
            prefConfig.enableOnScreenStyleOfficial = false;
            prefConfig.enableNewAnalogStick = false;
            prefConfig.enableNewAnalogStickOpacity = prefConfig.oscOpacity;
            prefConfig.hideOSCWhenHasGamepad = true;
            prefConfig.onlyL3R3 = false;
            prefConfig.hideClipboardContent = true;
            prefConfig.trackpadDragDropVibration = false;
            prefConfig.trackpadDragDropThreshold = 250;
            prefConfig.trackpadSwapAxis = false;
            prefConfig.backAsMeta = false;
            prefConfig.backAsGuide = false;
            prefConfig.disableWarnings = false;
            prefConfig.showOverlayZoomToggleButton = false;
            prefConfig.enableLatencyToast = false;
            prefConfig.enablePerfOverlayLiteDialog = false;
        }
""")
    source = once(source,
        "                && onExternelDisplay\n                && prefConfig.renderMode == 0",
        """                && onExternelDisplay
                && (!com.nightshift.gaming.EchoLaunch.isManaged(this) || prefConfig.enableFullExDisplay)
                && prefConfig.renderMode == 0""")
    source = once(source,
        "        if (\n                prefConfig.videoScaleMode == PreferenceConfiguration.ScaleMode.STRETCH ||\n",
        """        if (com.nightshift.gaming.EchoLaunch.isManaged(this)) {
            com.nightshift.gaming.EchoLaunch.applyPlaybackCutout(this, prefConfig.fullScreen);
        } else if (
                prefConfig.videoScaleMode == PreferenceConfiguration.ScaleMode.STRETCH ||
""")
    source = once(source,
        "        virtualController = new VirtualController(controllerHandler, (FrameLayout)rootView, this);",
        """        virtualController = new VirtualController(controllerHandler,
            com.nightshift.gaming.EchoLaunch.virtualControlParent(this, (FrameLayout)rootView), this);""")
    anchor = "        rootView = streamContainer.getParent();"
    source = once(source, anchor, anchor + """
        echoViewport = com.nightshift.gaming.EchoLaunch.playbackViewport(this,
            prefConfig.fullScreen && !onExternelDisplay, streamContainer, (double) displayWidth / displayHeight);""")
    anchor = "        int gamepadMask = ControllerHandler.getAttachedControllerMask(this);"
    source = once(source, anchor, """        if (com.nightshift.gaming.EchoLaunch.isManaged(this))
            prefConfig.onscreenController = false;
""" + anchor)
    anchor = "        //streamContainer.getHolder().addCallback(this);"
    source = once(source, anchor, """        if (echoViewport != null) {
            decoderRenderer.setEchoVideoFormatListener((width, height) ->
                runOnUiThread(() -> { if (echoViewport != null) echoViewport.formatChanged(width, height); }));
        }
""" + anchor)
    source = once(source, "        streamContainer.onDestroy();", """        if (echoViewport != null) {
            echoViewport.close();
            echoViewport = null;
        }
        streamContainer.onDestroy();""")
    anchor = "        initFloatingButton();"
    source = once(source, anchor, anchor + """
        if (com.nightshift.gaming.EchoLaunch.isManaged(this) && !isInputOnly &&
            rootView instanceof FrameLayout) {
            Runnable minimise = android.os.Build.VERSION.SDK_INT >= 26 &&
                getPackageManager().hasSystemFeature(android.content.pm.PackageManager.FEATURE_PICTURE_IN_PICTURE) &&
                prefConfig.enablePip && !isOnExternalDisplay()
                ? () -> enterPictureInPictureMode(getPictureInPictureParams(false)) : null;
            echoPill = new com.nightshift.gaming.EchoGameplayPill(this,
                (FrameLayout) rootView, streamContainer.getSurfaceView() == null
                    ? streamContainer : streamContainer.getSurfaceView(),
                this::applyMouseMode, this::toggleKeyboard, this::echoTogglePad,
                this::echoReleasePad, () -> prefConfig.onscreenController, minimise);
            updateFloatingButtonVisibility(false);
        }""")
    anchor = "        floatingMenuButton.setVisibility(show ? View.VISIBLE : View.GONE);"
    source = once(source, anchor,
        "        floatingMenuButton.setVisibility(show && echoPill == null ? View.VISIBLE : View.GONE);")
    anchor = "    @Override\n    public void toggleKeyboard() {"
    source = once(source, anchor, """    private com.nightshift.gaming.EchoGameplayPill echoPill;
    private com.nightshift.gaming.EchoLaunch.PlaybackViewport echoViewport;
    private boolean echoTouchInsideVideo = true;

    @Override public boolean dispatchTouchEvent(MotionEvent event) {
        // Android performs split-touch hit testing on pointer down. Revealing
        // after dispatch keeps the first tap through an invisible pill playable.
        boolean handled = super.dispatchTouchEvent(event);
        if (echoPill != null) {
            if (event.getActionMasked() == MotionEvent.ACTION_CANCEL &&
                virtualController != null && prefConfig.onscreenController)
                virtualController.echoReleaseInputs();
            if (echoArtwork == null || !echoArtwork.blocksInput())
                echoPill.observeTouch(event);
        }
        return handled;
    }

    @Override public void onPictureInPictureModeChanged(boolean inPip, Configuration config) {
        super.onPictureInPictureModeChanged(inPip, config);
        if (echoPill != null) echoPill.pictureInPictureChanged(inPip);
        if (echoViewport != null) echoViewport.refresh();
    }

    private void echoTogglePad() {
        if (prefConfig.onscreenController) echoReleasePad();
        else toggleVirtualController();
    }

    private void echoReleasePad() {
        if (virtualController != null) {
            virtualController.echoReleaseInputs();
            virtualController.hide();
        }
        prefConfig.onscreenController = false;
    }

""" + anchor)
    anchor = "                    // If touch is disabled or not initialized, we'll try panning the streamView"
    source = once(source, anchor, """
                    if (echoPill != null) {
                        if (event.getActionMasked() == MotionEvent.ACTION_DOWN)
                            echoTouchInsideVideo = echoPill.allowsAbsoluteGesture(event);
                        if (!echoTouchInsideVideo) return true;
                    }

""" + anchor)
    anchor = "    public void toggleVirtualController(){"
    source = once(source, anchor, anchor + """
        if (echoPill != null && echoPill.hasPhysicalController()) return;""")
    anchor = """                // Restore overlays to previous state when leaving PiP

                if (virtualController != null) {"""
    source = once(source, anchor, anchor.replace(
        "virtualController != null", "virtualController != null && (echoPill == null || prefConfig.onscreenController)"))
    anchor = """                if (virtualController != null) {
                    virtualController.hide();
                }

                if (keyBoardController"""
    source = once(source, anchor, anchor.replace(
        "                    virtualController.hide();",
        "                    if (echoPill != null) virtualController.echoReleaseInputs();\n                    virtualController.hide();"))
    anchor = "    private void setupOverlayToggleButton() {"
    source = once(source, anchor, anchor + """
        if (echoPill != null) {
            if (overlayToggleButton != null) overlayToggleButton.setVisibility(View.GONE);
            return;
        }""")
    renderer = java / "binding/video/MediaCodecDecoderRenderer.java"
    renderer_source = renderer.read_text()
    renderer_source = once(renderer_source, "    private int initialWidth, initialHeight;",
        """    private int initialWidth, initialHeight;
    private java.util.function.BiConsumer<Integer, Integer> echoVideoFormatListener;

    public void setEchoVideoFormatListener(java.util.function.BiConsumer<Integer, Integer> listener) {
        echoVideoFormatListener = listener;
    }""")
    renderer_source = once(renderer_source, "        this.initialHeight = invertResolution ? width : height;",
        """        this.initialHeight = invertResolution ? width : height;
        if (echoVideoFormatListener != null) echoVideoFormatListener.accept(initialWidth, initialHeight);""")
    renderer.write_text(renderer_source)
    game.write_text(source)

    virtual = java / "binding/input/virtual_controller/VirtualController.java"
    anchor = "    public void hide() {"
    virtual.write_text(once(virtual.read_text(), anchor, """
    public void echoReleaseInputs() {
        handler.removeCallbacks(delayedRetransmitRunnable);
        long time = android.os.SystemClock.uptimeMillis();
        android.view.MotionEvent cancel = android.view.MotionEvent.obtain(
            time, time, android.view.MotionEvent.ACTION_CANCEL, 0, 0, 0);
        for (VirtualControllerElement element : elements) element.dispatchTouchEvent(cancel);
        cancel.recycle();
        inputContext.inputMap = 0;
        inputContext.leftTrigger = inputContext.rightTrigger = 0;
        inputContext.leftStickX = inputContext.leftStickY = 0;
        inputContext.rightStickX = inputContext.rightStickY = 0;
        sendControllerInputContext();
    }

""" + anchor))

    renderer = java / "binding/video/MediaCodecDecoderRenderer.java"
    source = renderer.read_text()
    anchor = "    public void setRenderTarget(Surface renderTarget) {"
    source = once(source, anchor, """    private volatile Runnable echoFirstFrameListener;

    public void setEchoFirstFrameListener(Runnable listener) {
        echoFirstFrameListener = listener;
    }

""" + anchor)
    source = once(source,
        "if (USE_FRAME_RENDER_TIME && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {",
        "if ((USE_FRAME_RENDER_TIME || echoFirstFrameListener != null) && Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {")
    anchor = "public void onFrameRendered(MediaCodec mediaCodec, long presentationTimeUs, long renderTimeNanos) {"
    source = once(source, anchor, anchor + """
                    Runnable callback = echoFirstFrameListener;
                    if (callback != null && mediaCodec == videoDecoder) {
                        echoFirstFrameListener = null;
                        if (!USE_FRAME_RENDER_TIME) mediaCodec.setOnFrameRenderedListener(null, null);
                        callback.run();
                    }""")
    anchor = """            }, null);
        }

        return 0;"""
    source = once(source, anchor,
        """            }, new android.os.Handler(android.os.Looper.getMainLooper()));
        }

        return 0;""")
    renderer.write_text(source)

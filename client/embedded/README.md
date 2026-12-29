# EchoStream Android engine integration

The integrated Android app lives in [client/android_engine](../android_engine/UPSTREAM.md). The
Flutter library runs as the launcher alongside the native settings, pairing, host
management, controller input, network protocol and playback code. Edit the Gradle project
directly for native Android changes.

From the repository root, with the Android SDK, JDK 17 and Flutter installed:

```sh
python client/embedded/build.py --output EchoStream.apk
```

The APK targets ARM64, Android 7.0+, and uses debug signing for previews.
Each preview ships the corresponding client source archive with the exact native tree,
Flutter sources, build scripts, and notices. That archive builds with the same command.

## Testing

1. Install EchoStream.apk. Open Settings > Streaming preferences; change
   resolution/bitrate/codec then return and reopen to confirm persistence.
2. Enter the Origin page; discover Apollo or add its IP, then pair
   via the PIN in the Apollo web UI. Check Apollo permissions.
3. Test an app from the native app grid first; then open the selected Origin library and launch the same app. Check that native stream settings are used.
4. Test gamepad, touch/mouse modes, HDR, codec selection, fold/unfold, external
   display/profiles and return-to-library behavior on actual devices.

Pairing data is new because the integrated app has a different Android package
ID from Artemis and the old handoff app. No automatic import of app-private data.
An actual stream cannot be validated by a Flutter widget test.

## Host Resume handoff

The Flutter Host surface grows to the window bounds while EchoStream checks whether
Artemis already owns the running session. Android brings the existing player
forward once the Flutter cover is in place. When a new local streaming view is
needed for the same running game, EchoStream keeps the existing resume-only protocol
and uses the native first-frame overlay until the decoder presents video.
The video surface lives in the Artemis Activity, so Flutter animates the cover
without resizing the decoder surface. Device testing is needed to verify the
window and picture-in-picture handoff on each Android version.


## Global streaming settings navigation (0.4)

EchoStream groups its native XML preferences into eight categories with
independent basic and advanced pages. All preferences remain attached to the same
native PreferenceScreen, preserving cross-page dependencies, data storage,
capability filtering, callbacks, input validation and dialogs. The global
settings activity preserves its route when reloaded and uses Android Back or the
toolbar Back button for advanced -> basic -> hub -> EchoStream. The build verifies
complete, non-duplicate routing and tests the navigation parent contract before
compilation. The separate per-profile editor retains its upstream UI.


## Origin directory (0.5)

EchoStream binds to Artemis's ComputerManagerService. When the Origin page opens, saved
paired hosts appear above continuously refreshed mDNS discoveries. Manual address
addition, PIN pairing, local forgetting and explicit Wake-on-LAN use the existing
native protocol and database. Pairing certificates are persisted immediately and
the PIN wait is cancellable and bounded. EchoStream releases its polling binding before
the native game launcher takes control. The selected host's app list is fetched
through the pinned native HTTPS connection and cached separately by host UUID.
This path does not require the Python companion or a separate host login. Cover
art for direct native libraries is not yet fetched. Windows uses the legacy
companion API and external desktop client.


## Presentation cleanup (0.5.1)

The build rewrites inherited display strings using `branding.py` before Android
resource compilation. Host-only features describe their required capabilities,
rather than claiming Origin is already available or restricting compatibility to
a name. Software Update opens the EchoStream releases; Follow EchoStream opens
the repository for GitHub watch notifications. Performance reports still share
through Android, with no preselected recipient. Upstream guide and community
dashboard links remain clearly labelled as upstream. Reviewed translations of
simple names are retained; changed descriptions temporarily fall back to English.
The upstream source, engine/protocol identifiers, credits and licence remain
unchanged.


## Integrated settings (0.6)

EchoSettingsBridge owns the original engine PreferenceFragment model without
displaying its activity. The Flutter settings tab consumes its device-filtered
preferences and calls native change listeners and setters. Custom controls retain
their upstream keys but are merged into the corresponding primary rows. File
pickers, destructive confirmations and external links retain their native actions.
The original native profile editor is not yet redesigned.

### EchoStream gameplay capsule

Managed Android playback keeps its existing native Artemis surface and input
handlers. The capsule uses 72 dp controls at 50% visible opacity, with 4 dp
clearance around a complete capsule. It fits unused video bars first and checks
both overlay orientations. At sizes where neither full native orientation fits,
it hides the capsule until space is available. Android Back remains available.
Minimise is present where Android picture-in-picture is enabled and supported.

Flutter demo mode demonstrates the capsule separately, including a simulated
mouse mode, keyboard entry and virtual gamepad selection state. The simulated
controller-connected flag is available to render tests. In an exceptionally
small demo viewport the overlay can compact down to 32 dp cells so the demo
can still be maximised. If that also cannot fit, it hides. The fallback applies
only to the overlay and never changes video size or bar eligibility.

Real Android playback still minimises to system picture-in-picture. The Flutter
demo does not forward input to a PC or demonstrate native gamepad hot-plugging.

# Echostream Host

Echostream Host is the Windows desktop app for Echo pairing, library publishing, and streaming. Overview controls a per-user native engine, Devices handles pairing and streaming access, and Library scans installed Steam titles across all registered Steam libraries. Detected games are shared with paired devices by default and can be hidden individually. Echo reads the published list through its paired GameStream connection and uses Steam App IDs from the catalog to load artwork.

## Build the pairing and library preview

Build the pinned Apollo catalog engine in the MSYS2 UCRT64 environment using the dependencies listed in Apollo's Windows build guide. Build Flutter Windows using Visual Studio's Desktop development with C++ workload.

Install the UCRT64 `mingw-w64-ucrt-x86_64-libatomic` package when using GCC 16. The catalog build skips the upstream web UI build. Echostream Host handles gamepad driver setup.

From the repository root, build the desktop executable with the Flutter toolchain:

```powershell
cd host/desktop
flutter test
flutter build windows
cd ../..
```

From a shell with the UCRT64 build tools on PATH, build and stage the engine into the new `engine` folder beside the executable:

```powershell
python host/engine/build.py --source C:/build/echostream-apollo --output host/desktop/build/windows/x64/runner/Release/engine
```

The source directory must be new. Run the same command without `--output` to prepare and check the pinned source patch without compiling it. Build and ship the modified engine from this recipe with its corresponding source and notices.

To package that Release bundle, install Inno Setup 6.3 or later and run from the repository root:

```powershell
powershell -NoProfile -ExecutionPolicy RemoteSigned -File host/desktop/package-windows.ps1 -Iscc "C:/Program Files (x86)/Inno Setup 6/ISCC.exe"
```

`host/desktop/build/installer/EchostreamHostSetup.exe` offers gamepad setup by default when Windows is missing ViGEmBus. The installer bundles the verified, signed ViGEmBus 1.22.0 release. Existing installations can use **Overview → Gamepad support → Set up** while the host is stopped. Windows asks for administrator approval to install the driver. Restart Windows if Setup requests it.

Run `echostream_host.exe`, start the host in Overview, and open the PC picker in Echo. Select the PC and enter Echo's four-digit PIN in Devices. To enable password pairing on the local network, set the pairing password in Devices and enter it in Echo. The initial suggested password is `pairing`. The host requires a successful PIN after three unsuccessful password attempts during the running session. The pairing password is stored using Windows DPAPI.

Pull down in Echo's library to rescan Steam on the selected PC and update the published games. Use the host's Library page to run the same scan locally or hide individual games.

Select **Allow streaming** beside a paired device in Devices to grant that device game launch and input access. On the phone, select an installed Steam game and launch it. Keep the Windows desktop signed in with an active display. Game closing ends the stream and closes processes the engine launched and owns. Games started by an already-running copy of Steam can remain open and can be closed from the streamed desktop.

Echo shows the live preview while Steam starts the game. Once the host confirms the Steam title is running and Echo has a decoded frame, Echo transitions to fullscreen. **Interact with PC** is available in the preview while Steam starts. A Windows secure-desktop prompt still requires confirmation on the PC.

## Boundaries and validation

The native host profile uses the existing GameStream protocol. Its administration listener binds to loopback, and the desktop connection pins the certificate from the current user's engine directory. The management password is protected with Windows DPAPI. State and logs live under `%LOCALAPPDATA%\\Echostream Host`. The desktop process owns the engine via a pipe so closing the app stops the host.

The host captures the active Windows display and audio output. The Windows display manager and virtual display driver setup stay inactive in this profile. The existing Python companion API continues serving its original read-only endpoints.

Live validation on Windows and a physical Android phone covered automatic LAN discovery, PIN pairing, a published Steam library appearing in Echo, and launching FEZ into a visible stream on Android. Controller input, audio playback, and launching the other installed games still need separate verification.

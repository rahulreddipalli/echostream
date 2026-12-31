# EchoStream Host

EchoStream Host is the Windows desktop app for EchoStream pairing, library publishing, and streaming. Overview controls a per-user native engine, Devices handles pairing and streaming access, and Library scans installed Steam titles across all registered Steam libraries. Detected games are shared with paired devices by default and can be hidden individually. EchoStream reads the published list through its paired GameStream connection and uses Steam App IDs from the catalog to load artwork.

## Build EchoStream Host

Build the [native engine](../engine/README.md) in the MSYS2 UCRT64 environment. Build Flutter Windows using Visual Studio's Desktop development with C++ workload.

From the repository root, build the desktop executable with the Flutter toolchain:

```powershell
cd host/desktop
flutter test
flutter build windows
cd ../..
```

From a shell with the UCRT64 build tools on PATH, build and stage the engine into the new `engine` folder beside the executable:

```powershell
python host/engine/build.py --output host/desktop/build/windows/x64/runner/Release/engine
```

Use a new output directory. Distribute the installer with its corresponding engine source and notices.

To package that Release bundle, install Inno Setup 6.3 or later and run from the repository root:

```powershell
powershell -NoProfile -ExecutionPolicy RemoteSigned -File host/desktop/package-windows.ps1 -Iscc "C:/Program Files (x86)/Inno Setup 6/ISCC.exe" -SudoVdaBundle "C:/build-inputs/apollo/drivers/sudovda"
```

`host/desktop/build/installer/EchoStreamHostSetup.exe` requires SudoVDA. Extract `drivers/sudovda` from the [Apollo 0.4.6 release](https://github.com/ClassicOldSong/Apollo/releases/tag/v0.4.6) for packaging. Setup installs the driver when it is missing and adds the bundled SudoVDA signing certificate to the machine trust stores.

Install Steam before running EchoStream Host Setup. Setup uses Steam's local Steam Streaming Speakers driver package to enable phone-only audio and skips this step if the playback endpoint is already active.

Setup offers gamepad support when Windows is missing ViGEmBus. It bundles the verified, signed ViGEmBus 1.22.0 release. Existing installations can use **Overview → Gamepad support → Set up** while the host is stopped. Windows asks for administrator approval to install drivers.

Run `echostream_host.exe`, start the host in Overview, and open the PC picker in EchoStream. Select the PC and enter EchoStream's four-digit PIN in Devices. To enable password pairing on the local network, set the pairing password in Devices and enter it in EchoStream. The initial suggested password is `pairing`. The host requires a successful PIN after three unsuccessful password attempts during the running session. The pairing password is stored using Windows DPAPI.

EchoStream Host uses GameStream TCP ports 48184, 48189 and 48210, and UDP ports 48198–48200. Its administration API listens on TCP 48190 on IPv4 loopback. The Android PC picker shows EchoStream hosts. To add a host manually, use the PC's LAN address, with port `48189` supplied by default.

Pull down in EchoStream's library to rescan Steam on the selected PC and update the published games. Use the host's Library page to run the same scan locally or hide individual games.

Select **Allow streaming** beside a paired device in Devices to grant that device game launch and input access. On the phone, select an installed Steam game and launch it. Keep the Windows desktop signed in with an active display. Game closing ends the stream and closes processes the engine launched and owns. Games started by an already-running copy of Steam can remain open and can be closed from the streamed desktop.

EchoStream waits for the host to detect the game window and for a decoded frame before transitioning to fullscreen. A Windows secure-desktop prompt requires confirmation on the PC.

## Boundaries and validation

The native host profile uses the existing GameStream protocol. Its administration listener binds to loopback, and the desktop connection pins the certificate from the current user's engine directory. The management password is protected with Windows DPAPI. State and logs live under `%LOCALAPPDATA%\\EchoStream Host`. The desktop process owns the engine via a pipe so closing the app stops the host.

When a compatible Android client requests a virtual display, the host verifies the requested mode and makes that display the only active Windows screen before starting the game. The host attempts to restore the previous layout and remove the virtual display on game exit or launch failure. Verify restoration on the actual Windows hardware before relying on it. The existing Python companion API continues serving its original read-only endpoints.

Live validation on Windows and a physical Android phone covered automatic LAN discovery, PIN pairing, a published Steam library appearing in EchoStream, and launching FEZ into a visible stream on Android. Controller input, audio playback, and launching the other installed games still need separate verification.

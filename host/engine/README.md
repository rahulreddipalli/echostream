# EchoStream Host Engine

The Windows engine source lives in [native](native). It includes the GameStream transport, Windows capture and encoding, controller input, library and pairing support, and EchoStream’s game lifecycle and window tracking. The desktop app starts and stops the bundled engine as a child process and manages it through a certificate-pinned HTTPS connection on IPv4 loopback.

Build with MSYS2 UCRT64 and Python 3.12 or newer. Install the UCRT64 C and C++ toolchain, CMake, Ninja, pkgconf, OpenSSL, curl, miniupnpc, MinHook, ICU and zlib. GCC 16 also needs `mingw-w64-ucrt-x86_64-libatomic`. Run from the repository root with the UCRT64 tools on PATH.

```powershell
python host/engine/build.py --output host/desktop/build/windows/x64/runner/Release/engine
```

The script builds the local C++ source and stages the executable, shader assets, runtime libraries, and source notices in a new output directory. The first build uses the network to obtain pinned Windows FFmpeg binaries and any supported CMake dependencies missing from the toolchain. Use `--ffmpeg-dir` to reuse the same Windows FFmpeg distribution from a local folder.

See [source notices](native/SOURCE-NOTICES.md) for provenance and [desktop packaging](../desktop/README.md) for building the installer.

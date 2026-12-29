# Native host engine

The Echostream Host catalog preview builds from Apollo v0.4.6 at commit `0cd32abaaa141d262477d039ac447b38fe99c394`. The [source preparation and build script](build.py) checks out that exact revision, applies [the catalog profile patch](catalog-profile.patch), and stages the native engine beside the desktop app. Apollo is derived from Sunshine and its source keeps the upstream licensing and notices.

The patch adds an opt-in `--echostream-library` startup mode. It uses the existing GameStream discovery, certificate pairing, and app-list implementations. It restricts new devices to library permission and exposes a small authenticated management API only on IPv4 loopback. This mode skips the regular capture, virtual display, GPU profile, input, and streaming startup path. The upstream normal startup path remains available in the pinned source for future work.

See the [desktop build and pairing instructions](../desktop/README.md) and [Apollo's build guide](https://github.com/ClassicOldSong/Apollo/blob/0cd32abaaa141d262477d039ac447b38fe99c394/docs/building.md).

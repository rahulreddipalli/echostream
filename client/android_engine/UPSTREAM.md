# Android source provenance

This directory is the native Android source used to build EchoStream. It was imported from
[Artemis](https://github.com/ClassicOldSong/moonlight-android), the project's pinned
Moonlight Android fork, with the following revisions:

| Source | Revision |
| --- | --- |
| [Android application](https://github.com/ClassicOldSong/moonlight-android/tree/c5cf27f4dc822db0e863c4691e7a70c74bea977a) | `c5cf27f4dc822db0e863c4691e7a70c74bea977a` |
| [Native streaming library](https://github.com/ClassicOldSong/moonlight-common-c/tree/c999436858471dfefa7617af3b7dc03ec1644ce4) | `c999436858471dfefa7617af3b7dc03ec1644ce4` |
| [ENet](https://github.com/cgutman/enet/tree/115a10baa1d7f291ff5b870765610fd3b4a6e43c) | `115a10baa1d7f291ff5b870765610fd3b4a6e43c` |

The native dependencies are ordinary repository files. The import applied EchoStream's existing
launcher, branding, settings, host bridge, and player integration. The Gradle project
loads the locally built Flutter AAR. EchoStream targets non-root ARM64 Android.
The upstream publishing files, root backend, other Android ABIs, and AI stereoscopic
renderer are omitted. See the [build instructions](../embedded/README.md).

Future upstream updates are deliberate source imports. Review upstream diffs against the
revisions above before updating the local tree. Preserve the existing copyright and licence
notices, including the root [GPLv3 licence](LICENSE.txt) and the licences in the native
dependency directories. EchoStream's integration notices are in [client/NOTICE.md](../NOTICE.md).

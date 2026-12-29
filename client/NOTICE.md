# Echo licensing

The Echo client code in this directory is available under the GNU General Public
License, version 3 (see LICENSE.txt). The embedded Artemis engine retains its
upstream copyright and licence notices. This licence does not apply to the
separate Origin host program in the host directory.

Nightshift Echo is a modified, independent build of Artemis/Moonlight. The
integration changes are dated 2026-12-22. See [Android source provenance](android_engine/UPSTREAM.md) for credits and pinned
revisions, and [Android integration](embedded/README.md) for build instructions. Existing upstream
and third-party notices are included in the corresponding source archive.

The controller shortcut prompts are from [Kenney Input Prompts](https://kenney.nl/assets/input-prompts)
1.5A under CC0 1.0, sourced from the [asset mirror at revision 68c6f1b](https://github.com/Maaack/Kenney-Input-Prompts/tree/68c6f1b4f08d23d966d8ba92eb058cb15cdd54f6).
Echo crops the transparent SVG padding to fit its hint slots and converts the
Android overlay icons to vector drawables.

No warranty is provided. The preview APK is for testing and not signed with a
persistent production release key.

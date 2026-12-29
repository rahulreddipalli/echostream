# EchoStream Host experience

The Android launcher uses the pinned Artemis computer manager for LAN discovery, PC records, address resolution and Wake-on-LAN. It authorizes a selected PC using certificate-pinned GameStream server information. The library refresh is separate, so an app-list failure preserves the previous cache and successful sync time. The client stores active selection separately from the order of saved PCs and does not send a wake packet at startup.

New pairings use a client certificate and key specific to that Host in Android app-private storage. Existing paired PCs retain their legacy shared identity until forgotten or paired again. Forgetting removes the PC record and the scoped credential. A fresh pairing always uses a new scoped certificate, including after forgetting a legacy pairing. The protocol's unpair request is best effort. Remove any remaining authorization in Apollo or Sunshine if the PC was unreachable or declined the request.

## Protocol and platform boundaries

- Wake sends a standard magic packet with the MAC address and routes known to Artemis. It cannot determine if a PC supports waking, and the packet provides no acknowledgement. Remote wake requires a network that forwards the packet or a separately configured relay. EchoStream does not provision one.
- The current PC protocol provides a single published game session. Its server status can indicate a running game without enough catalog information to display its name or picture. EchoStream retains a previously known title and portrait when available and otherwise displays a generic running-game label. The Host can reject Resume or Close game for sessions owned by another client.
- Resume first attempts to bring the existing native player forward. If the player has exited, EchoStream checks the Host and uses the existing native launcher in resume-only mode. This prevents replacing a different session or launching a new game from a stale Resume action.
- Windows continues to use its configured companion API and external Moonlight player. That path supports a single configured PC and local cache. The companion API does not expose the Android pairing directory or authoritative game status, resume, and closure. The browser remains a simulated demo.
- Discovery freshness comes from the engine's most recent polling callbacks. A newly loaded saved PC may display Checking while the engine probes it. Controller family detection uses Android vendor/name metadata and standardized gamepad positions. Controllers identifying as generic devices use Xbox glyphs.

## Validation

The widget tests exercise the Host panel and use simulated controller input. The lifecycle tests mock the native channel to drive availability, refresh, cancellation, and restart. Physical-PC and physical-controller testing is required to validate wake delivery, pairing and remote revocation, transport recovery, session ownership, and direct resume on a real stream.

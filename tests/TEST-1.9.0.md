# 1.9.0 validation manifest

Package SHA-256: DF302DB89CC22FCD004288A86F6B9C86A940CA808E32C8D94CFC4D57162F5233

Run from the repository root with Node.js:

- node tests/controller-scrub.cjs - simulated routing, input edge/repeat and seek bounds
- node tests/r3.cjs - model/regression assertions for native word width, capped retries and control gating
- node tests/r4.cjs - model/regression assertions for bounded carry, identity ambiguity and controller status
- node tests/r4c.cjs - model/regression assertions for F3 behavior, defaults and free-camera ownership
- node tests/r5.cjs - model/static assertions for numbered camera cycle, Free escape, larger trigger seeks and bounded same-ghost recovery
- node tests/r6.cjs - model/static assertions for active slot/target readback, bounded rebind and camera fallback
- node tests/r7b.cjs - model/static assertions for scoped paused-review pointer lease, exact restore, external ownership, bounded retries and independent pointer behavior
- node tests/r7c.cjs - model/static assertions for F3-independent paused pointer, actual UI input routing, keyboard focus and mouse-up release
- node tests/sectors.cjs - existing sector-analysis suite

All pass. Models do not execute the Openplanet game engine. The Turbo carry path only uses previously captured native replay metadata; it is not a hash of replay contents. Unknown or ambiguous replacement identity fails closed, including MP4 replacements without a known identity.

## Native evidence (exact R7c package)

- Trackmania Turbo: native compile; campaign #001 actual ghost reattached, paused, mouse seek 17.370 to 7.613 with the Openplanet overlay closed, Details expanded/collapsed, Cam2 and seek to 17.695 maintained actual ghost follow. User tested controller-to-mouse handoff and confirmed the improved experience. The observed follow camera and paused timeline changed during this test. Not every configurable pad binding was tested physically.
- ManiaPlanet 4: native compile and Stadium A01 smoke; actual PB ghost followed, paused and scrubbed 5.511 to 17.408, Cam2 followed the ghost rather than the player's car, further seek and Details worked, Stop returned the player camera. F3 closed during navigation.
- Prior R6 native tests also verified Cam3, ghost-finish rewatch, and actual camera restoration after explicit Free mode in Turbo.

Native camera-target readback is a useful diagnostic, not independent proof of rendered viewport. The tests above included actual visual following and seek movement. The pointer recovery lease is scoped to paused numbered-camera review, with no exclusive pad/input remapping.
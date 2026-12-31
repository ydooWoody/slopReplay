# slopReplay++ 1.9.0

- Watch a ghost with a controller: configurable D-pad, bumpers, face buttons and stick actions; no need to close F3.
- Show or hide replay Details with L3, switch numbered follow cameras with R3 or the right stick, use the left stick for fine or coarse timeline scrubbing and hold LT/RT for larger seeks.
- Improve Turbo ghost tracking and Watch recovery, including retrying an ended ghost with a new attempt rather than silently losing the selection. Recheck the active camera target after switching views and fall back to Cam 1 if necessary.
- Keep the pointer visible while paused in a numbered follow camera regardless of F3, including controller-to-mouse handoff. Native mouse mode is restored on exit, and the option can be disabled.
- Keep the mouse timeline accessible when the input HUD overlaps it. Remove visibility-only scrubbing gates; mouse controls use actual Openplanet input routing.
- Show why a followed ghost is waiting for controller input, with optional local pad diagnostics. Routine replay console logs are quiet by default.

**Controller defaults:** X play/pause, D-pad seek/checkpoints, LB/RB speed, LT/RT large seek, left stick coarse/fine seek, right horizontal camera, L3 Details and R3 camera cycle. Everything is configurable and can be disabled. Native Free camera sticks, Pause and Give Up stay with the game. Turbo pad camera cycling keeps you in numbered follow cameras, and R3 returns from Free. Game-native input bindings may still apply; Turbo reserves its native Y/B actions by default.

Install from slopMarket, or close the game and replace slopReplay.op in your Openplanet Plugins folder.

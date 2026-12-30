# Offline sector checks

From this worktree run `node tests/sectors.cjs`. Optional arguments are local version 8 replay paths. Nothing is fetched or written by the tests. The fixture reader expects a compressed body with no external references and a single ghost. It reads only checkpoint and finish chunks for the timing test and checks the parsed title against the XML header.

The harness translates the relevant AngelScript methods to JavaScript and mocks the Openplanet playback and UI boundaries for MP4 and Turbo. Its timings cover normalization, compatibility checks and ranking in Node, excluding game engine, rendering and I/O. It cannot establish Openplanet compile success, actual frame time, or camera movement.

After receiving the live-test handoff, verify both builds through Watch my PB → Details → Compare splits. Check the largest loss against two consecutive race splits. Try both Linked and Solo, with a paused replay and an active loop, then try the reversed PB selection. Confirm the speed control returns to 1×, saved A/B markers survive, and queued seeks work. Verify mismatched vehicles and incomplete ghosts display an explanation instead of a ranked button.

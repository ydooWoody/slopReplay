# slopReplay++ changelog

The early build numbers are listed in development order. The 1.12 builds preceded 1.2.0.

## 1.4.4

- Hide the RPM number and empty the RPM bar at 0 km/h while preserving the HUD layout.
- Tested idle on TM2 Valley A02 and Turbo #156. The Turbo smoke test also covered Friends replay loading, seeking in both directions, and RPM returning in the driving HUD as the car moved.

## 1.4.3

- Auto selects the active vehicle leaderboard in supported TM2 title packs.
- Use the active board’s in-game display names when rank, time, and zone agree. Keep the replay service’s names for ties.
- Hover a player name to see the account login.

## 1.4.2

- Use TM2’s native top-ten query to recover #1 on boards where larger queries start at #2. Subsequent pages use the configured page size.
- Prefer the native records panel’s names on matching campaign rows. Verified that Cloud’s 23.623 loads on Nadeo Envimix Valley A01.

## 1.4.1

- Correct Turbo Friends ordering and keep the personal-best action separate from ranked runs.
- Limit ManiaExchange results to ten per request, cache results for 24 hours, and back off after errors.

## 1.4.0

- Consolidate replay sources under **Load** with **Leaderboard**, **Saved replays**, **ManiaExchange**, and **Medal ghosts** tabs.
- Keep numbered player records separate from medal ghosts and cap a leaderboard page at 50.
- Move live gear capture to a separate diagnostic companion.

## 1.3.11

- Add replay bookmarks and polish the scrubber and analysis views.
- Refine loading and compatibility for recorded inputs, ManiaExchange, and STM ghosts.

## 1.3.10

- Improve Canyon gear estimates during sustained straight-line braking, when nearly locked rear wheels provide unreliable data.

## 1.3.9

- Recognize upshifts after RPM settles into the next gear and lower confidence during the transition.

## 1.3.8

- Stabilize the HUD when telemetry drops out and reserve space for the scrubber.
- Smooth gear confidence between samples and place a shift between adjacent samples.

## 1.3.7

- Add live gear capture to compare game telemetry with estimates from a saved replay.

## 1.3.6

- Carry a gear estimate across airtime when takeoff and landing agree.

## 1.3.5

- Decode gear from a sequence of replay samples to filter brief conflicts.
- Refine recorded steering spike analysis and the driving effects overlay.

## 1.3.4

- Use driven-wheel speed as additional gear evidence and color the gear readout by estimate confidence.

## 1.3.3

- Add vehicle-specific gear ratios, stabilize replay gear estimates, and refresh cached telemetry when the format changes.

## 1.3.2

- Add optional driving effect notifications, including turbo and freewheel.
- Improve the replay helper and input HUD integration.

## 1.3.1

- Bring countdown review to TM2.
- Show brake input when reversing with the brake pedal. Avoid treating a ghost render vehicle’s default G1 as measured gear telemetry.

## 1.3.0

- Add ManiaExchange loading, per-car boards for Envimix and Challenge titles, and more input HUD customization.
- Improve saved-replay loading and starting ghost review from a live map.

## 1.2.1

- Update the replay helper launcher for local installs and upgrades.

## 1.2.0

- Bundle the replay helper and add STM to Turbo’s campaign ghost picker.
- Include Mebe12’s 26.316 recreation for Turbo #009 in place of the missing original STM ghost.

## 1.12.2

- Refine the replay clock and timing during review.

## 1.12.1

- Add the Turbo Super Trackmaster catalog and integrate it with ghost loading.

## 1.12.0

- Add the **Saved replays** browser for replays matching the current map.
- Add HUD colors and layout settings, center the input arrows, and restore the Cam 1, Cam 2, and Cam 3 labels.

## 1.1.0 release candidates

- **rc.3** refines the input HUD layout.
- **rc.2** refines input display and telemetry rendering.
- **rc.1** adds the shared driving and replay input HUD, with updates to ghost controls and recorded playback.

## 1.0.0 release candidates

- **rc.2** updates ghost handling for the first shareable build.
- **rc.1** introduces live solo ghost review in TrackMania² and Trackmania Turbo, with a scrubber, playback controls, camera options, and replay telemetry.

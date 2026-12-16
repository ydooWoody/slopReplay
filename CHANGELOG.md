# slopReplay++ changelog

The early build numbers are listed in development order. The 1.12 builds preceded 1.2.0.

## 1.6.1

- Improve ghost gear estimates for Canyon and the 1UP Desert, Island, Rally, and Snow cars. The replay helper uses wheel rotation when it has a calibrated reading, including Island's fourth gear at high speed.
- Keep a supported gear visible through short jumps and fill gaps when the recorded RPM caps out in top gear. These estimates use a lower-confidence tint.

## 1.6.0

- Use **Watch** to load and follow a ghost directly from the leaderboard, a saved replay, ManiaExchange, PB or medal ghosts. Watching opens the scrubber.
- Add an optional four-wheel slip row to the driving HUD, with estimated slip during playback when the replay has suitable wheel samples.
- Recognize the Envimix Valley item and fill more gaps in replay gear estimates with low-confidence values when the nearby data supports them.

## 1.5.7

- Recognize the Canyon vehicle used by Turbo Reloaded Challenge when estimating gears from downloaded ghosts.
- Use the slopReplay package identity and scripting namespace. See the upgrade instructions for existing installs.

## 1.5.6

- Use one opt-in gear capture switch for the next run. The switch clears at the finish, and the HUD notification confirms when the share ZIP is ready, even with Debug closed.

## 1.5.5

- Move opt-in gear capture into Debug. Open capture folder reveals one shareable ZIP with the latest captured replay and its recorded gears.
- Use the slopReplay GitHub releases for update notifications and link directly to the installable package.
- Start with a smaller window, group replay controls under Scrubber settings, and keep temporary camera choices separate from camera defaults.
- Move car names to settings with the option off by default and add separate HUD colors for outlines, arrows, and idle inputs.
- Enable direct ghost chase in the known Challenge title packs and add calibrated TrafficCar gear estimates.

## 1.5.4

- Add unbound-by-default hotkeys for playback, stepping, follow, and the next camera.
- Add optional spike-rate colors to the driving HUD.
- Hold a playable ghost frame at the finish during Challenge Campaign spectating.
- Use the chase camera directly in Challenge Campaign's numbered spectator views to prevent its cinematic clip from taking over at checkpoints.
- Reuse exact gear captures for separately saved copies with matching input and vehicle samples.
- Group saved replay files with the same finish time in the browser. Every file stays accessible.

Still planned for 1.5: independent gear checks on new runs, especially Coast and Island.

## 1.5.3

- Detect the active car in BigBang1112’s Challenge Campaign for the leaderboard and personal best lookup.
- Estimate gears for the Challenge Campaign vehicles calibrated on captured A12 runs. Keep unknown ratios and low-evidence samples blank.

## 1.5.2

- In Turbo, use the race player's login when Openplanet's global login is empty. Show the reason when gear capture cannot be armed.
- Match manually saved Turbo replays with a missing race time by checking the exact recording duration against the live finish.
- Keep capture armed across restarts on the same map. Only the finished attempt is written.
- Use a separate eight-gear estimate for stock Stadium replays recorded in Turbo, calibrated against a live gear capture.
- Estimate gears for the TMOne Bay car from its observed RPM and road-speed ratios.
- Use road-speed and RPM estimates for stock Valley and Lagoon replays when the drivetrain samples agree. Keep confidence reduced for estimates based on road speed alone.
- Keep removed ghosts out of the viewer when the plugin reloads during the same race. Scan the live ghost list for instance IDs without rereading ghost metadata.
- Recover a recent replay save if ReplayInputs started after the run finished. The helper checks the save folder in batches only while catching up on an active capture.
- Skip finished captures already paired with a replay when the helper restarts.
- Show the loaded title, campaign context, detected vehicle context, and fetched leaderboard context in TM2's State tab.

## 1.5.0

- Resolve known TM2 vehicle leaderboard contexts with a single alternate lookup when the first spelling has no downloadable replays.
- Refresh the Auto leaderboard when the selected vehicle changes on the same map and the next run starts.
- Track title-managed ghosts for playback without re-adding them. Bulk removal only removes ghosts slopReplay++ added. The viewer keeps the fastest title-managed personal ghost and any personal ghost actively in use.
- Keep automatic replay loading idle during vehicle selection and read cached leaderboard telemetry one replay at a time when looking for a matching ghost.
- Estimate gears for additional models when replay samples show a usable standing start and coupled upshifts. Keep those estimates at reduced confidence.
- Arm a solo run from Playback to capture live gear changes. ReplayInputs pairs them with the saved replay and the HUD uses the verified recording for that file.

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

# slopReplay++ 1.9.0

Follow, pause, and scrub ghosts on live solo maps in TrackMania² (Maniaplanet 4) and Trackmania Turbo.

## Install

1. Install Openplanet for your game.
2. Close the game and copy the release `.op` into your Openplanet plugins folder as `slopReplay.op`.

   | Game | Plugins folder |
   | --- | --- |
   | TrackMania² | `%USERPROFILE%\Openplanet4\Plugins` |
   | Trackmania Turbo | `%USERPROFILE%\OpenplanetTurbo\Plugins` |

3. Start the game, press **F3**, and open **Plugins → slopReplay++**.

If upgrading from an older slopReplay++ build installed as `tm-ghosts2-0.7.2.op`, move that old package out of the Plugins folder first. To keep existing bookmarks, captured gear data and replay caches, rename its `PluginStorage/tm-ghosts2-0.7.2` directory to `slopReplay` before starting the new build. The new identity starts with default settings. Script consumers can import the `SlopReplay` namespace from the `slopReplay` dependency.

## Recorded inputs and Turbo replay loading

The release `.op` reads recorded inputs and vehicle samples directly from supported replays and cached ghosts. Speed, RPM, estimated gears, and recorded boost update when you pause or scrub. The wheel-slip row uses the recorded wheel motion when the replay has enough stable samples to estimate it.

## Review a run

- Use **Watch** on a ghost to follow it and open the scrubber. This works for leaderboard ghosts, saved replays, ManiaExchange, your PB and medal ghosts. If a ghost needs a fresh spawn mid-run, the scrubber offers **Restart run**.
- **Load → Leaderboard** shows up to 50 numbered records for the selected TM2 board. Turbo shows the fastest available friends' records. Choosing **Watch** downloads that replay.
- **Load → Saved replays** shows local `.Replay.Gbx` files for the current map, including Replays Enhanced subfolders. Select a replay to follow it. Use **Refresh** to rescan, **Browse files** to pick a file by path, or **Settings → slopReplay++ → Loading → Replays folder** to change the indexed folder.
- **Load → ManiaExchange** uses the TM2 ManiaExchange catalog for the exact map version you have open. Click **Fetch this map's replays** to check up to 10 results. The list is cached for 24 hours. **Load** downloads one replay and keeps a local copy for later.
- **Load → Medal ghosts** has Bronze, Silver, Gold, and Author or RTM. In Turbo's solo campaign, **STM** fetches the original Super Trackmaster replay for 199 maps. On #009 it loads Mebe12's 26.316 recreation. That ghost has no recorded inputs.
- In TM2 Envimix and Challenge titles, choose a car under **Load → Leaderboard → Vehicle leaderboard**. **Auto** uses the active car when the game exposes it. In **Nadeo Envimix**, choose the stock car by name, such as **CanyonCar (Official)**, and click **Fetch official records**. slopReplay++ requests up to ten records from the original Nadeo title and caches the list for 24 hours. **Watch** loads the selected replay. **ManiaExchange** is another source for runs on the same map. **Custom context** uses the exact name you enter.
- **Remove plugin ghosts** removes only the ghosts loaded through slopReplay++. The title pack still manages its own opponents and personal-best ghost.
- **Follow** selects the ghost to watch. If you select it before the run starts, it follows as soon as the ghost spawns. Choose a target like Bronze in the TM2 campaign menu or press Enter at Turbo's Insert Coin screen. You can leave your car at spawn. Use **Cam** to switch views. In TM2 you can also enter Cam 7 and Alt+left-click the ghost's car.
- In TM2 scripted solo and Turbo's solo campaign, use **Playback → Freeze start for ghost review** if the map switches cameras right at the start. Start the run once to get past the game's opening prompt. The extended countdown keeps the car at spawn while you review the ghost. Choose **Start fresh run** to return to driving.
- Enable **Playback → Show car names** to keep names above cars visible without the game's keyboard shortcut.
- **Pause**, drag the timeline, or use the step buttons to inspect a moment. The scrubber shows the ghost's playback time. The game's bottom timer continues to show the live run's time.
- TM2 can stop recording the car's movement partway through very long runs. Install and enable Replay Unlimiter before recording future long runs. You can still scrub the recorded inputs after the movement ends in an existing replay.
- **Details** has the input trace, **Compare splits**, and **Loop section**. To repeat a corner, mark it with **Set start here** and **Set end here**, then select **Play loop**.
- In **Details → Bookmarks**, give a replay position an optional label and add it. Select its timestamp to pause and jump back. Bookmarks are stored locally for the current replay.
- **Linked** applies pause, seeking, and playback speed to every started ghost. **Solo** controls just the selected ghost. **Sync** returns playback to the game clock.

## Spectate controller

While actively following a ghost, use these defaults:

| Control | Action |
| --- | --- |
| X / Square | Play or pause the ghost |
| D-pad left/right | Seek -/+1 second (hold to repeat) |
| D-pad down/up | Previous/next checkpoint, or -/+5 seconds without checkpoint data |
| LB/RB | Slower/faster playback |
| LT/RT | Seek -/+5 seconds (hold to repeat) |
| Left stick horizontal/vertical | Coarse/fine proportional seek |
| Right stick horizontal | Previous/next camera |
| L3 | Show/hide Details |
| R3 | Cycle numbered follow cameras; leave Free camera |

The right vertical axis and rewind action are unbound by default; both are configurable. Settings > slopReplay++ > Spectate controller lets you disable the controls, change bindings, deadzones and axis inversion. In Free camera, the game retains native stick axes. In Turbo the pad cycles numbered follow cameras only, so the right stick cannot accidentally enter Free or experimental chase. The controller status is shown while following a ghost.

Replay controls no longer check F3 visibility; mouse widgets depend on actual Openplanet input routing. During paused review on a numbered follow camera, Recover hidden pointer during replay temporarily keeps the native pointer visible for controller-to-mouse handoff. It restores the previous mode as soon as you resume or leave the follow camera; Free camera and normal driving are unaffected. This option can be disabled in Spectate settings. Native game menus and chat suspend replay actions. **Pause and Give Up remain native.** The game may still receive its own pad bindings; replay camera-follow does not exclusively own the controller. Turbo reserves its native Y/B reset actions by default. The follow-camera status reports whether the native target is bound, waiting or being temporarily overridden by a track camera. Assign conflicting bindings only if you intentionally accept both actions.

## Driving HUD

The HUD can show your inputs while driving and the ghost's inputs while reviewing. **Recorded inputs** indicates that the HUD is reading events from a replay file. Press **F3** and drag the input viewer to place it. Under **Settings → slopReplay++ → Driving HUD**, you can toggle individual readings, adjust size and colors, or turn on **Allow overlap with the timeline**. If Dashboard is also enabled, you can disable it from **Debug**.

The brake indicator shows the reversing pedal when the input display uses live or ghost vehicle samples. The replay viewer displays recorded input events directly when available. The HUD estimates ghost gears from available telemetry. Amber marks low confidence, mint marks high confidence, and white marks a gear supplied by the game or a gear capture. **G–** indicates that the available data could not support an estimate.

**Driving HUD → Show wheel slip** adds a fixed row for the four wheels in Turbo and TM2. It reads live slip while driving. **Slip est.** during replay playback measures the difference between rolling speed and forward speed when the replay supports that estimate. **Slide** shows the recorded sliding flags when only that information is available. A dash marks a wheel without a usable reading.

**Show steering spikes** adds the recorded analog spike rate to the HUD and replay **Details**. Digital steering and ghosts without recorded analog data have no recorded rate. In TM2, enable **Estimate spikes from ghost samples** under **Driving HUD** to try a sampled rate when recorded inputs are unavailable. The sampled rate appears with a tilde after a second of uninterrupted playback.

**Driving HUD → Show effect pop-ups** displays Turbo, Freewheeling, and the other effects exposed by each game. The badges stack above the input panel, or below it when the panel is near the top of the screen. The panel stays in place while badges come and go. During review, boost uses the recorded samples when available and other effects rely on the watched ghost's current game state.

The scrubber can hide during normal driving. Open the Openplanet overlay and move the pointer to the bottom center to show it again.

Older decoded telemetry caches are still read when available.

If you already have a `.gear.json` sidecar, keep it beside its original replay. The plugin verifies the replay checksum before displaying the captured gears.

### Contribute a gear capture

On a solo map, turn on **Debug → Record gears for my next replay** and finish a run. The plugin exports one JSON file with the map, finish time and recorded gear changes. Choose **Open capture folder** to find the file. Save the matching replay if you also want to share the driving inputs and vehicle samples.

## Credits

Based on Ghosts++ by XertroV. The upstream license is inside the `.op`.

The #009 recreation is by Mebe12 and comes from STM Ghost Injector.

The input pad follows Miss's Dashboard gamepad layout. [Dashboard source and license](https://github.com/codecat/tm-dashboard)

### Review PB losses

Use **Watch my PB** and load a comparison ghost on the same map. In the scrubber open **Details → Compare splits** and select that ghost. You can also watch the comparison ghost and select your PB as the reference. The top three losses appear automatically when both records are compatible.

- **Sector** is the PB's extra time since the previous crossing. **Cumulative** is its gap at the end of that sector. Both are PB minus comparison, even if you are watching the other ghost. Equal losses appear in race order.
- Click the sector name to play at half speed from one second before its start on the watched clock. **Linked** keeps ghosts on that clock. **Solo** changes only the watched ghost. Active looping stops, with both marks and all bookmarks preserved. Use the normal speed control to return to 1×.
- The original CP buttons still pause the two runs independently at their respective crossings. Those rows show watched time and cumulative gap to the selected reference.
- Ranking needs a known PB, matching map and title, compatible vehicle and complete ordered race splits. Crossings are paired by race order across laps. The result API does not identify physical checkpoint blocks, so identical crossing counts cannot prove identical paths on alternate-route maps. Input samples and speed estimates never supply checkpoint times.

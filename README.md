# slopReplay++ 1.7.0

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

## Enable recorded inputs and Turbo replay loading

The helper reads recorded inputs from available replay files. Turbo also uses it to load **Saved replays** and **STM** ghosts. Basic ghost playback works with just the `.op`.

The `.op` is also a ZIP archive. Open a separate copy with 7-Zip, or rename a copy to `.zip` to extract it with Windows. Keep the copy in Openplanet's Plugins folder as `.op`. Install the Windows .NET 8 SDK, then open PowerShell in the extracted folder. The first launch downloads dependencies and builds the helper. [Download the .NET 8 SDK](https://dotnet.microsoft.com/en-us/download/dotnet/8.0)

```powershell
.\replay-inputs\Start-ReplayInputs.ps1
```

The helper runs in the background. Run it again after restarting Windows. When you upgrade, the launcher replaces older ReplayInputs processes for the selected game. Add `-Game TM2` or `-Game Turbo` to start it for one game.

## Review a run

- Use **Watch** on a ghost to follow it and open the scrubber. This works for leaderboard ghosts, saved replays, ManiaExchange, your PB and medal ghosts. If a ghost needs a fresh spawn mid-run, the scrubber offers **Restart run**.
- **Load → Leaderboard** shows up to 50 numbered records for the selected TM2 board. Turbo shows the fastest available friends' records. Choosing **Watch** downloads that replay.
- **Load → Saved replays** shows local `.Replay.Gbx` files for the current map, including Replays Enhanced subfolders. Select a replay to follow it. Use **Refresh** to rescan, **Browse files** to pick a file by path, or **Settings → slopReplay++ → Loading → Replays folder** to change the indexed folder.
- **Load → ManiaExchange** uses the TM2 ManiaExchange catalog for the exact map version you have open. Click **Fetch this map's replays** to check up to 10 results. The list is cached for 24 hours. **Load** downloads one replay and keeps a local copy for later. Turbo needs the helper to open the downloaded files.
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

## Driving HUD

The HUD can show your inputs while driving and the ghost's inputs while reviewing. **Recorded inputs** indicates that the HUD is reading events from a replay file. Press **F3** and drag the input viewer to place it. Under **Settings → slopReplay++ → Driving HUD**, you can toggle individual readings, adjust size and colors, or turn on **Allow overlap with the timeline**. If Dashboard is also enabled, you can disable it from **Debug**.

The brake indicator shows the reversing pedal when the input display uses live or ghost vehicle samples. The replay viewer displays recorded input events directly when available. ReplayInputs estimates ghost gears from recorded RPM, speed and wheel rotation. Amber marks low confidence, mint marks high confidence, and white marks a gear supplied by the game or a gear capture. **G–** indicates that the available data could not support an estimate.

**Driving HUD → Show wheel slip** adds a fixed row for the four wheels. It reads live slip while driving. **Slip est.** during replay playback measures the difference between the wheel's rolling speed and the car's forward speed when a calibrated wheel size and grounded samples are available.

**Show steering spikes** adds the recorded analog spike rate to the HUD and replay **Details**. Digital steering and ghosts without recorded analog data have no recorded rate. In TM2, enable **Estimate spikes from ghost samples** under **Driving HUD** to try a sampled rate when recorded inputs are unavailable. The sampled rate appears with a tilde after a second of uninterrupted playback.

Enable **Driving HUD → Show effect pop-ups** to see Turbo, Freewheeling, and the other car effects supported by each game as they happen. The badges stack above the input panel, or below it when the panel is near the top of the screen. The panel stays in place while badges come and go. The pop-ups use the game's vehicle state while driving and recorded Turbo samples while reviewing a ghost with the updated ReplayInputs helper.

The scrubber can hide during normal driving. Open the Openplanet overlay and move the pointer to the bottom center to show it again.

For stock Canyon replays, the helper can also estimate some gears during straight braking with the rear wheels nearly locked. It requires consecutive samples to agree and uses a lower-confidence tint.

### Record gears for a saved replay

Start the bundled ReplayInputs helper. On a solo map, turn on **Debug → Record gears for my next replay**. Drive your next run and save it as usual within five minutes of finishing. In Turbo, use your replay-saving plugin. The switch turns itself off at the finish. A notification confirms when there's a ZIP ready to share, even with Debug closed.

To contribute a calibration run, choose **Open capture folder** and share `slopReplay-gear-capture.zip`. It contains the latest exported replay and its gear data. Use the ReplayInputs version included with this release. Each successful export replaces the previous share ZIP, while the original saved replays and gear sidecars remain in your replay folder.

The helper writes a small `.gear.json` file beside the first matching replay save. If the helper was closed, start it within five minutes of finishing so it can look for the recent save. Leave the companion file beside the replay and open the run from **Saved replays** to see captured gears in white. If you share the replay, include the companion file to preserve the captured gears. The helper checks the replay's SHA-256 before using the data. Capture is off until armed and records the next finish on that map, even if you restart along the way.

## Credits

Based on Ghosts++ by XertroV. The upstream license is inside the `.op`.

The #009 recreation is by Mebe12 and comes from STM Ghost Injector.

The input pad follows Miss's Dashboard gamepad layout. [Dashboard source and license](https://github.com/codecat/tm-dashboard)

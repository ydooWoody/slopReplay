# slopReplay++ 1.2

Follow, pause, and scrub ghosts on live solo maps in TrackMania² (Maniaplanet 4) and Trackmania Turbo.

## Install

1. Install Openplanet for your game.
2. Close the game and copy the release `.op` into your Openplanet plugins folder as `tm-ghosts2-0.7.2.op`. That filename lets Openplanet find the plugin's settings and replay cache on upgrades.

   | Game | Plugins folder |
   | --- | --- |
   | TrackMania² | `%USERPROFILE%\Openplanet4\Plugins` |
   | Trackmania Turbo | `%USERPROFILE%\OpenplanetTurbo\Plugins` |

3. Start the game, press **F3**, and open **Plugins → slopReplay++**.

## Enable recorded inputs and Turbo replay loading

The helper reads recorded inputs from available replay files. Turbo also uses it to load **Saved replays** and **STM** ghosts. Basic ghost playback works with just the `.op`.

The `.op` is also a ZIP archive. Open a separate copy with 7-Zip, or rename a copy to `.zip` to extract it with Windows. Keep the copy in Openplanet's Plugins folder as `.op`. Install the Windows .NET 8 SDK, then open PowerShell in the extracted folder. The first launch downloads dependencies and builds the helper. [Download the .NET 8 SDK](https://dotnet.microsoft.com/en-us/download/dotnet/8.0)

```powershell
.\replay-inputs\Start-ReplayInputs.ps1
```

The helper runs in the background. Run it again after restarting Windows. If you are upgrading with an older helper running, close its `ReplayInputs.exe` processes in Task Manager before launching this version. Add `-Game TM2` or `-Game Turbo` to start it for one game.

## Review a run

- **Load** adds your PB, a map record, or a medal ghost. If a ghost is queued, restart the run to bring it onto the track. In Turbo's solo campaign, **STM** fetches the original Super Trackmaster replay for 199 maps. On #009 it loads Mebe12's 26.316 recreation. That ghost has no recorded inputs.
- **Saved replays** shows local `.Replay.Gbx` files for the current map, including Replays Enhanced subfolders. Select a replay to follow it. Use **Refresh** to rescan, or choose a different folder under **Settings → slopReplay++ → Loading → Replays folder**.
- **Follow** selects the ghost to watch. Use **Cam** to switch views. In TM2 you can also enter Cam 7 and Alt+left-click the ghost's car.
- In Turbo, use **Playback → Freeze start for ghost review** if the map forces a camera right at the start. Your car stays at spawn during the extended countdown, and you can review the ghost with Cam 1, 2, or 3.
- **Pause**, drag the timeline, or use the step buttons to inspect a moment. The scrubber shows the ghost's playback time. The game's bottom timer continues to show the live run's time.
- **Details** has the input trace, **Compare splits**, and **Loop section**. To repeat a corner, mark it with **Set start here** and **Set end here**, then select **Play loop**.
- **Linked** applies pause, seeking, and playback speed to every started ghost. **Solo** controls just the selected ghost. **Sync** returns playback to the game clock.

## Driving HUD

The HUD can show your inputs while driving and the ghost's inputs while reviewing. **Recorded inputs** indicates that the HUD is reading events from a replay file. Live driving uses VehicleState. Choose visibility, position, size, and colors under **Settings → slopReplay++ → Driving HUD**. If Dashboard is also enabled, you can disable it in Openplanet to show one input HUD.

The scrubber can hide during normal driving. Open the Openplanet overlay and move the pointer to the bottom center to show it again.

## Credits

Based on Ghosts++ by XertroV. The upstream license is inside the `.op`.

The #009 recreation is by Mebe12 and comes from STM Ghost Injector.

The input pad follows Miss's Dashboard gamepad layout. [Dashboard source and license](https://github.com/codecat/tm-dashboard)

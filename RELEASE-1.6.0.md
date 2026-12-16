# slopReplay++ 1.6.0

- Click **Watch** on the ghost you want. This selects it and opens the scrubber. The same action is available on leaderboard rows, saved replays, ManiaExchange, your PB, and medal ghosts. If the game needs to spawn the ghost, the scrubber shows the restart prompt.
- Enable **Show wheel slip** under **Settings → slopReplay++ → Driving HUD** for all four wheels. The HUD reads game telemetry when you drive and labels slip derived from replay samples as estimated.
- The replay helper now recognizes the Envimix Valley item and can fill more gaps in gear telemetry. Gear color still reflects the strength of the evidence. Availability varies by replay and vehicle.

## Install

Close the game and copy `slopReplay.op` into `%USERPROFILE%\Openplanet4\Plugins` for TrackMania² or `%USERPROFILE%\OpenplanetTurbo\Plugins` for Turbo. If upgrading from a build with the old `tm-ghosts2-0.7.2.op` filename, see the migration steps in the README before starting the game.

Restart the bundled ReplayInputs helper from the 1.6.0 package for recorded inputs, replay gear and slip estimates, and Turbo saved replays. See the README for the launch command and .NET requirement.

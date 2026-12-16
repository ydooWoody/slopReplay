# slopReplay++ 1.5.5

For TrackMania 2 / ManiaPlanet 4 and Trackmania Turbo.

- Gear capture lives under **Debug → Contribute gear data**. Arm one run and save the replay. **Open capture folder** reveals one ZIP containing the latest exported replay and its gear data. Update ReplayInputs from this release to create the ZIP.
- The input HUD has separate colors for its outlines and arrows. Car names are off by default and can be enabled in settings.
- The main window starts smaller. Existing installs can use **Debug → Reset window size**. Time controls and scrubbing share a settings group, and spectator camera defaults stay separate from in-session camera changes.
- Numbered ghost cameras use direct chase in the known Challenge title packs. TrafficCar now has a calibrated gear estimate for replays without a gear capture.
- The updater checks this GitHub repository and links directly to the installable package.

To update, close the game and replace `tm-ghosts2-0.7.2.op` in your Openplanet Plugins folder with the attached file. The replay decoder and its setup instructions are included in the package.

See [CHANGELOG.md](CHANGELOG.md) for earlier releases.

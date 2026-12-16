# slopReplay++ 1.6.1

This update improves ghost gear estimates in TrackMania², especially for Canyon and the 1UP Desert, Island, Rally, and Snow cars. Island's higher-speed fourth gear is now recognized. The helper also uses wheel rotation and throttle to estimate top gear when a replay's RPM reading reaches its ceiling. Short jumps and launches can retain a lower-confidence estimate where the surrounding samples support one.

Some long runs still have gaps around reversing, loss of wheel contact, and low-RPM sections. Replays with captured gears continue to use those readings when available.

## Update

Close the game and replace `slopReplay.op` in your Openplanet Plugins folder. Extract a separate copy of this release and run its `replay-inputs\Start-ReplayInputs.ps1` to update the helper and refresh cached estimates. See the README for install paths and the .NET requirement.

Live smoke tests covered Canyon ghost playback and scrubbing in TrackMania² and saved-replay loading and scrubbing on Turbo #156. See the changelog for earlier releases.

# slopReplay++ 1.7.1

This patch fixes 13 compilation errors on Trackmania Turbo with Openplanet 1.27.5.

- The driving HUD reads live boost and freewheel from the player car. Wheel slip still comes from VehicleState.
- Ghost playback and RPM use the read functions available on Turbo. TM2 keeps its existing read functions.
- The Dashboard toggle now calls the supported disable method on Turbo.

Install from slopMarket or close the game and replace slopReplay.op in your Openplanet Plugins folder.

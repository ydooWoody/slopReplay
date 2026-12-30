# slopReplay++ 1.8.0

Find the three sectors where your PB lost the most time, even on a run you won overall.

1. Choose **Watch my PB** and load a comparison ghost on the same map.
2. Open **Details → Compare splits** and select the other ghost. **Sector** shows time lost since the previous crossing. **Cumulative** shows your total gap at that point.
3. Click a sector to start playback at 0.5× with up to one second of lead-in. **Linked** moves the ghosts together. **Solo** moves only the ghost you’re watching.

Review stops an active loop and keeps your loop marks and bookmarks. The usual checkpoint buttons still jump and pause.

Rankings use recorded crossing times in race order, including laps. Equal losses stay in race order. Where the game supplies no checkpoint block IDs, alternate routes with identical crossing counts can’t be distinguished. Missing or incompatible records may prevent ranking.

Install from slopMarket or close the game and replace slopReplay.op in your Openplanet Plugins folder.

![Stadium E05 showing the three largest PB losses against the Author ghost on laps 14 and 15](https://raw.githubusercontent.com/ydooWoody/slopReplay/v1.8.0/docs/sector-losses.jpg)

**Test coverage** — Verified ranked losses and half-speed seeking in Linked and Solo on ManiaPlanet. The plugin loaded in Trackmania Turbo under Openplanet 1.29.20. Sector seeking in Turbo remains unverified in game.

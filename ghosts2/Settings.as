[Setting hidden]
bool S_ShowWindow = true;

[Setting category="Updates" name="Check GitHub for a new release" description="At most once every 24 hours, ask the GitHub releases API whether a newer slopReplay++ has been published, and say so in the window if there is one."]
bool S_CheckForUpdates = true;

// Unix seconds of the last check *attempt*, as a string: Openplanet settings have no int64 type and the
// value does not fit an int. Persisted so the daily gate survives restarts and reloads.
[Setting hidden]
string S_UpdateLastCheck = "0";

[Setting hidden]
string S_UpdateSource = "";

[Setting hidden]
string S_UpdateLatestVersion = "";

[Setting hidden]
string S_UpdateLatestUrl = "";

[Setting hidden]
string S_UpdateDownloadUrl = "";

[Setting hidden]
string S_UpdateDismissedVersion = "";

// The version the user has already been notified about, so an update they chose not to install does not
// pop a notification again every day.
[Setting hidden]
string S_UpdateNotifiedVersion = "";

[Setting category="Loading" name="Replays folder" description="Optional override. Saved replays scans the game's Replays folder by default, including Replays Enhanced subfolders."]
string S_ReplaysFolder = "";

[Setting category="Loading" name="Additional saved replays folder" description="Optional folder to scan alongside the main replay folder. Only replays that match the current map are listed."]
string S_AdditionalReplaysFolder = "";

[Setting category="Leaderboard" name="Zone" description="Leaderboard zone passed to MapLeaderBoard_GetPlayerList, e.g. World or a zone path"]
string S_LeaderboardZone = "World";

[Setting category="Leaderboard" name="Records per page" min=1 max=50 description="Caps the list of records shown at once. A replay downloads when you choose it."]
uint S_LeaderboardCount = 50;

[Setting category="Spectate" name="Show car names" description="Keep in-game car names visible without using the game's keyboard toggle."]
bool S_KeepCarNamesVisible = false;

[Setting category="Loading" name="Show only .Replay.Gbx / .Ghost.Gbx" description="Uncheck to list every file in the folder."]
bool S_FilterGhostFiles = true;

[Setting category="Loading" name="List game-provided medal ghosts" description="Include built-in medal opponents in Ghosts and Playback. You can always choose a medal under Load."]
bool S_ListNativeMedals = false;

[Setting category="Loading" name="Load my PB when I enter a map" description="Ghosts++ behaviour: put your own best run on the track by itself, once per map, so you have something to race without opening this window. Skipped when your ghost is already in the race (the campaign card's PERSONAL RECORD loads it too) and in the legacy solo playground, which refuses added ghosts. It never notifies - the Ghosts tab and the status line say what happened."]
bool S_AutoLoadPB = true;

[Setting category="Loading" name="Allow ghosts from other maps" description="Off: a replay the game's replay index says was driven on a different map is refused, because its racing line does not fit the track you are on. On: load it anyway (it is a good way to watch a ghost drive through the scenery). Replays the index has never seen always load - slopReplay++ only refuses a map it can positively identify as the wrong one."]
bool S_AllowOtherMapGhosts = false;

enum RespawnOnAdd {
    Never = 0,
    UnlessMidLap = 1,
    Always = 2,
}

[Setting category="Loading" name="Restart the run when a ghost is added" description="A ghost only starts playing when you (re)spawn: RaceGhost_Add puts it in the race's pending add list and the engine builds its playback record at the next spawn. 'Unless mid-lap' restarts you normally but leaves a lap alone once you have crossed a checkpoint - the Ghosts tab offers a Restart button instead."]
RespawnOnAdd S_RespawnOnAdd = RespawnOnAdd::UnlessMidLap;

[Setting category="Loading" name="Restart countdown (ms)" min=0 max=5000 description="Countdown before your car starts again after slopReplay++ restarts the run for a newly added ghost."]
uint S_RespawnOnAddDelayMs = 1200;

[Setting category="Auto re-add" name="Re-add ghosts the mode removes" description="LocalTimeAttackBase2 calls RaceGhost_RemoveAll() on phase changes; this puts our ghosts back."]
bool S_AutoReAdd = true;

[Setting category="Auto re-add" name="Scan interval (ms)" min=250 max=10000]
uint S_ScanIntervalMs = 1000;

[Setting category="Auto re-add" name="Give up after N failed re-adds" min=1 max=20 description="Stops an add/remove fight if the ghost never shows up in RaceGhosts."]
uint S_MaxReAddAttempts = 5;

[Setting category="Scrubber" name="Enable pause / seek / speed" description="Writes the ghost's StartTime in the engine's race-ghost record (script modes only). Turn off if a game update moves the structure."]
bool S_TimeControl = true;

[Setting category="Scrubber" name="Scrubber step (ms)" min=10 max=5000 description="Step size of the scrubber's back/forward buttons at 1x speed; scales with playback speed (min 1 ms)."]
uint S_ScrubStepMs = 100;

[Setting category="Scrubber" name="Lock all ghosts by default" description="Start with the padlock on: the scrubber drives every ghost together and keeps them in sync (toggle on the scrubber)."]
bool S_ScrubLockDefault = true;

[Setting category="Scrubber" name="Show during the race countdown" description="Ghosts++ behaviour: the scrubber is visible while a ghost is loaded and the race has not started yet, hides once you start driving."]
bool S_ScrubShowBeforeStart = true;

[Setting category="Scrubber" name="Auto-hide" description="Hide the scrubber while driving; it comes back while spectating or when the mouse hovers its area (and stays for the hide delay)."]
bool S_ScrubAutoHide = true;

[Setting category="Scrubber" name="Hide delay (ms)" min=0 max=10000 description="How long the scrubber stays visible after the mouse leaves it."]
uint S_ScrubHideDelayMs = 1500;

[Setting category="Spectate" name="Set ForceSpectator" description="Puts the local player into spectator so the forced target is actually followed."]
bool S_SpectateForceSpectator = true;

[Setting category="Spectate" name="Restart when you stop spectating" description="Restarting is the reliable way to end the engine's spectator camera clip (it is what Ghosts++ does). 'Unless mid-lap' does that, except while you are actually driving a lap - there slopReplay++ releases the clip itself so your lap survives."]
RespawnOnAdd S_SpectateRespawnOnStop = RespawnOnAdd::UnlessMidLap;

[Setting category="Spectate" name="Respawn delay (ms)" min=0 max=5000 description="Countdown before your car starts again after 'Stop spectating'."]
uint S_SpectateRespawnDelayMs = 1500;

[Setting category="Spectate" name="Camera hook (classic race)" description="Hook the camera target resolver so the chase cam follows the spectated ghost in the classic campaign race too (the engine ignores SpectatorForcedTarget there)."]
bool S_CameraHook = true;

[Setting category="Spectate" name="Default spectator view" min=0 max=2 description="0 is Replay, 1 uses Cam 1–3, and 2 is Free. The scrubber's Cam menu names each option."]
uint S_SpectateCameraType = 0;

[Setting category="Spectate" name="Default numbered camera" min=1 max=3 description="Numbered camera used while following a ghost. You can also select Cam 1, Cam 2 or Cam 3 from the scrubber."]
uint S_SpectateFollowCam = 1;

#if TURBO
[Setting category="Spectate" name="Default spectator camera" description="Camera used while following a ghost. Use the scrubber's Cam menu to pick from the cameras available on this map."]
string S_TurboSpectateCam = "Cam 1";
[Setting category="Spectate" name="Show experimental chase cameras"]
bool S_ShowExperimentalChase = false;
#endif

[Setting category="Spectate" name="Also set UISequence = EndRound" description="Mirrors Nadeo's StartReplaySequence(). May fight the running mode script; off by default."]
bool S_SpectateEndRoundSequence = false;

#if MP4 || TURBO
[Setting category="Driving HUD" name="Show during ghost review"]
bool S_ShowGhostInputs = true;
[Setting category="Driving HUD" name="Show while driving"]
bool S_ShowDrivingHud = true;
[Setting category="Driving HUD" name="Show steering and pedals"]
bool S_DrivingHudInputs = true;
[Setting category="Driving HUD" name="Show steering percentage"]
bool S_DrivingHudSteerPercent = true;
[Setting category="Driving HUD" name="Show speed"]
bool S_DrivingHudSpeed = true;
[Setting category="Driving HUD" name="Show gear" description="Estimated ghost gears use amber for low confidence and mint for high confidence. Direct readings are white."]
bool S_DrivingHudGear = true;
[Setting category="Driving HUD" name="Show RPM number"]
bool S_DrivingHudRpm = true;
[Setting category="Driving HUD" name="Show RPM bar"]
bool S_DrivingHudRpmBar = true;
[Setting category="Driving HUD" name="Show wheel slip" description="Shows slip at each wheel. Replay values are estimated from wheel rotation and forward speed when available."]
bool S_DrivingHudWheelSlip = false;
[Setting category="Driving HUD" name="Show input source"]
bool S_DrivingHudSource = true;
[Setting category="Driving HUD" name="Show steering spikes" description="Show the recorded analog steering spike rate in the HUD and replay Details."]
bool S_DrivingHudSpikes = true;

[Setting category="Driving HUD" name="Color spike rate" description="Shade the spike count from neutral through amber and red as spikes per second increase."]
bool S_DrivingHudSpikeColors = false;
[Setting category="Driving HUD" name="Show effect pop-ups" description="Show active driving effects and recorded Turbo boosts beneath the input display."]
bool S_DrivingHudEffects = false;
[Setting category="Driving HUD" name="Drag HUD with mouse" description="With the Openplanet overlay open (F3), grab the input arrows or telemetry panel to move the HUD."]
bool S_DrivingHudMouseDrag = true;
[Setting category="Driving HUD" name="Allow overlap with the timeline" description="Keep the input HUD where you placed it even when the replay timeline is in the same area."]
bool S_DrivingHudOverlapTimeline = false;
[Setting category="Driving HUD" name="Horizontal position" min=0 max=1 description="0 is the left edge and 1 is the right edge."]
float S_DrivingHudX = 0.08f;
[Setting category="Driving HUD" name="Vertical position" min=0 max=1 description="0 is the top edge and 1 is the bottom edge."]
float S_DrivingHudY = 0.80f;
[Setting category="Driving HUD" name="Size" min=0.6 max=1.5]
float S_DrivingHudScale = 1.0f;
[Setting category="Driving HUD" name="Active input" color]
vec4 S_DrivingHudActive = vec4(1.0f, 0.2f, 0.6f, 1.0f);
[Setting category="Driving HUD" name="Input outlines" color]
vec4 S_DrivingHudOutline = vec4(0.97f, 0.98f, 1.0f, 1.0f);
[Setting category="Driving HUD" name="Pedal arrows and steering text" color]
vec4 S_DrivingHudArrows = vec4(0.97f, 0.98f, 1.0f, 1.0f);
[Setting category="Driving HUD" name="Inactive input fill" color]
vec4 S_DrivingHudIdle = vec4(0.0f, 0.0f, 0.0f, 0.7f);
[Setting category="Driving HUD" name="Input outline thickness" min=0.5 max=5]
float S_DrivingHudOutlineWidth = 2.25f;
[Setting category="Driving HUD" name="Telemetry background" color]
vec4 S_DrivingHudBackground = vec4(0.035f, 0.055f, 0.086f, 0.85f);
[Setting category="Scrubber" name="Show recorded input trace" description="Show steering direction and braking over the full run beneath the scrubber."]
bool S_ShowRecordedInputTrace = true;
#endif


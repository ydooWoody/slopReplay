// Spectating a race ghost = writing its RaceGhost_Add MwId into CGamePlaygroundUIConfig.
// Nadeo's UISequences::SetReplayGhostFocus does exactly this (plus camera type / UISequence).

bool g_specActive = false;
uint g_specInstId = 0;
PluginGhost@ g_specQueued;
string g_specQueuedMap;
uint g_specRewindAt;
uint g_specQueuedAt;
int g_specQueuedSeek = -1;
#if TURBO
uint g_specQueueRaceTime;
uint64 g_specQueueLastTickAt;
uint g_specQueueMobil;
int g_specQueuePlayerStart;
uint64 g_specQueueRecord;
uint64 g_specQueueGhostNod;
uint64 g_specQueueMobilReadyAt;
uint64 g_specAttachedAt;
const uint TurboWatchVehicleSettleMs = 250;
#endif
uint g_spectateCameraType = 0;
uint g_spectateFollowCam = 1;
string g_turboSpectateCam = "Cam 1";
uint g_lastDefaultCameraType = 0xffffffff;
uint g_lastDefaultFollowCam = 0xffffffff;
string g_lastDefaultTurboCam;

void Spectate_SyncDefaultCameras() {
#if TURBO
    if (g_lastDefaultTurboCam == S_TurboSpectateCam
        && (S_ShowExperimentalChase || !TurboChase_IsMode(g_turboSpectateCam))) return;
    g_lastDefaultTurboCam = S_TurboSpectateCam;
    g_turboSpectateCam = S_TurboSpectateCam.Length == 0
        || (!S_ShowExperimentalChase && TurboChase_IsMode(S_TurboSpectateCam)) ? "Cam 1" : S_TurboSpectateCam;
#else
    if (g_lastDefaultFollowCam != S_SpectateFollowCam) {
        g_lastDefaultFollowCam = S_SpectateFollowCam;
        g_spectateFollowCam = Math::Clamp(S_SpectateFollowCam, 1, 3);
    }
    if (g_lastDefaultCameraType != S_SpectateCameraType) {
        g_lastDefaultCameraType = S_SpectateCameraType;
        Spectate_SetCameraType(S_SpectateCameraType > 2 ? 1 : S_SpectateCameraType);
    }
#endif
}

#if MP4
bool Spectate_IsChallengeTitle() {
    auto app = App();
    if (app is null || app.ManiaPlanetScriptAPI is null || app.ManiaPlanetScriptAPI.LoadedTitle is null) return false;
    string title = app.ManiaPlanetScriptAPI.LoadedTitle.TitleId.ToLower();
    return title == "challenge_campaign@bigbang1112" || title == "challenge_stadium_campaign@bigbang1112"
        || title == "challenge@bigbang1112" || title == "challenge_stadium@bigbang1112"
        || title == "nadeo_1up_campaign@bigbang1112" || title == "the_sparkstedition_challenge@sparkster";
}
#endif

CTrackManiaRace@ g_namesRace;
bool g_namesPrevious;

void GhostNames_Restore() {
    if (g_namesRace is null) return;
    g_namesRace.ForceDisplayNames = g_namesPrevious;
    @g_namesRace = null;
}

void GhostNames_Update() {
    auto race = S_KeepCarNamesVisible ? CurrentRace() : null;
    if (race !is g_namesRace) {
        GhostNames_Restore();
        @g_namesRace = race;
        if (race !is null) g_namesPrevious = race.ForceDisplayNames;
    }
    if (race !is null && !race.ForceDisplayNames) race.ForceDisplayNames = true;
}

// Saved UI config so "Stop spectating" is reversible.
bool g_specSaved = false;
uint g_specPrevTarget = 0;
uint g_specPrevCamType = 0;
bool g_specPrevForceSpectator = false;
CGamePlaygroundUIConfig::EUISequence g_specPrevSequence = CGamePlaygroundUIConfig::EUISequence::None;
#if TURBO
// Turbo picks the active camera by index into the terminal's ManagedCams, so leaving a ghost has to put the
// player's camera back where it was - nothing else restores it.
bool g_specPrevTurboCamSaved = false;
uint g_specPrevTurboCam = 0;
#endif


void Spectate_Queue(PluginGhost@ ghost) {
#if TURBO
    if (TurboWatchLog_Active() && ghost !is null) {
        TurboWatchLog_Step("Watch requested | map: " + CurrentMapUid() + " | instance: " + ghost.instId
            + " | finish ms: " + ghost.raceTime + " | native ghost: " + ghost.adopted + " | in race: " + ghost.inRace);
    }
#endif
    if (ghost is null || ghost.gaveUp) return;
#if TURBO
    if (ghost.engine && TimeCtl_GhostTime(ghost) < 0) {
        for (uint medal = 1; medal <= 3; medal++) {
            if (ghost.raceTime != 0 && int(ghost.raceTime) == Turbo_MedalTime(medal)) {
                Load_Medal(medal, true);
                return;
            }
        }
    }
#endif
    if (ghost.instId == 0) {
        SetStatus("This ghost has no active playback. Select it from Load or the game's ghost picker.", true);
        return;
    }
    if (g_specActive && g_specInstId != ghost.instId) Spectate_StopEx(false);
    Scrubber_Open(ghost);
    @g_specQueued = ghost;
    g_specQueuedSeek = -1;
    g_specQueuedMap = CurrentMapUid();
    g_specRewindAt = 0;
    g_specQueuedAt = Time::Now;
#if TURBO
    g_specQueueRaceTime = RaceNow();
    g_specQueueLastTickAt = Time::Now;
    g_specQueueMobil = 0;
    g_specQueueMobilReadyAt = 0;
    TurboWatchLog_Queue(ghost);
#endif
}

bool Spectate_AtFinish(PluginGhost@ ghost) {
    if (ghost is null || ghost.raceTime == 0 || ghost.raceTime >= 0x7fffffff) return false;
    return TimeCtl_EngineGhostTime(ghost) >= int(ghost.raceTime);
}

bool Spectate_CountdownActive() {
    auto rules = CurrentRules();
    auto player = LocalPlayer();
    return rules !is null && player !is null && player.RaceStartTime > int(rules.Now);
}

bool Spectate_QueuedCanRestart() {
    if (g_specQueued is null || !Race_RunStarted() || InGameMenuOpen() || CurrentRules() is null
        || Spectate_CountdownActive() || CamTarget_WhyNotReady().Length > 0) return false;
    if (g_specRewindAt != 0 && Time::Now - g_specRewindAt < 1200) return false;
    if (!CamTarget_GhostHasVis(g_specQueued) || Spectate_AtFinish(g_specQueued)) return true;
#if TURBO
    return Time::Now - g_specQueuedAt >= 1200 && TurboGhostMobilId(g_specQueued.instId) == 0;
#else
    return false;
#endif
}

void Spectate_RestartQueued() {
    if (!Spectate_QueuedCanRestart()) return;
    if (Ghosts_RestartForAdds()) g_specRewindAt = Time::Now;
}

void Spectate_UpdateQueue() {
#if TURBO
    // Give Up and target changes can keep the same map and ghosts while tearing down the live run.
    // Release control before the clock and camera updates can write into the preview.
    if (g_specActive && !Race_RunStarted() && !CountdownReview_Active()) {
        auto ghost = Ghosts_FindByInstId(g_specInstId);
        TurboWatchLog_Step("Live run ended during Watch; releasing control before the preview");
        TimeCtl_ReleaseAll();
        // The game owns the new UI sequence and camera selection. Clear only our bindings.
        Spectate_Reset();
        if (ghost !is null && ghost.inRace && !ghost.gaveUp) Spectate_Queue(ghost);
        return;
    }
#endif
    if (g_specQueued is null) return;
#if TURBO
    TurboWatchLog_Once("Processing follow queue");
#endif
    if (CurrentMapUid() != g_specQueuedMap || g_scrubGhost !is g_specQueued || g_specQueued.gaveUp) {
        @g_specQueued = null;
        return;
    }
    if (!g_specQueued.inRace || InGameMenuOpen() || CamTarget_WhyNotReady().Length > 0 || UiAll() is null
#if TURBO
        || (!Race_RunStarted() && !CountdownReview_Active())
#endif
    ) {
#if TURBO
        g_specQueueMobilReadyAt = 0;
        TurboWatchLog_Once("Waiting for active ghost, race UI, and camera outside the pause menu");
#endif
        return;
    }
#if MP4 || TURBO
    // The title can replace the PB's playback record during the countdown.
    // Attach after the normal spawn has settled, or during explicit frozen-start review.
    if (!CountdownReview_Active() && (Spectate_CountdownActive() || g_spawnForAddAt != 0)) {
#if TURBO
        g_specQueueMobilReadyAt = 0;
        TurboWatchLog_Once("Waiting for countdown or pending spawn");
#endif
        return;
    }
#endif
    if (TimeCtl_Available() && TimeCtl_GhostTime(g_specQueued) < 0) {
#if TURBO
        g_specQueueMobilReadyAt = 0;
        TurboWatchLog_Once("Waiting for engine playback time");
#endif
        return;
    }
#if TURBO
    if (!TurboPlaybackReadyForControl()) {
        g_specQueueMobilReadyAt = 0;
        TurboWatchLog_Once("Waiting for spawned player and countdown");
        return;
    }
    // The campaign pause menu is not always reported to the script API.
    // Wait for a race tick before switching to the ghost camera.
    uint raceTime = RaceNow();
    if (raceTime == g_specQueueRaceTime) return;
    // A stalled game clock can outlast the wall-clock settle period.
    if (raceTime < g_specQueueRaceTime || Time::Now - g_specQueueLastTickAt >= TurboWatchVehicleSettleMs)
        g_specQueueMobilReadyAt = 0;
    g_specQueueRaceTime = raceTime;
    g_specQueueLastTickAt = Time::Now;
    auto player = LocalPlayer();
    GhostSlot slot;
    if (player is null || !TimeCtl_Resolve(g_specQueued, slot) || !slot.started || slot.ghostNod == 0) {
        g_specQueueMobilReadyAt = 0;
        TurboWatchLog_Once("Waiting for a started ghost playback record");
        return;
    }
    int playerStart = player.RaceStartTime;
    uint mobil = TurboGhostMobilId(g_specQueued.instId);
    if (g_specQueueMobilReadyAt == 0 || mobil != g_specQueueMobil || playerStart != g_specQueuePlayerStart
        || slot.rec != g_specQueueRecord || slot.ghostNod != g_specQueueGhostNod) {
        g_specQueueMobil = mobil;
        g_specQueuePlayerStart = playerStart;
        g_specQueueRecord = slot.rec;
        g_specQueueGhostNod = slot.ghostNod;
        g_specQueueMobilReadyAt = Time::Now + TurboWatchVehicleSettleMs;
        if (TurboWatchLog_Active())
            TurboWatchLog_Step("Waiting for playback identity to settle | instance: " + slot.instId
                + " | record: " + Text::FormatPointer(slot.rec) + " | mobil: " + mobil + " | start: " + playerStart);
        return;
    }
    if (Time::Now < g_specQueueMobilReadyAt) return;
#endif
    if (Spectate_AtFinish(g_specQueued)) {
#if TURBO
        TurboWatchLog_Once("Ghost at finish; attempting rewind");
#endif
        // The race may still have the record after the camera target has disappeared.
        // Try the existing clock first so watching a finished run need not restart yours.
        if (g_specRewindAt == 0 && TimeCtl_Seek(g_specQueued, 0)) {
            g_specRewindAt = Time::Now;
            TimeCtl_SetPaused(g_specQueued, false);
        }
        return;
    }
    if (!CamTarget_GhostHasVis(g_specQueued)) return;
#if TURBO
    if (mobil == 0) return;
    // A title-owned ghost can be anywhere in the lap when Watch is clicked.
    // Start it from the first frame before attaching a new camera, unless
    // the viewer already placed the ghost at a specific playback position.
    if (TimeCtl_Available() && g_specQueued.adopted && !g_specQueued.Controlled() && g_specRewindAt == 0
        && TimeCtl_EngineGhostTime(g_specQueued) > 1000) {
        TurboWatchLog_Once("Requesting rewind before camera attachment");
        if (TimeCtl_Seek(g_specQueued, 0)) {
            g_specRewindAt = Time::Now;
            TurboWatchLog_Step("Rewind accepted");
            return;
        }
    }
    TurboWatchLog_Step("Vehicle ready | mobil ID: " + mobil);
#endif
    Spectate_Attach(g_specQueued.instId);
}

string Spectate_QueuedHint() {
    if (InGameMenuOpen()) return "Resume the game to watch the selected ghost.";
    if (Spectate_CountdownActive()) return "Watching will start after the countdown.";
    if (Race_RunStarted()) {
        string reason = CamTarget_WhyNotReady();
        if (reason.Length > 0) return reason + ".";
        if (Spectate_QueuedCanRestart()) return "Restart the run to watch this ghost.";
        return "Waiting for the selected ghost to appear.";
    }
#if TURBO
    return "Follow queued. At Insert Coin, press Enter. You can leave the car at spawn.";
#else
    return "Follow queued. Choose a campaign target such as Bronze. You can leave the car at spawn.";
#endif
}

// Challenge Campaign drops the followed vehicle when its replay runs past the
// finish. Hold a pose just before the finish while slopReplay owns the camera.
bool Spectate_HoldChallengeFinish(PluginGhost@ pg) {
#if MP4
    if (pg is null || !pg.inRace || pg.raceTime <= 100 || pg.raceTime >= 0x7fffffff
        || TimeCtl_GhostTime(pg) < int(pg.raceTime) || !Spectate_IsChallengeTitle()) return false;
    if (!TimeCtl_Seek(pg, pg.raceTime - 100)) return false;
    TimeCtl_SetPaused(pg, true);
    return true;
#else
    return false;
#endif
}

bool Spectate_Start(uint instId) {
    if (instId == 0) return false;
#if TURBO
    auto ghost = Ghosts_FindByInstId(instId);
    if (ghost is null || ghost.gaveUp) return false;
    if (g_specActive && g_specInstId == instId) return true;
    Spectate_Queue(ghost);
    return g_specQueued is ghost;
#else
    return Spectate_Attach(instId);
#endif
}

bool Spectate_Attach(uint instId) {
    if (instId == 0) return false;
#if TURBO
    TurboWatchLog_BeginFollow();
    TurboWatchLog_Step("Spectate start | instance: " + instId + " | camera: " + g_turboSpectateCam);
#endif
    auto pg = Ghosts_FindByInstId(instId);
    if (S_CameraHook && pg !is null && pg.inRace && !Race_RunStarted() && !CamTarget_GhostHasVis(pg)) {
        Spectate_Queue(pg);
        return false;
    }
    string camWhy = CamTarget_WhyNotReady();
    if (camWhy.Length > 0) {
        g_status = camWhy + ".";
        warn("slopReplay++: " + g_status);
        return false;
    }
    auto ui = UiAll();
    if (ui is null) return false;
    Spectate_HoldChallengeFinish(pg);
    if (!CamTarget_GhostHasVis(pg)) {
        g_status = pg !is null && TimeCtl_GhostTime(pg) >= 0
            ? "Ghost has finished: seek it back (or respawn) before spectating."
            : "Ghost has no playback yet: respawn (start the race) so it is spawned, then spectate.";
        warn("slopReplay++: " + g_status);
        return false;
    }

    if (!g_specSaved) {
#if !TURBO
        g_specPrevTarget = ui.SpectatorForcedTarget.Value;
        g_specPrevCamType = ui.SpectatorForceCameraType;
        g_specPrevForceSpectator = ui.ForceSpectator;
#endif
        g_specPrevSequence = ui.UISequence;
        g_specSaved = true;
#if TURBO
        auto master = TurboCamsMaster();
        if (master !is null) { g_specPrevTurboCam = master.CurrentCam; g_specPrevTurboCamSaved = true; }
#endif
    }

#if !TURBO
    ui.SpectatorForcedTarget = MwId(instId);
    ui.SpectatorForceCameraType = g_spectateCameraType;
#if MP4
    if (Spectate_IsChallengeTitle())
        Spectate_ApplyChallengeCameraMode(ui, g_spectateCameraType);
    else
#endif
    if (S_SpectateForceSpectator) ui.ForceSpectator = true;
#endif
#if TURBO
    TurboWatchLog_Step("Applying spectator UI sequence | EndRound: " + S_SpectateEndRoundSequence);
#endif
    if (S_SpectateEndRoundSequence) ui.UISequence = CGamePlaygroundUIConfig::EUISequence::EndRound;

    // Classic race, and all of Turbo: the UI config target is ignored by (or absent from) the camera, so the
    // camera override is what actually aims it.
    CamTarget_Set(instId);
#if TURBO
    TurboWatchLog_Step("Camera target requested");
#endif

    g_specActive = true;
    g_specInstId = instId;
#if TURBO
    g_specAttachedAt = Time::Now;
#endif
    int queuedSeek = pg is g_specQueued ? g_specQueuedSeek : -1;
    @g_specQueued = null;
    g_specQueuedSeek = -1;
    // The scrubber follows the ghost you are watching. Spectating and scrubbing are the same intent - "look
    // at this run" - and leaving them pointed at different ghosts meant the strip on screen while you watched
    // one ghost was driving another, or nothing at all. Same effect as the sliders button on the ghost's row,
    // and it also makes this ghost the lock leader, so a seek moves what you can see.
    Scrubber_Open(pg);
    if (queuedSeek >= 0) {
        Ctl_Seek(pg, uint(queuedSeek));
    }
    if (g_status == "Restarting the run so the new ghost(s) start.") g_status = "";
#if TURBO
    TurboWatchLog_Step("Spectate start complete");
#endif
    return true;
}

// Camera while spectating (SpectatorForceCameraType, 4 bits): 0 replay = the engine's camera clip, 1 follow = chase cam
// (cam type 0xe -> camsys cam 0x12), 2 = free cam (cam type 2 with the target zeroed; the terminal enum calls it Free;
// fly with the game's ButFreeCam action map), 3..14 clamp to 1, 15 = none: the terminal's own SpectatorCameraType and
// the game's spectator camera controls apply. Verified 2026-09-08 (camsys+0x180 per value; Spectate_ComputeCamParams).
const array<uint> SpecCamTypes = {0, 1, 2};

string Spectate_CameraLabel(uint t) {
    if (t == 0) return "Replay";
    if (t == 1) return "Cam " + g_spectateFollowCam;
    if (t == 2) return "Free";
    return "Cam " + t;
}

void Spectate_SetCameraType(uint t) {
    g_spectateCameraType = t;
    auto ui = UiAll();
    if (!g_specActive || ui is null) return;
    ui.SpectatorForceCameraType = t;
#if MP4
    if (Spectate_IsChallengeTitle()) Spectate_ApplyChallengeCameraMode(ui, t);
#endif
}

#if MP4
void Spectate_ApplyChallengeCameraMode(CGamePlaygroundUIConfig@ ui, uint type) {
    // The resolver hook can aim numbered chase views directly. Forcing the
    // spectator in this mode starts the title's cinematic spectator clip,
    // whose checkpoint cuts then take precedence over the numbered camera.
    bool previous = ui.ForceSpectator;
    ui.ForceSpectator = type != 1 && (S_SpectateForceSpectator || g_specPrevForceSpectator);
    if (previous && type == 1) startnew(Spectate_DropChallengeClipLater);
}

void Spectate_DropChallengeClipLater() {
    auto initial = UiAll();
    for (uint i = 0; i < 3; i++) yield();
    if (initial is null || UiAll() !is initial || !g_specActive || g_spectateCameraType != 1
        || initial.ForceSpectator || !Spectate_IsChallengeTitle()) return;
    Spectate_DropClip();
}
#endif

void Spectate_CycleCameraType(bool backwards) {
    int idx = SpecCamTypes.Find(g_spectateCameraType);
    if (idx < 0) idx = 0;
    else idx = (idx + (backwards ? int(SpecCamTypes.Length) - 1 : 1)) % int(SpecCamTypes.Length);
    Spectate_SetCameraType(SpecCamTypes[idx]);
}

// A restart is the sure way to end the spectator clip, but it also throws away a lap. Mid-lap, take the
// clip-release path instead - same setting shape as the restart-on-add one, and the same reasoning.
void Spectate_Stop() {
#if MP4 || TURBO
    if (CountdownReview_Active()) {
        Spectate_StopEx(false);
        return;
    }
#endif
    Spectate_StopEx(S_SpectateRespawnOnStop == RespawnOnAdd::Always
                    || (S_SpectateRespawnOnStop == RespawnOnAdd::UnlessMidLap && !Race_MidLap()));
}

// `async` is false on the unload path: a coroutine started from OnDestroyed/OnDisabled outlives the module
// that owns its callback and keeps writing to the game after the plugin is gone.
void Spectate_StopEx(bool respawn, bool async = true) {
    bool wasSpectating = g_specActive;
    TimeCtl_RestoreTimeline();
    auto ui = UiAll();
    // Turbo never forces the spectator (no such field), so it never grows the spectator camera clip either.
    bool wasForced = false;
#if !TURBO
    wasForced = g_specActive && g_specSaved && ui !is null && ui.ForceSpectator && !g_specPrevForceSpectator;
#endif
    if (ui !is null && g_specSaved) {
#if !TURBO
        ui.SpectatorForcedTarget = MwId(g_specPrevTarget);
        ui.SpectatorForceCameraType = g_specPrevCamType;
        ui.ForceSpectator = g_specPrevForceSpectator;
#endif
        if (S_SpectateEndRoundSequence) ui.UISequence = g_specPrevSequence;
    }
#if TURBO
    TurboChase_Release();
    auto master = TurboCamsMaster();
    if (master !is null && g_specPrevTurboCamSaved && g_specPrevTurboCam < master.ManagedCams.Length
        && master.ManagedCams[g_specPrevTurboCam] !is null && master.CurrentCam != g_specPrevTurboCam)
        master.CurrentCam = g_specPrevTurboCam;
    if (wasSpectating) TurboWatchLog_Step("Stopped spectating | instance: " + g_specInstId);
    g_specPrevTurboCamSaved = false;
#endif
    Spectate_Reset();
    // Forcing the spectator made the terminal's CGameCtnMediaClipPlayer play a spectator camera clip aimed at the
    // ghost. Clearing ForceSpectator/SpectatorForcedTarget does not stop that clip (it keeps pushing a forced
    // camera block every frame: camera stuck on the ghost). Only a (re)spawn of the local player ends it, which
    // is also what Ghosts++ does when leaving a ghost. Spawn only - never unspawn first (see Race_SpawnLocal:
    // in CampaignSolo the unspawn takes the car away and drops the challenge card back over the track).
    if (wasForced) {
        if (respawn) {
            if (!Race_SpawnLocal(S_SpectateRespawnDelayMs)) warn("slopReplay++: could not respawn the local player after spectating; the camera may stay on the ghost");
        } else if (async) {
            // No restart: release the terminal's spectator clip slot ourselves (see Spectate_DropClipLater).
            startnew(Spectate_DropClipLater);
        }
    }
    // Chase / free cameras leave the camera system's auto target on the ghost even after the respawn - but
    // only chase that when we were actually spectating: Cleanup() calls this on every unload, and a stop that
    // did nothing has nothing to undo.
    if (wasSpectating) {
        CamTarget_ResetToLocal();
        if (async) startnew(CamTarget_ResetAfterStop);
    }
}

// Plugin unload: put the game back synchronously, leaving nothing running behind us.
void Spectate_StopForUnload() { Spectate_StopEx(false, false); }

// Forget the saved state without writing to the game (map change / plugin unload paths).
void Spectate_Reset() {
    CamTarget_Clear();
    @g_specQueued = null;
    g_specRewindAt = 0;
#if TURBO
    g_specPrevTurboCamSaved = false;
#endif
    g_specActive = false;
    g_specInstId = 0;
    g_specSaved = false;
}

#if TURBO
// Turbo's camera button cycles the playground's own managed cameras, which is a different - and richer - list
// than MP4's four SpectatorForceCameraType values: it includes the free camera as a real camera rather than a
// forced camera type. The list is read from the game, so a playground that has no free camera never offers one.
void Spectate_CycleTurboCam(bool backwards) {
    auto kinds = CamTarget_TurboCameraChoices();
    if (kinds.IsEmpty()) return;
    int idx = kinds.Find(g_turboSpectateCam);
    if (idx < 0) idx = backwards ? int(kinds.Length) - 1 : 0;
    else idx = (idx + (backwards ? int(kinds.Length) - 1 : 1)) % int(kinds.Length);
    g_turboSpectateCam = kinds[idx];
    CamTarget_SetTurboCamKind(g_turboSpectateCam);
}

string Spectate_TurboCamLabel() {
    if (!g_specActive) return "Camera";
    string track = Turbo_ActiveTrackCamera();
    if (track.Length != 0) return track;
    auto master = TurboCamsMaster();
    if (master is null || master.CurrentCam >= master.ManagedCams.Length) return "Game camera";
    if (TurboChase_IsMode(g_turboSpectateCam) && chaseMaster is master
        && int(master.CurrentCam) == CamTarget_TurboCamIndex("Free")) return g_turboSpectateCam;
    auto set = TurboCameraSet();
    if (set !is null) {
        for (uint i = 0; i < TurboNumberedCameras.Length; i++) {
            if (set.__CurrentCamera == TurboNumberedCameraModes[i]
                && int(master.CurrentCam) == CamTarget_TurboCamIndex(TurboNumberedCameras[i]))
                return TurboNumberedCameras[i];
        }
    }
    string kind = TurboCamKind(master.ManagedCams[master.CurrentCam]);
    return kind == "Free" ? "Free" : kind == "VehicleInternal" ? "Internal camera" : "Game camera";
}
#endif

void Spectate_ForgetGhost(uint instId) {
    if (g_specActive && g_specInstId == instId) Spectate_Stop();
}


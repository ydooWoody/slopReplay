// Retained ghost state: what slopReplay++ put into the race, and putting it back when the mode wipes it.

class PluginGhost {
    // Provenance from the loader, never inferred from nickname or finish time.
    string sectorMap, sectorTitle;
    bool sectorPB;
    string leaderboardKey;
    string leaderboardInputUrl;
    string recordedLeaderboardPath;
    string recordedLeaderboardLogin;
    Json::Value@ recordedLeaderboardRuns;
    uint64 recordedLeaderboardNextCheck;
    Json::Value@ recordedRecoveredRun;
    Json::Value@ standaloneInputRun;
    string standaloneInputSource;
    bool standaloneInputTried;
    uint64 standaloneInputNextCheck;
    uint64 recordedRecoveryNextCheck;
    uint64 recordedCacheAccess;
#if TURBO
    uint64 recordedNativeRetryAt;
    uint64 recordedNativeNextCheck;
    string recordedNativePath;
    Json::Value@ recordedNativeRuns;
#endif
#if MP4 || TURBO
    string hudVehicleModel;
    uint hudVehicleModelRetryAt;
    int hudGearTime = -1;
    uint hudGear;
    bool hudGearFromSpeed;
#endif
#if MP4
    bool gearTelemetryHasShifted;
#endif
    CGameGhostScript@ ghost;
    string nickname;
    string source;          // where it came from (file path / "PB" / ...)
    uint raceTime = 0;
    string key;             // GhostKey(nickname, raceTime)

    uint instId = 0;        // MwId.Value returned by RaceGhost_Add; 0 == not added
    bool displayAsPlayerBest = false;
    uint offsetMs = 0;

    bool inRace = false;    // instance currently believed to be in the race
    bool everStarted = false; // has reported startTime>0 at least once
    uint failedReAdds = 0;
    bool gaveUp = false;

    // time control (TimeControl.as)
    bool paused = false;
    float speed = 1.0;
    float heldTime = 0.0;   // ms into the replay while paused / at non-1x speed

    uint64 clockRec = 0;    // engine record whose clock we own (0 = engine drives it)

    // Per-frame memo for TimeCtl_Resolve (see TimeControl.as). Resolving walks the race's entry and record
    // arrays with guarded Dev reads, and one frame asks for the same ghost four to six times.
    uint resolveFrame = 0;
    bool resolveOk = false;
    GhostSlot@ resolveSlot;

    // engine ghosts (CTrackManiaRace.RaceGhosts, classic race): no CGameGhostScript, identified by nod address
    bool engine = false;
    bool nativeMedal = false;
    CGameCtnGhost@ ctn;
    uint64 ctnPtr = 0;
    string ghostLogin;
    string nativeReplayFingerprint;
#if TURBO
    uint nativeInputDuration;
    string nativeInputContext;
#endif

    // script instance found in the race that we did not add (plugin reload, the game's own leaderboard dialog, ...)
    bool adopted = false;

    bool Controlled() { return clockRec != 0; }

#if TURBO
    void CaptureTurboInputIdentity(CGameCtnGhost@ g) {
        if (g is null || g.RaceTime != raceTime || g.GhostLogin.Length == 0 || g.EventsDuration == 0) return;
        ghostLogin = g.GhostLogin;
        nativeInputDuration = g.EventsDuration;
        nativeInputContext = g.RecordingContext;
        nativeReplayFingerprint = Ghosts_IdentityPart(ghostLogin) + Ghosts_IdentityPart(nickname)
            + Ghosts_IdentityPart(nativeInputContext) + ":" + nativeInputDuration + ":" + raceTime;
    }
#endif

    PluginGhost(CGameGhostScript@ g, const string &in src) {
        @ghost = g;
        source = src;
        nickname = g is null ? "?" : string(g.Nickname);
        raceTime = ScriptGhostTime(g);
        key = GhostKey(nickname, raceTime);
    }

    PluginGhost(CGameCtnGhost@ g) {
        engine = true;
        @ctn = g;
        ctnPtr = NodPointer(g);
        source = "engine";
        nickname = g is null ? "?" : string(g.GhostNickname);
        raceTime = g is null ? 0 : g.RaceTime;
        if (g !is null) ghostLogin = g.GhostLogin;
        key = GhostKey(nickname, raceTime);
        inRace = true;
        nativeMedal = Ghosts_IsNativeMedal(g, true);
    }

    PluginGhost(CGameCtnGhost@ g, uint id, const string &in src) {
        adopted = true;
        @ctn = g;
        ctnPtr = NodPointer(g);
        instId = id;
        source = src;
        nickname = g is null ? "?" : string(g.GhostNickname);
        raceTime = g is null ? 0 : g.RaceTime;
        if (g !is null) ghostLogin = g.GhostLogin;
#if TURBO
        CaptureTurboInputIdentity(g);
#endif
        key = GhostKey(nickname, raceTime);
        inRace = true;
        nativeMedal = Ghosts_IsNativeMedal(g);
    }

    MwId InstMwId() { return MwId(instId); }
    // nickname with the game's $-format codes converted for Openplanet's UI (raw one kept for matching)
    string DisplayName() { return Text::OpenplanetFormatCodes(nickname); }
}

// Restart identity uses only metadata already captured by the proven native Turbo input path.
// Other native records stay unclassified, never guessed across a missing instance.
string Ghosts_IdentityPart(const string &in value) { return value.Length + ":" + value; }

// Engine ghosts currently in CTrackManiaRace.RaceGhosts, one PluginGhost per nod (state survives rescans).
array<PluginGhost@> g_engineGhosts;

bool Ghosts_IsNativeMedal(CGameCtnGhost@ ghost, bool engineEntry = false) {
#if MP4 || TURBO
    if (ghost is null) return false;
    auto race = cast<CTrackManiaRace1PGhosts>(CurrentRace());
    if (race !is null) {
        for (uint i = 0; i < race.MedalGhosts.Length; i++) {
            if (race.MedalGhosts[i] is ghost) return true;
        }
    }
#if TURBO
    // Campaign's queued engine medals can have their own login and can
    // differ from the objective time reported by the map.
    if (engineEntry) {
        string name = Text::StripFormatCodes(string(ghost.GhostNickname)).Trim().ToLower();
        if (name == "bronze medal" || name == "silver medal" || name == "gold medal") return true;
    }
#endif
    // Script-mode medals need not appear in the native medal array.
    if (string(ghost.GhostLogin).Length > 0) return false;
    auto map = CurrentMap();
    if (map is null) return false;
    uint time = ghost.RaceTime;
    return time > 0 && (time == map.TMObjective_BronzeTime || time == map.TMObjective_SilverTime
        || time == map.TMObjective_GoldTime || time == map.TMObjective_AuthorTime);
#else
    return false;
#endif
}

bool Ghosts_ShowInPlayback(PluginGhost@ ghost) {
    return !ghost.nativeMedal || S_ListNativeMedals
        || (g_specActive && ghost.instId != 0 && ghost.instId == g_specInstId);
}

void Ghosts_SyncEngine() {
    auto race = CurrentRace();
    if (race is null) {
        g_engineGhosts.RemoveRange(0, g_engineGhosts.Length);
        return;
    }
    array<PluginGhost@> next;
    for (uint i = 0; i < race.RaceGhosts.Length; i++) {
        auto g = race.RaceGhosts[i];
        if (g is null) continue;
        uint64 ptr = NodPointer(g);
        PluginGhost@ found = null;
        for (uint j = 0; j < g_engineGhosts.Length; j++) {
            if (g_engineGhosts[j].ctnPtr == ptr) { @found = g_engineGhosts[j]; break; }
        }
        if (found is null) @found = PluginGhost(g);
        next.InsertLast(found);
    }
    g_engineGhosts = next;
    // learn each engine ghost's GhostInstId from its playback record (needed for the exports / pack)
    for (uint i = 0; i < g_engineGhosts.Length; i++) {
        if (g_engineGhosts[i].instId == 0) { GhostSlot slot; TimeCtl_Resolve(g_engineGhosts[i], slot); }
    }
}

// Script modes: every RaceGhost_Add'ed instance lives in the race's add-entry array (race+0xdd0, stride 0x18:
// +0x0 CGameCtnGhost, +0x8 displayAsPlayerBest, +0x10 OffsetMs, +0x14 GhostInstId). Instances we do not track
// (added before a plugin reload, or by the game's own leaderboard dialog) are adopted so they get the same
// spectate and time controls while the title owns their lifetime.
// Two lists: the script-facing add list (race+0x1d0: RaceGhost_Add lands here immediately) and the live copy
// (race+0xdd0) the engine rebuilds from it at every (re)spawn. A ghost added since the last spawn is only in the
// first, one removed since the last spawn only in the second (still visible until the next spawn).
// Use the live copy for liveness only so a plugin reload cannot adopt an already removed ghost.
// Returns every GhostInstId the race currently holds (both lists), or null if the race could not be read.
// An instance in neither list is gone from the engine, whether or not it ever started.
array<uint>@ Ghosts_AdoptRaceInstances(CTrackManiaRaceRules@ rules) {
    auto race = CurrentRace();
    if (race is null) return null;
    array<uint> ids;
    if (!Ghosts_ReadRaceEntries(race, O_Race_ScriptAddEntries, O_Race_ScriptAddEntryCount, ids, true)) return null;
    if (!Ghosts_ReadRaceEntries(race, O_Race_AddEntries, O_Race_AddEntryCount, ids, false)) return null;
    Ghosts_PruneTitlePersonalGhosts(ids);
    for (int i = int(g_removedInstIds.Length) - 1; i >= 0; i--) {
        if (ids.Find(g_removedInstIds[i]) < 0) g_removedInstIds.RemoveAt(uint(i));
    }
    for (int i = int(g_ignoredInstIds.Length) - 1; i >= 0; i--) {
        if (ids.Find(g_ignoredInstIds[i]) < 0) g_ignoredInstIds.RemoveAt(uint(i));
    }
    return ids;
}

bool Ghosts_ReadRaceEntries(CTrackManiaRace@ race, uint16 listOff, uint16 countOff, array<uint>@ ids, bool adopt) {
    // Turbo stores a 32-bit pointer immediately followed by a count. Do not
    // accidentally make the count the upper half of a 64-bit address.
    uint64 entries;
    uint nEntries;
    try { entries = RaceField(race, listOff); nEntries = RaceCount(race, countOff); }
    catch { return false; }
    if (nEntries > MaxGhostRecords || (entries == 0 && nEntries != 0)) return false;
    if (nEntries == 0) return true;
    uint found = 0;
    for (uint i = 0; i < nEntries; i++) {
        uint64 e = entries + AddEntryStride * i;
        uint instId = SafeU32(e + O_Entry_InstId);
        if (instId == 0) continue;
        found++;
        if (ids.Find(instId) < 0) ids.InsertLast(instId);
        if (!adopt || Ghosts_WasRemoved(instId) || g_ignoredInstIds.Find(instId) >= 0) continue;
        auto tracked = Ghosts_FindByInstId(instId);
        if (tracked !is null) {
#if TURBO
            // The game entry is valid during this scan. Snapshot only the watched ghost's
            // identity here so input recovery never dereferences a record during attachment.
            if (g_specActive && g_specInstId == instId && !tracked.adopted && tracked.nativeInputDuration == 0
                && !tracked.nativeMedal && tracked.standaloneInputSource.Length == 0
                && tracked.recordedNativeRetryAt <= Time::Now) {
                tracked.recordedNativeRetryAt = Time::Now + 1000;
                tracked.CaptureTurboInputIdentity(cast<CGameCtnGhost>(NodFromPointer(SafePtr(e + O_Entry_Ghost))));
            }
#endif
            continue;
        }
        // The ghost handle sits at O_Entry_Ghost, which is +4 on Turbo (a 32-bit pointer after a leading
        // sentinel word) and +0 on ManiaPlanet. Reading it at a fixed +0 as a full 64 bits gave every Turbo
        // entry a pointer that resolved to nothing, so every ghost the mode added - the medal ghosts included -
        // was dropped as "no finished time and no script handle" and never appeared in the list.
        uint64 ghostPtr = SafePtr(e + O_Entry_Ghost);
        uint flags = SafeU32(e + 8);
        auto ctn = cast<CGameCtnGhost>(NodFromPointer(ghostPtr));
        auto pg = PluginGhost(ctn, instId, "race");
        pg.offsetMs = SafeU32(e + O_Entry_OffsetMs);
        pg.displayAsPlayerBest = flags != 0;
        // The title owns these ghosts. Track live instances for playback without
        // retaining their script handles or resurrecting them when the title drops them.
        if (pg.raceTime == 0 || pg.raceTime >= 0x7fffffff) {
            // Say so once per instance, not once per scan: this entry stays in the race's add list for the
            // whole run, and adoption revisits it every time.
            if (g_ignoredInstIds.Find(instId) < 0) {
                g_ignoredInstIds.InsertLast(instId);
                ReplayTrace("slopReplay++: ignoring unfinished race ghost " + Text::Format("0x%08x", instId));
            }
            continue;
        }
        g_ghosts.InsertLast(pg);
        if (Ghosts_ShowInPlayback(pg)) Scrubber_AutoOpen(pg);
        ReplayTrace("slopReplay++: tracking title ghost " + pg.DisplayName() + " (" + FormatTime(pg.raceTime) + ")");
    }
    return found > 0; // nonempty list of unreadable/zero entries is not proof of absence
}

PluginGhost@ Ghosts_FindEngineByCtn(CGameCtnGhost@ g) {
    if (g is null) return null;
    uint64 ptr = NodPointer(g);
    for (uint i = 0; i < g_engineGhosts.Length; i++) {
        if (g_engineGhosts[i].ctnPtr == ptr) return g_engineGhosts[i];
    }
    return null;
}

array<PluginGhost@> g_ghosts;
string g_trackedMapUid = "";

PluginGhost@ Ghosts_FindByInstId(uint instId) {
    if (instId == 0) return null;
    for (uint i = 0; i < g_ghosts.Length; i++) if (g_ghosts[i].instId == instId) return g_ghosts[i];
    for (uint i = 0; i < g_engineGhosts.Length; i++) if (g_engineGhosts[i].instId == instId) return g_engineGhosts[i];
    return null;
}

bool Ghosts_SameReplay(PluginGhost@ a, PluginGhost@ b) {
    if (a.offsetMs != b.offsetMs || a.raceTime != b.raceTime || a.raceTime == 0 || a.raceTime >= 0x7fffffff) return false;
    if (a.ghost !is null && a.ghost is b.ghost) return true;
    if (a.ctnPtr != 0 && a.ctnPtr == b.ctnPtr) return true;
    if (a.nativeReplayFingerprint.Length > 0 && b.nativeReplayFingerprint.Length > 0
        && a.nativeReplayFingerprint != b.nativeReplayFingerprint) return false;
    if (LooksLikeGhostFile(a.source) && LooksLikeGhostFile(b.source) && a.source.ToLower() != b.source.ToLower()) return false;
    string aLogin = a.recordedLeaderboardLogin, bLogin = b.recordedLeaderboardLogin;
    if (aLogin.Length == 0) aLogin = a.ghostLogin;
    if (bLogin.Length == 0) bLogin = b.ghostLogin;
    if (aLogin.Length > 0 && bLogin.Length > 0) return aLogin == bLogin;
    string name = Text::StripFormatCodes(a.nickname).Trim().ToLower();
    return name.Length > 0 && name == Text::StripFormatCodes(b.nickname).Trim().ToLower();
}

int Ghosts_ViewerPriority(PluginGhost@ ghost) {
    if (g_specActive && ghost.instId != 0 && ghost.instId == g_specInstId) return 5;
    if (CamTarget_GhostHasVis(ghost)) return ghost is g_scrubGhost ? 4 : 3;
    if (ghost is g_scrubGhost) return 2;
    return ghost.inRace ? 1 : 0;
}

void Ghosts_AddViewerRows(array<PluginGhost@>@ rows, array<PluginGhost@>@ source) {
    for (uint i = 0; i < source.Length; i++) {
        auto ghost = source[i];
        if (!Ghosts_ShowInPlayback(ghost)) continue;
        bool matched = false;
        for (uint j = 0; j < rows.Length; j++) {
            if (!Ghosts_SameReplay(ghost, rows[j])) continue;
            if (Ghosts_ViewerPriority(ghost) > Ghosts_ViewerPriority(rows[j])) @rows[j] = ghost;
            matched = true;
            break;
        }
        if (!matched) rows.InsertLast(ghost);
    }
}

array<PluginGhost@>@ Ghosts_ViewerRows() {
    array<PluginGhost@> rows;
    Ghosts_AddViewerRows(rows, g_ghosts);
    Ghosts_AddViewerRows(rows, g_engineGhosts);
    return rows;
}
uint g_lastScan = 0;

// --- mutations -------------------------------------------------------------

// Adds `g` to the race and starts tracking it. Returns null if the add failed.
PluginGhost@ Ghosts_Add(CGameGhostScript@ g, const string &in source, bool displayAsPlayerBest = false, uint offsetMs = 0,
    uint capturedDuration = 0, bool autoRestart = true) {
    if (g is null) return null;
    auto pg = PluginGhost(g, source);
    if (pg.raceTime == 0 && capturedDuration > 0) {
        pg.raceTime = capturedDuration;
        pg.key = GhostKey(pg.nickname, capturedDuration);
    }
    pg.displayAsPlayerBest = displayAsPlayerBest;
    pg.offsetMs = offsetMs;
    for (uint i = 0; i < g_ghosts.Length; i++) {
        auto existing = g_ghosts[i];
        if (existing.instId != 0 && existing.inRace && existing.offsetMs == offsetMs
            && (existing.ghost is g || (existing.source == source && Ghosts_SameReplay(existing, pg)))) {
            Scrubber_AutoOpen(existing);
            return existing;
        }
    }
    if (!Ghosts_PushToRace(pg)) {
        warn("RaceGhost_Add failed for " + pg.nickname);
        return null;
    }
    g_ghosts.InsertLast(pg);
    pg.inRace = true;
    if (autoRestart) Ghosts_RequestSpawnForAdd();
    g_trackedMapUid = CurrentMapUid();
    Scrubber_AutoOpen(pg);
    return pg;
}

// A ghost handed to RaceGhost_Add only lands in the race's pending add list (race+0x1d0); the engine builds its
// playback record when the local player next spawns, so a ghost added mid-run never starts. Adds therefore ask
// for a restart, coalesced over a short window so loading a page of leaderboard ghosts restarts the run once.
// The restart is a real cost mid-lap - it throws the attempt away - so by default it only happens while you
// are still on the start line; otherwise the pending restart is parked and offered as a button.
uint g_spawnForAddAt = 0;    // Time::Now deadline, 0 = nothing pending
bool g_restartOffered = false;   // an add is waiting for a restart the user has to ask for
bool g_restartHeld = false;      // pending restart waiting for a run to exist (say it once, not every pump)
const uint SpawnForAddCoalesceMs = 400;

void Ghosts_RequestSpawnForAdd() {
    if (S_RespawnOnAdd == RespawnOnAdd::Never) return;
    g_spawnForAddAt = Time::Now + SpawnForAddCoalesceMs;
}

void Ghosts_CancelSpawnForAdd() { g_spawnForAddAt = 0; g_restartHeld = false; }

// "Mid-lap" = a lap worth protecting: spawned, at least one checkpoint crossed, and still being driven.
// Neither half is enough on its own. The race clock is not a test - in solo it runs from the end of the
// countdown whether or not the car moved, so timing on it would suppress the restart in exactly the case it
// is needed (adding ghosts at the line). And CurRace keeps the previous run's checkpoints, so the
// checkpoint count alone reports mid-lap while the car sits on the start line - hence the idle check.
const uint MidLapIdleMs = 1500;
bool Race_MidLap() {
    auto p = LocalPlayer();
    if (p is null) return false;
    if (!p.IsSpawned || p.CurRace is null || p.CurRace.Checkpoints.Length == 0) return false;
    return PlayerIdleDuration(p) < MidLapIdleMs;
}

// Restart now, whatever the setting says (the Ghosts tab button and the scrubber's Respawn).
bool Ghosts_RestartForAdds() {
    g_spawnForAddAt = 0;
    g_restartOffered = false;
    g_restartHeld = false;
    // If an already requested Watch is waiting when the add policy respawns,
    // preserve its explicit intent across the native instance rebuild too.
    bool carryWatch = g_specQueued !is null && !Spectate_CarryActive() && Race_RunStarted() && !InGameMenuOpen();
    if (carryWatch) Spectate_CarryBegin(g_specQueued);
    if (Race_SpawnLocal(S_RespawnOnAddDelayMs)) { SetStatus("Restarting the run so the new ghost(s) start."); return true; }
    if (carryWatch) Spectate_CarryClear();
    if (!Race_RunStarted()) {
        // Nothing to restart yet, and asking anyway costs the player the screen they are on (see
        // Race_RunStarted), so hold it instead of spending their state on a spawn the mode will discard.
        g_restartHeld = true;
        g_spawnForAddAt = Time::Now + SpawnForAddCoalesceMs;
        SetStatus("Ghost added. It starts when you start your run.", true);
        return false;
    }
    SetStatus("The run could not be restarted - press Respawn to start the new ghost(s).", true, true);
    return false;
}

// The offer is stale as soon as every tracked ghost has a playback record (any spawn does that).
void Ghosts_ExpireRestartOffer() {
    if (!g_restartOffered) return;
    for (uint i = 0; i < g_ghosts.Length; i++) {
        auto pg = g_ghosts[i];
        if (pg.inRace && !pg.gaveUp && TimeCtl_GhostTime(pg) < 0) return;
    }
    g_restartOffered = false;
}

void Ghosts_PumpSpawnForAdd() {
    if (g_spawnForAddAt == 0 || Time::Now < g_spawnForAddAt) return;
#if MP4 || TURBO
    if (reviewRules !is null) return;
#endif
    if (!Race_RunStarted()) {
        // Sitting behind a mode's pre-run screen (CampaignSolo parks the car on the track behind the map's
        // challenge card). A spawn request from there takes the car away and leaves the card up, and the
        // ghost would not start anyway - so hold the restart until there is a run to restart. It fires on
        // the first pump after the player starts, while they are still on the line and it costs nothing.
        if (!g_restartHeld) {
            g_restartHeld = true;
            SetStatus("Ghost added. It starts when you start your run.", true);
        }
        g_spawnForAddAt = Time::Now + SpawnForAddCoalesceMs;
        return;
    }
    g_restartHeld = false;
    if (S_RespawnOnAdd == RespawnOnAdd::UnlessMidLap && Race_MidLap()) {
        // Parking the restart is the whole point here: taking a lap away to start a ghost is worse than the
        // ghost waiting for the next respawn.
        g_spawnForAddAt = 0;
        g_restartOffered = true;
        SetStatus("Ghost added. It starts at your next restart - the lap you are driving was left alone.", true);
        return;
    }
    Ghosts_RestartForAdds();
}

// (Re-)adds a tracked ghost to the race. Does not touch g_ghosts.
bool Ghosts_PushToRace(PluginGhost@ pg) {
    auto rules = CurrentRules();
    if (rules is null || pg is null || pg.adopted || pg.ghost is null) return false;
#if TURBO
    TurboWatchLog_Step("Calling RaceGhost_Add | finish ms: " + pg.raceTime);
#endif
    if (pg.offsetMs > 0) {
        pg.instId = rules.RaceGhost_AddWithOffset(pg.ghost, pg.offsetMs).Value;
    } else {
        pg.instId = rules.RaceGhost_Add(pg.ghost, pg.displayAsPlayerBest).Value;
    }
#if TURBO
    TurboWatchLog_Step("RaceGhost_Add returned | instance: " + pg.instId);
#endif
    pg.resolveFrame = 0; // instance ID changed; invalidate the per-frame record cache
    if (pg.instId != 0) {
        pg.everStarted = false;  // fresh instance: not started until the player (re)spawns
        pg.inRace = true;
        return true;
    }
    return false;
}

// RaceGhost_Remove only takes the instance out of the script-facing list; the live copy (race+0xdd0) keeps
// it, and keeps playing it, until the engine rebuilds at the next spawn. Adoption reads that live copy, so
// without this set a removed ghost was re-adopted on the very next scan. Ids are dropped again once the
// engine has actually forgotten them.
array<uint> g_removedInstIds;
// Instances deliberately not adopted (the local player's own live recording, see Ghosts_ReadRaceEntries). Adoption
// runs every scan and these never enter g_ghosts, so without remembering them the "ignoring race ghost" line
// was written to the log once per scan - about once a second, for as long as the run lasted.
array<uint> g_ignoredInstIds;

bool Ghosts_WasRemoved(uint instId) { return g_removedInstIds.Find(instId) >= 0; }

bool Ghosts_CanRemove(PluginGhost@ pg) {
    return pg !is null && !pg.engine && !pg.adopted && g_ghosts.FindByRef(pg) >= 0;
}

bool Ghosts_HasRemovable() {
    for (uint i = 0; i < g_ghosts.Length; i++) {
        if (!g_ghosts[i].adopted) return true;
    }
    return false;
}

bool Ghosts_HasPendingInstance(CTrackManiaRace@ race, uint instId) {
    if (race is null || instId == 0) return false;
    try {
        uint count = RaceCount(race, O_Race_ScriptAddEntryCount);
        uint64 entries = RaceField(race, O_Race_ScriptAddEntries);
        if (entries == 0 || count > MaxGhostRecords) return false;
        for (uint i = 0; i < count; i++) {
            if (SafeU32(entries + AddEntryStride * i + O_Entry_InstId) == instId) return true;
        }
    } catch {}
    return false;
}

void Ghosts_Remove(PluginGhost@ pg, bool notify = true) {
    if (!Ghosts_CanRemove(pg)) return;
    auto rules = CurrentRules();
    if (rules !is null && Ghosts_HasPendingInstance(CurrentRace(), pg.instId))
        rules.RaceGhost_Remove(pg.InstMwId());
    if (pg.instId != 0 && !Ghosts_WasRemoved(pg.instId)) g_removedInstIds.InsertLast(pg.instId);
    if (g_scrubGhost is pg) Scrubber_Close();
    TimeCtl_Release(pg);
    Spectate_ForgetGhost(pg.instId);
#if MP4 || TURBO
    RecordedInputs_Release(pg);
#endif
    g_ghosts.RemoveAt(uint(g_ghosts.FindByRef(pg)));
    if (notify) SetStatus("Removed " + pg.DisplayName() + "\\$z. It stops driving at your next restart.", true);
}

void Ghosts_RemoveAll() {
    uint removed = 0;
    for (int i = int(g_ghosts.Length) - 1; i >= 0; i--) {
        if (g_ghosts[uint(i)].adopted) continue;
        Ghosts_Remove(g_ghosts[uint(i)], false);
        removed++;
    }
    if (removed > 0) {
        Ghosts_CancelSpawnForAdd();
        g_restartOffered = false;
        SetStatus("Removed " + removed + " plugin ghost(s).");
    }
}

// Drop our bookkeeping without touching the race (used on map change).
void Ghosts_ForgetAll(bool preserveCarry = false) {
#if MP4 || TURBO
    DrivingInputs_ClearKeys();
#endif
    g_removedInstIds.RemoveRange(0, g_removedInstIds.Length);
    g_ignoredInstIds.RemoveRange(0, g_ignoredInstIds.Length);
    Spectate_Reset(preserveCarry);
    TimeCtl_ReleaseAll();
#if MP4 || TURBO
    RecordedInputs_ResetMap("");
#endif
    g_ghosts.RemoveRange(0, g_ghosts.Length);
    g_engineGhosts.RemoveRange(0, g_engineGhosts.Length);
}

// Keep the fastest title-owned local run available for review. Old finishes
// left in the title's lists do not need their own retained plugin handle.
void Ghosts_PruneTitlePersonalGhosts(const array<uint>@ ids) {
    string login = GetLocalLogin();
    if (login.Length == 0) return;
    PluginGhost@ best;
    for (uint i = 0; i < g_ghosts.Length; i++) {
        auto pg = g_ghosts[i];
        if (!pg.adopted || pg.ghostLogin != login || ids.Find(pg.instId) < 0) continue;
        if (best is null || pg.raceTime < best.raceTime) @best = pg;
    }
    if (best is null) return;
    for (int i = int(g_ghosts.Length) - 1; i >= 0; i--) {
        auto pg = g_ghosts[uint(i)];
        if (pg is best || !pg.adopted || pg.ghostLogin != login) continue;
        if (pg is g_specQueued || (g_specActive && pg.instId == g_specInstId) || pg.Controlled() || Spectate_CarryMatches(pg)) continue;
        if (g_scrubGhost is pg) Scrubber_Open(best);
        if (ids.Find(pg.instId) >= 0) g_ignoredInstIds.InsertLast(pg.instId);
        g_ghosts.RemoveAt(uint(i));
    }
}

// --- tracking --------------------------------------------------------------

void Ghosts_Update() {
    string uid = CurrentMapUid();
    if (uid.Length == 0 && Spectate_CarryActive()) {
        // A native restart may briefly have no map. Release live handles but
        // preserve the short-lived value-only explicit Watch identity.
        if (g_ghosts.Length > 0 || g_engineGhosts.Length > 0) {
            Spectate_DetachQueuedForRestart();
            Scrubber_Close(false);
            Ghosts_ForgetAll(true);
            Ghosts_CancelSpawnForAdd();
        }
        return;
    }
    if (uid != g_trackedMapUid) {
        if (g_ghosts.Length > 0) ReplayTrace("map changed (" + g_trackedMapUid + " -> " + uid + "); dropping " + g_ghosts.Length + " retained ghost(s)");
        g_trackedMapUid = uid;
        Spectate_Reset();
        Ghosts_ForgetAll();
        Ghosts_CancelSpawnForAdd();
        Lb_OnMapChanged();
        AutoLoad_OnMapChanged();
        SetStatus("");
        return;
    }

    if (InGameMenuOpen() || !Race_RunStarted()) return;
    Ghosts_PumpSpawnForAdd();
    Ghosts_ExpireRestartOffer();

    uint now = Time::Now;
    if (now - g_lastScan < S_ScanIntervalMs) return;
    g_lastScan = now;
    Ghosts_SyncEngine();
    auto rules = CurrentRules();
    array<uint>@ raceInstIds = rules is null ? null : Ghosts_AdoptRaceInstances(rules);
    if (g_ghosts.Length == 0 || rules is null) return;

    // RaceGhosts is empty in script-driven modes. Query each tracked instance directly.
    // A freshly added ghost reports startTime==0 && !visible until the player (re)starts,
    // so only an instance that previously reported startTime>0 counts as removed.
    for (uint i = 0; i < g_ghosts.Length; i++) {
        auto pg = g_ghosts[i];
        if (pg.instId == 0) {
            pg.inRace = false;
            continue;
        }
        bool visible = RaceGhostVisible(rules, pg.InstMwId());
        uint startTime = rules.RaceGhost_GetStartTime(pg.InstMwId());
        if (visible || startTime > 0) {
            if (startTime > 0) {
                pg.everStarted = true;
                pg.failedReAdds = 0;
                pg.gaveUp = false;
            }
            pg.inRace = true;
        } else if (raceInstIds !is null && raceInstIds.Find(pg.instId) < 0) {
            // Neither add list holds this instance any more, so it is gone whether or not it ever started.
            // Without this a ghost that never started (added mid-run, then dropped by a rebuild) stayed
            // inRace forever: invisible, no playback record, and never re-added.
            pg.inRace = false;
        } else if (raceInstIds !is null) {
            // Presence in either native list means it is still queued, even
            // across a restart. Never manufacture a duplicate instance.
            pg.inRace = true;
        }
    }

    if (raceInstIds !is null) Ghosts_DropVanishedAdopted(raceInstIds);
    // A failed/uncertain scan isn't evidence that the race removed a ghost.
    if (!S_AutoReAdd || raceInstIds is null) return;
    for (uint i = 0; i < g_ghosts.Length; i++) {
        auto pg = g_ghosts[i];
        if (pg.adopted || pg.inRace || pg.gaveUp) continue;
        if (pg.ghost is null) {
            // Ghosts_PushToRace needs a CGameGhostScript; without one every attempt fails identically,
            // so stop at the first instead of counting to S_MaxReAddAttempts and warning each time.
            pg.gaveUp = true;
            ReplayTrace("cannot re-add ghost '" + pg.nickname + "': no script handle");
            continue;
        }
        pg.failedReAdds++;
        if (pg.failedReAdds > S_MaxReAddAttempts) {
            pg.gaveUp = true;
            warn("giving up re-adding ghost '" + pg.nickname + "' after " + S_MaxReAddAttempts + " attempts");
            continue;
        }
        // no Ghosts_RequestSpawnForAdd() here: this fires when the mode wiped our ghosts, and its own
        // phase change respawns the player anyway - restarting from here would fight the mode script.
        pg.resolveFrame = 0;
        TimeCtl_Release(pg);
        if (Ghosts_PushToRace(pg)) ReplayTrace("re-added ghost '" + pg.nickname + "' (inst " + pg.instId + ")");
    }
}

void Ghosts_DropVanishedAdopted(const array<uint>@ raceInstIds) {
    for (int i = int(g_ghosts.Length) - 1; i >= 0; i--) {
        auto old = g_ghosts[uint(i)];
        if (!old.adopted || raceInstIds.Find(old.instId) >= 0) continue;
        if (old is g_specQueued && Spectate_CarryActive()) Spectate_DetachQueuedForRestart();
        if (g_scrubGhost is old) Scrubber_Close(false);
        Spectate_ForgetGhost(old.instId);
        TimeCtl_Release(old);
        g_ghosts.RemoveAt(uint(i));
    }
}

// Finds the tracked ghost matching a CGameCtnGhost row, or null.
PluginGhost@ Ghosts_FindByCtn(CGameCtnGhost@ g) {
    if (g is null) return null;
    string key = GhostKey(string(g.GhostNickname), g.RaceTime);
    for (uint i = 0; i < g_ghosts.Length; i++) {
        if (g_ghosts[i].key == key) return g_ghosts[i];
    }
    return null;
}

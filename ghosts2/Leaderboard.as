// Leaderboard ghosts (world / zone records) for the current map.
//
// Flow credited to FortTM (2026-09-08), who traced what the game does when you add an opponent from the
// leaderboard dialog: ScoreMgr.MapLeaderBoard_GetPlayerList -> DataFileMgr.Ghost_Download -> RaceGhost_Add.
// Each returned record carries FileName and ReplayUrl for Ghost_Download.

class LbEntry {
    uint rank;
    string login;
    string name;       // display name, Openplanet UI format codes
    string plainName;  // format codes stripped (source strings, logs, JSON)
    uint score;        // race time in ms
    string fileName;
    string url;
}

array<LbEntry@> g_lbEntries;
string g_lbMapUid = "";
string g_lbZone = "";
#if MP4
const array<string> LbVehicles = {"CanyonCar", "StadiumCar", "ValleyCar", "LagoonCar", "TrafficCar",
    "DesertCar", "SnowCar", "RallyCar", "IslandCar", "BayCar", "CoastCar"};
string g_lbVehicleContext = "";
string g_lbFetchedContext = "";
#endif
uint g_lbOffset = 0;
bool g_lbBusy = false;
string g_lbStatus = "";
string g_lbForMapUid = "";
// Automatic fetch for a new map, from the Load tab. Right after a map load the game answers
// "Unable to update leaderboard" for a good ten seconds (measured on A03: fetches at +0 / +4 / +8 s all
// failed, one at ~+16 s succeeded), so this retries over about half a minute before giving up; the Fetch
// button is always there, and it never runs more than LbAutoMaxTries times per map.
uint g_lbAutoTries = 0;
uint g_lbAutoNextAt = 0;
const uint LbAutoMaxTries = 6;
const uint LbAutoRetryMs = 6000;

uint Lb_PageSize() { return Math::Clamp(S_LeaderboardCount, 1, 50); }

bool Lb_WantAutoFetch() {
    return !g_lbBusy && g_lbEntries.Length == 0 && g_lbAutoTries < LbAutoMaxTries && Time::Now >= g_lbAutoNextAt;
}

void Lb_AutoFetch() {
    g_lbAutoTries++;
    g_lbAutoNextAt = Time::Now + LbAutoRetryMs;
    Lb_Fetch(0);
}

// The cached list belongs to one map. Dropped as soon as the map changes so a stale board is never shown
// (and never loadable); the Load tab fetches the new map's board by itself the next time it is drawn.
void Lb_OnMapChanged() {
    g_lbEntries.RemoveRange(0, g_lbEntries.Length);
    g_lbMapUid = "";
    g_lbOffset = 0;
    g_lbStatus = "";
    g_lbAutoTries = 0;
    g_lbAutoNextAt = 0;
#if MP4
    g_lbVehicleContext = "";
    g_lbFetchedContext = "";
#endif
}

#if TURBO
// Turbo's board is the map's own record table (medals + your record), read locally - there is no zone to
// pick and no second page, so naming a zone here would be a lie the UI then repeats.
const bool LbIsZoned = false;
string Lb_Zone() { return "this map"; }
#else
const bool LbIsZoned = true;
string Lb_Zone() { return S_LeaderboardZone.Length == 0 ? "World" : S_LeaderboardZone; }

bool Lb_CampaignContainsMap(CGameCtnCampaign@ campaign, const string &in uid) {
    if (campaign is null) return false;
    for (uint i = 0; i < campaign.MapGroups.Length; i++) {
        auto group = campaign.MapGroups[i];
        if (group is null) continue;
        for (uint j = 0; j < group.MapInfos.Length; j++) {
            auto map = group.MapInfos[j];
            if (map !is null && map.MapUid == uid) return true;
        }
    }
    return false;
}

string Lb_ScoreContext(CGameDataFileManagerScript@ files, const string &in uid) {
    auto app = App();
    if (app !is null && Lb_CampaignContainsMap(app.CurrentCampaign, uid))
        return app.CurrentCampaign.ScoreContext;
    if (files is null) return "";

    // A title can list the same map in multiple campaigns. Use the context only when they agree.
    CGameCtnCampaign@ match;
    for (uint i = 0; i < files.Campaigns.Length; i++) {
        auto campaign = files.Campaigns[i];
        if (!Lb_CampaignContainsMap(campaign, uid)) continue;
        if (match !is null && match.ScoreContext != campaign.ScoreContext) return "";
        @match = campaign;
    }
    return match is null ? "" : match.ScoreContext;
}

#if MP4
bool Lb_IsMultiVehicle(const string &in context) {
    if (LbVehicles.Find(context) >= 0 || (context.EndsWith("2")
        && LbVehicles.Find(context.SubStr(0, context.Length - 1)) >= 0)) return true;
    auto app = App();
    if (app is null || app.ManiaPlanetScriptAPI is null || app.ManiaPlanetScriptAPI.LoadedTitle is null) return false;
    string title = app.ManiaPlanetScriptAPI.LoadedTitle.TitleId.ToLower();
    return title.Contains("envimix") || title.Contains("challenge");
}

void Lb_SelectVehicle(const string &in context) {
    if (g_lbVehicleContext == context || g_lbBusy || g_busy) return;
    g_lbVehicleContext = context;
    g_lbEntries.RemoveRange(0, g_lbEntries.Length);
    g_lbMapUid = "";
    g_lbOffset = 0;
    g_lbStatus = "";
    g_lbAutoTries = 0;
    g_lbAutoNextAt = 0;
    Lb_Fetch(0);
}
#endif
#endif

void Lb_Fetch(uint offset) {
    if (g_lbBusy) return;
    g_lbBusy = true;
    g_lbForMapUid = CurrentMapUid();
    startnew(CoroutineFuncUserdataString(Lb_FetchCoro), "" + offset);
}

// The fetch is single-flight on its own flag, separate from the load path's g_busy, so it carries its own
// map token: a leaderboard for the previous track is worse than none.
bool LbFetchStillWanted() { return g_lbForMapUid.Length > 0 && CurrentMapUid() == g_lbForMapUid; }

void Lb_FetchCoro(const string &in offsetStr) {
    try { LbFetchInner(Text::ParseUInt(offsetStr)); }
    catch { g_lbStatus = "Could not read the leaderboard response."; }
    g_lbBusy = false;
    g_lbForMapUid = "";
}

void LbFetchInner(uint offset) {
#if TURBO
    // Turbo has no MapLeaderBoard_GetPlayerList. DataMgr.RetrieveRecords(MapInfo, UserId) fills
    // DataMgr.Records - the map's record table, medals included - and every row carries a GhostUrl that
    // GhostRetrieve accepts, so this is Turbo's leaderboard. It is one page, so `offset` is ignored.
    auto dm = DataMgr();
    if (dm is null) { g_lbStatus = "No DataMgr."; return; }
    auto map = CurrentMap();
    if (map is null || map.MapInfo is null) { g_lbStatus = "No map loaded."; return; }
    string uid = CurrentMapUid();
    g_lbStatus = "Fetching this map's records ...";
    dm.RetrieveRecords(map.MapInfo, LocalUserId());
    uint deadline = Time::Now + 20000;
    while (dm.LatestResult == CGameDataManagerScript::EResult::Running && Time::Now < deadline && LbFetchStillWanted()) yield();
    if (!LbFetchStillWanted()) { g_lbStatus = "Abandoned: you left the map."; return; }
    if (dm.LatestResult != CGameDataManagerScript::EResult::Finished_Ok) {
        g_lbStatus = "RetrieveRecords: " + tostring(dm.LatestResult);
        return;
    }
    g_lbEntries.RemoveRange(0, g_lbEntries.Length);
    uint limit = Lb_PageSize();
    for (uint i = 0; i < dm.Records.Length && g_lbEntries.Length < limit; i++) {
        auto r = dm.Records[i];
        if (r is null) continue;
        // Your own record comes back with an empty name; an unlabelled row reads as a broken entry.
        string rn = string(r.Name);
        if (Lb_IsTurboMedalRecord(r, rn)) continue;
        LbEntry e;
        e.rank = g_lbEntries.Length + 1;
        if (Text::StripFormatCodes(rn).Length == 0) rn = LocalPlayerName();
        if (rn.Length == 0) rn = "(your record)";
        e.name = Text::OpenplanetFormatCodes(rn);
        e.plainName = Text::StripFormatCodes(rn);
        e.score = r.Time;
        e.fileName = r.GhostName;
        e.url = r.GhostUrl;
        g_lbEntries.InsertLast(e);
    }
    g_lbMapUid = uid;
    g_lbZone = "map";
    g_lbOffset = 0;
    uint mapRecords = g_lbEntries.Length;
    string buddyStatus = Lb_AddTurboBuddyRecords(uid);
    if (!LbFetchStillWanted()) return;
    g_lbStatus = "" + mapRecords + " local record(s) · " + buddyStatus;
#else
    auto rules = CurrentRules();
    if (rules is null || rules.ScoreMgr is null) { g_lbStatus = "No ScoreMgr (not in a race)."; return; }
    string uid = CurrentMapUid();
    if (uid.Length == 0) { g_lbStatus = "No map loaded."; return; }
    string zone = Lb_Zone();
    string context = Lb_ScoreContext(rules.DataFileMgr, uid);
#if MP4
    if (g_lbVehicleContext.Length > 0) context = g_lbVehicleContext;
#endif
    uint count = Lb_PageSize();
    g_lbStatus = "Fetching " + zone + " records " + (offset + 1) + ".." + (offset + count) + " ...";
    auto task = rules.ScoreMgr.MapLeaderBoard_GetPlayerList(MwId(0), uid, context, wstring(zone), offset, count);
    if (task is null) { g_lbStatus = "MapLeaderBoard_GetPlayerList returned null."; return; }
    uint deadline = Time::Now + 20000;
    while (task.IsProcessing && LbFetchStillWanted() && Time::Now < deadline) yield();
    if (!LbFetchStillWanted() || task.IsProcessing) {
        if (task.IsProcessing) task.Cancel();
        rules.ScoreMgr.TaskResult_Release(task.Id);
        g_lbStatus = LbFetchStillWanted() ? "Leaderboard request timed out." : "Abandoned: you left the map.";
        return;
    }
    if (task.HasSucceeded) {
        g_lbEntries.RemoveRange(0, g_lbEntries.Length);
        for (uint i = 0; i < task.LeaderBoardInfo.Length && g_lbEntries.Length < count; i++) {
            auto info = task.LeaderBoardInfo[i];
            if (info is null) continue;
            LbEntry e;
            e.rank = info.Rank;
            e.login = info.Login;
            e.name = Text::OpenplanetFormatCodes(string(info.DisplayName));
            e.plainName = Text::StripFormatCodes(string(info.DisplayName));
            e.score = info.Score;
            e.fileName = string(info.FileName);
            e.url = info.ReplayUrl;
            g_lbEntries.InsertLast(e);
        }
        g_lbMapUid = uid;
        g_lbZone = zone;
        g_lbOffset = offset;
#if MP4
        g_lbFetchedContext = context;
#endif
        g_lbStatus = "" + g_lbEntries.Length + " " + zone + " record(s) from #" + (offset + 1);
        if (context.Length > 0) g_lbStatus += " · " + context;
    } else {
        g_lbStatus = "Leaderboard request failed: " + string(task.ErrorDescription);
        warn("slopReplay++: " + g_lbStatus);
    }
    rules.ScoreMgr.TaskResult_Release(task.Id);
#endif
}

#if TURBO
bool Lb_IsTurboMedalRecord(CGameHighScore@ record, const string &in name) {
    string label = Text::StripFormatCodes(name).Trim().ToLower();
    for (uint level = 1; level <= 4; level++) {
        if (label == MedalName(level) && int(record.Time) == Turbo_MedalTime(level)) return true;
    }
    return false;
}

string Lb_AddTurboBuddyRecords(const string &in uid) {
    auto scores = ScoreMgr();
    if (g_lbEntries.Length >= Lb_PageSize()) return "page full";
    if (scores is null) return "friends records unavailable";
    auto title = TitleManiaApp();
    if (title !is null && title.ScoreMgr !is null && title.DataMgr !is null) {
        int titleCount = Lb_QueryTurboBuddyRecords(title.ScoreMgr, title.DataMgr.MenuUserId, uid);
        if (titleCount >= 0) return "" + titleCount + " friends replay(s)";
    }
    if (!LbFetchStillWanted()) return "friends records unavailable";
    int raceCount = Lb_QueryTurboBuddyRecords(scores, LocalUserId(), uid);
    return raceCount < 0 ? "friends records unavailable" : "" + raceCount + " friends replay(s)";
}

int Lb_QueryTurboBuddyRecords(CGameScoreAndLeaderBoardManagerScript@ scores, MwId userId, const string &in uid) {
    auto task = scores.Campaign_GetBuddiesMapRecord(userId, uid);
    if (task is null) return -1;
    uint64 deadline = Time::Now + 12000;
    while (task.IsProcessing && Time::Now < deadline && LbFetchStillWanted()) yield();

    bool ready = LbFetchStillWanted() && task.HasSucceeded;
    int added = 0;
    if (ready) {
        uint limit = Lb_PageSize();
        for (uint i = 0; i < task.BuddiesChallengeRecord.Length && g_lbEntries.Length < limit; i++) {
            auto record = task.BuddiesChallengeRecord[i];
            if (record is null || record.OpponentRecordTime == 0 || record.OpponentRecordUrl.Length == 0) continue;
            LbEntry entry;
            entry.rank = g_lbEntries.Length + 1;
            entry.login = record.OpponentLogin;
            string name = string(record.OpponentDisplayName);
            entry.plainName = Text::StripFormatCodes(name);
            entry.name = Text::OpenplanetFormatCodes(name);
            entry.score = record.OpponentRecordTime;
            entry.url = record.OpponentRecordUrl;
            g_lbEntries.InsertLast(entry);
            added++;
        }
    }
    if (task.IsProcessing) task.Cancel();
    else if (!ready && LbFetchStillWanted())
        trace("slopReplay++: friends records query " + tostring(task.ErrorType) + " (" + task.ErrorCode + "): " + string(task.ErrorDescription));
    scores.ReleaseTaskResult(task.Id);
    return ready ? added : -1;
}
#endif

LbEntry@ Lb_FindByRank(uint rank) {
    for (uint i = 0; i < g_lbEntries.Length; i++) if (g_lbEntries[i].rank == rank) return g_lbEntries[i];
    return null;
}

// Download the entry's ghost and add it to the race.
bool Lb_Load(uint rank) {
    if (g_busy || g_lbBusy || g_lbMapUid != CurrentMapUid()) return false;
    auto e = Lb_FindByRank(rank);
    if (e is null || e.url.Length == 0) return false;
    LoadBegin();
    startnew(CoroutineFuncUserdataString(Lb_LoadCoro), "" + rank);
    return true;
}

void Lb_LoadCoro(const string &in rankStr) {
    try { LbLoadInner(Text::ParseUInt(rankStr)); }
    catch { SetStatus("Could not open the leaderboard ghost.", true, true); }
    LoadEnd();
}

void LbLoadInner(uint rank) {
#if TURBO
    auto e = Lb_FindByRank(rank);
    if (e is null) { SetStatus("Leaderboard entry #" + rank + " is not in the fetched list.", true, true); return; }
    auto dm = DataMgr();
    if (dm is null) { SetStatus("No DataMgr.", true, true); return; }
    if (e.url.Length == 0) { SetStatus("That record has no ghost url.", true, true); return; }
    string label = "#" + e.rank + " " + (e.plainName.Length > 0 ? e.plainName : e.login);
    SetStatus("Fetching ghost " + label + " ...");
    auto g = dm.GhostRetrieve(e.url);
    if (g is null) { SetStatus("GhostRetrieve returned nothing for " + label + " (" + tostring(dm.LatestResult) + ").", true, true); return; }
    uint deadline = Time::Now + 20000;
    while (g.DataState == CGameGhostScript::EDataState::InProgress && Time::Now < deadline && LoadStillWanted()) yield();
    if (!LoadStillWanted()) { g_lbStatus = "Abandoned: you left the map."; return; }
    if (g.DataState != CGameGhostScript::EDataState::Ready) { SetStatus("Ghost " + label + " came back " + tostring(g.DataState) + ".", true, true); return; }
    auto added = Ghosts_Add(g, "LB " + label);
    if (added !is null) {
        SetStatus("Added leaderboard ghost " + label + " (" + FormatTime(e.score) + ").", true);
        FetchLeaderboardRecordedInputs(added, e.url, e.login);
    }
    else SetStatus("Could not add the ghost " + label + AddRejectedWhy(), true, true);
#else
    auto e = Lb_FindByRank(rank);
    if (e is null) { SetStatus("Leaderboard entry #" + rank + " is not in the fetched list.", true, true); return; }
    auto rules = CurrentRules();
    if (rules is null || rules.DataFileMgr is null) { SetStatus("No DataFileMgr (solo-only surface).", true, true); return; }
    string label = "#" + e.rank + " " + (e.plainName.Length > 0 ? e.plainName : e.login);
    SetStatus("Downloading ghost " + label + " ...");
    auto task = rules.DataFileMgr.Ghost_Download(wstring(e.fileName), e.url);
    if (task is null) { SetStatus("Ghost_Download returned null for " + label, true, true); return; }
    while (task.IsProcessing && LoadStillWanted()) yield();
    if (!LoadStillWanted()) { g_lbStatus = "Abandoned: you left the map."; return; }
    PluginGhost@ added;
    if (task.HasSucceeded && task.Ghost !is null) {
        string source = "LB " + label;
#if MP4
        if (g_lbFetchedContext.Length > 0) source += " (" + g_lbFetchedContext + ")";
#endif
        @added = Ghosts_Add(task.Ghost, source);
        if (added !is null) SetStatus("Added leaderboard ghost " + label + " (" + FormatTime(e.score) + ").", true);
        else SetStatus("RaceGhost_Add rejected the ghost " + label + AddRejectedWhy(), true, true);
    } else if (task.HasSucceeded) {
        SetStatus("Ghost_Download returned no ghost for " + label, true, true);
    } else {
        SetStatus("Ghost_Download failed for " + label + ": " + string(task.ErrorDescription), true, true);
    }
    rules.DataFileMgr.TaskResult_Release(task.Id);
    FetchLeaderboardRecordedInputs(added, e.url, e.login);
#endif
}

Json::Value@ Lb_ToJson() {
    auto o = Json::Object();
    o["mapUid"] = g_lbMapUid;
    o["zone"] = g_lbZone;
    o["offset"] = g_lbOffset;
    o["busy"] = g_lbBusy;
    o["status"] = g_lbStatus;
    auto arr = Json::Array();
    for (uint i = 0; i < g_lbEntries.Length; i++) {
        auto e = g_lbEntries[i];
        auto eo = Json::Object();
        eo["rank"] = e.rank; eo["login"] = e.login; eo["name"] = e.plainName; eo["score"] = e.score;
        eo["fileName"] = e.fileName; eo["url"] = e.url;
        arr.Add(eo);
    }
    o["entries"] = arr;
    return o;
}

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
bool g_lbResolveVehicleContext = false;
string g_lbFetchedContext = "";
string g_lbAutoContext = "";
string g_lbCampaignContext = "";
uint64 g_lbNextContextCheck = 0;
#endif
uint g_lbOffset = 0;
bool g_lbFirstRankOmitted = false;
bool g_lbBusy = false;
string g_lbStatus = "";
string g_lbForMapUid = "";
bool g_lbAutoFetched = false;

uint Lb_PageSize() { return Math::Clamp(S_LeaderboardCount, 1, 50); }

uint Lb_PageSizeAt(uint offset) {
    // TM2's native top-ten query can return rank one when the bulk query skips it.
    return offset == 0 && LbIsZoned ? Math::Min(Lb_PageSize(), uint(10)) : Lb_PageSize();
}

uint Lb_PreviousPageOffset() {
    uint firstSize = Lb_PageSizeAt(0);
    if (g_lbOffset <= firstSize) return 0;
    return g_lbOffset - Math::Min(g_lbOffset - firstSize, Lb_PageSize());
}

bool Lb_WantAutoFetch() {
    if (g_lbBusy || g_busy) return false;
#if MP4
    if (!Race_RunStarted() || InGameMenuOpen()) return false;
    if (g_lbAutoFetched && g_lbVehicleContext.Length == 0 && Time::Now >= g_lbNextContextCheck) {
        g_lbNextContextCheck = Time::Now + 1000;
        string active = Lb_ActiveVehicleContext(g_lbCampaignContext);
        if (active != g_lbAutoContext) {
            g_lbAutoContext = active;
            g_lbFetchedContext = "";
            g_lbEntries.RemoveRange(0, g_lbEntries.Length);
            g_lbOffset = 0;
            g_lbFirstRankOmitted = false;
            g_lbStatus = "";
            g_lbAutoFetched = false;
        }
    }
#endif
    return g_lbEntries.Length == 0 && !g_lbAutoFetched;
}

// The cached list belongs to one map. Dropped as soon as the map changes so a stale board is never shown
// (and never loadable); the Load tab fetches the new map's board by itself the next time it is drawn.
void Lb_OnMapChanged() {
    g_lbEntries.RemoveRange(0, g_lbEntries.Length);
    g_lbMapUid = "";
    g_lbOffset = 0;
    g_lbFirstRankOmitted = false;
    g_lbStatus = "";
    g_lbAutoFetched = false;
#if MP4
    g_lbVehicleContext = "";
    g_lbResolveVehicleContext = false;
    g_lbFetchedContext = "";
    g_lbAutoContext = "";
    g_lbCampaignContext = "";
    g_lbNextContextCheck = 0;
#endif
}

#if TURBO
// Turbo exposes friends' records as a single list without global ranks or zones.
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
string Lb_RecordLabel(CGameManialinkFrame@ frame, const string &in controlId) {
    if (frame is null) return "";
    auto label = cast<CGameManialinkLabel>(frame.GetFirstChild(controlId));
    return label is null ? "" : string(label.Value);
}

CGameManiaAppPlayground@ Lb_ClientApp() {
    auto app = App();
    auto network = app is null ? null : cast<CGameCtnNetwork>(app.Network);
    return network is null ? null : network.ClientManiaAppPlayground;
}

string Lb_ActiveVehicleContext(const string &in campaignContext) {
    // Some title packs keep the campaign's original context after the player
    // picks a different car. Only substitute when the title uses vehicle boards.
    string suffix = campaignContext.EndsWith("2") ? "2" : "";
    if (!Lb_IsMultiVehicle(campaignContext)) return campaignContext;
    auto client = Lb_ClientApp();
    for (uint i = 0; client !is null && i < client.UILayers.Length; i++) {
        auto layer = client.UILayers[i];
        if (layer is null || layer.LocalPage is null) continue;
        auto map = cast<CGameManialinkFrame>(layer.LocalPage.GetFirstChild("FrameMap"));
        string car = Lb_RecordLabel(map, "LabelCar").Trim();
        if (LbVehicles.Find(car) >= 0) return car + suffix;
    }
    // Challenge Campaign appends the selected car to the loaded map name.
    // Its campaign context can be empty and it does not use Envimix's FrameMap.
    auto map = CurrentMap();
    if (map !is null && Lb_IsChallengeCampaign()) {
        string name = Text::StripFormatCodes(string(map.MapName)).Trim();
        int bracket = name.LastIndexOf("[");
        if (bracket >= 0 && name.EndsWith("]")) {
            string car = name.SubStr(bracket + 1, name.Length - uint(bracket) - 2);
            if (LbVehicles.Find(car) >= 0) return car + suffix;
        }
    }
    return campaignContext;
}

bool Lb_IsChallengeCampaign() {
    auto app = App();
    if (app is null || app.ManiaPlanetScriptAPI is null || app.ManiaPlanetScriptAPI.LoadedTitle is null) return false;
    return app.ManiaPlanetScriptAPI.LoadedTitle.TitleId.ToLower() == "challenge_campaign@bigbang1112";
}

// The replay API can return an older nickname. Match the active records
// panel's zone, rank and time. Keep the replay API's names for tied times
// since the panel doesn't expose the account IDs that would disambiguate them.
void Lb_UseRecordsPanelNames(const string &in zone) {
    auto client = Lb_ClientApp();
    if (client is null) return;
    for (uint i = 0; i < client.UILayers.Length; i++) {
        auto layer = client.UILayers[i];
        if (layer is null || layer.LocalPage is null) continue;
        auto panel = cast<CGameManialinkFrame>(layer.LocalPage.GetFirstChild("FrameRecordsPanel"));
        if (panel is null || Lb_RecordLabel(panel, "LabelRecordsZone").ToLower() != zone.ToLower()) continue;
        auto top = cast<CGameManialinkFrame>(panel.GetFirstChild("FrameTopRecords"));
        if (top is null) continue;
        for (uint j = 0; j < top.Controls.Length; j++) {
            auto row = cast<CGameManialinkFrame>(top.Controls[j]);
            if (row is null) continue;
            auto entry = Lb_FindByRank(Text::ParseUInt(Lb_RecordLabel(row, "LabelRank")));
            if (entry is null || FormatTime(entry.score) != Lb_RecordLabel(row, "LabelTime")) continue;
            uint matchingTimes = 0;
            for (uint k = 0; k < g_lbEntries.Length; k++) {
                if (g_lbEntries[k].score == entry.score) matchingTimes++;
            }
            if (matchingTimes != 1) continue;
            auto nameFrame = cast<CGameManialinkFrame>(row.GetFirstChild("FrameRecordNickname"));
            string name = Lb_RecordLabel(nameFrame, "LabelNickname");
            string plainName = Text::StripFormatCodes(name);
            if (plainName.Length == 0) continue;
            entry.name = Text::OpenplanetFormatCodes(name);
            entry.plainName = plainName;
        }
        return;
    }
}

bool Lb_IsMultiVehicle(const string &in context) {
    if (LbVehicles.Find(context) >= 0 || (context.EndsWith("2")
        && LbVehicles.Find(context.SubStr(0, context.Length - 1)) >= 0)) return true;
    auto app = App();
    if (app is null || app.ManiaPlanetScriptAPI is null || app.ManiaPlanetScriptAPI.LoadedTitle is null) return false;
    string title = app.ManiaPlanetScriptAPI.LoadedTitle.TitleId.ToLower();
    return title.Contains("envimix") || title.Contains("challenge");
}

string Lb_OtherVehicleContext(const string &in context) {
    if (LbVehicles.Find(context) >= 0) return context + "2";
    if (!context.EndsWith("2")) return "";
    string base = context.SubStr(0, context.Length - 1);
    return LbVehicles.Find(base) >= 0 ? base : "";
}

bool Lb_HasPlayableReplay(CWebServicesTaskResult_NaturalLeaderBoardInfoListScript@ task) {
    if (!task.HasSucceeded) return false;
    for (uint i = 0; i < task.LeaderBoardInfo.Length; i++) {
        auto row = task.LeaderBoardInfo[i];
        if (row !is null && row.ReplayUrl.Length > 0 && string(row.FileName).Length > 0) return true;
    }
    return false;
}

void Lb_SelectVehicle(const string &in context, bool resolveVehicleContext = false) {
    if ((g_lbVehicleContext == context && g_lbResolveVehicleContext == resolveVehicleContext) || g_lbBusy || g_busy) return;
    g_lbVehicleContext = context;
    g_lbResolveVehicleContext = resolveVehicleContext;
    g_lbFetchedContext = "";
    g_lbEntries.RemoveRange(0, g_lbEntries.Length);
    g_lbMapUid = "";
    g_lbOffset = 0;
    g_lbFirstRankOmitted = false;
    g_lbStatus = "";
    Lb_Fetch(0);
}
#endif
#endif

void Lb_Fetch(uint offset) {
    if (g_lbBusy || g_busy) return;
    g_lbForMapUid = CurrentMapUid();
    if (g_lbForMapUid.Length == 0) return;
    g_lbBusy = true;
    g_lbAutoFetched = true;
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
    string uid = g_lbForMapUid;
    g_lbEntries.RemoveRange(0, g_lbEntries.Length);
    g_lbStatus = Lb_AddTurboBuddyRecords(uid);
    if (!LbFetchStillWanted()) return;
    g_lbMapUid = uid;
    g_lbZone = "friends";
    g_lbOffset = 0;
#else
    auto rules = CurrentRules();
    if (rules is null || rules.ScoreMgr is null) { g_lbStatus = "No ScoreMgr (not in a race)."; return; }
    string uid = CurrentMapUid();
    if (uid.Length == 0) { g_lbStatus = "No map loaded."; return; }
    string zone = Lb_Zone();
    string context = Lb_ScoreContext(rules.DataFileMgr, uid);
#if MP4
    string activeContext = Lb_ActiveVehicleContext(context);
    g_lbCampaignContext = context;
    g_lbAutoContext = activeContext;
    context = activeContext;
    bool resolveVehicle = g_lbResolveVehicleContext || g_lbVehicleContext.Length == 0;
    if (g_lbVehicleContext.Length > 0) {
        context = g_lbVehicleContext;
        if (g_lbResolveVehicleContext && activeContext.EndsWith("2")) context += "2";
    }
    if (g_lbFetchedContext.Length > 0 && offset > 0) context = g_lbFetchedContext;
    string alternate = offset == 0 && resolveVehicle ? Lb_OtherVehicleContext(context) : "";
#endif
    uint count = Lb_PageSizeAt(offset);
    g_lbStatus = "Fetching " + zone + " records " + (offset + 1) + ".." + (offset + count) + " ...";
    // The native list can start at rank 2 even for offset zero. Keep its real
    // ranks and advance the next page past the last record we actually displayed.
    uint fromIndex = offset > 0 && g_lbFirstRankOmitted ? offset + 1 : offset;
    auto task = rules.ScoreMgr.MapLeaderBoard_GetPlayerList(MwId(0), uid, context, wstring(zone), fromIndex, count);
    if (task is null) { g_lbStatus = "MapLeaderBoard_GetPlayerList returned null."; return; }
    uint deadline = Time::Now + 20000;
    while (task.IsProcessing && LbFetchStillWanted() && Time::Now < deadline) yield();
#if MP4
    // A title can serve its default vehicle under one context and the other
    // cars under the alternate spelling. Use at most one native retry.
    if (alternate.Length > 0 && LbFetchStillWanted() && !task.IsProcessing && !Lb_HasPlayableReplay(task)) {
        auto alt = rules.ScoreMgr.MapLeaderBoard_GetPlayerList(MwId(0), uid, alternate, wstring(zone), 0, count);
        if (alt !is null) {
            while (alt.IsProcessing && LbFetchStillWanted() && Time::Now < deadline) yield();
            if (LbFetchStillWanted() && (Lb_HasPlayableReplay(alt)
                || (alt.HasSucceeded && alt.LeaderBoardInfo.Length > 0 && (!task.HasSucceeded || task.LeaderBoardInfo.Length == 0)))) {
                rules.ScoreMgr.TaskResult_Release(task.Id);
                @task = alt;
                context = alternate;
            } else {
                if (alt.IsProcessing) alt.Cancel();
                rules.ScoreMgr.TaskResult_Release(alt.Id);
            }
        }
    }
#endif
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
        if (offset == 0) g_lbFirstRankOmitted = g_lbEntries.Length > 0 && g_lbEntries[0].rank == 2;
#if MP4
        if (offset == 0 && (context == activeContext || (resolveVehicle && context == Lb_OtherVehicleContext(activeContext))))
            Lb_UseRecordsPanelNames(zone);
        g_lbFetchedContext = context;
#endif
        g_lbStatus = "" + g_lbEntries.Length + " " + zone + " record(s)";
        if (g_lbEntries.Length > 0) g_lbStatus += " from #" + g_lbEntries[0].rank;
        if (context.Length > 0) g_lbStatus += " · " + context;
    } else {
        g_lbStatus = "Leaderboard request failed: " + string(task.ErrorDescription);
        warn("slopReplay++: " + g_lbStatus);
    }
    rules.ScoreMgr.TaskResult_Release(task.Id);
#endif
}

#if TURBO
string Lb_AddTurboBuddyRecords(const string &in uid) {
    auto scores = ScoreMgr();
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
        task.SortByOpponentRecordTime();
        string localLogin = GetLocalLogin();
        uint limit = Lb_PageSize();
        for (uint i = 0; i < task.BuddiesChallengeRecord.Length && g_lbEntries.Length < limit; i++) {
            auto record = task.BuddiesChallengeRecord[i];
            if (record is null || record.OpponentRecordTime == 0 || record.OpponentRecordUrl.Length == 0
                || (localLogin.Length > 0 && record.OpponentLogin == localLogin)) continue;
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
bool Lb_Load(uint rank, bool watch = false) {
    if (g_busy || g_lbBusy || g_lbMapUid != CurrentMapUid()) return false;
    auto e = Lb_FindByRank(rank);
    if (e is null || e.url.Length == 0) return false;
    LoadBegin();
    startnew(CoroutineFuncUserdataString(Lb_LoadCoro), (watch ? "1" : "0") + rank);
    return true;
}

void Lb_LoadCoro(const string &in rankStr) {
    try { LbLoadInner(Text::ParseUInt(rankStr.SubStr(1)), rankStr.StartsWith("1")); }
    catch { SetStatus("Could not open the leaderboard ghost.", true, true); }
    LoadEnd();
}

void LbLoadInner(uint rank, bool watch) {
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
        if (watch) Spectate_Queue(added);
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
    if (watch) Spectate_Queue(added);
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

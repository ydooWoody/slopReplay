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
const string LbDefaultVehicle = "DefaultCar";
string g_lbVehicleContext = "";
bool g_lbResolveVehicleContext = false;
string g_lbFetchedContext = "";
string g_lbAutoContext = "";
string g_lbCampaignContext = "";
uint64 g_lbNextContextCheck = 0;
#endif
uint g_lbOffset = 0;
uint g_lbNextOffset = 0;
array<uint> g_lbPreviousOffsets;
bool g_lbFirstRankOmitted = false;
bool g_lbBusy = false;
string g_lbStatus = "";
string g_lbForMapUid = "";
bool g_lbAutoFetched = false;
string g_lbLoadingKey;

uint Lb_PageSize() { return Math::Clamp(S_LeaderboardCount, 1, 50); }

uint Lb_PreviousPageOffset() {
    return g_lbPreviousOffsets.Length == 0 ? 0 : g_lbPreviousOffsets[g_lbPreviousOffsets.Length - 1];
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
            g_lbNextOffset = 0;
            g_lbPreviousOffsets.RemoveRange(0, g_lbPreviousOffsets.Length);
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
    g_lbNextOffset = 0;
    g_lbPreviousOffsets.RemoveRange(0, g_lbPreviousOffsets.Length);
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

string Lb_MapDefaultVehicle() {
    auto map = CurrentMap();
    if (map is null) return "";
    string environment = map.CollectionName;
    if (environment == "Canyon" || environment == "Stadium" || environment == "Valley" || environment == "Lagoon")
        return environment + "Car";
    return "";
}

bool Lb_IsNadeoEnvimix() {
    auto app = App();
    return app !is null && app.ManiaPlanetScriptAPI !is null && app.ManiaPlanetScriptAPI.LoadedTitle !is null
        && app.ManiaPlanetScriptAPI.LoadedTitle.TitleId.ToLower() == "nadeo_envimix@bigbang1112";
}

bool Lb_UsesVanillaReplays() {
    return g_lbVehicleContext == LbDefaultVehicle && Lb_IsNadeoEnvimix();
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
    g_lbNextOffset = 0;
    g_lbPreviousOffsets.RemoveRange(0, g_lbPreviousOffsets.Length);
    g_lbFirstRankOmitted = false;
    g_lbStatus = "";
    if (!Lb_UsesVanillaReplays()) Lb_Fetch(0);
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

#if !TURBO
void Lb_AppendPage(array<LbEntry@>@ entries, CWebServicesTaskResult_NaturalLeaderBoardInfoListScript@ task,
    uint afterRank, uint limit) {
    for (uint i = 0; i < task.LeaderBoardInfo.Length && entries.Length < limit; i++) {
        auto info = task.LeaderBoardInfo[i];
        if (info is null || info.Rank <= afterRank) continue;
        LbEntry e;
        e.rank = info.Rank;
        e.login = info.Login;
        e.name = Text::OpenplanetFormatCodes(string(info.DisplayName));
        e.plainName = Text::StripFormatCodes(string(info.DisplayName));
        e.score = info.Score;
        e.fileName = string(info.FileName);
        e.url = info.ReplayUrl;
        entries.InsertLast(e);
        afterRank = e.rank;
    }
}
#endif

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
    string alternate = offset == 0 && resolveVehicle ? Lb_OtherVehicleContext(context) : "";
    bool explicitDefault = g_lbVehicleContext == LbDefaultVehicle;
    bool tryDefault = offset == 0 && !Lb_IsNadeoEnvimix() && (explicitDefault || (resolveVehicle && Lb_IsMultiVehicle(g_lbCampaignContext)
        && (context == Lb_MapDefaultVehicle() || (alternate.Length > 0 && alternate == Lb_MapDefaultVehicle()))));
    if (explicitDefault && offset == 0) {
        context = "";
        alternate = LbDefaultVehicle;
    }
    if (g_lbMapUid == uid && offset > 0) context = g_lbFetchedContext;
#endif
    uint pageSize = Lb_PageSize();
    // The top-ten query can return rank one when TM2's bulk query omits it.
    uint count = offset == 0 ? Math::Min(pageSize, uint(10)) : Math::Min(pageSize + 1, uint(50));
    g_lbStatus = "Fetching " + zone + " records " + (offset + 1) + ".." + (offset + pageSize) + " ...";
    // Overlap one rank because the bulk query can start one row late. Append only new ranks.
    uint fromIndex = offset == 0 ? 0 : offset - 1;
    auto task = rules.ScoreMgr.MapLeaderBoard_GetPlayerList(MwId(0), uid, context, wstring(zone), fromIndex, count);
    uint deadline = Time::Now + 20000;
    while (task !is null && task.IsProcessing && LbFetchStillWanted() && Time::Now < deadline) yield();
#if MP4
    // Some title packs file the original car under the base board, separately
    // from the other vehicles. Only probe it for a matching default car.
    array<string> fallbacks;
    if (alternate.Length > 0 && alternate != context) fallbacks.InsertLast(alternate);
    if (tryDefault && !explicitDefault && context.Length > 0) fallbacks.InsertLast("");
    for (uint i = 0; i < fallbacks.Length && LbFetchStillWanted() && Time::Now < deadline
        && (task is null || (!task.IsProcessing && !Lb_HasPlayableReplay(task))); i++) {
        string retryContext = fallbacks[i];
        auto alt = rules.ScoreMgr.MapLeaderBoard_GetPlayerList(MwId(0), uid, retryContext, wstring(zone), 0, count);
        if (alt !is null) {
            while (alt.IsProcessing && LbFetchStillWanted() && Time::Now < deadline) yield();
            if (LbFetchStillWanted() && !alt.IsProcessing && (task is null || Lb_HasPlayableReplay(alt)
                || (alt.HasSucceeded && alt.LeaderBoardInfo.Length > 0 && (!task.HasSucceeded || task.LeaderBoardInfo.Length == 0)))) {
                if (task !is null) rules.ScoreMgr.TaskResult_Release(task.Id);
                @task = alt;
                context = retryContext;
            } else {
                if (alt.IsProcessing) alt.Cancel();
                rules.ScoreMgr.TaskResult_Release(alt.Id);
            }
        }
    }
#endif
    if (task is null) { g_lbStatus = "Leaderboard unavailable for this car."; return; }
    if (!LbFetchStillWanted() || task.IsProcessing) {
        if (task.IsProcessing) task.Cancel();
        rules.ScoreMgr.TaskResult_Release(task.Id);
        g_lbStatus = LbFetchStillWanted() ? "Leaderboard request timed out." : "Abandoned: you left the map.";
        return;
    }
    if (task.HasSucceeded) {
        array<LbEntry@> entries;
        Lb_AppendPage(entries, task, offset, pageSize);
        bool firstRankOmitted = offset == 0 && entries.Length > 0 && entries[0].rank == 2;
        bool hasMore = task.LeaderBoardInfo.Length >= count || entries.Length == pageSize
            || (firstRankOmitted && task.LeaderBoardInfo.Length + 1 == count);
        rules.ScoreMgr.TaskResult_Release(task.Id);
        // A full top-ten response is one metadata request away from the configured page size.
        if (offset == 0 && hasMore && entries.Length > 0 && entries.Length < pageSize && Time::Now < deadline) {
            uint lastRank = entries[entries.Length - 1].rank;
            uint remaining = pageSize - entries.Length + 1;
            auto more = rules.ScoreMgr.MapLeaderBoard_GetPlayerList(MwId(0), uid, context, wstring(zone), lastRank - 1, remaining);
            if (more !is null) {
                while (more.IsProcessing && LbFetchStillWanted() && Time::Now < deadline) yield();
                if (LbFetchStillWanted() && more.HasSucceeded) {
                    Lb_AppendPage(entries, more, lastRank, pageSize);
                    hasMore = more.LeaderBoardInfo.Length >= remaining || entries.Length == pageSize;
                }
                if (more.IsProcessing) more.Cancel();
                rules.ScoreMgr.TaskResult_Release(more.Id);
            }
        }
        if (!LbFetchStillWanted()) return;
        if (entries.Length == 0 && offset > g_lbOffset) {
            g_lbNextOffset = 0;
            g_lbStatus = "No more " + zone + " records.";
            return;
        }
        if (offset == 0) g_lbPreviousOffsets.RemoveRange(0, g_lbPreviousOffsets.Length);
        else if (offset > g_lbOffset) g_lbPreviousOffsets.InsertLast(g_lbOffset);
        else if (offset < g_lbOffset && g_lbPreviousOffsets.Length > 0)
            g_lbPreviousOffsets.RemoveLast();
        g_lbEntries = entries;
        g_lbNextOffset = hasMore && entries.Length > 0 ? entries[entries.Length - 1].rank : 0;
        g_lbMapUid = uid;
        g_lbZone = zone;
        g_lbOffset = offset;
        if (offset == 0) g_lbFirstRankOmitted = g_lbEntries.Length > 0 && g_lbEntries[0].rank == 2;
#if MP4
        string activeAlternate = Lb_OtherVehicleContext(activeContext);
        string defaultVehicle = Lb_MapDefaultVehicle();
        if (offset == 0 && (context == activeContext
            || (resolveVehicle && context.Length > 0 && context == activeAlternate)
            || (context.Length == 0 && defaultVehicle.Length > 0
                && (defaultVehicle == activeContext || defaultVehicle == activeAlternate))))
            Lb_UseRecordsPanelNames(zone);
        g_lbFetchedContext = context;
#endif
        g_lbStatus = "" + g_lbEntries.Length + " " + zone + " record(s)";
        if (g_lbEntries.Length > 0) g_lbStatus += " from #" + g_lbEntries[0].rank;
        if (context.Length > 0) g_lbStatus += " · " + context;
#if MP4
        else if (g_lbVehicleContext == LbDefaultVehicle || Lb_IsMultiVehicle(g_lbCampaignContext))
            g_lbStatus += " · Default car";
#endif
        return;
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
        ReplayTrace("slopReplay++: friends records query " + tostring(task.ErrorType) + " (" + task.ErrorCode + "): " + string(task.ErrorDescription));
    scores.ReleaseTaskResult(task.Id);
    return ready ? added : -1;
}
#endif

LbEntry@ Lb_FindByRank(uint rank) {
    for (uint i = 0; i < g_lbEntries.Length; i++) if (g_lbEntries[i].rank == rank) return g_lbEntries[i];
    return null;
}

string Lb_ReplayKey(LbEntry@ entry) {
    string identity = entry.login.Length > 0 ? entry.login + "|" + entry.score : entry.url;
#if MP4
    if (entry.login.Length > 0) identity = g_lbFetchedContext + "|" + identity;
#endif
    return g_lbMapUid + "|" + identity;
}

PluginGhost@ Lb_FindAdded(const string &in key) {
    for (uint i = 0; i < g_ghosts.Length; i++) {
        auto ghost = g_ghosts[i];
        if (ghost.leaderboardKey == key && Ghosts_CanRemove(ghost)) return ghost;
    }
    return null;
}

// Download the entry's ghost and add it to the race.
bool Lb_Load(uint rank, bool watch = false, bool stageOnly = false) {
    if (g_busy || g_lbBusy || g_lbMapUid != CurrentMapUid()) return false;
    auto e = Lb_FindByRank(rank);
    if (e is null || e.url.Length == 0) return false;
    string key = Lb_ReplayKey(e);
    auto ghost = Lb_FindAdded(key);
    if (ghost !is null) {
        if (watch) Spectate_Queue(ghost);
        return true;
    }
    g_lbLoadingKey = key;
    LoadBegin();
    startnew(CoroutineFuncUserdataString(Lb_LoadCoro), (watch ? "1" : stageOnly ? "2" : "0") + rank);
    return true;
}

void Lb_LoadCoro(const string &in rankStr) {
    try { LbLoadInner(Text::ParseUInt(rankStr.SubStr(1)), rankStr.StartsWith("1"), rankStr.StartsWith("2")); }
    catch { SetStatus("Could not open the leaderboard ghost.", true, true); }
    g_lbLoadingKey = "";
    LoadEnd();
}

void LbLoadInner(uint rank, bool watch, bool stageOnly) {
    if (!LoadStillWanted()) return;
    auto e = Lb_FindByRank(rank);
    if (e is null) { SetStatus("Leaderboard entry #" + rank + " is not in the fetched list.", true, true); return; }
    string key = g_lbLoadingKey;
    string label = "#" + e.rank + " " + (e.plainName.Length > 0 ? e.plainName : e.login);
    string source = "LB " + label;
    PluginGhost@ added;
#if TURBO
    auto dm = DataMgr();
    if (dm is null) { SetStatus("No DataMgr.", true, true); return; }
    if (e.url.Length == 0) { SetStatus("That record has no ghost url.", true, true); return; }
    SetStatus("Fetching ghost " + label + " ...");
    if (watch) TurboWatchLog_Step("Leaderboard Watch | rank: " + rank + " | calling GhostRetrieve");
    auto g = dm.GhostRetrieve(e.url);
    if (watch) TurboWatchLog_Step("Leaderboard GhostRetrieve returned | handle: " + (g !is null));
    if (g is null) { SetStatus("GhostRetrieve returned nothing for " + label + " (" + tostring(dm.LatestResult) + ").", true, true); return; }
    uint deadline = Time::Now + 20000;
    while (g.DataState == CGameGhostScript::EDataState::InProgress && Time::Now < deadline && LoadStillWanted()) yield();
    if (!LoadStillWanted()) { g_lbStatus = "Abandoned: you left the map."; return; }
    if (g.DataState != CGameGhostScript::EDataState::Ready) { SetStatus("Ghost " + label + " came back " + tostring(g.DataState) + ".", true, true); return; }
    @added = Ghosts_Add(g, source, false, 0, 0, !stageOnly);
#else
    auto rules = CurrentRules();
    if (rules is null || rules.DataFileMgr is null) { SetStatus("No DataFileMgr (solo-only surface).", true, true); return; }
    auto dfm = rules.DataFileMgr;
    SetStatus("Downloading ghost " + label + " ...");
    auto task = dfm.Ghost_Download(wstring(e.fileName), e.url);
    if (task is null) { SetStatus("Ghost_Download returned null for " + label, true, true); return; }
    uint64 deadline = Time::Now + 20000;
    while (task.IsProcessing && LoadStillWanted() && Time::Now < deadline) yield();
    if (!LoadStillWanted() || task.IsProcessing) {
        if (task.IsProcessing) task.Cancel();
        dfm.TaskResult_Release(task.Id);
        SetStatus(LoadStillWanted() ? "The ghost download timed out. Try this record again." : "Ghost download cancelled after leaving the map.", true);
        return;
    }
    if (task.HasSucceeded && task.Ghost !is null) {
#if MP4
        if (g_lbFetchedContext.Length > 0) source += " (" + g_lbFetchedContext + ")";
#endif
        @added = Ghosts_Add(task.Ghost, source, false, 0, 0, !stageOnly);
        dfm.TaskResult_Release(task.Id);
    } else {
        string reason = task.HasSucceeded ? "The server returned no ghost." : string(task.ErrorDescription);
        dfm.TaskResult_Release(task.Id);
        SetStatus("Could not load " + label + ". " + reason, true, true);
        return;
    }
#endif
    if (added is null) {
        SetStatus("Could not add the ghost " + label + AddRejectedWhy(), true, true);
        return;
    }
    added.sectorMap = g_loadForMapUid;
    added.sectorTitle = Sector_Title();
    added.sectorPB = e.login.Length > 0 && e.login == GetLocalLogin();
    added.leaderboardKey = key;
    added.recordedLeaderboardLogin = e.login;
    added.leaderboardInputUrl = e.url;
    SetStatus("Added " + label + " (" + FormatTime(e.score) + ")."
        + (stageOnly ? " It will start on your next restart." : ""), true);
    if (watch) Spectate_Queue(added);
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

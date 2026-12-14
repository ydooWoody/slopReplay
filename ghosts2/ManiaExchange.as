#if MP4 || TURBO
const string MxBaseUrl = "https://tm.mania.exchange";
const uint MxReplayLimit = 32 * 1024 * 1024;
const uint MxApiLimit = 512 * 1024;

class MxReplay {
    uint id;
    string driver;
    uint time;
}

array<MxReplay@> g_mxReplays;
string g_mxMap;
string g_mxStatus;
bool g_mxFetching = false;

string Mx_ReplayFolder() {
#if MP4
    // Replay_Load can open downloaded replays from Maniaplanet's Replays directory.
    return NormalizeDir(IO::FromUserGameFolder("Replays/slopReplay++ MX"));
#else
    return NormalizeDir(IO::FromStorageFolder("maniaexchange"));
#endif
}

Net::HttpRequest@ Mx_Request(const string &in endpoint, const string &in uid, uint maxBytes) {
    auto request = Net::HttpRequest();
    request.Method = Net::HttpMethod::Get;
    request.Url = MxBaseUrl + endpoint;
    request.Headers["User-Agent"] = "slopReplay/" + PluginVersion + " (Openplanet plugin)";
    request.Start();
    uint64 deadline = Time::Now + 20000;
    while (!request.Finished() && CurrentMapUid() == uid
        && Time::Now < deadline && ReplayDownloadWithinLimit(request, maxBytes)) yield();
    if (!request.Finished()) {
        ReplayCancelDownload(request);
        return null;
    }
    if (CurrentMapUid() != uid || !ReplayDownloadWithinLimit(request, maxBytes)) return null;
    return request;
}

void Mx_Fetch(const string &in uid) {
    try { Mx_FetchInner(uid); }
    catch { if (CurrentMapUid() == uid) g_mxStatus = "Could not read the ManiaExchange response."; }
    g_mxFetching = false;
}

void Mx_FetchInner(const string &in uid) {
    auto mapRequest = Mx_Request("/api/maps?fields=MapId%2CMapUid&uid=" + uid, uid, MxApiLimit);
    if (CurrentMapUid() != uid) return;
    if (mapRequest is null || mapRequest.ResponseCode() != 200) {
        g_mxStatus = "Could not look up this map on ManiaExchange.";
        return;
    }
    auto maps = Json::Parse(mapRequest.String());
    uint mapId = 0;
    if (maps.GetType() == Json::Type::Object && maps.HasKey("Results")) {
        auto results = maps["Results"];
        for (uint i = 0; i < results.Length; i++) {
            auto map = results[i];
            if (string(map["MapUid"]) != uid) continue;
            int id = int(map["MapId"]);
            if (id > 0) mapId = uint(id);
            break;
        }
    }
    if (mapId == 0) {
        g_mxStatus = "This map version is not listed on TM2 ManiaExchange.";
        return;
    }
    uint count = Lb_PageSize();
    auto request = Mx_Request("/api/replays?best=1&count=" + count + "&mapId=" + mapId, uid, MxApiLimit);
    if (CurrentMapUid() != uid) return;
    if (request is null || request.ResponseCode() != 200) {
        g_mxStatus = "Could not fetch the ManiaExchange replays.";
        return;
    }
    auto json = Json::Parse(request.String());
    if (json.GetType() != Json::Type::Object || !json.HasKey("Results")) {
        g_mxStatus = "ManiaExchange returned an unexpected replay list.";
        return;
    }
    auto results = json["Results"];
    for (uint i = 0; i < results.Length && g_mxReplays.Length < count; i++) {
        auto item = results[i];
        if (!item.HasKey("HasFile") || !bool(item["HasFile"]) || !item.HasKey("ReplayId") || !item.HasKey("ReplayTime")) continue;
        MxReplay row;
        int id = int(item["ReplayId"]);
        int time = int(item["ReplayTime"]);
        if (id <= 0 || time <= 0 || time == 0x7fffffff) continue;
        row.id = uint(id);
        row.time = uint(time);
        auto user = item["User"];
        row.driver = user.GetType() != Json::Type::Object || !user.HasKey("Name") ? "Unknown driver" : string(user["Name"]);
        g_mxReplays.InsertLast(row);
    }
    g_mxStatus = g_mxReplays.IsEmpty() ? "No downloadable runs for this map." : "" + g_mxReplays.Length + " downloadable runs";
}

void Mx_Load(const string &in uidAndId) {
    try {
        auto arguments = uidAndId.Split("/");
        Mx_LoadInner(arguments[0], arguments[1]);
    } catch {
        SetStatus("Could not cache or open the ManiaExchange replay.", true, true);
    }
    LoadEnd();
}

void Mx_LoadInner(const string &in uid, const string &in id) {
    if (!LoadStillWanted() || uid != CurrentMapUid()) return;
    string folder = Mx_ReplayFolder() + uid + "/";
    string path = folder + "MX-" + id + ".Replay.Gbx";
    SavedReplay@ header;
    if (IO::FileExists(path)) @header = SavedReplays_ReadHeader(path);
    if (header is null || header.mapUid != uid) {
        SetStatus("Downloading ManiaExchange replay #" + id + " ...");
        auto request = Mx_Request("/recordgbx/" + id, uid, MxReplayLimit);
        if (!LoadStillWanted()) return;
        if (request is null || request.ResponseCode() != 200) {
            SetStatus("Could not download ManiaExchange replay #" + id + ".", true, true);
            return;
        }
        IO::CreateFolder(folder);
        string staging = path + ".partial";
        request.SaveToFile(staging);
        @header = SavedReplays_ReadHeader(staging);
        if (header is null || header.mapUid != uid) {
            IO::Delete(staging);
            SetStatus("That ManiaExchange file is unreadable or belongs to a different map version.", true, true);
            return;
        }
        if (IO::FileExists(path)) IO::Delete(path);
        IO::Move(staging, path);
    }
    LoadReplayInner(path, true);
}

void DrawManiaExchangeTab() {
    string uid = CurrentMapUid();
    if (uid != g_mxMap) {
        g_mxMap = uid;
        g_mxReplays.RemoveRange(0, g_mxReplays.Length);
        g_mxStatus = "";
    }
    if (!ValidRecordedMapUid(uid) || CurrentRules() is null) {
        UI::TextWrapped("Open a solo map to look up its replays on ManiaExchange.");
        return;
    }
    UI::BeginDisabled(g_mxFetching || g_busy);
    if (UI::Button(Icons::Globe + " Fetch this map's replays")) {
        g_mxFetching = true;
        g_mxReplays.RemoveRange(0, g_mxReplays.Length);
        g_mxStatus = "Looking up this map ...";
        startnew(CoroutineFuncUserdataString(Mx_Fetch), uid);
    }
    UI::EndDisabled();
    if (g_mxStatus.Length > 0) UI::TextWrapped(g_mxStatus);
    if (g_mxReplays.IsEmpty() || !UI::BeginTable("mx-replays", 3, UI::TableFlags::RowBg)) return;
    UI::TableSetupColumn("Driver", UI::TableColumnFlags::WidthStretch);
    UI::TableSetupColumn("Time", UI::TableColumnFlags::WidthFixed, 90);
    UI::TableSetupColumn("", UI::TableColumnFlags::WidthFixed, 70);
    UI::TableHeadersRow();
    for (uint i = 0; i < g_mxReplays.Length; i++) {
        auto row = g_mxReplays[i];
        UI::TableNextRow();
        UI::TableNextColumn();
        UI::Text(Text::StripFormatCodes(row.driver));
        UI::TableNextColumn();
        UI::Text(FormatTime(row.time));
        UI::TableNextColumn();
        UI::BeginDisabled(g_busy || g_mxFetching);
        if (UI::Button("Load##mx" + row.id)) {
            LoadBegin();
            startnew(CoroutineFuncUserdataString(Mx_Load), uid + "/" + row.id);
        }
        UI::EndDisabled();
    }
    UI::EndTable();
}
#endif

#if MP4 || TURBO
const string MxBaseUrl = "https://tm.mania.exchange";
const uint MxReplayLimit = 32 * 1024 * 1024;
const uint MxApiLimit = 512 * 1024;
const uint MxListLimit = 10;
const int64 MxCacheSeconds = 24 * 60 * 60;
const int64 MxFailureBackoffSeconds = 60;
const int64 MxRateLimitBackoffSeconds = 15 * 60;

[Setting hidden]
string S_MxRetryAfter = "0";

class MxReplay {
    uint id;
    string driver;
    uint time;
}

array<MxReplay@> g_mxReplays;
string g_mxMap;
string g_mxStatus;
bool g_mxFetching = false;
uint g_mxMapId = 0;
int64 g_mxFetchedAt = 0;

bool Mx_IsThrottled() {
    int64 retryAfter = 0;
    return Text::TryParseInt64(S_MxRetryAfter, retryAfter) && Time::Stamp < retryAfter;
}

string Mx_CatalogPath(const string &in uid) {
    return IO::FromStorageFolder("mx-catalog/" + uid + ".json");
}

void Mx_ReadRows(Json::Value@ results) {
    g_mxReplays.Resize(0);
    for (uint i = 0; i < results.Length && g_mxReplays.Length < MxListLimit; i++) {
        auto item = results[i];
        if (!item.HasKey("HasFile") || !bool(item["HasFile"]) || !item.HasKey("ReplayId") || !item.HasKey("ReplayTime")) continue;
        int id = int(item["ReplayId"]);
        int time = int(item["ReplayTime"]);
        if (id <= 0 || time <= 0 || time == 0x7fffffff) continue;
        MxReplay row;
        row.id = uint(id);
        row.time = uint(time);
        auto user = item["User"];
        row.driver = user.GetType() != Json::Type::Object || !user.HasKey("Name") ? "Unknown driver" : string(user["Name"]);
        g_mxReplays.InsertLast(row);
    }
    g_mxStatus = g_mxReplays.IsEmpty() ? "No downloadable runs for this map." : "" + g_mxReplays.Length + " downloadable runs";
}

void Mx_ReadCatalog(const string &in uid) {
    string path = Mx_CatalogPath(uid);
    if (!IO::FileExists(path)) return;
    try {
        auto cache = Json::FromFile(path);
        if (cache.GetType() != Json::Type::Object || !cache.HasKey("mapId")
            || !cache.HasKey("fetchedAt") || !cache.HasKey("rows")) return;
        if (cache["rows"].GetType() != Json::Type::Array) return;
        g_mxMapId = uint(cache["mapId"]);
        g_mxFetchedAt = int64(cache["fetchedAt"]);
        Mx_ReadRows(cache["rows"]);
        if (g_mxMapId == 0) g_mxStatus = "This map version is not listed on TM2 ManiaExchange.";
    } catch {
        g_mxMapId = 0;
        g_mxFetchedAt = 0;
    }
}

void Mx_SaveCatalog(const string &in uid, Json::Value@ rows) {
    g_mxFetchedAt = Time::Stamp;
    try {
        auto cache = Json::Object();
        cache["mapId"] = g_mxMapId;
        cache["fetchedAt"] = g_mxFetchedAt;
        cache["rows"] = rows;
        IO::CreateFolder(IO::FromStorageFolder("mx-catalog"));
        IO::File file(Mx_CatalogPath(uid), IO::FileMode::Write);
        file.WriteLine(Json::Write(cache));
    } catch {
        warn("Could not cache the ManiaExchange replay list.");
    }
}

string Mx_ReplayFolder() {
#if MP4
    // Replay_Load can open downloaded replays from Maniaplanet's Replays directory.
    return NormalizeDir(IO::FromUserGameFolder("Replays/slopReplay++ MX"));
#else
    return NormalizeDir(IO::FromStorageFolder("maniaexchange"));
#endif
}

Net::HttpRequest@ Mx_Request(const string &in endpoint, const string &in uid, uint maxBytes) {
    if (CurrentMapUid() != uid || Mx_IsThrottled()) return null;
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
        if (CurrentMapUid() == uid) S_MxRetryAfter = "" + (Time::Stamp + MxFailureBackoffSeconds);
        return null;
    }
    int code = request.ResponseCode();
    if (code != 200) {
        int64 delay = code == 403 || code == 429 || code == 503 ? MxRateLimitBackoffSeconds : MxFailureBackoffSeconds;
        S_MxRetryAfter = "" + (Time::Stamp + delay);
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
    if (g_mxMapId == 0) {
        auto mapRequest = Mx_Request("/api/maps?fields=MapId%2CMapUid&count=1&uid=" + uid, uid, MxApiLimit);
        if (CurrentMapUid() != uid) return;
        if (mapRequest is null || mapRequest.ResponseCode() != 200) {
            g_mxStatus = "Could not look up this map on ManiaExchange.";
            return;
        }
        string response = mapRequest.String();
        if (response.Length > MxApiLimit) return;
        auto maps = Json::Parse(response);
        if (maps.GetType() != Json::Type::Object || !maps.HasKey("Results")
            || maps["Results"].GetType() != Json::Type::Array) {
            g_mxStatus = "ManiaExchange returned an unexpected map list.";
            return;
        }
        auto results = maps["Results"];
        for (uint i = 0; i < results.Length; i++) {
            auto map = results[i];
            if (string(map["MapUid"]) != uid) continue;
            int id = int(map["MapId"]);
            if (id > 0) g_mxMapId = uint(id);
            break;
        }
    }
    if (g_mxMapId == 0) {
        g_mxStatus = "This map version is not listed on TM2 ManiaExchange.";
        Mx_SaveCatalog(uid, Json::Array());
        return;
    }
    auto request = Mx_Request("/api/replays?best=1&fields=ReplayId%2CReplayTime%2CHasFile%2CUser&count="
        + MxListLimit + "&mapId=" + g_mxMapId, uid, MxApiLimit);
    if (CurrentMapUid() != uid) return;
    if (request is null || request.ResponseCode() != 200) {
        g_mxStatus = "Could not fetch the ManiaExchange replays.";
        return;
    }
    string response = request.String();
    if (response.Length > MxApiLimit) return;
    auto json = Json::Parse(response);
    if (json.GetType() != Json::Type::Object || !json.HasKey("Results")
        || json["Results"].GetType() != Json::Type::Array) {
        g_mxStatus = "ManiaExchange returned an unexpected replay list.";
        return;
    }
    Mx_ReadRows(json["Results"]);
    Mx_SaveCatalog(uid, json["Results"]);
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
        if (Mx_IsThrottled()) {
            SetStatus("ManiaExchange requests are paused after a failed request. Try again later.", true, true);
            return;
        }
        SetStatus("Downloading ManiaExchange replay #" + id + " ...");
        auto request = Mx_Request("/recordgbx/" + id, uid, MxReplayLimit);
        if (!LoadStillWanted()) return;
        if (request is null || request.ResponseCode() != 200) {
            SetStatus("Could not download ManiaExchange replay #" + id + ".", true, true);
            return;
        }
        IO::CreateFolder(folder);
        string staging = path + ".partial";
        if (!ReplaySaveDownload(request, staging, MxReplayLimit)) {
            IO::Delete(staging);
            SetStatus("That ManiaExchange replay is empty or too large.", true, true);
            return;
        }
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
        g_mxMapId = 0;
        g_mxFetchedAt = 0;
        if (ValidRecordedMapUid(uid)) Mx_ReadCatalog(uid);
    }
    if (!ValidRecordedMapUid(uid) || CurrentRules() is null) {
        UI::TextWrapped("Open a solo map to look up its replays on ManiaExchange.");
        return;
    }
    bool fresh = g_mxFetchedAt > 0 && Time::Stamp >= g_mxFetchedAt && Time::Stamp - g_mxFetchedAt < MxCacheSeconds;
    if (fresh) {
        UI::TextDisabled("Cached for 24 hours");
    } else {
        UI::BeginDisabled(g_mxFetching || g_busy || Mx_IsThrottled());
        if (UI::Button(Icons::Globe + " Fetch this map's replays")) {
            g_mxFetching = true;
            g_mxStatus = "Looking up this map ...";
            startnew(CoroutineFuncUserdataString(Mx_Fetch), uid);
        }
        UI::EndDisabled();
    }
    if (Mx_IsThrottled()) UI::TextDisabled("ManiaExchange requests are paused after a failed request.");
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
        if (UI::Button("Watch##mx" + row.id)) {
            LoadBegin();
            startnew(CoroutineFuncUserdataString(Mx_Load), uid + "/" + row.id);
        }
        UI::EndDisabled();
    }
    UI::EndTable();
}
#endif

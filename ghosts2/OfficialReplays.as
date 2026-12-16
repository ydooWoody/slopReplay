#if MP4
// Unlike the in-game ScoreMgr, the master-server request can name the original title.
// Protocol reference: BigBang1112's ManiaAPI.MasterServer MP4 client.
const string OfficialBoardUrl = "https://relay01.v04.maniaplanet.com/game/request.php";
const uint OfficialBoardCount = 10;
const uint OfficialBoardMaxBytes = 128 * 1024;
const int64 OfficialBoardCacheSeconds = 24 * 60 * 60;
const int64 OfficialBoardCooldownSeconds = 60;
const int64 OfficialFailureCooldownSeconds = 15 * 60;

[Setting hidden]
string S_OfficialNextFetch = "0";

array<LbEntry@> officialEntries;
string officialMapUid;
string officialStatus;
int64 officialFetchedAt;
bool officialFetching;
uint64 officialDownloadRetryAt;

string OfficialBoard_Title() {
    string car = Lb_MapDefaultVehicle();
    return car.Length == 0 ? "" : "TM" + car.SubStr(0, car.Length - 3) + "@nadeo";
}

bool OfficialBoard_OnMap(const string &in uid) {
    return Lb_IsNadeoEnvimix() && CurrentMapUid() == uid;
}

string OfficialReplay_Url(const string &in raw) {
    string url = raw.Trim();
    if (url.StartsWith("http://")) url = "https://" + url.SubStr(7);
    // The official relay returns direct object URLs. Do not follow redirects or arbitrary hosts.
    if (url.StartsWith("https://s3-eu-west-1.amazonaws.com/")
        || url.StartsWith("https://s3.eu-west-1.amazonaws.com/")) return url;
    return "";
}

bool OfficialBoard_Parse(const string &in xml) {
    if (xml.Length == 0 || xml.Length > OfficialBoardMaxBytes) return false;
    auto doc = XML::Document(xml);
    auto root = doc.Root();
    if (root.Name() != "r") root = root.Child("r");
    if (!root) return false;
    auto response = root.Child("r");
    auto content = response.Child("c");
    if (!response || response.Child("n").Content().Trim() != "GetMapLeaderBoard" || !content) return false;
    array<LbEntry@> rows;
    uint lastRank = 0;
    for (auto item = content.FirstChild(); item && rows.Length < OfficialBoardCount; item = item.NextSibling()) {
        if (item.Name() != "i") continue;
        LbEntry row;
        if (!Text::TryParseUInt(item.Child("r").Content(), row.rank) || row.rank <= lastRank
            || !Text::TryParseUInt(item.Child("s").Content(), row.score) || row.score == 0 || row.score >= 0x7fffffff)
            continue;
        row.login = item.Child("l").Content();
        string nickname = item.Child("n").Content();
        row.name = Text::OpenplanetFormatCodes(nickname);
        row.plainName = Text::StripFormatCodes(nickname);
        row.fileName = item.Child("f").Content();
        row.url = OfficialReplay_Url(item.Child("u").Content());
        rows.InsertLast(row);
        lastRank = row.rank;
    }
    officialEntries = rows;
    return true;
}

string OfficialBoard_CachePath(const string &in uid) {
    return IO::FromStorageFolder("official-boards/" + uid + ".json");
}

void OfficialBoard_ReadCache(const string &in uid) {
    officialMapUid = uid;
    officialEntries.Resize(0);
    officialStatus = "";
    officialFetchedAt = 0;
    string path = OfficialBoard_CachePath(uid);
    if (!IO::FileExists(path)) return;
    try {
        auto cache = Json::FromFile(path);
        if (string(cache["title"]) == OfficialBoard_Title() && OfficialBoard_Parse(string(cache["response"])))
            officialFetchedAt = int64(cache["fetchedAt"]);
    } catch {}
}

bool OfficialBoard_CoolingDown() {
    int64 next;
    return Text::TryParseInt64(S_OfficialNextFetch, next) && Time::Stamp < next;
}

void OfficialBoard_Cooldown(int64 seconds) {
    S_OfficialNextFetch = "" + (Time::Stamp + seconds);
    Meta::SaveSettings();
}

bool OfficialBoard_FetchInner(const string &in uid) {
    string title = OfficialBoard_Title();
    if (title.Length == 0 || !OfficialBoard_OnMap(uid)) return true;
    auto request = Net::HttpRequest();
    request.Method = Net::HttpMethod::Post;
    request.Url = OfficialBoardUrl;
    request.Redirect = false;
    request.Headers["Content-Type"] = "text/xml; charset=utf-8";
    request.Headers["User-Agent"] = "slopReplay/" + PluginVersion + " (Openplanet plugin)";
    request.Body = "<root><game><name>ManiaPlanet</name><version>3.3.0</version><build>2019-11-19_18_50</build>"
        + "<title>" + title + "</title></game><request><name>GetMapLeaderBoard</name><params><m>" + uid
        + "</m><n>" + OfficialBoardCount + "</n><f>0</f><z>World</z><c></c><t></t><s>MapRecord</s></params></request></root>";
    request.Start();
    uint64 deadline = Time::Now + 12000;
    while (!request.Finished() && OfficialBoard_OnMap(uid) && Time::Now < deadline
        && ReplayDownloadWithinLimit(request, OfficialBoardMaxBytes)) yield();
    if (!request.Finished()) request.Cancel();
    if (!OfficialBoard_OnMap(uid)) return true;
    if (request.ResponseCode() != 200 || !ReplayDownloadWithinLimit(request, OfficialBoardMaxBytes)) {
        trace("slopReplay++: official board response status " + request.ResponseCode());
        return false;
    }
    string xml = request.String();
    if (!OfficialBoard_Parse(xml)) {
        trace("slopReplay++: official board returned an unrecognized response");
        return false;
    }
    officialFetchedAt = Time::Stamp;
    officialStatus = officialEntries.IsEmpty() ? "No official records for this map." : "";
    try {
        auto cache = Json::Object();
        cache["title"] = title;
        cache["fetchedAt"] = officialFetchedAt;
        cache["response"] = xml;
        IO::CreateFolder(IO::FromStorageFolder("official-boards"));
        IO::File file(OfficialBoard_CachePath(uid), IO::FileMode::Write);
        file.WriteLine(Json::Write(cache));
    } catch { warn("slopReplay++: could not save the official leaderboard cache"); }
    return true;
}

void OfficialBoard_Fetch(const string &in uid) {
    bool ok = false;
    try { ok = OfficialBoard_FetchInner(uid); } catch {}
    if (!ok) {
        OfficialBoard_Cooldown(OfficialFailureCooldownSeconds);
        if (officialMapUid == uid) officialStatus = "Official board unavailable. Try again in 15 minutes or use ManiaExchange.";
    }
    officialFetching = false;
}

string OfficialReplay_Path(LbEntry@ row, const string &in uid) {
    return IO::FromUserGameFolder("Replays/slopReplay Official/" + uid + "/"
        + Crypto::MD5(OfficialBoard_Title() + "|" + row.login + "|" + row.score + "|" + row.fileName) + ".Replay.Gbx");
}

void OfficialReplay_Open(LbEntry@ row, const string &in uid, const string &in path) {
    auto header = IO::FileExists(path) ? SavedReplays_ReadHeader(path) : null;
    if (header is null || header.mapUid != uid) {
        if (Time::Now < officialDownloadRetryAt || row.url.Length == 0) return;
        officialDownloadRetryAt = Time::Now + 2000;
        SetStatus("Downloading the official replay for #" + row.rank + " ...");
        auto request = Net::HttpRequest();
        request.Url = row.url;
        request.Redirect = false;
        request.Headers["User-Agent"] = "slopReplay/" + PluginVersion + " (Openplanet plugin)";
        request.Start();
        const uint maxBytes = 32 * 1024 * 1024;
        uint64 deadline = Time::Now + 15000;
        while (!request.Finished() && LoadStillWanted() && OfficialBoard_OnMap(uid) && Time::Now < deadline
            && ReplayDownloadWithinLimit(request, maxBytes)) yield();
        if (!request.Finished()) request.Cancel();
        if (!LoadStillWanted() || !OfficialBoard_OnMap(uid)) return;
        if (request.ResponseCode() != 200 || !ReplayDownloadWithinLimit(request, maxBytes)) {
            int status = request.ResponseCode();
            bool serverBusy = status == 403 || status == 429 || status == 503;
            officialDownloadRetryAt = Time::Now + (serverBusy ? 900000 : 60000);
            SetStatus(serverBusy ? "Official replay download unavailable. Try again in 15 minutes or use ManiaExchange."
                : "Official replay download unavailable. Try again in a minute or use ManiaExchange.", true, true);
            return;
        }
        IO::CreateFolder(ParentDir(path));
        string staging = path + ".partial";
        request.SaveToFile(staging);
        @header = SavedReplays_ReadHeader(staging);
        if (header is null || header.mapUid != uid) {
            IO::Delete(staging);
            officialDownloadRetryAt = Time::Now + 60000;
            SetStatus("The official file was not a replay for this map. Try ManiaExchange.", true, true);
            return;
        }
        if (IO::FileExists(path)) IO::Delete(path);
        IO::Move(staging, path);
    }
    LoadReplayInner(path, true, row.score);
}

void OfficialReplay_Watch(const string &in selection) {
    try {
        uint index = Text::ParseUInt(selection);
        string uid = g_loadForMapUid;
        if (officialMapUid == uid && index < officialEntries.Length && OfficialBoard_OnMap(uid)) {
            auto row = officialEntries[index];
            OfficialReplay_Open(row, uid, OfficialReplay_Path(row, uid));
        }
    } catch { SetStatus("Could not open the official replay.", true, true); }
    LoadEnd();
}

void DrawOfficialReplayBoard() {
    string uid = CurrentMapUid();
    if (!ValidRecordedMapUid(uid) || OfficialBoard_Title().Length == 0) return;
    if (officialMapUid != uid) OfficialBoard_ReadCache(uid);
    bool fresh = officialFetchedAt > 0 && Time::Stamp < officialFetchedAt + OfficialBoardCacheSeconds;
    bool cooldown = OfficialBoard_CoolingDown();
    UI::BeginDisabled(fresh || cooldown || officialFetching || g_busy);
    if (UI::Button(Icons::Globe + " Fetch official records")) {
        officialFetching = true;
        officialStatus = "Fetching the original Nadeo board ...";
        OfficialBoard_Cooldown(OfficialBoardCooldownSeconds);
        startnew(CoroutineFuncUserdataString(OfficialBoard_Fetch), uid);
    }
    UI::EndDisabled();
    if (fresh) UI::TextDisabled("Cached for 24 hours.");
    else if (cooldown && !officialFetching && officialStatus.Length == 0) UI::TextDisabled("Official requests are cooling down.");
    if (officialStatus.Length > 0) UI::TextWrapped(officialStatus);
    if (officialEntries.IsEmpty() || !UI::BeginTable("official-replays", 4, UI::TableFlags::RowBg)) return;
    UI::TableSetupColumn("#", UI::TableColumnFlags::WidthFixed, 25);
    UI::TableSetupColumn("Driver", UI::TableColumnFlags::WidthStretch);
    UI::TableSetupColumn("Time", UI::TableColumnFlags::WidthFixed, 80);
    UI::TableSetupColumn("", UI::TableColumnFlags::WidthFixed, 65);
    UI::TableHeadersRow();
    for (uint i = 0; i < officialEntries.Length; i++) {
        auto row = officialEntries[i];
        UI::TableNextRow();
        UI::TableNextColumn(); UI::Text("" + row.rank);
        UI::TableNextColumn(); UI::Text(row.name.Length > 0 ? row.name : row.login);
        if (row.login.Length > 0) AddSimpleTooltip("Account: " + row.login);
        UI::TableNextColumn(); UI::Text(FormatTime(row.score));
        UI::TableNextColumn();
        if (row.url.Length == 0) { UI::TextDisabled("No file"); continue; }
        UI::BeginDisabled(g_busy || officialFetching || Time::Now < officialDownloadRetryAt);
        if (UI::Button("Watch##official" + i)) {
            LoadBegin();
            startnew(CoroutineFuncUserdataString(OfficialReplay_Watch), "" + i);
        }
        UI::EndDisabled();
    }
    UI::EndTable();
}
#endif

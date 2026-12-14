#if TURBO
Json::Value@ g_stmReplays;
bool g_stmReplaysRead = false;

Json::Value@ StmReplayForMap() {
    if (!g_stmReplaysRead) {
        g_stmReplaysRead = true;
        try { @g_stmReplays = Json::FromFile("StmReplays.json"); }
        catch { warn("Could not read the STM replay index."); }
    }
    auto map = CurrentMap();
    auto rules = CurrentRules();
    if (map is null || rules is null || rules.ServerModeName != "TMC_CampaignSolo") return null;
    // The original STM recordings predate retail and use different map UIDs.
    // Resolve them by the campaign track number while in Turbo's official solo mode.
    string number = Text::StripFormatCodes(string(map.MapName));
    if (g_stmReplays is null || !g_stmReplays.HasKey(number)) return null;
    return g_stmReplays[number];
}

void DrawStmReplayButton() {
    auto entry = StmReplayForMap();
    UI::BeginDisabled(entry is null || g_busy);
    if (UI::Button("STM") && entry !is null) {
        LoadBegin();
        startnew(CoroutineFunc(StmReplay_Load));
    }
    UI::EndDisabled();
    if (UI::IsItemHovered(UI::HoveredFlags::AllowWhenDisabled)) {
        if (entry is null) {
            UI::SetTooltip("No verified STM replay for this map.");
        } else {
            uint time = uint(entry["time"]), target = uint(entry["target"]);
            string hint = "Load " + string(entry["driver"]) + "'s original STM replay (" + FormatTime(time) + ").";
            if (time != target) hint += "\nTurbo Center lists " + FormatTime(target) + " as the medal time.";
            UI::SetTooltip(hint);
        }
    }
}

bool StmReplay_Matches(const string &in path, const string &in uid, uint time) {
    if (!IO::FileExists(path)) return false;
    auto replay = SavedReplays_ReadHeader(path);
    return replay !is null && replay.mapUid == uid && replay.time == time;
}

void StmReplay_Load() {
    StmReplay_LoadInner();
    LoadEnd();
}

void StmReplay_LoadInner() {
    if (!LoadStillWanted()) return;
    auto entry = StmReplayForMap();
    if (entry is null) return;
    uint time = uint(entry["time"]);
    string uid = string(entry["uid"]);
    if (!ValidRecordedMapUid(uid)) return;
    string folder = IO::FromStorageFolder("stm-replays");
    string path = folder + "/STM-" + string(entry["map"]) + "-" + uid + ".Replay.Gbx";
    if (!StmReplay_Matches(path, uid, time)) {
        SetStatus("Downloading STM replay for #" + string(entry["map"]) + " ...");
        string url = "https://drive.usercontent.google.com/download?id=" + string(entry["file"]) + "&export=download";
        auto request = Net::HttpGet(url);
        uint deadline = Time::Now + 20000;
        while (request !is null && !request.Finished() && Time::Now < deadline && LoadStillWanted()
            && request.ProgressDownload() <= 33554432) yield();
        if (request is null || !request.Finished()) {
            if (request !is null) request.Cancel();
            if (LoadStillWanted()) SetStatus("The STM replay download timed out.", true, true);
            return;
        }
        if (!LoadStillWanted()) return;
        if (request.ResponseCode() != 200 || request.ProgressDownload() > 33554432) {
            SetStatus("STM replay download unavailable (HTTP " + request.ResponseCode() + ").", true, true);
            return;
        }
        try {
            IO::CreateFolder(folder);
            string staging = path + ".partial";
            request.SaveToFile(staging);
            if (!StmReplay_Matches(staging, uid, time)) {
                IO::Delete(staging);
                SetStatus("The download did not match this map's STM replay.", true, true);
                return;
            }
            if (IO::FileExists(path)) IO::Delete(path);
            IO::Move(staging, path);
        } catch {
            SetStatus("Could not cache the STM replay.", true, true);
            return;
        }
    }
    LoadReplayInner(path, true, time, uid);
}
#endif

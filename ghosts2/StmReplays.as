#if TURBO
Json::Value@ g_stmReplays;
bool g_stmReplaysRead = false;
const uint Stm009Time = 26316;

string StmCampaignTrack() {
    auto map = CurrentMap();
    auto rules = CurrentRules();
    if (map is null || rules is null || rules.ServerModeName != "TMC_CampaignSolo") return "";
    return Text::StripFormatCodes(string(map.MapName));
}

Json::Value@ StmReplayForMap(const string &in number) {
    if (number.Length == 0) return null;
    if (!g_stmReplaysRead) {
        g_stmReplaysRead = true;
        try { @g_stmReplays = Json::FromFile("StmReplays.json"); }
        catch { warn("Could not read the STM replay index."); }
    }
    // The original STM recordings predate retail and use different map UIDs.
    // Resolve them by the campaign track number while in Turbo's official solo mode.
    if (g_stmReplays is null || !g_stmReplays.HasKey(number)) return null;
    return g_stmReplays[number];
}

void DrawStmReplayButton() {
    string track = StmCampaignTrack();
    bool recreation = track == "009";
    auto entry = StmReplayForMap(track);
    UI::BeginDisabled((entry is null && !recreation) || g_busy);
    if (UI::Button("STM") && (entry !is null || recreation)) {
        LoadBegin();
        startnew(CoroutineFunc(StmReplay_Load));
    }
    UI::EndDisabled();
    if (UI::IsItemHovered(UI::HoveredFlags::AllowWhenDisabled)) {
        if (recreation) {
            UI::SetTooltip("Load Mebe12's recreation of the #009 STM (" + FormatTime(Stm009Time)
                + "). The ghost file has no recorded inputs.");
        } else if (entry is null) {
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
    try { StmReplay_LoadInner(); }
    catch {
        TurboReplayTransport_Stop();
        SetStatus("Could not open the STM replay.", true, true);
    }
    LoadEnd();
}

void StmReplay_LoadInner() {
    if (!LoadStillWanted()) return;
    string track = StmCampaignTrack();
    if (track == "009") {
        StmReplay_Load009();
        return;
    }
    auto entry = StmReplayForMap(track);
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
            && ReplayDownloadWithinLimit(request, 33554432)) yield();
        if (request is null || !request.Finished()) {
            if (request !is null) ReplayCancelDownload(request);
            if (LoadStillWanted()) SetStatus("The STM replay download timed out.", true, true);
            return;
        }
        if (!LoadStillWanted()) return;
        if (request.ResponseCode() != 200 || !ReplayDownloadWithinLimit(request, 33554432)) {
            SetStatus("STM replay download unavailable (HTTP " + request.ResponseCode() + ").", true, true);
            return;
        }
        try {
            IO::CreateFolder(folder);
            string staging = path + ".partial";
            if (!ReplaySaveDownload(request, staging, ReplayGbxMaxBytes)
                || !StmReplay_Matches(staging, uid, time)) {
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

void StmReplay_Load009() {
    MemoryBuffer@ payload;
    try {
        IO::File file("stm-009-recreation.Ghost.Gbx", IO::FileMode::Read);
        if (file.Size() > 0 && file.Size() <= ReplayGbxMaxBytes) @payload = file.Read(file.Size());
    } catch {}
    string url = TurboReplayTransport_Serve(payload);
    if (url.Length == 0) {
        SetStatus("Could not open Mebe12's #009 STM recreation.", true, true);
        return;
    }
    auto dm = DataMgr();
    if (dm is null) { TurboReplayTransport_Stop(); SetStatus("No DataMgr.", true, true); return; }
    SetStatus("Loading Mebe12's #009 STM recreation ...");
    auto ghost = dm.GhostRetrieve(url);
    uint deadline = Time::Now + 8000;
    while (ghost !is null && ghost.DataState == CGameGhostScript::EDataState::InProgress
        && Time::Now < deadline && LoadStillWanted()) yield();
    TurboReplayTransport_Stop();
    if (!LoadStillWanted()) return;
    if (ghost is null || ghost.DataState != CGameGhostScript::EDataState::Ready
        || ScriptGhostTime(ghost) != Stm009Time || !string(ghost.Nickname).EndsWith("Mebe12")) {
        SetStatus("Turbo could not load Mebe12's #009 STM recreation.", true, true);
        return;
    }
    auto tracked = Ghosts_Add(ghost, "Mebe12's #009 STM recreation");
    if (tracked is null) {
        SetStatus("Could not add the ghost" + AddRejectedWhy(), true, true);
        return;
    }
    tracked.standaloneInputSource = "stm-009-recreation.Ghost.Gbx";
    Spectate_Queue(tracked);
    SetStatus("Added Mebe12's #009 STM recreation (" + FormatTime(Stm009Time) + ").", true);
}
#endif

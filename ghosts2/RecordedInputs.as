#if MP4 || TURBO
string recordedInputsMap;
Json::Value@ recordedInputRuns;
uint64 recordedInputsLastCheck;
bool recordedInputsChecked;
int64 recordedLocalModified = -1;
PluginGhost@ recordedRecoveryGhost;
uint recordedRecoveryEpoch;
uint recordedInputRevision;
PluginGhost@ leaderboardInputJob;
PluginGhost@ standaloneInputJob;
// Keep decoded streams for a few recently used ghosts. The replay and its
// decoded files stay on disk, so revisiting a ghost needs no network request.
const uint RecordedInputsCacheCapacity = 3;
array<PluginGhost@> recordedInputCache;

void RecordedInputs_Release(PluginGhost@ ghost) {
    if (recordedRecoveryGhost is ghost) {
        @recordedRecoveryGhost = null;
        recordedRecoveryEpoch++;
    }
    int index = recordedInputCache.FindByRef(ghost);
    if (index < 0) return;
    @ghost.recordedLeaderboardRuns = null;
    @ghost.recordedRecoveredRun = null;
    @ghost.standaloneInputRun = null;
    ghost.standaloneInputTried = false;
    ghost.standaloneInputNextCheck = 0;
#if TURBO
    @ghost.recordedNativeRuns = null;
    ghost.recordedNativeNextCheck = 0;
#endif
    ghost.recordedLeaderboardNextCheck = 0;
    ghost.recordedRecoveryNextCheck = 0;
    recordedInputCache.RemoveAt(uint(index));
}

void RecordedInputs_Remember(PluginGhost@ ghost) {
    ghost.recordedCacheAccess = Time::Now;
    if (recordedInputCache.FindByRef(ghost) >= 0) return;
    if (recordedInputCache.Length >= RecordedInputsCacheCapacity) {
        uint oldest = 0;
        for (uint i = 1; i < recordedInputCache.Length; i++) {
            if (recordedInputCache[i].recordedCacheAccess < recordedInputCache[oldest].recordedCacheAccess)
                oldest = i;
        }
        PluginGhost@ previous = recordedInputCache[oldest];
        RecordedInputs_Release(previous);
    }
    recordedInputCache.InsertLast(ghost);
}

bool ValidRecordedMapUid(const string &in uid) {
    if (uid.Length == 0 || uid.Length > 64) return false;
    for (uint i = 0; i < uint(uid.Length); i++) {
        uint8 c = uid[i];
        if (!((c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122)
            || c == 45 || c == 95)) return false;
    }
    return true;
}

string LegacySavedReplayToken(const string &in path) {
    string uid = CurrentMapUid();
    if (!ValidRecordedMapUid(uid)) return "";
    try {
        string identity = path + "|" + IO::FileModifiedTime(path);
        string capture = path + ".gear.json";
        bool hasCapture = IO::FileExists(capture);
        if (hasCapture) identity += "|gear:" + IO::FileModifiedTime(capture);
        string token = "saved-" + Crypto::MD5(identity);
        return token;
    } catch {
        warn("slopReplay++: unable to identify the saved replay");
    }
    return "";
}

void BindSavedReplayInputs(PluginGhost@ ghost, const string &in path, const string &in token) {
    ghost.standaloneInputSource = path;
    if (token.Length == 0) return;
    string cache = IO::FromStorageFolder("leaderboard-inputs/" + CurrentMapUid() + "/" + token + ".json");
    if (ghost.recordedLeaderboardPath == cache) return;
    @ghost.recordedLeaderboardRuns = null;
    ghost.recordedLeaderboardNextCheck = 0;
    ghost.recordedLeaderboardPath = cache;
}

#if TURBO
void BindLegacyTurboInputCache(PluginGhost@ ghost, const string &in uid) {
    if (ghost.nativeMedal || ghost.raceTime == 0) return;
    string login = ghost.ghostLogin;
    uint duration = ghost.nativeInputDuration;
    if (login.Length == 0 || duration == 0) return;
    auto request = Json::Object();
    request["login"] = login;
    request["timeMs"] = ghost.raceTime;
    request["eventsDurationMs"] = duration;
    request["recordingContext"] = ghost.nativeInputContext;
    // A new cache key retries older misses without deleting any files.
    request["cacheRecoveryVersion"] = 2;
    string token = "native-" + Crypto::MD5(Json::Write(request));
    ghost.recordedNativePath = IO::FromStorageFolder("leaderboard-inputs/" + uid + "/" + token + ".json");
}

Json::Value@ ReadTurboNativeInputs(PluginGhost@ ghost) {
    if (ghost.recordedNativePath.Length == 0) return null;
    if (ghost.recordedNativeRuns is null && Time::Now >= ghost.recordedNativeNextCheck) {
        ghost.recordedNativeNextCheck = Time::Now + 1000;
        if (IO::FileExists(ghost.recordedNativePath)) {
            try {
                @ghost.recordedNativeRuns = Json::FromFile(ghost.recordedNativePath);
                RecordedInputs_Remember(ghost);
                recordedInputRevision++;
            } catch {
                ghost.recordedNativeNextCheck = Time::Now + 5000;
                warn("slopReplay++: unable to read cached Turbo inputs");
            }
        }
    }
    return MatchRecordedRun(ghost, ghost.recordedNativeRuns);
}

#endif

void FetchLeaderboardRecordedInputs(PluginGhost@ ghost, const string &in url, const string &in login) {
    if (ghost is null || FindRecordedInputRun(ghost, false) !is null) return;
    string uid = CurrentMapUid();
    if (!ValidRecordedMapUid(uid)) return;
    string downloadUrl = url;
#if TURBO
    // Friends records can wrap the download URL in an opaque game record identifier.
    int wrappedUrl = url.IndexOf(":Url:");
    if (wrappedUrl >= 0) downloadUrl = url.SubStr(uint(wrappedUrl + 5));
#endif
    if (!(downloadUrl.StartsWith("https://") || downloadUrl.StartsWith("http://"))) return;

    // Key by URL to keep retries and repeated loads attached to the same decoded payload.
    string token = Crypto::MD5(downloadUrl);
    string folder = IO::FromStorageFolder("incoming-replays/" + uid);
    string target = folder + "/" + token + ".Replay.Gbx";
    ghost.standaloneInputSource = target;
    ghost.recordedLeaderboardLogin = login;
    ghost.recordedLeaderboardPath = IO::FromStorageFolder("leaderboard-inputs/" + uid + "/" + token + ".json");
    if (IO::FileExists(ghost.recordedLeaderboardPath) || IO::FileExists(target)) return;

    auto request = Net::HttpGet(downloadUrl);
    if (request is null) return;
    uint64 deadline = Time::Now + 20000;
    while (!request.Finished() && Time::Now < deadline && CurrentMapUid() == uid && Ghosts_CanRemove(ghost)
        && ReplayDownloadWithinLimit(request, 33554432)) yield();
    if (!request.Finished()) {
        ReplayCancelDownload(request);
        return;
    }
    if (CurrentMapUid() != uid || !Ghosts_CanRemove(ghost)) return;
    if (request.ResponseCode() != 200 || !ReplayDownloadWithinLimit(request, 33554432)) {
        ReplayTrace("slopReplay++: replay download unavailable (HTTP " + request.ResponseCode() + ")");
        return;
    }
    try {
        IO::CreateFolder(folder);
        if (!ReplaySaveDownload(request, target + ".partial", ReplayGbxMaxBytes)) {
            IO::Delete(target + ".partial");
            return;
        }
        IO::Move(target + ".partial", target);
    } catch {
        warn("slopReplay++: unable to cache the leaderboard replay");
    }
}

void FetchVisibleLeaderboardInputs() {
    auto ghost = leaderboardInputJob;
    string url = ghost.leaderboardInputUrl;
    ghost.leaderboardInputUrl = "";
    try {
        if (Ghosts_CanRemove(ghost)) FetchLeaderboardRecordedInputs(ghost, url, ghost.recordedLeaderboardLogin);
    } catch {
        warn("slopReplay++: could not fetch recorded leaderboard inputs");
    }
    @leaderboardInputJob = null;
}

void RecordedInputs_ResetMap(const string &in mapUid) {
    while (recordedInputCache.Length > 0) {
        PluginGhost@ ghost = recordedInputCache[recordedInputCache.Length - 1];
        RecordedInputs_Release(ghost);
    }
    recordedInputsMap = mapUid;
    @recordedInputRuns = null;
    @recordedTraceGhost = null;
    @recordedTraceRun = null;
    recordedTraceBuild++;
    @recordedRecoveryGhost = null;
    recordedInputsChecked = false;
    recordedLocalModified = -1;
    recordedRecoveryEpoch++;
    recordedInputRevision++;
}

void RecordedInputs_ReadStandalone() {
    auto ghost = standaloneInputJob;
    string mapUid = CurrentMapUid();
    try {
        string path = ghost.standaloneInputSource;
        Json::Value@ run;
#if TURBO
        if (path.Length == 0) @run = ReplayGbx_ReadTurboCache(ghost, mapUid);
        else
#endif
        {
            auto body = ReplayGbx_ReadBody(path);
            @run = ReplayGbx_ReadRun(body, ghost.raceTime, null, path, mapUid);
        }
        if (run !is null && CurrentMapUid() == mapUid && ghost.standaloneInputSource == path) {
            ReplayTrace("Decoded recorded controls from GBX | finish ms " + ghost.raceTime + " | events " + run["inputs"].Length);
            @ghost.standaloneInputRun = run;
            RecordedInputs_Remember(ghost);
            recordedInputRevision++;
        }
    } catch {
        warn("slopReplay++: could not decode recorded controls in the replay");
    }
    @standaloneInputJob = null;
}

Json::Value@ RecordedInputs_GetStandalone(PluginGhost@ ghost, bool allowRecovery) {
    if (ghost.standaloneInputRun !is null) return ghost.standaloneInputRun;
    bool seekNative = false;
#if TURBO
    seekNative = ghost.standaloneInputSource.Length == 0 && g_specActive && ghost.instId == g_specInstId
        && ghost.nativeInputDuration > 0 && ghost.ghostLogin.Length > 0 && !ghost.nativeMedal;
#endif
    if (allowRecovery && standaloneInputJob is null && !ghost.standaloneInputTried
        && (seekNative || ghost.standaloneInputSource.Length > 0) && Time::Now >= ghost.standaloneInputNextCheck) {
        ghost.standaloneInputNextCheck = Time::Now + 1000;
        if (seekNative || IO::FileExists(ghost.standaloneInputSource)) {
            ghost.standaloneInputTried = true;
            @standaloneInputJob = ghost;
            startnew(CoroutineFunc(RecordedInputs_ReadStandalone));
        }
    }
    return null;
}

// A ghost the game loaded has no replay URL to key into the decoded cache.
// Recover by driver and time without retaining every decoded JSON on the map.
void RecordedInputs_RecoverCoro() {
    auto ghost = recordedRecoveryGhost;
    if (ghost is null) return;
    uint epoch = recordedRecoveryEpoch;
    string folder = IO::FromStorageFolder("leaderboard-inputs/" + recordedInputsMap);
    Json::Value@ recovered;
    try {
        if (IO::FolderExists(folder)) {
            auto files = IO::IndexFolder(folder, false);
            for (uint i = 0; i < files.Length; i++) {
                if (epoch != recordedRecoveryEpoch) return;
                string file = files[i];
                if (!file.EndsWith(".json")) continue;
                int slash = file.Replace("\\", "/").LastIndexOf("/");
                if (int(file.Length) - slash - 1 != 37) continue;
                auto candidate = MatchRecordedRun(ghost, Json::FromFile(file));
                if (candidate !is null) {
                    if (recovered !is null) { @recovered = null; break; }
                    @recovered = candidate;
                }
                yield();
            }
        }
    } catch {
        @recovered = null;
        warn("slopReplay++: unable to recover cached replay inputs");
    }
    if (epoch != recordedRecoveryEpoch) return;
    @ghost.recordedRecoveredRun = recovered;
    ghost.recordedRecoveryNextCheck = Time::Now + 60000;
    @recordedRecoveryGhost = null;
    if (recovered !is null) {
        RecordedInputs_Remember(ghost);
        recordedInputRevision++;
    }
}

Json::Value@ FindRecordedInputRun(PluginGhost@ ghost, bool allowRecovery = true) {
    string mapUid = CurrentMapUid();
    if (!ValidRecordedMapUid(mapUid)) return null;
    if (mapUid != recordedInputsMap) RecordedInputs_ResetMap(mapUid);
    ghost.recordedCacheAccess = Time::Now;
    // Decode the selected file before considering legacy input caches. Older
    // caches can have inputs but omit vehicle telemetry or captured gears.
    auto standalone = RecordedInputs_GetStandalone(ghost, allowRecovery);
    if (standalone !is null) return standalone;
    if (ghost.recordedLeaderboardPath.Length > 0) {
        if (ghost.recordedLeaderboardRuns is null && Time::Now >= ghost.recordedLeaderboardNextCheck) {
            ghost.recordedLeaderboardNextCheck = Time::Now + 1000;
            if (IO::FileExists(ghost.recordedLeaderboardPath)) {
                try {
                    @ghost.recordedLeaderboardRuns = Json::FromFile(ghost.recordedLeaderboardPath);
                    if (ghost.recordedLeaderboardRuns !is null) RecordedInputs_Remember(ghost);
                    recordedInputRevision++;
                } catch {
                    warn("slopReplay++: unable to read the leaderboard input cache");
                }
            }
        }
        auto downloaded = MatchRecordedRun(ghost, ghost.recordedLeaderboardRuns, ghost.recordedLeaderboardLogin,
            LooksLikeGhostFile(ghost.source));
        if (downloaded !is null) return downloaded;
        // Different saved drives can have the same finish time, even under the same player's name.
        if (LooksLikeGhostFile(ghost.source)) return null;
    }
    if (!recordedInputsChecked || Time::Now - recordedInputsLastCheck >= 5000) {
        recordedInputsChecked = true;
        recordedInputsLastCheck = Time::Now;
        string path = IO::FromStorageFolder("recorded-inputs/" + mapUid + ".json");
        if (IO::FileExists(path)) {
            try {
                int64 modified = IO::FileModifiedTime(path);
                if (recordedInputRuns is null || modified != recordedLocalModified) {
                    auto runs = Json::FromFile(path);
                    if (runs !is null && runs.GetType() == Json::Type::Array) {
                        @recordedInputRuns = runs;
                        recordedLocalModified = modified;
                        recordedInputRevision++;
                    }
                }
            } catch {
                warn("slopReplay++: unable to read local recorded-input cache");
            }
        } else {
            @recordedInputRuns = null;
        }
    }
    auto local = MatchRecordedRun(ghost, recordedInputRuns);
    if (local !is null) return local;
#if TURBO
    if (allowRecovery && g_specActive && g_specInstId == ghost.instId) {
        // A leaderboard-added ghost may need one update for the race registry
        // to snapshot its identity before the first HUD render.
        if (ghost.leaderboardKey.Length > 0 && ghost.nativeInputDuration == 0
            && Time::Now - g_specAttachedAt < 150) return null;
        if (ghost.recordedNativePath.Length == 0 && ghost.nativeInputDuration > 0
            && !ghost.nativeMedal && Time::Now >= ghost.recordedNativeNextCheck) {
            BindLegacyTurboInputCache(ghost, mapUid);
        }
        auto cached = ReadTurboNativeInputs(ghost);
        if (cached !is null) return cached;
    }
#endif
    if (allowRecovery && ghost.leaderboardInputUrl.Length > 0) {
        if (leaderboardInputJob is null) {
            @leaderboardInputJob = ghost;
            startnew(CoroutineFunc(FetchVisibleLeaderboardInputs));
        }
        return null;
    }
    if (!allowRecovery || ghost.recordedLeaderboardPath.Length > 0) return null;
    if (ghost.recordedRecoveredRun is null && recordedRecoveryGhost is null && Time::Now >= ghost.recordedRecoveryNextCheck) {
        @recordedRecoveryGhost = ghost;
        startnew(CoroutineFunc(RecordedInputs_RecoverCoro));
    }
    return ghost.recordedRecoveredRun;
}

string RecordedDriverName(const string &in name) {
    string plain = Text::StripFormatCodes(name).Trim().ToLower();
    // Some replay nicknames start with a UTF-8 byte order mark.
    if (plain.Length >= 3 && plain[0] == 239 && plain[1] == 187 && plain[2] == 191) plain = plain.SubStr(3).Trim();
    return plain;
}

// A long replay can record controls well past the last vehicle sample. Leave
// the input timeline usable while making that separate limit visible.
int RecordedVehicleCutoff(Json::Value@ run) {
    if (run is null || !run.HasKey("vehicle")) return -1;
    auto vehicle = run["vehicle"];
    if (vehicle.GetType() != Json::Type::Array || vehicle.Length == 0) return -1;
    int last = int(vehicle[vehicle.Length - 1]["timeMs"]);
    return last >= 0 && int(run["timeMs"]) - last > 1000 ? last : -1;
}

Json::Value@ MatchRecordedRun(PluginGhost@ ghost, Json::Value@ runs, const string &in knownLogin = "", bool exactFile = false) {
    if (runs is null || runs.GetType() != Json::Type::Array) return null;
    string nickname = RecordedDriverName(ghost.nickname);
    string login = knownLogin.Length > 0 ? knownLogin : ghost.ghostLogin;
    Json::Value@ match;
    for (uint i = 0; i < runs.Length; i++) {
        auto run = runs[i];
        bool unfinished = run.HasKey("unfinished") && bool(run["unfinished"]);
        if (unfinished && !exactFile) continue;
        if (uint(run["timeMs"]) != ghost.raceTime && !(unfinished && ghost.raceTime == 0)) continue;
        string recordedLogin = string(run["login"]);
        string recordedName = string(run["nickname"]);
        bool sameDriver = login.Length > 0 && recordedLogin.Length > 0
            ? login == recordedLogin
            : nickname.Length > 0 && nickname == RecordedDriverName(recordedName);
        if (!sameDriver) continue;
        if (match !is null) return null; // Ambiguous same-driver finish time.
        @match = run;
    }
    return match;
}

const int RecordedTraceBins = 160;
PluginGhost@ recordedTraceGhost;
Json::Value@ recordedTraceRun;
uint recordedTraceRevision;
uint recordedTraceBuild;
bool recordedTraceReady;
array<float> recordedTraceLeft(RecordedTraceBins);
array<float> recordedTraceRight(RecordedTraceBins);
array<float> recordedTraceBrake(RecordedTraceBins);

void BuildRecordedInputTrace() {
    auto run = recordedTraceRun;
    @recordedTraceRun = null;
    if (run is null) return;
    uint build = recordedTraceBuild;
    int duration = int(run["timeMs"]);
    for (int i = 0; i < RecordedTraceBins; i++) {
        recordedTraceLeft[i] = 0;
        recordedTraceRight[i] = 0;
        recordedTraceBrake[i] = 0;
    }
    auto events = run["inputs"];
    uint64 sliceStart = Time::Now;
    for (uint i = 0; i < events.Length; i++) {
        if (i % 128 == 0 && Time::Now - sliceStart >= 2) {
            yield();
            if (build != recordedTraceBuild) return;
            sliceStart = Time::Now;
        }
        auto sample = events[i];
        int start = Math::Clamp(int(sample["timeMs"]), 0, duration);
        int end = i + 1 < events.Length ? Math::Min(duration, int(events[i + 1]["timeMs"])) : duration;
        if (end <= start) continue;
        int first = int(int64(start) * RecordedTraceBins / duration);
        int last = int(int64(end - 1) * RecordedTraceBins / duration);
        float steer = RecordedSteering(run, sample);
        float left = sample.HasKey("left") ? float(sample["left"]) : -steer;
        float right = sample.HasKey("right") ? float(sample["right"]) : steer;
        float brake = Math::Clamp(float(sample["brake"]), 0.0f, 1.0f);
        for (int bin = first; bin <= last; bin++) {
            recordedTraceLeft[bin] = Math::Max(recordedTraceLeft[bin], left);
            recordedTraceRight[bin] = Math::Max(recordedTraceRight[bin], right);
            recordedTraceBrake[bin] = Math::Max(recordedTraceBrake[bin], brake);
        }
    }
    recordedTraceReady = true;
}

void DrawRecordedInputTrace(PluginGhost@ ghost, Json::Value@ run, int timeMs) {
    if (!S_ShowRecordedInputTrace) return;
    int duration = int(run["timeMs"]);
    if (duration <= 0) return;
    if (ghost !is recordedTraceGhost || recordedTraceRevision != recordedInputRevision) {
        @recordedTraceGhost = ghost;
        recordedTraceRevision = recordedInputRevision;
        @recordedTraceRun = run;
        recordedTraceBuild++;
        recordedTraceReady = false;
        startnew(CoroutineFunc(BuildRecordedInputTrace));
    }
    if (!recordedTraceReady) {
        UI::TextDisabled("Building input trace…");
        return;
    }

    vec2 pos = UI::GetCursorScreenPos();
    float width = UI::GetContentRegionAvail().x;
    const float height = 26.0f;
    float step = width / float(RecordedTraceBins);
    float center = pos.y + 10;
    UI::Dummy(vec2(width, height));
    auto draw = UI::GetWindowDrawList();
    draw.AddRectFilled(vec4(pos.x, pos.y, width, height), vec4(0.08f, 0.13f, 0.21f, 0.94f), 4);
    draw.AddLine(vec2(pos.x, center), vec2(pos.x + width, center), vec4(0.46f, 0.54f, 0.66f, 1));
    for (int i = 0; i < RecordedTraceBins; i++) {
        float x = pos.x + float(i) * step;
        float right = recordedTraceRight[i] * 9.0f;
        float left = recordedTraceLeft[i] * 9.0f;
        if (right > 0) draw.AddRectFilled(vec4(x, center - right, step, right), vec4(0.29f, 0.66f, 1, 1));
        if (left > 0) draw.AddRectFilled(vec4(x, center, step, left), vec4(0.29f, 0.66f, 1, 1));
        if (recordedTraceBrake[i] > 0)
            draw.AddRectFilled(vec4(x, pos.y + 20, step, 5), vec4(1, 0.39f, 0.35f, 0.45f + recordedTraceBrake[i] * 0.55f));
    }
    float cursor = pos.x + width * Math::Clamp(float(timeMs) / float(duration), 0.0f, 1.0f);
    if (analysisLoopStart >= 0 && analysisLoopEnd > analysisLoopStart) {
        float left = pos.x + width * Math::Clamp(float(analysisLoopStart) / float(duration), 0.0f, 1.0f);
        float right = pos.x + width * Math::Clamp(float(analysisLoopEnd) / float(duration), 0.0f, 1.0f);
        draw.AddRectFilled(vec4(left, pos.y, right - left, height), vec4(0.92f, 0.71f, 0.33f, 0.18f));
        draw.AddLine(vec2(left, pos.y), vec2(left, pos.y + height), vec4(1, 0.78f, 0.39f, 1), 2);
        draw.AddLine(vec2(right, pos.y), vec2(right, pos.y + height), vec4(1, 0.78f, 0.39f, 1), 2);
    }
    draw.AddLine(vec2(cursor, pos.y), vec2(cursor, pos.y + height), vec4(1, 1, 1, 1), 2);
    AddSimpleTooltip("Blue above center: right steering. Blue below: left steering. Red: braking. Use the slider above to seek.");
}

Json::Value@ RecordedSampleAt(Json::Value@ run, int timeMs) {
    return RecordedEntryAt(run["inputs"], timeMs);
}

int RecordedSpikeCount(Json::Value@ run, int timeMs) {
    if (run is null || timeMs < 0 || !run.HasKey("spikes")) return -1;
    auto counts = run["spikes"];
    uint second = uint(timeMs) / 1000;
    return second < counts.Length ? int(counts[second]) : -1;
}

Json::Value@ RecordedEntryAt(Json::Value@ events, int timeMs) {
    uint index;
    return RecordedEntryAt(events, timeMs, index);
}

Json::Value@ RecordedEntryAt(Json::Value@ events, int timeMs, uint &out index) {
    if (events is null || events.GetType() != Json::Type::Array) return null;
    uint low = 0, high = events.Length;
    while (low < high) {
        uint middle = low + (high - low) / 2;
        if (int(events[middle]["timeMs"]) <= timeMs) low = middle + 1;
        else high = middle;
    }
    if (low == 0) return null;
    index = low - 1;
    return events[index];
}

float RecordedSteering(Json::Value@ run, Json::Value@ sample) {
    float steer = Math::Clamp(float(sample["steer"]), -1.0f, 1.0f);
    // Old caches stored the analog game's steering sign. Digital left/right
    // were already normalized. A per-second spike array identifies analog runs.
    return !run.HasKey("steeringNormalized") && run["spikes"].Length > 0 ? -steer : steer;
}
#endif

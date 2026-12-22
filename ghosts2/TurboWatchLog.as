#if TURBO
const string TurboWatchLogName = "slopReplay-Turbo-Watch.txt";
const uint TurboWatchLogMaxLines = 2000;
const uint TurboWatchLogDetailedFrames = 8;
const array<uint> TurboWatchLogSampleMs = {50, 100, 250, 500, 1000, 2000, 5000, 10000, 20000, 30000};
uint64 turboWatchLogUntil;
uint64 turboWatchLogStarted;
uint turboWatchLogLines;
bool turboWatchLogFailed;
bool turboWatchLogFollowing;
bool turboWatchLogTestWithoutCamera;
bool turboWatchLogFollowWithoutCamera;
bool turboWatchLogTestWithoutClock;
bool turboWatchLogClockBypassed;
uint turboWatchLogFrames;
uint turboWatchLogUpdates;
uint turboWatchLogSample;
uint turboWatchLogAttempt;
string turboWatchLogPhase;
string turboWatchLogProcess;
uint64 turboWatchLogFollowAt;
uint turboWatchLogInitialClockWrites;
uint turboWatchLogInitialCameraWrites;
array<string> turboWatchLogMilestones;

bool TurboWatchLog_Active() {
    return Time::Now < turboWatchLogUntil && turboWatchLogLines < TurboWatchLogMaxLines;
}

string TurboWatchLog_Path() { return IO::FromStorageFolder(TurboWatchLogName); }

string TurboWatchLog_OpenplanetErrors(const string &in name, const string &in report) {
    string result;
    try {
        IO::File log(IO::FromDataFolder(name), IO::FileMode::Read);
        string process;
        for (uint i = 0; i < 12 && !log.EOF(); i++) {
            string line = log.ReadLine();
            if (line.Contains("  Process ID: ")) { process = line; break; }
        }
        if (process.Length == 0 || !report.Contains(process)) return "";
        uint size = log.Size();
        if (size > 65536) {
            log.SetPos(size - 65536);
            log.ReadLine();
        }
        array<string> errors;
        while (!log.EOF()) {
            string line = log.ReadLine();
            // Keep exception summaries, with no stack paths, URLs, or account identifiers.
            if (!line.Contains("[ERROR]") || !line.Contains("Script exception")
                || line.Contains("/") || line.Contains("\\") || line.Contains("@") || line.Length > 350) continue;
            if (errors.Length == 32) errors.RemoveAt(0);
            errors.InsertLast(line);
        }
        result = "\nRecent Openplanet script exceptions from this game process\n";
        if (errors.IsEmpty()) result += "None found in the final 64 KiB of Openplanet's log.\n";
        for (uint i = 0; i < errors.Length; i++) result += errors[i] + "\n";
    } catch {}
    return result;
}

void TurboWatchLog_Step(const string &in event) {
    if (!TurboWatchLog_Active()) return;
    try {
        // Close after each line so the last breadcrumb survives a native crash.
        IO::File file(TurboWatchLog_Path(), IO::FileMode::Append);
        file.WriteLine("+" + (Time::Now - turboWatchLogStarted) + " ms  " + event);
        turboWatchLogLines++;
    } catch {
        turboWatchLogUntil = 0;
        turboWatchLogFailed = true;
    }
}

void TurboWatchLog_Once(const string &in event) {
    if (!TurboWatchLog_Active() || turboWatchLogMilestones.Find(event) >= 0) return;
    turboWatchLogMilestones.InsertLast(event);
    TurboWatchLog_Step(event);
}

void TurboWatchLog_Start() {
    turboWatchLogFailed = false;
    turboWatchLogFollowing = false;
    try {
        IO::File file(TurboWatchLog_Path(), IO::FileMode::Write);
        file.WriteLine("slopReplay++ " + PluginVersion + " | Turbo Watch diagnostics v4 | UTC epoch " + Time::Stamp);
    } catch {
        turboWatchLogFailed = true;
        return;
    }
    turboWatchLogStarted = Time::Now;
    turboWatchLogUntil = turboWatchLogStarted + 600000;
    turboWatchLogLines = 0;
    turboWatchLogAttempt = 0;
    turboWatchLogPhase = "";
    turboWatchLogProcess = "";
    turboWatchLogMilestones.Resize(0);
    turboWatchLogClockBypassed = turboWatchLogTestWithoutClock;
    TurboWatchLog_Step("Map UID: " + CurrentMapUid() + " | Camera: " + g_turboSpectateCam
        + " | Time control: " + S_TimeControl + " | Clock hook: " + (g_clockHook !is null)
        + " | Camera control: " + S_CameraHook + " | Freeze start: " + CountdownReview_Active()
        + " | Test without camera binding: " + turboWatchLogTestWithoutCamera
        + " | Test without playback clock: " + turboWatchLogClockBypassed);
    TurboWatchLog_Step("Openplanet " + Meta::OpenplanetVersion() + " | " + Meta::OpenplanetBuildInfo()
        + " | viewport: " + ScreenWidth() + "x" + ScreenHeight() + " | UI scale: " + UI::GetScale());
    try {
        // The startup header gives the executable build independently of the Openplanet version.
        IO::File log(IO::FromDataFolder("Openplanet.log"), IO::FileMode::Read);
        for (uint i = 0; i < 12 && !log.EOF(); i++) {
            string line = log.ReadLine();
            if (line.Contains("  Engine: ") || line.Contains("  Identifier: "))
                TurboWatchLog_Step(line);
            if (line.Contains("  Process ID: ")) {
                turboWatchLogProcess = line;
                TurboWatchLog_Step(line);
            }
        }
    } catch {}
    TurboWatchLog_Step("HUD settings | live: " + S_ShowDrivingHud + " | ghost: " + S_ShowGhostInputs
        + " | inputs: " + S_DrivingHudInputs + " | speed: " + S_DrivingHudSpeed
        + " | gear: " + S_DrivingHudGear + " | RPM: " + S_DrivingHudRpm + " | RPM bar: " + S_DrivingHudRpmBar
        + " | effects: " + S_DrivingHudEffects + " | slip: " + S_DrivingHudWheelSlip + " | spikes: " + S_DrivingHudSpikes);
    auto plugins = Meta::AllPlugins();
    if (plugins !is null) {
        uint count = Math::Min(plugins.Length, 150);
        TurboWatchLog_Step("Openplanet plugins | listing " + count + " of " + plugins.Length);
        for (uint i = 0; i < count; i++) {
            auto plugin = plugins[i];
            if (plugin !is null)
                TurboWatchLog_Step("Plugin | " + plugin.Name + " | id: " + plugin.ID
                    + " | version: " + plugin.Version + " | enabled: " + plugin.Enabled);
        }
    }
    if (turboWatchLogProcess.Length > 0) {
        string errors = TurboWatchLog_OpenplanetErrors("Openplanet.log", turboWatchLogProcess);
        if (errors.Length != 0) TurboWatchLog_Step(errors);
    }
}

void TurboWatchLog_Queue(PluginGhost@ ghost) {
    if (!TurboWatchLog_Active()) return;
    turboWatchLogFollowing = false;
    turboWatchLogMilestones.Resize(0);
    TurboWatchLog_Step("Follow queued | attempt: " + (++turboWatchLogAttempt)
        + " | engine ghost: " + ghost.engine + " | adopted: " + ghost.adopted
        + " | native medal: " + ghost.nativeMedal + " | started previously: " + ghost.everStarted
        + " | native input duration ms: " + ghost.nativeInputDuration + " | owned clock: " + ghost.Controlled()
        + " | linked: " + Lock_Enabled() + " | paused: " + ghost.paused + " | speed: " + ghost.speed);
}

void TurboWatchLog_BeginFollow() {
    turboWatchLogFollowing = TurboWatchLog_Active();
    turboWatchLogFollowWithoutCamera = turboWatchLogFollowing && turboWatchLogTestWithoutCamera;
    turboWatchLogFrames = 0;
    turboWatchLogUpdates = 0;
    turboWatchLogSample = 0;
    turboWatchLogFollowAt = Time::Now;
    turboWatchLogInitialClockWrites = g_timeCtlWrites;
    turboWatchLogInitialCameraWrites = g_camHookWrites;
    if (turboWatchLogFollowing) turboWatchLogMilestones.Resize(0);
}

bool TurboWatchLog_Update(float dt) {
    if (!TurboWatchLog_Active()) return false;
    bool menu = InGameMenuOpen();
    bool countdown = Spectate_CountdownActive();
    string phase = CurrentMapUid() + " | menu: " + menu + " | countdown: " + countdown
        + " | frozen start: " + CountdownReview_Active() + " | spawned run: " + Race_RunStarted()
        + " | queued: " + (g_specQueued !is null) + " | spectating: " + g_specActive;
    if (phase != turboWatchLogPhase) {
        turboWatchLogPhase = phase;
        TurboWatchLog_Step("Race state | " + phase + " | race ms: " + RaceNow());
    }
    if (!g_specActive || !turboWatchLogFollowing) return false;
    if (turboWatchLogUpdates < TurboWatchLogDetailedFrames) {
        TurboWatchLog_Step("Update " + (++turboWatchLogUpdates) + " | enter | dt: " + dt);
        return true;
    }
    return false;
}

void TurboWatchLog_AfterUpdate() {
    if (!g_specActive || !turboWatchLogFollowing || !TurboWatchLog_Active()
        || turboWatchLogSample >= TurboWatchLogSampleMs.Length
        || Time::Now - turboWatchLogFollowAt < TurboWatchLogSampleMs[turboWatchLogSample]) return;
    uint delay = TurboWatchLogSampleMs[turboWatchLogSample++];
    auto ghost = Ghosts_FindByInstId(g_specInstId);
    string replay = " | ghost missing";
    if (ghost !is null) {
        replay = " | controlled: " + ghost.Controlled() + " | paused: " + ghost.paused + " | speed: " + ghost.speed;
        // Observe the same frame's resolved record without another engine lookup.
        if (ghost.resolveOk && ghost.resolveSlot !is null) {
            auto slot = ghost.resolveSlot;
            replay += " | playhead: " + slot.ghostTime + " | engine: " + slot.engineGhostTime
                + " | record: " + Text::FormatPointer(slot.rec) + " | record start: " + slot.startTime;
        }
    }
    TurboWatchLog_Step("Watch heartbeat " + delay + " ms | instance: " + g_specInstId
        + " | race ms: " + RaceNow() + " | clock hook: " + (g_clockHook !is null) + " | owned: " + g_clock.Length
        + " | clock writes since Watch: " + (g_timeCtlWrites - turboWatchLogInitialClockWrites)
        + " | timeline unlocked: " + (g_timelineGuard != 0)
        + " | camera: " + g_turboSpectateCam + " | camera mobil: " + (turboFollowCamera is null ? 0 : turboFollowMobil)
        + " | camera writes since Watch: " + (g_camHookWrites - turboWatchLogInitialCameraWrites)
        + " | track camera: " + g_turboTrackCamera + " | camera error: " + g_camLastErr
        + " | playback error: " + g_timeCtlLastErr + replay);
}

void TurboWatchLog_Draw() {
    if (!UI::CollapsingHeader("Turbo Watch crash log")) return;
    UI::TextWrapped("Start logging, then reproduce the crash. After reopening Turbo, use Copy report or Open log folder. Starting again replaces the previous report.");
    if (TurboWatchLog_Active()) {
        if (UI::Button("Stop logging")) {
            TurboWatchLog_Step("Capture stopped by player");
            turboWatchLogUntil = 0;
        }
        UI::SameLine();
        UI::Text("Recording for up to 10 minutes");
    } else {
        turboWatchLogTestWithoutCamera = UI::Checkbox("Test without camera binding", turboWatchLogTestWithoutCamera);
        AddSimpleTooltip("Keep the game's current view for Watch attempts in the next capture. Ghost playback and the input HUD still run.");
        turboWatchLogTestWithoutClock = UI::Checkbox("Test without playback clock", turboWatchLogTestWithoutClock);
        AddSimpleTooltip("Use Turbo's own ghost timing during the test. Pause, speed changes, and seeking are unavailable until you restore the clock.");
        if (UI::Button("Start Watch logging")) TurboWatchLog_Start();
        AddSimpleTooltip("Starts a new capture and replaces the previous Watch log.");
    }
    if (IO::FileExists(TurboWatchLog_Path())) {
        if (UI::Button("Copy report")) {
            try {
                IO::File file(TurboWatchLog_Path(), IO::FileMode::Read);
                string report = file.ReadToEnd();
                string errors = TurboWatchLog_OpenplanetErrors("Openplanet.log", report);
                if (errors.Length == 0) errors = TurboWatchLog_OpenplanetErrors("Openplanet-Old.log", report);
                IO::SetClipboard(report + errors);
            } catch { turboWatchLogFailed = true; }
        }
        UI::SameLine();
        if (UI::Button("Open log folder")) OpenExplorerPath(IO::FromStorageFolder(""));
    }
    if (!TurboWatchLog_Active() && turboWatchLogClockBypassed && UI::Button("Restore playback clock"))
        turboWatchLogClockBypassed = false;
    if (turboWatchLogFailed) UI::TextWrapped("Could not write the Watch log to plugin storage.");
}
#endif

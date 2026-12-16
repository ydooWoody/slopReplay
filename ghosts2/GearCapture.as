#if MP4 || TURBO
bool gearCaptureArmed;
int gearCaptureSkipStart;
int gearCaptureStart;
int gearCaptureLastMs;
int gearCaptureLastGear;
int gearCaptureFinishObservedMs;
uint64 gearCaptureFinishAt;
uint64 gearCaptureArmedAt;
int64 gearCaptureArmedStamp;
uint64 gearCaptureSavedUntil;
uint64 gearCaptureCheckAt;
string gearCaptureMap;
string gearCaptureLogin;
string gearCaptureRoot;
string gearCaptureId;
string gearCaptureStatus;
CTrackManiaRaceRules@ gearCaptureRules;
Json::Value@ gearCaptureChanges;

bool GearCapture_Write(int finishTime = 0, bool cancelled = false) {
    string path = IO::FromStorageFolder("gear-capture.json");
    try {
        auto capture = Json::Object();
        capture["id"] = gearCaptureId;
        capture["root"] = gearCaptureRoot;
        capture["armedAt"] = gearCaptureArmedStamp;
        capture["cancelled"] = cancelled;
        if (finishTime > 0) {
            capture["finishedAt"] = Time::Stamp;
            capture["mapUid"] = gearCaptureMap;
            capture["login"] = gearCaptureLogin;
            capture["timeMs"] = finishTime;
            capture["changes"] = gearCaptureChanges;
        }
        {
            IO::File file(path + ".tmp", IO::FileMode::Write);
            file.WriteLine(Json::Write(capture));
        }
        // Readers retry if they see the short gap between replacement operations.
        if (IO::FileExists(path)) IO::Delete(path);
        IO::Move(path + ".tmp", path);
        return true;
    } catch {
        warn("slopReplay++: unable to write gear capture state");
        return false;
    }
}

void GearCapture_Stop(const string &in reason, int finishTime = 0) {
    if (!gearCaptureArmed) return;
    gearCaptureArmed = false;
    @gearCaptureRules = null;
    gearCaptureStatus = reason;
    if (finishTime > 0) {
        if (!GearCapture_Write(finishTime))
            gearCaptureStatus = "Could not hand the gear capture to ReplayInputs.";
        else {
            gearCaptureSavedUntil = Time::Now + 300000;
            gearCaptureCheckAt = 0;
        }
    } else {
        GearCapture_Write(0, true);
    }
    @gearCaptureChanges = null;
}

CTrackManiaPlayer@ GearCapture_Car() {
    auto race = CurrentRace();
    if (race is null || race.GameTerminals.Length != 1 || race.GameTerminals[0] is null) return null;
    return cast<CTrackManiaPlayer>(race.GameTerminals[0].ControlledPlayer);
}

bool GearCapture_IsSolo(CTrackManiaRaceRules@ rules) {
    auto app = App();
    return app !is null && (app.Network is null || !app.Network.IsMultiInternet)
        && rules !is null && rules.Players.Length == 1;
}

string GearCapture_DriverLogin() {
    string login = GetLocalLogin();
    if (login.Length > 0) return login;
    auto player = LocalPlayer();
    if (player !is null && player.User !is null) {
        login = player.User.Login;
        if (login.Length > 0) return login;
    }
    auto rules = CurrentRules();
    if (rules !is null && rules.Users.Length == 1 && rules.Users[0] !is null)
        return rules.Users[0].Login;
    return "";
}

void GearCapture_Change(int timeMs, int gear) {
    auto sample = Json::Object();
    sample["timeMs"] = timeMs;
    sample["gear"] = gear;
    gearCaptureChanges.Add(sample);
    gearCaptureLastGear = gear;
}

void GearCapture_ResetAttempt() {
    gearCaptureStart = 0;
    gearCaptureLastMs = -1;
    gearCaptureLastGear = -1;
    gearCaptureFinishAt = 0;
    @gearCaptureChanges = Json::Array();
}

void GearCapture_Update() {
    if (!gearCaptureArmed) return;
    auto rules = CurrentRules();
    if (rules !is gearCaptureRules || !GearCapture_IsSolo(rules) || CurrentMapUid() != gearCaptureMap
        || g_specActive || Time::Now - gearCaptureArmedAt >= 1800000) {
        GearCapture_Stop("Gear capture ended before the finish.");
        return;
    }

    auto player = rules.Players[0];
    auto car = GearCapture_Car();
    int start = player is null || !player.IsSpawned ? 0 : player.RaceStartTime;
    if (gearCaptureStart != 0) {
        if (car !is null && car.RaceState == CTrackManiaPlayer::ERaceState::Finished) {
            if (gearCaptureFinishAt == 0) {
                gearCaptureFinishAt = Time::Now;
                gearCaptureFinishObservedMs = int(rules.Now) - gearCaptureStart;
            }
            int official = player is null || player.CurRace is null ? 0 : player.CurRace.Time;
            // The last checkpoint is sometimes still exposed on the first finished frame.
            // Wait briefly for the final result before asking the helper to pair it.
            if (official > 0 && official >= gearCaptureLastMs
                && official <= gearCaptureFinishObservedMs + 50 && gearCaptureFinishObservedMs - official <= 250) {
                GearCapture_Stop("Captured. Save this replay within five minutes to keep its gear data.", official);
            } else if (Time::Now - gearCaptureFinishAt > 1500) {
                GearCapture_Stop("The final race time was unavailable. Gear capture discarded.");
            }
            return;
        }
        if (start != gearCaptureStart) {
            GearCapture_ResetAttempt();
        } else if (car is null) {
            GearCapture_Stop("Lost control of the local car. Gear capture discarded.");
            return;
        }
    }
    if (start <= 0 || start == gearCaptureSkipStart || car is null
        || car.RaceState != CTrackManiaPlayer::ERaceState::Running) return;
    int elapsed = int(rules.Now) - start;
    if (elapsed < 0 || (gearCaptureLastMs >= 0 && elapsed - gearCaptureLastMs < 20)) return;
#if TURBO
    auto telemetry = car;
#else
    auto telemetry = car.ScriptAPI;
    if (telemetry is null) return;
#endif
    gearCaptureStart = start;
    if (gearCaptureLastMs >= 0 && elapsed - gearCaptureLastMs > 250)
        GearCapture_Change(gearCaptureLastMs + 20, 0);
    gearCaptureLastMs = elapsed;
    int gear = telemetry.EngineCurGear;
    if (gear < 0 || gear > 12) gear = 0;
    if (gear != gearCaptureLastGear) GearCapture_Change(elapsed, gear);
    if (gearCaptureChanges.Length >= 8192) GearCapture_Stop("Gear capture limit reached.");
}

void GearCapture_Draw() {
    if (!UI::CollapsingHeader("Contribute gear data")) return;
    UI::TextWrapped("Help improve ghost gear estimates for this car. Start ReplayInputs, arm one capture, then restart, finish, and save the replay within five minutes.");
    if (gearCaptureSavedUntil != 0 && Time::Now >= gearCaptureCheckAt) {
        gearCaptureCheckAt = Time::Now + 1000;
        string resultPath = IO::FromStorageFolder("gear-capture-result.json");
        try {
            if (IO::FileExists(resultPath)) {
                auto result = Json::FromFile(resultPath);
                if (string(result["id"]) == gearCaptureId) {
                    gearCaptureStatus = "Gear data saved alongside " + string(result["fileName"]) + ".";
                    gearCaptureSavedUntil = 0;
                }
            }
        } catch {}
        if (gearCaptureSavedUntil != 0 && Time::Now >= gearCaptureSavedUntil) {
            gearCaptureStatus = "No matching replay save was detected.";
            gearCaptureSavedUntil = 0;
        }
    }
    if (gearCaptureArmed) {
        UI::Text(gearCaptureStart == 0 ? "Armed for the next start." : "Recording gear changes.");
        if (UI::Button("Cancel gear capture")) GearCapture_Stop("Gear capture cancelled.");
    } else {
        auto rules = CurrentRules();
        auto car = GearCapture_Car();
        string login = GearCapture_DriverLogin();
        string disabledReason;
        if (g_specActive || car is null) disabledReason = "Return to your own car to arm gear capture.";
        else if (!GearCapture_IsSolo(rules)) disabledReason = "Gear capture needs a supported solo race.";
        else if (login.Length == 0) disabledReason = "The game has not exposed a driver login for replay matching.";
        else if (!ValidRecordedMapUid(CurrentMapUid())) disabledReason = "Start a map before arming gear capture.";
        bool ready = disabledReason.Length == 0;
        UI::BeginDisabled(!ready);
        if (UI::Button("Arm one run")) {
            @gearCaptureRules = rules;
            gearCaptureMap = CurrentMapUid();
            gearCaptureLogin = login;
            gearCaptureRoot = SavedReplays_Folder();
            gearCaptureId = "" + Time::Stamp + "-" + Time::Now;
            gearCaptureArmedAt = Time::Now;
            gearCaptureArmedStamp = Time::Stamp;
            gearCaptureSavedUntil = 0;
            GearCapture_ResetAttempt();
            auto player = rules.Players[0];
            int start = player is null || !player.IsSpawned ? 0 : player.RaceStartTime;
            gearCaptureSkipStart = start > 0 && int(rules.Now) >= start ? start : 0;
            gearCaptureArmed = true;
            gearCaptureStatus = "";
            if (!GearCapture_Write()) GearCapture_Stop("Could not open gear capture storage.");
        }
        UI::EndDisabled();
        if (!ready) UI::TextWrapped(disabledReason);
    }
    if (gearCaptureStatus.Length > 0) UI::TextWrapped(gearCaptureStatus);
    if (UI::Button("Open capture folder")) {
        string folder = IO::FromStorageFolder("gear-contribution");
        if (IO::FileExists(folder + "/slopReplay-gear-capture.zip")) OpenExplorerPath(folder);
        else UI::ShowNotification(PluginName, "Finish and save an armed run with the latest ReplayInputs to create the ZIP.", 4500);
    }
    AddSimpleTooltip("Copy the ZIP to share the last exported replay and its recorded gears together.");
}
#endif

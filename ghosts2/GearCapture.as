#if MP4 || TURBO
const int GearCaptureIntervalMs = 20;
const uint GearCaptureMaxSamples = 90000;

bool g_gearCaptureArmed;
int g_gearCaptureSkipStart;
int g_gearCaptureStart;
int g_gearCaptureLastMs = -1;
CTrackManiaRaceRules@ g_gearCaptureRules;
string g_gearCaptureMap;
array<string> g_gearCaptureRows;
string g_gearCaptureStatus;
string g_gearCaptureFile;

void GearCapture_Stop(const string &in reason, int finishObservedMs = -1) {
    if (!g_gearCaptureArmed) return;
    g_gearCaptureArmed = false;
    @g_gearCaptureRules = null;
    g_gearCaptureStatus = reason;
    if (g_gearCaptureRows.Length == 0) return;
    try {
        string folder = IO::FromStorageFolder("gear-captures");
        IO::CreateFolder(folder);
        string path = folder + "/gear-" + Time::Stamp + "-" + Time::Now + ".csv";
        IO::File file(path, IO::FileMode::Write);
#if TURBO
        file.WriteLine("# game=Turbo");
#else
        file.WriteLine("# game=TM2");
#endif
        file.WriteLine("# mapUid=" + g_gearCaptureMap);
        file.WriteLine("# finishObservedMs=" + finishObservedMs);
        file.WriteLine("timeMs,gear,speedKmh,rpm");
        for (uint i = 0; i < g_gearCaptureRows.Length; i++) file.WriteLine(g_gearCaptureRows[i]);
        g_gearCaptureFile = path;
        g_gearCaptureStatus += " Saved " + g_gearCaptureRows.Length + " samples.";
        trace("Gear capture saved to " + path);
    } catch {
        g_gearCaptureStatus += " Could not write the CSV.";
        warn("Gear capture could not write its CSV to plugin storage.");
    }
    g_gearCaptureRows.RemoveRange(0, g_gearCaptureRows.Length);
}

#if DEPENDENCY_VEHICLESTATE
CTrackManiaPlayer@ GearCapture_ControlledCar(CTrackManiaRace@ race) {
    if (race is null || race.GameTerminals.Length != 1 || race.GameTerminals[0] is null) return null;
    return cast<CTrackManiaPlayer>(race.GameTerminals[0].ControlledPlayer);
}

void GearCapture_Update() {
    if (!g_gearCaptureArmed) return;
    auto rules = CurrentRules();
    if (rules is null || rules !is g_gearCaptureRules) {
        GearCapture_Stop("Left the race.");
        return;
    }
    auto player = LocalPlayer();
    int start = player is null || !player.IsSpawned ? 0 : player.RaceStartTime;
    auto car = GearCapture_ControlledCar(CurrentRace());
    if (g_gearCaptureStart != 0) {
        if (car !is null && car.RaceState == CTrackManiaPlayer::ERaceState::Finished) {
            // CurRace.Time can still contain the previous checkpoint when the car has just finished.
            // Store the observed clock reading. The replay header supplies the official finish time.
            int finishObservedMs = int(rules.Now) - g_gearCaptureStart;
            GearCapture_Stop("Run finished.", finishObservedMs > 0 ? finishObservedMs : -1);
            return;
        }
        if (start != g_gearCaptureStart) {
            GearCapture_Stop("Run restarted or ended.");
            return;
        }
        if (g_specActive || g_specQueued !is null || CountdownReview_Active()) {
            GearCapture_Stop("Switched to ghost review.");
            return;
        }
    }
    if (start <= 0 || start == g_gearCaptureSkipStart || g_specActive || g_specQueued !is null
        || CountdownReview_Active() || car is null || car.RaceState != CTrackManiaPlayer::ERaceState::Running)
        return;
    int elapsed = int(rules.Now) - start;
    if (elapsed < 0 || (g_gearCaptureLastMs >= 0 && elapsed - g_gearCaptureLastMs < GearCaptureIntervalMs))
        return;
    auto vis = VehicleState::ViewingPlayerState();
    if (vis is null) return;
    g_gearCaptureStart = start;
    g_gearCaptureLastMs = elapsed;
    g_gearCaptureRows.InsertLast(elapsed + "," + int(vis.CurGear) + ","
        + Text::Format("%.2f", vis.WorldVel.Length() * 3.6f) + ","
        + Text::Format("%.1f", VehicleState::GetRPM(vis)));
    if (g_gearCaptureRows.Length >= GearCaptureMaxSamples) GearCapture_Stop("Capture limit reached.");
}
#else
void GearCapture_Update() {}
#endif

void GearCapture_Draw() {
    if (!UI::CollapsingHeader("Gear capture (debug)")) return;
#if DEPENDENCY_VEHICLESTATE
    auto rules = CurrentRules();
    auto player = LocalPlayer();
    auto race = CurrentRace();
    bool canArm = rules !is null && rules.Players.Length == 1 && player !is null
        && (App().Network is null || !App().Network.IsMultiInternet)
        && race !is null && race.GameTerminals.Length == 1
        && !g_specActive && g_specQueued is null && !CountdownReview_Active();
    if (g_gearCaptureArmed) {
        UI::Text(g_gearCaptureStart == 0 ? "Armed. Waiting for GO." : "Recording " + g_gearCaptureRows.Length + " samples.");
        if (UI::Button("Stop and save")) GearCapture_Stop("Capture stopped.");
    } else if (canArm) {
        if (UI::Button("Arm gear capture")) {
            @g_gearCaptureRules = rules;
            g_gearCaptureMap = CurrentMapUid();
            g_gearCaptureArmed = true;
            g_gearCaptureStart = 0;
            g_gearCaptureLastMs = -1;
            g_gearCaptureStatus = "";
            int start = player.IsSpawned ? player.RaceStartTime : 0;
            g_gearCaptureSkipStart = start > 0 && int(rules.Now) >= start ? start : 0;
        }
        UI::TextWrapped("Arm, restart the run, and drive to the finish. Save the replay from that same attempt.");
    } else {
        UI::TextWrapped("Open a supported solo map and return to your own car to arm the capture.");
    }
    if (g_gearCaptureStatus.Length > 0) UI::TextWrapped(g_gearCaptureStatus);
    if (g_gearCaptureFile.Length > 0 && UI::Button("Copy last CSV path")) IO::SetClipboard(g_gearCaptureFile);
#else
    UI::TextWrapped("Gear capture needs Openplanet's Vehicle State dependency.");
#endif
}
#endif

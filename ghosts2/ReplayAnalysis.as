#if MP4 || TURBO
int analysisLoopStart = -1;
int analysisLoopEnd = -1;
bool analysisLoopEnabled;
PluginGhost@ analysisReference;

void Analysis_ResetLoop() {
    analysisLoopStart = -1;
    analysisLoopEnd = -1;
    analysisLoopEnabled = false;
}

void Analysis_UpdateLoop() {
    if (!analysisLoopEnabled || g_scrubDragging || !TimeCtl_Available()) return;
    auto ghost = g_scrubGhost;
    if (!Scrubber_GhostAlive()) {
        Analysis_ResetLoop();
        return;
    }
    if (ghost.paused) return;
    auto clock = Clock_Find(ghost.clockRec);
    if (clock !is null && clock.pendingSeek >= 0) return;
    int now = TimeCtl_GhostTime(ghost);
    if (now >= 0 && (now < analysisLoopStart || now >= analysisLoopEnd))
        Ctl_Seek(ghost, uint(analysisLoopStart));
}

bool Analysis_InputOn(Json::Value@ sample, bool brake) {
    return brake ? float(sample["brake"]) > 0.01f : float(sample["throttle"]) < 0.98f;
}

void Analysis_JumpInput(PluginGhost@ ghost, Json::Value@ run, int now, bool brake, bool forward) {
    auto inputs = run["inputs"];
    int target = -1;
    bool previous = false;
    for (uint i = 0; i < inputs.Length; i++) {
        auto sample = inputs[i];
        int time = int(sample["timeMs"]);
        bool active = Analysis_InputOn(sample, brake);
        bool onset = active && !previous;
        previous = active;
        if (time < 0 || !onset) continue;
        if (forward && time > now) { target = time; break; }
        if (!forward && time < now) target = time;
    }
    if (target >= 0) {
        Ctl_SetPaused(ghost, true);
        Ctl_Seek(ghost, uint(target));
    }
}

void Analysis_DrawLoop(PluginGhost@ ghost, int now) {
    string label = analysisLoopEnabled ? "Loop active" : "Loop section";
    if (UI::Button(label + "##analysis-loop")) UI::OpenPopup("analysis-loop-popup");
    AddSimpleTooltip("Mark the start and end of a section, then repeat it.");
    if (!UI::BeginPopup("analysis-loop-popup")) return;
    string start = analysisLoopStart < 0 ? "—" : FormatTime(uint(analysisLoopStart));
    string end = analysisLoopEnd < 0 ? "—" : FormatTime(uint(analysisLoopEnd));
    UI::Text("A " + start + "     B " + end);
    if (UI::Button("Set start here")) {
        analysisLoopStart = now;
        if (analysisLoopEnd < now + 100) analysisLoopEnd = -1;
        analysisLoopEnabled = false;
    }
    UI::BeginDisabled(analysisLoopStart < 0 || now < analysisLoopStart + 100);
    if (UI::Button("Set end here")) analysisLoopEnd = now;
    UI::EndDisabled();
    UI::BeginDisabled(analysisLoopStart < 0 || analysisLoopEnd < 0);
    if (UI::Button(analysisLoopEnabled ? "Stop loop" : "Play loop")) {
        analysisLoopEnabled = !analysisLoopEnabled;
        if (analysisLoopEnabled) {
            Ctl_Seek(ghost, uint(analysisLoopStart));
            Ctl_SetPaused(ghost, false);
        }
        UI::CloseCurrentPopup();
    }
    UI::EndDisabled();
    UI::SameLine();
    UI::BeginDisabled(analysisLoopStart < 0);
    if (UI::Button("Clear")) Analysis_ResetLoop();
    UI::EndDisabled();
    UI::EndPopup();
}

void Analysis_DrawCompare(PluginGhost@ ghost) {
    vec2 anchor = UI::GetCursorScreenPos();
    if (UI::Button("Compare splits")) UI::OpenPopup("analysis-compare-popup");
    AddSimpleTooltip("Compare checkpoint times and current inputs with another ghost.");
    // Selecting the reference expands the popup. Keep its bottom above the scrubber.
    UI::SetNextWindowPos(int(anchor.x), int(anchor.y - 5.0f), UI::Cond::Always, 0, 1);
    if (!UI::BeginPopup("analysis-compare-popup")) return;
    auto members = Ghosts_ViewerRows();
    if (analysisReference is ghost || members.FindByRef(analysisReference) < 0
        || !Lock_IsMember(analysisReference) || Ghosts_SameReplay(ghost, analysisReference)) @analysisReference = null;
    string preview = analysisReference is null ? "Choose a reference ghost" : analysisReference.DisplayName();
    if (UI::BeginCombo("##analysis-reference", preview)) {
        for (uint i = 0; i < members.Length; i++) {
            auto other = members[i];
            if (other is ghost || Ghosts_SameReplay(ghost, other) || !Lock_IsMember(other)
                || other.raceTime == 0 || other.raceTime == 0xffffffff) continue;
            if (UI::Selectable((other.sectorPB ? "PB  " : "") + other.DisplayName() + "\\$z  " + FormatTime(other.raceTime) + "##compare" + i,
                other is analysisReference)) @analysisReference = other;
        }
        UI::EndCombo();
    }
    if (analysisReference !is null) {
        SectorReview review;
        string reason = Sector_Check(ghost, analysisReference, review);
        if (reason == "") Sector_Draw(ghost, review);
        else UI::TextDisabled(reason);
        UI::TextDisabled("Watched time    /    Cumulative vs reference");
        auto result = GhostResult(ghost.ghost);
        auto baseline = GhostResult(analysisReference.ghost);
        if (result !is null && baseline !is null && result.Checkpoints.Length > 0
            && result.Checkpoints.Length == baseline.Checkpoints.Length) {
            bool expanded = result.Checkpoints.Length > 4;
            if (expanded) UI::BeginChild("##split-list", vec2(0, 120), false);
            for (uint i = 0; i < result.Checkpoints.Length; i++) {
                int time = result.Checkpoints[i];
                int otherTime = baseline.Checkpoints[i];
                if (time <= 0 || otherTime <= 0 || uint(time) >= ghost.raceTime || uint(otherTime) >= analysisReference.raceTime) continue;
                Analysis_DrawSplit(ghost, "CP " + (i + 1), time, otherTime);
            }
            if (expanded) UI::EndChild();
        } else {
            UI::TextDisabled("Matching checkpoint times unavailable");
        }
        Analysis_DrawSplit(ghost, "Finish", int(ghost.raceTime), int(analysisReference.raceTime));
        UI::Separator();
        Analysis_DrawInputSnapshot(ghost);
        Analysis_DrawInputSnapshot(analysisReference);
    }
    UI::EndPopup();
}

void Analysis_DrawInputSnapshot(PluginGhost@ ghost) {
    int timeMs = RecordedInputTime(ghost);
    if (timeMs < 0 || uint(timeMs) > ghost.raceTime) return;
    UI::Text(ghost.DisplayName() + "\\$z    " + FormatTime(uint(timeMs)));
    auto run = FindRecordedInputRun(ghost);
    bool recorded = run !is null && run.HasKey("inputs") && run.HasKey("timeMs")
        && int(run["timeMs"]) >= timeMs && (!run.HasKey("inputEndMs") || int(run["inputEndMs"]) >= timeMs);
    auto input = recorded ? RecordedSampleAt(run, timeMs) : null;
    if (input is null || !input.HasKey("steer") || !input.HasKey("throttle") || !input.HasKey("brake")) {
        UI::TextDisabled("Recorded inputs unavailable at this time");
        return;
    }
    int steer = int(Math::Round(RecordedSteering(run, input) * 100.0f));
    int throttle = int(Math::Round(Math::Clamp(float(input["throttle"]), 0.0f, 1.0f) * 100.0f));
    int brake = int(Math::Round(Math::Clamp(float(input["brake"]), 0.0f, 1.0f) * 100.0f));
    string steering = steer == 0 ? "Centered" : (steer < 0 ? "Left " : "Right ") + int(Math::Abs(steer)) + "%";
    UI::Text("Recorded: " + steering + "    Throttle " + throttle + "%    Brake " + brake + "%");
}

void Analysis_DrawSplit(PluginGhost@ ghost, const string &in label, int time, int referenceTime) {
    int gap = time - referenceTime;
    string delta = Sector_Delta(gap);
    if (UI::Button(label)) {
        // Checkpoint comparison needs independently held clocks.
        analysisLoopEnabled = false;
        Lock_Set(false);
        TimeCtl_SetPaused(ghost, true);
        TimeCtl_SetPaused(analysisReference, true);
        TimeCtl_Seek(ghost, uint(time));
        TimeCtl_Seek(analysisReference, uint(referenceTime));
        UI::CloseCurrentPopup();
    }
    UI::SameLine();
    UI::Text(FormatTime(uint(time)) + "    " + delta);
}

void Analysis_DrawControls(PluginGhost@ ghost, int now) {
    UI::BeginDisabled(now < 0 || !TimeCtl_Available() || ghost.raceTime == 0 || ghost.raceTime == 0xffffffff);
    Analysis_DrawLoop(ghost, now);
    UI::SameLine();
    Analysis_DrawCompare(ghost);
    UI::SameLine();
    if (UI::Button("Jump to input")) UI::OpenPopup("analysis-input-popup");
    AddSimpleTooltip("Seek to a braking or throttle-release event from the recording.");
    if (UI::BeginPopup("analysis-input-popup")) {
        auto run = FindRecordedInputRun(ghost);
        if (run is null) UI::TextDisabled("Recorded inputs unavailable for this ghost");
        else {
            if (UI::MenuItem("Previous brake press")) Analysis_JumpInput(ghost, run, now, true, false);
            if (UI::MenuItem("Next brake press")) Analysis_JumpInput(ghost, run, now, true, true);
            if (UI::MenuItem("Previous throttle lift")) Analysis_JumpInput(ghost, run, now, false, false);
            if (UI::MenuItem("Next throttle lift")) Analysis_JumpInput(ghost, run, now, false, true);
        }
        UI::EndPopup();
    }
    UI::SameLine();
    Bookmarks_Draw(ghost, now);
    if (S_DrivingHudSpikes) {
        int spikes = RecordedSpikeCount(FindRecordedInputRun(ghost), now);
        UI::SameLine();
        if (spikes >= 0) UI::Text("" + spikes + " steering spikes/s");
        else UI::TextDisabled("Steering spikes unavailable");
        AddSimpleTooltip("Counts direction changes in recorded analog steering for this second. Digital inputs and replays without analog steering data have no recorded count.");
    }
    UI::EndDisabled();
}
#endif

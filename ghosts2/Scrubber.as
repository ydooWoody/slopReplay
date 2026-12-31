// Ghosts++-style scrubber: a small always-on-top strip at the bottom of the screen for one ghost.

PluginGhost@ g_scrubGhost;
bool g_scrubDragging = false;     // slider held: the clock is frozen at the slider value until release
bool g_scrubResumeAfterDrag = false;
int g_scrubDragValue = -1;
uint g_scrubLastHover = 0;          // Time::Now when the mouse was last over the strip
vec2 g_scrubLastSize = vec2(0, 0);  // last drawn window size (hover test while the strip is hidden)
bool g_scrubShowDetails = false;
// Current scrubber hit area, updated during draw before the HUD.
bool g_scrubHitValid;
vec2 g_scrubHitMin, g_scrubHitMax;
vec2 g_scrubCloseMin, g_scrubCloseMax;
bool Scrubber_ConsumesMouse(vec2 mouse) {
    if (!g_scrubHitValid) return false;
    bool controls = mouse.x >= g_scrubHitMin.x && mouse.x <= g_scrubHitMax.x
        && mouse.y >= g_scrubHitMin.y && mouse.y <= g_scrubHitMax.y;
    bool close = mouse.x >= g_scrubCloseMin.x && mouse.x <= g_scrubCloseMax.x
        && mouse.y >= g_scrubCloseMin.y && mouse.y <= g_scrubCloseMax.y;
    return g_scrubDragging || controls || close;
}
string g_scrubJumpTime;
bool g_scrubJumpInvalid;

int Scrubber_ParseTime(const string &in input) {
    string value = input.Trim();
    if (value.Length == 0 || value.Length > 16) return -1;
    auto fields = value.Split(":");
    if (fields.Length > 3) return -1;
    auto seconds = fields[fields.Length - 1].Split(".");
    if (seconds.Length > 2 || (seconds.Length == 2 && seconds[1].Length > 3)) return -1;
    fields[fields.Length - 1] = seconds[0];
    if (seconds.Length == 2) fields.InsertLast(seconds[1]);
    uint64 total = 0;
    uint decimals = seconds.Length - 1;
    for (uint i = 0; i < fields.Length; i++) {
        string field = fields[i];
        if (field.Length == 0 || field.Length > 7) return -1;
        for (uint j = 0; j < field.Length; j++) if (field[j] < 48 || field[j] > 57) return -1;
        uint n = Text::ParseUInt(field);
        if (decimals == 1 && i == fields.Length - 1) {
            total = total * 1000 + n * (field.Length == 1 ? 100 : field.Length == 2 ? 10 : 1);
        } else {
            if (i > 0 && n >= 60) return -1;
            total = total * 60 + n;
        }
    }
    if (decimals == 0) total *= 1000;
    return total <= 0x7fffffff ? int(total) : -1;
}

void Scrubber_DrawJump(PluginGhost@ pg, int time, int maxTime) {
    UI::BeginDisabled(time < 0 || !TimeCtl_Available());
    if (UI::Button("Jump to time")) {
        g_scrubJumpTime = time == 0 ? "0:00.000" : FormatTime(uint(time));
        g_scrubJumpInvalid = false;
        UI::OpenPopup("g2-jump-time");
    }
    if (UI::BeginPopup("g2-jump-time")) {
        UI::SetNextItemWidth(170);
        bool submit = false;
        g_scrubJumpTime = UI::InputText("##jump-time", g_scrubJumpTime, submit, UI::InputTextFlags::EnterReturnsTrue);
        UI::SameLine();
        if (UI::Button("Go") || submit) {
            int target = Scrubber_ParseTime(g_scrubJumpTime);
            g_scrubJumpInvalid = target < 0 || target > maxTime;
            if (!g_scrubJumpInvalid) {
                Ctl_Seek(pg, uint(target));
                UI::CloseCurrentPopup();
            }
        }
        UI::TextDisabled("Enter seconds or h:mm:ss.mmm.");
        if (g_scrubJumpInvalid) UI::Text("Enter a time within this replay.");
        UI::EndPopup();
    }
    UI::EndDisabled();
}

void Scrubber_DrawTimelineUnlock() {
    if (UI::Button("Unlock timeline")) TimeCtl_UnlockTimeline();
    AddSimpleTooltip(g_timelineUnlockError.Length == 0
        ? "Allow a seek anywhere in the recorded ghost while spectating in solo." : g_timelineUnlockError);
}

void Scrubber_Open(PluginGhost@ pg) {
    if (pg !is g_scrubGhost) Scrubber_EndDrag();
#if MP4 || TURBO
    if (pg !is g_scrubGhost) Analysis_ResetLoop();
#endif
    @g_scrubGhost = pg;
    g_scrubLastHover = Time::Now;
}

// A loaded ghost gets the scrubber by default (Ghosts++: it shows up during the countdown and hides once you drive).
void Scrubber_AutoOpen(PluginGhost@ pg) {
    if (g_scrubGhost is null && !Spectate_CarryActive()) Scrubber_Open(pg);
}

bool Scrubber_InCountdown() {
    auto rules = CurrentRules();
    auto p = LocalPlayer();
    if (rules is null || p is null) return false;
    return int(p.RaceStartTime) > int(rules.Now);
}

// Ghosts++ visibility rules: always while spectating or dragging, during the race countdown, and for
// S_ScrubHideDelayMs after the mouse was last over the strip (hovering the hidden strip's area brings it back).
const int ScrubberBottomMargin = 36;
float Scrubber_Width() { return Math::Min(660.0f, (ScreenWidth() / UI::GetScale()) - 16.0f); }
float Scrubber_LastHeight() { return g_scrubLastSize.y > 0 ? g_scrubLastSize.y : 64.0f; }

bool Scrubber_ShouldShow(float w) {
    if (!S_ScrubAutoHide || g_scrubDragging || g_specActive || g_specQueued !is null) return true;
    if (S_ScrubShowBeforeStart && Scrubber_InCountdown()) return true;
    // The hover test below needs a live mouse position, which there is not while the Openplanet overlay is
    // hidden - and that is exactly when the strip matters most. So while playback is being held (paused, or
    // running at anything other than 1x) keep it on screen regardless of the mouse.
    if (Scrubber_PlaybackHeld()) return true;
    vec2 m = UI::GetMousePos();
    float h = Scrubber_LastHeight();
    vec2 p0 = vec2(((ScreenWidth() / UI::GetScale()) - w) / 2, (ScreenHeight() / UI::GetScale()) - ScrubberBottomMargin - h);
    if (m.x >= p0.x && m.x <= p0.x + w && m.y >= p0.y && m.y <= p0.y + h) g_scrubLastHover = Time::Now;
    return Time::Now - g_scrubLastHover < S_ScrubHideDelayMs;
}

// Keep the strip visible while the selected ghost is paused or off its normal playback speed.
bool Scrubber_PlaybackHeld() {
    auto pg = g_scrubGhost;
    return pg !is null && pg.Controlled() && (pg.paused || Math::Abs(pg.speed - 1.0f) > 0.001f);
}

void Scrubber_Close(bool cancelWatch = true) {
    if (cancelWatch && (g_scrubGhost is g_specQueued || Spectate_CarryActive())) Spectate_CancelQueued();
    Scrubber_EndDrag();
#if MP4 || TURBO
    Analysis_ResetLoop();
    @analysisReference = null;
#endif
    @g_scrubGhost = null;
    g_scrubShowDetails = false;
}

void Scrubber_EndDrag() {
    if (!g_scrubDragging) return;
    g_scrubDragging = false;
    g_scrubDragValue = -1;
    if (g_scrubGhost !is null && g_scrubResumeAfterDrag) Ctl_SetPaused(g_scrubGhost, false);
    g_scrubResumeAfterDrag = false;
}

// Drop the scrubber if its ghost disappeared from our lists.
bool Scrubber_GhostAlive() {
    if (g_scrubGhost is null) return false;
    if (g_ghosts.FindByRef(g_scrubGhost) >= 0) return true;
    if (g_engineGhosts.FindByRef(g_scrubGhost) >= 0) return true;
    return false;
}

string SpeedLabel(float speed) {
    if (speed == 0.25) return "¼x";
    if (speed == 0.5) return "½x";
    return Text::Format("%.2gx", speed);
}

const array<float> PlaybackSpeeds = {0.01f, 0.1f, 0.25f, 0.5f, 1.0f, 2.0f, 4.0f};

float NextSpeed(float speed) {
    for (uint i = 0; i < PlaybackSpeeds.Length; i++)
        if (PlaybackSpeeds[i] > speed) return PlaybackSpeeds[i];
    return PlaybackSpeeds[PlaybackSpeeds.Length - 1];
}

float PrevSpeed(float speed) {
    for (int i = int(PlaybackSpeeds.Length) - 1; i >= 0; i--)
        if (PlaybackSpeeds[i] < speed) return PlaybackSpeeds[i];
    return PlaybackSpeeds[0];
}

void DrawPlaybackSpeedButton(PluginGhost@ ghost, const string &in prefix = "", float width = 0.0f) {
    if (UI::Button(prefix + SpeedLabel(ghost.speed) + "##spd", vec2(width, 0)))
        Ctl_SetSpeed(ghost, NextSpeed(ghost.speed));
    if (UI::IsItemHovered() && UI::IsMouseClicked(UI::MouseButton::Right))
        Ctl_SetSpeed(ghost, PrevSpeed(ghost.speed));
    AddSimpleTooltip("Left-click to speed up. Right-click to slow down.");
}

void DrawSpectateMenuRows(array<PluginGhost@>@ list, bool &out any) {
    for (uint i = 0; i < list.Length; i++) {
        auto g = list[i];
        if (g is null || (g.instId == 0 && !Ghosts_CanRemove(g)) || !Ghosts_ShowInPlayback(g)) continue;
        any = true;
        bool cur = g_specActive && g_specInstId == g.instId;
        bool queued = g_specQueued is g;
        bool live = CamTarget_GhostHasVis(g);
        string label = (live ? "" : "\\$666") + g.DisplayName() + "\\$z  \\$888" + FormatTime(g.raceTime);
        if (queued) label += "  (queued)";
        else if (g is g_scrubGhost) label += "  (timeline)";
        label += "##spec" + g.instId;
        if (UI::MenuItem(label, "", cur || queued)) {
            if (cur) Spectate_Stop();
            else if (queued) Spectate_CancelQueued();
            else Spectate_Queue(g);
        }
        if (queued) AddSimpleTooltip("Cancel queued follow");
        else if (!live) AddSimpleTooltip("Follow this ghost as soon as it is ready.");
    }
}

void DrawSpectateMenu() {
    UI::Text("\\$888Spectate");
    bool any = false;
    DrawSpectateMenuRows(Ghosts_ViewerRows(), any);
    if (!any) UI::Text("\\$888no ghosts loaded");
    if (g_specActive) {
        UI::Separator();
        if (UI::MenuItem(Icons::EyeSlash + " Stop spectating##specmenu-stop")) Spectate_Stop();
    }
}

void DrawSpectatePreparingWindow() {
    if (!Spectate_CarryActive() || InGameMenuOpen()) return;
    float w = Scrubber_Width();
    UI::SetNextWindowSize(int(w), 0, UI::Cond::Always);
    UI::SetNextWindowPos(int((ScreenWidth() / UI::GetScale()) / 2), int((ScreenHeight() / UI::GetScale()) - ScrubberBottomMargin), UI::Cond::Always, 0.5f, 1.0f);
    int flags = UI::WindowFlags::NoTitleBar | UI::WindowFlags::NoResize | UI::WindowFlags::NoCollapse
        | UI::WindowFlags::AlwaysAutoResize | UI::WindowFlags::NoScrollbar | UI::WindowFlags::NoDocking;
    if (UI::Begin("slopReplay++ preparing##g2-preparing", flags)) {
        UI::Text("Preparing: " + g_specCarryLabel + "\\$z | " + FormatTime(g_specCarryFinish));
        UI::TextWrapped(g_specStatus.Length > 0 ? g_specStatus : "Waiting for the restarted replay.");
        if (UI::Button("Cancel follow")) Spectate_CancelQueued();
    }
    UI::End();
}

void DrawScrubberWindow() {
    g_scrubHitValid = false;
    if (!Scrubber_GhostAlive()) {
        if (g_scrubGhost !is null) Scrubber_Close(false);
        DrawSpectatePreparingWindow();
        return;
    }
    if (InGameMenuOpen()) {
        Scrubber_EndDrag();
        return;
    }
    auto pg = g_scrubGhost;
    bool avail = TimeCtl_Available();
    int t = TimeCtl_GhostTime(pg);
    bool knownFinish = pg.raceTime > 0 && pg.raceTime < 0x7fffffff;
    int maxT = knownFinish ? int(pg.raceTime) : Math::Max(60000, t);
    int actualTime = TimeCtl_EngineGhostTime(pg);
    int displayTime = Math::Min(actualTime >= 0 ? actualTime : t, maxT);

    float w = Scrubber_Width();
    if (!Scrubber_ShouldShow(w)) return;
    UI::SetNextWindowSize(int(w), 0, UI::Cond::Always);
    UI::SetNextWindowPos(int((ScreenWidth() / UI::GetScale()) / 2), int((ScreenHeight() / UI::GetScale()) - ScrubberBottomMargin), UI::Cond::Always, 0.5f, 1.0f);
    int flags = UI::WindowFlags::NoTitleBar | UI::WindowFlags::NoResize | UI::WindowFlags::NoCollapse
        | UI::WindowFlags::AlwaysAutoResize | UI::WindowFlags::NoScrollbar | UI::WindowFlags::NoDocking;
    if (!UI::Begin("slopReplay++ scrubber##g2-scrubber", flags)) { UI::End(); return; }

    string position = t < 0 ? "Waiting for race start" : FormatTime(uint(displayTime));
    string title = g_specActive && g_specGhost is pg ? "Spectating: " : (g_specQueued is pg ? "Preparing: " : "");
    #if TURBO
    if (g_specActive && g_specGhost is pg && !g_turboCamVerified) title = "Watching replay: ";
    #endif
    UI::Text(title + pg.DisplayName() + "\\$z  |  " + position + (knownFinish ? " / " + FormatTime(pg.raceTime) : ""));
    UI::SameLine();
    UI::SetCursorPos(vec2(w - 44, UI::GetCursorPos().y));
    g_scrubCloseMin = UI::GetCursorScreenPos();
    g_scrubCloseMax = g_scrubCloseMin + vec2(34, UI::GetFrameHeightWithSpacing());
    if (UI::Button(Icons::Times + "##close", vec2(34, 0))) {
        Scrubber_Close();
        UI::End();
        return;
    }

    g_scrubHitMin = vec2(UI::GetWindowPos().x, UI::GetCursorScreenPos().y);
    bool playbackReady = avail && t >= 0;
#if TURBO
    playbackReady = playbackReady && TurboPlaybackReadyForControl();
#endif
    UI::BeginDisabled(!playbackReady);
    // Step scales with playback speed: ¼x → 25 ms, 1x → 100 ms, 2x → 200 ms; min 1 ms.
    int step = Math::Max(1, int(float(S_ScrubStepMs) * pg.speed + 0.5f));
    if (UI::Button(Icons::StepBackward + "##sb")) Ctl_Seek(pg, uint(Math::Max(0, displayTime - step)));
    AddSimpleTooltip("Back " + step + " ms" + ReplayHotkeyHint(S_HotkeyBack));
    UI::SameLine();
    if (UI::Button((pg.paused ? "Play" : "Pause") + "##pp")) {
#if TURBO
        TurboWatchLog_Step("Scrubber Pause/Play clicked | linked: " + Lock_Enabled() + " | spectating: " + g_specActive);
#endif
        Ctl_SetPaused(pg, !pg.paused);
    }
    AddSimpleTooltip((pg.paused ? "Resume" : "Pause") + ReplayHotkeyHint(S_HotkeyPlayback));
    UI::SameLine();
    if (UI::Button(Icons::StepForward + "##sf")) Ctl_Seek(pg, uint(Math::Min(maxT, displayTime + step)));
    AddSimpleTooltip("Forward " + step + " ms" + ReplayHotkeyHint(S_HotkeyForward));
    UI::SameLine();
    DrawPlaybackSpeedButton(pg, "Speed: ");
    UI::SameLine();
    UI::BeginDisabled(!pg.Controlled());
    if (UI::Button("Sync##sync")) Ctl_Release(pg);
    AddSimpleTooltip("Give the clock back to the game (ghost snaps to the player's race time)");
    UI::EndDisabled();
    UI::EndDisabled();
    bool locked = Lock_Enabled();
    bool narrow = w < 540.0f;
    // Camera controls are only useful while this mode exposes a ghost camera target.
    if (CamTarget_WhyNotReady().Length == 0) {
        if (!narrow) UI::SameLine();
        // Locked: the strip drives the whole group, so the eye reflects whichever ghost is being spectated.
        bool anySpec = g_specActive && g_specInstId != 0;
        bool isSpec = anySpec && (locked || g_specInstId == pg.instId);
        if (isSpec) {
            if (UI::Button("Stop spectating##stop-following")) Spectate_Stop();
            AddSimpleTooltip("Stop following" + ReplayHotkeyHint(S_HotkeyFollow));
            UI::SameLine();
        }
        if (UI::Button("Follow")) UI::OpenPopup("g2-spec-menu");
        AddSimpleTooltip("Pick a ghost to watch. The timeline switches to that ghost." + ReplayHotkeyHint(S_HotkeyFollow));
        if (UI::BeginPopup("g2-spec-menu")) {
            DrawSpectateMenu();
            UI::EndPopup();
        }
        UI::SameLine();
#if TURBO
        string cameraLabel = Spectate_TurboCamLabel();
        if (cameraLabel == TurboGhostChaseClose) cameraLabel = "Close chase";
        if (UI::Button(cameraLabel + "##current-cam")) UI::OpenPopup("g2-camera");
        AddSimpleTooltip("Selected view: " + g_turboSpectateCam + ReplayHotkeyHint(S_HotkeyCamera)
            + ". When a track camera is active, it controls the view.");
        if (UI::BeginPopup("g2-camera")) {
            auto kinds = CamTarget_TurboCameraChoices();
            for (uint i = 0; i < kinds.Length; i++) {
                string kind = kinds[i];
                if (UI::MenuItem(kind, "", g_turboSpectateCam == kind)) {
                    g_turboSpectateCam = kind;
                    if (!g_specActive && CamTarget_GhostHasVis(pg)) Spectate_Start(pg.instId);
                    CamTarget_SetTurboCamKind(kind);
                }
            }
            UI::EndPopup();
        }
#else
        if (UI::Button("Cam: " + Spectate_CameraLabel(g_spectateCameraType))) UI::OpenPopup("g2-camera");
        AddSimpleTooltip("Choose a replay camera" + ReplayHotkeyHint(S_HotkeyCamera));
        if (UI::BeginPopup("g2-camera")) {
            for (uint i = 0; i < SpecCamTypes.Length; i++) {
                uint type = SpecCamTypes[i];
                if (type == 1) continue;
                if (UI::MenuItem(Spectate_CameraLabel(type), "", g_spectateCameraType == type))
                    Spectate_SetCameraType(type);
            }
            const array<string> followLabels = {"Cam 1", "Cam 2", "Cam 3"};
            for (uint i = 0; i < followLabels.Length; i++) {
                if (UI::MenuItem(followLabels[i], "", g_spectateCameraType == 1 && g_spectateFollowCam == i + 1)) {
                    g_spectateFollowCam = i + 1;
                    Spectate_SetCameraType(1);
                }
            }
            UI::EndPopup();
        }
#endif
    }
    if (!narrow || CamTarget_WhyNotReady().Length == 0) UI::SameLine();
    if (UI::Button((locked ? "Linked" : "Solo") + "##lock")) Lock_Set(!locked);
    AddSimpleTooltip(locked ? "All started ghosts scrub, pause and change speed together. Click to control one at a time."
        : "Controls affect only this ghost. Click to link the playback of all started ghosts.");
    bool restartAndWatch = g_specQueued is pg && Spectate_QueuedCanRestart();
    bool restartRun = g_specQueued is null && t < 0 && Race_RunStarted() && CurrentRules() !is null;
    if (restartAndWatch) {
        if (UI::Button("Restart and watch##g2-respawn")) Spectate_RestartQueued();
        AddSimpleTooltip("Restart your current attempt and follow this ghost.");
    } else if (restartRun) {
        if (UI::Button("Restart run##g2-respawn")) Ghosts_RestartForAdds();
        AddSimpleTooltip("Restart the run to start queued ghosts");
    }
#if MP4 || TURBO
    UI::SameLine();
    if (UI::Button(g_scrubShowDetails ? "Hide details" : "Details")) g_scrubShowDetails = !g_scrubShowDetails;
    AddSimpleTooltip("Show segment looping, checkpoint comparisons, input jumps and the recorded input timeline.");
#endif

    bool waitingForFollow = g_specQueued is pg;
    // Queued follows may schedule a seek; a live Turbo clock must be ready
    // before offering the slider, otherwise Ctl_Seek silently rejects it.
    bool scrubReady = playbackReady || (avail && waitingForFollow && knownFinish && t < 0);
    bool pointerReady = scrubReady; // Openplanet routes actual ImGui input; do not gate on F3 visibility.
    UI::BeginDisabled(!pointerReady);
    UI::SetNextItemWidth(-1);
    int sliderTime = displayTime;
    if (waitingForFollow && t < 0 && g_specQueuedSeek >= 0) sliderTime = g_specQueuedSeek;
    if (g_scrubDragging && g_scrubDragValue >= 0) sliderTime = g_scrubDragValue;
    string fmt = sliderTime < 0 ? "-" : sliderTime == 0 ? "0:00.000" : FormatTime(uint(sliderTime));
    float shown = float(Math::Max(0, sliderTime));
    float v = UI::SliderFloat("##g2-scrub-slider", shown, 0.0f, float(maxT), fmt, UI::SliderFlags::NoInput);
    bool sliderActive = pointerReady && UI::IsItemActive() && UI::IsMouseDown(UI::MouseButton::Left);
    if (sliderActive) {
        // Hold the clock while the slider is held, otherwise the engine advances it between our seeks and the
        // ghost flips between the slider value and one tick ahead.
        if (!g_scrubDragging) {
            g_scrubDragging = true;
            g_scrubResumeAfterDrag = false;
        }
        if (t >= 0 && !pg.paused) {
            Ctl_SetPaused(pg, true);
            g_scrubResumeAfterDrag = pg.paused;
        }
    }
    // A click can change the ImGui value on the same frame that it releases the item.
    if (pointerReady && v != shown) {
        int target = int(Math::Max(0.0f, v));
        if (target != g_scrubDragValue) {
            if (sliderActive) g_scrubDragValue = target;
            Ctl_Seek(pg, uint(target));
        }
    }
    if (!sliderActive && g_scrubDragging) {
        Scrubber_EndDrag();
    }
    UI::EndDisabled();
    if (!scrubReady) {
        if (!avail) UI::TextDisabled("Time control unavailable (check Scrubber settings and diagnostics).");
        else if (t < 0) UI::TextDisabled("Waiting for the ghost playback record to start.");
        else UI::TextDisabled("Waiting for the race clock to settle.");
    }
#if MP4 || TURBO
    if ((g_specActive && g_specGhost is pg) || g_specQueued is pg) {
        UI::TextDisabled(ReplayPad_StatusText());
#if TURBO
        if (g_specActive && g_specGhost is pg) UI::TextDisabled(g_turboCamStatus);
#endif
        if (S_ReplayPadShowDetails && replayPadInputSummary.Length > 0) UI::TextWrapped(replayPadInputSummary);
    }
#endif
    if (g_specStatus.Length > 0 && (g_specQueued is pg || !g_specActive)) UI::TextWrapped(g_specStatus);
    auto clock = Clock_Find(pg.clockRec);
    if (waitingForFollow && t < 0 && g_specQueuedSeek >= 0) {
        UI::TextDisabled("Will seek to " + FormatTime(uint(g_specQueuedSeek)) + " when the ghost starts.");
        UI::SameLine();
        if (UI::Button("Cancel seek")) Ctl_CancelSeek(pg);
    } else if (avail && t >= 0) {
        int limit = TimeCtl_SeekLimit(pg);
        bool pending = clock !is null && clock.pendingSeek >= 0;
        bool canUnlock = g_specInstId == pg.instId && TimeCtl_CanUnlockTimeline();
        // Keep this row below the slider while dragging so a queued seek does
        // not move the slider away from the pointer.
        string reach = limit <= 0 ? "0:00.000" : FormatTime(uint(limit));
        if (pending) {
            UI::TextDisabled("Queued " + FormatTime(uint(clock.pendingSeek)) + " · Can seek to " + reach);
            UI::SameLine();
            if (UI::Button("Cancel seek")) Ctl_CancelSeek(pg);
            AddSimpleTooltip("Keep the current playback position. Pause and Play work while a seek is queued.");
        } else {
            string range = limit < maxT ? "Can seek to " + reach : "Full timeline available";
            bool vehicleDataEnded = false;
#if MP4 || TURBO
            if (pg.recordedLeaderboardRuns !is null || pg.recordedRecoveredRun !is null) {
                auto run = pg.recordedLeaderboardRuns is null ? pg.recordedRecoveredRun : FindRecordedInputRun(pg, false);
                int cutoff = RecordedVehicleCutoff(run);
                if (cutoff >= 0 && displayTime > cutoff + 250) {
                    vehicleDataEnded = true;
                    range = "Car recording ends at " + FormatTime(uint(cutoff)) + ". Recorded inputs still play.";
#if MP4
                    range += " Install Replay Unlimiter before recording long runs.";
#endif
                }
            }
#endif
            if (vehicleDataEnded) UI::TextWrapped(range);
            else UI::TextDisabled(range);
        }
        if (canUnlock && !pending && limit < maxT) {
            UI::SameLine();
            Scrubber_DrawTimelineUnlock();
        }
        if (!pending && (!canUnlock || limit >= maxT)) {
            UI::SameLine();
            float spacing = UI::GetStyleVarVec2(UI::StyleVar::ItemSpacing).y;
            UI::Dummy(vec2(1, UI::GetFrameHeightWithSpacing() - spacing));
        }
    }
#if MP4 || TURBO
    if (g_scrubShowDetails) {
        Scrubber_DrawJump(pg, displayTime, maxT);
        Analysis_DrawControls(pg, displayTime);
        if (t >= 0 && S_ShowRecordedInputTrace) {
            auto run = FindRecordedInputRun(pg);
            if (run !is null) DrawRecordedInputTrace(pg, run, displayTime);
        }
    }
#endif
    // remember the drawn rect for the hover test while hidden, and keep the strip up while the mouse is on it
    {
        vec2 m = UI::GetMousePos();
        vec2 p0 = UI::GetWindowPos();
        g_scrubLastSize = UI::GetWindowSize();
        g_scrubHitMax = p0 + g_scrubLastSize;
        g_scrubHitValid = true;
        if (m.x >= p0.x && m.y >= p0.y && m.x <= p0.x + g_scrubLastSize.x && m.y <= p0.y + g_scrubLastSize.y) g_scrubLastHover = Time::Now;
    }
    UI::End();
}

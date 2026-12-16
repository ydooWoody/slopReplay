// Ghosts++-style scrubber: a small always-on-top strip at the bottom of the screen for one ghost.

PluginGhost@ g_scrubGhost;
bool g_scrubDragging = false;     // slider held: the clock is frozen at the slider value until release
bool g_scrubWasPaused = false;
int g_scrubDragValue = -1;
uint g_scrubLastHover = 0;          // Time::Now when the mouse was last over the strip
vec2 g_scrubLastSize = vec2(0, 0);  // last drawn window size (hover test while the strip is hidden)
bool g_scrubShowDetails = false;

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
    if (g_scrubGhost is null) Scrubber_Open(pg);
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
    if (!S_ScrubAutoHide || g_scrubDragging || g_specActive) return true;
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

void Scrubber_Close() {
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
    if (g_scrubGhost !is null && !g_scrubWasPaused) Ctl_SetPaused(g_scrubGhost, false);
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

float NextSpeed(float speed) {
    if (speed < 0.1) return 0.1;
    if (speed < 0.25) return 0.25;
    if (speed < 0.5) return 0.5;
    if (speed < 1.0) return 1.0;
    if (speed < 2.0) return 2.0;
    if (speed < 4.0) return 4.0;
    return 0.01;
}

float PrevSpeed(float speed) {
    if (speed > 4.0) return 4.0;
    if (speed > 2.0) return 2.0;
    if (speed > 1.0) return 1.0;
    if (speed > 0.5) return 0.5;
    if (speed > 0.25) return 0.25;
    if (speed > 0.1) return 0.1;
    return 4.0;
}

void DrawSpectateMenuRows(array<PluginGhost@>@ list, bool &out any) {
    for (uint i = 0; i < list.Length; i++) {
        auto g = list[i];
        if (g is null || g.instId == 0) continue;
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
            else if (queued) @g_specQueued = null;
            else Spectate_Start(g.instId);
        }
        if (queued) AddSimpleTooltip("Cancel queued follow");
        else if (!live) AddSimpleTooltip(Race_RunStarted() ? "No playback right now (seek it back or restart)" : "Follow automatically when the run starts");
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

void DrawScrubberWindow() {
    if (!Scrubber_GhostAlive()) {
        if (g_scrubGhost !is null) Scrubber_Close();
        return;
    }
    if (InGameMenuOpen()) return;
    auto pg = g_scrubGhost;
    bool avail = TimeCtl_Available();
    int t = TimeCtl_GhostTime(pg);
    bool knownFinish = pg.raceTime > 0 && pg.raceTime < 0x7fffffff;
    int maxT = knownFinish ? int(pg.raceTime) : Math::Max(60000, t);
    int displayTime = Math::Min(t, maxT);

    float w = Scrubber_Width();
    if (!Scrubber_ShouldShow(w)) return;
    UI::SetNextWindowSize(int(w), 0, UI::Cond::Always);
    UI::SetNextWindowPos(int((ScreenWidth() / UI::GetScale()) / 2), int((ScreenHeight() / UI::GetScale()) - ScrubberBottomMargin), UI::Cond::Always, 0.5f, 1.0f);
    int flags = UI::WindowFlags::NoTitleBar | UI::WindowFlags::NoResize | UI::WindowFlags::NoCollapse
        | UI::WindowFlags::AlwaysAutoResize | UI::WindowFlags::NoScrollbar | UI::WindowFlags::NoDocking;
    if (!UI::Begin("slopReplay++ scrubber##g2-scrubber", flags)) { UI::End(); return; }

    string position = t < 0 ? "Waiting for race start" : FormatTime(uint(displayTime));
    UI::Text(pg.DisplayName() + "\\$z  |  " + position + (knownFinish ? " / " + FormatTime(pg.raceTime) : ""));
    UI::SameLine();
    UI::SetCursorPos(vec2(w - 44, UI::GetCursorPos().y));
    if (UI::Button(Icons::Times + "##close", vec2(34, 0))) {
        Scrubber_Close();
        UI::End();
        return;
    }

    UI::BeginDisabled(!avail || t < 0);
    // Step scales with playback speed: ¼x → 25 ms, 1x → 100 ms, 2x → 200 ms; min 1 ms.
    int step = Math::Max(1, int(float(S_ScrubStepMs) * pg.speed + 0.5f));
    if (UI::Button(Icons::StepBackward + "##sb")) Ctl_Seek(pg, uint(Math::Max(0, displayTime - step)));
    AddSimpleTooltip("Back " + step + " ms" + ReplayHotkeyHint(S_HotkeyBack));
    UI::SameLine();
    if (UI::Button((pg.paused ? "Play" : "Pause") + "##pp")) Ctl_SetPaused(pg, !pg.paused);
    AddSimpleTooltip((pg.paused ? "Resume" : "Pause") + ReplayHotkeyHint(S_HotkeyPlayback));
    UI::SameLine();
    if (UI::Button(Icons::StepForward + "##sf")) Ctl_Seek(pg, uint(Math::Min(maxT, displayTime + step)));
    AddSimpleTooltip("Forward " + step + " ms" + ReplayHotkeyHint(S_HotkeyForward));
    UI::SameLine();
    if (UI::Button("Speed: " + SpeedLabel(pg.speed))) UI::OpenPopup("g2-speed");
    AddSimpleTooltip("Choose how fast the ghost plays.");
    if (UI::BeginPopup("g2-speed")) {
        const array<float> speeds = {0.01f, 0.1f, 0.25f, 0.5f, 1.0f, 2.0f, 4.0f};
        for (uint i = 0; i < speeds.Length; i++) {
            float speed = speeds[i];
            if (UI::MenuItem(SpeedLabel(speed), "", pg.speed == speed)) Ctl_SetSpeed(pg, speed);
        }
        UI::EndPopup();
    }
    UI::SameLine();
    UI::BeginDisabled(!pg.Controlled());
    if (UI::Button("Sync##sync")) Ctl_Release(pg);
    AddSimpleTooltip("Give the clock back to the game (ghost snaps to the player's race time)");
    UI::EndDisabled();
    UI::EndDisabled();
    bool locked = Lock_Enabled();
    // Camera controls are only useful while this mode exposes a ghost camera target.
    if (CamTarget_WhyNotReady().Length == 0) {
        UI::SameLine();
        // Locked: the strip drives the whole group, so the eye reflects whichever ghost is being spectated.
        bool anySpec = g_specActive && g_specInstId != 0;
        bool isSpec = anySpec && (locked || g_specInstId == pg.instId);
        if (isSpec) {
            if (UI::Button(Icons::EyeSlash + "##stop-following")) Spectate_Stop();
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
        if (UI::Button("Cam: " + cameraLabel)) UI::OpenPopup("g2-camera");
        AddSimpleTooltip("Change the view while following a ghost" + ReplayHotkeyHint(S_HotkeyCamera)
            + ". On Turbo maps with a forced camera at the start, use Freeze start for ghost review first.");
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
    UI::SameLine();
    if (UI::Button((locked ? "Linked" : "Solo") + "##lock")) Lock_Set(!locked);
    AddSimpleTooltip(locked ? "All started ghosts scrub, pause and change speed together. Click to control one at a time."
        : "Controls affect only this ghost. Click to link the playback of all started ghosts.");
    if (t < 0 && CurrentRules() !is null) {
        UI::SameLine();
        if (UI::Button("Restart run##g2-respawn")) Ghosts_RestartForAdds();
        AddSimpleTooltip("Restart the run to start queued ghosts");
    }
#if MP4 || TURBO
    UI::SameLine();
    if (UI::Button(g_scrubShowDetails ? "Hide details" : "Details")) g_scrubShowDetails = !g_scrubShowDetails;
    AddSimpleTooltip("Show segment looping, checkpoint comparisons, input jumps and the recorded input timeline.");
#endif

    UI::BeginDisabled(!avail || t < 0);
    UI::SetNextItemWidth(-1);
    string fmt = t < 0 ? "-" : FormatTime(uint(displayTime));
    float shown = g_scrubDragging && g_scrubDragValue >= 0 ? float(g_scrubDragValue) : float(Math::Max(0, displayTime));
    float v = UI::SliderFloat("##g2-scrub-slider", shown, 0.0f, float(maxT), fmt, UI::SliderFlags::NoInput);
    if (UI::IsItemActive()) {
        // Hold the clock while the slider is held, otherwise the engine advances it between our seeks and the
        // ghost flips between the slider value and one tick ahead.
        if (!g_scrubDragging) {
            g_scrubDragging = true;
            g_scrubWasPaused = pg.paused;
            Ctl_SetPaused(pg, true);
        }
        int target = int(Math::Max(0.0f, v));
        if (target != g_scrubDragValue) {
            g_scrubDragValue = target;
            Ctl_Seek(pg, uint(target));
        }
    } else if (g_scrubDragging) {
        Scrubber_EndDrag();
    }
    UI::EndDisabled();
#if MP4 || TURBO
    if (g_scrubShowDetails) {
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
        if (m.x >= p0.x && m.y >= p0.y && m.x <= p0.x + g_scrubLastSize.x && m.y <= p0.y + g_scrubLastSize.y) g_scrubLastHover = Time::Now;
    }
    UI::End();
}

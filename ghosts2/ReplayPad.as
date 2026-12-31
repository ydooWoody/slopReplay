#if MP4 || TURBO
// Native pad polling is read-only. Do not claim native driving inputs are
// consumed: the SDK exposes no reversible per-button spectator ownership.
enum ReplayPadButton {
    Unbound, DPadLeft, DPadRight, DPadUp, DPadDown, A, B, X, Y, LeftShoulder, RightShoulder, LeftTrigger, RightTrigger,
    LeftStickPress, RightStickPress
}
enum ReplayPadAxisAction { Unbound, CoarseSeek, FineSeek, PrecisionSeek, PlaybackRate, Checkpoint, Camera }
[Setting category="Spectate controller" name="Enable controller controls" description="Only while watching a ghost; works with F3 open or closed. Disabled during native menus/chat. The game may still receive native bindings; Pause and Give Up are never intercepted."]
bool S_ReplayPadEnabled = true;
[Setting category="Spectate controller" name="Show live pad diagnostics" description="Show recognized controller, gate status, current axes/buttons, and last action in the timeline. Read-only, no input log."]
bool S_ReplayPadShowDetails = false;
[Setting category="Spectate controller" name="Play / pause replay"]
ReplayPadButton S_ReplayPadPause = ReplayPadButton::X;
[Setting category="Spectate controller" name="Seek backwards"]
ReplayPadButton S_ReplayPadBack = ReplayPadButton::DPadLeft;
[Setting category="Spectate controller" name="Seek forwards"]
ReplayPadButton S_ReplayPadForward = ReplayPadButton::DPadRight;
[Setting category="Spectate controller" name="Slower"]
ReplayPadButton S_ReplayPadSlower = ReplayPadButton::LeftShoulder;
[Setting category="Spectate controller" name="Faster"]
ReplayPadButton S_ReplayPadFaster = ReplayPadButton::RightShoulder;
[Setting category="Spectate controller" name="Next camera"]
ReplayPadButton S_ReplayPadCamera = ReplayPadButton::RightStickPress;
[Setting category="Spectate controller" name="Previous checkpoint (fallback: -5 seconds)"]
ReplayPadButton S_ReplayPadPreviousCP = ReplayPadButton::DPadDown;
[Setting category="Spectate controller" name="Next checkpoint (fallback: +5 seconds)"]
ReplayPadButton S_ReplayPadNextCP = ReplayPadButton::DPadUp;
[Setting category="Spectate controller" name="Rewind replay"]
ReplayPadButton S_ReplayPadRewind = ReplayPadButton::Unbound;
[Setting category="Spectate controller" name="Show / hide replay details"]
ReplayPadButton S_ReplayPadDetails = ReplayPadButton::LeftStickPress;
[Setting category="Spectate controller" name="Large seek backwards"]
ReplayPadButton S_ReplayPadFastBack = ReplayPadButton::LeftTrigger;
[Setting category="Spectate controller" name="Large seek forwards"]
ReplayPadButton S_ReplayPadFastForward = ReplayPadButton::RightTrigger;
[Setting category="Spectate controller" name="Large seek step (ms)" min=500 max=30000]
uint S_ReplayPadFastStep = 5000;
[Setting category="Spectate controller" name="Previous camera"]
#if TURBO
ReplayPadButton S_ReplayPadPreviousCamera = ReplayPadButton::Unbound;
#else
ReplayPadButton S_ReplayPadPreviousCamera = ReplayPadButton::Y;
#endif
[Setting category="Spectate controller" name="Seek step (ms)" min=100 max=10000]
uint S_ReplayPadStep = 1000;
[Setting category="Spectate controller" name="Left stick horizontal"]
ReplayPadAxisAction S_ReplayPadLX = ReplayPadAxisAction::CoarseSeek;
[Setting category="Spectate controller" name="Left stick vertical"]
ReplayPadAxisAction S_ReplayPadLY = ReplayPadAxisAction::FineSeek;
[Setting category="Spectate controller" name="Right stick horizontal"]
ReplayPadAxisAction S_ReplayPadRX = ReplayPadAxisAction::Camera;
[Setting category="Spectate controller" name="Right stick vertical"]
ReplayPadAxisAction S_ReplayPadRY = ReplayPadAxisAction::Unbound;
[Setting category="Spectate controller" name="Invert left horizontal"]
bool S_ReplayPadInvertLX = false;
[Setting category="Spectate controller" name="Invert left vertical"]
bool S_ReplayPadInvertLY = false;
[Setting category="Spectate controller" name="Invert right horizontal"]
bool S_ReplayPadInvertRX = false;
[Setting category="Spectate controller" name="Invert right vertical"]
bool S_ReplayPadInvertRY = false;
[Setting category="Spectate controller" name="Stick deadzone (%)" min=10 max=60]
uint S_ReplayPadDeadzone = 25;
#if TURBO
[Setting category="Spectate controller" name="Allow conflicting Y/B mappings" description="Turbo maps Y to Respawn and B to Restart. Only enable to deliberately use these buttons for replay too; native actions are NOT suppressed."]
bool S_ReplayPadAllowRiskyTurbo = false;
#endif

bool ReplayPad_Down(CInputScriptPad@ pad, ReplayPadButton button) {
    if (pad is null) return false;
#if TURBO
    if (!S_ReplayPadAllowRiskyTurbo && (button == ReplayPadButton::Y || button == ReplayPadButton::B)) return false;
#endif
    switch (button) {
        case ReplayPadButton::DPadLeft: return pad.Left > 0;
        case ReplayPadButton::DPadRight: return pad.Right > 0;
        case ReplayPadButton::DPadUp: return pad.Up > 0;
        case ReplayPadButton::DPadDown: return pad.Down > 0;
        case ReplayPadButton::A: return pad.A > 0;
        case ReplayPadButton::B: return pad.B > 0;
        case ReplayPadButton::X: return pad.X > 0;
        case ReplayPadButton::Y: return pad.Y > 0;
        case ReplayPadButton::LeftShoulder: return pad.L1 > 0;
        case ReplayPadButton::RightShoulder: return pad.R1 > 0;
        case ReplayPadButton::LeftTrigger: return pad.L2 > 0.5f;
        case ReplayPadButton::RightTrigger: return pad.R2 > 0.5f;
        case ReplayPadButton::LeftStickPress: return pad.LeftStickBut > 0;
        case ReplayPadButton::RightStickPress: return pad.RightStickBut > 0;
    }
    return false;
}

bool replayPadArmed = false;
int replayPadId = -1;
uint replayPadGhost = 0;
PluginGhost@ replayPadGhostObject;
int replayPadHeld = -1;
int replayPadAxisHeld = -1;
int replayPadAxisSign = 0;
uint replayPadLast = 0;
bool replayPadRepeating = false;
array<ReplayPadButton> replayPadPrevious;
string replayPadAxisConfig;
string replayPadStatus = "Waiting for a followed ghost", replayPadInputSummary, replayPadLastAction;
uint64 replayPadLastActionAt;
uint replayPadCount;
int replayPadType = -1;
string replayPadSource;

void ReplayPad_Reset() {
    replayPadArmed = false;
    replayPadId = -1;
    replayPadGhost = 0;
    @replayPadGhostObject = null;
    replayPadHeld = -1;
    replayPadAxisHeld = -1;
    replayPadAxisSign = 0;
    replayPadRepeating = false;
}

void ReplayPad_Block(const string &in reason) {
    ReplayPad_Reset();
    replayPadStatus = reason;
    replayPadInputSummary = "";
    replayPadCount = 0;
    replayPadType = -1;
    replayPadSource = "";
}
void ReplayPad_Action(const string &in action) {
    replayPadLastAction = action;
    replayPadLastActionAt = Time::Now;
    replayPadStatus = "Accepted input: " + action;
}
string ReplayPad_StatusText() {
    string value = "Pad: " + replayPadStatus;
    if (replayPadCount > 0) value += " (" + replayPadCount + " detected)";
    if (replayPadLastAction.Length > 0 && Time::Now - replayPadLastActionAt < 8000 && !replayPadStatus.StartsWith("Accepted input:"))
        value += " | last: " + replayPadLastAction;
    return value;
}
bool ReplayPad_Valid(CInputScriptPad@ pad) {
    if (pad is null || pad.Type == CInputScriptPad::EPadType::Keyboard) return false;
#if MP4
    if (pad.Type == CInputScriptPad::EPadType::Mouse) return false;
#endif
    return true;
}
bool ReplayPad_HasSignal(CInputScriptPad@ p) {
    return p !is null && (p.Left > 0 || p.Right > 0 || p.Up > 0 || p.Down > 0 || p.A > 0 || p.B > 0
        || p.X > 0 || p.Y > 0 || p.L1 > 0 || p.R1 > 0 || p.LeftStickBut > 0 || p.RightStickBut > 0
        || p.L2 > 0.5f || p.R2 > 0.5f || Math::Abs(p.LeftStickX) > 0.45f || Math::Abs(p.LeftStickY) > 0.45f
        || Math::Abs(p.RightStickX) > 0.45f || Math::Abs(p.RightStickY) > 0.45f);
}
void ReplayPad_Snapshot(CInputScriptPad@ pad) {
    if (pad is null || !S_ReplayPadShowDetails) { replayPadInputSummary = ""; return; }
    string controls = "";
    if (pad.Left > 0) controls += "Left ";
    if (pad.Right > 0) controls += "Right ";
    if (pad.Up > 0) controls += "Up ";
    if (pad.Down > 0) controls += "Down ";
    if (pad.A > 0) controls += "A ";
    if (pad.B > 0) controls += "B ";
    if (pad.X > 0) controls += "X ";
    if (pad.Y > 0) controls += "Y ";
    if (pad.L1 > 0) controls += "LB ";
    if (pad.R1 > 0) controls += "RB ";
    if (pad.LeftStickBut > 0) controls += "L3 ";
    if (pad.RightStickBut > 0) controls += "R3 ";
    if (pad.L2 > 0.5f) controls += "LT ";
    if (pad.R2 > 0.5f) controls += "RT ";
    replayPadInputSummary = "#" + pad.ControllerId + " type " + int(pad.Type) + " / " + replayPadSource
        + " | " + (controls.Length > 0 ? controls : "neutral")
        + Text::Format(" | L %.2f", pad.LeftStickX) + Text::Format(",%.2f", pad.LeftStickY)
        + Text::Format(" R %.2f", pad.RightStickX) + Text::Format(",%.2f", pad.RightStickY);
}

int ReplayPad_Finish(PluginGhost@ ghost, int current) {
    return ghost.raceTime > 0 && ghost.raceTime < 0x7fffffff ? int(ghost.raceTime) : Math::Max(60000, current);
}
int ReplayPad_Origin(PluginGhost@ ghost, int current) {
    auto clock = Clock_Find(ghost.clockRec);
    return clock !is null && clock.pendingSeek >= 0 ? clock.pendingSeek : current;
}
void ReplayPad_Seek(PluginGhost@ ghost, int current, int delta) {
    int finish = ReplayPad_Finish(ghost, current);
    int bounded = Math::Clamp(ReplayPad_Origin(ghost, current), 0, finish);
    int target = delta <= 0 ? Math::Max(0, bounded + delta) : bounded + Math::Min(delta, finish - bounded);
    Ctl_Seek(ghost, uint(target));
}
void ReplayPad_Checkpoint(PluginGhost@ ghost, int current, bool next) {
    array<int> times;
    int finish = ReplayPad_Finish(ghost, current);
    int origin = Math::Clamp(ReplayPad_Origin(ghost, current), 0, finish);
    if (!Sector_Read(ghost, times)) { ReplayPad_Seek(ghost, current, next ? 5000 : -5000); return; }
    int target = next ? finish : 0;
    for (uint i = 0; i < times.Length; i++) {
        int t = times[i];
        if (t < 0 || t > finish) continue;
        if (next && int64(t) > int64(origin) + 50 && t < target) target = t;
        if (!next && int64(t) < int64(origin) - 50 && t > target) target = t;
    }
    Ctl_Seek(ghost, uint(target));
}
bool ReplayPad_Camera(bool backwards) {
#if TURBO
    // Free and experimental chase are deliberately not in the pad cycle.
    // They reserve native axes; selecting them with a stick strands that stick.
    array<string> choices;
    for (uint i = 0; i < TurboNumberedCameras.Length; i++)
        if (CamTarget_TurboCamIndex(TurboNumberedCameras[i]) >= 0) choices.InsertLast(TurboNumberedCameras[i]);
    if (choices.Length == 0) { replayPadStatus = "no numbered follow cameras available"; return false; }
    int idx = choices.Find(g_turboSpectateCam);
    if (idx < 0) idx = 0; // recover from Free rather than select another non-follow mode
    else idx = (idx + (backwards ? int(choices.Length) - 1 : 1)) % int(choices.Length);
    g_turboSpectateCam = choices[idx];
    g_specPadCameraRecoverUntil = Time::Now + 2500;
    g_specPadCameraSelected = true;
    // CamTarget_Update binds the selected ghost to the new managed camera
    // before selecting its view. No eager native mode write from input polling.
    ReplayPad_Action("camera " + g_turboSpectateCam + (Turbo_ActiveTrackCamera().Length != 0 ? " (after track camera)" : ""));
#else
    if (g_spectateCameraType == 1) Spectate_CycleFollowCam(backwards);
    Spectate_SetCameraType(1);
    ReplayPad_Action("camera " + g_spectateFollowCam);
#endif
    return true;
}
bool ReplayPad_FreeCam() {
#if TURBO
    return g_turboSpectateCam == "Free" || TurboChase_IsMode(g_turboSpectateCam);
#else
    return g_spectateCameraType == 2;
#endif
}
float ReplayPad_Axis(float raw, bool invert) {
    float a = Math::Clamp(raw, -1.0f, 1.0f);
    float dz = float(Math::Clamp(int(S_ReplayPadDeadzone), 10, 60)) / 100.0f;
    float magnitude = Math::Abs(a);
    if (magnitude <= dz) return 0;
    float scaled = (magnitude - dz) / (1.0f - dz);
    return scaled * ((a < 0) != invert ? -1.0f : 1.0f);
}

void ReplayPad_Update() {
    // Gate every action to an active followed ghost. Leave a visible reason
    // instead of failing silently when the game's current context is unsafe.
    if (!S_ReplayPadEnabled) { ReplayPad_Block("disabled in settings"); return; }
    if (!g_specActive || g_specInstId == 0) { ReplayPad_Block("waiting for followed ghost"); return; }
    if (g_scrubDragging) { ReplayPad_Block("mouse drag active"); return; }
    if (InGameMenuOpen()) { ReplayPad_Block("game menu open"); return; }
    if (!UI::IsGameUIVisible()) { ReplayPad_Block("game UI hidden"); return; }
    if (!Scrubber_GhostAlive()) { ReplayPad_Block("followed replay unavailable"); return; }
    if (!TimeCtl_Available()) { ReplayPad_Block("replay clock unavailable"); return; }
    auto race = CurrentRace();
    auto app = GetApp();
    auto port = app is null ? null : app.InputPort;
    auto ghost = g_scrubGhost;
    if (race is null || port is null) { ReplayPad_Block("race/input port unavailable"); return; }
    if (ghost is null || ghost !is g_specGhost || ghost.instId != g_specInstId || ghost.gaveUp || !ghost.inRace) {
        ReplayPad_Block("waiting for native ghost"); return;
    }
    if (port.IsDoingIME || port.CurrentActionMap.ToLower().Contains("menu")
        || (race.Interface !is null && string(race.Interface.ChatEntry).Length > 0)) {
        ReplayPad_Block("native menu or chat active"); return;
    }
#if MP4
    if (!port.IsFocused) { ReplayPad_Block("game not focused"); return; }
#endif
#if TURBO
    if (!TurboPlaybackReadyForControl()) { ReplayPad_Block("waiting for spawned race clock"); return; }
    if (TurboGhostMobilId(ghost.instId) == 0) { ReplayPad_Block("waiting for native ghost vehicle"); return; }
#endif
    int current = TimeCtl_GhostTime(ghost);
    if (current < 0) { ReplayPad_Block("waiting for replay clock"); return; }

    array<CInputScriptPad@> pads;
    replayPadSource = "InputPort";
    for (uint i = 0; i < port.Script_Pads.Length; i++) {
        auto candidate = port.Script_Pads[i];
        if (ReplayPad_Valid(candidate)) pads.InsertLast(candidate);
    }
    replayPadCount = pads.Length;
    CInputScriptPad@ pad;
    CInputScriptPad@ selected;
    CInputScriptPad@ active;
    for (uint i = 0; i < pads.Length; i++) {
        auto candidate = pads[i];
        if (candidate.ControllerId == replayPadId) @selected = candidate;
        if (pad is null || candidate.IdleDuration < pad.IdleDuration) @pad = candidate;
        if (ReplayPad_HasSignal(candidate) && (active is null || candidate.IdleDuration < active.IdleDuration)) @active = candidate;
    }
    // Keep the current controller, but permit a deliberate handoff from one
    // that has gone idle to an actually moving/pressed second controller.
    if (selected !is null) {
        @pad = selected;
        if (active !is null && active.ControllerId != selected.ControllerId
            && !ReplayPad_HasSignal(selected) && selected.IdleDuration > 500) @pad = active;
    } else if (active !is null) @pad = active;
    if (pad is null) { ReplayPad_Block("no gamepad detected"); return; }
    replayPadType = int(pad.Type);
    ReplayPad_Snapshot(pad);
    array<ReplayPadButton> bindings = {S_ReplayPadPause, S_ReplayPadBack, S_ReplayPadForward,
        S_ReplayPadSlower, S_ReplayPadFaster, S_ReplayPadCamera, S_ReplayPadPreviousCP, S_ReplayPadNextCP,
        S_ReplayPadRewind, S_ReplayPadPreviousCamera, S_ReplayPadDetails,
        S_ReplayPadFastBack, S_ReplayPadFastForward};
    array<ReplayPadAxisAction> axes = {S_ReplayPadLX, S_ReplayPadLY, S_ReplayPadRX, S_ReplayPadRY};
    string config = "" + int(axes[0]) + "," + int(axes[1]) + "," + int(axes[2]) + "," + int(axes[3])
        + "," + S_ReplayPadInvertLX + S_ReplayPadInvertLY + S_ReplayPadInvertRX + S_ReplayPadInvertRY
        + "," + S_ReplayPadDeadzone + "," + ReplayPad_FreeCam();
#if TURBO
    config += "," + S_ReplayPadAllowRiskyTurbo;
#endif
    bool changed = replayPadPrevious.Length != bindings.Length || replayPadAxisConfig != config;
    if (!changed) for (uint i = 0; i < bindings.Length; i++) if (bindings[i] != replayPadPrevious[i]) changed = true;
    if (changed || replayPadId != pad.ControllerId || replayPadGhost != g_specInstId || replayPadGhostObject !is ghost) {
        ReplayPad_Reset();
        replayPadPrevious = bindings;
        replayPadAxisConfig = config;
        replayPadId = pad.ControllerId;
        replayPadGhost = g_specInstId;
        @replayPadGhostObject = ghost;
        replayPadLastAction = "";
        replayPadStatus = "release sticks/buttons to arm";
    }
    int hit = -1;
    uint pressed = 0;
    for (uint i = 0; i < bindings.Length; i++) {
        if (ReplayPad_Down(pad, bindings[i])) { hit = int(i); pressed++; }
    }
    // Leave every stick axis to the game's own free camera whenever selected.
    array<float> values = {ReplayPad_Axis(pad.LeftStickX, S_ReplayPadInvertLX),
        ReplayPad_Axis(pad.LeftStickY, S_ReplayPadInvertLY),
        ReplayPad_Axis(pad.RightStickX, S_ReplayPadInvertRX), ReplayPad_Axis(pad.RightStickY, S_ReplayPadInvertRY)};
    bool freeCam = ReplayPad_FreeCam();
    int axis = -1;
    if (!freeCam) {
        for (uint i = 0; i < values.Length; i++) {
            if (axes[i] == ReplayPadAxisAction::Unbound || values[i] == 0) continue;
            if (axis < 0 || Math::Abs(values[i]) > Math::Abs(values[axis])) axis = int(i);
        }
        if (replayPadAxisHeld >= 0 && values[replayPadAxisHeld] != 0) axis = replayPadAxisHeld;
    }
    // Require a neutral release after context/device/binding changes and chords.
    if (pressed == 0 && axis < 0) {
        replayPadArmed = true; replayPadHeld = -1; replayPadAxisHeld = -1; replayPadRepeating = false;
        replayPadStatus = freeCam ? "ready (free camera sticks native)" : "ready";
#if TURBO
        if (!S_ReplayPadAllowRiskyTurbo && (pad.Y > 0 || pad.B > 0)) replayPadStatus = "Y/B reserved: native restart/respawn";
#endif
        return;
    }
    if (pressed > 1 || (pressed > 0 && axis >= 0)) { replayPadArmed = false; replayPadStatus = "release combined inputs / check duplicate bindings"; return; }
    if (!replayPadArmed) { replayPadStatus = "release sticks/buttons to arm"; return; }
    uint now = Time::Now;
    if (axis >= 0) {
        if (replayPadHeld >= 0 || (replayPadAxisHeld >= 0 && replayPadAxisHeld != axis)) { replayPadArmed = false; replayPadStatus = "return previous axis to neutral"; return; }
        float value = values[axis];
        int sign = value < 0 ? -1 : 1;
        bool fresh = replayPadAxisHeld < 0;
        if (!fresh && sign != replayPadAxisSign) { replayPadArmed = false; replayPadStatus = "return stick to neutral"; return; }
        uint elapsed = fresh ? uint(30) : now - replayPadLast;
        auto action = axes[axis];
        bool jog = action == ReplayPadAxisAction::CoarseSeek || action == ReplayPadAxisAction::FineSeek
            || action == ReplayPadAxisAction::PrecisionSeek;
        uint interval = jog ? uint(30) : uint(400 - 260 * Math::Abs(value));
        if (!fresh && (elapsed < interval || action == ReplayPadAxisAction::Camera)) return;
        replayPadAxisHeld = axis;
        replayPadAxisSign = sign;
        replayPadLast = now;
        if (jog) {
            // Quadratic response for precise near-centre nudges, bounded wall
            // time avoids a huge seek after a dropped frame or focus loss.
            float rate = action == ReplayPadAxisAction::CoarseSeek ? 6000.0f :
                action == ReplayPadAxisAction::FineSeek ? 1000.0f : 200.0f;
            int delta = Math::Max(1, int(rate * value * value * float(Math::Min(elapsed, uint(80))) / 1000.0f + 0.5f));
            ReplayPad_Seek(ghost, current, sign * delta);
            ReplayPad_Action("stick seek " + (sign * delta) + "ms");
        } else if (action == ReplayPadAxisAction::PlaybackRate) {
            Ctl_SetSpeed(ghost, sign > 0 ? NextSpeed(ghost.speed) : PrevSpeed(ghost.speed));
            ReplayPad_Action("stick speed " + SpeedLabel(ghost.speed));
        } else if (action == ReplayPadAxisAction::Checkpoint) {
            ReplayPad_Checkpoint(ghost, current, sign > 0);
            ReplayPad_Action("stick checkpoint");
        } else if (action == ReplayPadAxisAction::Camera) {
            ReplayPad_Camera(sign < 0);
        }
        return;
    }
    if (replayPadAxisHeld >= 0) { replayPadArmed = false; replayPadStatus = "return stick to neutral"; return; }
    bool newPress = replayPadHeld != hit;
    if (newPress && replayPadHeld >= 0) { replayPadArmed = false; replayPadStatus = "release previous button"; return; }
    bool largeSeek = hit == 11 || hit == 12;
    bool seek = hit == 1 || hit == 2 || largeSeek;
    if (!newPress && (!seek || now - replayPadLast < (replayPadRepeating ? uint(120) : uint(350)))) return;
    replayPadHeld = hit;
    replayPadLast = now;
    replayPadRepeating = !newPress;
    if (hit == 0) {
        Ctl_SetPaused(ghost, !ghost.paused);
        ReplayPad_Action(ghost.paused ? "pause" : "play");
    } else if (seek) {
        int step = largeSeek ? Math::Clamp(int(S_ReplayPadFastStep), 500, 30000) : Math::Clamp(int(S_ReplayPadStep), 100, 10000);
        int delta = (hit == 1 || hit == 11 ? -1 : 1) * step;
        ReplayPad_Seek(ghost, current, delta);
        ReplayPad_Action("seek " + delta + "ms");
    } else if (hit == 3 || hit == 4) {
        Ctl_SetSpeed(ghost, hit == 3 ? PrevSpeed(ghost.speed) : NextSpeed(ghost.speed));
        ReplayPad_Action("speed " + SpeedLabel(ghost.speed));
    } else if (hit == 5 || hit == 9) {
        ReplayPad_Camera(hit == 9);
    } else if (hit == 6 || hit == 7) {
        ReplayPad_Checkpoint(ghost, current, hit == 7); ReplayPad_Action(hit == 7 ? "next checkpoint" : "previous checkpoint");
    } else if (hit == 8) {
        Ctl_Seek(ghost, 0); ReplayPad_Action("rewind");
    } else if (hit == 10) {
        g_scrubShowDetails = !g_scrubShowDetails;
        ReplayPad_Action(g_scrubShowDetails ? "show replay details" : "hide replay details");
    }
}
#endif

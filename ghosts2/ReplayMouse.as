#if MP4 || TURBO
// Both installed SDK metadata tables define CInputPort.MouseVisibility:
// Auto (0), ForceHide (1), ForceShow (2). Use the exposed writable property,
// never an input hook, cursor warp or global action-map override.
const uint ReplayMouse_Auto = 0;
const uint ReplayMouse_ForceHide = 1;
const uint ReplayMouse_ForceShow = 2;
[Setting category="Spectate" name="Recover hidden pointer during replay" description="Only while paused/frozen on a normal followed ghost. Temporarily show the pointer during controller-to-mouse handoff; do not alter Free camera, normal driving or menus."]
bool S_ReplayMouseRecovery = true;
CInputPort@ replayMouseOwner;
uint replayMouseAttempts;
uint replayMousePreviousMode;
uint64 replayMouseLastTry;
bool replayMouseEligible;

void ReplayMouse_Release() {
    if (replayMouseOwner !is null) {
        auto app = GetApp();
        auto current = app is null ? null : app.InputPort;
        // Do not dereference a stale input port, or overwrite a newer native
        // change (e.g. Auto or ForceHide after the game changed modes).
        if (current !is null && current is replayMouseOwner
            && uint(current.MouseVisibility) == ReplayMouse_ForceShow)
            current.MouseVisibility = replayMousePreviousMode;
    }
    @replayMouseOwner = null;
}
void ReplayMouse_Update() {
    auto app = GetApp();
    auto port = app is null ? null : app.InputPort;
    bool eligible = S_ReplayMouseRecovery && g_specActive
        && g_specGhost !is null && g_specInstId != 0 && g_specGhost.instId == g_specInstId
        && g_specGhost.inRace && !g_specGhost.gaveUp && !InGameMenuOpen()
        && (g_specGhost.paused || CountdownReview_Active())
        && UI::IsGameUIVisible() && port !is null && !port.IsDoingIME
        && !port.CurrentActionMap.ToLower().Contains("menu");
#if TURBO
    eligible = eligible && g_turboCamVerified && TurboNumberedCameras.Find(g_turboSpectateCam) >= 0;
#else
    eligible = eligible && g_spectateCameraType == 1 && port !is null && port.IsFocused;
#endif
    if (!eligible) {
        ReplayMouse_Release(); replayMouseEligible = false; replayMouseAttempts = 0; return;
    }
    auto race = CurrentRace();
    if (race is null || (race.Interface !is null && string(race.Interface.ChatEntry).Length > 0)) {
        ReplayMouse_Release(); replayMouseEligible = false; replayMouseAttempts = 0; return;
    }
    if (!replayMouseEligible) { replayMouseAttempts = 0; replayMouseLastTry = 0; replayMouseEligible = true; }
    if (replayMouseOwner !is null && replayMouseOwner !is port) @replayMouseOwner = null;
    uint visibility = uint(port.MouseVisibility);
    if (replayMouseOwner !is null && visibility != ReplayMouse_ForceShow) {
        // Another native/OP owner changed the mode; relinquish without a fight.
        @replayMouseOwner = null; replayMouseAttempts = 3; return;
    }
    // Auto (last-used device) and ForceHide can hide the pointer. ForceShow
    // is leased only during explicit paused replay inspection.
    if ((visibility != ReplayMouse_Auto && visibility != ReplayMouse_ForceHide) || replayMouseAttempts >= 3
        || (replayMouseLastTry != 0 && Time::Now - replayMouseLastTry < 250)) return;
    replayMouseLastTry = Time::Now;
    replayMouseAttempts++;
    replayMousePreviousMode = visibility;
    port.MouseVisibility = ReplayMouse_ForceShow;
    if (uint(port.MouseVisibility) == ReplayMouse_ForceShow) @replayMouseOwner = port;
}
#endif

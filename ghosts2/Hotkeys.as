enum ReplayHotkey {
    Unbound = 0,
    F1 = 112, F2 = 113, F3 = 114, F4 = 115, F5 = 116, F6 = 117,
    F7 = 118, F8 = 119, F9 = 120, F10 = 121, F11 = 122, F12 = 123
}

[Setting category="Hotkeys" name="Play or pause" description="Replay hotkeys work with F3 open or closed except during native menus, chat or captured keyboard input."]
ReplayHotkey S_HotkeyPlayback = ReplayHotkey::Unbound;

[Setting category="Hotkeys" name="Step backward"]
ReplayHotkey S_HotkeyBack = ReplayHotkey::Unbound;

[Setting category="Hotkeys" name="Step forward"]
ReplayHotkey S_HotkeyForward = ReplayHotkey::Unbound;

[Setting category="Hotkeys" name="Follow or stop following"]
ReplayHotkey S_HotkeyFollow = ReplayHotkey::Unbound;

[Setting category="Hotkeys" name="Next replay camera" description="Cycles the numbered follow views. Assign a different key to each action."]
ReplayHotkey S_HotkeyCamera = ReplayHotkey::Unbound;

array<bool> replayHotkeyDown(12);

string ReplayHotkeyHint(ReplayHotkey binding) {
    return binding == ReplayHotkey::Unbound ? "" : " (F" + (int(binding) - 111) + ")";
}

UI::InputBlocking OnKeyPress(bool down, VirtualKey key) {
#if TURBO
    if (down && key == VirtualKey::Escape && TurboWatchLog_Active())
        TurboWatchLog_Step("Escape pressed | native menu before key: " + InGameMenuOpen() + " | race ms: " + RaceNow());
#endif
#if MP4 || TURBO
    DrivingInputs_OnKey(down, key);
#endif
    int index = int(key) - 112;
    if (index < 0 || index >= int(replayHotkeyDown.Length)) return UI::InputBlocking::DoNothing;
    bool repeated = replayHotkeyDown[index];
    replayHotkeyDown[index] = down;
    if (!down || repeated || InGameMenuOpen() || !UI::IsGameUIVisible() || UI::WantCaptureKeyboard() || !Scrubber_GhostAlive())
        return UI::InputBlocking::DoNothing;
    auto app = GetApp();
    auto port = app is null ? null : app.InputPort;
    if (port is null || port.IsDoingIME || port.CurrentActionMap.ToLower().Contains("menu"))
        return UI::InputBlocking::DoNothing;
#if MP4
    if (!port.IsFocused) return UI::InputBlocking::DoNothing;
#endif
    auto race = CurrentRace();
    if (race !is null && race.Interface !is null && string(race.Interface.ChatEntry).Length > 0)
        return UI::InputBlocking::DoNothing;

    ReplayHotkey binding = ReplayHotkey(int(key));
    uint matches = (binding == S_HotkeyPlayback ? 1 : 0) + (binding == S_HotkeyBack ? 1 : 0)
        + (binding == S_HotkeyForward ? 1 : 0) + (binding == S_HotkeyFollow ? 1 : 0)
        + (binding == S_HotkeyCamera ? 1 : 0);
    if (matches != 1) return UI::InputBlocking::DoNothing;
    auto ghost = g_scrubGhost;
    if (binding == S_HotkeyFollow) {
        if (g_specActive) Spectate_Stop();
        else if (g_specQueued is ghost) Spectate_CancelQueued();
        else if (ghost.instId != 0 && S_CameraHook) Spectate_Queue(ghost);
        else return UI::InputBlocking::DoNothing;
    } else if (binding == S_HotkeyCamera) {
        if (!g_specActive) return UI::InputBlocking::DoNothing;
#if TURBO
        Spectate_CycleTurboCam(false);
#else
        if (g_spectateCameraType == 1) Spectate_CycleFollowCam(false);
        Spectate_SetCameraType(1);
#endif
    } else {
        int current = TimeCtl_GhostTime(ghost);
        if (current < 0 || !TimeCtl_Available()) return UI::InputBlocking::DoNothing;
        if (binding == S_HotkeyPlayback) Ctl_SetPaused(ghost, !ghost.paused);
        else {
            int step = Math::Max(1, int(float(S_ScrubStepMs) * ghost.speed + 0.5f));
            int finish = ghost.raceTime > 0 && ghost.raceTime < 0x7fffffff
                ? int(ghost.raceTime) : Math::Max(60000, current);
            Ctl_Seek(ghost, uint(Math::Clamp(Math::Min(current, finish) + (binding == S_HotkeyBack ? -step : step), 0, finish)));
        }
    }
    return UI::InputBlocking::Block;
}

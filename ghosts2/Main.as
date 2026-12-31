// slopReplay++: ManiaPlanet 4 (TM2) port of the Ghosts++ ideas: list, load, remove and spectate ghosts.

const string PluginName = Meta::ExecutingPlugin().Name;
// Captured once, at this module's init. Meta::ExecutingPlugin() resolves to whoever is *executing*, so
// calling it inside an export gives the caller's plugin - slopReplay++'s own version has to be read from here.
const string PluginVersion = Meta::ExecutingPlugin().Version;
const string MenuTitle = "\\$dd5" + Icons::HandPointerO + "\\$z " + PluginName;

void Main() {
    ReplayTrace("slopReplay++ loaded");
    g_lockAll = S_ScrubLockDefault;
    Spectate_SyncDefaultCameras();
#if DEV
    S_ShowWindow = true;  // dev builds: always start with the window open (agents cannot click the plugin menu)
#endif
}

void Update(float dt) {
    TimeCtl_BeginFrame();
#if TURBO
    bool logUpdate = TurboWatchLog_Update(dt);
    if (logUpdate) TurboWatchLog_Step("Update | before race, ghost registry, and follow queue");
#endif
    Spectate_SyncDefaultCameras();
#if MP4 || TURBO
    CountdownReview_Update();
#endif
    Ghosts_Update();
    GhostNames_Update();
    Spectate_UpdateQueue();
#if TURBO
    if (logUpdate) TurboWatchLog_Step("Update | before auto-load and playback clock");
#endif
    AutoLoad_Update();
    TimeCtl_Update(dt);
#if MP4 || TURBO
    ReplayPad_Update();
#endif
#if TURBO
    if (logUpdate) TurboWatchLog_Step("Update | before analysis and gear capture");
#endif
#if MP4 || TURBO
    Analysis_UpdateLoop();
    GearCapture_Update();
#endif
#if TURBO
    if (logUpdate) TurboWatchLog_Step("Update | before camera");
#endif
    CamTarget_Update();
#if MP4 || TURBO
    ReplayMouse_Update();
#endif
    UpdateCheck_Update();
#if TURBO
    if (logUpdate) TurboWatchLog_Step("Update | complete");
    TurboWatchLog_AfterUpdate();
#endif
}

void OnDestroyed() { Cleanup(); }
void OnDisabled() { Cleanup(); }

void Cleanup() {
#if MP4 || TURBO
    ReplayMouse_Release();
#endif
#if TURBO
    TurboWatchLog_Once("Plugin shutdown entered");
    TurboReplayTransport_Stop();
#endif
    Scrubber_Close();
    GhostNames_Restore();
    TimeCtl_RemoveHook();
    CamTarget_RemoveHook();
    // Leave the race as we found it: restore the UI config, drop our bookkeeping. Synchronously - a coroutine
    // started here would run on after the module holding its callback is gone.
    Spectate_StopForUnload();
#if MP4 || TURBO
    CountdownReview_End(true, true);
    GearCapture_Stop("");
#endif
    Ghosts_ForgetAll();
}

void RenderMenu() {
    if (UI::MenuItem(MenuTitle, "", S_ShowWindow)) {
        S_ShowWindow = !S_ShowWindow;
    }
}

// One-shot tab selection (export ShowWindow / pack `show_window tab=`), consumed by the next frame.
string g_selectTab = "";
int g_selectTabFrames = 0;   // hold the SetSelected flag for a few frames (a single frame was sometimes missed)
bool g_moveWindow = false;   // one-shot window move (pack `show_window x= y=`), for scripted screenshots
int2 g_moveWindowTo = int2(0, 0);
int TabFlags(const string &in name) { return g_selectTab == name ? UI::TabItemFlags::SetSelected : UI::TabItemFlags::None; }

// The scrubber draws from Render(), not RenderInterface(): it has to stay on screen while the Openplanet
// overlay is hidden (that is when you are actually driving). Its buttons only take clicks with the overlay up.
void Render() {
#if TURBO
    bool logFrame = g_specActive && turboWatchLogFollowing && TurboWatchLog_Active()
        && turboWatchLogFrames < TurboWatchLogDetailedFrames;
    if (logFrame) TurboWatchLog_Step("Render " + (++turboWatchLogFrames) + " | before scrubber");
#endif
    DrawScrubberWindow();
#if TURBO
    if (logFrame) TurboWatchLog_Step("Render " + turboWatchLogFrames + " | before input HUD");
#endif
#if MP4 || TURBO
    DrawDrivingHud();
#endif
#if TURBO
    if (logFrame) TurboWatchLog_Step("Render " + turboWatchLogFrames + " | complete");
#endif
}

void RenderInterface() {
    if (!S_ShowWindow) return;
    int width = Math::Min(500, int(float(ScreenWidth()) / UI::GetScale()) - 24);
    UI::SetNextWindowSize(width, 255, UI::Cond::FirstUseEver);
    UI::SetNextWindowPos(int(float(ScreenWidth()) / UI::GetScale()) - width - 20, 40, UI::Cond::FirstUseEver);
    if (g_resetWindowSize) {
        g_resetWindowSize = false;
        UI::SetNextWindowSize(width, 255, UI::Cond::Always);
        UI::SetNextWindowPos(int(float(ScreenWidth()) / UI::GetScale()) - width - 20, 40, UI::Cond::Always);
    }
    if (g_moveWindow) { g_moveWindow = false; UI::SetNextWindowPos(g_moveWindowTo.x, g_moveWindowTo.y, UI::Cond::Always); }
    if (UI::Begin(MenuTitle, S_ShowWindow)) {
        DrawUpdateBanner();
        if (g_specQueued !is null || Spectate_CarryActive()) {
            UI::TextWrapped(g_specQueued is null ? g_specStatus : Spectate_QueuedHint());
            if (Spectate_QueuedCanRestart()) {
                if (UI::Button("Restart and watch##queued")) Spectate_RestartQueued();
                AddSimpleTooltip("Restart your current attempt and follow this ghost.");
                UI::SameLine();
            }
            if (UI::Button("Cancel follow##queued")) Spectate_CancelQueued();
        }
        // MP4 Openplanet: UI::BeginTabBar returns void (not bool as in TM2020)
        UI::BeginTabBar("g2-tabs");
        if (UI::BeginTabItem("Ghosts", TabFlags("ghosts"))) { DrawGhostsTab(); UI::EndTabItem(); }
        if (UI::BeginTabItem("Playback", TabFlags("playback"))) { DrawPlaybackTab(); UI::EndTabItem(); }
        int loadFlags = g_selectTab == "saved" || g_selectTab == "mx" || g_selectTab == "medals"
            ? UI::TabItemFlags::SetSelected : TabFlags("load");
        if (UI::BeginTabItem("Load", loadFlags)) { DrawLoadTab(); UI::EndTabItem(); }
        int debugFlags = g_selectTab == "state" ? UI::TabItemFlags::SetSelected : TabFlags("debug");
        if (UI::BeginTabItem("Debug", debugFlags)) { DrawDebugTab(); UI::EndTabItem(); }
        UI::EndTabBar();
        if (g_selectTabFrames > 0 && --g_selectTabFrames == 0) g_selectTab = "";
    }
    UI::End();
}

bool g_resetWindowSize;

void DrawDebugTab() {
    auto map = CurrentMap();
    UI::TextWrapped(map is null ? "No map loaded" : Text::OpenplanetFormatCodes(string(map.MapName)));
#if MP4
    auto app = App();
    auto scriptApi = app is null ? null : app.ManiaPlanetScriptAPI;
    if (scriptApi !is null && scriptApi.LoadedTitle !is null)
        UI::TextWrapped("Title: " + scriptApi.LoadedTitle.TitleId);
#endif
    UI::Text("Login: " + GetLocalLogin() + "  \\$888user id " + LocalUserId().Value);
#if TURBO
    TurboWatchLog_Draw();
#endif
#if MP4 || TURBO
    GearCapture_Draw();
    auto dashboard = Meta::GetPluginFromSiteID(103);
    if (dashboard is null) @dashboard = Meta::GetPluginFromID("Dashboard");
    if (dashboard !is null && dashboard.Enabled) {
        if (UI::Button("Disable Dashboard")) {
#if TURBO
            dashboard.Disable();
#else
            dashboard.Enabled = false;
#endif
            Meta::SaveSettings();
        }
        AddSimpleTooltip("Turn off the separate Dashboard overlay. You can re-enable it in Openplanet.");
    }
#endif
    if (UI::Button("Reset window size")) g_resetWindowSize = true;
    UI::Separator();
    if (!UI::CollapsingHeader("Playback diagnostics")) {
        DrawUpdateStatus();
        return;
    }
#if MP4
    if (g_lbAutoFetched) {
        UI::Text("Vehicle board: " + g_lbFetchedContext + " (Auto: " + g_lbAutoContext + ")");
        if (g_lbCampaignContext.Length > 0) UI::Text("Campaign context: " + g_lbCampaignContext);
    }
#endif
    UI::Text("Spectating: " + (g_specActive ? "\\$8f8inst " + g_specInstId : "\\$888no"));
    UI::Text("Tracked map uid: \\$888" + g_trackedMapUid);
    UI::Text("Status: \\$888" + g_status);
    UI::Text("Time control: \\$888" + (g_clockHook is null ? "hook off" : "hook on") + ", " + g_timeCtlUpdates + " updates, " + g_timeCtlWrites + " hook writes, " + g_clock.Length + " owned clock(s)" + (g_timeCtlLastErr.Length > 0 ? ", last error: " + g_timeCtlLastErr : ""));
    UI::Text("Camera target: \\$888" + (g_camHook is null ? "hook off" : "hook on") + (g_camForcedId == CamId_None ? ", none" : ", forced id " + Text::Format("0x%08x", g_camForcedId)) + ", " + g_camHookWrites + " hook writes" + (g_camLastErr.Length > 0 ? ", last error: " + g_camLastErr : ""));
#if MP4
    if (g_specActive && Spectate_IsChallengeTitle())
        UI::Text("Challenge camera: " + Spectate_ChallengeCameraState());
#endif
#if TURBO
    auto watched = Ghosts_FindByInstId(g_specInstId);
    if (watched !is null && watched.paused && TimeCtl_EngineGhostTime(watched) >= 0) {
        UI::Text("Paused ghost sample offset " + TimeCtl_HoldError(watched) + " ms");
    }
#endif
    UI::Separator();
    DrawUpdateStatus();
    UI::Separator();
#if !TURBO
    if (UI::Button("Open settings")) Meta::OpenSettings(Meta::ExecutingPlugin());
#endif
}

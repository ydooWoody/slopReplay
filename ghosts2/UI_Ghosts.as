// Ghost list panel: what the race is showing, and what slopReplay++ put there.

void DrawGhostsTab() {
    auto race = CurrentRace();
    auto rules = CurrentRules();
    if (race is null) {
        UI::TextWrapped("Not in a TrackMania race (CurrentPlayground is " + TypeName(App().CurrentPlayground) + ").");
        return;
    }

    UI::BeginDisabled(rules is null || !Ghosts_HasRemovable());
    if (UI::Button(Icons::Trash + " Remove plugin ghosts")) Ghosts_RemoveAll();
    UI::EndDisabled();
    AddSimpleTooltip("Remove the ghosts added by slopReplay++. The game or title pack manages its own opponents.");
    // Where the camera cannot be pointed at a ghost at all, both camera buttons are dead weight: say why
    // once instead of showing two controls that can never do anything.
    string camWhy = CamTarget_WhyNotReady();
    if (camWhy.Length == 0) {
        UI::SameLine();
        if (g_specActive) {
            if (UI::Button(Icons::StopCircle + " Stop spectating")) Spectate_Stop();
        } else {
            UI::BeginDisabled(true);
            UI::Button(Icons::StopCircle + " Stop spectating");
            UI::EndDisabled();
        }
        UI::SameLine();
        if (UI::Button(Icons::VideoCamera + " Reset camera")) CamTarget_ResetToLocal();
        AddSimpleTooltip("Point the camera back at your car if it is still following a ghost");
    }
    UI::SameLine();
    UI::Text("\\$888" + race.RaceGhosts.Length + " engine, " + g_ghosts.Length + " tracked");
    AddSimpleTooltip("Ghosts the game itself put in the race, and ghosts loaded by slopReplay++.");
    if (camWhy.Length > 0) {
        UI::TextWrapped("\\$888" + Icons::VideoCamera + " " + camWhy + ".");
    }

    DrawRestartOffer();
    UI::Separator();
    DrawPluginGhostsTable(rules);
    if (UI::CollapsingHeader("Engine diagnostics")) {
        DrawRaceGhostsTable(race, rules);
        DrawEngineGhosts();
    }
}

// A ghost added mid-lap is queued until the next spawn. Rather than take the lap away, offer the restart.
void DrawRestartOffer() {
    if (!g_restartOffered) return;
    UI::TextWrapped("\\$fc4A newly added ghost is waiting for a restart. Your current lap was left alone.");
    if (UI::Button(Icons::Refresh + " Restart now")) Ghosts_RestartForAdds();
    AddSimpleTooltip("Restart your run so the queued ghost(s) start with you");
    UI::SameLine();
    if (UI::Button(Icons::Times + " Dismiss")) g_restartOffered = false;
}

void DrawRaceGhostsTable(CTrackManiaRace@ race, CTrackManiaRaceRules@ rules) {
    UI::SeparatorText("CTrackManiaRace.RaceGhosts");
    if (race.RaceGhosts.Length == 0) {
        UI::TextDisabled("(empty)");
        return;
    }
    if (!UI::BeginTable("g2-race-ghosts", 6, UI::TableFlags::SizingStretchProp | UI::TableFlags::RowBg)) return;
    UI::TableSetupColumn("#", UI::TableColumnFlags::WidthFixed, 26);
    UI::TableSetupColumn("Nickname");
    UI::TableSetupColumn("Time", UI::TableColumnFlags::WidthFixed, 84);
    UI::TableSetupColumn("Resp.", UI::TableColumnFlags::WidthFixed, 42);
    UI::TableSetupColumn("Login");
    UI::TableSetupColumn("Ours / inst", UI::TableColumnFlags::WidthFixed, 150);
    UI::TableHeadersRow();

    for (uint i = 0; i < race.RaceGhosts.Length; i++) {
        auto g = race.RaceGhosts[i];
        if (g is null) continue;
        auto pg = Ghosts_FindByCtn(g);
        UI::PushID("rg" + i);
        UI::TableNextRow();
        UI::TableNextColumn(); UI::AlignTextToFramePadding(); UI::Text("" + (i + 1));
        UI::TableNextColumn(); UI::AlignTextToFramePadding(); UI::Text(string(g.GhostNickname));
        UI::TableNextColumn(); UI::AlignTextToFramePadding(); UI::Text(FormatTime(g.RaceTime));
        UI::TableNextColumn(); UI::AlignTextToFramePadding(); UI::Text("" + g.NbRespawns);
        UI::TableNextColumn(); UI::AlignTextToFramePadding(); UI::Text("\\$888" + g.GhostLogin);
        UI::TableNextColumn(); UI::AlignTextToFramePadding();
        if (pg is null) {
            auto eg = Ghosts_FindEngineByCtn(g);
            if (eg is null || eg.instId == 0) UI::TextDisabled("engine");
            else UI::Text("\\$888engine " + Text::Format("0x%08x", eg.instId));
        } else {
            UI::Text("\\$8f8" + pg.instId);
            UI::SameLine();
            UI::BeginDisabled(rules is null || !Ghosts_CanRemove(pg));
            if (UI::Button(Icons::Times + "##rm")) Ghosts_Remove(pg);
            UI::EndDisabled();
            AddSimpleTooltip("RaceGhost_Remove");
        }
        UI::PopID();
    }
    UI::EndTable();
}

void DrawPluginGhostsTable(CTrackManiaRaceRules@ rules) {
    UI::SeparatorText("Available ghosts");
    auto ghosts = Ghosts_ViewerRows();
    if (ghosts.Length == 0) {
        UI::TextDisabled("(none - use the Load tab)");
        return;
    }
    if (!UI::BeginTable("g2-plugin-ghosts", 6, UI::TableFlags::SizingStretchProp | UI::TableFlags::RowBg)) return;
    UI::TableSetupColumn("Nickname");
    UI::TableSetupColumn("Time", UI::TableColumnFlags::WidthFixed, 84);
    UI::TableSetupColumn("Inst", UI::TableColumnFlags::WidthFixed, 70);
    UI::TableSetupColumn("Status", UI::TableColumnFlags::WidthFixed, 80);
    UI::TableSetupColumn("Source");
    UI::TableSetupColumn("Actions", UI::TableColumnFlags::WidthFixed, 190);
    UI::TableHeadersRow();

    PluginGhost@ toRemove = null;
    for (uint i = 0; i < ghosts.Length; i++) {
        auto pg = ghosts[i];
        UI::PushID("pg" + i);
        UI::TableNextRow();
        UI::TableNextColumn(); UI::AlignTextToFramePadding(); UI::Text(pg.DisplayName());
        UI::TableNextColumn(); UI::AlignTextToFramePadding(); UI::Text(FormatTime(pg.raceTime));
        UI::TableNextColumn(); UI::AlignTextToFramePadding(); UI::Text("" + pg.instId);
        UI::TableNextColumn(); UI::AlignTextToFramePadding();
        if (pg.gaveUp) { UI::Text("\\$f44gave up"); AddSimpleTooltip("slopReplay++ stopped trying to put this ghost back in the race."); }
        else if (!pg.inRace) { UI::Text("\\$fc4missing"); AddSimpleTooltip("The race no longer holds this instance; slopReplay++ will re-add it if it can."); }
        else if (TimeCtl_GhostTime(pg) < 0) { UI::Text("\\$fc4queued"); AddSimpleTooltip("Added, but the engine only builds a ghost's playback record when you (re)spawn - restart your run and it will start."); }
        else { UI::Text("\\$8f8in race"); AddSimpleTooltip("Playing, with a playback record slopReplay++ can drive."); }
        UI::TableNextColumn(); UI::AlignTextToFramePadding();
        UI::Text("\\$888" + (LooksLikeGhostFile(pg.source) ? BaseName(pg.source) : pg.source));
        UI::TableNextColumn();
        UI::BeginDisabled(rules is null);
        bool isSpec = g_specActive && g_specInstId == pg.instId && pg.instId != 0;
        bool queued = g_specQueued is pg;
        bool canQueue = pg.inRace && !Race_RunStarted() && S_CameraHook;
        string specWhy = CamTarget_WhyNotReady();
        UI::BeginDisabled(!queued && !canQueue && specWhy.Length > 0);
        if (UI::Button((isSpec ? Icons::Eye : queued ? "\\$fc4" + Icons::Eye : Icons::EyeSlash) + "##spec")) {
            if (isSpec) Spectate_Stop();
            else if (queued) @g_specQueued = null;
            else Spectate_Start(pg.instId);
        }
        UI::EndDisabled();
        AddSimpleTooltip(isSpec ? "Stop spectating" : queued ? "Cancel queued follow"
                         : canQueue ? "Follow automatically when the run starts"
                         : specWhy.Length > 0 ? specWhy : "Spectate this ghost");
        UI::SameLine();
        UI::BeginDisabled(!Ghosts_CanRemove(pg) || pg.inRace);
        if (UI::Button(Icons::Refresh + "##readd")) {
            pg.gaveUp = false;
            pg.failedReAdds = 0;
            if (Ghosts_PushToRace(pg)) Ghosts_RequestSpawnForAdd();
        }
        UI::EndDisabled();
        AddSimpleTooltip("Re-add now (RaceGhost_Add)");
        UI::SameLine();
        UI::BeginDisabled(g_busy);
        UI::BeginDisabled(pg.ghost is null && (!pg.adopted || !pg.inRace));
        if (UI::Button(Icons::FloppyO + "##save")) {
            // Saving is a file write on MP4 but a write into the map's own record table on Turbo, where
            // storing someone else's ghost as your record is not something to do on a stray click.
            if (SaveNeedsConfirm) UI::OpenPopup("g2-save-confirm");
            else Save_TrackedGhost(pg, SuggestedSaveName(pg));
        }
        UI::EndDisabled();
        UI::EndDisabled();
        AddSimpleTooltip(SaveHint(SuggestedSaveName(pg)));
        if (UI::BeginPopup("g2-save-confirm")) {
            UI::TextWrapped(SaveConfirmText(pg.DisplayName()));
            if (UI::Button("Store##g2-save-yes")) { Save_TrackedGhost(pg, SuggestedSaveName(pg)); UI::CloseCurrentPopup(); }
            UI::SameLine();
            if (UI::Button("Cancel##g2-save-no")) UI::CloseCurrentPopup();
            UI::EndPopup();
        }
        UI::SameLine();
        UI::BeginDisabled(!Ghosts_CanRemove(pg));
        if (UI::Button(Icons::Times + "##rm")) @toRemove = pg;
        UI::EndDisabled();
        AddSimpleTooltip("Remove from race and stop tracking");
        UI::EndDisabled();
        UI::PopID();
    }
    UI::EndTable();
    if (toRemove !is null) Ghosts_Remove(toRemove);
}

void DrawPlaybackTab() {
#if MP4 || TURBO
    CountdownReview_Draw();
#endif
    if (!TimeCtl_Available()) {
        UI::TextDisabled("Playback control needs a TrackMania race" + (S_TimeControl ? "" : " and the Scrubber setting") + ".");
        return;
    }
    auto members = Lock_Members();
    bool locked = Lock_Enabled();
    bool anyPlaying = false;
    for (uint i = 0; i < members.Length; i++) if (!members[i].paused) anyPlaying = true;

    if (UI::Button((locked ? "Linked" : "Solo controls") + "##lockall", vec2(100, 0))) Lock_Set(!locked);
    AddSimpleTooltip(locked ? "All started ghosts scrub, pause and change speed together. Click to control one at a time."
        : "Controls affect one ghost at a time. Click to link playback for all started ghosts.");
    UI::SameLine();
    UI::BeginDisabled(members.Length == 0);
    if (UI::Button((anyPlaying ? Icons::Pause + " Pause all" : Icons::Play + " Resume all") + "##allpp", vec2(110, 0))) {
        for (uint i = 0; i < members.Length; i++) TimeCtl_SetPaused(members[i], anyPlaying);
    }
    AddSimpleTooltip("Pause or resume every started ghost, even with solo controls on.");
    UI::SameLine();
    if (UI::Button(Icons::Undo + " Release all##allsync")) {
        for (uint i = 0; i < members.Length; i++) TimeCtl_Release(members[i]);
    }
    AddSimpleTooltip("Give every clock back to the game");
    UI::EndDisabled();
    if (CamTarget_WhyNotReady().Length == 0) {
        UI::SameLine();
        if (UI::Button(Icons::VideoCamera + " Reset camera##pb")) CamTarget_ResetToLocal();
        AddSimpleTooltip("Point the camera back at your car if it is still following a ghost");
    }
    UI::SameLine();
    UI::AlignTextToFramePadding();
    UI::Text("\\$888" + members.Length + " started");

    UI::Separator();
    if (g_ghosts.Length == 0 && g_engineGhosts.Length == 0) {
        UI::TextDisabled("(no ghosts - use the Load tab)");
        return;
    }
    if (!UI::BeginTable("g2-playback", 4, UI::TableFlags::SizingStretchProp | UI::TableFlags::RowBg)) return;
    UI::TableSetupColumn("Controls", UI::TableColumnFlags::WidthFixed, 212);
    UI::TableSetupColumn("Ghost");
    UI::TableSetupColumn("Time", UI::TableColumnFlags::WidthFixed, 136);
    UI::TableSetupColumn("State", UI::TableColumnFlags::WidthFixed, 60);
    UI::TableHeadersRow();
    DrawPlaybackRows(Ghosts_ViewerRows(), "pb");
    UI::EndTable();
}

// Right-align text inside the current table cell.
void CellTextRight(const string &in text) {
#if !TURBO
    float w = UI::MeasureString(text).x;
    float avail = UI::GetContentRegionAvail().x;
    if (avail > w) UI::SetCursorPosX(UI::GetCursorPos().x + avail - w);
    UI::AlignTextToFramePadding();
#endif
    UI::Text(text);
}

void DrawPlaybackRows(array<PluginGhost@>@ list, const string &in idPrefix) {
    bool locked = Lock_Enabled();
    for (uint i = 0; i < list.Length; i++) {
        auto pg = list[i];
        if (!pg.engine && pg.instId == 0) continue;
        UI::PushID(idPrefix + i);
        int t = TimeCtl_GhostTime(pg);
        UI::TableNextRow();

        UI::TableNextColumn();
        bool isSpec = g_specActive && g_specInstId != 0 && g_specInstId == pg.instId;
        bool queued = g_specQueued is pg;
        bool canQueue = pg.inRace && !Race_RunStarted() && S_CameraHook;
        string specWhy = CamTarget_WhyNotReady();
        UI::BeginDisabled(pg.instId == 0 || (!queued && !canQueue
            && (specWhy.Length > 0 || (!isSpec && !CamTarget_GhostHasVis(pg)))));
        if (UI::Button((isSpec ? "\\$8f8" + Icons::Eye : queued ? "\\$fc4" + Icons::Eye : Icons::EyeSlash) + "##spec")) {
            if (isSpec) Spectate_Stop();
            else if (queued) @g_specQueued = null;
            else Spectate_Start(pg.instId);
        }
        UI::EndDisabled();
        AddSimpleTooltip(isSpec ? "Stop spectating" : queued ? "Cancel queued follow"
                         : canQueue ? "Follow automatically when the run starts"
                         : specWhy.Length > 0 ? specWhy
                         : CamTarget_GhostHasVis(pg) ? "Spectate this ghost" : "No playback right now (seek it back or restart)");
        UI::SameLine();
        UI::BeginDisabled(t < 0);
        bool scrubOpen = g_scrubGhost is pg;
        if (UI::Button((scrubOpen ? "\\$8f8" : "") + Icons::Sliders + "##scrub")) {
            if (scrubOpen) Scrubber_Close(); else Scrubber_Open(pg);
        }
        AddSimpleTooltip(scrubOpen ? "Close the scrubber" : "Open the scrubber (seek / step / speed)");
        UI::SameLine();
        if (UI::Button(pg.paused ? Icons::Play + "##pp" : Icons::Pause + "##pp")) Ctl_SetPaused(pg, !pg.paused);
        AddSimpleTooltip(pg.paused ? "Resume" : "Pause");
        UI::SameLine();
        if (UI::Button(SpeedLabel(pg.speed) + "##spd", vec2(46, 0))) Ctl_SetSpeed(pg, NextSpeed(pg.speed));
        if (UI::IsItemHovered()) {
            AddSimpleTooltip("Playback speed (click = faster, right click = slower)");
            if (UI::IsMouseClicked(UI::MouseButton::Right)) Ctl_SetSpeed(pg, PrevSpeed(pg.speed));
        }
        UI::SameLine();
        UI::BeginDisabled(!pg.Controlled());
        if (UI::Button(Icons::Undo + "##sync")) Ctl_Release(pg);
        AddSimpleTooltip("Give the clock back to the game");
        UI::EndDisabled();
        UI::EndDisabled();

        UI::TableNextColumn();
        UI::AlignTextToFramePadding();
        UI::Text(pg.DisplayName());
        if (pg.engine) { UI::SameLine(); UI::Text("\\$888engine"); }

        UI::TableNextColumn();
        CellTextRight(t < 0 ? "\\$888not started" : FormatTime(uint(t)) + " \\$888/ " + FormatTime(pg.raceTime));

        UI::TableNextColumn();
        string state = (isSpec ? "\\$8f8" + Icons::Eye + " " : "") + (pg.Controlled() ? "\\$8f8" + Icons::Clock + " " : "") + (locked && t >= 0 ? "\\$aaa" + Icons::Lock : "");
        if (state.Length > 0) {
            CellTextRight(state);
            AddSimpleTooltip((isSpec ? "Spectating\n" : "") + (pg.Controlled() ? "Clock owned by slopReplay++\n" : "") + (locked && t >= 0 ? "In the lock group" : ""));
        }
        UI::PopID();
    }
}

string SuggestedSaveName(PluginGhost@ pg) {
    string nick = Text::StripFormatCodes(pg.nickname);
    nick = nick.Replace("/", "_").Replace("\\", "_").Replace(":", "_");
    if (nick.Length == 0) nick = "ghost";
    return "slopReplay++_" + nick + "_" + pg.raceTime + ".Replay.Gbx";
}

void DrawEngineGhosts() {
    UI::SeparatorText("Engine ghosts");
    auto pg = cast<CGameCtnPlayground>(App().CurrentPlayground);
    if (pg is null) {
        UI::TextDisabled("(no CGameCtnPlayground)");
        return;
    }
    UI::Text("PlayerBestGhost: " + (pg.PlayerBestGhost is null ? "\\$888null" : FormatTime(pg.PlayerBestGhost.RaceTime) + "  " + string(pg.PlayerBestGhost.GhostNickname)));
    UI::Text("PlayerRecordedGhost: " + (pg.PlayerRecordedGhost is null ? "\\$888null" : FormatTime(pg.PlayerRecordedGhost.RaceTime) + "  " + string(pg.PlayerRecordedGhost.GhostNickname)));
    auto race = CurrentRace();
    if (race !is null) {
        bool vis = race.IsBestRaceGhostVisible;
        if (UI::Checkbox("IsBestRaceGhostVisible", vis)) race.IsBestRaceGhostVisible = vis;
    }
    auto rules = CurrentRules();
    if (rules !is null) {
        bool gold = rules.MedalGhost_ShowGold;
        if (UI::Checkbox("MedalGhost_ShowGold", gold)) rules.MedalGhost_ShowGold = gold;
        UI::SameLine();
        bool silver = rules.MedalGhost_ShowSilver;
        if (UI::Checkbox("Silver", silver)) rules.MedalGhost_ShowSilver = silver;
        UI::SameLine();
        bool bronze = rules.MedalGhost_ShowBronze;
        if (UI::Checkbox("Bronze", bronze)) rules.MedalGhost_ShowBronze = bronze;
    }
}

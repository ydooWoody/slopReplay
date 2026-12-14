void DrawLoadTab() {
    auto rules = CurrentRules();
    if (rules is null) UI::TextWrapped("Open a solo map to load ghosts.");
    else if (!Race_CanAddGhosts()) UI::TextWrapped("\\$fc4This game mode may block loading ghosts.");
    if (g_busy) UI::TextDisabled("Loading ghost...");
    else if (g_status.Length > 0) UI::TextWrapped(g_status);

    UI::BeginTabBar("g2-replay-sources");
    if (UI::BeginTabItem("Leaderboard", TabFlags("load"))) {
        DrawReplayLeaderboard(rules);
        UI::EndTabItem();
    }
    if (UI::BeginTabItem("Saved replays", TabFlags("saved"))) {
        DrawSavedReplaysTab();
        UI::EndTabItem();
    }
#if MP4 || TURBO
    if (UI::BeginTabItem("ManiaExchange", TabFlags("mx"))) {
        DrawManiaExchangeTab();
        UI::EndTabItem();
    }
#endif
    if (UI::BeginTabItem("Medal ghosts", TabFlags("medals"))) {
        DrawMedalGhosts(rules);
        UI::EndTabItem();
    }
    UI::EndTabBar();
}

void DrawReplayLeaderboard(CTrackManiaRaceRules@ rules) {
    UI::BeginDisabled(rules is null || g_busy);
    if (UI::Button(Icons::Download + " Load my PB")) Load_PersonalBest();
    UI::EndDisabled();
#if MP4
    AddSimpleTooltip(g_lbVehicleContext.Length > 0 ? "Load your PB for " + g_lbVehicleContext : "Load your personal best ghost.");
#else
    AddSimpleTooltip("Load your personal best ghost.");
#endif
    UI::Separator();
    DrawLeaderboardSection(rules);
}

void DrawMedalGhosts(CTrackManiaRaceRules@ rules) {
    UI::BeginDisabled(rules is null || g_busy);
    if (UI::Button("Bronze")) Load_Medal(1);
    UI::SameLine();
    if (UI::Button("Silver")) Load_Medal(2);
    UI::SameLine();
    if (UI::Button("Gold")) Load_Medal(3);
    UI::SameLine();
#if TURBO
    if (UI::Button("RTM")) Load_Medal(4);
    AddSimpleTooltip("Load the Regular Trackmaster ghost.");
    UI::SameLine();
    DrawStmReplayButton();
#else
    if (UI::Button(Icons::Trophy + " Author")) Load_Medal(4);
#endif
    UI::EndDisabled();
}

void DrawReplayFileBrowser() {
    if (!g_browseInit) Browse_Refresh();
    else Browse_RefreshFileInfoIfStale();

    if (UI::Button(Icons::Refresh + "##refresh")) Browse_Refresh();
    UI::SameLine();
    UI::BeginDisabled(ParentDir(g_browseDir).Length == 0);
    if (UI::Button(Icons::LevelUp + " Up")) Browse_Goto(ParentDir(g_browseDir));
    UI::EndDisabled();
    UI::SameLine();
    if (UI::Button(Icons::Home + " Replays")) Browse_Goto(DefaultReplaysFolder());
    AddSimpleTooltip(ReplaysFolderHint);
    UI::SameLine();
    UI::SetNextItemWidth(UI::GetContentRegionAvail().x);
    bool changed = false;
    string typed = UI::InputText("##g2-dir", g_browseDir, changed, UI::InputTextFlags::EnterReturnsTrue);
    if (changed) Browse_Goto(typed);

    if (!UI::BeginChild("g2-browse", vec2(0, 240))) {
        UI::EndChild();
        return;
    }
    for (uint i = 0; i < g_browseDirs.Length; i++) {
        string dirName = i < g_browseDirNames.Length ? g_browseDirNames[i] : BaseName(g_browseDirs[i]);
        if (UI::Selectable(Icons::FolderOpen + " " + dirName + "##d" + i, false)) {
            Browse_Goto(g_browseDirs[i]);
            break;
        }
    }
    UI::BeginDisabled(CurrentRules() is null || g_busy);
    // Only the rows on screen are drawn. A replays folder runs to a few hundred entries (187 in Autosaves
    // here) and this callback runs at frame rate, so drawing every row cost about a millisecond a frame for
    // rows nobody could see.
    UI::ListClipper clip(g_browseFiles.Length);
    while (clip.Step()) {
        for (int r = clip.DisplayStart; r < clip.DisplayEnd; r++) {
            uint i = uint(r);
            // A replay the game's index says belongs to another map: it would drive a line that does not fit
            // this track, so it is refused (unless the setting allows it) and says so here rather than at
            // the click. The metadata arrays are rebuilt with the listing, but stay defensive about lengths.
            bool foreign = i < g_browseFileForeign.Length && g_browseFileForeign[i];
            string who = i < g_browseFileWho.Length ? g_browseFileWho[i] : "";
            UI::PushID("f" + i);
            UI::BeginDisabled(foreign && !S_AllowOtherMapGhosts);
            if (UI::Button(Icons::PlusCircle + "##load")) Load_ReplayFile(g_browseFiles[i]);
            UI::EndDisabled();
            // Built only when the row is actually hovered: AddSimpleTooltip returns immediately if it is
            // not, but AngelScript still evaluates the argument, so the concatenation happened for every
            // drawn row every frame and was thrown away.
            if (UI::IsItemHovered()) {
                AddSimpleTooltip(foreign
                    ? "Driven on a different map. Loading -> \"Allow ghosts from other maps\" to load it anyway."
                    : "DataFileMgr.Replay_Load(" + g_browseFiles[i] + ")");
            }
            UI::SameLine();
            UI::AlignTextToFramePadding();
            UI::Text((foreign ? "\\$888" : "") + (i < g_browseFileNames.Length ? g_browseFileNames[i] : BaseName(g_browseFiles[i])));
            if (who.Length > 0 || foreign) {
                UI::SameLine();
                UI::Text("\\$888" + who + (foreign ? "  \\$fc4[another map]" : ""));
            }
            UI::PopID();
        }
    }
    UI::EndDisabled();
    if (g_browseDirs.Length == 0 && g_browseFiles.Length == 0) UI::TextDisabled("(nothing here)");
    UI::EndChild();
}

// Leaderboard records -> ghost download -> RaceGhost_Add (flow credited to FortTM, see Leaderboard.as).
void DrawLeaderboardSection(CTrackManiaRaceRules@ rules) {
    // First draws for this map: fetch its board by itself (the cache was dropped on the map change).
    if (rules !is null && CurrentMapUid().Length > 0 && Lb_WantAutoFetch()) Lb_Fetch(0);
    UI::AlignTextToFramePadding();
    UI::Text(LbIsZoned ? Lb_Zone() : "Friends");
    UI::SameLine();
    UI::BeginDisabled(rules is null || g_lbBusy || g_busy);
    if (UI::Button(Icons::Globe + " Fetch")) Lb_Fetch(0);
    AddSimpleTooltip(LbIsZoned ? "Fetch records for this map and campaign" : "Fetch records for this map");
    // Turbo's board is a single local table: paging controls there would only ever refetch the same rows.
    if (LbIsZoned) {
        UI::SameLine();
        uint count = Lb_PageSizeAt(g_lbOffset);
        UI::BeginDisabled(g_lbOffset == 0 || g_lbEntries.Length == 0);
        if (UI::Button(Icons::ChevronLeft + "##lb-prev")) Lb_Fetch(Lb_PreviousPageOffset());
        UI::EndDisabled();
        UI::SameLine();
        UI::BeginDisabled(g_lbEntries.Length < count);
        if (UI::Button(Icons::ChevronRight + "##lb-next")) Lb_Fetch(g_lbOffset + count);
        UI::EndDisabled();
    }
    UI::EndDisabled();
    UI::SameLine();
    UI::Text("\\$888" + (g_lbBusy ? "fetching ..." : g_lbStatus));

#if MP4
    DrawLeaderboardVehicles(rules);
#endif
    if (g_lbFirstRankOmitted && g_lbOffset == 0)
        UI::TextDisabled("TM2's replay list starts at #2 for this board.");
    if (g_lbEntries.Length == 0) return;
    bool stale = g_lbMapUid != CurrentMapUid();
    if (stale) UI::Text("\\$fc4Fetched for another map - fetch again.");
    if (UI::BeginTable("g2-lb", 4, UI::TableFlags::SizingFixedFit | UI::TableFlags::RowBg)) {
        UI::TableSetupColumn("#", UI::TableColumnFlags::WidthFixed, 40);
        UI::TableSetupColumn("Name", UI::TableColumnFlags::WidthFixed, 200);
        UI::TableSetupColumn("Time", UI::TableColumnFlags::WidthFixed, 80);
        UI::TableSetupColumn("", UI::TableColumnFlags::WidthFixed, 40);
        UI::TableHeadersRow();
        for (uint i = 0; i < g_lbEntries.Length; i++) {
            auto e = g_lbEntries[i];
            UI::TableNextRow();
            UI::TableNextColumn(); UI::AlignTextToFramePadding(); UI::Text("" + e.rank);
            UI::TableNextColumn(); UI::Text(e.name.Length > 0 ? e.name : e.login);
            if (e.login.Length > 0) AddSimpleTooltip("Account: " + e.login);
            UI::TableNextColumn(); UI::Text(FormatTime(e.score));
            UI::TableNextColumn();
            UI::BeginDisabled(stale || g_busy || g_lbBusy || rules is null || e.url.Length == 0);
            if (UI::Button(Icons::PlusCircle + "##lb" + i)) Lb_Load(e.rank);
            UI::EndDisabled();
            AddSimpleTooltip("Add this ghost and retrieve its recorded inputs when available");
        }
        UI::EndTable();
    }
}

#if MP4
bool g_lbUseAlternateVehicleContexts = false;
string g_lbCustomContext;

void DrawLeaderboardVehicles(CTrackManiaRaceRules@ rules) {
    string native = g_lbAutoContext;
    if (g_lbVehicleContext.Length > 0 || native.Length == 0) {
        auto app = App();
        native = app !is null && app.CurrentCampaign !is null ? app.CurrentCampaign.ScoreContext : native;
    }
    string selected = g_lbVehicleContext;
    string label = selected.Length > 0 ? selected : native.Length > 0 ? "Auto (" + native + ")" : "Auto";
    UI::BeginDisabled(rules is null || g_lbBusy || g_busy);
    UI::SetNextItemWidth(224);
    if (UI::BeginCombo("Vehicle leaderboard", label)) {
        if (UI::Selectable("Auto (current car)", selected.Length == 0)) Lb_SelectVehicle("");
        if (Lb_IsMultiVehicle(native) || UI::CollapsingHeader("Vehicle leaderboards")) {
            bool nativeUnsuffixed = LbVehicles.Find(native) >= 0;
            string suffix = nativeUnsuffixed != g_lbUseAlternateVehicleContexts ? "" : "2";
            for (uint i = 0; i < LbVehicles.Length; i++) {
                string context = LbVehicles[i] + suffix;
                if (UI::Selectable(LbVehicles[i], selected == context)) Lb_SelectVehicle(context);
                AddSimpleTooltip(context);
            }
            g_lbUseAlternateVehicleContexts = UI::Checkbox(
                nativeUnsuffixed ? "Use contexts ending in 2" : "Use unsuffixed vehicle contexts", g_lbUseAlternateVehicleContexts);
        }
        UI::SetNextItemWidth(184);
        bool submitted = false;
        g_lbCustomContext = UI::InputText("##custom-score-context", g_lbCustomContext, submitted);
        UI::SameLine();
        if (UI::Button("Use context") && g_lbCustomContext.Trim().Length > 0)
            Lb_SelectVehicle(g_lbCustomContext.Trim());
        AddSimpleTooltip("Enter a custom score context for the title pack.");
        UI::EndCombo();
    }
    UI::EndDisabled();
}
#endif


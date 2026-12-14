#if MP4 || TURBO
const uint ReviewCountdownMs = 120000;
CTrackManiaRaceRules@ reviewRules;
int reviewStart;
uint64 reviewPendingUntil;

bool CountdownReview_Active() {
    return reviewRules !is null && reviewStart > 0 && reviewRules is CurrentRules();
}

void CountdownReview_Clear() {
    @reviewRules = null;
    reviewStart = 0;
    reviewPendingUntil = 0;
}

bool CountdownReview_CanStart() {
    auto race = CurrentRace();
    if (race is null || !Race_RunStarted() || InGameMenuOpen()) return false;
#if TURBO
    return CurrentModeName() == "TMC_CampaignSolo";
#else
    auto app = App();
    return (app.Network is null || !app.Network.IsMultiInternet)
        && cast<CTrackManiaRaceNet>(race) is null
        && CurrentRules().Players.Length == 1;
#endif
}

void CountdownReview_End(bool restart, bool unloading = false) {
    auto player = LocalPlayer();
    bool ownsStart = CountdownReview_Active() && player !is null && player.IsSpawned
        && player.RaceStartTime == reviewStart;
    CountdownReview_Clear();
    if (!unloading) {
        Spectate_StopEx(false);
        for (uint i = 0; i < g_ghosts.Length; i++) TimeCtl_Release(g_ghosts[i]);
        for (uint i = 0; i < g_engineGhosts.Length; i++) TimeCtl_Release(g_engineGhosts[i]);
    }
    if (restart && ownsStart) {
        Ghosts_CancelSpawnForAdd();
        Race_SpawnLocal(S_RespawnOnAddDelayMs);
    }
}

void CountdownReview_Update() {
    if (reviewRules is null) return;
    if (reviewRules !is CurrentRules()) {
        CountdownReview_Clear();
        return;
    }
    auto player = LocalPlayer();
    int start = player is null || !player.IsSpawned ? 0 : int(player.RaceStartTime);
    int remaining = start - int(reviewRules.Now);
    if (reviewStart == 0) {
        if (remaining > 15000) reviewStart = start;
        else if (Time::Now >= reviewPendingUntil) {
            CountdownReview_Clear();
            SetStatus("The game did not start the extended countdown.");
        }
        return;
    }
    if (start != reviewStart) CountdownReview_End(false);
    else if (remaining <= 1000) CountdownReview_End(remaining > 0);
}

void CountdownReview_Draw() {
    if (reviewRules !is null) {
        if (CountdownReview_Active()) {
            int seconds = (reviewStart - int(reviewRules.Now)) / 1000;
            UI::Text("Countdown review  " + seconds + "s before GO");
            UI::SameLine();
            if (UI::Button("Start fresh run")) CountdownReview_End(true);
        } else UI::Text("Starting countdown review...");
    } else if (CountdownReview_CanStart()) {
        if (UI::Button("Freeze start for ghost review")) {
            Spectate_StopEx(false);
            auto rules = CurrentRules();
            if (Race_SpawnLocal(ReviewCountdownMs)) {
                @reviewRules = rules;
                reviewPendingUntil = Time::Now + 8000;
                Ghosts_CancelSpawnForAdd();
            }
        }
        AddSimpleTooltip("Restart with a two-minute countdown. Your car stays at spawn while you scrub and follow ghosts.");
    }
}
#endif

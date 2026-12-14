#if TURBO
const uint TurboReviewCountdownMs = 120000;
CTrackManiaRaceRules@ turboReviewRules;
int turboReviewStart;
uint64 turboReviewPendingUntil;

bool TurboReview_Active() { return turboReviewRules !is null && turboReviewStart > 0; }

void TurboReview_Clear() {
    @turboReviewRules = null;
    turboReviewStart = 0;
    turboReviewPendingUntil = 0;
}

void TurboReview_End(bool restart) {
    Spectate_StopEx(false);
    for (uint i = 0; i < g_ghosts.Length; i++) TimeCtl_Release(g_ghosts[i]);
    for (uint i = 0; i < g_engineGhosts.Length; i++) TimeCtl_Release(g_engineGhosts[i]);
    TurboReview_Clear();
    if (restart) Race_SpawnLocal(S_RespawnOnAddDelayMs);
}

void TurboReview_Update() {
    if (turboReviewRules is null) return;
    if (turboReviewRules !is CurrentRules()) {
        TurboReview_Clear();
        return;
    }
    auto player = LocalPlayer();
    int start = player is null || !player.IsSpawned ? 0 : int(player.RaceStartTime);
    int remaining = start - int(turboReviewRules.Now);
    if (!TurboReview_Active()) {
        if (remaining > 15000) turboReviewStart = start;
        else if (Time::Now >= turboReviewPendingUntil) {
            TurboReview_Clear();
            SetStatus("Turbo did not start the extended countdown.");
        }
        return;
    }
    if (start != turboReviewStart) TurboReview_End(false);
    else if (remaining <= 1000) TurboReview_End(remaining > 0);
}

void TurboReview_Draw() {
    if (turboReviewRules !is null) {
        if (TurboReview_Active()) {
            int seconds = (turboReviewStart - int(turboReviewRules.Now)) / 1000;
            UI::Text("Countdown review  " + seconds + "s before GO");
        } else UI::Text("Starting countdown review...");
        UI::SameLine();
        if (UI::Button("Start fresh run")) TurboReview_End(true);
    } else if (CurrentModeName() == "TMC_CampaignSolo" && Race_RunStarted()) {
        if (UI::Button("Freeze start for ghost review")) {
            Spectate_StopEx(false);
            auto rules = CurrentRules();
            if (Race_SpawnLocal(TurboReviewCountdownMs)) {
                @turboReviewRules = rules;
                turboReviewPendingUntil = Time::Now + 8000;
            }
        }
        AddSimpleTooltip("Restarts with a two-minute countdown. Your car stays at spawn so the map's auto-camera trigger does not fire, while you can scrub and follow ghosts.");
    }
}
#endif

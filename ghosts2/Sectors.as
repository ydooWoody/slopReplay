#if MP4 || TURBO
// The engine exposes ordered crossing times, not block IDs. Never sort,
// interpolate, or skip a missing crossing: that would shift every later pair.
class SectorReview {
    array<int> primary, reference;
    array<uint> worst;
    int lapWidth;
    bool pbFirst;

    int Gap(uint i) {
        return pbFirst ? primary[i] - reference[i] : reference[i] - primary[i];
    }

    int Loss(uint i) {
        return Gap(i) - Gap(i - 1);
    }

    bool Rank(int laps) {
        if (primary.Length < 3 || primary.Length != reference.Length || laps < 1
            || (int(primary.Length) - 1) % laps != 0) return false;
        lapWidth = (int(primary.Length) - 1) / laps;
        worst.Resize(0);
        for (uint i = 1; i < primary.Length; i++) {
            if (primary[i] <= primary[i - 1] || reference[i] <= reference[i - 1]) return false;
            int loss = Loss(i);
            if (loss <= 0) continue;
            uint rank = 0;
            // Equal losses stay in crossing order, including at the cutoff.
            while (rank < worst.Length && Loss(worst[rank]) >= loss) rank++;
            if (rank < 3) {
                worst.InsertAt(rank, i);
                if (worst.Length > 3) worst.Resize(3);
            }
        }
        return true;
    }

    string Point(uint i) {
        if (i == 0) return "Start";
        if (i + 1 == primary.Length) return "Finish";
        if (lapWidth == int(primary.Length) - 1) return "CP " + i;
        int lap = (int(i) - 1) / lapWidth + 1;
        int cp = int(i) % lapWidth;
        if (cp == 0) return "L" + lap + " end";
        return "L" + lap + " CP " + cp;
    }
}

string Sector_Title() {
#if TURBO
    return "tmturbo@nadeolabs";
#else
    auto app = App();
    if (app is null || app.ManiaPlanetScriptAPI is null || app.ManiaPlanetScriptAPI.LoadedTitle is null) return "";
    return app.ManiaPlanetScriptAPI.LoadedTitle.TitleId.ToLower();
#endif
}

int Sector_Laps() {
    auto race = CurrentRace();
    if (race !is null && race.LapCount > 1) return int(race.LapCount);
    auto map = CurrentMap();
    if (map !is null && map.TMObjective_IsLapRace && map.TMObjective_NbLaps > 1)
        return int(map.TMObjective_NbLaps);
    return 1;
}

bool Sector_Read(PluginGhost@ ghost, array<int>@ times) {
    auto result = GhostResult(ghost.ghost);
    if (result is null || ghost.raceTime == 0 || ghost.raceTime >= 0x7fffffff
        || int(result.Time) != int(ghost.raceTime)) return false;
    uint n = result.Checkpoints.Length;
    if (n == 0 || n > 4096) return false;
    times.InsertLast(0);
    for (uint i = 0; i < n; i++) times.InsertLast(int(result.Checkpoints[i]));
    // Some results already include the finish as their final crossing.
    if (times[n] != int(ghost.raceTime)) times.InsertLast(int(ghost.raceTime));
    return true;
}

void Sector_File(PluginGhost@ ghost, SavedReplay@ header) {
    ghost.sectorMap = header.mapUid;
    ghost.sectorTitle = header.recordedTitle;
}

string Sector_Check(PluginGhost@ ghost, PluginGhost@ other, SectorReview@ review) {
    if (!ghost.sectorPB && !other.sectorPB) return "Use Watch my PB or select your PB for sector losses.";
    if (ghost.sectorPB && other.sectorPB) return "Select one PB and one comparison ghost.";
    if (ghost.sectorMap.Length == 0 || ghost.sectorMap != other.sectorMap || ghost.sectorMap != CurrentMapUid())
        return "Sector review needs two ghosts verified on this map.";
    if (ghost.sectorTitle.Length == 0 || ghost.sectorTitle != other.sectorTitle || ghost.sectorTitle != Sector_Title())
        return "Sector review needs matching titles.";
#if TURBO
    if (!TurboPlaybackReadyForControl()) return "Wait for Turbo playback to start.";
#endif
    if (!Lock_IsMember(ghost) || !Lock_IsMember(other) || g_scrubDragging)
        return "Wait for both ghosts to be ready.";
    if (!Sector_Read(ghost, review.primary) || !Sector_Read(other, review.reference))
        return "Complete checkpoint records needed for sector review.";
    review.pbFirst = ghost.sectorPB;
    if (!review.Rank(Sector_Laps())) return "Checkpoint order or lap counts do not align.";
    string car = DrivingHud_GhostModel(ghost, ghost.standaloneInputRun).ToLower();
    string rival = DrivingHud_GhostModel(other, other.standaloneInputRun).ToLower();
#if MP4
    if (car.Length == 0 || rival.Length == 0) return "Waiting for vehicle identity.";
#endif
    // Turbo has a fixed vehicle for each map. Still reject conflicting metadata.
    if (car.Length > 0 && rival.Length > 0 && car != rival) return "Sector review needs matching vehicles.";
    return "";
}

string Sector_Delta(int value) {
    if (value == 0) return "0.000";
    return (value < 0 ? "-" : "+") + FormatTime(uint(Math::Abs(value)));
}

void Sector_Play(PluginGhost@ ghost, int start) {
    if (TimeCtl_Own(ghost) is null) return;
    // Preserve A/B and bookmarks. Only stop repetition so it cannot snap back.
    analysisLoopEnabled = false;
    Ctl_Seek(ghost, uint(Math::Max(0, start - 1000)));
    Ctl_SetSpeed(ghost, 0.5f);
    Ctl_SetPaused(ghost, false);
    UI::CloseCurrentPopup();
}

void Sector_Draw(PluginGhost@ ghost, SectorReview@ review) {
    UI::Separator();
    UI::Text("Top PB losses   |   " + (Lock_Enabled() ? "Linked" : "Solo") + "   |   0.5x");
    if (review.worst.Length == 0) UI::TextDisabled("No time lost in any sector.");
    for (uint k = 0; k < review.worst.Length; k++) {
        uint i = review.worst[k];
        string route = review.Point(i - 1) + " > " + review.Point(i);
        if (UI::Button(route + "##loss" + i)) Sector_Play(ghost, review.primary[i - 1]);
        AddSimpleTooltip("Play the watched ghost from 1 s before the sector. Linked uses the same clock for all ghosts.");
        UI::SameLine();
        UI::Text("Sector " + Sector_Delta(review.Loss(i)) + "   Cumulative " + Sector_Delta(review.Gap(i)));
    }
    UI::TextDisabled(review.pbFirst ? "PB minus reference. Positive means time lost." : "Reference PB minus watched ghost. Positive means time lost.");
    UI::Separator();
}
#endif

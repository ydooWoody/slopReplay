#if MP4 || TURBO
void DrawSteeringWing(UI::DrawList@ draw, const vec2 &in inner, float reach, float amount) {
    vec2 top = inner - vec2(0, 27);
    vec2 bottom = inner + vec2(0, 27);
    vec2 tip = inner + vec2(reach, 0);
    draw.AddQuadFilled(top, bottom, tip, vec4(0.08f, 0.13f, 0.21f, 0.94f));
    if (amount > 0) {
        vec2 fillTop = Math::Lerp(top, tip, amount);
        vec2 fillBottom = Math::Lerp(bottom, tip, amount);
        draw.AddQuadFilled(top, fillTop, fillBottom, bottom, vec4(0.32f, 0.66f, 1, 1));
    }
    draw.AddTriangle(top, bottom, tip, vec4(0.78f, 0.86f, 0.97f, 1), 2);
}

void DrawPedalTile(UI::DrawList@ draw, const vec2 &in pos, float width, const string &in label,
    float amount, const vec4 &in accent) {
    draw.AddRectFilled(vec4(pos.x, pos.y, width, 34), vec4(0.08f, 0.13f, 0.21f, 0.94f), 5);
    draw.AddRectFilled(vec4(pos.x + 2, pos.y + 24, (width - 4) * amount, 7), accent, 3);
    draw.AddRect(vec4(pos.x, pos.y, width, 34), vec4(0.78f, 0.86f, 0.97f, 1), 5);
    draw.AddText(pos + vec2(7, 5), vec4(1, 1, 1, 1), label + " " + int(amount * 100 + 0.5f) + "%");
}

void DrawGhostInputPanel(float steering, float throttle, float brake) {
    steering = Math::Clamp(steering, -1.0f, 1.0f);
    throttle = Math::Clamp(throttle, 0.0f, 1.0f);
    brake = Math::Clamp(brake, 0.0f, 1.0f);
    int steerPercent = int(Math::Abs(steering) * 100.0f + 0.5f);
    string direction = steerPercent == 0 ? "Centered" : (steering < 0 ? "Left " : "Right ") + steerPercent + "%";
    vec2 pos = UI::GetCursorScreenPos();
    float width = UI::GetContentRegionAvail().x;
    if (width < 246) {
        UI::Text(direction + "   Throttle " + int(throttle * 100.0f + 0.5f)
            + "%   Brake " + int(brake * 100.0f + 0.5f) + "%");
        return;
    }

    const float pedalWidth = 112;
    float center = pos.x + width * 0.5f;
    float reach = Math::Min(124.0f, (width - pedalWidth) * 0.5f - 12.0f);
    UI::Dummy(vec2(width, 97));
    auto draw = UI::GetWindowDrawList();
    DrawSteeringWing(draw, vec2(center - 64, pos.y + 36), -reach, Math::Max(0.0f, -steering));
    DrawSteeringWing(draw, vec2(center + 64, pos.y + 36), reach, Math::Max(0.0f, steering));
    DrawPedalTile(draw, vec2(center - pedalWidth * 0.5f, pos.y), pedalWidth, "Throttle", throttle, vec4(0.27f, 0.85f, 0.55f, 1));
    DrawPedalTile(draw, vec2(center - pedalWidth * 0.5f, pos.y + 39), pedalWidth, "Brake", brake, vec4(1, 0.42f, 0.36f, 1));
    draw.AddText(vec2(center - 29, pos.y + 78), vec4(1, 1, 1, 1), direction, null, 17);
}

int RecordedInputTime(PluginGhost@ ghost) {
    if (ghost is g_scrubGhost && g_scrubDragging && g_scrubDragValue >= 0) return g_scrubDragValue;
    if (ghost.paused && ghost.Controlled()) return TimeCtl_GhostTime(ghost);
    return TimeCtl_EngineGhostTime(ghost);
}

void DrawRpmStrip(float rpm) {
    if (!(rpm >= 100 && rpm <= 30000)) return;
    float scale = Math::Max(12000.0f, Math::Ceil(rpm / 4000.0f) * 4000.0f);
    const uint segments = 24;
    float width = Math::Min(UI::GetContentRegionAvail().x, 300.0f);
    vec2 pos = UI::GetCursorScreenPos();
    float step = width / float(segments);
    UI::Dummy(vec2(width, 9));
    auto draw = UI::GetWindowDrawList();
    for (uint i = 0; i < segments; i++) {
        bool lit = float(i + 1) * scale / float(segments) <= rpm;
        draw.AddRectFilled(vec4(pos.x + i * step, pos.y, Math::Max(1.0f, step - 2.0f), 8),
            lit ? vec4(0.99f, 0.74f, 0.25f, 1) : vec4(0.20f, 0.26f, 0.35f, 1), 2);
    }
}

#if TURBO
// Turbo's ghost render state does not populate the local player's input fields.
PluginGhost@ turboSpeedGhost;
vec3 turboSpeedPosition;
int turboSpeedTime = -1;
float turboSpeedKmh = -1.0f;

string TurboGhostSpeed(PluginGhost@ ghost) {
    int timeMs = TimeCtl_EngineGhostTime(ghost);
    vec3 position;
    if (timeMs < 0 || !CamTarget_GhostHasVis(ghost) || !TimeCtl_GhostPos(ghost, position)) {
        turboSpeedTime = -1;
        turboSpeedKmh = -1.0f;
        return "Estimated speed unavailable";
    }

    int elapsed = timeMs - turboSpeedTime;
    if (ghost !is turboSpeedGhost || turboSpeedTime < 0 || elapsed < 0
        || elapsed > 200 || g_scrubDragging) {
        @turboSpeedGhost = ghost;
        turboSpeedPosition = position;
        turboSpeedTime = timeMs;
        turboSpeedKmh = -1.0f;
    } else if (elapsed >= 100) {
        float distance = (position - turboSpeedPosition).Length();
        float speed = distance * 3600.0f / float(elapsed);
        turboSpeedKmh = speed > 0.0f && speed <= 2000.0f ? speed : -1.0f;
        turboSpeedPosition = position;
        turboSpeedTime = timeMs;
    }

    return turboSpeedKmh < 0.0f ? "Estimated speed unavailable" : Text::Format("%.0f km/h (estimated)", turboSpeedKmh);
}

void DrawGhostInputs(PluginGhost@ scrubGhost) {
    if (!S_ShowGhostInputs) return;
    auto ghost = scrubGhost;
    if (ghost is null) return;
    int timeMs = RecordedInputTime(ghost);
    auto run = timeMs >= 0 && uint(timeMs) <= ghost.raceTime ? FindRecordedInputRun(ghost) : null;
    auto sample = run !is null && run.HasKey("vehicle") ? RecordedEntryAt(run["vehicle"], timeMs) : null;
    if (sample !is null && timeMs - int(sample["timeMs"]) <= 250) {
        float rpm = float(sample["rpm"]);
        UI::Text(Text::Format("%.0f km/h", float(sample["speed"])) + Text::Format("     %.0f rpm", rpm) + "     Replay samples");
        DrawRpmStrip(rpm);
    } else {
        UI::Text(TurboGhostSpeed(ghost));
    }
    if (run is null) UI::TextDisabled("Recorded inputs unavailable for this ghost");
    else DrawRecordedInputRun(ghost, run, timeMs);
}
#else
// Vehicle input and telemetry fields used by Openplanet's bundled VehicleState.
const uint64 O_GhostVis_Steering = 0x4C0;
const uint64 O_GhostVis_Throttle = 0x4C4;
const uint64 O_GhostVis_Brake = 0x4CC;
const uint64 O_GhostVis_WorldVelocity = 0x510;
const uint64 O_GhostVis_Rpm = 0x5E8;
const uint64 O_GhostVis_Gear = 0x5F4;

uint64 FindGhostVehicle(PluginGhost@ ghost) {
    if (!TimeCtl_HookInstalled()) return 0;
    GhostSlot slot;
    if (!TimeCtl_Resolve(ghost, slot) || !slot.started || slot.rec == 0
        || !CamTarget_GhostHasVis(ghost)) return 0;
    return SafePtr(slot.rec + O_Rec_Vis);
}

bool ReadGhostInputs(uint64 vis, float &out steer, float &out throttle, float &out brake) {
    try {
        steer = Dev::SafeReadFloat(vis + O_GhostVis_Steering);
        throttle = Dev::SafeReadFloat(vis + O_GhostVis_Throttle);
        uint braking = Dev::SafeReadUInt32(vis + O_GhostVis_Brake);
        brake = float(braking);
        // Reject unexpected data, including NaNs, instead of drawing misleading input.
        return steer >= -1.01f && steer <= 1.01f
            && throttle >= -0.01f && throttle <= 1.01f && braking <= 1;
    } catch {
        return false;
    }
}

string GhostTelemetryLabel(uint64 vis, float &out rpm) {
    try {
        vec3 velocity(
            Dev::SafeReadFloat(vis + O_GhostVis_WorldVelocity),
            Dev::SafeReadFloat(vis + O_GhostVis_WorldVelocity + 4),
            Dev::SafeReadFloat(vis + O_GhostVis_WorldVelocity + 8));
        float kmh = velocity.Length() * 3.6f;
        if (!(kmh >= 0.0f && kmh <= 2000.0f)) return "Speed unavailable";

        string label = Text::Format("%.0f km/h", kmh);
        uint gear = Dev::SafeReadUInt32(vis + O_GhostVis_Gear);
        rpm = Dev::SafeReadFloat(vis + O_GhostVis_Rpm);
        if (gear > 0 && gear <= 8) label += "     Gear " + gear;
        if (rpm >= 100.0f && rpm <= 30000.0f) label += Text::Format("     %.0f rpm", rpm);
        return label;
    } catch {
        return "Speed unavailable";
    }
}

// Estimate from playback samples. The TMX investigation used recorded input events.
PluginGhost@ spikeGhost;
int spikeFirstTime = -1;
int spikeLastTime = -1;
float spikeLastSteer = 0;
int spikeDirection = 0;
array<int> spikeTimes;

int SampleSteeringSpikes(PluginGhost@ ghost, int timeMs, float steer) {
    if (ghost !is spikeGhost || timeMs < spikeLastTime || timeMs - spikeLastTime > 25
        || timeMs < 0 || g_scrubDragging || spikeFirstTime < 0) {
        @spikeGhost = ghost;
        spikeFirstTime = timeMs;
        spikeLastTime = timeMs;
        spikeLastSteer = steer;
        spikeDirection = 0;
        spikeTimes.Resize(0);
        return -1;
    }

    if (timeMs > spikeLastTime) {
        float delta = steer - spikeLastSteer;
        // 2000 units in the investigation's [-65536, 65536] scale.
        if (Math::Abs(delta) >= 2000.0f / 65536.0f) {
            int direction = delta > 0.0f ? 1 : -1;
            if (spikeDirection != 0 && spikeDirection != direction) spikeTimes.InsertLast(timeMs);
            spikeDirection = direction;
        }
        spikeLastTime = timeMs;
        spikeLastSteer = steer;
        while (spikeTimes.Length > 0 && spikeTimes[0] <= timeMs - 1000) spikeTimes.RemoveAt(0);
    }

    return timeMs - spikeFirstTime >= 1000 ? int(spikeTimes.Length) : -1;
}


void DrawGhostInputs(PluginGhost@ scrubGhost) {
    if (!S_ShowGhostInputs) return;
    auto ghost = scrubGhost;
    if (ghost is null) return;

    uint64 vis = FindGhostVehicle(ghost);
    int timeMs = TimeCtl_EngineGhostTime(ghost);
    float rpm = 0.0f;
    string telemetry = vis == 0 ? "Speed unavailable" : GhostTelemetryLabel(vis, rpm);

    int recordedTime = RecordedInputTime(ghost);
    auto recorded = recordedTime >= 0 && uint(recordedTime) <= ghost.raceTime ? FindRecordedInputRun(ghost) : null;
    if (recorded !is null) {
        UI::Text(telemetry);
        DrawRpmStrip(rpm);
        DrawRecordedInputRun(ghost, recorded, recordedTime);
        return;
    }

    float steer, throttle, brake;
    if (vis == 0 || !ReadGhostInputs(vis, steer, throttle, brake)) {
        UI::Text(telemetry);
        UI::TextDisabled("Ghost inputs unavailable");
        return;
    }

    if (S_ShowSteeringSpikes) {
        int rate = SampleSteeringSpikes(ghost, timeMs, steer);
        telemetry += rate < 0 ? "     Sampled spikes/s: --" : "     Sampled spikes/s: " + rate;
    }
    UI::Text(telemetry + "     Live vehicle inputs");
    DrawRpmStrip(rpm);
    DrawGhostInputPanel(steer, throttle, brake);
}
#endif
#endif

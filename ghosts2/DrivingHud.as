#if MP4 || TURBO
class DrivingHudSample {
    float steer, throttle, brake;
    float speed = -1, rpm;
    uint gear;
    int spikes = -1;
    bool hasInputs;
    string source;
}

bool DrivingHud_ReadLocal(DrivingHudSample@ hud) {
#if DEPENDENCY_VEHICLESTATE
    auto vis = VehicleState::ViewingPlayerState();
    if (vis is null) return false;
    hud.steer = vis.InputSteer;
    hud.throttle = vis.InputGasPedal;
    hud.brake = vis.InputIsBraking ? 1.0f : vis.InputBrakePedal;
    hud.speed = vis.WorldVel.Length() * 3.6f;
    hud.rpm = VehicleState::GetRPM(vis);
    hud.gear = vis.CurGear;
    hud.hasInputs = true;
    hud.source = "Driving";
    return true;
#else
    return false;
#endif
}

void DrivingHud_ReadGhost(PluginGhost@ ghost, DrivingHudSample@ hud) {
    int time = RecordedInputTime(ghost);
    auto run = time >= 0 && uint(time) <= ghost.raceTime ? FindRecordedInputRun(ghost) : null;
    if (run !is null) {
        auto input = RecordedSampleAt(run, time);
        if (input !is null) {
            hud.steer = RecordedSteering(run, input);
            hud.throttle = float(input["throttle"]);
            hud.brake = float(input["brake"]);
        }
        hud.hasInputs = true;
        hud.source = "Recorded inputs";
        uint second = uint(time) / 1000;
        if (second < run["spikes"].Length) hud.spikes = int(run["spikes"][second]);
        auto vehicle = run.HasKey("vehicle") ? RecordedEntryAt(run["vehicle"], time) : null;
        if (vehicle !is null && time - int(vehicle["timeMs"]) <= 250) {
            hud.speed = float(vehicle["speed"]);
            hud.rpm = float(vehicle["rpm"]);
        }
    }
#if TURBO
    if (hud.speed < 0) hud.speed = TurboGhostSpeed(ghost);
#else
    uint64 vis = FindGhostVehicle(ghost);
    if (vis != 0) {
        try {
            if (hud.speed < 0) {
                uint64 velocity = vis + O_GhostVis_WorldVelocity;
                hud.speed = vec3(Dev::SafeReadFloat(velocity), Dev::SafeReadFloat(velocity + 4),
                    Dev::SafeReadFloat(velocity + 8)).Length() * 3.6f;
            }
            if (hud.rpm < 100) hud.rpm = Dev::SafeReadFloat(vis + O_GhostVis_Rpm);
            hud.gear = Dev::SafeReadUInt32(vis + O_GhostVis_Gear);
        } catch {}
        if (!hud.hasInputs && ReadGhostInputs(vis, hud.steer, hud.throttle, hud.brake)) {
            hud.hasInputs = true;
            hud.source = "Ghost vehicle samples";
            if (S_ShowSteeringSpikes) hud.spikes = SampleSteeringSpikes(ghost, time, hud.steer);
        }
    }
#endif
    if (!hud.hasInputs) hud.source = "Ghost inputs unavailable";
}

const vec4 HudPanel(0.035f, 0.055f, 0.086f, 0.85f);
const vec4 HudOutline(0.74f, 0.82f, 0.93f, 0.82f);
const vec4 HudText(0.97f, 0.98f, 1.0f, 1.0f);
const vec4 HudMuted(0.68f, 0.76f, 0.85f, 1.0f);
const vec4 HudSteering(0.39f, 0.77f, 1.0f, 1.0f);
const vec4 HudGas(0.38f, 0.88f, 0.69f, 1.0f);
const vec4 HudBrake(1.0f, 0.36f, 0.46f, 1.0f);

void DrivingHud_DrawAxis(UI::DrawList@ draw, const vec2 &in base, float reach, float amount) {
    vec2 top = base - vec2(0, 24), bottom = base + vec2(0, 24);
    vec2 tip = base + vec2(reach, 0);
    draw.AddQuadFilled(top, bottom, tip, tip, HudPanel);
    if (amount > 0) {
        draw.AddQuadFilled(top, Math::Lerp(top, tip, amount), Math::Lerp(bottom, tip, amount), bottom, HudSteering);
    }
    draw.AddTriangle(top, bottom, tip, HudOutline, 2.0f);
}

void DrivingHud_DrawPedal(UI::DrawList@ draw, const vec2 &in pos, const string &in arrow, float amount, const vec4 &in color) {
    draw.AddRectFilled(vec4(pos.x, pos.y, 35, 54), HudPanel, 7);
    if (amount > 0) draw.AddRectFilled(vec4(pos.x + 3, pos.y + 51 - amount * 48, 29, amount * 48), color, 4);
    draw.AddRect(vec4(pos.x, pos.y, 35, 54), HudOutline, 7);
    draw.AddText(pos + vec2(10, 16), HudText, arrow, null, 21);
}

void DrivingHud_Draw(DrivingHudSample@ hud) {
    vec2 pos = UI::GetCursorScreenPos();
    auto draw = UI::GetWindowDrawList();
    UI::Dummy(vec2(284, 130));
    draw.AddRectFilled(vec4(pos.x, pos.y, 284, 130), HudPanel, 11);
    string source = hud.source;
    if (hud.spikes >= 0) source += "  /  " + hud.spikes + " spikes/s";
    draw.AddText(pos + vec2(12, 8), HudMuted, source);

    string speed = hud.speed >= 0 && hud.speed <= 2000 ? Text::Format("%.0f", hud.speed) : "--";
    draw.AddText(pos + vec2(12, 26), HudText, speed, null, 28);
    draw.AddText(pos + vec2(71, 36), HudMuted, "km/h");
    if (hud.gear > 0 && hud.gear <= 12) draw.AddText(pos + vec2(120, 29), HudText, "G" + hud.gear, null, 20);
    if (hud.rpm >= 100 && hud.rpm <= 30000) {
        draw.AddText(pos + vec2(193, 31), HudMuted, Text::Format("%.0f rpm", hud.rpm));
        float fraction = Math::Clamp(hud.rpm / 12000.0f, 0.0f, 1.0f);
        for (uint i = 0; i < 26; i++) {
            vec4 fill = float(i + 1) / 26.0f > fraction ? vec4(0.23f, 0.29f, 0.37f, 0.80f)
                : (i >= 22 ? HudBrake : (i >= 15 ? HudGas : vec4(1, 0.72f, 0.31f, 1)));
            draw.AddRectFilled(vec4(pos.x + 12 + i * 10, pos.y + 61, 8, 5), fill, 2);
        }
    }
    if (!hud.hasInputs) return;

    float steer = Math::Clamp(hud.steer, -1.0f, 1.0f);
    DrivingHud_DrawAxis(draw, pos + vec2(94, 99), -76, Math::Max(0.0f, -steer));
    DrivingHud_DrawAxis(draw, pos + vec2(190, 99), 76, Math::Max(0.0f, steer));
    DrivingHud_DrawPedal(draw, pos + vec2(104, 72), Icons::AngleUp, Math::Clamp(hud.throttle, 0.0f, 1.0f), HudGas);
    DrivingHud_DrawPedal(draw, pos + vec2(145, 72), Icons::AngleDown, Math::Clamp(hud.brake, 0.0f, 1.0f), HudBrake);
}

void DrawDrivingHud() {
    if (CurrentRace() is null || InGameMenuOpen() || !UI::IsGameUIVisible()) return;
    PluginGhost@ target;
    if (g_scrubDragging && Scrubber_GhostAlive()) @target = g_scrubGhost;
    if (target is null && g_specActive) @target = Ghosts_FindByInstId(g_specInstId);
    if (target is null && Scrubber_GhostAlive() && (g_scrubDragging || g_scrubGhost.Controlled()))
        @target = g_scrubGhost;
    DrivingHudSample hud;
    if (target !is null) {
        if (!S_ShowGhostInputs) return;
        DrivingHud_ReadGhost(target, hud);
    } else {
        if (!S_ShowDrivingHud || !DrivingHud_ReadLocal(hud)) return;
    }

    float width = float(ScreenWidth()) / UI::GetScale();
    float height = float(ScreenHeight()) / UI::GetScale();
    int x = 8 + int(S_DrivingHudX * Math::Max(0.0f, width - 320));
    int y = 8 + int(S_DrivingHudY * Math::Max(0.0f, height - 160));
    UI::SetNextWindowPos(x, y, UI::Cond::Always);
    int flags = UI::WindowFlags::AlwaysAutoResize | UI::WindowFlags::NoTitleBar | UI::WindowFlags::NoResize
        | UI::WindowFlags::NoInputs | UI::WindowFlags::NoDocking;
    UI::PushStyleColor(UI::Col::WindowBg, vec4(0, 0, 0, 0));
    UI::PushStyleColor(UI::Col::Border, vec4(0, 0, 0, 0));
    if (UI::Begin("Driving HUD##slopReplay-hud", flags)) DrivingHud_Draw(hud);
    UI::End();
    UI::PopStyleColor(2);
}
#endif

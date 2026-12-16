#if MP4 || TURBO
class DrivingHudSample {
    float steer, throttle, brake;
    float speed = -1, rpm;
    uint gear;
    vec4 wheelSlip = vec4(-1, -1, -1, -1);
    bool estimatedSlip;
    float gearConfidence = -1.0f;
    uint effects;
    int spikes = -1;
    bool spikesSampled;
    bool hasInputs;
    string source;
}

void DrivingHud_ShowReversePedal(DrivingHudSample@ hud, float frontSpeed) {
    // In reverse, the vehicle state can report the brake pedal as engine throttle.
    if (frontSpeed < -0.1f && frontSpeed > -100.0f && hud.throttle > 0.0f) {
        hud.brake = Math::Max(hud.brake, hud.throttle);
        hud.throttle = 0.0f;
    }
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
    if (S_DrivingHudWheelSlip)
        hud.wheelSlip = vec4(vis.FLSlipCoef, vis.FRSlipCoef, vis.RLSlipCoef, vis.RRSlipCoef) * 100.0f;
    DrivingHud_ShowReversePedal(hud, vis.FrontSpeed);
    if (S_DrivingHudEffects) {
#if TURBO
        auto race = CurrentRace();
        if (race !is null && race.GameTerminals.Length == 1 && race.GameTerminals[0] !is null) {
            auto car = cast<CTrackManiaPlayer>(race.GameTerminals[0].ControlledPlayer);
            if (car !is null && car.FreeWheelingDuration > 0) hud.effects |= EffectFreewheel;
        }
        // The Turbo game can report multiple boost levels in this byte.
        if (vis.m_vis !is null && Dev::GetOffsetUint8(vis.m_vis, 0x1A0) > 0) hud.effects |= EffectTurbo;
#else
        hud.effects = vis.ActiveEffects & 31;
        if (vis.TurboActive) hud.effects |= EffectTurbo;
#endif
    }
    hud.hasInputs = true;
    hud.source = "Driving";
    return true;
#else
    return false;
#endif
}

void DrivingHud_ReadGhost(PluginGhost@ ghost, DrivingHudSample@ hud) {
    hud.estimatedSlip = true;
    int time = RecordedInputTime(ghost);
    auto run = time >= 0 && uint(time) <= ghost.raceTime ? FindRecordedInputRun(ghost) : null;
    if (run !is null) {
        auto input = RecordedSampleAt(run, time);
        if (input !is null) {
            hud.steer = RecordedSteering(run, input);
            hud.throttle = float(input["throttle"]);
            hud.brake = float(input["brake"]);
            hud.hasInputs = true;
            hud.source = "Recorded inputs";
        }
        if (S_DrivingHudSpikes) hud.spikes = RecordedSpikeCount(run, time);
        auto telemetry = run.HasKey("vehicle") ? run["vehicle"] : null;
        uint vehicleIndex;
        auto vehicle = RecordedEntryAt(telemetry, time, vehicleIndex);
        if (vehicle !is null && time - int(vehicle["timeMs"]) <= 250) {
            hud.speed = float(vehicle["speed"]);
            hud.rpm = float(vehicle["rpm"]);
            if (S_DrivingHudWheelSlip) {
                if (vehicle.HasKey("wheelSlip")) {
                    uint slip = uint(vehicle["wheelSlip"]);
                    hud.wheelSlip = vec4(float(slip & 255), float((slip >> 8) & 255),
                        float((slip >> 16) & 255), float(slip >> 24));
                }
            }
            if (S_DrivingHudGear && time - int(vehicle["timeMs"]) <= 150 && vehicle.HasKey("estimatedGear")) {
                int estimate = int(vehicle["estimatedGear"]);
                if (estimate > 0 && estimate <= 12) {
                    // Older decodes carried only the estimate. Give them a conservative fixed tint.
                    float confidence = vehicle.HasKey("gearConfidence") ? float(vehicle["gearConfidence"]) : 50.0f;
                    if (vehicleIndex + 1 < telemetry.Length) {
                        auto next = telemetry[vehicleIndex + 1];
                        int sampleTime = int(vehicle["timeMs"]);
                        int gap = int(next["timeMs"]) - sampleTime;
                        if (gap > 0 && gap <= 150 && next.HasKey("estimatedGear")) {
                            int nextGear = int(next["estimatedGear"]);
                            float nextConfidence = next.HasKey("gearConfidence") ? float(next["gearConfidence"]) : 50.0f;
                            if (nextGear == estimate && next.HasKey("gearConfidence")) {
                                confidence = Math::Lerp(confidence, nextConfidence, float(time - sampleTime) / float(gap));
                            } else if (nextGear == estimate + 1 && nextGear <= 12 && 2 * (time - sampleTime) >= gap) {
                                // The exact shift falls between samples. Use the midpoint for adjacent upshifts.
                                estimate = nextGear;
                                confidence = nextConfidence;
                            }
                        }
                    }
                    hud.gear = uint(estimate);
                    hud.gearConfidence = Math::Clamp(confidence / 100.0f, 0.0f, 1.0f);
                }
            }
            if (S_DrivingHudEffects && vehicle.HasKey("turbo") && bool(vehicle["turbo"]))
                hud.effects |= EffectTurbo;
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
#if MP4
            uint gear = Dev::SafeReadUInt32(vis + O_GhostVis_Gear);
            // A replay vehicle can leave the render state's gearbox at its default of first gear.
            if (gear > 1 && gear <= 12) ghost.gearTelemetryHasShifted = true;
            if (ghost.gearTelemetryHasShifted && gear > 0 && gear <= 12) {
                hud.gear = gear;
                hud.gearConfidence = -1.0f;
            }
#endif
        } catch {}
        if (!hud.hasInputs && ReadGhostInputs(vis, hud.steer, hud.throttle, hud.brake)) {
            hud.hasInputs = true;
            hud.source = "Ghost vehicle samples";
            try { DrivingHud_ShowReversePedal(hud, Dev::SafeReadFloat(vis + O_GhostVis_FrontSpeed)); }
            catch {}
            if (S_DrivingHudSpikes && S_ShowSteeringSpikes) {
                hud.spikes = SampleSteeringSpikes(ghost, time, hud.steer);
                hud.spikesSampled = hud.spikes >= 0;
            }
        }
    }
#endif
    if (S_DrivingHudGear && run !is null && LooksLikeGhostFile(ghost.source)
        && ghost.recordedLeaderboardPath.Length > 0 && run.HasKey("capturedGears")) {
        auto captured = RecordedEntryAt(run["capturedGears"], time);
        if (captured !is null) {
            int gear = int(captured["gear"]);
            if (gear >= 0 && gear <= 12) {
                hud.gear = uint(gear);
                hud.gearConfidence = -1.0f;
            }
        }
    }
    if (!hud.hasInputs) hud.source = "Ghost inputs unavailable";
}

const vec4 HudText(0.97f, 0.98f, 1.0f, 1.0f);
const vec4 HudMuted(0.68f, 0.76f, 0.85f, 1.0f);
const vec4 HudGas(0.38f, 0.88f, 0.69f, 1.0f);
const vec4 HudBrake(1.0f, 0.36f, 0.46f, 1.0f);

const float HudWidth = 284;
const float HudPadGap = 7;
const float HudPadWidth = 260;
const float HudPadHeight = HudPadWidth * 200.0f / 350.0f;

void DrivingHud_DrawAxis(UI::DrawList@ draw, const vec2 &in base, float reach, float halfHeight, float amount, float scale) {
    vec2 top = base - vec2(0, halfHeight), bottom = base + vec2(0, halfHeight);
    vec2 tip = base + vec2(reach, 0);
    draw.AddQuadFilled(top, bottom, tip, tip, S_DrivingHudIdle);
    if (amount > 0) {
        draw.AddQuadFilled(top, Math::Lerp(top, tip, amount), Math::Lerp(bottom, tip, amount), bottom, S_DrivingHudActive);
        if (S_DrivingHudSteerPercent) {
            string percentage = int(Math::Round(amount * 100.0f)) + "%";
            float x = reach < 0 ? base.x - (7.0f + percentage.Length * 9.0f) * scale : base.x + 7.0f * scale;
            draw.AddText(vec2(x, base.y - 9 * scale), S_DrivingHudArrows, percentage, null, 18 * scale);
        }
    }
    draw.AddTriangle(top, bottom, tip, S_DrivingHudOutline, S_DrivingHudOutlineWidth * scale);
}

void DrivingHud_DrawPedal(UI::DrawList@ draw, const vec2 &in pos, const vec2 &in size, bool up, float amount, float scale) {
    vec4 bounds(pos.x, pos.y, size.x, size.y);
    draw.AddRectFilled(bounds, S_DrivingHudIdle, 5 * scale);
    if (amount > 0) {
        float filled = size.y * amount;
        draw.AddRectFilled(vec4(pos.x, pos.y + size.y - filled, size.x, filled), S_DrivingHudActive, 5 * scale);
    }
    draw.AddRect(bounds, S_DrivingHudOutline, 5 * scale, S_DrivingHudOutlineWidth * scale);
    vec2 center = pos + size * 0.5f;
    float dy = (up ? 3.0f : -3.0f) * scale;
    vec2 tip = center - vec2(0, dy);
    draw.AddLine(center + vec2(-6 * scale, dy), tip, S_DrivingHudArrows, 2.25f * scale);
    draw.AddLine(tip, center + vec2(6 * scale, dy), S_DrivingHudArrows, 2.25f * scale);
}

// The uniform gamepad layout from Miss's MIT-licensed Dashboard (codecat/tm-dashboard).
void DrivingHud_DrawPad(UI::DrawList@ draw, const vec2 &in pos, DrivingHudSample@ hud, float scale) {
    float gap = HudPadGap * scale;
    float width = HudPadWidth * scale;
    float height = HudPadHeight * scale;
    float pedalWidth = width * 0.2f;
    float pedalHeight = (height - gap) * 0.5f;
    float wingWidth = (width - pedalWidth) * 0.5f - gap;
    float wingHalfHeight = height * 0.35f;
    float center = height * 0.5f;
    float steer = Math::Clamp(hud.steer, -1.0f, 1.0f);
    DrivingHud_DrawAxis(draw, pos + vec2(wingWidth, center), -wingWidth, wingHalfHeight, Math::Max(0.0f, -steer), scale);
    DrivingHud_DrawAxis(draw, pos + vec2(width - wingWidth, center), wingWidth, wingHalfHeight, Math::Max(0.0f, steer), scale);

    vec2 pedals = pos + vec2(wingWidth + gap, 0);
    vec2 size(pedalWidth, pedalHeight);
    DrivingHud_DrawPedal(draw, pedals, size, true, Math::Clamp(hud.throttle, 0.0f, 1.0f), scale);
    DrivingHud_DrawPedal(draw, pedals + vec2(0, pedalHeight + gap), size, false, Math::Clamp(hud.brake, 0.0f, 1.0f), scale);
}

void DrivingHud_Draw(DrivingHudSample@ hud, float scale, const string &in source,
    bool sourceRow, float headerHeight, float fullHeight) {
    vec2 pos = UI::GetCursorScreenPos();
    auto draw = UI::GetWindowDrawList();
    UI::Dummy(vec2(HudWidth, fullHeight) * scale);
    if (headerHeight > 0)
        draw.AddRectFilled(vec4(pos.x, pos.y, HudWidth * scale, headerHeight * scale), S_DrivingHudBackground, 11 * scale);
    vec2 sourcePos = pos + vec2(12, 8) * scale;
    float sourceFontSize = 16 * scale;
    string prefix = source;
    bool showSpikes = S_DrivingHudSpikes && hud.spikes >= 0;
    if (showSpikes && prefix.Length > 0) prefix += "  /  ";
    if (prefix.Length > 0) draw.AddText(sourcePos, HudMuted, prefix, null, sourceFontSize);
    if (showSpikes) {
#if TURBO
        if (prefix.Length > 0) sourcePos.x += Draw::MeasureString(prefix, null, sourceFontSize).x;
#else
        if (prefix.Length > 0) sourcePos.x += UI::MeasureString(prefix, null, sourceFontSize).x;
#endif
        vec4 color = HudMuted;
        if (S_DrivingHudSpikeColors) {
            float level = Math::Clamp(float(hud.spikes) / 12.0f, 0.0f, 1.0f);
            vec4 amber = vec4(1.0f, 0.78f, 0.39f, 1.0f);
            vec4 high = vec4(1.0f, 0.45f, 0.41f, 1.0f);
            color = level < 0.5f ? HudMuted + (amber - HudMuted) * (level * 2.0f)
                                 : amber + (high - amber) * ((level - 0.5f) * 2.0f);
        }
        draw.AddText(sourcePos, color, (hud.spikesSampled ? "~" : "") + hud.spikes + " spikes/s", null, sourceFontSize);
    }

    float rowY = sourceRow ? 26 : 7;
    float column = 12;
    if (S_DrivingHudSpeed) {
        string speed = hud.speed >= 0 && hud.speed <= 2000 ? Text::Format("%.0f", hud.speed) : "--";
        draw.AddText(pos + vec2(column, rowY) * scale, HudText, speed, null, 28 * scale);
        draw.AddText(pos + vec2(76, rowY + 10) * scale, HudMuted, "km/h", null, 16 * scale);
        column += 108;
    }
    if (S_DrivingHudGear) {
        bool gearKnown = hud.gear > 0 && hud.gear <= 12;
        vec4 color = gearKnown ? HudText : HudMuted;
        if (gearKnown && hud.gearConfidence >= 0.0f)
            color = Math::Lerp(vec4(0.98f, 0.66f, 0.34f, 1.0f), vec4(0.56f, 0.94f, 0.83f, 1.0f), hud.gearConfidence);
        draw.AddText(pos + vec2(column, rowY + 3) * scale, color, gearKnown ? "G" + hud.gear : "G–", null, 20 * scale);
        column += 73;
    }
    // Suppress idle telemetry while the speed readout rounds to zero.
    bool stopped = hud.speed >= 0.0f && hud.speed <= 0.5f;
    bool validRpm = !stopped && hud.rpm >= 100.0f && hud.rpm <= 30000.0f;
    if (S_DrivingHudRpm && !stopped) {
        string rpmText = validRpm ? Text::Format("%.0f rpm", hud.rpm) : "-- rpm";
        draw.AddText(pos + vec2(column, rowY + 5) * scale, HudMuted, rpmText, null, 16 * scale);
    }
    if (S_DrivingHudRpmBar) {
        float fraction = validRpm ? Math::Clamp(hud.rpm / 12000.0f, 0.0f, 1.0f) : 0.0f;
        for (uint i = 0; i < 26; i++) {
            vec4 fill = float(i + 1) / 26.0f > fraction ? vec4(0.23f, 0.29f, 0.37f, 0.80f)
                : (i >= 22 ? HudBrake : (i >= 15 ? HudGas : vec4(1, 0.72f, 0.31f, 1)));
            float barY = headerHeight - (S_DrivingHudWheelSlip ? 34 : 11);
            draw.AddRectFilled(vec4(pos.x + (12 + i * 10) * scale, pos.y + barY * scale,
                8 * scale, 5 * scale), fill, 2 * scale);
        }
    }
    if (S_DrivingHudWheelSlip) {
        const array<string> labels = {"FL", "FR", "RL", "RR"};
        float row = pos.y + (headerHeight - 21) * scale;
        draw.AddText(vec2(pos.x + 12 * scale, row), HudMuted, hud.estimatedSlip ? "Slip est." : "Slip", null, 13 * scale);
        for (uint i = 0; i < 4; i++) {
            float value = hud.wheelSlip[i];
            bool available = value >= 0.0f && value <= 254.0f;
            string reading = available ? Text::Format("%.0f%%", value) : "--";
            vec4 color = available ? Math::Lerp(HudMuted, HudBrake, Math::Clamp(value / 60.0f, 0.0f, 1.0f)) : HudMuted;
            draw.AddText(vec2(pos.x + (69 + i * 55) * scale, row), color, labels[i] + " " + reading, null, 13 * scale);
        }
    }
    if (S_DrivingHudInputs && hud.hasInputs)
        DrivingHud_DrawPad(draw, pos + vec2((HudWidth - HudPadWidth) * 0.5f, fullHeight - HudPadHeight) * scale, hud, scale);
}

void DrawDrivingHud() {
    auto race = CurrentRace();
    if (race is null || InGameMenuOpen() || !UI::IsGameUIVisible()) {
        if (drivingEffectFrameAt != 0) DrivingEffects_Reset();
        return;
    }
    PluginGhost@ target;
    if (g_scrubDragging && Scrubber_GhostAlive()) @target = g_scrubGhost;
    if (target is null && g_specActive) @target = Ghosts_FindByInstId(g_specInstId);
    if (target is null && Scrubber_GhostAlive() && (g_scrubDragging || g_scrubGhost.Controlled()))
        @target = g_scrubGhost;
    DrivingHudSample hud;
    if (target !is null) {
        if (!S_ShowGhostInputs) {
            if (drivingEffectFrameAt != 0) DrivingEffects_Reset();
            return;
        }
        DrivingHud_ReadGhost(target, hud);
    } else {
        if (!S_ShowDrivingHud || !DrivingHud_ReadLocal(hud)) {
            if (drivingEffectFrameAt != 0) DrivingEffects_Reset();
            return;
        }
    }

    float width = float(ScreenWidth()) / UI::GetScale();
    float height = float(ScreenHeight()) / UI::GetScale();
    float scale = Math::Clamp(S_DrivingHudScale, 0.6f, 1.5f);
    int x = 8 + int(S_DrivingHudX * Math::Max(0.0f, width - HudWidth * scale - 28));
    string source = S_DrivingHudSource ? hud.source : "";
    // Reserve enabled rows when telemetry drops out for a frame, including at idle.
    bool sourceRow = S_DrivingHudSource || (S_DrivingHudSpikes && target !is null);
    float headerHeight = (sourceRow ? 26.0f : 7.0f)
        + (S_DrivingHudSpeed || S_DrivingHudGear || S_DrivingHudRpm ? 32.0f : 0.0f)
        + (S_DrivingHudRpmBar ? 14.0f : 0.0f) + (S_DrivingHudWheelSlip ? 23.0f : 0.0f);
    if (headerHeight == 7.0f) headerHeight = 0.0f;
    float fullHeight = headerHeight + (S_DrivingHudInputs ? HudPadHeight + (headerHeight > 0 ? HudPadGap : 0.0f) : 0.0f);
    float effectHeight = DrivingEffects_Update(hud.effects, race, target);
    if (fullHeight + effectHeight <= 0.0f) return;
    float hudHeight = fullHeight * scale;
    float bottomEdge = height;
    float scrubWidth = Scrubber_Width();
    float scrubLeft = (width - scrubWidth) * 0.5f;
    // Reserve the strip's space even when it auto-hides below a centered HUD.
    if (g_scrubGhost !is null && x < scrubLeft + scrubWidth + 6.0f && x + HudWidth * scale + 22.0f > scrubLeft) {
        bottomEdge -= ScrubberBottomMargin + Scrubber_LastHeight() + 2.0f;
    }
    float bottom = Math::Max(0.0f, bottomEdge - hudHeight - 28.0f);
    float preferredY = S_DrivingHudY * Math::Max(0.0f, height - 160 * scale - 28);
    int y = 8 + int(Math::Min(preferredY, bottom));
    UI::SetNextWindowPos(x, y, UI::Cond::Always);
    int flags = UI::WindowFlags::AlwaysAutoResize | UI::WindowFlags::NoTitleBar | UI::WindowFlags::NoResize
        | UI::WindowFlags::NoInputs | UI::WindowFlags::NoDocking;
    UI::PushStyleColor(UI::Col::WindowBg, vec4(0, 0, 0, 0));
    UI::PushStyleColor(UI::Col::Border, vec4(0, 0, 0, 0));
    if (UI::Begin("Driving HUD##slopReplay-hud", flags)) {
        if (effectHeight > 0.0f)
            DrivingEffects_DrawBesideHud(UI::GetCursorScreenPos(), HudWidth * scale, hudHeight, bottomEdge, effectHeight, scale);
        DrivingHud_Draw(hud, scale, source, sourceRow, headerHeight, fullHeight);
    }
    UI::End();
    UI::PopStyleColor(2);
}
#endif

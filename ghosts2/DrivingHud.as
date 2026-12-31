#if MP4 || TURBO
class DrivingHudSample {
    float steer, throttle, brake;
    float left = -1.0f, right = -1.0f;
    float speed = -1, rpm;
    uint gear;
    vec4 wheelSlip = vec4(-1, -1, -1, -1);
    bool estimatedSlip;
    int wheelContact = -1;
    uint wheelSliding;
    float gearConfidence = -1.0f;
    uint effects;
    int spikes = -1;
    bool hasInputs;
    bool vehicleDataEnded;
    string source;
}

// Approximate upshift speeds from the replay profiles. The same road speed
// can occur in different gears when braking, drifting or airborne.
const array<float> HudCanyonUpshifts = {105.0f, 152.0f, 211.0f, 275.0f, 390.0f};
const array<float> HudValleyUpshifts = {106.0f, 149.0f, 212.0f, 298.0f};
const array<float> HudLagoonUpshifts = {117.0f, 164.0f, 219.0f, 288.0f, 383.0f};
const array<float> HudUnknownUpshifts = {103.0f, 151.0f, 216.0f, 285.0f};
#if TURBO
const array<float> HudStadiumUpshifts = {90.0f, 124.0f, 161.0f, 208.0f, 256.0f, 328.0f, 430.0f};
#else
const array<float> HudStadiumUpshifts = {100.0f, 164.0f, 224.0f, 326.0f};
const array<float> HudTrafficUpshifts = {99.0f, 150.0f, 213.0f, 299.0f};
const array<float> HudBayUpshifts = {140.0f, 164.0f, 224.0f, 327.0f};
const array<float> HudDesertUpshifts = {103.0f, 144.0f, 204.0f, 262.0f};
const array<float> HudRallyUpshifts = {86.0f, 102.0f, 137.0f, 177.0f};
const array<float> HudSnowUpshifts = {82.0f, 115.0f, 159.0f, 216.0f};
const array<float> HudIslandUpshifts = {134.0f, 258.0f, 450.0f};
const array<float> HudCoastUpshifts = {60.0f, 90.0f, 120.0f, 153.0f};
#endif

string DrivingHud_GhostModel(PluginGhost@ ghost, Json::Value@ run) {
    if (run !is null && run.HasKey("playerModel")) {
        string model = string(run["playerModel"]);
        if (model.Length > 0) return model;
    }
#if TURBO
    // Turbo's environments each have one vehicle profile. Gear lookup already
    // selects it from the map when the replay doesn't provide a model.
    return "";
#else
    if (ghost.hudVehicleModel.Length > 0 || Time::Now < ghost.hudVehicleModelRetryAt)
        return ghost.hudVehicleModel;
    ghost.hudVehicleModelRetryAt = Time::Now + 750;
    try {
        auto ctn = ghost.ctn;
        if (ctn is null) {
            GhostSlot slot;
            if (TimeCtl_Resolve(ghost, slot)) @ctn = cast<CGameCtnGhost>(NodFromPointer(slot.ghostNod));
        }
        if (ctn !is null && ctn.ModelIdentName.Value != 0)
            ghost.hudVehicleModel = ctn.ModelIdentName.GetName();
    } catch {}
    return ghost.hudVehicleModel;
#endif
}

const array<float>@ DrivingHud_GearProfile(const string &in identity) {
    string model = BaseName(identity).ToLower();
    if (model.EndsWith(".item.gbx")) model = model.SubStr(0, model.Length - 9);
    if (model == "canyoncar" || model == "canyonvehicle") return HudCanyonUpshifts;
    if (model == "stadiumcar") return HudStadiumUpshifts;
    if (model == "valleycar" || model == "valleyvehicle") return HudValleyUpshifts;
    if (model == "lagooncar") return HudLagoonUpshifts;
#if TURBO
    auto map = CurrentMap();
    if (map is null) return null;
    if (map.CollectionName == "Canyon") return HudCanyonUpshifts;
    if (map.CollectionName == "Stadium") return HudStadiumUpshifts;
    if (map.CollectionName == "Valley") return HudValleyUpshifts;
    if (map.CollectionName == "Lagoon") return HudLagoonUpshifts;
#else
    if (model == "trafficcar") return HudTrafficUpshifts;
    if (model == "baycar" || model == "baycarnew") return HudBayUpshifts;
    if (model == "desertcar") return HudDesertUpshifts;
    if (model == "rallycar") return HudRallyUpshifts;
    if (model == "snowcar") return HudSnowUpshifts;
    if (model == "islandcar") return HudIslandUpshifts;
    if (model == "coastcar") return HudCoastUpshifts;
#endif
    return null;
}

void DrivingHud_FallbackGear(PluginGhost@ ghost, DrivingHudSample@ hud, Json::Value@ run, int time) {
    bool continuous = !g_scrubDragging && ghost.hudGearTime >= 0 && time >= ghost.hudGearTime
        && time - ghost.hudGearTime <= 250;
    if (!(hud.speed >= 0.0f && hud.speed <= 2000.0f)) {
        if (continuous && ghost.hudGear > 0) {
            hud.gear = ghost.hudGear;
            hud.gearConfidence = 0.05f;
        }
        return;
    }
    auto upshifts = DrivingHud_GearProfile(DrivingHud_GhostModel(ghost, run));
    hud.gearConfidence = upshifts is null ? 0.0f : 0.10f;
    if (upshifts is null) @upshifts = HudUnknownUpshifts;
    uint gear = 1;
    while (gear <= upshifts.Length && hud.speed >= upshifts[gear - 1]) gear++;
    if (continuous && ghost.hudGearFromSpeed) {
        // A few km/h of hysteresis around each threshold keeps speed noise from toggling the display.
        uint previous = ghost.hudGear;
        if (gear == previous + 1 && hud.speed < upshifts[gear - 2] + 6.0f) gear = previous;
        else if (previous == gear + 1 && gear <= upshifts.Length
            && hud.speed > upshifts[gear - 1] - 6.0f) gear = previous;
    }
    hud.gear = gear;
    ghost.hudGearFromSpeed = true;
    ghost.hudGear = gear;
    ghost.hudGearTime = time;
}

uint DrivingHud_NearbyGear(Json::Value@ telemetry, uint index, int time, float speed) {
    uint before = 0, after = 0;
    int beforeAge = 351, afterAge = 351;
    for (uint distance = 0; distance <= 4 && distance <= index; distance++) {
        auto sample = telemetry[index - distance];
        int age = time - int(sample["timeMs"]);
        if (age > 350) break;
        if (!sample.HasKey("estimatedGear") || Math::Abs(float(sample["speed"]) - speed) > 18.0f) continue;
        uint estimate = uint(sample["estimatedGear"]);
        if (estimate == 0 || estimate > 12) continue;
        before = estimate;
        beforeAge = age;
        break;
    }
    for (uint distance = 1; distance <= 4 && index + distance < telemetry.Length; distance++) {
        auto sample = telemetry[index + distance];
        int age = int(sample["timeMs"]) - time;
        if (age > 350) break;
        if (!sample.HasKey("estimatedGear") || Math::Abs(float(sample["speed"]) - speed) > 18.0f) continue;
        uint estimate = uint(sample["estimatedGear"]);
        if (estimate == 0 || estimate > 12) continue;
        after = estimate;
        afterAge = age;
        break;
    }
    if (before == after) return before;
    if (beforeAge <= 160 && beforeAge <= afterAge) return before;
    return afterAge <= 160 ? after : 0;
}

bool DrivingHud_ReadLocal(DrivingHudSample@ hud) {
#if TURBO
    // Read the player controlled by the game. A viewing-state handle can
    // disappear when leaving a ghost or while the race camera is changing.
    auto car = GearCapture_Car();
    if (car is null) return false;
    DrivingHud_ReadDevice(hud);
    hud.speed = float(car.DisplaySpeed);
    hud.rpm = car.EngineRpm;
    if (car.EngineCurGear > 0) hud.gear = uint(car.EngineCurGear);
    if (S_DrivingHudEffects) {
        if (car.FreeWheelingDuration > 0) hud.effects |= EffectFreewheel;
        if (car.EngineTurboRatio > 0.0f || car.BonusModeIsTurbo) hud.effects |= EffectTurbo;
    }
#if DEPENDENCY_VEHICLESTATE
    if (S_DrivingHudWheelSlip) {
        auto vis = VehicleState::ViewingPlayerState();
        if (vis !is null) DrivingHud_ReadLiveDetails(hud, vis);
    }
#endif
    return true;
#else
#if DEPENDENCY_VEHICLESTATE
    auto vis = VehicleState::ViewingPlayerState();
    if (vis is null) return false;
    DrivingHud_ReadDevice(hud);
    hud.speed = vis.WorldVel.Length() * 3.6f;
    hud.rpm = VehicleState::GetRPM(vis);
    hud.gear = vis.CurGear;
    DrivingHud_ReadLiveDetails(hud, vis);
    return true;
#else
    return false;
#endif
#endif
}

#if DEPENDENCY_VEHICLESTATE
void DrivingHud_ReadLiveDetails(DrivingHudSample@ hud, CSceneVehicleVisState@ vis) {
    if (vis.m_vis is null) return;
    if (S_DrivingHudWheelSlip)
        hud.wheelSlip = vec4(vis.FLSlipCoef, vis.FRSlipCoef, vis.RLSlipCoef, vis.RRSlipCoef) * 100.0f;
#if !TURBO
    // Turbo reads freewheel and boost from the player car in DrivingHud_ReadLocal.
    if (!S_DrivingHudEffects) return;
    hud.effects |= vis.ActiveEffects & 31;
    if (vis.TurboActive) hud.effects |= EffectTurbo;
#endif
}
#endif

// Read the watched ghost's own visual state, never the driver's local car.
// These field layouts match Openplanet's bundled VehicleState wrappers.
void DrivingHud_ReadGhostEffects(DrivingHudSample@ hud, uint64 vis, bool hasRecordedBoost) {
    if (!S_DrivingHudEffects || vis == 0) return;
#if TURBO
    hud.effects |= SafeU32(vis + 0x1B8) & EffectFreewheel;
    if (!hasRecordedBoost && (SafeU32(vis + 0x1A0) & 255) != 0) hud.effects |= EffectTurbo;
#else
    hud.effects |= SafeU32(vis + 0x630) & 31;
    if (!hasRecordedBoost && Dev::SafeReadFloat(vis + 0x824) == 1.0f) hud.effects |= EffectTurbo;
#endif
}

void DrivingHud_ReadGhost(PluginGhost@ ghost, DrivingHudSample@ hud) {
    hud.estimatedSlip = true;
#if TURBO
    if (turboWatchLogFollowing) TurboWatchLog_Once("HUD | before recorded input lookup");
#endif
    int time = RecordedInputTime(ghost);
    auto run = time >= 0 ? FindRecordedInputRun(ghost) : null;
    bool hasRecordedBoost = false;
#if TURBO
    if (turboWatchLogFollowing) TurboWatchLog_Once(run is null ? "HUD | recorded input unavailable" : "HUD | recorded input available");
#endif
    if (run !is null) {
        // The game clock can advance a little past the last frame after the ghost finishes.
        time = Math::Min(time, int(run["timeMs"]));
        int vehicleCutoff = RecordedVehicleCutoff(run);
        hud.vehicleDataEnded = vehicleCutoff >= 0 && time - vehicleCutoff > 250;
        auto input = RecordedSampleAt(run, time);
        if (input !is null) {
            hud.steer = RecordedSteering(run, input);
            if (input.HasKey("left")) hud.left = float(input["left"]);
            if (input.HasKey("right")) hud.right = float(input["right"]);
            hud.throttle = float(input["throttle"]);
            hud.brake = float(input["brake"]);
            hud.hasInputs = true;
            hud.source = "Recorded inputs";
        }
        if (S_DrivingHudSpikes) hud.spikes = RecordedSpikeCount(run, time);
        auto telemetry = run.HasKey("vehicle") ? run["vehicle"] : null;
        uint vehicleIndex;
        auto vehicle = RecordedEntryAt(telemetry, time, vehicleIndex);
        int vehicleMaxAge = run.HasKey("vehicleMaxAge") ? int(run["vehicleMaxAge"]) : 250;
        if (vehicle !is null && time - int(vehicle["timeMs"]) <= vehicleMaxAge) {
            hud.speed = float(vehicle["speed"]);
            hud.rpm = float(vehicle["rpm"]);
            if (S_DrivingHudWheelSlip) {
                if (vehicle.HasKey("wheelContact")) {
                    hud.wheelContact = int(vehicle["wheelContact"]);
                    hud.wheelSliding = uint(vehicle["wheelSliding"]);
                }
                if (vehicle.HasKey("wheelSlip")) {
                    uint slip = uint(vehicle["wheelSlip"]);
                    hud.wheelSlip = vec4(float(slip & 255), float((slip >> 8) & 255),
                        float((slip >> 16) & 255), float(slip >> 24));
                }
            }
            if (S_DrivingHudGear && time - int(vehicle["timeMs"]) <= Math::Max(150, vehicleMaxAge - 150)
                && vehicle.HasKey("estimatedGear")) {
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
            if (S_DrivingHudGear && hud.gear == 0) {
                hud.gear = DrivingHud_NearbyGear(telemetry, vehicleIndex, time, hud.speed);
                if (hud.gear > 0) hud.gearConfidence = 0.20f;
            }
            hasRecordedBoost = vehicle.HasKey("turbo");
            if (S_DrivingHudEffects && hasRecordedBoost && bool(vehicle["turbo"])) hud.effects |= EffectTurbo;
        }
    }
#if TURBO
    // Recorded data can render immediately. Give the engine a few ticks to attach the camera
    // before sampling the newly active ghost's live vehicle.
    if (!g_scrubDragging && !hud.vehicleDataEnded && CamTarget_GhostHasVis(ghost)
        && (!g_specActive || g_specInstId != ghost.instId || Time::Now - g_specAttachedAt >= 150)) {
        if (S_DrivingHudEffects || hud.rpm < 100 || hud.speed < 0) {
            uint64 vis = TimeCtl_TurboGhostRenderState(ghost);
            if (vis != 0) {
                try {
                    DrivingHud_ReadGhostEffects(hud, vis, hasRecordedBoost);
                    if (hud.rpm < 100) {
                        float rpm = Dev::ReadFloat(uint(vis + 0x18C));
                        if (rpm >= 100 && rpm <= 30000) hud.rpm = rpm;
                    }
                } catch {}
            }
        }
        if (hud.speed < 0) {
            if (turboWatchLogFollowing) TurboWatchLog_Once("HUD | before live ghost speed");
            hud.speed = TurboGhostSpeed(ghost);
            if (turboWatchLogFollowing) TurboWatchLog_Once("HUD | live ghost speed read returned");
        }
    }
#else
    uint64 vis = hud.vehicleDataEnded ? 0 : FindGhostVehicle(ghost);
    if (vis != 0) {
        try {
            if (!g_scrubDragging) DrivingHud_ReadGhostEffects(hud, vis, hasRecordedBoost);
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
    }
#endif
    if (S_DrivingHudGear && run !is null && LooksLikeGhostFile(ghost.source)
        && run.HasKey("capturedGears")) {
        auto captured = RecordedEntryAt(run["capturedGears"], time);
        if (captured !is null) {
            int gear = int(captured["gear"]);
            if (gear >= 0 && gear <= 12) {
                hud.gear = uint(gear);
                hud.gearConfidence = -1.0f;
            }
        }
    }
    if (S_DrivingHudGear && hud.gear == 0 && !hud.vehicleDataEnded) {
        DrivingHud_FallbackGear(ghost, hud, run, time);
    } else if (S_DrivingHudGear && hud.gear > 0) {
        ghost.hudGear = hud.gear;
        ghost.hudGearTime = time;
        ghost.hudGearFromSpeed = false;
    }
    if (!hud.hasInputs) {
        if (standaloneInputJob is ghost || leaderboardInputJob is ghost) hud.source = "Loading replay data";
        else hud.source = run !is null && run.HasKey("vehicle") ? "Ghost telemetry" : "Ghost inputs unavailable";
    }
    else if (hud.vehicleDataEnded) hud.source = "Recorded inputs only";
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
    float left = hud.left < 0.0f ? Math::Max(0.0f, -steer) : hud.left;
    float right = hud.right < 0.0f ? Math::Max(0.0f, steer) : hud.right;
    DrivingHud_DrawAxis(draw, pos + vec2(wingWidth, center), -wingWidth, wingHalfHeight, left, scale);
    DrivingHud_DrawAxis(draw, pos + vec2(width - wingWidth, center), wingWidth, wingHalfHeight, right, scale);

    vec2 pedals = pos + vec2(wingWidth + gap, 0);
    vec2 size(pedalWidth, pedalHeight);
    DrivingHud_DrawPedal(draw, pedals, size, true, Math::Clamp(hud.throttle, 0.0f, 1.0f), scale);
    DrivingHud_DrawPedal(draw, pedals + vec2(0, pedalHeight + gap), size, false, Math::Clamp(hud.brake, 0.0f, 1.0f), scale);
}

void DrivingHud_Draw(DrivingHudSample@ hud, float scale, const string &in source,
    bool sourceRow, float headerHeight, float fullHeight, bool canDrag) {
    vec2 pos = UI::GetCursorScreenPos();
    auto draw = UI::GetWindowDrawList();
    vec2 size = vec2(HudWidth, fullHeight) * scale;
    if (canDrag && fullHeight > 0.0f) {
        // The interactive item owns the mouse while held, even if the pointer leaves the HUD.
        vec4 clear(0, 0, 0, 0);
        UI::PushStyleColor(UI::Col::Button, clear);
        UI::PushStyleColor(UI::Col::ButtonHovered, clear);
        UI::PushStyleColor(UI::Col::ButtonActive, clear);
        UI::Button("##move-driving-hud", size);
        UI::PopStyleColor(3);
    } else {
        UI::Dummy(size);
    }
    if (headerHeight > 0)
        draw.AddRectFilled(vec4(pos.x, pos.y, HudWidth * scale, headerHeight * scale), S_DrivingHudBackground, 11 * scale);
    vec2 sourcePos = pos + vec2(12, 8) * scale;
    float sourceFontSize = 16 * scale;
    string prefix = source;
    bool showSpikes = S_DrivingHudSpikes && hud.spikes >= 0;
    if (showSpikes && prefix.Length > 0) prefix += "  /  ";
    if (prefix.Length > 0) draw.AddText(sourcePos, HudMuted, prefix, null, sourceFontSize);
    if (showSpikes) {
        if (prefix.Length > 0) sourcePos.x += UI::MeasureString(prefix, null, sourceFontSize).x;
        vec4 color = HudMuted;
        if (S_DrivingHudSpikeColors) {
            float level = Math::Clamp(float(hud.spikes) / 12.0f, 0.0f, 1.0f);
            vec4 amber = vec4(1.0f, 0.78f, 0.39f, 1.0f);
            vec4 high = vec4(1.0f, 0.45f, 0.41f, 1.0f);
            color = level < 0.5f ? HudMuted + (amber - HudMuted) * (level * 2.0f)
                                 : amber + (high - amber) * ((level - 0.5f) * 2.0f);
        }
        draw.AddText(sourcePos, color, hud.spikes + " spikes/s", null, sourceFontSize);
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
        if (gearKnown && hud.gearConfidence >= 0.0f) {
            // A well-matched replay estimate tops out around 65 in the gear estimator.
            float tint = Math::Clamp((hud.gearConfidence - 0.15f) / 0.50f, 0.0f, 1.0f);
            color = Math::Lerp(vec4(0.98f, 0.66f, 0.34f, 1.0f), vec4(0.56f, 0.94f, 0.83f, 1.0f), tint);
        }
        if (gearKnown || !hud.vehicleDataEnded)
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
        bool hasSlipEstimate = hud.wheelSlip.x <= 254 && hud.wheelSlip.x >= 0
            || hud.wheelSlip.y <= 254 && hud.wheelSlip.y >= 0
            || hud.wheelSlip.z <= 254 && hud.wheelSlip.z >= 0
            || hud.wheelSlip.w <= 254 && hud.wheelSlip.w >= 0;
        bool showSliding = hud.estimatedSlip && !hasSlipEstimate && hud.wheelContact >= 0;
        string label = showSliding ? "Slide" : (hud.estimatedSlip ? "Slip est." : "Slip");
        draw.AddText(vec2(pos.x + 12 * scale, row), HudMuted, label, null, 13 * scale);
        for (uint i = 0; i < 4; i++) {
            float value = hud.wheelSlip[i];
            bool available = value >= 0.0f && value <= 254.0f;
            string reading = available ? Text::Format("%.0f%%", value) : "--";
            vec4 color = available ? Math::Lerp(HudMuted, HudBrake, Math::Clamp(value / 60.0f, 0.0f, 1.0f)) : HudMuted;
            if (showSliding && (uint(hud.wheelContact) & (1 << i)) != 0) {
                bool sliding = (hud.wheelSliding & (1 << i)) != 0;
                reading = sliding ? "Yes" : "No";
                if (sliding) color = HudBrake;
            }
            draw.AddText(vec2(pos.x + (69 + i * 55) * scale, row), color, labels[i] + " " + reading, null, 13 * scale);
        }
    }
    if (S_DrivingHudInputs && hud.hasInputs)
        DrivingHud_DrawPad(draw, pos + vec2((HudWidth - HudPadWidth) * 0.5f, fullHeight - HudPadHeight) * scale, hud, scale);
}

bool drivingHudDragging;
bool drivingHudMoved;
vec2 drivingHudGrabOffset;

void DrawDrivingHud() {
    bool canDrag = S_DrivingHudMouseDrag && UI::IsOverlayShown();
    if (drivingHudDragging && (!canDrag || !UI::IsMouseDown(UI::MouseButton::Left))) {
        drivingHudDragging = false;
        if (drivingHudMoved) Meta::SaveSettings();
        drivingHudMoved = false;
    }
    auto race = CurrentRace();
    if (race is null || InGameMenuOpen() || !UI::IsGameUIVisible()) {
        if (drivingEffectFrameAt != 0) DrivingEffects_Reset();
        return;
    }
    PluginGhost@ target;
    if (g_scrubDragging && Scrubber_GhostAlive()) @target = g_scrubGhost;
    if (target is null && g_specActive) @target = Ghosts_FindByInstId(g_specInstId);
#if !TURBO
    if (target is null && Scrubber_GhostAlive() && g_scrubGhost.Controlled())
        @target = g_scrubGhost;
#endif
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
    float maxX = Math::Max(0.0f, width - HudWidth * scale - 28);
    float maxY = Math::Max(0.0f, height - 160 * scale - 28);
    vec2 mouse = canDrag ? UI::GetMousePos() : vec2();
    if (drivingHudDragging) {
        vec2 position = mouse - drivingHudGrabOffset - vec2(8.0f, 8.0f);
        vec2 previous(S_DrivingHudX, S_DrivingHudY);
        if (maxX > 0.0f) S_DrivingHudX = Math::Clamp(position.x / maxX, 0.0f, 1.0f);
        if (maxY > 0.0f) S_DrivingHudY = Math::Clamp(position.y / maxY, 0.0f, 1.0f);
        drivingHudMoved = drivingHudMoved || previous.x != S_DrivingHudX || previous.y != S_DrivingHudY;
    }
    int x = 8 + int(S_DrivingHudX * maxX);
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
    if (!S_DrivingHudOverlapTimeline && g_scrubGhost !is null
        && x < scrubLeft + scrubWidth + 6.0f && x + HudWidth * scale + 22.0f > scrubLeft) {
        bottomEdge -= ScrubberBottomMargin + Scrubber_LastHeight() + 2.0f;
    }
    float bottom = Math::Max(0.0f, bottomEdge - hudHeight - 28.0f);
    float preferredY = S_DrivingHudY * maxY;
    int y = 8 + int(Math::Min(preferredY, bottom));
    UI::SetNextWindowPos(x, y, UI::Cond::Always);
    int flags = UI::WindowFlags::AlwaysAutoResize | UI::WindowFlags::NoTitleBar | UI::WindowFlags::NoResize
        | UI::WindowFlags::NoMove | UI::WindowFlags::NoDocking;
    // With overlap enabled, give playback controls and slider precedence; the
    // passive title row and space outside the strip remain HUD drag targets.
    bool timelineOwnsMouse = !drivingHudDragging && Scrubber_ConsumesMouse(mouse);
    bool acceptHudMouse = canDrag && !timelineOwnsMouse;
    if (!acceptHudMouse) flags |= UI::WindowFlags::NoInputs;
    UI::PushStyleColor(UI::Col::WindowBg, vec4(0, 0, 0, 0));
    UI::PushStyleColor(UI::Col::Border, vec4(0, 0, 0, 0));
    if (UI::Begin("Driving HUD##slopReplay-hud", flags)) {
        if (effectHeight > 0.0f)
            DrivingEffects_DrawBesideHud(UI::GetCursorScreenPos(), HudWidth * scale, hudHeight, bottomEdge, effectHeight, scale);
        DrivingHud_Draw(hud, scale, source, sourceRow, headerHeight, fullHeight, acceptHudMouse);
        if (acceptHudMouse && fullHeight > 0.0f) {
            if (UI::IsItemActive() && UI::IsMouseClicked(UI::MouseButton::Left)) {
                drivingHudGrabOffset = mouse - UI::GetWindowPos();
                drivingHudDragging = true;
            }
            if (!drivingHudDragging) AddSimpleTooltip("Drag to move the input HUD");
        }
    }
    UI::End();
    UI::PopStyleColor(2);
}
#endif

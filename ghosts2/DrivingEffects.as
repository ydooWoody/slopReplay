#if MP4 || TURBO
// VehicleState uses these bits for the same effects shown by Current Effects.
const uint EffectFreewheel = 1;
const uint EffectTurbo = 32;
const array<uint> DrivingEffectBits = {EffectTurbo, EffectFreewheel, 2, 4, 8, 16};
const array<string> DrivingEffectLabels = {"Turbo", "Freewheeling", "Fullspeed Ahead", "No Brakes", "No Steering", "No Grip"};
const array<vec3> DrivingEffectColors = {
    vec3(1.0f, 0.74f, 0.32f), vec3(0.44f, 0.81f, 0.96f), vec3(0.45f, 0.89f, 0.68f),
    vec3(1.0f, 0.51f, 0.55f), vec3(0.80f, 0.67f, 1.0f), vec3(0.69f, 0.82f, 1.0f)
};
const float EffectRowHeight = 30.0f;

array<float> drivingEffectOpacity(DrivingEffectBits.Length);
array<uint64> drivingEffectUntil(DrivingEffectBits.Length);
uint64 drivingEffectFrameAt;
CTrackManiaRace@ drivingEffectRace;
PluginGhost@ drivingEffectGhost;

void DrivingEffects_Reset() {
    for (uint i = 0; i < DrivingEffectBits.Length; i++) {
        drivingEffectOpacity[i] = 0.0f;
        drivingEffectUntil[i] = 0;
    }
    @drivingEffectRace = null;
    @drivingEffectGhost = null;
    drivingEffectFrameAt = 0;
}

float DrivingEffects_Update(uint effects, CTrackManiaRace@ race, PluginGhost@ ghost) {
    if (!S_DrivingHudEffects) {
        if (drivingEffectFrameAt != 0) DrivingEffects_Reset();
        return 0.0f;
    }
    uint64 now = Time::Now;
    if (race !is drivingEffectRace || ghost !is drivingEffectGhost || now - drivingEffectFrameAt > 300) {
        DrivingEffects_Reset();
        @drivingEffectRace = race;
        @drivingEffectGhost = ghost;
    }
    float elapsed = drivingEffectFrameAt > 0 ? float(now - drivingEffectFrameAt) : 16.0f;
    drivingEffectFrameAt = now;
    float height = 0.0f;
    for (uint i = 0; i < DrivingEffectBits.Length; i++) {
        bool active = (effects & DrivingEffectBits[i]) != 0;
        // Give a brief live effect time to register. Review follows the sampled replay time.
        if (active && ghost is null) drivingEffectUntil[i] = now + 160;
        bool visible = active || now < drivingEffectUntil[i];
        float change = visible ? elapsed / 120.0f : -elapsed / 220.0f;
        drivingEffectOpacity[i] = Math::Clamp(drivingEffectOpacity[i] + change, 0.0f, 1.0f);
        height += EffectRowHeight * drivingEffectOpacity[i];
    }
    return height;
}

void DrivingEffects_Draw(UI::DrawList@ draw, const vec2 &in topCenter, float scale) {
    float y = topCenter.y;
    for (uint i = 0; i < DrivingEffectBits.Length; i++) {
        float opacity = drivingEffectOpacity[i];
        float height = 24.0f * scale * opacity;
        if (height >= 5.0f * scale) {
            const string label = DrivingEffectLabels[i];
            float fontSize = 15.0f * scale;
#if TURBO
            float textWidth = Draw::MeasureString(label, null, fontSize).x;
#else
            float textWidth = UI::MeasureString(label, null, fontSize).x;
#endif
            float width = textWidth + 32.0f * scale;
            float x = topCenter.x - width * 0.5f;
            vec4 card(x, y, width, height);
            vec3 accent = DrivingEffectColors[i];
            float rounding = height * 0.5f;
            vec4 background = S_DrivingHudBackground;
            background.w *= opacity;
            draw.AddRectFilled(card, background, rounding);
            draw.AddRect(card, vec4(accent.x, accent.y, accent.z, opacity * 0.65f), rounding, scale);
            if (height >= fontSize) {
                draw.AddCircleFilled(vec2(x + 11.0f * scale, y + height * 0.5f), 2.5f * scale,
                    vec4(accent.x, accent.y, accent.z, opacity));
                draw.AddText(vec2(x + 20.0f * scale, y + (height - fontSize) * 0.5f),
                    vec4(HudText.x, HudText.y, HudText.z, opacity), label, null, fontSize);
            }
        }
        y += EffectRowHeight * scale * opacity;
    }
}

void DrivingEffects_DrawBesideHud(const vec2 &in hudTop, float hudWidth, float hudHeight,
    float bottomEdge, float stackHeight, float scale) {
    const float margin = 8.0f;
    float gap = hudHeight > 0.0f ? 7.0f * scale : 0.0f;
    float roomAbove = hudTop.y - gap - margin;
    float roomBelow = bottomEdge - hudTop.y - hudHeight - gap - margin;
    // Choose the side using the HUD position and the maximum stack size, so adding a badge
    // never flips the stack or pushes the input panel around.
#if TURBO
    const uint maxRows = 2;
#else
    uint maxRows = DrivingEffectBits.Length;
#endif
    bool above = roomAbove >= EffectRowHeight * scale * maxRows || roomAbove >= roomBelow;
    float badgeScale = Math::Min(scale, (above ? roomAbove : roomBelow) / stackHeight);
    if (badgeScale <= 0.0f) return;
    // Draw outside the HUD window's clipping rectangle and under interactive overlay windows.
    float y = above ? hudTop.y - gap - stackHeight * badgeScale : hudTop.y + hudHeight + gap;
    DrivingEffects_Draw(UI::GetBackgroundDrawList(), vec2(hudTop.x + hudWidth * 0.5f, y), badgeScale);
}
#endif

#if TURBO
const string TurboGhostChase = "Ghost chase";
const string TurboGhostChaseClose = "Ghost chase close";

bool TurboChase_IsMode(const string &in kind) {
    return kind == TurboGhostChase || kind == TurboGhostChaseClose;
}

CGameControlCameraFree@ chaseCamera;
CGameControlCameraMaster@ chaseMaster;
uint chasePreviousIndex;
vec3 chasePreviousPosition;
float chasePreviousPitch;
float chasePreviousYaw;
float chasePreviousRoll;
bool chasePreviousTargetEnabled;
bool chasePreviousUseForcedRoll;
float chasePreviousForcedRoll;
PluginGhost@ chaseGhost;
bool chaseClose;
uint64 chaseUpdatedAt;
int chaseGhostTime = -1;
vec3 chaseGhostPosition;
vec3 chaseOffset;
float chaseYaw;
float chasePitch;
float chaseRoll;
int chaseHeldTime = -1;
uint chaseHeldFrames;
vec3 chaseHeldForward;
vec3 chaseHeldUp;

void TurboChase_Release() {
    if (chaseCamera is null) return;
    if (chaseMaster is TurboCamsMaster()) {
        chaseCamera.Translation = chasePreviousPosition;
        chaseCamera.Pitch = chasePreviousPitch;
        chaseCamera.Yaw = chasePreviousYaw;
        chaseCamera.Roll = chasePreviousRoll;
        chaseCamera.TargetIsEnabled = chasePreviousTargetEnabled;
        chaseCamera.UseForcedRoll = chasePreviousUseForcedRoll;
        chaseCamera.ForcedRoll = chasePreviousForcedRoll;
        if (chasePreviousIndex < chaseMaster.ManagedCams.Length)
            chaseMaster.CurrentCam = chasePreviousIndex;
    }
    @chaseCamera = null;
    @chaseMaster = null;
    @chaseGhost = null;
    chaseHeldFrames = 0;
    chaseHeldTime = -1;
}

float TurboChase_SmoothAngle(float previous, float next, float blend) {
    float delta = next - previous;
    return previous + Math::Atan2(Math::Sin(delta), Math::Cos(delta)) * blend;
}

bool TurboChase_Update(PluginGhost@ ghost, bool closeView) {
    auto master = TurboCamsMaster();
    if (master is null) return false;
    int index = CamTarget_TurboCamIndex("Free");
    if (index < 0) return false;
    auto camera = cast<CGameControlCameraFree>(master.ManagedCams[uint(index)]);
    if (camera is null) return false;

    vec3 position, forward, up;
    if (!TimeCtl_GhostPose(ghost, position, forward, up))
        return ghost is chaseGhost && camera is chaseCamera && Time::Now - chaseUpdatedAt < 120;
    forward = forward.Normalized();
    up = up.Normalized();

    if (camera !is chaseCamera || master !is chaseMaster) {
        TurboChase_Release();
        @chaseCamera = camera;
        @chaseMaster = master;
        chasePreviousIndex = master.CurrentCam;
        chasePreviousPosition = camera.Translation;
        chasePreviousPitch = camera.Pitch;
        chasePreviousYaw = camera.Yaw;
        chasePreviousRoll = camera.Roll;
        chasePreviousTargetEnabled = camera.TargetIsEnabled;
        chasePreviousUseForcedRoll = camera.UseForcedRoll;
        chasePreviousForcedRoll = camera.ForcedRoll;
    }

    int timeMs = TimeCtl_GhostTime(ghost);
    bool sameTarget = ghost is chaseGhost && closeView == chaseClose;
    if (!ghost.paused || !sameTarget || timeMs != chaseHeldTime) {
        chaseHeldFrames = 0;
        chaseHeldTime = ghost.paused ? timeMs : -1;
    } else if (chaseHeldFrames >= 3) {
        // The engine can render several neighbouring samples at a held timestamp.
        // Keep the settled pose until playback resumes or the user seeks again.
        position = chaseGhostPosition;
        forward = chaseHeldForward;
        up = chaseHeldUp;
    }
    if (ghost.paused && chaseHeldFrames < 3) {
        chaseHeldFrames++;
        chaseHeldForward = forward;
        chaseHeldUp = up;
    }
    uint64 now = Time::Now;
    bool snap = ghost !is chaseGhost || closeView != chaseClose || now - chaseUpdatedAt > 160
        || timeMs < chaseGhostTime || timeMs - chaseGhostTime > 160
        || (position - chaseGhostPosition).Length() > 12.0f;
    float dt = Math::Min(0.06f, float(now - chaseUpdatedAt) / 1000.0f);
    float positionBlend = snap ? 1.0f : 1.0f - Math::Exp(-dt * 15.0f);
    float angleBlend = snap ? 1.0f : 1.0f - Math::Exp(-dt * 21.0f);
    float bank = Math::Clamp((1.0f - up.y) * 1.45f, 0.0f, 1.0f);
    float distance = Math::Lerp(closeView ? 4.7f : 7.0f, closeView ? 2.1f : 2.7f, bank);
    float height = Math::Lerp(closeView ? 1.7f : 2.9f, 4.0f, bank);
    vec3 desiredOffset = up * height - forward * distance;
    // Limit the lag so a fast change in banking cannot drag the camera across the track surface.
    vec3 lag = (chaseOffset - desiredOffset) * (1.0f - positionBlend);
    float lagLength = lag.Length();
    if (lagLength > 0.45f) lag *= 0.45f / lagLength;
    chaseOffset = desiredOffset + lag;

    float ahead = Math::Lerp(closeView ? 1.0f : 1.8f, 0.0f, bank);
    vec3 aim = (forward * ahead + up * 0.70f - chaseOffset).Normalized();
    float yaw = Math::Atan2(aim.x, aim.z);
    float pitch = -Math::Asin(Math::Clamp(aim.y, -1.0f, 1.0f));
    vec3 levelRight = vec3(Math::Cos(yaw), 0, -Math::Sin(yaw));
    vec3 levelUp = Math::Cross(aim, levelRight);
    float roll = -Math::Atan2(Math::Dot(up, levelRight), Math::Dot(up, levelUp));
    // On steep banks a small move can swing the sightline across the whole tube.
    float aimBlend = Math::Lerp(angleBlend, 1.0f, bank);
    chaseYaw = TurboChase_SmoothAngle(chaseYaw, yaw, aimBlend);
    chasePitch = Math::Lerp(chasePitch, pitch, aimBlend);
    chaseRoll = TurboChase_SmoothAngle(chaseRoll, roll, angleBlend);

    camera.TargetIsEnabled = false;
    camera.Translation = position + chaseOffset;
    camera.Yaw = chaseYaw;
    camera.Pitch = chasePitch;
    camera.Roll = chaseRoll;
    camera.UseForcedRoll = true;
    camera.ForcedRoll = chaseRoll;
    master.CurrentCam = uint(index);
    @chaseGhost = ghost;
    chaseClose = closeView;
    chaseUpdatedAt = now;
    chaseGhostTime = timeMs;
    chaseGhostPosition = position;
    return true;
}
#endif

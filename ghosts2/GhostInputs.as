#if MP4 || TURBO
int RecordedInputTime(PluginGhost@ ghost) {
    return TimeCtl_EngineGhostTime(ghost);
}

#if TURBO
// Turbo's ghost render state does not populate the local player's input fields.
PluginGhost@ turboSpeedGhost;
vec3 turboSpeedPosition;
int turboSpeedTime = -1;
float turboSpeedKmh = -1.0f;

float TurboGhostSpeed(PluginGhost@ ghost) {
    int timeMs = TimeCtl_EngineGhostTime(ghost);
    vec3 position;
    if (timeMs < 0 || !CamTarget_GhostHasVis(ghost) || !TimeCtl_GhostPos(ghost, position)) {
        turboSpeedTime = -1;
        turboSpeedKmh = -1.0f;
        return -1.0f;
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
        turboSpeedKmh = speed >= 0.0f && speed <= 2000.0f ? speed : -1.0f;
        turboSpeedPosition = position;
        turboSpeedTime = timeMs;
    }

    return turboSpeedKmh;
}

#else
// Telemetry fields used by Openplanet's bundled VehicleState.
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

#endif
#endif

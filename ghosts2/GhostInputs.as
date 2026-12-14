#if MP4 || TURBO
int RecordedInputTime(PluginGhost@ ghost) {
    if (ghost is g_scrubGhost && g_scrubDragging && g_scrubDragValue >= 0) return g_scrubDragValue;
    if (ghost.paused && ghost.Controlled()) return TimeCtl_GhostTime(ghost);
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
        turboSpeedKmh = speed > 0.0f && speed <= 2000.0f ? speed : -1.0f;
        turboSpeedPosition = position;
        turboSpeedTime = timeMs;
    }

    return turboSpeedKmh;
}

#else
// Vehicle input and telemetry fields used by Openplanet's bundled VehicleState.
const uint64 O_GhostVis_Steering = 0x4C0;
const uint64 O_GhostVis_Throttle = 0x4C4;
const uint64 O_GhostVis_Brake = 0x4CC;
const uint64 O_GhostVis_WorldVelocity = 0x510;
const uint64 O_GhostVis_FrontSpeed = 0x528;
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


#endif
#endif

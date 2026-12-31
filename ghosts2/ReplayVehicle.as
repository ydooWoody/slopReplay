#if MP4 || TURBO
uint ReplayVehicle_U16(const array<uint8>@ bytes, uint at) {
    return uint(bytes[at]) | (uint(bytes[at + 1]) << 8);
}

uint ReplayVehicle_U32(const array<uint8>@ bytes, uint at) {
    return ReplayVehicle_U16(bytes, at) | (ReplayVehicle_U16(bytes, at + 2) << 16);
}

class ReplayVehicleSample {
    int time;
    float speed, rpm, forward, lateral;
    array<uint> rotations(4);
    uint ground, sliding;
    bool turbo;
}

// Read just the vehicle fields used by the HUD. Versions 14–16 put the
// motion before the vehicle state. Versions 17–20 put the state first.
array<ReplayVehicleSample@>@ ReplayVehicle_Read(const array<uint8>@ bytes, uint finish) {
    if (bytes.Length < 32) return null;
    uint classId = ReplayVehicle_U32(bytes, 0);
    uint fixedStep = ReplayVehicle_U32(bytes, 4);
    uint period = ReplayVehicle_U32(bytes, 12);
    uint version = ReplayVehicle_U32(bytes, 16);
    uint dataSize = ReplayVehicle_U32(bytes, 20);
    if ((classId != 0x0A02B000 && classId != 0x0A103000) || fixedStep > 1 ||
        (fixedStep != 0 && (period == 0 || period > 1000)) || version < 14 || version > 20 ||
        dataSize > bytes.Length - 32) return null;
    uint end = 24 + dataSize;
    uint count = ReplayVehicle_U32(bytes, end);
    if (count == 0 || count > 120000 || ReplayVehicle_U32(bytes, end + 4) != 0) return null;
    uint at = end + 8;
    uint stride = 0;
    uint sizes = 0;
    if (count > 1) {
        if (bytes.Length - at < 4) return null;
        stride = ReplayVehicle_U32(bytes, at);
        at += 4;
        if (stride == 0xffffffff) {
            if (count - 1 > (bytes.Length - at) / 4) return null;
            sizes = at;
            at += 4 * (count - 1);
        }
    }
    int64 time = 0;
    if (fixedStep != 0) {
        if (bytes.Length - at != 4) return null;
        time = int(ReplayVehicle_U32(bytes, at));
    } else {
        if (bytes.Length - at < 4 || ReplayVehicle_U32(bytes, at) != count ||
            bytes.Length - at - 4 != count * 4) return null;
        at += 4;
    }
    array<ReplayVehicleSample@> result;
    uint offset = 24;
    for (uint i = 0; i < count; i++) {
        if ((i & 511) == 511) yield();
        uint length = end - offset;
        if (i + 1 < count) length = sizes == 0 ? stride : ReplayVehicle_U32(bytes, sizes + i * 4);
        if (length > end - offset) return null;
        if (fixedStep == 0) {
            int delta = int(ReplayVehicle_U32(bytes, at + i * 4));
            if (i > 0 && delta <= 0) return null;
            time += delta;
        }
        if (time > int64(finish)) break;
        if (time >= 0 && length != 0) {
            uint state = offset + (version >= 17 ? 0 : 26);
            uint motion = offset + (version >= 17 ? 47 : 0);
            if (length < Math::Max(state - offset + 34, motion - offset + 22)) return null;
            ReplayVehicleSample sample;
            sample.time = int(time);
            int16 motionMagnitude = int16(ReplayVehicle_U16(bytes, motion + 18));
            sample.speed = motionMagnitude == -32768 ? 0.0f : Math::Exp(float(motionMagnitude) / 1000.0f) * 3.6f;
            if (sample.speed > 2000.0f) return null;
            sample.forward = (float(ReplayVehicle_U16(bytes, state)) * (11000.0f / 65535.0f) - 1000.0f) * 3.6f;
            sample.lateral = (float(ReplayVehicle_U16(bytes, state + 2)) * (2000.0f / 65535.0f) - 1000.0f) * 3.6f;
            sample.rpm = float(ReplayVehicle_U16(bytes, state + 4)) * (30000.0f / 65535.0f);
            sample.turbo = bytes[state + 21] != 0;
            sample.rotations[0] = ReplayVehicle_U16(bytes, state + 6);
            sample.rotations[1] = ReplayVehicle_U16(bytes, state + 8);
            sample.rotations[2] = ReplayVehicle_U16(bytes, state + 12);
            sample.rotations[3] = ReplayVehicle_U16(bytes, state + 10);
            uint flags = bytes[state + 33];
            sample.ground = ((bytes[state + 32] >> 7) & 1) | (flags & 2) |
                ((flags & 32) >> 3) | (flags & 8);
            sample.sliding = ((bytes[state + 32] >> 6) & 1) | ((flags & 1) << 1) |
                ((flags & 16) >> 2) | ((flags & 4) << 1);
            result.InsertLast(sample);
        }
        offset += length;
        if (fixedStep != 0) time += period;
    }
    return result;
}

float ReplayVehicle_WheelDelta(ReplayVehicleSample@ sample, ReplayVehicleSample@ previous, uint wheel) {
    int16 ticks = int16(int(sample.rotations[wheel]) - int(previous.rotations[wheel]));
    return float(ticks) * (1608.495f / 65535.0f);
}

float ReplayVehicle_CalibrateWheels(const array<ReplayVehicleSample@> &in rows) {
    array<float> observations;
    int lastAccepted = -250;
    for (uint i = 1; i < rows.Length && observations.Length < 96; i++) {
        if ((i & 511) == 511) yield();
        auto sample = rows[i], previous = rows[i - 1];
        int dt = sample.time - previous.time;
        float forward = (sample.forward + previous.forward) * 0.5f;
        if (sample.time - lastAccepted < 250 || dt < 30 || dt > 150 || forward < 40 || forward > 550 ||
            (sample.ground & previous.ground & 3) != 3 || Math::Abs(sample.lateral) > forward * 0.05f ||
            Math::Abs(sample.forward - previous.forward) > forward * 0.04f) continue;
        float left = ReplayVehicle_WheelDelta(sample, previous, 0);
        float right = ReplayVehicle_WheelDelta(sample, previous, 1);
        float angle = (left + right) * 0.5f;
        if (angle <= 0 || Math::Abs(left - right) > angle * 0.1f) continue;
        float scale = forward * float(dt) / (angle * 1000.0f);
        if (scale < 0.5f || scale > 3.0f) continue;
        observations.InsertLast(scale);
        lastAccepted = sample.time;
    }
    if (observations.Length < 8) return 0.0f;
    observations.SortAsc();
    uint count = observations.Length;
    float median = observations[count / 2];
    return observations[count * 3 / 4] - observations[count / 4] <= median * 0.12f ? median : 0.0f;
}

const array<float> ReplayGearCanyon = {110.0f, 66.0f, 47.8f, 35.8f, 27.3f, 19.3f};
const array<float> ReplayGearValley = {94.4f, 67.2f, 47.1f, 33.6f, 24.2f};
const array<float> ReplayGearLagoon = {85.8f, 61.0f, 45.7f, 34.7f, 26.1f, 19.7f};
#if TURBO
const array<float> ReplayGearStadium = {120.5f, 81.0f, 61.8f, 48.1f, 37.1f, 30.2f, 24.2f, 18.1f};

const array<float>@ ReplayVehicle_GearRatios(const string &in model) {
    auto map = CurrentMap();
    if (map is null) return null;
    string environment = map.CollectionName;
    if (environment == "Canyon") return ReplayGearCanyon;
    if (environment == "Stadium") return ReplayGearStadium;
    if (environment == "Valley") return ReplayGearValley;
    if (environment == "Lagoon") return ReplayGearLagoon;
    return null;
}
#else
const array<float> ReplayGearStadium = {102.0f, 61.2f, 44.5f, 30.7f, 23.7f};
const array<float> ReplayGearBay = {71.5f, 61.2f, 44.5f, 30.7f, 23.7f};
const array<float> ReplayGearDesert = {97.0f, 69.5f, 48.9f, 38.2f, 30.2f};
const array<float> ReplayGearRally = {116.1f, 98.2f, 72.8f, 56.6f, 45.7f};
const array<float> ReplayGearSnow = {122.0f, 86.6f, 62.7f, 46.2f, 36.4f};
const array<float> ReplayGearIsland = {74.4f, 38.8f, 22.2f, 16.8f};
const array<float> ReplayGearCoast = {0.0f, 110.9f, 83.4f, 65.4f, 55.8f};
const array<float> ReplayGearTraffic = {100.7f, 66.8f, 47.0f, 33.5f, 24.2f};

const array<float>@ ReplayVehicle_GearRatios(const string &in model) {
    string car = BaseName(model).ToLower();
    if (car.EndsWith(".item.gbx")) car = car.SubStr(0, car.Length - 9);
    if (car == "canyoncar" || car == "canyonvehicle") return ReplayGearCanyon;
    if (car == "valleycar" || car == "valleyvehicle") return ReplayGearValley;
    if (car == "lagooncar") return ReplayGearLagoon;
    if (car == "stadiumcar") return ReplayGearStadium;
    if (car == "baycar" || car == "baycarnew") return ReplayGearBay;
    if (car == "desertcar") return ReplayGearDesert;
    if (car == "rallycar") return ReplayGearRally;
    if (car == "snowcar") return ReplayGearSnow;
    if (car == "islandcar") return ReplayGearIsland;
    if (car == "coastcar") return ReplayGearCoast;
    if (car == "trafficcar") return ReplayGearTraffic;
    return null;
}
#endif

void ReplayVehicle_Add(ReplayGbxBody@ body, ReplayGbxGhostSpan@ span, Json::Value@ run, uint finish) {
    auto ratios = ReplayVehicle_GearRatios(span.model);
    auto decoded = ReplayZlib_Decode(body, span.start + 16, body.U32(span.start + 12), body.U32(span.start + 8));
    if (decoded is null) return;
    auto rows = ReplayVehicle_Read(decoded.output, finish);
    if (rows is null || rows.IsEmpty()) return;
    @decoded = null;

    float wheelScale = ReplayVehicle_CalibrateWheels(rows);
    uint stride = Math::Max(uint(1), uint((rows.Length + 23999) / 24000));
    auto vehicle = Json::Array();
    uint lastGear = 0;
    int lastCoupled = -1000;
    for (uint i = 0; i < rows.Length; i++) {
        if ((i & 511) == 511) yield();
        auto sample = rows[i];
        bool keep = i % stride == 0 || i + 1 == rows.Length;
        Json::Value@ row;
        if (keep) {
            @row = Json::Object();
            row["timeMs"] = sample.time;
            row["speed"] = sample.speed;
            row["rpm"] = sample.rpm;
            row["turbo"] = sample.turbo;
            row["wheelContact"] = sample.ground;
            row["wheelSliding"] = sample.sliding;
        }
        if (keep && i > 0 && wheelScale > 0 && sample.forward >= 20 && rows[i - 1].forward >= 20) {
            auto previous = rows[i - 1];
            int dt = sample.time - previous.time;
            uint grounded = previous.ground & sample.ground;
            if (dt >= 30 && dt <= 150 && grounded != 0) {
                float scale = wheelScale * 2000.0f / (float(dt) * (sample.forward + previous.forward));
                uint packed = 0;
                for (uint wheel = 0; wheel < 4; wheel++) {
                    uint slip = (grounded & (1 << wheel)) == 0 ? 255
                        : uint(Math::Clamp(Math::Abs(ReplayVehicle_WheelDelta(sample, previous, wheel) * scale - 1) * 100, 0.0f, 254.0f) + 0.5f);
                    packed |= slip << (8 * wheel);
                }
                row["wheelSlip"] = packed;
            }
        }
        // Road coupling yields an estimate. Hold the last grounded gear briefly
        // through airtime or a slide rather than interpreting free RPM as a shift.
        uint gear = 0;
        float confidence = 0;
        if (sample.speed < 8 && sample.ground != 0) {
            gear = 1;
            confidence = 55;
        } else if (ratios !is null && sample.ground != 0 && sample.forward >= 25 && sample.rpm >= 2000
            && Math::Abs(sample.lateral) < sample.forward * 0.23f) {
            float observed = sample.rpm / sample.forward;
            float best = 0.16f, second = 0.40f;
            for (uint g = 0; g < ratios.Length; g++) {
                if (ratios[g] <= 0.0f) continue;
                float error = Math::Abs(observed / ratios[g] - 1.0f);
                if (error < best) { second = best; best = error; gear = g + 1; }
                else second = Math::Min(second, error);
            }
            if (gear > 0 && second - best >= 0.045f) confidence = 65.0f - 200.0f * best;
            else gear = 0;
        }
        if (gear > 0) {
            lastGear = gear;
            lastCoupled = sample.time;
        } else if (sample.time - lastCoupled <= 900) {
            gear = lastGear;
            confidence = 22;
        }
        if (keep && gear > 0) {
            row["estimatedGear"] = gear;
            row["gearConfidence"] = confidence;
        }
        if (keep) vehicle.Add(row);
    }
    run["vehicle"] = vehicle;
    if (stride > 1) run["vehicleMaxAge"] = Math::Min(1000, rows[rows.Length - 1].time * int(stride) / int(rows.Length) + 150);
    ReplayTrace("Decoded replay vehicle telemetry | finish ms " + finish + " | samples " + vehicle.Length);
}
#endif

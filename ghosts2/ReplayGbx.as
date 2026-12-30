#if MP4 || TURBO
// GBX body decoding for local replays and ghosts. This reader accepts only binary
// v6 files without external nodes, the form used by the supported solo replays.
const uint ReplayGbxMaxBytes = 32 * 1024 * 1024;

class ReplayGbxBody {
    array<uint8> bytes;
    uint classId;

    uint U32(uint offset) const {
        return uint(bytes[offset]) | (uint(bytes[offset + 1]) << 8)
            | (uint(bytes[offset + 2]) << 16) | (uint(bytes[offset + 3]) << 24);
    }

    string TextAt(uint offset, uint length) const {
        MemoryBuffer buffer;
        for (uint i = 0; i < length; i++) buffer.Write(bytes[offset + i]);
        buffer.Seek(0);
        return buffer.ReadString(length);
    }
}

class ReplayLzoReader {
    MemoryBuffer@ source;
    ReplayGbxBody@ body;
    uint written;
    uint nextYield = 16384;

    ReplayLzoReader(MemoryBuffer@ data, uint size) {
        @source = data;
        @body = ReplayGbxBody();
        body.bytes.Resize(size);
    }

    uint Remaining() const { return source.GetSize() - source.GetPosition(); }

    uint Extended(uint baseLength) {
        uint length = baseLength;
        while (Remaining() > 0 && length <= ReplayGbxMaxBytes) {
            uint value = source.ReadUInt8();
            if (value != 0) return length + value;
            length += 255;
        }
        return ReplayGbxMaxBytes + 1;
    }

    void Slice() {
        if (written < nextYield) return;
        nextYield = written + 16384;
        yield();
    }

    bool Literals(uint count) {
        if (count > Remaining() || count > body.bytes.Length - written) return false;
        for (uint i = 0; i < count; i++) {
            body.bytes[written++] = source.ReadUInt8();
            Slice();
        }
        return true;
    }

    bool Match(uint distance, uint count) {
        if (distance == 0 || distance > written || count > body.bytes.Length - written) return false;
        for (uint i = 0; i < count; i++) {
            body.bytes[written] = body.bytes[written - distance];
            written++;
            Slice();
        }
        return true;
    }

    // Classic LZO1X command stream, as used by the GBX body. The preceding
    // literal count selects the meaning of the short match commands.
    ReplayGbxBody@ Decode() {
        if (Remaining() < 3) return null;
        uint literalState = 0;
        uint first = source.ReadUInt8();
        if (first > 17) {
            uint count = first - 17;
            if (!Literals(count)) return null;
            literalState = Math::Min(count, 4);
        } else source.Seek(0);

        while (Remaining() > 0) {
            uint command = source.ReadUInt8();
            if (command < 16 && literalState == 0) {
                uint count = command == 0 ? Extended(18) : command + 3;
                if (!Literals(count)) return null;
                literalState = 4;
                continue;
            }

            uint distance, count, tail;
            if (command < 16 || command >= 64) {
                if (Remaining() < 1) return null;
                uint offset = source.ReadUInt8();
                tail = command & 3;
                if (command >= 64) {
                    distance = 1 + ((command >> 2) & 7) + 8 * offset;
                    count = 1 + (command >> 5);
                } else {
                    distance = 1 + (command >> 2) + 4 * offset;
                    count = 2;
                    if (literalState == 4) {
                        distance += 2048;
                        count = 3;
                    }
                }
            } else {
                bool farMatch = command < 32;
                uint lengthBits = farMatch ? 7 : 31;
                uint shortLength = command & lengthBits;
                count = shortLength == 0 ? Extended(lengthBits + 2) : shortLength + 2;
                if (Remaining() < 2) return null;
                uint encoded = source.ReadUInt16();
                tail = encoded & 3;
                distance = encoded >> 2;
                if (farMatch) {
                    distance += (command & 8) * 2048;
                    if (distance == 0)
                        return count == 3 && written == body.bytes.Length && Remaining() == 0 ? body : null;
                    distance += 16384;
                } else distance++;
            }

            if (!Match(distance, count) || !Literals(tail)) return null;
            literalState = tail;
        }
        return null;
    }
}

ReplayGbxBody@ ReplayGbx_ReadBody(const string &in path, bool ghostOnly = false) {
    try {
        IO::File file(path, IO::FileMode::Read);
        uint size = file.Size();
        if (size < 25 || size > ReplayGbxMaxBytes || file.Read(3).ReadString(3) != "GBX") return null;
        auto format = file.Read(10);
        if (format.ReadUInt16() != 6 || format.ReadUInt8() != 66) return null;
        format.ReadUInt8(); // Reference table compression marker.
        uint compression = format.ReadUInt8();
        format.ReadUInt8();
        uint classId = format.ReadUInt32();
        if (classId != 0x03092000 && (ghostOnly || classId != 0x03093000)) return null;
        uint headerSize = file.Read(4).ReadUInt32();
        if (headerSize > size - 25) return null;
        file.SetPos(17 + headerSize);
        auto references = file.Read(8);
        references.ReadUInt32(); // Node count.
        if (references.ReadUInt32() != 0) return null;
        if (compression == 67) {
            if (size - file.Pos() < 8) return null;
            auto lengths = file.Read(8);
            uint decoded = lengths.ReadUInt32();
            uint stored = lengths.ReadUInt32();
            if (decoded == 0 || decoded > ReplayGbxMaxBytes || stored != size - file.Pos()) return null;
            auto reader = ReplayLzoReader(file.Read(stored), decoded);
            auto body = reader.Decode();
            if (body !is null) body.classId = classId;
            return body;
        }
        if (compression != 85) return null;
        auto raw = file.Read(size - file.Pos());
        ReplayGbxBody body;
        body.classId = classId;
        body.bytes.Resize(raw.GetSize());
        for (uint i = 0; i < body.bytes.Length; i++) {
            body.bytes[i] = raw.ReadUInt8();
            if ((i & 16383) == 16383) yield();
        }
        return body;
    } catch { return null; }
}

class ReplayGbxGhostSpan {
    uint start;
    uint end;
    uint timeMs;
    uint eventsMs;
    string login;
    string mapUid;
    string model;
    uint identityEnd;
}

// The supported ghost objects contain one base sample stream, followed by
// length-delimited metadata and a small set of the older fixed-layout fields.
// Reject unfamiliar layouts before handing anything to the game's loader.
ReplayGbxGhostSpan@ ReplayGbx_ReadGhost(ReplayGbxBody@ body, uint start) {
    uint size = body.bytes.Length;
    if (size - start < 16 || body.U32(start) != 0x0303F006 || body.U32(start + 4) != 1) return null;
    uint samplesStored = body.U32(start + 12);
    if (body.U32(start + 8) > ReplayGbxMaxBytes || samplesStored > size - start - 16) return null;
    uint position = start + 16 + samplesStored;
    bool hasIdentity = false;
    ReplayGbxGhostSpan ghost;
    ghost.start = start;
    for (uint i = 0; i < 128 && size - position >= 4; i++) {
        uint chunk = body.U32(position);
        if (chunk == 0xFACADE01) {
            ghost.end = position + 4;
            if (!hasIdentity) return null;
            return ghost;
        }
        if (size - position >= 12 && body.U32(position + 4) == 0x534B4950) {
            uint length = body.U32(position + 8);
            position += 12;
            if (length > size - position) return null;
            if (chunk == 0x03092000 && length >= 8) {
                hasIdentity = true;
                if (body.U32(position) == 2) {
                    ghost.identityEnd = position + length;
                    if (length >= 16 && body.U32(position + 4) == 3) {
                        uint token = body.U32(position + 8);
                        uint modelLength = body.U32(position + 12);
                        if ((token == 0x40000000 || token == 0x80000000) && modelLength <= 128
                            && modelLength <= length - 16)
                            ghost.model = body.TextAt(position + 16, modelLength);
                    }
                }
            }
            if (chunk == 0x03092005 && length == 4) ghost.timeMs = body.U32(position);
            if (chunk == 0x03092025 && length >= 8) ghost.eventsMs = body.U32(position + 4);
            position += length;
            continue;
        }
        position += 4;
        uint length = 0;
        if (chunk == 0x0309200C || chunk == 0x0309200E) {
            length = 4;
        } else if (chunk == 0x0309201C) {
            length = 32;
        } else if (chunk == 0x0309200F || chunk == 0x03092010) {
            if (size - position < 4) return null;
            if (chunk == 0x03092010) {
                uint token = body.U32(position);
                position += 4;
                if (token != 0x40000000 && token != 0x80000000) continue;
                if (size - position < 4) return null;
            }
            length = body.U32(position);
            position += 4;
            if (length > 256 || length > size - position) return null;
            if (chunk == 0x0309200F) ghost.login = body.TextAt(position, length);
            else ghost.mapUid = body.TextAt(position, length);
        } else return null;
        if (length > size - position) return null;
        position += length;
    }
    return null;
}

ReplayGbxGhostSpan@ ReplayGbx_SelectGhost(ReplayGbxBody@ body, uint timeMs) {
    if (body is null || body.bytes.Length < 20) return null;
    if (body.classId == 0x03092000) {
        auto ghost = ReplayGbx_ReadGhost(body, 0);
        return ghost !is null && (timeMs == 0 || ghost.timeMs == timeMs) ? ghost : null;
    }
    ReplayGbxGhostSpan@ match;
    for (uint i = 4; i < body.bytes.Length - 16; i++) {
        if ((i & 32767) == 32767) yield();
        if (body.bytes[i] != 6 || body.U32(i) != 0x0303F006 || body.U32(i - 4) != 0x03092000) continue;
        auto ghost = ReplayGbx_ReadGhost(body, i);
        if (ghost is null) continue;
        if (timeMs == 0 || ghost.timeMs == timeMs) {
            if (match !is null) return null;
            @match = ghost;
        }
        i = ghost.end - 1;
    }
    return match;
}

MemoryBuffer@ ReplayGbx_ExportGhost(ReplayGbxBody@ body, ReplayGbxGhostSpan@ ghost) {
    if (ghost is null) return null;
    MemoryBuffer output;
    // GBX v6, uncompressed binary Ghost.Gbx with an empty user header and
    // an empty external node table. Embedded ghost chunks stay byte-for-byte.
    output.Write("GBX");
    output.Write(uint16(6));
    output.Write("BUUR");
    output.Write(uint(0x03092000));
    output.Write(uint(0));
    output.Write(uint(1));
    output.Write(uint(0));
    for (uint i = ghost.start; i < ghost.end; i++) {
        output.Write(body.bytes[i]);
        if ((i & 16383) == 16383) yield();
    }
    output.Seek(0);
    return output;
}

#if TURBO
class TurboReplayCacheFile {
    string path;
    int64 modified;
    int opCmp(const TurboReplayCacheFile &in other) const {
        if (modified == other.modified) return 0;
        return modified > other.modified ? -1 : 1;
    }
}

Json::Value@ ReplayGbx_ReadTurboCache(PluginGhost@ tracked, const string &in mapUid) {
    string cacheRoot = "C:/ProgramData/TrackmaniaTurbo/Cache";
    array<TurboReplayCacheFile@> candidates;
    if (IO::FolderExists(cacheRoot)) {
        auto paths = IO::IndexFolder(cacheRoot, false);
        for (uint i = 0; i < paths.Length; i++) {
            if ((i & 127) == 127) {
                yield();
                if (CurrentMapUid() != mapUid || !g_specActive || tracked.instId != g_specInstId) return null;
            }
            if (!paths[i].ToLower().EndsWith(".gbx")) continue;
            TurboReplayCacheFile candidate;
            candidate.path = paths[i];
            try { candidate.modified = IO::FileModifiedTime(candidate.path); } catch { continue; }
            candidates.InsertLast(candidate);
        }
        candidates.SortAsc();
    }
    array<string> pathsToRead;
    string saveRoot = IO::FromUserGameFolder("");
    if (IO::FolderExists(saveRoot)) {
        auto profiles = IO::IndexFolder(saveRoot, false);
        for (uint i = 0; i < profiles.Length; i++) {
            string folder = NormalizeDir(profiles[i]) + "MapsGhosts";
            if (!IO::FolderExists(folder)) continue;
            auto saved = IO::IndexFolder(folder, false);
            for (uint j = 0; j < saved.Length && pathsToRead.Length < 128; j++) {
                if (saved[j].ToLower().EndsWith(".ghost.gbx")) pathsToRead.InsertLast(saved[j]);
            }
        }
    }
    for (uint i = 0; i < Math::Min(uint(candidates.Length), uint(160)); i++)
        pathsToRead.InsertLast(candidates[i].path);

    for (uint i = 0; i < pathsToRead.Length; i++) {
        if (CurrentMapUid() != mapUid || !g_specActive || tracked.instId != g_specInstId) return null;
        auto body = ReplayGbx_ReadBody(pathsToRead[i], true);
        if (body !is null && body.classId == 0x03092000) {
            auto span = ReplayGbx_SelectGhost(body, tracked.raceTime);
            if (span !is null && span.login == tracked.ghostLogin && span.mapUid == mapUid
                && span.eventsMs == tracked.nativeInputDuration
                && ReplayGbx_ContextMatches(body, span, tracked.nativeInputContext)) {
                auto run = ReplayGbx_ReadRun(body, tracked.raceTime, span);
                if (run !is null) return run;
            }
        }
        yield();
    }
    return null;
}

bool ReplayGbx_ContextMatches(ReplayGbxBody@ body, ReplayGbxGhostSpan@ span, const string &in context) {
    // RecordingContext is the final length-prefixed string of the v2 identity chunk.
    uint length = context.Length;
    if (length > 256 || span.identityEnd < span.start + length + 4) return false;
    uint at = span.identityEnd - length - 4;
    return body.U32(at) == length && (length == 0 || body.TextAt(at + 4, length) == context);
}
#endif

class ReplayGbxEvent {
    int ms;
    uint action;
    uint value;
    uint sequence;

    int opCmp(const ReplayGbxEvent &in other) const {
        if (ms != other.ms) return ms < other.ms ? -1 : 1;
        return sequence == other.sequence ? 0 : (sequence < other.sequence ? -1 : 1);
    }
}

const array<string> ReplayGbxActionNames = {"Steer", "SteerLeft", "SteerRight", "Accelerate",
    "AccelerateReal", "Brake", "BrakeReal"};

float ReplayGbxAnalog(uint raw) {
    uint direction = (raw >> 16) & 255;
    int magnitude = int(raw & 65535);
    if (direction == 255) return float(magnitude - 65536) / 65536.0f;
    if (direction == 1) return 1.0f;
    return Math::Min(1.0f, float(magnitude * int(direction + 1)) / 65536.0f);
}

array<ReplayGbxEvent@>@ ReplayGbx_ReadControls(ReplayGbxBody@ body, uint offset, uint end, uint expectedMs) {
    if (end - offset < 24 || body.U32(offset) > 1) return null;
    uint duration = body.U32(offset + 4);
    if (duration == 0 || duration > 24 * 60 * 60 * 1000 || (expectedMs != 0 && duration != expectedMs)
        || body.U32(offset + 8) != 0) return null;
    uint count = body.U32(offset + 12);
    if (count == 0 || count > 32) return null;
    offset += 16;
    array<int> actions;
    for (uint i = 0; i < count; i++) {
        if (end - offset < 8 || body.U32(offset) != 0x40000000) return null;
        uint length = body.U32(offset + 4);
        offset += 8;
        if (length == 0 || length > 64 || length > end - offset) return null;
        actions.InsertLast(ReplayGbxActionNames.Find(body.TextAt(offset, length)));
        offset += length;
    }
    if (end - offset < 8) return null;
    uint eventsCount = body.U32(offset);
    offset += 8; // Event count and recorder capacity.
    if (eventsCount == 0 || eventsCount > 250000 || eventsCount > (end - offset) / 9) return null;
    array<ReplayGbxEvent@> events;
    for (uint i = 0; i < eventsCount; i++, offset += 9) {
        uint action = body.bytes[offset + 4];
        if (action >= actions.Length) return null;
        if (actions[action] < 0) continue;
        int ms = int(body.U32(offset)) - 100000;
        if (ms < -60000 || ms > int(duration) + 10000) return null;
        ReplayGbxEvent event;
        event.ms = ms;
        event.action = uint(actions[action]);
        event.value = body.U32(offset + 5);
        event.sequence = i;
        events.InsertLast(event);
        if ((i & 2047) == 2047) yield();
    }
    if (events.IsEmpty()) return null;
    events.SortAsc();
    return events;
}

Json::Value@ ReplayGbx_ReadRun(ReplayGbxBody@ body, uint finish, ReplayGbxGhostSpan@ span = null,
    const string &in path = "", const string &in mapUid = "") {
    if (body is null || finish == 0 || finish > 24 * 60 * 60 * 1000) return null;
    if (span is null) @span = ReplayGbx_SelectGhost(body, finish);
    auto run = ReplayGbx_ReadInputs(body, finish, span);
    if (span is null) return run;
    if (run is null) {
        @run = Json::Object();
        run["timeMs"] = finish;
        run["inputs"] = Json::Array();
    }
    if (span.model.Length > 0) run["playerModel"] = span.model;
    try { ReplayVehicle_Add(body, span, run, finish); }
    catch { warn("Could not decode the vehicle telemetry from this replay."); }
    if (path.Length > 0) ReplayGear_ReadSidecar(run, path, mapUid, span);
    if (run.HasKey("capturedGears")) return run;
    return run["inputs"].Length > 0 || run.HasKey("vehicle") ? run : null;
}

Json::Value@ ReplayGbx_ReadInputs(ReplayGbxBody@ body, uint finishMs, ReplayGbxGhostSpan@ span) {
    if (body is null || body.bytes.Length < 36 || finishMs == 0 || finishMs > 24 * 60 * 60 * 1000) return null;
    array<ReplayGbxEvent@>@ events;
    uint startAt = span is null ? 0 : span.start + 16 + body.U32(span.start + 12);
    uint limit = span is null ? uint(body.bytes.Length) : span.end;
    uint recordedDuration = span is null ? 0 : span.eventsMs;
    uint inputEnd = 0;
    for (uint i = startAt; i + 12 <= limit; i++) {
        if ((i & 32767) == 32767) yield();
        // The skippable CGameCtnGhost chunk gives us an independent bound for every control event.
        if (body.bytes[i] != 0x25 || body.U32(i) != 0x03092025 || body.U32(i + 4) != 0x534B4950) continue;
        uint length = body.U32(i + 8);
        uint start = i + 12;
        if (length > limit - start) return null;
        auto found = ReplayGbx_ReadControls(body, start, start + length, recordedDuration);
        if (found !is null) {
            if (events !is null) return null;
            inputEnd = body.U32(start + 4);
            @events = found;
        }
        i += 11 + length;
    }
    if (events is null) return null;

    array<uint> spikes((finishMs + 999) / 1000);
    float steer = 0, throttle = 0, brake = 0, previousSteer = 0;
    int previousDirection = 0;
    bool leftHeld = false, rightHeld = false, gasHeld = false, brakeHeld = false;
    auto samples = Json::Array();
    for (uint i = 0; i < events.Length; i++) {
        if ((i & 1023) == 1023) yield();
        auto event = events[i];
        switch (event.action) {
            case 0: {
#if TURBO
                // Turbo's packed steering uses the same right-positive sign as
                // the HUD after decoding the magnitude. Match existing replay caches.
                steer = ReplayGbxAnalog(event.value);
#else
                steer = -ReplayGbxAnalog(event.value);
#endif
                // Multiple samples at one timestamp contribute a single change.
                if (i + 1 < events.Length && events[i + 1].ms == event.ms && events[i + 1].action == 0) break;
                float delta = steer - previousSteer;
                previousSteer = steer;
                if (event.ms < 0 || uint(event.ms) >= finishMs || Math::Abs(delta) < 2000.0f / 65536.0f) break;
                int direction = delta > 0 ? 1 : -1;
                if (previousDirection != 0 && direction != previousDirection) spikes[uint(event.ms) / 1000]++;
                previousDirection = direction;
                break;
            }
            case 1: leftHeld = event.value != 0; break;
            case 2: rightHeld = event.value != 0; break;
            case 3: gasHeld = event.value != 0; break;
            case 4: throttle = Math::Clamp(ReplayGbxAnalog(event.value), 0.0f, 1.0f); break;
            case 5: brakeHeld = event.value != 0; break;
            case 6: brake = Math::Clamp(ReplayGbxAnalog(event.value), 0.0f, 1.0f); break;
        }
        if (i + 1 < events.Length && events[i + 1].ms == event.ms) continue;
        float left = leftHeld ? 1.0f : Math::Max(0.0f, -steer);
        float right = rightHeld ? 1.0f : Math::Max(0.0f, steer);
        auto sample = Json::Object();
        sample["timeMs"] = event.ms;
        sample["steer"] = right - left;
        sample["throttle"] = gasHeld ? 1.0f : throttle;
        sample["brake"] = brakeHeld ? 1.0f : brake;
        if (left > 0 && right > 0) {
            sample["left"] = left;
            sample["right"] = right;
        }
        samples.Add(sample);
    }
    auto run = Json::Object();
    run["timeMs"] = finishMs;
    run["inputEndMs"] = inputEnd;
    run["steeringNormalized"] = true;
    run["inputs"] = samples;
    auto counts = Json::Array();
    bool hasAnalogSteering = false;
    for (uint i = 0; i < events.Length; i++) {
        if (events[i].action != 0) continue;
        hasAnalogSteering = true;
        break;
    }
    if (hasAnalogSteering) {
        for (uint i = 0; i < spikes.Length; i++) counts.Add(Json::Value(spikes[i]));
    }
    run["spikes"] = counts;
    return run;
}
#endif

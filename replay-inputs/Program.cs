using System.Text.Json;
using System.Text.Json.Serialization;
using GBX.NET;
using GBX.NET.Engines.Game;
using GBX.NET.Engines.Scene;
using GBX.NET.Extensions;
using GBX.NET.Inputs;
using GBX.NET.LZO;
using System.IO.Compression;
using System.Security.Cryptography;
using System.Text;

Gbx.LZO = new Lzo();
Gbx.ZLib = new ReplayZLib();
var jsonOptions = new JsonSerializerOptions { PropertyNamingPolicy = JsonNamingPolicy.CamelCase };
const int vehicleSchemaVersion = 7;
if (args.Length == 2 && args[0] == "--serve-turbo")
    return TurboSavedReplayServer.Run(args[1]);

if (args.Length == 2 && args[0] == "--watch")
{
    string storage = Path.TrimEndingDirectorySeparator(Path.GetFullPath(args[1]));
    string watcherKey = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(storage.ToUpperInvariant())));
    using var watcher = new Mutex(true, "slopReplay.ReplayInputs." + watcherKey, out bool started);
    if (!started) return 0;
    string incoming = Path.Combine(storage, "incoming-replays");
    Directory.CreateDirectory(incoming);
    var completed = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
    while (true)
    {
        foreach (string file in Directory.EnumerateFiles(incoming, "*.Replay.Gbx", SearchOption.AllDirectories))
        {
            string uid = Path.GetFileName(Path.GetDirectoryName(file)) ?? "";
            if (!ValidUid(uid)) continue;
            string token = Path.GetFileNameWithoutExtension(Path.GetFileNameWithoutExtension(file));
            if (!ValidUid(token)) continue;
            string destination = Path.Combine(storage, "leaderboard-inputs", uid, token + ".json");
            if (completed.Contains(file)) continue;
            if (HasVehicleCache(destination, vehicleSchemaVersion))
            {
                completed.Add(file);
                continue;
            }
            try
            {
                var gbx = Gbx.Parse(file);
                var ghosts = gbx.Node switch
                {
                    CGameCtnReplayRecord replay when replay.MapInfo?.Id == uid => replay.Ghosts ?? [],
                    CGameCtnGhost ghost => [ghost],
                    _ => []
                };
                bool upgrading = File.Exists(destination);
                WriteRuns(destination, ExtractRuns(ghosts, vehicleSchemaVersion), jsonOptions);
                if (upgrading) Thread.Sleep(100);
            }
            catch (Exception error)
            {
                Console.Error.WriteLine($"Leaderboard replay {token}: {error.Message}");
                WriteRuns(destination, [], jsonOptions);
            }
            completed.Add(file);
        }
        Thread.Sleep(1000);
    }
}

if (args.Length != 2)
{
    Console.Error.WriteLine("Usage: ReplayInputs <replay file or folder> <cache folder>");
    Console.Error.WriteLine("       ReplayInputs --watch <slopReplay++ plugin storage folder>");
    return 2;
}

bool scan = Directory.Exists(args[0]);
if (!scan && !File.Exists(args[0]))
{
    Console.Error.WriteLine("Replay path does not exist.");
    return 2;
}

var replays = scan
    ? Directory.EnumerateFiles(args[0], "*.Replay.Gbx", SearchOption.AllDirectories)
    : new[] { args[0] };
var maps = new Dictionary<string, List<RecordedRun>>(StringComparer.Ordinal);
int failures = 0;
foreach (var path in replays)
{
    try
    {
        var replay = Gbx.ParseNode<CGameCtnReplayRecord>(path);
        string? mapUid = replay.MapInfo?.Id;
        if (mapUid is null || !ValidUid(mapUid))
            continue;

        foreach (var run in ExtractRuns(replay.Ghosts ?? [], vehicleSchemaVersion))
        {
            if (!maps.TryGetValue(mapUid, out var runs)) maps[mapUid] = runs = [];
            if (!runs.Any(previous => previous.Login == run.Login && previous.TimeMs == run.TimeMs
                && previous.Nickname == run.Nickname && previous.Inputs.SequenceEqual(run.Inputs)))
                runs.Add(run);
        }
    }
    catch (Exception error)
    {
        failures++;
        Console.Error.WriteLine($"{Path.GetFileName(path)}: {error.Message}");
    }
}

foreach (var (uid, runs) in maps)
    WriteRuns(Path.Combine(args[1], uid + ".json"), runs, jsonOptions);

Console.WriteLine($"{maps.Values.Sum(runs => runs.Count)} run(s), {maps.Count} map(s), {failures} unreadable file(s).");
return maps.Count > 0 ? 0 : 1;

static bool ValidUid(string value) =>
    value.Length is > 0 and <= 64 && value.All(c => char.IsAsciiLetterOrDigit(c) || c is '_' or '-');

static bool HasVehicleCache(string path, int schemaVersion)
{
    if (!File.Exists(path)) return false;
    try
    {
        using var input = File.OpenRead(path);
        using var json = JsonDocument.Parse(input);
        return json.RootElement.ValueKind == JsonValueKind.Array
            && json.RootElement.EnumerateArray().All(run => run.ValueKind == JsonValueKind.Object
                && run.TryGetProperty("vehicle", out var vehicle) && vehicle.ValueKind == JsonValueKind.Array
                && run.TryGetProperty("vehicleSchemaVersion", out var version)
                && version.ValueKind == JsonValueKind.Number && version.TryGetInt32(out int schema) && schema == schemaVersion
                && run.TryGetProperty("steeringNormalized", out var normalized) && normalized.ValueKind == JsonValueKind.True);
    }
    catch (JsonException)
    {
        return false;
    }
}

static IEnumerable<RecordedRun> ExtractRuns(IEnumerable<CGameCtnGhost> ghosts, int schemaVersion)
{
    foreach (var ghost in ghosts)
    {
        int raceTime = ghost.RaceTime?.TotalMilliseconds ?? 0;
        if (ghost.Inputs.IsDefaultOrEmpty || raceTime <= 0) continue;
        var samples = ReadInputs(ghost, out var analogSteering);
        if (samples.Count == 0) continue;
        yield return new RecordedRun(ghost.GhostLogin ?? "", ghost.GhostNickname ?? "",
            raceTime, samples, analogSteering.Count > 0 ? CountSpikes(analogSteering, raceTime) : [],
            ReadVehicleSamples(ghost, raceTime, samples), VehicleSchemaVersion: schemaVersion, SteeringNormalized: true);
    }
}

static List<VehicleSample> ReadVehicleSamples(CGameCtnGhost ghost, int raceTime, List<InputSample> inputs)
{
    var samples = new List<VehicleSample>();
    // Optional telemetry must never prevent extraction of recorded control events.
    try
    {
        if (ghost.SampleData is not { } data) return samples;
        var ratios = ReplayGearRatios(ghost.PlayerModel, out float wheelScale);
        List<GearEvidence>? evidence = ratios.IsEmpty ? null : [];
        List<byte>? lockedBrakeGears = ghost.PlayerModel is { Id: "CanyonCar", Author: "Nadeo" } model
            && model.Collection.ToString() == "Vehicles" ? [] : null;
        int inputIndex = -1;
        CSceneVehicleCar.Sample? previousCar = null;
        foreach (var sample in data.Samples)
        {
            int time = sample.Time.TotalMilliseconds;
            if (time < 0 || time > raceTime
                || sample is not CSceneVehicleCar.Sample car) continue;
            float speed = car.VelocitySpeed;
            float rpm = car.RPM;
            if (!(speed is >= 0 and <= 2000) || !(rpm is >= 0 and <= 30000)) continue;
            if (samples.Count > 0 && time <= samples[^1].TimeMs) continue;
            samples.Add(new VehicleSample(time, speed, rpm, car.TurboStrength > 0.0f, 0, 0));
            evidence?.Add(ReadGearEvidence(car, previousCar, wheelScale));
            if (lockedBrakeGears is not null)
            {
                while (inputIndex + 1 < inputs.Count && inputs[inputIndex + 1].TimeMs <= time) inputIndex++;
                bool braking = inputIndex >= 0 && inputs[inputIndex].Brake > 0.5f && inputs[inputIndex].Throttle <= 0f;
                lockedBrakeGears.Add(braking ? ReadLockedBrakeGear(car, previousCar, ratios, wheelScale) : (byte)0);
            }
            previousCar = car;
        }
        if (evidence is not null) DecodeGearSequence(samples, evidence, ratios);
        if (lockedBrakeGears is not null) FillLockedBrakeGears(samples, lockedBrakeGears);
    }
    catch (Exception error) when (error is not OutOfMemoryException)
    {
        Console.Error.WriteLine($"Vehicle samples unavailable: {error.Message}");
    }
    return samples;
}

// The ratios are engine RPM per km/h with the drivetrain coupled. Wheel scales convert
// radians per second to equivalent km/h. Both were measured on real replay samples.
static ReadOnlySpan<float> ReplayGearRatios(Ident? model, out float wheelScale)
{
    switch (model?.Id, model?.Collection.ToString(), model?.Author)
    {
        case ("StadiumCar", "Vehicles", "Nadeo"):
            wheelScale = 1.31f;
            return [102f, 61.2f, 44.5f, 30.7f, 23.7f];
        case ("BayCarNew.Item.Gbx", "Canyon", "bigbang1112"):
            wheelScale = 1.455f;
            return [71.5f, 61.2f, 44.5f, 30.7f, 23.7f];
        case ("CanyonCar", "Vehicles", "Nadeo"):
        case ("CanyonVehicle.Item.Gbx", "Canyon", "bigbang1112"):
            wheelScale = 1.24f;
            return [110f, 66f, 47.8f, 35.8f, 27.3f, 19.3f];
        default:
            wheelScale = 0f;
            return [];
    }
}

static GearEvidence ReadGearEvidence(CSceneVehicleCar.Sample car, CSceneVehicleCar.Sample? previous, float wheelScale)
{
    float forward = car.SpeedForward;
    float rpm = car.RPM;
    bool moving = forward >= 18f && forward <= 700f;
    bool airborne = !car.RLOnGround && !car.RROnGround && !car.FLOnGround && !car.FROnGround;
    if (rpm < 2800f || !(forward is >= 25f and <= 600f) || !car.RLOnGround || !car.RROnGround)
        return new GearEvidence(moving, airborne, 0f, 0f, 0f);

    float lateral = MathF.Abs(car.SpeedSideward) * 3.6f / forward;
    float wheelSpeed = DrivenWheelSpeed(car, previous, wheelScale);
    float wheelRatio = wheelSpeed > 0f && previous is not null ? (rpm + previous.RPM) * 0.5f / wheelSpeed : 0f;
    float roadRatio = rpm / forward;
    float roadWeight = lateral <= 0.45f ? 0.62f : 0.27f;
    if (wheelSpeed > forward * 1.1f || wheelSpeed > 0f && wheelSpeed < forward * 0.9f)
        roadWeight *= 0.60f;

    return new GearEvidence(true, false, roadRatio, wheelRatio, roadWeight);
}

static float DrivenWheelSpeed(CSceneVehicleCar.Sample car, CSceneVehicleCar.Sample? previous, float wheelScale)
{
    if (previous is null || !previous.RLOnGround || !previous.RROnGround || previous.SpeedForward < 20f) return 0f;
    int dt = car.Time.TotalMilliseconds - previous.Time.TotalMilliseconds;
    if (dt is < 30 or > 150 || MathF.Abs(car.RPM - previous.RPM) > 0.15f * car.RPM) return 0f;
    float left = WheelRotationDelta(car.RLWheelRotation, previous.RLWheelRotation);
    float right = WheelRotationDelta(car.RRWheelRotation, previous.RRWheelRotation);
    float average = (left + right) * 0.5f;
    if (left <= 0f || right <= 0f || MathF.Abs(left - right) > average * 0.24f) return 0f;
    float equivalentSpeed = average * wheelScale * 1000f / dt;
    float roadSpeed = (car.SpeedForward + previous.SpeedForward) * 0.5f;
    return equivalentSpeed >= roadSpeed * 0.70f && equivalentSpeed <= roadSpeed * 1.65f ? equivalentSpeed : 0f;
}

static float WheelRotationDelta(float current, float previous)
{
    const float wrap = 256f * 2f * MathF.PI;
    float delta = current - previous;
    return delta - wrap * MathF.Round(delta / wrap);
}

static byte ReadLockedBrakeGear(CSceneVehicleCar.Sample car, CSceneVehicleCar.Sample? previous,
    ReadOnlySpan<float> ratios, float wheelScale)
{
    float forward = car.SpeedForward;
    if (previous is null || forward < 25f || forward >= previous.SpeedForward
        || MathF.Abs(car.SpeedSideward) * 3.6f > forward * 0.1f
        || !car.FLOnGround || !car.FROnGround || !car.RLOnGround || !car.RROnGround
        || !previous.FLOnGround || !previous.FROnGround || !previous.RLOnGround || !previous.RROnGround)
        return 0;
    int dt = car.Time.TotalMilliseconds - previous.Time.TotalMilliseconds;
    if (dt is < 30 or > 150) return 0;
    float left = MathF.Abs(WheelRotationDelta(car.RLWheelRotation, previous.RLWheelRotation));
    float right = MathF.Abs(WheelRotationDelta(car.RRWheelRotation, previous.RRWheelRotation));
    if (MathF.Max(left, right) * wheelScale * 1000f / dt > forward * 0.15f) return 0;

    // Stock Canyon's RPM tracks a lower road-speed ratio under sustained, straight braking
    // with the rear wheels nearly locked. Their rotation does not give a usable gear ratio.
    const float brakingRatioScale = 0.86f;
    float coupledRatio = car.RPM / (forward * brakingRatioScale);
    for (byte gear = 1; gear < ratios.Length; gear++)
        if (MathF.Abs(coupledRatio / ratios[gear] - 1f) <= 0.05f) return (byte)(gear + 1);
    return 0;
}

static void FillLockedBrakeGears(List<VehicleSample> samples, List<byte> gears)
{
    // The following sample must also agree. The HUD holds a label until the next sample,
    // so filling the last sample of a braking segment could carry it past a downshift.
    for (int i = 0; i + 1 < samples.Count; i++)
    {
        byte gear = gears[i];
        if (gear != 0 && samples[i].EstimatedGear == 0 && gears[i + 1] == gear
            && samples[i + 1].TimeMs - samples[i].TimeMs <= 150)
            samples[i] = samples[i] with { EstimatedGear = gear, GearConfidence = 45 };
    }
}

static byte DetectUpshift(List<VehicleSample> samples, List<GearEvidence> evidence, ReadOnlySpan<float> ratios,
    int i, int end)
{
    var before = samples[i - 1];
    var after = samples[i];
    if (after.Rpm > before.Rpm * 0.93f || evidence[i].RoadRatio <= 0f) return 0;
    // During an upshift the RPM can take several samples to settle. Look for two readings
    // at the next ratio while road speed stays near the pre-shift speed.
    for (byte gear = 1; gear < ratios.Length; gear++)
    {
        float oldRatio = ratios[gear - 1];
        if (evidence[i - 1].Score(oldRatio) < 0.5f || evidence[i].RoadRatio > oldRatio * 0.93f) continue;
        int aligned = 0;
        for (int j = i; j < end && samples[j].TimeMs - before.TimeMs <= 450; j++)
        {
            var reading = evidence[j];
            if (reading.RoadRatio <= 0f || MathF.Abs(samples[j].Speed - before.Speed) > before.Speed * 0.12f)
                break;
            if (MathF.Abs(reading.RoadRatio / ratios[gear] - 1f) <= 0.065f && reading.Score(ratios[gear]) >= 0.45f)
            {
                if (++aligned == 2) return (byte)(gear + 1);
            }
            else if (aligned > 0 || reading.RoadRatio < ratios[gear] * 0.94f) break;
        }
    }
    return 0;
}

static void DecodeGearSequence(List<VehicleSample> samples, List<GearEvidence> evidence, ReadOnlySpan<float> ratios)
{
    byte[] backtrack = new byte[samples.Count * ratios.Length];
    var path = new byte[samples.Count];
    var anchorConfidence = new byte[samples.Count];
    var upshifts = new byte[samples.Count];
    Span<float> previous = stackalloc float[ratios.Length];
    Span<float> current = stackalloc float[ratios.Length];

    int start = 0;
    while (start < samples.Count)
    {
        if (!evidence[start].Moving)
        {
            start++;
            continue;
        }
        int end = start + 1;
        while (end < samples.Count && evidence[end].Moving
            && samples[end].TimeMs - samples[end - 1].TimeMs <= 220
            && MathF.Abs(samples[end].Speed - samples[end - 1].Speed) <= 110f) end++;

        for (int g = 0; g < ratios.Length; g++)
            previous[g] = evidence[start].Score(ratios[g]);
        for (int i = start + 1; i < end; i++)
        {
            byte upshift = DetectUpshift(samples, evidence, ratios, i, end);
            upshifts[i] = upshift;
            float weight = Math.Clamp((samples[i].TimeMs - samples[i - 1].TimeMs) / 100f, 0.25f, 1.3f);
            for (int g = 0; g < ratios.Length; g++)
            {
                byte preceding = (byte)g;
                float best = previous[g];
                for (byte from = 0; from < ratios.Length; from++)
                {
                    if (from == g) continue;
                    // Keep the usual transition cost unless the RPM drop settled into the next gear.
                    float penalty = upshift == g + 1 && from == g - 1 && g > 0
                        ? 0.40f : 1.20f + 0.32f * (Math.Abs(from - g) - 1);
                    float candidate = previous[from] - penalty;
                    if (candidate <= best) continue;
                    best = candidate;
                    preceding = from;
                }
                current[g] = best + weight * evidence[i].Score(ratios[g]);
                backtrack[i * ratios.Length + g] = preceding;
            }
            current.CopyTo(previous);
        }

        byte gear = 0;
        for (byte g = 1; g < ratios.Length; g++)
            if (previous[g] > previous[gear]) gear = g;
        for (int i = end - 1; i >= start; i--)
        {
            path[i] = (byte)(gear + 1);
            float chosen = evidence[i].Score(ratios[gear]);
            float alternative = 0f;
            for (int g = 0; g < ratios.Length; g++)
                if (g != gear) alternative = MathF.Max(alternative, evidence[i].Score(ratios[g]));
            float confidence = chosen - alternative * 0.65f;
            if (confidence >= 0.36f)
                anchorConfidence[i] = (byte)MathF.Round(confidence * 100f);
            else if (upshifts[i] == gear + 1 && gear > 0 && backtrack[i * ratios.Length + gear] == gear - 1)
                // Confidence is low during the shift, even when later samples confirm it.
                anchorConfidence[i] = 30;
            gear = backtrack[i * ratios.Length + gear];
        }
        PublishGearSequence(samples, evidence, path, anchorConfidence, start, end);
        start = end;
    }
}

static void PublishGearSequence(List<VehicleSample> samples, List<GearEvidence> evidence,
    byte[] path, byte[] anchors, int start, int end)
{
    const int maxHoldMs = 350, maxBridgeMs = 700;
    const int maxJumpMs = 1400;
    int last = -1, next = start, jumpEnd = -1;
    for (int i = start; i < end; i++)
    {
        byte gear = path[i];
        var sample = samples[i];
        if (anchors[i] != 0)
        {
            last = i;
            samples[i] = sample with { EstimatedGear = gear, GearConfidence = anchors[i] };
            continue;
        }

        while (next < end && (next <= i || anchors[next] == 0)) next++;
        int age = last >= 0 && path[last] == gear ? sample.TimeMs - samples[last].TimeMs : int.MaxValue;
        int until = next < end && path[next] == gear ? samples[next].TimeMs - sample.TimeMs : int.MaxValue;
        long gapMs = (long)age + until;
        if (i == last + 1 && last >= 0 && next < end && gapMs is > maxBridgeMs and <= maxJumpMs
            && anchors[last] >= 50 && anchors[next] >= 50)
        {
            // Use the same gear through a jump only when the takeoff and landing readings agree.
            int j = i;
            while (j < next && evidence[j].Airborne && path[j] == gear) j++;
            if (j == next) jumpEnd = next;
        }
        int distance = Math.Min(age, until);
        int confidence;
        if (gapMs <= maxBridgeMs || age <= maxHoldMs || until <= 130)
            confidence = Math.Clamp(43 - distance / 9, 12, 42);
        else if (i < jumpEnd)
            confidence = Math.Clamp(32 - distance / 38, 12, 32);
        else continue;
        samples[i] = sample with { EstimatedGear = gear, GearConfidence = (byte)confidence };
    }
}

static void WriteRuns(string path, IEnumerable<RecordedRun> runs, JsonSerializerOptions options)
{
    Directory.CreateDirectory(Path.GetDirectoryName(path)!);
    string temporary = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
    try
    {
        using (var stream = File.Create(temporary))
            JsonSerializer.Serialize(stream, runs, options);
        File.Move(temporary, path, overwrite: true);
    }
    finally
    {
        File.Delete(temporary);
    }
}

static List<InputSample> ReadInputs(CGameCtnGhost ghost, out List<(int TimeMs, float Steer)> analogSteering)
{
    var samples = new List<InputSample>();
    analogSteering = [];
    float steer = 0, throttle = 0, brake = 0;
    foreach (var input in ghost.GetDisplayInputs().OrderBy(input => input.Time.TotalMilliseconds))
    {
        switch (input)
        {
            case Steer steering:
                steer = -steering.NormalizedValue;
                var analogSample = (input.Time.TotalMilliseconds, steer);
                if (analogSteering.Count > 0 && analogSteering[^1].TimeMs == analogSample.Item1)
                    analogSteering[^1] = analogSample;
                else analogSteering.Add(analogSample);
                break;
            case SteerLeft left: steer = left.Pressed ? -1 : (steer < 0 ? 0 : steer); break;
            case SteerRight right: steer = right.Pressed ? 1 : (steer > 0 ? 0 : steer); break;
            case AccelerateReal gas: throttle = gas.NormalizedValue; break;
            case Accelerate gas: throttle = gas.Pressed ? 1 : 0; break;
            case BrakeReal pedal: brake = pedal.NormalizedValue; break;
            case Brake pedal: brake = pedal.Pressed ? 1 : 0; break;
            default: continue;
        }
        var sample = new InputSample(input.Time.TotalMilliseconds, steer, throttle, brake);
        if (samples.Count != 0 && samples[^1].TimeMs == sample.TimeMs) samples[^1] = sample;
        else samples.Add(sample);
    }
    return samples;
}

static int[] CountSpikes(List<(int TimeMs, float Steer)> samples, int raceTime)
{
    var counts = new int[(raceTime + 999) / 1000];
    float previous = 0;
    int direction = 0;
    foreach (var sample in samples)
    {
        float delta = sample.Steer - previous;
        previous = sample.Steer;
        if (sample.TimeMs < 0 || sample.TimeMs >= raceTime || Math.Abs(delta) < 2000f / 65536f)
            continue;

        int currentDirection = Math.Sign(delta);
        if (direction != 0 && currentDirection != direction)
            counts[sample.TimeMs / 1000]++;
        direction = currentDirection;
    }
    return counts;
}

record InputSample(int TimeMs, float Steer, float Throttle, float Brake);
readonly record struct GearEvidence(bool Moving, bool Airborne, float RoadRatio, float WheelRatio, float RoadWeight)
{
    public float Score(float gearRatio)
    {
        float roadError = MathF.Abs(RoadRatio / gearRatio - 1f);
        float wheelError = MathF.Abs(WheelRatio / gearRatio - 1f);
        float road = roadError <= 0.067f ? RoadWeight * (1f - 6f * roadError) : 0f;
        float wheel = wheelError <= 0.067f ? 0.78f * (1f - 6f * wheelError) : 0f;
        return MathF.Max(road, wheel) + 0.28f * MathF.Min(road, wheel);
    }
}
record VehicleSample(int TimeMs, float Speed, float Rpm, bool Turbo,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)] byte EstimatedGear,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)] byte GearConfidence);
record RecordedRun(string Login, string Nickname, int TimeMs, List<InputSample> Inputs, int[] Spikes,
    List<VehicleSample> Vehicle, int VehicleSchemaVersion, bool SteeringNormalized);

sealed class ReplayZLib : IZLib
{
    public void Compress(Stream input, Stream output)
    {
        using var compressed = new ZLibStream(output, CompressionMode.Compress, leaveOpen: true);
        input.CopyTo(compressed);
    }

    public void Decompress(Stream input, Stream output)
    {
        using var decompressed = new ZLibStream(input, CompressionMode.Decompress, leaveOpen: true);
        decompressed.CopyTo(output);
    }

    public Stream Decompress(Stream input) => new ZLibStream(input, CompressionMode.Decompress);
}


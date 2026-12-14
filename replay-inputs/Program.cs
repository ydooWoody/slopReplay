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
const int vehicleSchemaVersion = 3;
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
        var samples = ReadInputs(ghost);
        if (samples.Count == 0) continue;
        yield return new RecordedRun(ghost.GhostLogin ?? "", ghost.GhostNickname ?? "",
            raceTime, samples, ghost.Inputs.Any(input => input is Steer) ? CountSpikes(samples, raceTime) : [],
            ReadVehicleSamples(ghost, raceTime), VehicleSchemaVersion: schemaVersion, SteeringNormalized: true);
    }
}

static List<VehicleSample> ReadVehicleSamples(CGameCtnGhost ghost, int raceTime)
{
    var samples = new List<VehicleSample>();
    // Optional telemetry must never prevent extraction of recorded control events.
    try
    {
        if (ghost.SampleData is not { } data) return samples;
        var ratios = ReplayGearRatios(ghost.PlayerModel, out float wheelScale);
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
            var (gear, confidence) = EstimateGear(car, previousCar, ratios, wheelScale);
            samples.Add(new VehicleSample(time, speed, rpm, car.TurboStrength > 0.0f, gear, confidence));
            previousCar = car;
        }
        if (!ratios.IsEmpty) StabilizeGearEstimates(samples);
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

static (byte Gear, byte Confidence) EstimateGear(CSceneVehicleCar.Sample car, CSceneVehicleCar.Sample? previous,
    ReadOnlySpan<float> ratios, float wheelScale)
{
    float forward = car.SpeedForward;
    float rpm = car.RPM;
    if (ratios.IsEmpty || rpm < 2800f || !(forward is >= 25f and <= 600f)
        || !car.RLOnGround || !car.RROnGround) return default;

    float lateral = MathF.Abs(car.SpeedSideward) * 3.6f / forward;
    float wheelSpeed = DrivenWheelSpeed(car, previous, wheelScale);
    float wheelRatio = wheelSpeed > 0f && previous is not null ? (rpm + previous.RPM) * 0.5f / wheelSpeed : 0f;
    float roadRatio = rpm / forward;
    float roadWeight = lateral <= 0.45f ? 0.62f : 0.27f;
    if (wheelSpeed > forward * 1.1f || wheelSpeed > 0f && wheelSpeed < forward * 0.9f)
        roadWeight *= 0.60f;

    byte gear = 0;
    float best = 0f, runnerUp = 0f;
    for (byte i = 0; i < ratios.Length; i++)
    {
        float ratio = ratios[i];
        float roadError = MathF.Abs(roadRatio / ratio - 1f);
        float wheelError = MathF.Abs(wheelRatio / ratio - 1f);
        // Keep neighboring gears' bands disjoint. Confidence reflects signal agreement and ratio fit.
        float roadScore = roadError <= 0.067f ? roadWeight * (1f - 6f * roadError) : 0f;
        float wheelScore = wheelError <= 0.067f ? 0.78f * (1f - 6f * wheelError) : 0f;
        float score = MathF.Max(roadScore, wheelScore) + 0.28f * MathF.Min(roadScore, wheelScore);
        if (score > best)
        {
            runnerUp = best;
            best = score;
            gear = (byte)(i + 1);
        }
        else runnerUp = MathF.Max(runnerUp, score);
    }
    float confidence = best - runnerUp * 0.6f;
    return confidence >= 0.32f ? (gear, (byte)MathF.Round(confidence * 100f)) : default;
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

static void StabilizeGearEstimates(List<VehicleSample> samples)
{
    const int maxNeighborGapMs = 150, maxHoldMs = 250, maxBridgeMs = 500;
    var confirmed = new bool[samples.Count];
    for (int i = 1; i < samples.Count; i++)
    {
        var first = samples[i - 1];
        var sample = samples[i];
        if (sample.EstimatedGear != 0 && sample.EstimatedGear == first.EstimatedGear
            && sample.TimeMs - first.TimeMs <= maxNeighborGapMs)
            confirmed[i - 1] = confirmed[i] = true;
    }

    int last = -1, next = 0;
    for (int i = 0; i < samples.Count; i++)
    {
        if (confirmed[i])
        {
            last = i;
            continue;
        }

        while (next < samples.Count && (next <= i || !confirmed[next])) next++;
        var sample = samples[i];
        int age = last < 0 ? int.MaxValue : sample.TimeMs - samples[last].TimeMs;
        bool bridge = last >= 0 && next < samples.Count && samples[last].EstimatedGear == samples[next].EstimatedGear
            && samples[next].TimeMs - samples[last].TimeMs <= maxBridgeMs;
        if (sample.Speed >= 20f && (age <= maxHoldMs || bridge))
        {
            int distance = bridge ? Math.Min(age, samples[next].TimeMs - sample.TimeMs) : age;
            byte confidence = (byte)Math.Clamp(42 - distance / 9, 14, 42);
            samples[i] = sample with { EstimatedGear = samples[last].EstimatedGear, GearConfidence = confidence };
        }
        else samples[i] = sample with { EstimatedGear = 0, GearConfidence = 0 };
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

static List<InputSample> ReadInputs(CGameCtnGhost ghost)
{
    var samples = new List<InputSample>();
    float steer = 0, throttle = 0, brake = 0;
    foreach (var input in ghost.GetDisplayInputs().OrderBy(input => input.Time.TotalMilliseconds))
    {
        switch (input)
        {
            case Steer steering: steer = -steering.NormalizedValue; break;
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

static int[] CountSpikes(List<InputSample> samples, int raceTime)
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


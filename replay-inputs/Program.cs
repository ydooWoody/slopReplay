using System.Text.Json;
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
            if (HasVehicleCache(destination))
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
                WriteRuns(destination, ExtractRuns(ghosts), jsonOptions);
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

        foreach (var run in ExtractRuns(replay.Ghosts ?? []))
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

static bool HasVehicleCache(string path)
{
    if (!File.Exists(path)) return false;
    try
    {
        using var input = File.OpenRead(path);
        using var json = JsonDocument.Parse(input);
        return json.RootElement.ValueKind == JsonValueKind.Array
            && json.RootElement.EnumerateArray().All(run => run.ValueKind == JsonValueKind.Object
                && run.TryGetProperty("vehicle", out var vehicle) && vehicle.ValueKind == JsonValueKind.Array
                && (vehicle.GetArrayLength() == 0 || vehicle[0].TryGetProperty("turbo", out _))
                && run.TryGetProperty("steeringNormalized", out var normalized) && normalized.ValueKind == JsonValueKind.True);
    }
    catch (JsonException)
    {
        return false;
    }
}

static IEnumerable<RecordedRun> ExtractRuns(IEnumerable<CGameCtnGhost> ghosts)
{
    foreach (var ghost in ghosts)
    {
        int raceTime = ghost.RaceTime?.TotalMilliseconds ?? 0;
        if (ghost.Inputs.IsDefaultOrEmpty || raceTime <= 0) continue;
        var samples = ReadInputs(ghost);
        if (samples.Count == 0) continue;
        yield return new RecordedRun(ghost.GhostLogin ?? "", ghost.GhostNickname ?? "",
            raceTime, samples, ghost.Inputs.Any(input => input is Steer) ? CountSpikes(samples, raceTime) : [],
            ReadVehicleSamples(ghost, raceTime), SteeringNormalized: true);
    }
}

static List<VehicleSample> ReadVehicleSamples(CGameCtnGhost ghost, int raceTime)
{
    var samples = new List<VehicleSample>();
    // Optional telemetry must never prevent extraction of recorded control events.
    try
    {
        if (ghost.SampleData is not { } data) return samples;
        foreach (var sample in data.Samples)
        {
            int time = sample.Time.TotalMilliseconds;
            if (time < 0 || time > raceTime
                || sample is not CSceneVehicleCar.Sample car) continue;
            float speed = car.VelocitySpeed;
            float rpm = car.RPM;
            if (!(speed is >= 0 and <= 2000) || !(rpm is >= 0 and <= 30000)) continue;
            if (samples.Count > 0 && time <= samples[^1].TimeMs) continue;
            samples.Add(new VehicleSample(time, speed, rpm, car.TurboStrength > 0.0f));
        }
    }
    catch (Exception error) when (error is not OutOfMemoryException)
    {
        Console.Error.WriteLine($"Vehicle samples unavailable: {error.Message}");
    }
    return samples;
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
record VehicleSample(int TimeMs, float Speed, float Rpm, bool Turbo);
record RecordedRun(string Login, string Nickname, int TimeMs, List<InputSample> Inputs, int[] Spikes,
    List<VehicleSample> Vehicle, bool SteeringNormalized);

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


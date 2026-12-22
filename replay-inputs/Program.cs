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
const int vehicleSchemaVersion = 19;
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
    bool isTurbo = string.Equals(Path.GetFileName(Path.GetDirectoryName(Path.GetDirectoryName(storage))),
        "OpenplanetTurbo", StringComparison.OrdinalIgnoreCase);
    var completed = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
    var gearMonitor = new GearReplayCapture(storage, jsonOptions, ReplayGearFingerprint);
    while (true)
    {
        gearMonitor.Update();
        if (isTurbo)
        {
            foreach (string file in Directory.EnumerateFiles(incoming, "native-*.json", SearchOption.AllDirectories))
            {
                string uid = Path.GetFileName(Path.GetDirectoryName(file)) ?? "";
                string token = Path.GetFileNameWithoutExtension(file);
                if (!ValidUid(uid) || token.Length != 39 || !ValidUid(token) || completed.Contains(file)) continue;
                string destination = Path.Combine(storage, "leaderboard-inputs", uid, token + ".json");
                try
                {
                    if (!HasVehicleCache(destination, vehicleSchemaVersion, false))
                    {
                        var run = FindTurboNativeRun(file, uid, vehicleSchemaVersion, jsonOptions);
                        WriteRuns(destination, run is null ? [] : [run], jsonOptions);
                    }
                    completed.Add(file);
                }
                catch (Exception error) when (error is not OutOfMemoryException)
                {
                    completed.Add(file);
                    Console.Error.WriteLine($"Turbo ghost inputs {token}: {error.Message}");
                }
            }
        }
        foreach (string file in Directory.EnumerateFiles(incoming, "*.Replay.Gbx", SearchOption.AllDirectories))
        {
            string uid = Path.GetFileName(Path.GetDirectoryName(file)) ?? "";
            if (!ValidUid(uid)) continue;
            string token = Path.GetFileNameWithoutExtension(Path.GetFileNameWithoutExtension(file));
            if (!ValidUid(token)) continue;
            string destination = Path.Combine(storage, "leaderboard-inputs", uid, token + ".json");
            if (completed.Contains(file)) continue;
            bool hasGearSidecar = token.StartsWith("saved-", StringComparison.Ordinal) && File.Exists(file + ".gear.json");
            if (HasVehicleCache(destination, vehicleSchemaVersion, hasGearSidecar))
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
                var captured = hasGearSidecar ? GearReplayCapture.Read(file, uid, jsonOptions) : null;
                if (token.StartsWith("saved-", StringComparison.Ordinal) && gbx.Node is CGameCtnReplayRecord capturedReplay)
                {
                    if (captured is not null && GearReplayCapture.MatchesReplay(capturedReplay, captured.Login, captured.TimeMs))
                    {
                        var capturedGhost = capturedReplay.Ghosts!.Single(g => GearReplayCapture.Matches(g, captured.Login, captured.TimeMs));
                        GearReplayCapture.Remember(storage, capturedGhost, captured, ReplayGearFingerprint, jsonOptions);
                    }
                    else
                    {
                        try { captured = GearReplayCapture.FindMatch(storage, capturedReplay, uid, ReplayGearFingerprint, jsonOptions); }
                        catch (Exception error) when (error is not OutOfMemoryException)
                        {
                            captured = null;
                            Console.Error.WriteLine($"Saved replay gear lookup: {error.Message}");
                        }
                    }
                }
                else captured = null;
                WriteRuns(destination, ExtractRuns(ghosts, vehicleSchemaVersion, captured), jsonOptions);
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

static RecordedRun? FindTurboNativeRun(string requestFile, string mapUid, int schemaVersion, JsonSerializerOptions options)
{
    if (new FileInfo(requestFile).Length > 4096) return null;
    using var input = File.OpenRead(requestFile);
    var request = JsonSerializer.Deserialize<TurboNativeGhostRequest>(input, options);
    if (request is null || string.IsNullOrEmpty(request.Login) || request.TimeMs <= 0 || request.EventsDurationMs <= 0)
        return null;

    string root = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), "TrackmaniaTurbo");
    RecordedRun? match = null;
    foreach (string path in TurboNativeCandidates(root))
    {
        try
        {
            if (new FileInfo(path).Length > 32 * 1024 * 1024) continue;
            var ghosts = Gbx.Parse(path).Node switch
            {
                CGameCtnReplayRecord replay when replay.MapInfo?.Id == mapUid => replay.Ghosts ?? [],
                CGameCtnGhost ghost => [ghost],
                _ => []
            };
            foreach (var ghost in ghosts)
            {
                if (ghost.Inputs.IsDefaultOrEmpty || ghost.RaceTime?.TotalMilliseconds != request.TimeMs
                    || ghost.EventsDuration.TotalMilliseconds != request.EventsDurationMs
                    || !string.Equals(ghost.GhostLogin, request.Login, StringComparison.Ordinal)
                    || !string.Equals(ghost.RecordingContext ?? "", request.RecordingContext ?? "", StringComparison.Ordinal))
                    continue;
                var run = ExtractRuns([ghost], schemaVersion).FirstOrDefault();
                if (run is null || run.Inputs.Count == 0) continue;
                // Turbo can store the same run under several names. Accept those copies only
                // when the recorded controls agree, and keep the one with more telemetry.
                if (match is not null && !match.Inputs.SequenceEqual(run.Inputs)) return null;
                if (match is null || run.Vehicle.Count > match.Vehicle.Count) match = run;
            }
        }
        catch (Exception error) when (error is not OutOfMemoryException)
        {
            // Turbo can update its cache while the watcher reads it.
        }
    }
    return match;
}

static IEnumerable<string> TurboNativeCandidates(string profileRoot)
{
    if (Directory.Exists(profileRoot))
    {
        foreach (string profile in Directory.EnumerateDirectories(profileRoot))
        {
            string saved = Path.Combine(profile, "MapsGhosts");
            if (!Directory.Exists(saved)) continue;
            foreach (string path in Directory.EnumerateFiles(saved, "*.Ghost.Gbx"))
                yield return path;
        }
    }

    string cache = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),
        "TrackmaniaTurbo", "Cache");
    if (!Directory.Exists(cache)) yield break;
    // Downloaded ghosts can have a generic .Gbx extension. Keep the disk work
    // bounded even if the game has retained thousands of older downloads.
    foreach (var file in new DirectoryInfo(cache).EnumerateFiles("*.Gbx")
        .OrderByDescending(file => file.LastWriteTimeUtc).Take(160))
        yield return file.FullName;
}

static bool ValidUid(string value) =>
    value.Length is > 0 and <= 64 && value.All(c => char.IsAsciiLetterOrDigit(c) || c is '_' or '-');

static string? ReplayGearFingerprint(CGameCtnGhost ghost, string mapUid)
{
    if (string.IsNullOrEmpty(ghost.GhostLogin) || ghost.PlayerModel is not { } model
        || ghost.Inputs.IsDefaultOrEmpty || ghost.SampleData is not { } telemetry) return null;
    int finish = (ghost.RaceTime ?? ghost.EventsDuration).TotalMilliseconds;
    if (finish <= 0) return null;
    var controls = ReadInputs(ghost, out _, legacyFingerprint: true);
    if (controls.Count == 0) return null;

    using var sha = SHA256.Create();
    using var data = new CryptoStream(Stream.Null, sha, CryptoStreamMode.Write);
    using var writer = new BinaryWriter(data);
    writer.Write("slopReplay gear identity 1");
    writer.Write(mapUid);
    writer.Write(ghost.GhostLogin.ToUpperInvariant());
    writer.Write(model.Id);
    writer.Write(model.Collection.ToString());
    writer.Write(model.Author);
    writer.Write(finish);
    writer.Write(controls.Count);
    foreach (var input in controls)
    {
        writer.Write(input.TimeMs);
        writer.Write(input.Steer);
        writer.Write(input.Throttle);
        writer.Write(input.Brake);
    }
    int lastSample = -1;
    foreach (var car in telemetry.Samples.OfType<CSceneVehicleCar.Sample>())
    {
        int time = car.Time.TotalMilliseconds;
        if (time <= lastSample || time > finish) continue;
        writer.Write(time);
        writer.Write(car.SpeedForward);
        writer.Write(car.SpeedSideward);
        writer.Write(car.VelocitySpeed);
        writer.Write(car.RPM);
        lastSample = time;
    }
    if (lastSample < 0) return null;
    writer.Flush();
    data.FlushFinalBlock();
    return Convert.ToHexString(sha.Hash!);
}

static bool HasVehicleCache(string path, int schemaVersion, bool expectsCapture)
{
    if (!File.Exists(path)) return false;
    try
    {
        using var input = File.OpenRead(path);
        using var json = JsonDocument.Parse(input);
        return json.RootElement.ValueKind == JsonValueKind.Array && json.RootElement.GetArrayLength() > 0
            && (!expectsCapture || json.RootElement.EnumerateArray().Any(run => run.ValueKind == JsonValueKind.Object
                && run.TryGetProperty("capturedGears", out var gears) && gears.ValueKind == JsonValueKind.Array))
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

static IEnumerable<RecordedRun> ExtractRuns(IEnumerable<CGameCtnGhost> ghosts, int schemaVersion, CapturedReplayGear? captured = null)
{
    foreach (var ghost in ghosts)
    {
        bool capturedDriver = captured is not null && GearReplayCapture.Matches(ghost, captured.Login, captured.TimeMs);
        int finishTime = capturedDriver ? captured!.TimeMs : ghost.RaceTime?.TotalMilliseconds ?? 0;
        int duration = finishTime > 0 ? finishTime : ghost.EventsDuration.TotalMilliseconds;
        if (finishTime <= 0 && ghost.SampleData is { } data)
        {
            foreach (var sample in data.Samples)
                duration = Math.Max(duration, sample.Time.TotalMilliseconds);
        }
        if (duration <= 0) continue;
        var gearChanges = capturedDriver ? captured!.Changes : null;
        List<(int TimeMs, float Steer)> analogSteering = [];
        var samples = ghost.Inputs.IsDefaultOrEmpty ? [] : ReadInputs(ghost, out analogSteering);
        var vehicle = ReadVehicleSamples(ghost, duration, samples);
        if (samples.Count == 0 && gearChanges is null && vehicle.Count == 0) continue;
        yield return new RecordedRun(ghost.GhostLogin ?? "", ghost.GhostNickname ?? "",
            duration, samples, analogSteering.Count > 0 ? CountSpikes(analogSteering, duration) : [],
            vehicle, VehicleSchemaVersion: schemaVersion,
            SteeringNormalized: true, PlayerModel: ghost.PlayerModel?.Id ?? "", CapturedGears: gearChanges,
            Unfinished: finishTime <= 0);
    }
}

static List<VehicleSample> ReadVehicleSamples(CGameCtnGhost ghost, int raceTime, List<InputSample> inputs)
{
    var samples = new List<VehicleSample>();
    // Optional telemetry must never prevent extraction of recorded control events.
    try
    {
        if (ghost.SampleData is not { } data) return samples;
        bool turboStadium = ghost.PlayerModel is { Id: "StadiumCar", Author: "Nadeo" } stadium
            && stadium.Collection.ToString() == "Vehicles"
            && ghost.Validate_ExeVersion?.StartsWith("TrackmaniaTurbo.", StringComparison.OrdinalIgnoreCase) == true;
        var ratios = ReplayGearRatios(ghost.PlayerModel, turboStadium, out float wheelScale, out bool useFrontWheels);
        float slipScale = wheelScale > 0f ? wheelScale
            : LearnWheelScale(data.Samples.OfType<CSceneVehicleCar.Sample>(), raceTime);
        bool challengeCanyon = ghost.PlayerModel is { Id: @"Vehicles\CanyonCar.Item.Gbx", Author: "bigbang1112" } item
            && item.Collection.ToString() == "Canyon";
        bool inferRatios = ratios.IsEmpty;
        var evidence = new List<GearEvidence>();
        List<float>? launchRatios = inferRatios ? [] : null;
        List<byte>? lockedBrakeGears = ghost.PlayerModel is { Id: "CanyonCar", Author: "Nadeo" } model
            && model.Collection.ToString() == "Vehicles" ? [] : null;
        int inputIndex = -1;
        int launchTime = -1;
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
            samples.Add(new VehicleSample(time, speed, rpm, car.TurboStrength > 0.0f, 0, 0,
                ReadWheelSlip(car, previousCar, slipScale)));
            var reading = ReadGearEvidence(car, previousCar, wheelScale, challengeCanyon, useFrontWheels);
            if (launchRatios is not null || lockedBrakeGears is not null || useFrontWheels || challengeCanyon)
                while (inputIndex + 1 < inputs.Count && inputs[inputIndex + 1].TimeMs <= time) inputIndex++;
            bool underPower = inputIndex >= 0 && inputs[inputIndex].Throttle >= 0.85f && inputs[inputIndex].Brake < 0.1f;
            if (useFrontWheels && underPower && SupportsClippedTopGear(rpm, reading, ratios[^1]))
                reading = reading with { ClippedTopGear = true };
            if (useFrontWheels || lockedBrakeGears is not null || challengeCanyon)
            {
                // A grounded stop gives the automatic gearbox a known starting point.
                // Follow the launch only until there is room for an upshift or a loss of traction.
                if (speed < 5f && car.FLOnGround && car.FROnGround && car.RLOnGround && car.RROnGround)
                    launchTime = time;
                else if (launchTime >= 0 && (time - launchTime > 1300 || car.SpeedForward < -2f
                    || speed > 45f || rpm > 6500f || reading.Airborne))
                    launchTime = -1;
                bool pullingAway = underPower || (inputs.Count == 0 && previousCar is not null && speed > previousCar.VelocitySpeed + 1f);
                if (launchTime >= 0 && pullingAway && car.RLOnGround && car.RROnGround
                    && car.SpeedForward >= 18f && car.SpeedForward >= speed * 0.9f)
                    reading = reading with { FromStandstill = true };
            }
            evidence.Add(reading);
            if (launchRatios is not null)
            {
                bool planted = car.FLOnGround && car.FROnGround && car.RLOnGround && car.RROnGround;
                bool straight = MathF.Abs(car.SpeedSideward) * 3.6f < car.SpeedForward * 0.10f;
                launchRatios.Add(underPower && planted && straight && car.TurboStrength <= 0f
                    ? reading.RoadRatio : 0f);
            }
            if (lockedBrakeGears is not null)
            {
                bool braking = inputIndex >= 0 && inputs[inputIndex].Brake > 0.5f && inputs[inputIndex].Throttle <= 0f;
                lockedBrakeGears.Add(braking ? ReadLockedBrakeGear(car, previousCar, ratios, wheelScale) : (byte)0);
            }
            previousCar = car;
        }
        if (launchRatios is not null) ratios = LearnLaunchGears(samples, launchRatios);
        if (!ratios.IsEmpty)
            DecodeGearSequence(samples, evidence, ratios,
                wheelScale <= 0f ? (byte)50 : useFrontWheels ? (byte)80 : (byte)100, challengeCanyon);
        if (useFrontWheels) FillClippedTopGear(samples, evidence, (byte)ratios.Length);
        if (lockedBrakeGears is not null) FillLockedBrakeGears(samples, lockedBrakeGears);
        if (useFrontWheels || lockedBrakeGears is not null || challengeCanyon)
        {
            for (int i = 0; i < samples.Count; i++)
                if (evidence[i].FromStandstill && samples[i].EstimatedGear == 0)
                    samples[i] = samples[i] with { EstimatedGear = 1, GearConfidence = 28 };
            HoldGearAfterTakeoff(samples, evidence, useFrontWheels);
        }
        if (lockedBrakeGears is not null || challengeCanyon) FillCanyonCoastGaps(samples, evidence);
        if (inputs.Count == 0 && !ratios.IsEmpty && ratios[0] > 0)
            FillGearGapsWithoutInputs(samples, evidence);
    }
    catch (Exception error) when (error is not OutOfMemoryException)
    {
        Console.Error.WriteLine($"Vehicle samples unavailable: {error.Message}");
    }
    return samples;
}

static void FillGearGapsWithoutInputs(List<VehicleSample> samples, List<GearEvidence> evidence)
{
    int previous = -1;
    for (int i = 0; i < samples.Count; i++)
    {
        var sample = samples[i];
        if (sample.EstimatedGear == 0 && sample.Speed <= 3f && sample.Rpm is > 0 and <= 2100f && !evidence[i].Airborne)
            samples[i] = sample with { EstimatedGear = 1, GearConfidence = 18 };
        if (samples[i].EstimatedGear == 0) continue;
        if (previous >= 0 && samples[previous].EstimatedGear == samples[i].EstimatedGear
            && sample.TimeMs - samples[previous].TimeMs <= 500)
        {
            for (int gap = previous + 1; gap < i; gap++)
                samples[gap] = samples[gap] with { EstimatedGear = samples[i].EstimatedGear, GearConfidence = 15 };
        }
        previous = i;
    }
}

// Unknown models can be calibrated from the coupled sections of a standing
// start. Anchor first gear at launch and number higher gears only when the
// trace contains their upshift. Never extrapolate ratios beyond the trace.
static float[] LearnLaunchGears(List<VehicleSample> samples, List<float> roadRatios)
{
    var learned = new List<float>(8);
    if (samples.Count < 5 || samples[0].TimeMs > 250 || samples[0].Speed > 12f) return [];
    int lastPlateauEnd = -1;
    for (int start = 0; start + 2 < samples.Count && learned.Count < 8; start++)
    {
        if (samples[start].TimeMs > 20000) break;
        if (learned.Count == 0 && (samples[start].Speed > 62f || samples[start].TimeMs > 2500)) break;
        float seed = roadRatios[start];
        if (seed <= 0f) continue;

        float sum = seed;
        int end = start + 1;
        while (end < samples.Count && MathF.Abs(roadRatios[end] / seed - 1f) <= 0.055f
            && samples[end].TimeMs - samples[end - 1].TimeMs <= 180
            && samples[end].Speed >= samples[end - 1].Speed - 2f)
            sum += roadRatios[end++];
        if (end - start < 3 || samples[end - 1].TimeMs - samples[start].TimeMs < 150
            || samples[end - 1].Speed - samples[start].Speed < 3f) continue;
        float ratio = sum / (end - start);
        if (learned.Count > 0)
        {
            var before = samples[lastPlateauEnd];
            var after = samples[start];
            // A gap can hide multiple shifts. Resuming from that point would
            // risk giving every remaining gear the wrong number.
            if (after.TimeMs - before.TimeMs > 700 || after.Speed < before.Speed - 2f) break;
            if (ratio > learned[^1] * 0.92f)
            {
                if (MathF.Abs(ratio / learned[^1] - 1f) <= 0.06f) lastPlateauEnd = end - 1;
                start = end - 1;
                continue;
            }
            if (ratio < learned[^1] * 0.46f || after.Rpm > before.Rpm * 0.96f) break;
        }
        learned.Add(ratio);
        lastPlateauEnd = end - 1;
        start = lastPlateauEnd;
    }
    return learned.Count >= 2 ? learned.ToArray() : [];
}

// The ratios are engine RPM per km/h with the drivetrain coupled. Wheel scales convert
// radians per second to equivalent km/h. Both were measured on real replay samples.
static ReadOnlySpan<float> ReplayGearRatios(Ident? model, bool turboStadium, out float wheelScale, out bool useFrontWheels)
{
    useFrontWheels = false;
    if (turboStadium)
    {
        // The Turbo and TM2 replays share the model ID but have different
        // gearing. These road ratios were measured against a live Turbo capture.
        wheelScale = 0f;
        return [120.5f, 81f, 61.8f, 48.1f, 37.1f, 30.2f, 24.2f, 18.1f];
    }
    switch (model?.Id, model?.Collection.ToString(), model?.Author)
    {
        case ("StadiumCar", "Vehicles", "Nadeo"):
            wheelScale = 1.31f;
            return [102f, 61.2f, 44.5f, 30.7f, 23.7f];
        case ("BayCarNew.Item.Gbx", "Canyon", "bigbang1112"):
            wheelScale = 1.455f;
            return [71.5f, 61.2f, 44.5f, 30.7f, 23.7f];
        case ("BayCar", "Vehicles", "Nadeo"):
        case (@"Vehicles\BayCar.Item.Gbx", "Canyon", "bigbang1112"):
            // TMOne Bay exposes this identity. Use its measured road ratios;
            // the Envimix item's wheel calibration belongs to a different model.
            wheelScale = 0f;
            return [71f, 61.1f, 44.6f, 30.6f, 23.4f];
        case ("ValleyCar", "Vehicles", "Nadeo"):
        case ("ValleyVehicle.Item.Gbx", "Canyon", "bigbang1112"):
        case (@"Vehicles\ValleyCar.Item.Gbx", "Canyon", "bigbang1112"):
            wheelScale = 0f;
            return [94.4f, 67.2f, 47.1f, 33.6f, 24.2f];
        case ("LagoonCar", "Vehicles", "Nadeo"):
        case (@"Vehicles\LagoonCar.Item.Gbx", "Canyon", "bigbang1112"):
            wheelScale = 0f;
            return [85.8f, 61f, 45.7f, 34.7f, 26.1f, 19.7f];
        case (@"Vehicles\DesertCar.Item.Gbx", "Canyon", "bigbang1112"):
            // The captured first-gear wheel ratio settles before the road ratio does.
            useFrontWheels = true;
            wheelScale = 1.193f;
            return [97f, 69.5f, 48.9f, 38.2f, 30.2f];
        case (@"Vehicles\RallyCar.Item.Gbx", "Canyon", "bigbang1112"):
            useFrontWheels = true;
            wheelScale = 1.12f;
            return [116.1f, 98.2f, 72.8f, 56.6f, 45.7f];
        case (@"Vehicles\SnowCar.Item.Gbx", "Canyon", "bigbang1112"):
            useFrontWheels = true;
            wheelScale = 1.69f;
            return [122f, 86.6f, 62.7f, 46.2f, 36.4f];
        case (@"Vehicles\IslandCar.Item.Gbx", "Canyon", "bigbang1112"):
            useFrontWheels = true;
            wheelScale = 1.194f;
            // A 1UP replay reaches a fourth coupled plateau at 20 RPM per rad/s.
            return [74.4f, 38.8f, 22.2f, 16.8f];
        case (@"Vehicles\CoastCar.Item.Gbx", "Canyon", "bigbang1112"):
            // No coupled first-gear samples in the capture. Keep its ratio unknown.
            wheelScale = 0f;
            return [0f, 110.9f, 83.4f, 65.4f, 55.8f];
        case (@"Vehicles\TrafficCar.Item.Gbx", "Canyon", "bigbang1112"):
            wheelScale = 0f;
            return [100.7f, 66.8f, 47f, 33.5f, 24.2f];
        case ("CanyonCar", "Vehicles", "Nadeo"):
        case ("CanyonVehicle.Item.Gbx", "Canyon", "bigbang1112"):
            wheelScale = 1.24f;
            return [110f, 66f, 47.8f, 35.8f, 27.3f, 19.3f];
        case (@"Vehicles\CanyonCar.Item.Gbx", "Canyon", "bigbang1112"):
            // Challenge uses a separate item identity. Grounded samples put its rear wheel scale at 1.244.
            wheelScale = 1.244f;
            return [110f, 65f, 47.8f, 35.8f, 27.3f, 19.3f];
        default:
            wheelScale = 0f;
            return [];
    }
}

static GearEvidence ReadGearEvidence(CSceneVehicleCar.Sample car, CSceneVehicleCar.Sample? previous, float wheelScale,
    bool challengeCanyon, bool useFrontWheels)
{
    float forward = car.SpeedForward;
    float rpm = car.RPM;
    bool moving = forward >= 18f && forward <= (useFrontWheels ? 1000f : 700f);
    bool airborne = !car.RLOnGround && !car.RROnGround && !car.FLOnGround && !car.FROnGround;
    bool hasRearContact = car.RLOnGround || car.RROnGround;
    bool hasFrontContact = car.FLOnGround || car.FROnGround;
    if (rpm < 1600f || !moving || !(hasRearContact || useFrontWheels && hasFrontContact))
        return new GearEvidence(moving, airborne, false, false, 0f, 0f, 0f);

    float lateral = MathF.Abs(car.SpeedSideward) * 3.6f / forward;
    bool bothOnGround = car.RLOnGround && car.RROnGround;
    float wheelSpeed = DrivenWheelSpeed(car, previous, wheelScale, useFrontWheels);
    // The Challenge item spends long stretches on loose surfaces. Ignore rear rotation
    // as gear evidence when it disagrees materially with the forward motion.
    if (challengeCanyon && (wheelSpeed < forward * 0.89f || wheelSpeed > forward * 1.13f))
        wheelSpeed = 0f;
    float wheelRatio = wheelSpeed > 0f && previous is not null ? (rpm + previous.RPM) * 0.5f / wheelSpeed : 0f;
    float roadRatio = rpm >= 2800f && forward >= 25f && (useFrontWheels || forward <= 600f) ? rpm / forward : 0f;
    float roadWeight = lateral <= 0.45f ? (bothOnGround ? 0.62f : 0.43f) : 0.27f;
    if (wheelSpeed > forward * 1.1f || wheelSpeed > 0f && wheelSpeed < forward * 0.9f)
        roadWeight *= 0.60f;

    return new GearEvidence(true, false, false, false, roadRatio, wheelRatio, roadWeight);
}

static float DrivenWheelSpeed(CSceneVehicleCar.Sample car, CSceneVehicleCar.Sample? previous, float wheelScale,
    bool useFrontWheels)
{
    if (wheelScale <= 0f || previous is null || previous.SpeedForward < 18f) return 0f;
    int dt = car.Time.TotalMilliseconds - previous.Time.TotalMilliseconds;
    if (dt is < 30 or > 150 || MathF.Abs(car.RPM - previous.RPM) > 0.22f * car.RPM) return 0f;

    float rear = 0f, front = 0f;
    if (car.RLOnGround && car.RROnGround && previous.RLOnGround && previous.RROnGround)
        rear = AxleRotation(car.RLWheelRotation, previous.RLWheelRotation, car.RRWheelRotation, previous.RRWheelRotation);
    if (useFrontWheels && car.FLOnGround && car.FROnGround && previous.FLOnGround && previous.FROnGround)
        front = AxleRotation(car.FLWheelRotation, previous.FLWheelRotation, car.FRWheelRotation, previous.FRWheelRotation);
    if (rear > 0f && front > 0f && MathF.Abs(rear - front) > MathF.Max(rear, front) * 0.18f) return 0f;
    float angle = rear > 0f && front > 0f ? (rear + front) * 0.5f : MathF.Max(rear, front);
    float equivalentSpeed = angle * wheelScale * 1000f / dt;
    float roadSpeed = (car.SpeedForward + previous.SpeedForward) * 0.5f;
    return equivalentSpeed >= roadSpeed * 0.70f && equivalentSpeed <= roadSpeed * 1.65f ? equivalentSpeed : 0f;
}

static float AxleRotation(float left, float previousLeft, float right, float previousRight)
{
    float l = WheelRotationDelta(left, previousLeft);
    float r = WheelRotationDelta(right, previousRight);
    float average = (l + r) * 0.5f;
    return l > 0f && r > 0f && MathF.Abs(l - r) <= average * 0.24f ? average : 0f;
}

static float WheelRotationDelta(float current, float previous)
{
    const float wrap = 256f * 2f * MathF.PI;
    float delta = current - previous;
    return delta - wrap * MathF.Round(delta / wrap);
}

static float LearnWheelScale(IEnumerable<CSceneVehicleCar.Sample> samples, int raceTime)
{
    const int maxObservations = 96;
    var observations = new List<float>(maxObservations);
    CSceneVehicleCar.Sample? previous = null;
    int lastAccepted = -300;
    foreach (var car in samples)
    {
        int t = car.Time.TotalMilliseconds;
        if (t < 0 || t > raceTime) continue;
        var preceding = previous;
        previous = car;
        if (preceding is null || t - lastAccepted < 250) continue;
        int dt = t - preceding.Time.TotalMilliseconds;
        float forward = (car.SpeedForward + preceding.SpeedForward) * 0.5f;
        if (dt is < 30 or > 150 || !(forward is >= 40f and <= 550f)
            || MathF.Abs(car.SpeedSideward) * 3.6f > forward * 0.05f
            || MathF.Abs(car.SpeedForward - preceding.SpeedForward) > forward * 0.04f
            || !car.FLOnGround || !car.FROnGround || !preceding.FLOnGround || !preceding.FROnGround)
            continue;

        float left = WheelRotationDelta(car.FLWheelRotation, preceding.FLWheelRotation);
        float right = WheelRotationDelta(car.FRWheelRotation, preceding.FRWheelRotation);
        float angle = (left + right) * 0.5f;
        if (angle <= 0f || MathF.Abs(left - right) > angle * 0.10f) continue;
        float scale = forward * dt / (angle * 1000f);
        if (!(scale is >= 0.5f and <= 3f)) continue;
        observations.Add(scale);
        lastAccepted = t;
        if (observations.Count == maxObservations) break;
    }

    if (observations.Count < 8) return 0f;
    observations.Sort();
    float median = observations[observations.Count / 2];
    float interquartileRange = observations[observations.Count * 3 / 4] - observations[observations.Count / 4];
    return interquartileRange <= median * 0.12f ? median : 0f;
}

static uint? ReadWheelSlip(CSceneVehicleCar.Sample car, CSceneVehicleCar.Sample? previous, float wheelScale)
{
    if (wheelScale <= 0f || previous is null || car.SpeedForward < 20f || previous.SpeedForward < 20f)
        return null;
    int dt = car.Time.TotalMilliseconds - previous.Time.TotalMilliseconds;
    if (dt is < 30 or > 150) return null;
    float forward = (car.SpeedForward + previous.SpeedForward) * 0.5f;
    float scale = wheelScale * 1000f / (dt * forward);
    uint fl = WheelSlipByte(car.FLOnGround && previous.FLOnGround, car.FLWheelRotation, previous.FLWheelRotation, scale);
    uint fr = WheelSlipByte(car.FROnGround && previous.FROnGround, car.FRWheelRotation, previous.FRWheelRotation, scale);
    uint rl = WheelSlipByte(car.RLOnGround && previous.RLOnGround, car.RLWheelRotation, previous.RLWheelRotation, scale);
    uint rr = WheelSlipByte(car.RROnGround && previous.RROnGround, car.RRWheelRotation, previous.RRWheelRotation, scale);
    uint packed = fl | (fr << 8) | (rl << 16) | (rr << 24);
    return packed == uint.MaxValue ? null : packed;
}

static uint WheelSlipByte(bool grounded, float angle, float precedingAngle, float scale)
{
    if (!grounded || !float.IsFinite(angle) || !float.IsFinite(precedingAngle)) return 255;
    float ratio = WheelRotationDelta(angle, precedingAngle) * scale;
    return (uint)Math.Clamp(MathF.Round(MathF.Abs(ratio - 1f) * 100f), 0f, 254f);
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

static void DecodeGearSequence(List<VehicleSample> samples, List<GearEvidence> evidence, ReadOnlySpan<float> ratios,
    byte confidenceLimit, bool challengeCanyon)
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
            // A calibrated road ratio can still distinguish gears when the Challenge
            // car's rear wheels slip. Keep those weaker readings in the low-confidence range.
            float anchorThreshold = challengeCanyon && evidence[i].RoadWeight >= 0.60f ? 0.30f : 0.36f;
            if (confidence >= anchorThreshold)
                anchorConfidence[i] = (byte)Math.Min(MathF.Round(confidence * 100f), confidenceLimit);
            else if (upshifts[i] == gear + 1 && gear > 0 && backtrack[i * ratios.Length + gear] == gear - 1)
                // Confidence is low during the shift, even when later samples confirm it.
                anchorConfidence[i] = 30;
            gear = backtrack[i * ratios.Length + gear];
        }
        PublishGearSequence(samples, evidence, ratios, path, anchorConfidence, start, end);
        start = end;
    }
}

static void PublishGearSequence(List<VehicleSample> samples, List<GearEvidence> evidence,
    ReadOnlySpan<float> ratios, byte[] path, byte[] anchors, int start, int end)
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
        else if (gapMs <= 2400 && anchors[last] >= 40 && anchors[next] >= 40
            || age <= 650 && anchors[last] >= 42
            || until <= 400 && anchors[next] >= 42)
            confidence = Math.Clamp(31 - distance / 36, 12, 30);
        else if (HasWeakGearEvidence(evidence[i], ratios, gear))
            confidence = 24;
        else if (distance <= 3500 && SupportsGearRatio(evidence[i], ratios, gear))
            confidence = 16;
        else if (sample.Rpm < 2800f && age <= 1050 && anchors[last] >= 45
            && MathF.Abs(sample.Speed - samples[last].Speed) <= samples[last].Speed * 0.18f)
            confidence = 12;
        else continue;
        samples[i] = sample with { EstimatedGear = gear, GearConfidence = (byte)confidence };
    }
}

static bool SupportsGearRatio(GearEvidence evidence, ReadOnlySpan<float> ratios, byte gear)
{
    float ratio = ratios[gear - 1];
    if (evidence.RoadWeight < 0.25f || ratio <= 0f) return false;
    float error = MathF.Abs(evidence.RoadRatio / ratio - 1f);
    if (error > 0.11f) return false;
    for (int i = 0; i < ratios.Length; i++)
        if (i != gear - 1 && ratios[i] > 0f && MathF.Abs(evidence.RoadRatio / ratios[i] - 1f) + 0.045f < error)
            return false;
    return true;
}

static bool HasWeakGearEvidence(GearEvidence evidence, ReadOnlySpan<float> ratios, byte gear)
{
    if (evidence.Airborne) return false;
    float chosen = evidence.Score(ratios[gear - 1]);
    if (chosen < 0.18f) return false;
    for (int i = 0; i < ratios.Length; i++)
        if (i != gear - 1 && evidence.Score(ratios[i]) + 0.06f >= chosen) return false;
    return true;
}

static bool SupportsClippedTopGear(float rpm, GearEvidence evidence, float topRatio)
{
    // The stored RPM caps at about 11,000. At full throttle with ground and
    // wheel speed in agreement, sustained speed above the tallest ratio at
    // that cap is consistent with the automatic gearbox already in top.
    return MathF.Abs(rpm - 11000f) <= 35f
        && evidence.RoadWeight >= 0.4f
        && evidence.RoadRatio > 0f && evidence.RoadRatio < topRatio * 0.96f
        && evidence.WheelRatio > 0f && evidence.WheelRatio < topRatio * 0.96f
        && MathF.Abs(evidence.WheelRatio / evidence.RoadRatio - 1f) <= 0.10f;
}

static void FillClippedTopGear(List<VehicleSample> samples, List<GearEvidence> evidence, byte top)
{
    int start = 0;
    while (start < samples.Count)
    {
        if (!evidence[start].ClippedTopGear) { start++; continue; }
        int end = start + 1;
        while (end < samples.Count && evidence[end].ClippedTopGear
            && samples[end].TimeMs - samples[end - 1].TimeMs <= 180
            && MathF.Abs(samples[end].Speed - samples[end - 1].Speed) <= 35f)
            end++;
        if (samples[end - 1].TimeMs - samples[start].TimeMs >= 90)
            for (int i = start; i < end; i++)
                if (samples[i].EstimatedGear == 0)
                    samples[i] = samples[i] with { EstimatedGear = top, GearConfidence = 32 };
        start = end;
    }

    int left = -1;
    for (int right = 0; right < samples.Count; right++)
    {
        if (!evidence[right].ClippedTopGear || samples[right].EstimatedGear != top) continue;
        var after = samples[right];
        if (left >= 0 && right > left + 1 && after.TimeMs - samples[left].TimeMs <= 350)
        {
            var before = samples[left];
            int j = left + 1;
            while (j < right && evidence[j].Moving && MathF.Abs(samples[j].Rpm - 11000f) <= 35f
                && samples[j].Speed >= MathF.Min(before.Speed, after.Speed) * 0.94f
                && (samples[j].EstimatedGear == 0 || samples[j].EstimatedGear == top))
                j++;
            if (j == right)
                for (j = left + 1; j < right; j++)
                    if (samples[j].EstimatedGear == 0)
                        samples[j] = samples[j] with { EstimatedGear = top, GearConfidence = 24 };
        }
        left = right;
    }
}

static void HoldGearAfterTakeoff(List<VehicleSample> samples, List<GearEvidence> evidence, bool clippedRpm)
{
    int takeoff = -1;
    int grounded = -1;
    for (int i = 1; i < samples.Count; i++)
    {
        var sample = samples[i];
        var preceding = samples[i - 1];
        if (sample.TimeMs - preceding.TimeMs > 180 || !evidence[i].Moving)
        {
            takeoff = -1;
            grounded = -1;
            continue;
        }
        if (!evidence[i - 1].Airborne && preceding.GearConfidence >= 32)
            grounded = i - 1;
        if (!evidence[i].Airborne)
        {
            takeoff = -1;
            continue;
        }
        if (!evidence[i - 1].Airborne && grounded >= 0 && preceding.TimeMs - samples[grounded].TimeMs <= 250
            && (preceding.EstimatedGear == 0 || preceding.EstimatedGear == samples[grounded].EstimatedGear))
            takeoff = grounded;
        if (takeoff < 0) continue;

        var anchor = samples[takeoff];
        int age = sample.TimeMs - anchor.TimeMs;
        if (age > 1300 || MathF.Abs(sample.Speed - anchor.Speed) > anchor.Speed * 0.18f)
        {
            takeoff = -1;
            continue;
        }
        // A weak reading on the ceiling can come from the first grounded
        // sample after landing. Use the takeoff reading through that gap.
        if (sample.EstimatedGear == 0 || clippedRpm && sample.GearConfidence < 25 && sample.Rpm >= 10965f)
            samples[i] = sample with { EstimatedGear = anchor.EstimatedGear, GearConfidence = (byte)Math.Max(12, 29 - age / 75) };
    }
}

static void FillCanyonCoastGaps(List<VehicleSample> samples, List<GearEvidence> evidence)
{
    int left = -1;
    for (int right = 0; right < samples.Count; right++)
    {
        var after = samples[right];
        if (after.GearConfidence < 40) continue;
        if (left >= 0 && right > left + 1 && samples[left].EstimatedGear == after.EstimatedGear
            && after.TimeMs - samples[left].TimeMs <= 5200)
        {
            var before = samples[left];
            float minSpeed = MathF.Min(before.Speed, after.Speed) * 0.90f;
            float maxSpeed = MathF.Max(before.Speed, after.Speed) * 1.10f;
            int j = left + 1;
            while (j < right && samples[j].TimeMs - samples[j - 1].TimeMs <= 180
                && evidence[j].Moving && samples[j].Speed >= minSpeed && samples[j].Speed <= maxSpeed
                && (samples[j].EstimatedGear == after.EstimatedGear
                    || samples[j].EstimatedGear == 0 && (samples[j].Rpm < 2800f || evidence[j].Airborne)))
                j++;
            if (j == right && after.TimeMs - samples[j - 1].TimeMs <= 180)
                for (j = left + 1; j < right; j++)
                    if (samples[j].EstimatedGear == 0)
                        samples[j] = samples[j] with { EstimatedGear = after.EstimatedGear, GearConfidence = 18 };
        }
        left = right;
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

static List<InputSample> ReadInputs(CGameCtnGhost ghost, out List<(int TimeMs, float Steer)> analogSteering,
    bool legacyFingerprint = false)
{
    var samples = new List<InputSample>();
    analogSteering = [];
    float steer = 0, throttle = 0, brake = 0;
    float analogSteer = 0, analogGas = 0, analogBrake = 0;
    bool leftHeld = false, rightHeld = false, gasHeld = false, brakeHeld = false;
    // Continue to recognize sidecars hashed by older builds. The HUD uses
    // the raw event stream and maintains the state of every input action.
    IEnumerable<IInput> events = legacyFingerprint ? ghost.GetDisplayInputs() : ghost.Inputs;
    foreach (var input in events.OrderBy(input => input.Time.TotalMilliseconds))
    {
        switch (input)
        {
            case Steer steering:
                steer = analogSteer = -steering.NormalizedValue;
                var analogSample = (input.Time.TotalMilliseconds, steer);
                if (analogSteering.Count > 0 && analogSteering[^1].TimeMs == analogSample.Item1)
                    analogSteering[^1] = analogSample;
                else analogSteering.Add(analogSample);
                break;
            case SteerLeft left:
                leftHeld = left.Pressed;
                steer = leftHeld ? -1 : (steer < 0 ? 0 : steer);
                break;
            case SteerRight right:
                rightHeld = right.Pressed;
                steer = rightHeld ? 1 : (steer > 0 ? 0 : steer);
                break;
            case AccelerateReal gas: throttle = analogGas = gas.NormalizedValue; break;
            case Accelerate gas: throttle = (gasHeld = gas.Pressed) ? 1 : 0; break;
            case BrakeReal pedal: brake = analogBrake = pedal.NormalizedValue; break;
            case Brake pedal: brake = (brakeHeld = pedal.Pressed) ? 1 : 0; break;
            default: continue;
        }
        float leftValue = leftHeld ? 1 : Math.Max(0, -analogSteer);
        float rightValue = rightHeld ? 1 : Math.Max(0, analogSteer);
        bool overlapping = leftValue > 0 && rightValue > 0;
        int time = input.Time.TotalMilliseconds;
        var sample = legacyFingerprint ? new InputSample(time, steer, throttle, brake)
            : new InputSample(time, rightValue - leftValue, gasHeld ? 1 : analogGas, brakeHeld ? 1 : analogBrake,
                overlapping ? leftValue : null, overlapping ? rightValue : null);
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

record InputSample(int TimeMs, float Steer, float Throttle, float Brake,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] float? Left = null,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] float? Right = null);
readonly record struct GearEvidence(bool Moving, bool Airborne, bool ClippedTopGear, bool FromStandstill,
    float RoadRatio, float WheelRatio, float RoadWeight)
{
    public float Score(float gearRatio)
    {
        if (gearRatio <= 0f) return 0f;
        float roadError = MathF.Abs(RoadRatio / gearRatio - 1f);
        float wheelError = MathF.Abs(WheelRatio / gearRatio - 1f);
        float road = roadError <= 0.067f ? RoadWeight * (1f - 6f * roadError) : 0f;
        float wheel = wheelError <= 0.067f ? 0.78f * (1f - 6f * wheelError) : 0f;
        return MathF.Max(road, wheel) + 0.28f * MathF.Min(road, wheel);
    }
}
record VehicleSample(int TimeMs, float Speed, float Rpm, bool Turbo,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)] byte EstimatedGear,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)] byte GearConfidence,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] uint? WheelSlip);
record TurboNativeGhostRequest(string Login, int TimeMs, int EventsDurationMs, string? RecordingContext);

record RecordedRun(string Login, string Nickname, int TimeMs, List<InputSample> Inputs, int[] Spikes,
    List<VehicleSample> Vehicle, int VehicleSchemaVersion, bool SteeringNormalized, string PlayerModel,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] GearChange[]? CapturedGears,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingDefault)] bool Unfinished);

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


using System.Collections.Concurrent;
using System.IO.Compression;
using System.Security.Cryptography;
using System.Text.Json;
using GBX.NET;
using GBX.NET.Engines.Game;

sealed class GearReplayCapture(string storage, JsonSerializerOptions options, Func<CGameCtnGhost, string, string?> fingerprint)
{
    private const string Suffix = ".gear.json";
    private const int MaxReplayBytes = 64 * 1024 * 1024;
    private const int MaxCaptureBytes = 512 * 1024;
    private readonly ConcurrentDictionary<string, long> recent = new(StringComparer.OrdinalIgnoreCase);
    private FileSystemWatcher? watcher;
    private IEnumerator<string>? recovery;
    private DateTime readStamp;
    private string currentId = "";
    private CaptureRequest? capture;
    private bool paired;

    public void Update()
    {
        string marker = Path.Combine(storage, "gear-capture.json");
        try
        {
            DateTime stamp = File.GetLastWriteTimeUtc(marker);
            if (stamp != readStamp)
            {
                var request = ReadSmall<CaptureRequest>(marker, options);
                if (request is null) return;
                if (request.Id != currentId) Reset(request);
                capture = request;
                readStamp = stamp;
            }
            if (capture is null || paired) return;
            long now = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
            long expires = capture.FinishedAt > 0 ? capture.FinishedAt + 300 : capture.ArmedAt + 1800;
            if (now > expires || capture.Cancelled)
            {
                Complete();
                return;
            }
            if (watcher is null) return;
            if (capture.FinishedAt == 0)
            {
                foreach (var entry in recent)
                    if (entry.Value < now - 10) recent.TryRemove(entry);
                return;
            }
            if (!ValidChanges(capture.Changes, capture.TimeMs)) { Complete(); return; }
            RecoverMissedSaves(capture);

            foreach (var entry in recent)
            {
                try
                {
                    if (Pair(entry.Key, capture)) { Complete(); break; }
                    recent.TryRemove(entry);
                }
                catch (IOException) { } // The game might still be writing the file. Retry on the next pass.
                catch (Exception error) when (error is not OutOfMemoryException)
                {
                    recent.TryRemove(entry);
                    Console.Error.WriteLine($"Replay gear capture: {error.Message}");
                }
            }
        }
        catch (IOException) { } // Marker replacement can overlap this tick.
        catch (Exception error) when (error is not OutOfMemoryException)
        {
            Complete();
            Console.Error.WriteLine($"Replay gear capture: {error.Message}");
        }
    }

    private void Reset(CaptureRequest request)
    {
        Complete();
        currentId = request.Id;
        long now = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
        long expires = request.FinishedAt > 0 ? request.FinishedAt + 300 : request.ArmedAt + 1800;
        if (request.Cancelled || now > expires || string.IsNullOrEmpty(request.Root) || !Directory.Exists(request.Root))
            return;
        string result = Path.Combine(storage, "gear-capture-result.json");
        if (request.FinishedAt > 0 && ReadSmall<CaptureResult>(result, options)?.Id == request.Id)
            return;

        paired = false;
        watcher = new FileSystemWatcher(request.Root, "*.Replay.Gbx")
        {
            IncludeSubdirectories = true,
            NotifyFilter = NotifyFilters.FileName | NotifyFilters.LastWrite
        };
        watcher.Created += (_, change) => Observe(change.FullPath);
        watcher.Changed += (_, change) => Observe(change.FullPath);
        watcher.Renamed += (_, change) => Observe(change.FullPath);
        watcher.EnableRaisingEvents = true;
        // Replay saving can finish before a restarted helper opens its watcher.
        // Catch up once and bound the amount of filesystem work per update.
        if (request.FinishedAt > 0)
        {
            var enumeration = new EnumerationOptions
            {
                RecurseSubdirectories = true,
                IgnoreInaccessible = true,
                AttributesToSkip = FileAttributes.ReparsePoint
            };
            recovery = Directory.EnumerateFiles(request.Root, "*", enumeration).GetEnumerator();
        }
    }

    private void RecoverMissedSaves(CaptureRequest request)
    {
        if (recovery is null) return;
        for (int i = 0; i < 128 && recent.Count < 128; i++)
        {
            if (!recovery.MoveNext())
            {
                recovery.Dispose();
                recovery = null;
                return;
            }
            string path = recovery.Current;
            if (!path.EndsWith(".Replay.Gbx", StringComparison.OrdinalIgnoreCase)) continue;
            long modified = new DateTimeOffset(File.GetLastWriteTimeUtc(path)).ToUnixTimeSeconds();
            if (modified >= request.FinishedAt - 2 && modified <= request.FinishedAt + 300)
                Observe(path);
        }
    }

    private void Observe(string path)
    {
        if (recent.Count < 128 && path.EndsWith(".Replay.Gbx", StringComparison.OrdinalIgnoreCase))
            recent[path] = DateTimeOffset.UtcNow.ToUnixTimeSeconds();
    }

    private void Complete()
    {
        watcher?.Dispose();
        watcher = null;
        recovery?.Dispose();
        recovery = null;
        recent.Clear();
        paired = true;
    }

    private bool Pair(string path, CaptureRequest request)
    {
        var file = new FileInfo(path);
        if (!file.Exists || file.Length is <= 0 or > MaxReplayBytes) return false;
        long modified = new DateTimeOffset(file.LastWriteTimeUtc).ToUnixTimeSeconds();
        if (modified < request.FinishedAt - 2 || modified > request.FinishedAt + 300) return false;
        if (DateTime.UtcNow - file.LastWriteTimeUtc < TimeSpan.FromSeconds(1))
            throw new IOException("Waiting for the replay write to settle.");

        using var input = file.Open(FileMode.Open, FileAccess.Read, FileShare.Read);
        var replay = Gbx.ParseNode<CGameCtnReplayRecord>(input);
        if (replay.MapInfo?.Id != request.MapUid || !MatchesReplay(replay, request.Login, request.TimeMs))
            return false;
        input.Position = 0;
        var sidecar = new CapturedReplayGear(1, Convert.ToHexString(SHA256.HashData(input)),
            request.MapUid, request.Login, request.TimeMs, request.Changes!);
        string output = path + Suffix;
        string temporary = output + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try
        {
            using (var stream = File.Create(temporary))
                JsonSerializer.Serialize(stream, sidecar, options);
            File.Move(temporary, output, overwrite: true);
            var ghost = replay.Ghosts!.Single(g => Matches(g, request.Login, request.TimeMs));
            Remember(storage, ghost, sidecar, fingerprint, options);
            bool shareReady = ExportLatest(input, file.Name, sidecar);
            Console.WriteLine($"Captured gears attached to {file.Name}.");
            ReportMatch(request.Id, file.Name, shareReady);
            return true;
        }
        finally { File.Delete(temporary); }
    }

    private bool ExportLatest(Stream replay, string fileName, CapturedReplayGear sidecar)
    {
        string directory = Path.Combine(storage, "gear-contribution");
        string output = Path.Combine(directory, "slopReplay-gear-capture.zip");
        string temporary = output + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try
        {
            Directory.CreateDirectory(directory);
            using (var stream = File.Create(temporary))
            using (var archive = new ZipArchive(stream, ZipArchiveMode.Create))
            {
                replay.Position = 0;
                using (var entry = archive.CreateEntry(fileName, CompressionLevel.NoCompression).Open())
                    replay.CopyTo(entry);
                using (var entry = archive.CreateEntry(fileName + Suffix).Open())
                    JsonSerializer.Serialize(entry, sidecar, options);
            }
            File.Move(temporary, output, overwrite: true);
            return true;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            Console.Error.WriteLine($"Unable to export a shareable gear capture: {error.Message}");
            return false;
        }
        finally
        {
            try { File.Delete(temporary); }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException)
            {
                Console.Error.WriteLine($"Unable to clean up the gear export: {error.Message}");
            }
        }
    }

    private void ReportMatch(string id, string fileName, bool shareReady)
    {
        string result = Path.Combine(storage, "gear-capture-result.json");
        try
        {
            File.WriteAllText(result + ".tmp", JsonSerializer.Serialize(new { id, fileName, shareReady }, options));
            File.Move(result + ".tmp", result, overwrite: true);
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException)
        {
            Console.Error.WriteLine($"Unable to update gear capture status: {error.Message}");
        }
    }

    public static CapturedReplayGear? Read(string replayPath, string mapUid, JsonSerializerOptions options)
    {
        try
        {
            var sidecar = ReadSmall<CapturedReplayGear>(replayPath + Suffix, options);
            if (sidecar is null || sidecar.Version != 1 || sidecar.MapUid != mapUid
                || string.IsNullOrEmpty(sidecar.Login) || !ValidChanges(sidecar.Changes, sidecar.TimeMs))
                return null;
            using var file = File.OpenRead(replayPath);
            return string.Equals(sidecar.ReplaySha256, Convert.ToHexString(SHA256.HashData(file)), StringComparison.OrdinalIgnoreCase)
                ? sidecar : null;
        }
        catch (Exception error) when (error is IOException or JsonException or UnauthorizedAccessException)
        {
            return null;
        }
    }

    public static void Remember(string storage, CGameCtnGhost ghost, CapturedReplayGear capture,
        Func<CGameCtnGhost, string, string?> fingerprint, JsonSerializerOptions options)
    {
        try
        {
            string? key = fingerprint(ghost, capture.MapUid);
            if (key is null) return;
            string directory = Path.Combine(storage, "captured-replay-gears", capture.MapUid);
            Directory.CreateDirectory(directory);
            string path = Path.Combine(directory, key + ".json");
            string temporary = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
            try
            {
                File.WriteAllText(temporary, JsonSerializer.Serialize(capture, options));
                File.Move(temporary, path, overwrite: true);
            }
            finally { File.Delete(temporary); }
        }
        catch (Exception error) when (error is not OutOfMemoryException)
        {
            Console.Error.WriteLine($"Could not index the captured gear data: {error.Message}");
        }
    }

    public static CapturedReplayGear? FindMatch(string storage, CGameCtnReplayRecord replay, string mapUid,
        Func<CGameCtnGhost, string, string?> fingerprint, JsonSerializerOptions options)
    {
        string directory = Path.Combine(storage, "captured-replay-gears", mapUid);
        if (!Directory.Exists(directory) || replay.Ghosts is not { Count: > 0 } ghosts) return null;
        CapturedReplayGear? match = null;
        foreach (var ghost in ghosts)
        {
            string? key = fingerprint(ghost, mapUid);
            if (key is null) continue;
            var sidecar = ReadSmall<CapturedReplayGear>(Path.Combine(directory, key + ".json"), options);
            if (sidecar is null || sidecar.Version != 1 || sidecar.MapUid != mapUid
                || !ValidChanges(sidecar.Changes, sidecar.TimeMs)
                || !MatchesReplay(replay, sidecar.Login, sidecar.TimeMs)) continue;
            if (match is not null) return null;
            match = sidecar;
        }
        return match;
    }

    private static T? ReadSmall<T>(string path, JsonSerializerOptions options) where T : class
    {
        var file = new FileInfo(path);
        if (!file.Exists || file.Length is <= 0 or > MaxCaptureBytes) return null;
        using var stream = file.Open(FileMode.Open, FileAccess.Read, FileShare.Read | FileShare.Delete);
        return JsonSerializer.Deserialize<T>(stream, options);
    }

    private static bool ValidChanges(GearChange[]? changes, int finish)
    {
        if (changes is not { Length: > 0 and <= 8192 } || finish <= 0 || changes[0].TimeMs > 250) return false;
        int previous = -1;
        bool hasGear = false;
        foreach (var change in changes)
        {
            if (change.TimeMs <= previous || change.TimeMs > finish || change.Gear is < 0 or > 12)
                return false;
            previous = change.TimeMs;
            hasGear |= change.Gear > 0;
        }
        return hasGear;
    }

    internal static bool MatchesReplay(CGameCtnReplayRecord replay, string login, int timeMs) =>
        (replay.Time is null || replay.Time?.TotalMilliseconds == timeMs)
        && replay.Ghosts is { Count: > 0 } ghosts
        && (replay.Time is not null || ghosts.Count == 1)
        && ghosts.Count(ghost => Matches(ghost, login, timeMs)) == 1;

    internal static bool Matches(CGameCtnGhost ghost, string login, int timeMs) =>
        login.Length > 0 && string.Equals(ghost.GhostLogin, login, StringComparison.OrdinalIgnoreCase)
        // A manually saved Turbo replay can omit the race result but still retain
        // the exact recording duration. Only accept it when it matches a live finish.
        && (ghost.RaceTime ?? ghost.EventsDuration).TotalMilliseconds == timeMs;

    private sealed record CaptureRequest(string Id, string Root, long ArmedAt, long FinishedAt, bool Cancelled,
        string MapUid, string Login, int TimeMs, GearChange[]? Changes);
    private sealed record CaptureResult(string Id);
}

readonly record struct GearChange(int TimeMs, int Gear);
sealed record CapturedReplayGear(int Version, string ReplaySha256, string MapUid, string Login, int TimeMs,
    GearChange[] Changes);

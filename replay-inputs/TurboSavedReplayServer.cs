using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using GBX.NET;
using GBX.NET.Engines.Game;

static class TurboSavedReplayServer
{
    private const int MaxReplayBytes = 64 * 1024 * 1024;
    private const string Stm009File = "stm-009-recreation.Ghost.Gbx";

    public static int Run(string storagePath)
    {
        string storage = Path.TrimEndingDirectorySeparator(Path.GetFullPath(storagePath));
        string watcherKey = Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes(storage.ToUpperInvariant())));
        using var singleton = new Mutex(true, "slopReplay.TurboSavedReplays." + watcherKey, out bool started);
        if (!started)
            return 0;

        Directory.CreateDirectory(storage);
        string secret = Convert.ToHexString(RandomNumberGenerator.GetBytes(16));
        using var server = new TcpListener(IPAddress.Loopback, 0);
        server.Start();
        string address = $"http://127.0.0.1:{((IPEndPoint)server.LocalEndpoint).Port}/{secret}/";
        string endpoint = Path.Combine(storage, "turbo-saved-replays.json");
        byte[]? stm009 = null;
        using (var ghost = typeof(TurboSavedReplayServer).Assembly.GetManifestResourceStream(Stm009File))
        {
            if (ghost is not null)
            {
                using var bytes = new MemoryStream();
                ghost.CopyTo(bytes);
                stm009 = bytes.ToArray();
            }
        }
        File.WriteAllText(endpoint + ".tmp", JsonSerializer.Serialize(new { address, stm009 = stm009 is not null }));
        File.Move(endpoint + ".tmp", endpoint, overwrite: true);

        while (true)
        {
            using var client = server.AcceptTcpClient();
            try
            {
                client.ReceiveTimeout = 2000;
                client.SendTimeout = 5000;
                using var stream = client.GetStream();
                string request = ReadRequest(stream);
                string[] parts = request.Split(' ');
                bool isGet = parts.Length == 3 && parts[0] == "GET";
                string[] route = isGet ? parts[1].Split('/') : [];
                byte[]? body = route.Length == 4 && route[0].Length == 0 && route[1] == secret
                    ? ExportGhost(storage, route[2], route[3], stm009)
                    : null;
                string status = body is null ? "404 Not Found" : "200 OK";
                byte[] headers = Encoding.ASCII.GetBytes(
                    $"HTTP/1.1 {status}\r\nContent-Type: application/octet-stream\r\nContent-Length: {body?.Length ?? 0}\r\nConnection: close\r\n\r\n");
                stream.Write(headers);
                if (body is not null)
                    stream.Write(body);
            }
            catch (Exception error)
            {
                Console.Error.WriteLine($"Turbo replay request: {error.Message}");
            }
        }
    }

    private static string ReadRequest(Stream stream)
    {
        // Bound the read even if a local client sends an incomplete or malformed request.
        const uint EndOfHeaders = 0x0D0A0D0A;
        uint tail = 0;
        var firstLine = new StringBuilder();
        bool readingFirstLine = true;
        for (int index = 0; index < 8192; index++)
        {
            int value = stream.ReadByte();
            if (value < 0)
                break;
            tail = (tail << 8) | (uint)value;
            if (tail == EndOfHeaders)
                return firstLine.ToString();
            if (value == '\r')
                readingFirstLine = false;
            if (readingFirstLine)
                firstLine.Append((char)value);
        }
        return "";
    }

    private static byte[]? ExportGhost(string storage, string uid, string file, byte[]? stm009)
    {
        const string suffix = ".Ghost.Gbx";
        if (uid.Length is < 1 or > 64 || !uid.All(c => char.IsAsciiLetterOrDigit(c) || c is '-' or '_'))
            return null;
        if (file == Stm009File)
            return stm009;
        if (!file.StartsWith("saved-", StringComparison.Ordinal) || !file.EndsWith(suffix, StringComparison.Ordinal)
            || file.Length != 6 + 32 + suffix.Length || !file.AsSpan(6, 32).ToString().All(Uri.IsHexDigit))
            return null;

        string replayPath = Path.Combine(storage, "incoming-replays", uid, file[..^suffix.Length] + ".Replay.Gbx");
        var source = new FileInfo(replayPath);
        if (!source.Exists || source.Length > MaxReplayBytes)
            return null;

        var replay = Gbx.ParseNode<CGameCtnReplayRecord>(replayPath);
        if (replay.MapInfo?.Id != uid || replay.Ghosts is not { Count: > 0 } ghosts)
            return null;

        var ghost = ghosts.FirstOrDefault(candidate => candidate.RaceTime == replay.Time) ?? ghosts[0];
        using var output = new MemoryStream();
        ghost.Save(output);
        return output.ToArray();
    }
}

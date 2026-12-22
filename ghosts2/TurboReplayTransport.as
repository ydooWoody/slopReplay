#if TURBO
Net::Socket@ turboReplayListener;
Net::Socket@ turboReplayClient;
MemoryBuffer@ turboReplayPayload;
string turboReplayRoute;
uint64 turboReplayServeUntil;

void TurboReplayTransport_Stop() {
    if (turboReplayListener !is null) turboReplayListener.Close();
    if (turboReplayClient !is null) turboReplayClient.Close();
    @turboReplayListener = null;
    @turboReplayClient = null;
    @turboReplayPayload = null;
    turboReplayRoute = "";
}

bool TurboReplayTransport_Active() {
    return turboReplayListener !is null && turboReplayPayload !is null
        && LoadStillWanted() && Time::Now < turboReplayServeUntil;
}

void TurboReplayTransport_Respond(Net::Socket@ client) {
    string request;
    uint64 deadline = Time::Now + 1500;
    while (TurboReplayTransport_Active() && !client.IsHungUp() && Time::Now < deadline) {
        int available = client.Available();
        if (available > 0) {
            if (available > 8192 - int(request.Length)) return;
            request += client.ReadRaw(available);
            if (request.Contains("\r\n\r\n")) break;
        }
        yield();
    }
    if (!TurboReplayTransport_Active() || !request.Contains("\r\n\r\n")) return;
    auto lines = request.Split("\r\n", 2);
    auto parts = lines[0].Split(" ");
    bool head = parts.Length == 3 && parts[0] == "HEAD";
    bool matched = parts.Length == 3 && (head || parts[0] == "GET") && parts[1] == turboReplayRoute;
    uint size = matched ? turboReplayPayload.GetSize() : 0;
    string status = matched ? "200 OK" : "404 Not Found";
    if (!client.WriteRaw("HTTP/1.1 " + status + "\r\nContent-Type: application/octet-stream\r\nContent-Length: "
        + size + "\r\nConnection: close\r\n\r\n") || !matched || head) return;
    for (uint at = 0; at < size && TurboReplayTransport_Active();) {
        if (client.IsHungUp()) return;
        if (!client.IsReady()) { yield(); continue; }
        uint count = Math::Min(8192, size - at);
        turboReplayPayload.Seek(at);
        if (!client.Write(turboReplayPayload, count)) return;
        at += count;
        if (at < size) yield();
    }
}

void TurboReplayTransport_Run() {
    auto listener = turboReplayListener;
    while (listener is turboReplayListener && TurboReplayTransport_Active()) {
        auto client = listener.Accept();
        if (client !is null) {
            @turboReplayClient = client;
            try { TurboReplayTransport_Respond(client); }
            catch { warn("Could not serve the local Turbo replay."); }
            if (turboReplayClient is client) {
                client.Close();
                @turboReplayClient = null;
            }
        }
        yield();
    }
}

string TurboReplayTransport_Serve(MemoryBuffer@ payload) {
    if (payload is null || payload.GetSize() == 0) return "";
    TurboReplayTransport_Stop();
    for (uint i = 0; i < 8; i++) {
        uint16 port = uint16(Math::Rand(40000, 60000));
        Net::Socket socket;
        if (!socket.Listen("127.0.0.1", port)) continue;
        @turboReplayListener = socket;
        @turboReplayPayload = payload;
        turboReplayRoute = "/" + Crypto::RandomBase64(16, true) + "/replay.Ghost.Gbx";
        turboReplayServeUntil = Time::Now + 10000;
        startnew(CoroutineFunc(TurboReplayTransport_Run));
        return ":Url:http://127.0.0.1:" + port + turboReplayRoute;
    }
    return "";
}
#endif

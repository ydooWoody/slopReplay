#if MP4 || TURBO
void ReplayGear_ReadSidecar(Json::Value@ run, const string &in path, const string &in mapUid,
    ReplayGbxGhostSpan@ span) {
    if (run is null || span is null || span.login.Length == 0) return;
    string sidecar = path + ".gear.json";
    if (!IO::FileExists(sidecar)) return;

    try {
        {
            IO::File file(sidecar, IO::FileMode::Read);
            if (file.Size() == 0 || file.Size() > 524288) return;
        }
        auto data = Json::FromFile(sidecar);
        uint finish = uint(run["timeMs"]);
        if (uint(data["version"]) != 1 || uint(data["timeMs"]) != finish
            || string(data["mapUid"]) != mapUid || string(data["login"]).ToLower() != span.login.ToLower()) return;
        string digest = string(data["replaySha256"]).ToLower();
        if (digest.Length != 64) return;
        auto changes = data["changes"];
        if (changes.GetType() != Json::Type::Array || changes.Length == 0 || changes.Length > 8192 ||
            int(changes[0]["timeMs"]) > 250) return;
        int last = -1;
        bool hasGear = false;
        for (uint i = 0; i < changes.Length; i++) {
            auto change = changes[i];
            int time = int(change["timeMs"]), gear = int(change["gear"]);
            if (time <= last || time > int(finish) || gear < 0 || gear > 12) return;
            hasGear = hasGear || gear > 0;
            last = time;
        }
        if (!hasGear) return;
        IO::File replay(path, IO::FileMode::Read);
        uint size = replay.Size();
        if (size == 0 || size > ReplayGbxMaxBytes) return;
        string bytes = replay.Read(size).ReadString(size);
        if (bytes.Length != size || Crypto::Sha256(bytes).ToLower() != digest) return;
        run["capturedGears"] = changes;
        ReplayTrace("Verified captured gear sidecar | finish ms " + finish + " | changes " + changes.Length);
    } catch {
        warn("Could not read the captured gear sidecar for this replay.");
    }
}
#endif

// SlopReplay public API (consumers: add `dependencies = ["slopreplay"]` and import these).
// Implementations live in Exports_Impl.as (compiled as part of the plugin module).
namespace SlopReplay {
    import Json::Value@ ListGhosts() from "SlopReplay";
    import Json::Value@ Browse(const string &in dir) from "SlopReplay";   // replay browser listing; dir "" = current
    import bool LoadReplay(const string &in path) from "SlopReplay";
    import bool LoadPB() from "SlopReplay";
    import bool LoadMedal(uint level) from "SlopReplay";
    import bool LeaderboardFetch(uint offset) from "SlopReplay";
    import Json::Value@ Leaderboard() from "SlopReplay";
    import bool LoadLeaderboard(uint rank) from "SlopReplay";
    import void SetLockAll(bool on) from "SlopReplay";
    import void SetCameraType(uint camType) from "SlopReplay";
    import bool SetTurboSpectateCam(const string &in kind) from "SlopReplay";
    import void SetFollowCam(uint cam) from "SlopReplay";        // 1 behind far, 2 behind close, 3 internal (Follow camera)
    import bool Remove(uint instId) from "SlopReplay";
    import void RemoveAll() from "SlopReplay";
    import bool Spectate(uint instId) from "SlopReplay";
    import void StopSpectating() from "SlopReplay";
    import void StopSpectatingEx(bool respawn) from "SlopReplay";   // respawn=false: release the spectator clip instead
    import bool ResetCamera() from "SlopReplay";   // camera system auto target -> local vehicle (true if it changed)
    import Json::Value@ State() from "SlopReplay";
    import Json::Value@ RaceEntries() from "SlopReplay";   // diagnostic: raw race ghost add lists + what each entry resolves to
    import Json::Value@ NodProbe() from "SlopReplay";      // diagnostic: nod vtable signature (for LooksLikeNod on 32-bit)
    import Json::Value@ ReadWords(const string &in hexAddr, uint count) from "SlopReplay";  // diagnostic: guarded raw word window
    import void ShowWindow(bool visible) from "SlopReplay";
    import void SelectTab(const string &in tab) from "SlopReplay";   // "ghosts" | "playback" | "load" | "state"
    import void MoveWindow(int x, int y) from "SlopReplay";          // one-shot, ImGui coordinates
    // Time control (script modes only): ghost time in ms, or -1 when not started / unavailable.
    import int GetGhostTime(uint instId) from "SlopReplay";
    import bool Seek(uint instId, uint ghostTimeMs) from "SlopReplay";
    import bool SetPaused(uint instId, bool paused) from "SlopReplay";
    import bool SetSpeed(uint instId, float speed) from "SlopReplay";
    // Hands the clock back to the game (ghost snaps to the player's race time).
    import bool Resync(uint instId) from "SlopReplay";
    // Opens (visible=true) or closes the scrubber strip for a ghost.
    import bool ShowScrubber(uint instId, bool visible) from "SlopReplay";
}

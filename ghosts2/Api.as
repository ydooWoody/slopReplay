// Thin accessors over the ManiaPlanet 4 race API surface used by slopReplay++.
// Every member referenced here was checked against ~/Openplanet4/Openplanet.h.

CGameManiaPlanet@ App() {
    return cast<CGameManiaPlanet>(GetApp());
}

// CTrackManiaRace holds the live ghost list (RaceGhosts) and the PB toggle.
CTrackManiaRace@ CurrentRace() {
    auto app = App();
    if (app is null) return null;
    return cast<CTrackManiaRace>(app.CurrentPlayground);
}

// CTrackManiaRaceRules is the mode-script rules nod: RaceGhost_*, DataFileMgr, ScoreMgr, UIManager.
CTrackManiaRaceRules@ CurrentRules() {
    auto app = App();
    if (app is null) return null;
    return cast<CTrackManiaRaceRules>(app.PlaygroundScript);
}

CGameCtnChallenge@ CurrentMap() {
    auto rules = CurrentRules();
    if (rules !is null && rules.Map !is null) return rules.Map;
    auto app = App();
    if (app is null) return null;
#if TURBO
    return app.Challenge;   // Turbo dropped CGameManiaPlanet.RootMap; the same map is CGameCtnApp.Challenge
#else
    return app.RootMap;
#endif
}

string CurrentMapUid() {
    auto map = CurrentMap();
    if (map is null || map.MapInfo is null) return "";
    return map.MapInfo.MapUid;
}

// UIAll applies to every player's UI config at once; that is what Nadeo's UISequences lib walks.
CGamePlaygroundUIConfig@ UiAll() {
    auto rules = CurrentRules();
    if (rules is null || rules.UIManager is null) return null;
    return rules.UIManager.UIAll;
}

// The MwId used by ScoreMgr.Map_GetRecordGhost. UNVERIFIED in-game: Nadeo's own script
// reads a `declare Ident ... for User` instead, which has no reflected equivalent.
MwId LocalUserId() {
    auto rules = CurrentRules();
    if (rules is null) return MwId();
    string login = GetLocalLogin();
    for (uint i = 0; i < rules.Users.Length; i++) {
        auto u = rules.Users[i];
        if (u !is null && u.Login == login) return u.Id;
    }
    if (rules.Users.Length > 0 && rules.Users[0] !is null) return rules.Users[0].Id;
    return MwId();
}

// The player this session drives. Matching on GetLocalLogin() is right on a signed-in ManiaPlanet, but an
// offline install (every Turbo install without a Ubisoft session) reports an empty login and would then match
// nobody - so fall back to the only player there is. Solo has exactly one.
CTmRaceRulesPlayer@ LocalPlayer() {
    auto rules = CurrentRules();
    if (rules is null || rules.Players.Length == 0) return null;
    string login = GetLocalLogin();
    if (login.Length > 0) {
        for (uint i = 0; i < rules.Players.Length; i++) {
            auto p = rules.Players[i];
            if (p !is null && p.User !is null && string(p.User.Login) == login) return p;
        }
    }
    return rules.Players.Length == 1 ? rules.Players[0] : null;
}

// The local player's display name (GetLocalLogin() is the login; ghost nicknames are display names).
string LocalPlayerName() {
    auto rules = CurrentRules();
    if (rules is null) return "";
    string login = GetLocalLogin();
    for (uint i = 0; i < rules.Users.Length; i++) {
        auto u = rules.Users[i];
        if (u !is null && u.Login == login) return u.Name;
    }
    return rules.Users.Length > 0 && rules.Users[0] !is null ? string(rules.Users[0].Name) : "";
}

// Raw address of a nod (temporarily stores the handle in a scratch nod's first slot and reads it back).
// Turbo is 32-bit (MANIA32), so the slot is 4 bytes there and a u64 read would drag in the next field.
uint64 NodPointer(CMwNod@ nod) {
    if (nod is null) return 0;
    auto tmpNod = CMwNod();
#if MANIA32
    uint saved = Dev::GetOffsetUint32(tmpNod, 0);
    Dev::SetOffset(tmpNod, 0, nod);
    uint64 ptr = uint64(Dev::GetOffsetUint32(tmpNod, 0));
    Dev::SetOffset(tmpNod, 0, saved);
#else
    uint64 saved = Dev::GetOffsetUint64(tmpNod, 0);
    Dev::SetOffset(tmpNod, 0, nod);
    uint64 ptr = Dev::GetOffsetUint64(tmpNod, 0);
    Dev::SetOffset(tmpNod, 0, saved);
#endif
    return ptr;
}

// Reverse of NodPointer: a nod handle for a raw address (only for real CMwNod-derived objects).
CMwNod@ NodFromPointer(uint64 ptr) {
    if (!LooksLikeNod(ptr)) return null;
    auto tmpNod = CMwNod();
#if MANIA32
    uint saved = Dev::GetOffsetUint32(tmpNod, 0);
    Dev::SetOffset(tmpNod, 0, uint(ptr));
    CMwNod@ nod = Dev::GetOffsetNod(tmpNod, 0);
    Dev::SetOffset(tmpNod, 0, saved);
#else
    uint64 saved = Dev::GetOffsetUint64(tmpNod, 0);
    Dev::SetOffset(tmpNod, 0, ptr);
    CMwNod@ nod = Dev::GetOffsetNod(tmpNod, 0);
    Dev::SetOffset(tmpNod, 0, saved);
#endif
    return nod;
}

// True while the game's own in-game menu (Escape) is open.
bool InGameMenuOpen() {
    auto app = App();
    if (app is null) return false;
#if TURBO
    // The native campaign menu may miss the ManiaPlanetScriptAPI flag.
    if (app.Network !is null && app.Network.PlaygroundInterfaceScriptHandler !is null
        && app.Network.PlaygroundInterfaceScriptHandler.IsInGameMenuDisplayed) return true;
    auto mp = app.ManiaPlanetScriptAPI;
    return mp !is null && mp.ActiveContext_InGameMenuDisplayed;
#else
    if (app.Network is null) return false;
    auto pcs = app.Network.PlaygroundClientScriptAPI;
    return pcs !is null && pcs.IsInGameMenuDisplayed;
#endif
}

string TypeName(CMwNod@ nod) {
    if (nod is null) return "null";
    auto ty = Reflection::TypeOf(nod);
    return ty is null ? "?" : ty.Name;
}

string FormatTime(uint ms) {
    if (ms == 0 || ms == uint(-1)) return "--:--.---";
    return Time::Format(uint64(ms));
}

// Identity we can compare between a CGameGhostScript we hold and a CGameCtnGhost in RaceGhosts.
// CGameCtnGhost.Id is 0xffffffff for engine-loaded ghosts, so name+time is the only usable key.
string GhostKey(const string &in nickname, uint raceTime) {
    return Text::StripFormatCodes(nickname) + "|" + raceTime;
}

uint ScriptGhostTime(CGameGhostScript@ g) {
    auto res = GhostResult(g);
    if (res is null) return 0;
    int t = res.Time;
    return t < 0 ? 0 : uint(t);
}

// The legacy solo race (CTrackManiaRace1P - what the classic Campaigns menu and `play_campaign_map` without a
// mode script give you) does expose a CTrackManiaRaceRules nod, but it is not the one driving the race: its
// Players list is empty while the playground has the player, RaceGhost_Add returns MwId 0, and SpawnPlayer has
// nobody to spawn. Measured on A01 and A05, minutes after the race went live. A script-driven race
// (CTrackManiaRaceNew - PlayMap with a mode script, or a campaign whose mode script runs, e.g. CampaignSolo)
// has Players populated and takes ghosts normally.
// This is a hint for the UI only: it never disables a load, because a proxy that is wrong in some state
// would take away a feature that works.
bool Race_CanAddGhosts() {
    auto rules = CurrentRules();
    return rules !is null && rules.Players.Length > 0;
}

// A playground with no mode driving it has no rules nod, and with it none of the RaceGhost_* surface.
bool HasRulesScript() { return CurrentRules() !is null; }

// The mode script running the race ("TimeAttack", "CampaignSolo", "TMC_CampaignSolo", ...), for diagnostics:
// how a mode reacts to a spawn request is the one thing that differs between races that otherwise look alike.
string CurrentModeName() {
    auto rules = CurrentRules();
    return rules is null ? "" : string(rules.ServerModeName);
}

bool LocalPlayerSpawned() {
    auto p = LocalPlayer();
    return p !is null && p.IsSpawned;
}

// Suffix for a rejected add: name the usual cause instead of leaving the user with a bare rejection.
string AddRejectedWhy() {
    if (CurrentRules() is null) return " - " + NoModeHint + ".";
    return Race_CanAddGhosts() ? "." : " - " + ClassicRaceHint + ".";
}

const string ClassicRaceHint = "this race is the legacy solo playground (CTrackManiaRace1P), whose rules script has no players - RaceGhost_Add is refused there and only the ghosts picked in the game's own opponent dialog play. Start the map through a mode script (the title pack's Solo/Play flow) to load ghosts into it";

// Script modes only: restart the local player's run (a RaceGhost_Add'ed ghost only starts on the next spawn).
bool Race_RespawnLocal(uint delayMs = 1500) { return Race_SpawnLocal(delayMs); }

// Restart the local player's run. SpawnPlayer on an already-spawned player is enough: the engine rebuilds the
// ghost playback records from the pending add list on that spawn, measured on MP4 in both TimeAttack and
// CampaignSolo and on Turbo (2026-09-08 - add a ghost with RaceGhost_Add, call this, and the new ghost goes
// from "queued" to a live playback time within a frame).
//
// Do NOT unspawn first. It looks like the cleaner restart and it does work in TimeAttack, but CampaignSolo -
// the mode behind the game's own SOLO campaign, i.e. what most people play - owns spawning: UnspawnPlayer
// takes the car away and drops the map's challenge card back over the track, and from there every SpawnPlayer
// is discarded on the same frame, so the only way back into the run is the card itself. On Turbo it is worse
// again: the playground falls to the arcade attract mode and never comes back.
bool Race_SpawnLocal(uint delayMs) {
    auto rules = CurrentRules();
    auto p = LocalPlayer();
    if (rules is null || p is null || !Race_RunStarted()) return false;
#if TURBO
    TurboWatchLog_Step("Calling SpawnPlayer");
#endif
    rules.SpawnPlayer(p, 0, int(rules.Now) + int(delayMs));
#if TURBO
    TurboWatchLog_Step("SpawnPlayer returned");
#endif
    return true;
}

// Is there a run to restart? Not the same question as "is the player spawned". MP4's CampaignSolo parks the
// car on the track behind the map's challenge card (the GOLD/SILVER/BRONZE/PERSONAL RECORD panel) with
// IsSpawned true and RaceStartTime 0, and spawning from there takes the car away and leaves the card up until
// you pick a row - measured on A03, 2026-09-08. A started run always has a real RaceStartTime (TimeAttack
// sets it during the countdown, before the lights go green), so this is the honest gate for a restart.
bool Race_RunStarted() {
    auto p = LocalPlayer();
    return p !is null && p.IsSpawned && p.RaceStartTime > 0;
}

// The first vtable slot is one shared function for every CMwNod subclass, so "vtable is inside the exe image
// and its first entry is that function" is a cheap, strong test for whether an address is a nod at all. The
// slot's image offset is per-build; SlopReplay::NodProbe measures it (on Turbo it agreed across App, the race,
// the rules, the map, DataMgr and three CGameCtnGhosts).
#if TURBO
const uint64 NodBaseSlot_RVA = 0x55ce50;
#else
const uint64 NodBaseSlot_RVA = 0x141dc0;
#endif

// Vtable sanity check before treating an address as a nod (Reflection on a non-nod crashes the game).
bool LooksLikeNod(uint64 ptr) {
    if (ptr == 0 || (ptr & 7) != 0) return false;
    uint64 base = Dev::BaseAddress();
    uint64 vt = SafePtr(ptr);
    if (vt < base || vt >= base + 0x2000000 || (vt & 7) != 0) return false;
    return SafePtr(vt) == base + NodBaseSlot_RVA;
}


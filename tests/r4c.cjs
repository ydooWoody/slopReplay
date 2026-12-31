const fs=require('fs'), assert=require('assert/strict');
const pad=fs.readFileSync('ghosts2/ReplayPad.as','utf8'), hk=fs.readFileSync('ghosts2/Hotkeys.as','utf8'), scrub=fs.readFileSync('ghosts2/Scrubber.as','utf8');
assert(pad.includes('S_ReplayPadDetails = ReplayPadButton::LeftStickPress;'));
assert(pad.includes('S_ReplayPadRewind = ReplayPadButton::Unbound;'));
assert(pad.includes('S_ReplayPadCamera = ReplayPadButton::RightStickPress;'));
assert(pad.includes('S_ReplayPadRX = ReplayPadAxisAction::Camera;'));
assert(pad.includes('S_ReplayPadRY = ReplayPadAxisAction::Unbound;'));
assert(pad.includes('S_ReplayPadLX = ReplayPadAxisAction::CoarseSeek;'));
assert(pad.includes('S_ReplayPadLY = ReplayPadAxisAction::FineSeek;'));
assert(pad.includes('S_ReplayPadRewind, S_ReplayPadPreviousCamera, S_ReplayPadDetails'));
assert(pad.includes('hit == 10') && pad.includes('g_scrubShowDetails = !g_scrubShowDetails;'));
assert(scrub.includes('if (g_scrubShowDetails) {'));
assert(scrub.includes('g_specActive || g_specQueued !is null) return true;'));
assert(!pad.includes('UI::IsOverlayShown()'));
assert(hk.includes('UI::WantCaptureKeyboard()') && !hk.includes('UI::IsOverlayShown()'));
assert(hk.includes('port.IsDoingIME') && hk.includes('port.IsFocused') && hk.includes('race.Interface.ChatEntry'));
assert(scrub.includes('bool pointerReady = scrubReady;'));
function padGate(s) {return s.followed && s.clock && !s.menu && !s.ime && !s.chat && !s.drag && s.focus && s.gameUI;}
function keyboardGate(s) {return padGate(s) && !s.capture;}
const base={followed:true,clock:true,menu:false,ime:false,chat:false,drag:false,focus:true,gameUI:true,overlay:false,capture:false};
for(const overlay of [false,true])for(const capture of [false,true]){
 const s={...base,overlay,capture};
 assert(padGate(s));assert.equal(keyboardGate(s),!capture);
 for(const k of ['menu','ime','chat','drag'])assert(!padGate({...s,[k]:true}));
 for(const k of ['followed','clock','focus','gameUI'])assert(!padGate({...s,[k]:false}));
}
// Free mode gives native axes ownership; R3 remains a separate action.
function input(press,axis,free){if(free)axis=null;if(press&&axis)return null;return press||axis;}
assert.equal(input(null,'camera',true),null);
assert.equal(input('cycle camera','camera',true),'cycle camera');
assert.equal(input('details',null,false),'details');
console.log('R4c model/static: controller and hotkey overlay policy, new defaults, details shown independent of F3, native free camera axes retained.');

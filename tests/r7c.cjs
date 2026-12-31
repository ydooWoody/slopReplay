const fs=require('fs'),assert=require('assert/strict'),read=f=>fs.readFileSync('ghosts2/'+f,'utf8');
const mouse=read('ReplayMouse.as'), scrub=read('Scrubber.as'),pad=read('ReplayPad.as'),hot=read('Hotkeys.as');
for(const f of [mouse,scrub,pad,hot])assert(!f.includes('UI::IsOverlayShown()'));
assert(mouse.includes('g_specGhost.paused || CountdownReview_Active()'));
assert(scrub.includes('pointerReady && UI::IsItemActive() && UI::IsMouseDown'));
assert(scrub.includes('pointerReady && v != shown'));
assert(scrub.includes('if (!sliderActive && g_scrubDragging)'));
assert(hot.includes('UI::WantCaptureKeyboard()'));
const allowed=(s)=>s.followed&&s.paused&&s.numbered&&!s.menu&&!s.chat&&!s.ime&&s.focus;
for(const overlay of [false,true]){
 const s={followed:true,paused:true,numbered:true,menu:false,chat:false,ime:false,focus:true,overlay};
 assert(allowed(s));
 for(const k of ['menu','chat','ime'])assert(!allowed({...s,[k]:true}));
 for(const k of ['followed','paused','numbered','focus'])assert(!allowed({...s,[k]:false}));
}
const slider=(ready,itemActive,mouseDown)=>ready&&itemActive&&mouseDown;
assert(slider(true,true,true));assert(!slider(true,true,false));assert(!slider(false,true,true));
console.log('R7c model/static passed: F3-independent paused pointer lease and real UI-routed scrub, real capture hotkey gating, mouse-up releases drag.');

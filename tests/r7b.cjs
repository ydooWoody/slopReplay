const fs=require('fs'),assert=require('assert/strict'),read=f=>fs.readFileSync('ghosts2/'+f,'utf8');
const m=read('ReplayMouse.as'),main=read('Main.as'),spec=read('Spectate.as'),scrub=read('Scrubber.as');
assert(m.includes('ReplayMouse_Auto = 0')&&m.includes('ReplayMouse_ForceHide = 1')&&m.includes('ReplayMouse_ForceShow = 2'));
assert(m.includes('current is replayMouseOwner')&&m.includes('current.MouseVisibility = replayMousePreviousMode'));
assert(m.includes('replayMousePreviousMode = visibility')&&m.includes('port.MouseVisibility = ReplayMouse_ForceShow'));
assert(!m.includes('UI::IsOverlayShown()') && m.includes('S_ReplayMouseRecovery && g_specActive')&&m.includes('g_specGhost.paused || CountdownReview_Active()'));
assert(m.includes('g_turboCamVerified && TurboNumberedCameras.Find')&&m.includes('g_spectateCameraType == 1'));
assert(m.includes('replayMouseAttempts >= 3')&&m.includes('port.IsDoingIME')&&m.includes('InGameMenuOpen()'));
assert(main.includes('ReplayMouse_Release()')&&spec.includes('ReplayMouse_Release()'));
assert(!scrub.includes('UI::IsOverlayShown()'));
function tick(s,eligible,port,now){
 if(!eligible){if(s.owner===port&&port.mode===2)port.mode=s.prev;s.owner=null;s.attempts=0;s.eligible=false;return}
 if(!s.eligible){s.attempts=0;s.last=null;s.eligible=true}
 if(s.owner&&s.owner!==port)s.owner=null;
 if(s.owner&&port.mode!==2){s.owner=null;s.attempts=3;return}
 if((port.mode!==0&&port.mode!==1)||s.attempts>=3||(s.last!==null&&now-s.last<250))return;
 s.last=now;s.attempts++;s.prev=port.mode;if(!port.reject){port.mode=2;s.owner=port}
}
for(const type of ['normal driving','Free','menu','chat','running ghost']) {
 const state={},port={mode:1};tick(state,false,port,0);assert.equal(port.mode,1,type)
}
for(const mode of [0,1])for(const reason of ['resume','map loss','unload','native menu']){
 const state={},port={mode};tick(state,true,port,10);assert.equal(port.mode,2);tick(state,false,port,20);assert.equal(port.mode,mode,reason)
}
const a={},p={mode:0};tick(a,true,p,0);assert.equal(p.mode,2);p.mode=1;tick(a,true,p,300);assert.equal(p.mode,1);tick(a,true,p,600);assert.equal(p.mode,1);tick(a,false,p,700);assert.equal(p.mode,1);
const b={},q={mode:2};tick(b,true,q,0);tick(b,false,q,100);assert.equal(q.mode,2);
const c={},r={mode:1};tick(c,true,r,0);const other={mode:2};tick(c,false,other,100);assert.equal(other.mode,2);
const d={},bad={mode:1,reject:true};for(let t=10;t<3000;t+=10)tick(d,true,bad,t);assert.equal(d.attempts,3);
console.log('R7b model/static passed: Auto/ForceHide paused pad-to-mouse lease, resume/loss/unload, exact same-port restore, external changes respected, bounded retries and no-input overlay hygiene.');

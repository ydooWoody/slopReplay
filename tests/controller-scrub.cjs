const fs = require('fs'), assert = require('assert/strict');
const root = 'ghosts2/';
const pad = fs.readFileSync(root+'ReplayPad.as','utf8');
const scrub = fs.readFileSync(root+'Scrubber.as','utf8');
const hud = fs.readFileSync(root+'DrivingHud.as','utf8');
assert(pad.includes('ReplayPad_Block('));
assert(pad.includes('pressed > 1'));
assert(pad.includes('!g_specActive'));
assert(pad.includes('ghost.instId != g_specInstId'));
assert(!pad.includes('UI::IsOverlayShown()') && pad.includes('InGameMenuOpen()'));
assert(pad.includes('TurboPlaybackReadyForControl'));
assert(hud.includes('Scrubber_ConsumesMouse(mouse)'));
assert(scrub.includes('bool pointerReady = scrubReady;'));
assert(scrub.includes('UI::BeginDisabled(!pointerReady)'));
assert(scrub.includes('pointerReady && UI::IsItemActive()'));
assert(!scrub.includes('F3: enable mouse scrubbing.'));
assert(scrub.includes('pointerReady && v != shown'));
const rect = (m, mn, mx) => m[0]>=mn[0] && m[0]<=mx[0] && m[1]>=mn[1] && m[1]<=mx[1];
const owns = (m, valid=true, dragging=false) => valid && (dragging || rect(m,[600,920],[1260,1044]) || rect(m,[1220,890],[1254,918]));
assert(owns([1000,980])); assert(owns([1240,900])); assert(!owns([1000,900])); assert(!owns([1300,980])); assert(!owns([1000,980],false)); assert(owns([1300,870],true,true));
let armed=false, held=-1, last=0, repeating=false;
function tick(press, now, ready=true) {
  if(!ready){armed=false;held=-1;repeating=false;return null;}
  if(!press.length){armed=true;held=-1;repeating=false;return null;}
  if(press.length!==1){armed=false;held=-1;return null;}
  if(!armed)return null;
  let hit=press[0], fresh=held!==hit;
  if(fresh&&held>=0){armed=false;return null;}
  let seek=hit===1||hit===2;
  if(!fresh&&(!seek||now-last<(repeating?120:350)))return null;
  held=hit;last=now;repeating=!fresh;return hit;
}
assert.equal(tick([0],0),null); assert.equal(tick([],10),null);assert.equal(tick([0],20),0);assert.equal(tick([0],1000),null);
tick([],1001);assert.equal(tick([1],1002),1);assert.equal(tick([1],1300),null);assert.equal(tick([1],1352),1);assert.equal(tick([1],1472),1);
assert.equal(tick([1,2],1473),null);assert.equal(tick([2],1700),null);tick([],1701);assert.equal(tick([2],1702),2);
assert.equal(tick([2],1800,false),null);assert.equal(tick([2],1900),null);tick([],1905);assert.equal(tick([5],1910),5);
const target=(origin,finish,delta,back)=>{let bounded=Math.max(0,Math.min(origin,finish));return back?Math.max(0,bounded-delta):bounded+Math.min(delta,finish-bounded)};
for (let i=0;i<1000;i++){let finish=1000+i*5;assert(target(finish-10,finish,1000,false)===finish);assert(target(10,finish,1000,true)===0);}
console.log('Controller and scrub routing mock checks passed (2,000 boundary cases plus gate/edge/repeat checks). Native UI remains unverified.');

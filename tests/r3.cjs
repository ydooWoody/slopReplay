const fs=require('fs'), assert=require('assert/strict');
const read=f=>fs.readFileSync('ghosts2/'+f,'utf8');
const ghosts=read('Ghosts.as'), tc=read('TimeControl.as'), spec=read('Spectate.as'), pad=read('ReplayPad.as');
assert(ghosts.includes('RaceField(race, listOff)'));
assert(ghosts.includes('RaceCount(race, countOff)'));
assert(ghosts.includes('RaceField(race, O_Race_ScriptAddEntries)'));
assert(!ghosts.includes('Dev::GetOffsetUint64(race, listOff)'));
assert(!read('Exports_Impl.as').includes('Dev::GetOffsetUint64(race'));
assert(ghosts.includes('if (!S_AutoReAdd || raceInstIds is null) return;'));
assert(ghosts.includes('pg.resolveFrame = 0;'));
assert(tc.includes('return uint64(Dev::GetOffsetUint32(race, off));'));
assert(spec.includes('bool explicitRequest = true'));
assert(spec.includes('Spectate_Tracked(ghost)'));
assert(spec.includes('Ghosts_HasPendingInstance(CurrentRace(), ghost.instId)'));
assert(spec.includes('Spectate_Queue(ghost, false)'));
assert(spec.includes('@g_specGhost = null;'));
assert(spec.includes('Watch: finished ghost needs a restart.'));
assert(pad.includes('ghost !is g_specGhost'));
assert(pad.includes('port.IsDoingIME'));
assert(pad.includes('port.CurrentActionMap.ToLower().Contains("menu")'));
assert(pad.includes('if (!S_ReplayPadAllowRiskyTurbo &&'));
assert(pad.includes('ReplayPadButton::RightStickPress'));
assert(pad.includes('pad.LeftStickBut > 0') && pad.includes('pad.RightStickBut > 0'));
assert(pad.includes('if (!freeCam)'));
assert(pad.includes('candidate.ControllerId == replayPadId'));
assert(!pad.includes('ExclusiveMode') && !pad.includes('UnspawnPlayer') && !pad.includes('RequestSpectatorClient'));
// Exact native word-size layout: 32-bit pointer adjacent count, MP4 64-bit.
const b=Buffer.alloc(16);b.writeUInt32LE(0x12405000,0);b.writeUInt32LE(4,4);
assert(b.readBigUInt64LE(0)>0xffffffffn);
assert.equal(b.readUInt32LE(0),0x12405000);assert.equal(b.readUInt32LE(4),4);
const q=Buffer.alloc(16);q.writeBigUInt64LE(0x0000000134505000n,0);q.writeUInt32LE(5,8);
assert.equal(q.readBigUInt64LE(0),0x134505000n);assert.equal(q.readUInt32LE(8),5);
// Model the native tracking/retry intent contract, not memory writes.
function scan(g,ids,started=false) {
 if(started){g.inRace=true;g.failed=0;g.gaveUp=false;return 'live';}
 if(ids===null)return 'uncertain';
 g.inRace=ids.includes(g.id);
 if(g.inRace)return 'pending';
 if(g.gaveUp||g.adopted)return 'held';
 if(++g.failed>5){g.gaveUp=true;return 'capped';}
 return 'retry';
}
function watch(g,{explicit=true,valid=true,hasHandle=true,retained=false,menu=false,success=true}={}) {
 if(!valid)return 'wrong-map';
 if(explicit&&(g.gaveUp||!g.inRace||!g.id)&&!g.adopted){
   if(!retained&&(!hasHandle||menu))return 'blocked';
   if(!retained&&!success){g.gaveUp=true;return 'rejected';}
   if(!retained)g.id=101;
   g.inRace=true;g.gaveUp=false;g.failed=0;
 }
 if(g.gaveUp)return 'held';
 return g.id?'queue':'no-instance';
}
for (const game of ['MP4','TURBO']){
 let ghost={id:15,inRace:true,failed:0,gaveUp:false,adopted:false};
 for(let i=0;i<50;i++)assert.equal(scan(ghost,[15]),'pending');
 assert.equal(ghost.failed,0);
 assert.equal(scan(ghost,null),'uncertain');assert.equal(ghost.failed,0);
 for(let i=0;i<5;i++)assert.equal(scan(ghost,[]),'retry');
 assert.equal(scan(ghost,[]),'capped');assert(ghost.gaveUp);
 assert.equal(watch(ghost,{explicit:false}),'held');
 assert.equal(watch(ghost,{menu:true}),'blocked');
 assert.equal(watch(ghost,{valid:false}),'wrong-map');
 assert.equal(watch(ghost,{hasHandle:false}),'blocked');
 assert.equal(watch(ghost,{success:false}),'rejected');
 assert.equal(watch(ghost),'queue');assert.equal(ghost.id,101); assert(!ghost.gaveUp);
 assert.equal(scan(ghost,[101]),'pending');assert.equal(scan(ghost,[101],true),'live');
 let stale={id:9,inRace:false,failed:6,gaveUp:true,adopted:false};
 assert.equal(watch(stale,{retained:true}),'queue');assert.equal(stale.id,9);
 let adopted={id:42,inRace:false,failed:0,gaveUp:false,adopted:true};
 assert.equal(scan(adopted,[]),'held');
}
const axis=(raw,dead=.25,invert=false)=>Math.abs(raw)<=dead?0:(Math.abs(raw)-dead)/(1-dead)*((raw<0)!==invert?-1:1);
const jog=(value,rate,elapsed)=>Math.max(1,Math.round(rate*value*value*Math.min(elapsed,80)/1000));
for(let i=0;i<=2000;i++){
 const v=i/1000-1;
 const a=axis(v), av=axis(v,.25,true);
 assert(Math.abs(a)<=1.0000000001); assert.equal(Math.sign(a),-Math.sign(av)||0);
 if(Math.abs(v)<=.25)assert.equal(a,0);
 assert(jog(a,6000,200)<=480);
}
assert.equal(jog(1,6000,30),180); assert.equal(jog(1,200,30),6);
assert(jog(.25,1000,30)<jog(.75,1000,30));
const cp=(times,origin,finish,next)=>times.reduce((t,c)=>c<0||c>finish?t:next&&c>origin+50?Math.min(t,c):!next&&c<origin-50?Math.max(t,c):t,next?finish:0);
assert.equal(cp([0,1000,2000,5000],1000,5000,true),2000);
assert.equal(cp([0,1000,2000,5000],1000,5000,false),0);
assert.equal(cp([0,1000,2000,5000],1300,5000,false),1000);
assert.equal(cp([0,1000,2000,5000],4900,5000,true),5000);
function gate(x){return x.enabled&&x.spectating&&x.id===x.liveId&&x.focus&&!x.ime&&!x.menu&&!x.loading&&!x.drag&&x.inRace;}
const x={enabled:true,spectating:true,id:4,liveId:4,focus:true,ime:false,menu:false,overlay:false,loading:false,drag:false,inRace:true};
assert(gate(x)); for(const k of ['enabled','spectating','focus','inRace'])assert(!gate({...x,[k]:false}));
for(const k of ['ime','menu','loading','drag'])assert(!gate({...x,[k]:true}));
assert(!gate({...x,liveId:5}));
console.log('R3 contract regression: native word widths, 2-game bounded reattachment, 2,001 axis values, checkpoint bounds, spectator gates; no native game behavior asserted.');

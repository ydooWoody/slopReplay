const fs=require('fs'), assert=require('assert/strict'), read=f=>fs.readFileSync('ghosts2/'+f,'utf8');
const pad=read('ReplayPad.as'), spec=read('Spectate.as'), cam=read('CameraTarget.as');
assert(pad.includes('S_ReplayPadFastBack = ReplayPadButton::LeftTrigger'));
assert(pad.includes('S_ReplayPadFastForward = ReplayPadButton::RightTrigger'));
assert(pad.includes('S_ReplayPadFastStep = 5000'));
assert(pad.includes('hit == 11 || hit == 12'));
assert(pad.includes('hit == 1 || hit == 11 ? -1 : 1'));
assert(pad.includes('largeSeek ? Math::Clamp'));
const body=pad.slice(pad.indexOf('bool ReplayPad_Camera('),pad.indexOf('bool ReplayPad_FreeCam('));
assert(body.includes('TurboNumberedCameras')&&!body.includes('Spectate_CycleTurboCam')&&!body.includes('CamTarget_SetTurboCamKind'));
assert(body.includes('if (idx < 0) idx = 0'));
assert(cam.includes('cameraApplied = CamTarget_SetTurboCamKind'));
assert(spec.includes('Time::Now - g_specLostAt < 1800'));
assert(spec.includes('uint(current) + 500 < ghost.raceTime'));
assert(spec.includes('g_specPadCameraRecoverUntil = 0'));
function cycle(current,available,back=false){let cams=['Cam 1','Cam 2','Cam 3'].filter(c=>available.includes(c));if(!cams.length)return current;let i=cams.indexOf(current);return cams[i<0?0:(i+(back?cams.length-1:1))%cams.length]}
for(const start of ['Cam 1','Cam 2','Cam 3','Free','Ghost chase'])for(const back of [true,false]){
 let c=start; for(let i=0;i<1000;i++){c=cycle(c,['Cam 1','Cam 2','Cam 3','Free','Ghost chase'],back);assert(/^Cam [123]$/.test(c))}
}
assert.equal(cycle('Free',['Cam 2','Free']),'Cam 2');
assert.equal(cycle('Cam 1',['Cam 1','Cam 3','Free']),'Cam 3');
assert.equal(cycle('Cam 3',['Cam 1','Cam 3','Free']),'Cam 1');
const seek=(current,finish,delta)=>Math.max(0,Math.min(finish,current+delta));
for(let i=0;i<1000;i++){assert.equal(seek(i,10000,-5000),0);assert.equal(seek(10000-i,10000,5000),10000)}
function recovery(x){if(!x.lost)return 'attached';if(x.lostMs<800)return 'wait';if(x.switchRecent&&x.current>=0&&x.current+500<x.finish&&x.lostMs<1800)return 'cam1';return 'stop'}
assert.equal(recovery({lost:true,lostMs:900,switchRecent:true,current:10000,finish:30000}),'cam1');
assert.equal(recovery({lost:false}),'attached');
assert.equal(recovery({lost:true,lostMs:1800,switchRecent:true,current:10000,finish:30000}),'stop');
assert.equal(recovery({lost:true,lostMs:900,switchRecent:true,current:29800,finish:30000}),'stop');
assert.equal(recovery({lost:true,lostMs:900,switchRecent:false,current:10000,finish:30000}),'stop');
console.log('R5 model/static passed: 10,000 numbered camera cycles, Free escape, 2,000 trigger seek bounds, bounded same-ghost camera recovery and no automatic respawn.');

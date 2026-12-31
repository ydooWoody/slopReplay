const fs=require('fs'), assert=require('assert/strict'), read=f=>fs.readFileSync('ghosts2/'+f,'utf8');
const cam=read('CameraTarget.as'), spec=read('Spectate.as'), scrub=read('Scrubber.as');
assert(cam.includes('master.CurrentCam != uint(expectedIndex)'));
assert(cam.includes('camera is turboFollowCamera && camera.FollowedGameMobilId == turboFollowMobil'));
assert(cam.includes('cameraApplied && index >= 0 && !CamTarget_TurboVerify(index)'));
assert(cam.includes('master.CurrentCam == uint(index)) CamTarget_ApplyTurbo(id, index)'));
assert(cam.includes('id == CamId_None ? "" : Turbo_ActiveTrackCamera()'));
assert(cam.includes('Time::Now - g_turboCamMismatchAt >= 500'));
assert(cam.includes('Camera not following - Stop and Watch again'));
assert(spec.includes('if (g_specPadCameraSelected)'));
assert(scrub.includes('!g_turboCamVerified) title = "Watching replay: "'));
function verify(s){return s.index===s.want&&s.active===s.expected&&s.mobil===s.ghost&&s.ghost!==0}
const target={index:2,want:2,active:14,expected:14,mobil:77,ghost:77};
assert(verify(target));assert(!verify({...target,index:1}));assert(!verify({...target,mobil:0}));assert(!verify({...target,active:13}));assert(!verify({...target,ghost:0}));
function tick(s){if(s.track)return 'native';if(verify(s))return 'bound';if(s.index===s.want&&s.rebind){const rebound={...s,mobil:s.ghost};if(verify(rebound))return 'rebound'}if(s.numbered&&s.cam!=='Cam 1'&&(s.switchRecent||s.wait>=500)&&s.cam1Available)return 'cam1';if(s.wait>=1800)return 'manual';return 'waiting'}
assert.equal(tick({...target,mobil:0,rebind:true}),'rebound');
assert.equal(tick({...target,index:1,rebind:true,numbered:true,cam:'Cam 2',switchRecent:true,cam1Available:true}),'cam1');
assert.equal(tick({...target,index:1,numbered:true,cam:'Cam 1',wait:1800}),'manual');
assert.equal(tick({...target,track:true}),'native');
console.log('R6 model/static passed: active slot/target readback, one post-switch rebind, bounded fallback, native track camera preserved, new Watch camera reset.');

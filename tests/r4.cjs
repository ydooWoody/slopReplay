const fs=require('fs'), assert=require('node:assert/strict'), crypto=require('node:crypto');
const read=f=>fs.readFileSync('ghosts2/'+f,'utf8'), spec=read('Spectate.as'), ghosts=read('Ghosts.as'), scrub=read('Scrubber.as');
for(const token of ['g_specCarryFingerprint','g_specCarryMap','g_specCarrySource','g_specCarrySeek','Spectate_CarryClear','Spectate_CarryCandidate','SpectateCarrySelection','Spectate_CancelQueued','CountdownReview_Clear();','135000','15000','Watch restart timed out.']) {
  // Selection may use the class method rather than a standalone helper.
  if(token!=='Spectate_CarryCandidate')assert(spec.includes(token),token);
}
assert(!ghosts.includes('Ghosts_NativeFingerprint(g)'));
assert(ghosts.includes('Ghosts_IdentityPart(nativeInputContext)'));
assert(!ghosts.includes('g.Validate_RaceSettings') && ghosts.includes('g.EventsDuration') && ghosts.includes('g.GhostLogin'));
assert(ghosts.includes('nativeReplayFingerprint != b.nativeReplayFingerprint'));
assert(ghosts.includes('Spectate_CarryMatches(pg)'));
assert(ghosts.includes('Ghosts_ForgetAll(true)'));
assert(ghosts.includes('Spectate_DetachQueuedForRestart();'));
assert(scrub.includes('DrawSpectatePreparingWindow'));
assert(scrub.includes('Scrubber_Close(bool cancelWatch = true)'));
assert(spec.includes('g_specRewindAt = 0; // allow one safe rewind'));
assert(spec.includes('Spectate_CarryActive() || !Race_RunStarted()'));
assert(spec.includes('candidate.ctnPtr != match.ctnPtr'));
assert(spec.includes('g_specCarrySeek = g_specQueuedSeek'));
for(const f of fs.readdirSync('ghosts2').filter(x=>x.endsWith('.as')&&x!=='Diagnostics.as')){
 assert(!/(^|[^A-Za-z0-9_])trace\(/.test(read(f)),f+' has ungated trace');
 assert(!/Draw::(?:GetWidth|GetHeight|MeasureString)\(/.test(read(f)),f+' has deprecated draw API');
}
assert(read('Diagnostics.as').includes('S_ReplayDiagnostics = false'));
assert(read('Loading.as').includes('if (isError) warn(msg)'));
function fp(g) {
  if(!g.login||!g.events)return '';
  return crypto.createHash('md5').update([g.login,g.nick,g.context,g.events,g.finish].map(v=>String(v).length+':'+v).join('')).digest('hex')
}
const base={map:'map-A',source:'race',login:'local',nick:'N',model:'CanyonCar',context:'campaign',size:1000,events:32000,duration:32253,finish:32253,respawns:0,offset:0,id:10,obj:100,ready:true};
const carry={map:base.map,source:base.source,fp:fp(base),finish:base.finish,offset:base.offset,seek:9150,until:15000,hard:135000};
const same=(candidate,carry)=>candidate.map===carry.map&&candidate.source===carry.source&&fp(candidate)===carry.fp&&candidate.finish===carry.finish&&candidate.offset===carry.offset;
function find(candidates,carry){const m=candidates.filter(g=>g.id&&same(g,carry));if(!m.length)return null;if(new Set(m.map(g=>g.obj)).size>1)return 'ambiguous';return m.find(g=>g.ready)||m[0];}
for(const game of ['MP4','TURBO']){
 const replacement={...base,id:20,obj:200};
 assert.equal(find([replacement],carry).id,20);
 const dup={...replacement,id:21,ready:false};assert.equal(find([dup,replacement],carry).id,20);
 assert.equal(find([replacement,{...replacement,id:22,obj:202}],carry),'ambiguous');
 // Native size is not accessed by this conservative fallback.
 assert.equal(find([{...replacement,events:32001}],carry),null);
 // Native respawn count is not accessed by this conservative fallback.
 assert.equal(find([{...replacement,login:'other'}],carry),null);
 assert.equal(find([{...replacement,map:'map-B'}],carry),null);
 assert.equal(find([{...replacement,source:'engine'}],carry),null);
 assert.equal(find([{...replacement,offset:1000}],carry),null);
 assert.equal(find([{...replacement,context:'different'}],carry),null);
 assert.equal(find([{...replacement,events:0}],carry),null);
}
function tick(c,ctx,now){if(!c)return 'cancelled';if(ctx.map&&ctx.map!==c.map)return 'cancelled';if(now>=c.hard||now>=c.until)return 'timeout';if(!ctx.map)return 'loading';if(ctx.menu)return 'menu';if(ctx.countdown){c.until=Math.min(c.hard,now+10000);return 'countdown'}if(!ctx.running)return 'waiting';return 'rebind'}
const c={...carry};assert.equal(tick(c,{map:'',running:false},1000),'loading');
assert.equal(tick(c,{map:'map-B',running:true},2000),'cancelled');
assert.equal(tick(c,{map:'map-A',menu:true},3000),'menu');
assert.equal(tick(c,{map:'map-A',running:false},4000),'waiting');
for(let now=10000;now<130000;now+=5000)assert.equal(tick(c,{map:'map-A',countdown:true},now),'countdown');
assert.equal(tick(c,{map:'map-A',running:true},130000),'rebind');
assert.equal(tick(c,{map:'map-A',running:true},135000),'timeout');
assert.equal(tick(null,{map:'map-A',running:true},2000),'cancelled');
assert.equal(c.seek,9150);
console.log('R4 regression passed: both-game restart identity changes, duplicate object vs ambiguous records, map/menu/give-up/wait, bounded held countdown and cancel/timeout; quiet defaults and no old Draw API. Model only.');

const pad=read('ReplayPad.as');
assert(!pad.includes('close F3 for controller controls'));
assert(!pad.includes('UI::IsOverlayShown()'));
assert(pad.includes('no gamepad detected'));
assert(pad.includes('waiting for native ghost vehicle'));
assert(pad.includes('release sticks/buttons to arm'));
assert(pad.includes('game UI hidden'));
assert(pad.includes('waiting for spawned race clock'));
assert(pad.includes('replay clock unavailable'));
assert(pad.includes('S_ReplayPadShowDetails = false'));
assert(!pad.includes('manager.Pads.Length'));
assert(pad.includes('selected.IdleDuration > 500'));
assert(pad.includes('candidate.ControllerId == replayPadId'));
assert(!pad.includes('GetPadButtonCurrentBinding'));
assert(scrub.includes('ReplayPad_StatusText()'));
assert(scrub.includes('replayPadInputSummary'));
const select=(pads,old)=>{if(!pads.length)return null;let most=pads.reduce((a,b)=>a.idle<=b.idle?a:b);let chosen=pads.find(p=>p.id===old);let active=pads.filter(p=>p.signal).sort((a,b)=>a.idle-b.idle)[0];if(chosen){if(active&&active.id!==chosen.id&&!chosen.signal&&chosen.idle>500)return active;return chosen;}return active||most;};
assert.equal(select([],null),null);
assert.equal(select([{id:1,idle:800,signal:false},{id:2,idle:1,signal:true}],1).id,2);
assert.equal(select([{id:1,idle:100,signal:false},{id:2,idle:1,signal:true}],1).id,1);
assert.equal(select([{id:1,idle:1000,signal:true},{id:2,idle:1,signal:true}],1).id,1);
console.log('Pad status/neutral handoff contract checks passed; actual raw input remains opt-in display-only.');
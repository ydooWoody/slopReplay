const assert = require("node:assert/strict");
const fs = require("node:fs");
const read = file => fs.readFileSync(__dirname + "/../ghosts2/" + file + ".as","utf8").replaceAll("\r","");
const src = read("Sectors");
function fn(name) {
    const start = src.indexOf(name + "(");
    return src.slice(src.indexOf("{",start)+1,src.indexOf("\n}",start));
}
// Execute the production arithmetic and playback dispatch with mocked Openplanet objects.
function translate(s,game) {
    return s.replace(/#if (TURBO|MP4)\n([\s\S]*?)#endif/g,(_,g,t)=>game===g?t:"")
        .replaceAll(" is null"," === null").replaceAll(".Length",".length")
        .replaceAll(".ToLower()",".toLowerCase()").replaceAll("Math::Max","Math.max")
        .replaceAll("Math::Abs","Math.abs").replaceAll("UI::","UI.")
        .replaceAll(".InsertLast(",".push(").replaceAll("0.5f","0.5")
        .replace(/\b(u?int|auto|string|bool) /g,"let ");
}
function build(game,env) {
    const methods=src.slice(src.indexOf("    int Gap"),src.indexOf("\n}\n"))
        .replace(/    (int|bool|string) (\w+)\(u?int /g,"    $2(")
        .replace(/\b(Gap|Loss)\(i/g,"this.$1(i").replaceAll("this.Gap(i) {","Gap(i) {").replaceAll("this.Loss(i) {","Loss(i) {")
        .replace(/\b(Gap|Loss)\(worst/g,"this.$1(worst")
        .replace(/\b(primary|reference|worst|lapWidth|pbFirst)\b/g,"this.$1")
        .replace("(int(i) - 1) / this.lapWidth", "Math.trunc((int(i) - 1) / this.lapWidth)").replace("this.worst.InsertAt(rank, i)","this.worst.splice(rank,0,i)")
        .replace(/this.worst.Resize\((\d)\)/g,"this.worst.length=$1");
    const code = `
        const int=Math.trunc,uint=Math.trunc, GhostResult=g=>g, CurrentMapUid=()=>"map",Sector_Title=()=>"title",
          Sector_Laps=()=>env.laps,Lock_IsMember=g=>g.ready,DrivingHud_GhostModel=g=>g.car,
          TurboPlaybackReadyForControl=()=>env.ready,g_scrubDragging=false,TimeCtl_Own=g=>g.ready?g:null,
          Ctl_Seek=(g,t)=>env.calls.push(["seek",t]),Ctl_SetSpeed=(g,v)=>env.calls.push(["speed",v]),
          Ctl_SetPaused=(g,v)=>env.calls.push(["pause",v]),Lock_Enabled=()=>env.linked,
          UI={CloseCurrentPopup(){},Button:s=>s.endsWith("##loss"+env.clicked),Text(){},SameLine(){},TextDisabled(){},Separator(){}},
          FormatTime=String,AddSimpleTooltip=()=>{};
        let analysisLoopEnabled=true;
        class Review { primary=[]; reference=[]; worst=[]; lapWidth=0; pbFirst=false;
            ${translate(methods,game)}
        }
        function Sector_Read(ghost,times){${translate(fn("Sector_Read"),game)}}
        function Sector_Check(ghost,other,review){${translate(fn("Sector_Check"),game)}}
        function Sector_Delta(value){${translate(fn("Sector_Delta"),game)}}
        function Sector_Play(ghost,start){${translate(fn("Sector_Play"),game)}}
        function Sector_Draw(ghost,review){${translate(fn("Sector_Draw"),game)}}
        return (a,b,draw=false)=>{
            const r=new Review();r.reason=Sector_Check(a,b,r);
            if(!r.reason && draw)Sector_Draw(a,r);
            return r;
        }`;
    return new Function("env",code)(env);
}
function ghost(cp,pb=false,time=cp.at(-1)){
    return {sectorPB:pb,sectorMap:"map",sectorTitle:"title",ready:true,car:"StadiumCar",
        ghost:{Time:time,Checkpoints:cp},raceTime:time};
}
assert(read("Scrubber").includes("Analysis_DrawControls(pg, displayTime)"));
assert(read("ReplayAnalysis").includes("Sector_Draw(ghost, review)"));
assert(!fn("Sector_Play").includes("Lock_Set"));
for(const game of ["MP4","TURBO"]){
    const env={ready:true,laps:1,calls:[]}, check=build(game,env);
    const a=ghost([5000,7500,11700,16200],true),b=ghost([4000,8000,11200,14700]);
    const r=check(a,b);
    assert.equal(r.reason,""); assert.deepEqual(r.worst,[1,3,4]);
    assert.equal(r.Gap(3),500);assert.equal(r.Loss(3),1000);
    assert.deepEqual(check(b,a).worst,r.worst);
    assert.deepEqual(check(a,ghost(a.ghost.Checkpoints)).worst,[]);
    assert.deepEqual(check(ghost([10,20,30,40,50],true),ghost([9,18,27,36,45])).worst,[1,2,3]);
    assert.deepEqual(check(ghost([10,20],true),ghost([9,20])).worst,[1]);
    assert.deepEqual(check(ghost([10,20],true),ghost([11,22])).worst,[]);
    assert.deepEqual(check(ghost([5000,7500,11700],true,16200),b).worst,r.worst);
    for(const cp of [[],[1],[1,0,3,4],[1,2,2,4],[1,3,2,4],[1,2,3,-1],[1,2,3,4,5]])assert(check(a,ghost(cp)).reason);
    for(const fields of [{car:"BayCar"},{sectorTitle:"other"},{sectorMap:""},{sectorMap:"other"},
        {ready:false},{ghost:null},{sectorPB:true},{raceTime:123}])assert(check(a,{...b,...fields}).reason);
    if(game==="TURBO"){env.ready=false;assert(check(a,b).reason);env.ready=true}
    else assert(check(a,{...b,car:""}).reason);
    env.laps=3;assert(check(a,b).reason);
    env.laps=2;assert.equal(check(a,b).Point(2),"L1 end");assert.equal(check(a,b).Point(3),"L2 CP 1");
    for(const linked of [false,true]){
        env.linked=linked;
        for(const [i,start] of [[1,0],[3,6500],[4,10700]]){
            env.calls=[];env.clicked=i;check(a,b,true);
            assert.deepEqual(env.calls,[["seek",start],["speed",0.5],["pause",false]]);
        }
        env.calls=[];env.clicked=3;check(b,a,true);assert.equal(env.calls[0][1],7000);
    }
    env.laps=1;
    for(const n of [10,100,1000]){
        const cp=Array.from({length:n},(_,i)=>(i+1)*1000),x=ghost(cp,true),y=ghost(cp.map(t=>t*0.99));
        const runs=1000000/n;
        const start=performance.now();for(let k=0;k<runs;k++) check(x,y);
        console.log(game,n,"crossings",(1000*(performance.now()-start)/runs).toFixed(2),"us/check (Node)");
    }
    for(const file of process.argv.slice(2)){
        const actual=require("./local.cjs").result(file);
        if(actual.game!==game)continue;
        const pb=ghost(actual.cp,true,actual.time);
        const review=check(pb,ghost(actual.cp,false,actual.time));
        if(actual.time<=0||actual.cp.length<2)assert(review.reason);
        else {
            assert.equal(review.reason,"");assert.deepEqual(review.worst,[]);
            const faster=actual.cp.map(t=>t-1);
            assert.deepEqual(check(pb,ghost(faster,false,actual.time-1)).worst,[1]);
        }
        console.log(game,actual.cp.length,"local crossings",review.reason||"OK");
    }
}

const windows = read("SavedReplays").split("if (version == 8) {")[1].split("\n                }\n")[0];
const readTitle = new Function("chunk","size","row",translate(windows,"MP4")
    .replaceAll("Math::Min","Math.min")+";return row");
for(const file of process.argv.slice(2)){
    const b=fs.readFileSync(file);
    const first=21+8*b.readUInt32LE(17);
    assert.equal(b.readUInt32LE(first),8);
    let pos=12;
    const chunk={
        GetPosition:()=>pos,Seek:x=>pos=x,
        ReadUInt8:()=>b[first+pos++],
        ReadUInt32:()=>{pos+=4;return b.readUInt32LE(first+pos-4)},
        ReadString:n=>{pos+=n;return b.toString("utf8",first+pos-n,first+pos)}
    };
    for(let k=0;k<3;k++){
        const token=k===0?0x40000000:chunk.ReadUInt32();
        if(token===0x40000000||token===0x80000000)chunk.ReadString(chunk.ReadUInt32());
    }
    chunk.ReadUInt32();
    const start=pos;
    const xml=b.toString("utf8",0,17+b.readUInt32LE(13));
    assert.equal(readTitle(chunk,b.readUInt32LE(25),{}).recordedTitle,xml.match(/<header [^>]*title="([^"]+)"/)[1].toLowerCase());
    pos=start;
    assert.equal(readTitle(chunk,start+1,{}).recordedTitle,undefined);
}
console.log("Sector checks passed");

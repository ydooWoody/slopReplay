const fs=require("fs"),assert=require("assert/strict")
function decode(file){
 const b=fs.readFileSync(file),o=25+b.readUInt32LE(13), n=b.readUInt32LE(o)
 if(b[7]!=67||n>64000000||b.readUInt32LE(o-4))throw Error('Unsupported replay')
 const d=Buffer.alloc(n)
 let i=o+8,j=0,s=0
 function lit(k){assert(k<=n-j&&i+k<=b.length);b.copy(d,j,i,i+k);i+=k;j+=k;s=Math.min(k,4)}
 function ext(k){while(b[i]===0){k+=255;i++}return k+b[i++]}
 if(b[i]>17)lit(b[i++]-17)
 while(i<b.length){
 let c=b[i++],l,t,a
 if(c<16&&!s){lit(c?c+3:ext(18));continue}
 if(c<16||c>=64){t=c&3;a=c>=64?1+((c>>2)&7)+8*b[i++]:1+(c>>2)+4*b[i++]+(s===4?2048:0);l=c>=64?1+(c>>5):s===4?3:2}
 else{let mask=c<32?7:31;l=(c&mask)?(c&mask)+2:ext(mask+2);let z=b.readUInt16LE(i);i+=2;t=z&3;a=z>>2;if(c<32){a+=(c&8)*2048;if(!a){assert.equal(j,n);return d}a+=16384}else a++}
 assert(a>0&&a<=j&&l<=n-j);while(l--){d[j]=d[j-a];j++}lit(t)
 }
 throw Error('Truncated replay')
}
module.exports=decode
module.exports.result=function(file){
 const raw=fs.readFileSync(file),b=decode(file)
 const timePos=b.indexOf(Buffer.from("0520090350494b53","hex")),cpPos=b.indexOf(Buffer.from("0b20090350494b53","hex"))
 assert(timePos>=0&&cpPos>=0)
 const time=b.readInt32LE(timePos+12),n=b.readUInt32LE(cpPos+12)
 assert(n<=4096 && b.readUInt32LE(cpPos+8)===4+8*n)
 const cp=Array.from({length:n},(_,k)=>b.readInt32LE(cpPos+16+8*k))
 const game=raw.subarray(0,17+raw.readUInt32LE(13)).includes('title="TMTurbo@nadeolabs"')?'TURBO':'MP4'
 return {cp,time,game}
}

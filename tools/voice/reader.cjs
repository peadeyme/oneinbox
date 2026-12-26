const fs=require('fs');const b=fs.readFileSync(process.env.G2P||'inzo-g2p.bin');let at=8,P=[];const N=b.readUInt32LE(4);
for(let i=0;i<N;i++){const r=b.readUInt32LE(at),c=b.readUInt32LE(at+4),s=b.readFloatLE(at+8),z=b.readFloatLE(at+12);at+=16;const w=new Float32Array(r*c);
 if(s===0){for(let k=0;k<r*c;k++)w[k]=b.readFloatLE(at+4*k);at+=4*r*c}else{for(let k=0;k<r*c;k++)w[k]=(b[at+k]-z)*s;at+=r*c}at+=(4-at%4)%4;P.push({r,c,w})}
const even=x=>{const f=Math.floor(x),d=x-f;return d<.5?f:d>.5?f+1:f%2===0?f:f+1};
// the reading model was made with its numbers rounded to 256 steps on the way: rounding the same way reads the same
const seen=(xs,r)=>{for(const x of xs)for(let i=0;i<x.length;i++){if(x[i]<r[0])r[0]=x[i];if(x[i]>r[1])r[1]=x[i]}return r};
const round=(xs,r=[0,0])=>{seen(xs,r);const s=(r[1]-r[0])/255;if(s===0)return xs;const z=Math.max(0,Math.min(255,even(-r[0]/s)));for(const x of xs)for(let i=0;i<x.length;i++)x[i]=(Math.max(0,Math.min(255,even(x[i]/s)+z))-z)*s;return xs};
const D=512,H=6,K=64;
const mul=(x,m)=>{const o=new Float32Array(m.c);for(let i=0;i<m.r;i++){const v=x[i];if(v===0)continue;const q=i*m.c;for(let j=0;j<m.c;j++)o[j]+=v*m.w[q+j]}return o};
const norm=(x,m)=>{let s=0;for(let i=0;i<D;i++)s+=x[i]*x[i];const k=1/Math.sqrt(s/D+1e-6);const o=new Float32Array(D);for(let i=0;i<D;i++)o[i]=x[i]*k*m.w[i];return o};
const ff=(X,p,r1,r2)=>{const N=round(X.map(x=>norm(x,P[p])),r1),A=N.map(n=>{const a=mul(n,P[p+1]),g=mul(n,P[p+2]);for(let i=0;i<D;i++){const v=a[i];a[i]=.5*v*(1+Math.tanh(.7978845608*(v+.044715*v*v*v)))*g[i]}return a});round(A,r2);X.forEach((x,t)=>add(x,mul(A[t],P[p+3])))};
const attend=(q,ks,vs,n,bias)=>{const o=new Float32Array(H*K),s=new Float64Array(n);for(let h=0;h<H;h++){let mx=-1e30;for(let t=0;t<n;t++){let d=0;const k=ks[t];for(let i=h*K;i<h*K+K;i++)d+=q[i]*k[i];if(bias)d+=bias(h,t);s[t]=d;if(d>mx)mx=d}let z=0;for(let t=0;t<n;t++)z+=s[t]=Math.exp(s[t]-mx);for(let t=0;t<n;t++){const a=s[t]/z,v=vs[t];for(let i=h*K;i<h*K+K;i++)o[i]+=a*v[i]}}return o};
const add=(x,o)=>{for(let i=0;i<D;i++)x[i]+=o[i]};
const emb=(m,id)=>m.w.slice(id*D,id*D+D);
const bi=d=>{let r=d>0?16:0;d=Math.abs(d);return r+(d<8?d:Math.min(15,8+Math.trunc(Math.log(d/8)/Math.log(16)*8)))};
const uni=d=>d<16?d:Math.min(31,16+Math.trunc(Math.log(d/16)/Math.log(8)*16)); // d = how far back
exports.read=(text,max=256)=>{const ids=[...Buffer.from(text,'utf8')].map(x=>x+3);ids.push(1);const n=ids.length;let p=0;const E=P[p++],R=P[p++];const X=ids.map(i=>emb(E,i));
 for(let l=0;l<2;l++){const N=round(X.map(x=>norm(x,P[p]))),q=N.map(x=>mul(x,P[p+1])),k=N.map(x=>mul(x,P[p+2])),v=N.map(x=>mul(x,P[p+3]));const O=round(q.map((y,t)=>attend(y,k,v,n,(h,j)=>R.w[bi(j-t)*H+h])));X.forEach((x,t)=>add(x,mul(O[t],P[p+4])));ff(X,p+5);p+=9}
 const Y=round(X.map(x=>norm(x,P[p])));p++;const DE=P[p++],DR=P[p++],p0=p;const c=[0,1].map(l=>{const q=p0+14*l;return{k:Y.map(x=>mul(x,P[q+7])),v:Y.map(x=>mul(x,P[q+8])),sk:[],sv:[],g:[...Array(6)].map(()=>[0,0])}});
 let id=0,out=[],hr=[0,0];for(let s=0;s<max;s++){const x=emb(DE,id);for(let l=0;l<2;l++){const q=p0+14*l,C=c[l];let a=round([norm(x,P[q])],C.g[0])[0];C.sk.push(mul(a,P[q+2]));C.sv.push(mul(a,P[q+3]));add(x,mul(round([attend(mul(a,P[q+1]),C.sk,C.sv,s+1,(h,j)=>DR.w[uni(s-j)*H+h])],C.g[1])[0],P[q+4]));a=round([norm(x,P[q+5])],C.g[2])[0];add(x,mul(round([attend(mul(a,P[q+6]),C.k,C.v,n,null)],C.g[3])[0],P[q+9]));ff([x],q+10,C.g[4],C.g[5])}
  const g=mul(round([norm(x,P[p0+28])],hr)[0],P[p0+29]);id=0;for(let i=1;i<g.length;i++)if(g[i]>g[id])id=i;if(id===1)break;if(id>=3&&id<=258)out.push(id-3)}
 return Buffer.from(out).toString('utf8').trim()};
if(require.main===module&&process.argv[2]){const R=JSON.parse(fs.readFileSync(process.argv[2]));let ok=0,t=Date.now();for(const [v,r] of R){const o=exports.read(v);if(o===r)ok++;else console.log(v,'|',r,'|',o)}console.log(ok,'/',R.length,(Date.now()-t)/R.length,'ms')}

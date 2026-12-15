// 앱 안 녹음 시험: 마이크 대신 합성 허밍을 흘려 넣는다. 카운트인 1박 시각에 맞춰(또는 일부러 늦게) 부르고, 코드 점수와 지연 측정을 확인한다.
// 사용: node test_rec.js   (Playwright 필요)
const {chromium}=require('playwright'),path=require('path');
const MEL=[[71,68,64,68],[76,73,68,73],[69,73,76,73],[71,66,71,75]]; // E C#m A B 위의 코드톤 (make_hum.py와 같음)
(async()=>{
 const b=await chromium.launch({args:['--autoplay-policy=no-user-gesture-required']});
 const p=await b.newPage();const errs=[];p.on('pageerror',e=>errs.push(e.message));
 await p.goto('file://'+path.join(__dirname,'../index.html'));
 await p.evaluate(()=>{navigator.mediaDevices.getUserMedia=async()=>{const c=AC(),d=c.createMediaStreamDestination();window.__d=d;return d.stream};
   window.__sing=(T,bt,mel,delay)=>{const c=AC();mel.flat().forEach((m,k)=>{const t=T+delay+k*bt,f=440*2**((m-69)/12);
     [1,2,3].forEach((h,j)=>{const o=c.createOscillator(),g=c.createGain();o.frequency.value=f*h;g.gain.setValueAtTime(0,t);g.gain.linearRampToValueAtTime([.3,.1,.05][j],t+.04);g.gain.setValueAtTime([.3,.1,.05][j],t+bt*.85);g.gain.linearRampToValueAtTime(0,t+bt*.92);o.connect(g).connect(window.__d);o.start(t);o.stop(t+bt)})})};
   window.__clap=(times)=>{const c=AC();times.forEach(t=>{const n=c.createBufferSource(),buf=c.createBuffer(1,c.sampleRate*.03,c.sampleRate),x=buf.getChannelData(0);for(let i=0;i<x.length;i++)x[i]=(Math.random()*2-1)*(1-i/x.length);n.buffer=buf;n.connect(window.__d);n.start(t)})}});
 await p.fill('#bars','4');await p.dispatchEvent('#bars','change');
 async function run(delay,lat){
   await p.fill('#lat',String(lat));await p.dispatchEvent('#lat','change');
   await p.click('#rec');await p.waitForFunction(()=>RECNOW&&RECNOW.T1);
   await p.evaluate(([mel,d])=>__sing(RECNOW.T1,RECNOW.bt,mel,d),[MEL,delay]);
   await p.waitForFunction(()=>!RECNOW&&HUM,null,{timeout:30000});
   const ok=await p.evaluate(()=>tl.slice(0,4).map(c=>cname(c)+':'+Math.round(c.r.fit*100)).join(' '));
   const bad=await p.evaluate(()=>[9,11,4,1].map((s,i)=>({s:(s-keyRoot+12)%12,q:i===3?'m':'',start:i*4,len:4})).map(c=>{const [a,b]=spanOf(c);return cname(c)+':'+Math.round(fitRange(a,b,c).fit*100)}).join(' '));
   const first=await p.evaluate(()=>Math.round((tA-REC.base)*1000));
   console.log(`늦게 부름 ${delay*1000}ms, 보정 ${lat}ms → 첫 소리가 1박보다 ${first}ms 뒤 / 맞는 진행 ${ok} / 틀린 진행 ${bad}`)}
 await run(0,0);
 await run(.15,150);
 await run(.15,0);
 // 지연 측정: 손뼉을 클릭보다 120ms 늦게 친다
 await p.click('#calib');await p.waitForFunction(()=>RECNOW&&RECNOW.clicks);
 await p.evaluate(()=>__clap(RECNOW.clicks.slice(2).map(t=>t+.12)));
 await p.waitForFunction(()=>!RECNOW,null,{timeout:20000});
 console.log('지연 측정 결과', await p.inputValue('#lat'),'ms (기대: 손뼉 120ms + 시험 장치 자체 지연, 위 첫 줄의 첫 소리 지연과 비슷한 값) ·', await p.textContent('#recinfo'));
 console.log('녹음 파일 링크', await p.evaluate(()=>!$('recdl').hidden));
 console.log('오류', errs);
 await b.close();
})();

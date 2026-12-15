// 사용: python3 make_hum.py && node test_fit.js   (npm i playwright 필요)
const {chromium}=require('playwright'),fs=require('fs'),path=require('path');
(async()=>{
 
 const page=path.join(__dirname,'../index.html');

 const b=await chromium.launch();const p=await b.newPage({viewport:{width:1000,height:900}});
 const errs=[];p.on('pageerror',e=>errs.push(e.message));
 await p.goto('file://'+page);
 await p.setInputFiles('#hf',{name:'hum.wav',mimeType:'audio/wav',buffer:fs.readFileSync(path.join(__dirname,'hum.wav'))});await p.waitForTimeout(4000);
 console.log('맞는 진행', await p.evaluate(()=>tl.slice(0,4).map(c=>cname(c)+':'+Math.round(c.r.fit*100)).join(' ')));
 console.log('틀린 진행', await p.evaluate(()=>[9,11,4,1].map((s,i)=>({s:(s-keyRoot+12)%12,q:i===3?'m':'',start:i*4,len:4})).map(c=>{const [a,b]=spanOf(c);return cname(c)+':'+Math.round(fitRange(a,b,c).fit*100)}).join(' ')));
 console.log('오류', errs);
 await b.close();
})();

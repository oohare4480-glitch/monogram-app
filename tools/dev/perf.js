const w=t=>new Promise(r=>setTimeout(r,t)),out=[];
const bench=()=>{const t=performance.now();let x=0;for(let i=0;i<3e6;i++)x=(x*31+i)|0;return Math.round(performance.now()-t)};
out.push('WebAssembly='+typeof WebAssembly+' WebGL='+!!document.createElement('canvas').getContext('webgl')+' 計算'+bench()+'/'+bench()+'ms 画面更新='+location.pathname);
const rec=async(name,f)=>{let on=true,last=performance.now(),g=[];const t=x=>{g.push(x-last);last=x;on&&requestAnimationFrame(t)};requestAnimationFrame(t);await f();on=false;g=g.slice(1).sort((a,b)=>a-b);const b=g.filter(x=>x>34);out.push(name+': コマ'+g.length+' 中央'+Math.round(g[g.length>>1])+' 遅い5%'+Math.round(g[Math.floor(g.length*.95)])+' 最大'+Math.round(g.at(-1))+' 34ms超'+b.length+'回/計'+Math.round(b.reduce((a,x)=>a+x,0))+'ms')};
await rec('一覧で静止3秒',()=>w(3000));
await rec('一覧を送る6秒',async()=>{for(let i=0;i<300;i++){scrollBy(0,18);await new Promise(r=>requestAnimationFrame(r))}});
out.push('--- 一覧まで: 動画'+document.querySelectorAll('ytm-rich-item-renderer, ytm-video-with-context-renderer, ytm-compact-video-renderer').length+'件\n'+(document.documentElement.dataset.probe||'なし'));dispatchEvent(new CustomEvent('nf-go',{detail:'/shorts/'}));await w(7000);
await rec('ショート再生3秒',()=>w(3000));
const swipe=async()=>{const el=document.elementFromPoint(innerWidth/2,innerHeight*.6);const T=(n,y)=>{const t=new Touch({identifier:1,target:el,clientX:innerWidth/2,clientY:y,pageX:innerWidth/2,pageY:y});el.dispatchEvent(new TouchEvent(n,{bubbles:true,cancelable:true,touches:n==='touchend'?[]:[t],targetTouches:n==='touchend'?[]:[t],changedTouches:[t]}))};let y=innerHeight*.7;T('touchstart',y);for(let i=0;i<12;i++){await new Promise(r=>requestAnimationFrame(r));y-=innerHeight*.045;T('touchmove',y)}T('touchend',y)};
for(let i=0;i<3;i++){const p=location.pathname,t=performance.now();let ch=0;await rec('ショートを払う'+(i+1),async()=>{await swipe();for(let k=0;k<25;k++){await w(100);if(!ch&&location.pathname!==p)ch=performance.now()-t}});out.push('  切替まで'+Math.round(ch)+'ms')}
out.push('--- フィルター内訳(ページを開いてから)\n'+(document.documentElement.dataset.probe||'なし'));return out.join('\n')

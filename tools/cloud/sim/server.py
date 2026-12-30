"""試験用のにせのサイト(インスタ・YouTube・X)。GitHubの使い捨てのMacの中だけで動かす。
その Mac の /etc/hosts で、3つのサイトの名前をこのサーバーへ向けるので、本物のサイトには一度もつながらない。
  sudo python3 server.py 証明書.pem 鍵.pem 動画.mp4 記録ファイル"""
import http.server, json, os, socket, ssl, sys, time
from urllib.parse import urlparse
CERT, KEY, CLIP, LOG = sys.argv[1:5]; MOVIE = open(CLIP, 'rb').read()
# サムネと投稿の絵。2本目は横書きの「殺す」、4本目は縦書きの「明日殺す」、ほかは問題のない絵
IMG = {n: open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'img', n + '.jpg'), 'rb').read() for n in ('good', 'bad', 'tate', 'me')}
HEAD = '<!doctype html><html lang="ja"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">'
GOOD = ['駅前のパン屋でくるみパンを買った。焼きたてでとてもおいしかった', '夕焼けがきれいだったので、川まで歩いた', '猫が膝の上で寝ているので動けない', '新しいカメラで花の写真をたくさん撮った', '友だちとカレーを作って食べた']
IG = HEAD + '''<style>body{margin:0;background:#fff;font:15px system-ui}@media(prefers-color-scheme:dark){body{background:#0c1014;color:#fff}}.top{position:fixed;top:0;left:0;right:0;z-index:5;background:#e44;display:flex;height:44px;align-items:center;justify-content:space-between;padding:0 16px;box-sizing:border-box;transition:transform .3s}.top.off{transform:translateY(-60px)}h1{margin:0}#nav{position:fixed;bottom:0;left:0;right:0;height:50px;background:#fff}article{padding:12px 16px 40px;border-bottom:1px solid #999}.p{height:380px;margin:10px 0}main{padding-top:44px}</style>
<div class="top" id="top"><h1><div role="button"><svg aria-label="Instagram" width="100" height="28"></svg></div></h1><a id="plus" href="#"><svg width="24" height="24"></svg></a><a href="/notifications/"><svg width="24" height="24"></svg><span style="background:rgb(255,48,64);width:8px;height:8px;display:inline-block"></span></a></div>
<main id="list"></main><div id="nav"><a href="/"></a><a href="/direct/inbox/"></a><a href="/explore/"></a><a href="/me_test/"><img alt=""></a></div>
<script>const G=%s,add=(k)=>{for(let i=0;i<k;i++){const n=list.childElementCount,a=document.createElement('article');a.innerHTML=`<header><a href="/user${n}/">user${n}</a></header><div class="p" style="background:hsl(${n*47%%360} 60%% 70%%)"></div><section><a href="/p/x${n}/"><time datetime="2026-12-26">1時間</time></a></section><div><span dir="auto">${G[n%%5]} ${n}</span></div>`;list.append(a)}};
// 本物と同じく、起動の画面(まっ白)のあとに、少し遅れて一覧が出る
setTimeout(()=>add(14),700);const t=document.getElementById('top');let l=0;addEventListener('scroll',()=>{if(Math.abs(scrollY-l)>4){t.classList.toggle('off',scrollY>l&&scrollY>60);l=scrollY}if(scrollY+innerHeight>document.body.scrollHeight-900)add(6)})</script></html>''' % GOOD
# IG_SOFT を付けて動かすと、ホームの印をもう一度押したときに、ページごとではなく新しい一覧だけが届く(本物のインスタがどちらなのかは分からないので、finger.sh は届くほう、run.sh は届かないほうで試す)
if os.environ.get('IG_SOFT'): IG = IG.replace('</html>', '''<script>document.querySelector('#nav a[href="/"]').addEventListener('click',(e)=>{e.preventDefault();const x=new XMLHttpRequest();x.open('GET','/graphql/query');x.onload=()=>{JSON.parse(x.responseText);list.replaceChildren();add(14);for(const s of list.querySelectorAll('[dir=auto]'))s.textContent='新しい投稿 '+s.textContent};x.send()})</script></html>''')
# SPA を付けて動かすと、本物と同じく、アカウントや投稿を、ページを開き直さずに中身の入れ替えで見せる(重ねて開く・左端から引いて戻る動きを試すため。pad.sh と tour.sh)
SPA = os.environ.get('SPA')
if SPA: IG = IG.replace('if(scrollY+innerHeight', 'if(!window.kept&&scrollY+innerHeight').replace('</html>', '''<script>{let y=0;
const who=(n)=>`<header style="padding:14px 16px;display:flex;align-items:center;gap:16px"><a href="/" id="prev"><svg aria-label="戻る" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M15 4l-8 8 8 8"/></svg></a><b>${n}</b></header><p style="padding:0 16px">投稿 24件 フォロワー 120人</p><div style="display:grid;grid-template-columns:repeat(3,1fr);gap:2px">${[...Array(24)].map((_,i)=>`<i style="aspect-ratio:1;background:hsl(${i*37%360} 60% 75%)"></i>`).join('')}</div>`;
const draw=()=>{const u=/^\\/(user\\d+)\\/$/.exec(location.pathname)?.[1];if(u){if(!window.kept){window.kept=[...list.childNodes];y=scrollY}list.innerHTML=who(u);t.style.display='none';scrollTo(0,0)}else if(window.kept){list.replaceChildren(...window.kept);window.kept=null;t.style.display='';scrollTo(0,y)}};
const GO={go(p){history.pushState({},'',p);setTimeout(draw,150)}};addEventListener('popstate',()=>setTimeout(draw,30));
for(const a of document.querySelectorAll('#nav a'))a.__reactFiber$t={memoizedProps:{value:GO},return:null};
addEventListener('click',(e)=>{const a=e.target.closest?.('a[href]');if(!a||e.defaultPrevented)return;if(a.id==='prev'){e.preventDefault();history.back()}else if(/^\\/user/.test(a.getAttribute('href'))){e.preventDefault();GO.go(a.getAttribute('href'))}})}</script></html>''')
# SWEEP を付けて動かすと、横に動く部品が入る(画面のどこを横に払ってもSNSが切り替わる動きが、その部品のじゃまをしないかを見る。sweep.sh)。
# インスタ: ストーリーの列・iPhoneが送る写真の列(A)・プログラムが送る写真の列(B)  X: 時間のバー  YouTube: 札の列。動いたかどうかは、画面の字(列 0 など)に出す
SWEEP = os.environ.get('SWEEP')
if SWEEP:
    a = '<main id="list"></main>'; assert IG.count(a) == 1 and IG.count('main{padding-top:44px}') == 1
    IG = IG.replace(a, '<div id="tray">' + ''.join('<i role="img" aria-label="物語%d"></i>' % n for n in range(1, 16)) + '</div><div id="said">列 0</div>' + a).replace('main{padding-top:44px}', '''main{padding-top:0}#tray{display:flex;overflow-x:auto;padding:54px 0 0;height:90px}#tray i{flex:0 0 74px;height:74px;margin:4px 6px;border-radius:50%;background:#fb8}#top[style*="none"]~#tray,#top[style*="none"]~#said{display:none}.p{height:190px!important}
.snap{display:flex;overflow-x:auto;scroll-snap-type:x mandatory;height:190px}.snap i{flex:0 0 100%;scroll-snap-align:center;background:#9bf}.snap i:nth-child(2){background:#7d9}.snap i:nth-child(3){background:#e9a}.prog{position:relative;overflow:hidden;height:190px;margin:0;padding:0;list-style:none}.prog li{position:absolute;inset:0;background:#cb7}.prog li:nth-child(2){background:#7bc}.prog li:nth-child(3){background:#c7b}''').replace('</html>', '''<script>{
tray.addEventListener('scroll',()=>{said.textContent='列 '+Math.round(tray.scrollLeft)});
const dress=()=>{const q=list.querySelectorAll('article');if(!q[1]||q[0].dataset.w)return;q[0].dataset.w=1;const [A,B]=[...q].map((x)=>x.querySelector('.p')),say=(p,t)=>{p.nextElementSibling.querySelector('b').textContent=t};
for(const [p,n] of [[A,'A'],[B,'B']]){p.setAttribute('role','img');p.setAttribute('aria-label','写真'+n);p.nextElementSibling.insertAdjacentHTML('beforeend','<b style="display:block">写真'+n+' 1/3</b>')}
A.innerHTML='<div class="snap"><i></i><i></i><i></i></div>';const s=A.firstChild;s.addEventListener('scroll',()=>say(A,'写真A '+(Math.round(s.scrollLeft/s.clientWidth)+1)+'/3'));
B.innerHTML='<ul class="prog"><li></li><li></li><li></li></ul>';const u=B.firstChild;let i=0,x0=0,dx=0;const go=(d)=>[...u.children].forEach((l,k)=>{l.style.transform=`translateX(calc(${(k-i)*100}% + ${d}px))`});go(0);
u.addEventListener('touchstart',(e)=>{x0=e.touches[0].clientX;dx=0},{passive:true});u.addEventListener('touchmove',(e)=>{dx=e.touches[0].clientX-x0;go(dx)},{passive:true});
for(const n of ['touchend','touchcancel'])u.addEventListener(n,()=>{if(dx<-40&&i<2)i++;if(dx>40&&i>0)i--;dx=0;go(0);say(B,'写真B '+(i+1)+'/3')})};
new MutationObserver(dress).observe(list,{childList:true});dress()}</script></html>''')
# LATE=ミリ秒 を付けて動かすと、読み直した直後のしばらくは、上の段も下のメニューもまだ無い。本物のインスタは組み立てに何秒かかかる。そのあいだに、アプリのロゴの段が消えないかを見る
LATE = os.environ.get('LATE')
# FUDE を付けて動かすと、インスタとXの3つ目の投稿が、縦書きの筆文字の絵(「いじめるヤツって…クズが」。test/tate.py が作る)になる。読み取って消せるかを見る(run.sh)
if os.environ.get('FUDE'):
    IMG['fude'] = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'img', 'tate', 'ng-fude1.jpg'), 'rb').read()
    a = '60% 70%)"></div>'; assert IG.count(a) == 1; IG = IG.replace(a, '''60% 70%)">${n==2?'<img alt="" width="340" height="380" style="object-fit:cover" src="https://scontent.cdninstagram.com/v/FUDE2.jpg?x=1">':''}</div>''')
def late(h):   # 上の段と下のメニューを <template> に入れておき(まだページに無いのと同じ)、読み直しのときだけ、あとから置く
    for a, b in (('<div class="top" id="top">', '<template><div class="top" id="top">'), ('</a></div>\n<main', '</a></div></template>\n<main'), ('<div id="nav">', '<template><div id="nav">'),
                 ('</a></div>\n<script>', '''</a></div></template>\n<script>const PUT={},WAIT=performance.getEntriesByType('navigation')[0]?.type==='reload'||localStorage.late?%d:0;for(const q of document.querySelectorAll('template')){const e=document.adoptNode(q.content.firstElementChild);PUT[e.id]=e;if(WAIT)setTimeout(()=>q.replaceWith(e),WAIT);else q.replaceWith(e)}</script>\n<script>''' % int(LATE)),
                 ("const t=document.getElementById('top')", 'const t=PUT.top')): assert h.count(a) == 1, a; h = h.replace(a, b)
    return h.replace("document.querySelectorAll('#nav a')", "PUT.nav.querySelectorAll('a')").replace("document.querySelector('#nav a[href=\"/\"]')", "PUT.nav.querySelector('a[href=\"/\"]')")
if LATE: IG = late(IG)
X = HEAD + '''<meta name="theme-color" content="#FFFFFF"><style>body{margin:0;font:15px system-ui;background:#fff}</style><div id="react-root"><div id="top" style="position:fixed;top:0;left:0;right:0;background:#fff;z-index:3;transition:transform .4s"><div style="height:53px;display:flex;align-items:center;padding:0 16px"><div><button data-testid="DashButton_ProfileIcon_Link" style="width:32px;height:32px;padding:0;border:0"><div data-testid="UserAvatar-Container-me_test"><img src="https://pbs.twimg.com/profile_images/1/me_normal.jpg" width=32 height=32></div></button></div></div><nav><div role="tablist" style="height:53px;border-bottom:1px solid #ddd;padding:16px;box-sizing:border-box">おすすめ　　フォロー中</div></nav></div>
<main style="padding-top:106px"><div id="feed" style="position:relative"></div></main><a data-testid="AppTabBar_Home_Link" href="/home" style="position:fixed;bottom:0;left:0;right:0;height:80px;background:#fff">ホーム</a></div><div id="layers"></div><script>
const G=%s,feed=document.getElementById('feed'),H=300,cells=[];let gen=0;feed.style.height='90000px';
const html=(n)=>`<article data-testid="tweet" role="article"><div style="padding:12px 16px;border-bottom:1px solid #ddd;height:275px;background:hsl(${(n*31+gen*90)%%360} 70%% 95%%)"><a href="/u${n}">なまえ${n}</a> <a href="/u${n}/status/${n}"><time datetime="2026-12-28">${n}分</time></a><div data-testid="tweetText" lang="ja" dir="auto"><span>${gen?'新しい投稿 ':''}${G[n%%5]} #${n}</span></div><div data-testid="tweetPhoto"><img src="https://pbs.twimg.com/media/${n==1?'BAD':'OK'}${n}?format=jpg&name=small" style="width:240px;height:135px;display:block;margin-top:8px"></div></div></article>`;
const draw=()=>{const a=Math.max(0,Math.floor(scrollY/H)-3);for(let n=a;n<a+12;n++){const c=cells[n%%12];if(c.n===n+'/'+gen)continue;c.n=n+'/'+gen;c.style.transform=`translateY(${n*H}px)`;c.innerHTML=html(n)}};
setTimeout(()=>{for(let i=0;i<12;i++){const c=document.createElement('div');c.dataset.testid='cellInnerDiv';c.style.cssText='position:absolute;left:0;right:0';feed.append(c);cells.push(c)}draw()},600);
let l=0;addEventListener('scroll',()=>{document.getElementById('top').style.transform=scrollY>l&&scrollY>60?'translateY(-53px)':'';l=scrollY;if(cells.length)draw()});
document.querySelector('[data-testid=AppTabBar_Home_Link]').addEventListener('click',async(e)=>{e.preventDefault();await fetch('/i/api/graphql/abc/HomeTimeline?x=1');gen++;draw()});
document.querySelector('[data-testid=DashButton_ProfileIcon_Link]').addEventListener('click',()=>{layers.innerHTML='<div data-testid="mask" style="position:fixed;inset:0;background:#0006;z-index:9"></div><div style="position:fixed;inset:0 25%% 0 0;background:#fff;z-index:10;padding:30px">プロフィール<br>ブックマーク</div>'})</script></html>''' % GOOD
if os.environ.get('FUDE'): a = "${n==1?'BAD':'OK'}"; assert X.count(a) == 1; X = X.replace(a, "${n==1?'BAD':n==2?'FUDE':'OK'}")
if SPA: X = X.replace('</html>', '''<script>{const M=document.querySelector('main'),T=document.getElementById('top');let y=0;
const draw=()=>{const m=/^\\/u(\\d+)/.exec(location.pathname);let v=document.getElementById('post');if(m){if(!v){y=scrollY;v=document.createElement('div');v.id='post';M.before(v)}v.innerHTML='<div style="height:53px;display:flex;align-items:center;gap:24px;padding:0 16px"><button id="prev" aria-label="戻る" style="border:0;background:none;font-size:22px">←</button><b>ポスト</b></div>'+html(+m[1]);T.style.display=M.style.display='none';scrollTo(0,0)}else if(v){v.remove();T.style.display=M.style.display='';scrollTo(0,y)}};
addEventListener('popstate',()=>setTimeout(draw,30));
addEventListener('click',(e)=>{const a=e.target.closest?.('a[href^="/u"]');if(a){e.preventDefault();history.pushState({},'',a.getAttribute('href'));setTimeout(draw,120)}else if(e.target.closest?.('#prev'))history.back()})}</script></html>''')
if SWEEP:
    a = '<div data-testid="tweetPhoto">'; assert X.count(a) == 1 and X.count('#ddd;height:275px;') == 1
    X = X.replace('#ddd;height:275px;', '#ddd;height:275px;overflow:hidden;').replace(a, '''${n===0?'<div class="seek" role="img" aria-label="時間のバー" style="touch-action:none;height:44px;background:#345;margin:6px 0"></div><div>バー 0</div>':''}''' + a).replace('</html>', '''<script>addEventListener('pointermove',(e)=>{const s=e.target.closest?.('.seek');if(s)s.nextElementSibling.textContent='バー '+Math.round(e.clientX)})</script></html>''')
# XNEW を付けて動かすと、Xが新しい作りになる(2026-12-29に、本人のiPhoneで出ているのはこちら。xnew.html)
def own(n): return open(os.path.join(os.path.dirname(os.path.abspath(__file__)), n), encoding='utf8').read()
SHORTS = own('shorts.html')   # ショート(続きの番号は、住所から開いたときにしか付かない)
if os.environ.get('XNEW'): X = own('xnew.html').replace('window.__gap??20000', '5000').replace('%GOOD%', json.dumps(GOOD, ensure_ascii=False))
# TAPS を付けて動かすと、ページに届いた指の場所を、サーバーの記録に残す(押したのに何も起きないとき、ページまで届いたのかを見分ける)
if os.environ.get('TAPS'): IG, X = [h.replace('</html>', '''<script>for(const n of ['pointerdown','click'])addEventListener(n,(e)=>{const a=e.target.closest?.('a[href]');fetch('/tick?'+n+'='+Math.round(e.clientX)+','+Math.round(e.clientY)+'&on='+encodeURIComponent(a?a.getAttribute('href'):e.target.nodeName),{keepalive:true}).catch(()=>{})},true)</script></html>''') for h in (IG, X)]
YT = '''<meta name="theme-color" content="#ffffff"><style>body{margin:0;font:15px system-ui;background:#fff}ytm-mobile-topbar-renderer{display:block;height:48px;position:fixed;top:0;left:0;right:0;background:#4e4;z-index:3}ytm-rich-item-renderer{display:block;height:290px}.t{height:220px}</style><ytm-app><ytm-mobile-topbar-renderer><button class="topbar-button-search-button">検索</button></ytm-mobile-topbar-renderer><div class="page-container" style="padding-top:48px"></div></ytm-app><script>
const G=%s;let gen=0;
const card=(v,t,i)=>{const a=document.createElement('ytm-rich-item-renderer');a.innerHTML=`<ytm-media-item><a class="media-item-thumbnail-container" href="/watch?v=${v}"><img class="t" ${i>7?'loading="lazy"':''} src="https://i.ytimg.com/vi/${v}/mqdefault.jpg" style="display:block;width:100%%;object-fit:cover;background:hsl(${(i*67+gen*110)%%360} 60%% 60%%)"></a><div class="media-item-details"><div class="media-item-info"><div class="media-item-metadata"><a href="/watch?v=${v}"><h3 class="media-item-headline"><span class="ytAttributedStringHost">${t}</span></h3></a></div></div></div></ytm-media-item>`;return a};
const draw=()=>{const l=[];for(let i=0;i<40;i++)l.push(card('abcdefgh'[gen%%8].repeat(9)+(10+i),(gen?'新しい動画 ':'')+G[i%%5]+' '+i,i));document.querySelector('.page-container').replaceChildren(...l)};
// 隠すべき動画を、一番上に1つ足す(App/Deck.swift の試験から呼ぶ。読み直したあとの一覧には、隠す動画が入っていないため)
window.gloom=()=>{document.querySelector('.page-container').prepend(card('zzzzzzzzz10','自殺した人の話',1));return 1};
setTimeout(draw,900);
// 本物と同じく、ページの中のリンクでホームをもう一度開くと、新しい一覧だけを受け取って入れ替える
addEventListener('click',async(e)=>{const a=e.target.closest('a[href]');if(!a||new URL(a.href).pathname!=='/')return;e.preventDefault();await fetch('/youtubei/v1/browse?x=1',{method:'POST'});gen++;draw()})</script>''' % GOOD
if SWEEP:
    a = '<div class="page-container" style="padding-top:48px"></div>'; assert YT.count(a) == 1
    YT = YT.replace(a, '<div id="chips" style="display:flex;overflow-x:auto;padding:54px 0 6px">' + ''.join('<i role="img" aria-label="札%d" style="flex:0 0 84px;height:36px;margin:0 6px;border-radius:9px;background:#ccc"></i>' % n for n in range(1, 13)) + '</div><div id="said">札の列 0</div><div class="page-container"></div>') + '''<script>chips.addEventListener('scroll',()=>{said.textContent='札の列 '+Math.round(chips.scrollLeft)})</script>'''
# 動画の画面。本物と同じく、画面が隠れたら自分で止めようとする。1秒ごとに、どこまで流れたかをサーバーへ知らせる
FILM = '''<div style="height:48px"></div><div id="player-container-id" style="position:relative"><div id="movie_player"><video id="v" playsinline webkit-playsinline style="width:100%;aspect-ratio:16/9;background:#000"></video></div><div id="player-endscreen" hidden style="position:absolute;inset:0;background:#000;color:#fff;font:14px system-ui"><div class="ytwPlayerEndscreenTopPanel" style="display:flex"><div class="ytwPlayerEndscreenHeader" style="display:flex;padding:16px"><span id="upnext-in-message">8 秒後に次の動画を再生</span></div></div></div></div><p>試験の動画</p><script>
// 本物と同じく、ページの中を指で触っていなければ、始める直前に自分で音を消す(2026-12-29に、公開されているプログラムで確かめた)
let auto=false,hand=false;addEventListener('touchstart',()=>{hand=true},true);Object.assign(document.getElementById('movie_player'),{isMuted:()=>v.muted,isMutedByMutedAutoplay:()=>auto,mute(){v.muted=true},unMute(){v.muted=false;auto=false}});
const go=()=>{if(location.pathname!=='/watch')return;v.src='/clip.mp4';const at=parseInt(new URLSearchParams(location.search).get('t'))||0;if(at)v.addEventListener('loadedmetadata',()=>{v.currentTime=at},{once:true});if(!hand&&!v.muted){v.muted=true;auto=true}v.play().catch(e=>fetch('/tick?err='+encodeURIComponent(e)))};go();
document.addEventListener('visibilitychange',()=>{fetch('/tick?page-saw='+document.visibilityState,{keepalive:true});if(document.hidden)v.pause()});
document.addEventListener('click',(e)=>{const a=e.target.closest('a[href]');if(a){e.preventDefault();history.pushState({},'',a.href);go()}});
setInterval(()=>fetch('/tick?t='+v.currentTime.toFixed(1)+'&paused='+v.paused+'&vis='+document.visibilityState,{keepalive:true}).catch(()=>{}),1000)</script>'''
# 動画の画面は、住所の最後が #nfplayer(サーバーからは見えない)なので、ページの中で選ぶ。目印は、アプリ(App/sites.js)が先に読んで消し、sessionStorage に控えている
TUBE = HEAD + '<body style="margin:0;background:#fff"><script>window.ytcfg={get:(k)=>k==="LOGGED_IN"};const P=%s;document.write(P[+(location.pathname==="/watch"||sessionStorage.nfplayer==="1")])</script></body></html>' % json.dumps([YT, FILM]).replace('</', '<\\/')
PICK = own('pick.html')   # 本人確認の画面
ME = own('me.html')   # 自分のプロフィール(投稿0件。名前を押すと、アカウントの一覧の窓が開く)
# ログインの画面。押すと2つ目のアカウント(me_two)になる。住所に ?pick が付いていれば、本人確認の画面を通る。本物と同じく、ページの一番下にもボタンがある
LOGIN = HEAD + '''<body style="margin:0;font:15px system-ui;background:#fff;position:relative;min-height:100dvh"><form style="padding:90px 30px"><h2>ログイン(試験)</h2><input name="username" placeholder="ユーザーネーム" style="font-size:14px;display:block;width:100%%;height:40px;margin:12px 0"><input %s name="pw" placeholder="パスワード" style="font-size:14px;display:block;width:100%%;height:40px;margin:12px 0"><button type="button" id="in">ログイン</button><p>これは試験のためのにせの画面です。本物のサイトではありません。</p></form><button type="button" id="new" style="position:absolute;bottom:16px;left:30px;right:30px;height:44px">新しいアカウントを作成</button><script>document.getElementById('in').onclick=()=>{if(/pick/.test(location.search)){location.href='/auth_platform/challengepicker/?apc=x';return}document.cookie='acc=two;path=/;max-age=99999';location.href='%s'}</script></html>'''
# ログイン前の最初のページ(cookie に out=1 があるとき)。本物は、iPadの幅では、左に寄った小さな箱になる(2026-12-29に、本人のiPadの写真で確かめた並び)
FRONT = HEAD + '''<body style="margin:0;font:15px system-ui;background:#fff"><style>@media(prefers-color-scheme:dark){body{background:#0c1014!important;color:#fff}}</style><header style="display:flex;justify-content:space-between;padding:14px 16px 20px;border-bottom:1px solid #8885"><b>Instagram</b><a href="/accounts/login/">ログイン</a></header><p style="text-align:center">日本語</p><div style="width:350px;border:1px solid #8885;box-sizing:border-box;padding:40px 30px;margin-top:200px;text-align:center"><h1>Instagram</h1><p>親しい友達と日常の瞬間をシェアしよう。</p><button type="button">Instagramを開く</button><p><a href="/accounts/login/">ログイン</a> または <a href="/accounts/emailsignup/">登録</a></p></div></body></html>'''
HANG = [0]
class S(http.server.BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'
    def log_message(self, *a): pass
    def out(self, body, kind='text/html; charset=utf-8', code=200, more={}):
        self.send_response(code); self.send_header('Content-Type', kind); self.send_header('Content-Length', str(len(body))); self.send_header('Cache-Control', 'no-store')
        for k, v in more.items(): self.send_header(k, v)
        self.end_headers(); self.wfile.write(body)
    def do_GET(self):
        u, host = urlparse(self.path), self.headers.get('Host', ''); open(LOG, 'a').write('%.2f %s %s\n' % (time.time(), host, self.path[:160]))
        if host in ('i.ytimg.com', 'pbs.twimg.com', 'scontent.cdninstagram.com'):
            k = 'me' if 'profile_images' in u.path else 'bad' if '/BAD' in u.path or '/vi/aaaaaaaaa11/' in u.path else 'tate' if '/vi/aaaaaaaaa13/' in u.path else 'fude' if '/FUDE' in u.path else 'good'; return self.out(IMG[k], 'image/jpeg')
        if u.path == '/a.jpg': return self.out(IMG['me'], 'image/jpeg')   # 覚えているアカウントの絵
        if u.path == '/tick': return self.out(b'', 'text/plain')
        if u.path == '/hang': HANG[0] = time.time() + float(u.query or 0); return self.out(b'', 'text/plain')
        if u.path == '/clip.mp4':
            r = self.headers.get('Range', ''); n = len(MOVIE)
            if not r.startswith('bytes='): return self.out(MOVIE, 'video/mp4', more={'Accept-Ranges': 'bytes'})
            a, _, b = r[6:].partition('-'); a = int(a or 0); b = min(n - 1, int(b) if b else n - 1)
            return self.out(MOVIE[a:b + 1], 'video/mp4', 206, {'Accept-Ranges': 'bytes', 'Content-Range': f'bytes {a}-{b}/{n}'})
        if u.path == '/graphql/query': time.sleep(0.5); return self.out(json.dumps({'data': {'xdt_api__v1__feed__timeline__connection': {'edges': []}}, 'pad': 'x' * 600}).encode(), 'application/json')
        if 'HomeTimeline' in u.path or '/browse' in u.path: time.sleep(0.6); return self.out(b'{}', 'application/json')
        while time.time() < HANG[0]: time.sleep(0.2)   # 電波が悪くて、ページだけが届かないときのまね(/hang?秒数 で始まり、/hang?0 で終わる)
        time.sleep(0.15); page = IG if 'instagram' in host else X if host in ('x.com', 'www.x.com') else SHORTS if u.path.startswith('/shorts') else TUBE
        # アカウントの切り替えの試験: ログインの画面と、名前の違うホーム
        two = 'acc=two' in self.headers.get('Cookie', ''); to = 'https://m.youtube.com/' if 'google' in host else '/home' if page is X else '/'
        if 'google' in host or u.path.startswith(('/accounts/login', '/accounts/emailsignup', '/i/flow/login')): page = LOGIN % ('type="password"', to)
        elif 'instagram' in host and (u.path.startswith(('/auth_platform', '/odd')) or host.startswith('accountscenter')): page = PICK   # /odd は、アプリの知らない住所
        elif page is IG and 'out=1' in self.headers.get('Cookie', '') and not two: page = FRONT.replace('<button type="button">Instagramを開く', '<img alt="me_testのプロフィール写真" width="80" height="80" src="/a.jpg"><br><button type="button">続ける') if 'tap=1' in self.headers.get('Cookie', '') else FRONT
        elif page is IG and u.path in ('/me_test/', '/me_two/'): page = ME
        elif page is IG and SWEEP and u.path.startswith('/direct/inbox'): page = ME.replace('<main>', '<main style="position:fixed;inset:44px 0 0;overflow:auto"><div role="button">メッセージをさがす(試験)</div>')   # メッセージの一覧。上の名前を押すと、同じ窓が開く
        self.out((page.replace('me_test', 'me_two') if two else page).encode())
    do_POST = do_GET
class V(http.server.ThreadingHTTPServer):
    address_family = socket.AF_INET6
    def server_bind(self): self.socket.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0); super().server_bind()
# 手元で試すとき(ポートを指定したとき)は、このPCの中からしかつながらないようにする(Windowsの許可の窓を出さない)
s = http.server.ThreadingHTTPServer(('127.0.0.1', int(sys.argv[5])), S) if len(sys.argv) > 5 else V(('::', 443), S); c = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); c.load_cert_chain(CERT, KEY); s.socket = c.wrap_socket(s.socket, server_side=True, do_handshake_on_connect=False)   # 1本の接続が黙っていても、ほかの接続を待たせない
s.serve_forever()

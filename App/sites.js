// YouTube と X: 「アプリを開く」「アプリをダウンロード」のような案内だけを、描かれる前に消す
if (/(^|\.)(youtube|x)\.com$/.test(location.hostname)) {
  const APP = /^(アプリを(ダウンロード|開く|入手|使う|利用(する)?)|アプリで(開く|見る)|Open (the )?app|Open in app|Get (the )?app|Download (the )?app|Use (the )?app)$/i;
  // 「Xを開く」「YouTubeアプリで視聴」の窓は、窓の×を押したのと同じに閉じる(中身は後ろで見られる)
  const NAG = /^(Xを開く|Open X|YouTube ?アプリで(視聴|見る|開く)|Watch in (the )?YouTube app)$/i;
  const nag = (x) => {
    const d = x.closest('[role="dialog"], dialog'); if (!d || d.dataset.nfGone !== undefined) return; d.setAttribute("data-nf-gone", "");
    const shut = () => [...d.querySelectorAll("button")].find((b) => /^(閉じる|Close)$/i.test(b.getAttribute("aria-label") || b.textContent.trim()) || (b.querySelector("svg") && !b.textContent.trim()))?.click(); setTimeout(shut, 0);
  };
  const look = (root) => {
    const w = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    for (let n = root.nodeType === 3 ? root : w.nextNode(); n; n = root.nodeType === 3 ? null : w.nextNode()) {
      const t = n.data.trim(); if (NAG.test(t)) { const x = n.parentElement; setTimeout(() => nag(x), 0); continue; } if (t.length > 24 || !APP.test(t)) continue;
      const x = n.parentElement?.closest('a, button, [role="button"], [role="link"]'); if (x && x.textContent.trim() === t && !x.closest("footer, nav[role='navigation']")) x.setAttribute("data-nf-gone", "");
    }
  };
  new MutationObserver((ms) => { for (const m of ms) if (m.type === "characterData") look(m.target); else for (const n of m.addedNodes) if (n.nodeType === 3 || (n.nodeType === 1 && !/^(script|style)$/.test(n.localName))) look(n); }).observe(document, { childList: true, subtree: true, characterData: true });
  const css = () => document.documentElement?.append(Object.assign(document.createElement("style"), { textContent: "[data-nf-gone]{display:none!important}html[data-nf-bar] :is(ytm-mobile-topbar-renderer,[data-nf-top]),html[data-nf-bar] :is(ytm-mobile-topbar-renderer,[data-nf-top]) *{visibility:hidden!important}html[data-nf-turn] :is(main [role='progressbar'],[data-nf-flag]){visibility:hidden!important}html[data-nf-turn] [data-nf-pull]{translate:0 var(--nf-lift,0px)}[data-nf-pull]{transform:none!important;transition:none!important}[data-nf-pull]>[role='status']:first-child{display:none!important}ytm-pivot-bar-renderer,[data-nf-tab] [data-mode='shorts'] .mobile-topbar-back-arrow{display:none!important}[data-nf-list] .logo-in-player-endpoint{visibility:hidden!important}html[data-nf-path='/results'] :is(.mobile-topbar-header-endpoint,.mobile-topbar-back-arrow){visibility:hidden}*{-webkit-tap-highlight-color:transparent}" }));
  document.documentElement ? css() : document.addEventListener("readystatechange", css, { once: true });

  // 上の段の様子をアプリへ伝える。送るのは高さと有無だけ
  const D = document, YT = /youtube\.com$/.test(location.hostname), h = window.webkit?.messageHandlers?.nfsite;
  let told = "", ready = false, wait = 0, shown = false;
  // ---- 動画を見る画面(YouTube)。アプリが別に開き、最初の住所に #nfplayer を付ける
  let film = false; try { if (location.hash === "#nfplayer") sessionStorage.nfplayer = "1"; film = YT && sessionStorage.nfplayer === "1"; } catch {}
  // アプリの「小さくする」の矢印(左から4〜48、動画の上から2〜46)は、動画の左上に重なる。同じところにYouTubeが出す文字は、矢印を避けて置き直す(2026-12-29の「秒後に次の動画を再生の秒数が隠れている」。場所は、本物のページで測った)
  //   終わったあとの「○秒後に次の動画を再生」= 右へ / 「プロモーションを含みます」= 操作の印と一緒に出ているあいだだけ下へ(右は、自動再生や歯車の印でいっぱい) / 「ミュートを解除」= 右へ。音を戻したあと(data-nf-loud)は、消えかけの印も出さない
  if (film) { const put = () => D.documentElement?.append(Object.assign(D.createElement("style"), { textContent: "#player-endscreen [class*='EndscreenHeader']{padding-left:52px!important}#player-control-overlay [class*='PaidContentOverlayLink']{transition:translate .2s}#player-control-overlay.fadein [class*='PaidContentOverlayLink']{translate:0 38px}.ytp-unmute{left:36px!important}[data-nf-loud] .ytp-unmute{display:none!important}" })); D.documentElement ? put() : D.addEventListener("readystatechange", put, { once: true }); }
  let loud = film && location.pathname === "/watch";
  // ---- ショートを見る画面。アプリが前・今・次の3枚を開き、最初の住所に #nfreel を付ける(App/Reels.swift)
  let reel = false; try { if (location.hash.startsWith("#nfreel")) sessionStorage.nfreel = "1"; reel = YT && sessionStorage.nfreel === "1"; } catch {}
  // 目印は、読んだらすぐ住所から消す。残したままだと、YouTubeは「開きたい住所と違う」とみて、同じ動画をもう一度読み込む。流れ始めた動画が数秒で始め直しになり、戻した音もまた消されていた(2026-12-29に、本物のページで確かめた。目印なしなら1回しか読み込まない)
  // ---- シークレットモード(App/Accounts.swift)。最初の住所に #nfsecret が付く。使い捨ての保存場所なので、印を控えておけば、同じ場所を使う動画やショートの画面からも見え、終わると場所ごと消える。拡張機能は、この印があれば「見た絵の覚え」を残さない(tools/build_ext.py)
  try { if (location.hash === "#nfsecret") localStorage.setItem("nf-secret", "1"); } catch {}
  if (/^#nf(player|reel|secret)/.test(location.hash)) try { history.replaceState(history.state, "", location.pathname + location.search); } catch {}
  const say = (v) => h?.postMessage(v).catch(() => {});
  // フィルターの設定の印。設定が決まったとき・変わったときに、拡張機能が html に書いて知らせてくる。アプリは、変わっていたら、前の設定で撮った画面の写し(次に開いた直後に出す絵)を捨てる
  addEventListener("nf-rule", () => window.webkit?.messageHandlers?.nfrule?.postMessage(D.documentElement.dataset.nfRule || "").catch(() => {}));
  // Xの新しいサイトは、自分でも「引っ張って更新」を付ける(一覧を包む箱の先頭に、輪を出す場所 role=status を置き、指の動きを見張る)。アプリの動きと二重になって一覧が余分に下がり、矢印と輪が2つ出るうえ、
  // 指の動きのたびにページの返事を待つので、送り始めも遅れる。箱に指の見張りを付けるところだけを断り、読み込み中に箱を下げるのも、上の決まり([data-nf-pull])で止める(2026-12-29に、公開ページの作りで確かめた)。
  // 断った見張り(pulls)は取っておき、通知やプロフィールなどを読み直すときに、X自身の「その場で新しくする」を呼び出すのに使う
  const pulls = new WeakMap();
  if (!YT && h) {
    const add = EventTarget.prototype.addEventListener;
    HTMLDivElement.prototype.addEventListener = function (n) {
      const f = typeof n === "string" && n.startsWith("touch") && this.firstElementChild; if (f && f.getAttribute("role") === "status" && f.hasAttribute("aria-busy")) { if (!pulls.has(this)) pulls.set(this, {}); pulls.get(this)[n] = arguments[1]; this.dataset.nfPull = "1"; return; }
      return add.apply(this, arguments);
    };
    // 前からある作りの一覧(ul > li[data-index])は、行を作るとすぐ offsetHeight で高さを測る。フィルターが消した投稿を、上へ戻って作り直したとき、元の高さで測られてから つぶれるので、
    // 一覧がその高さ(数百px)だけ1コマ下へ飛び、見ている投稿がちらっと消えた(2026-12-30の「Xがスクロール中に途中で消えたりする」。まねは test/xgone.py)。消した投稿の番号を拡張機能から受け取り、測られる前につぶす
    const thin = new Set(), high = Object.getOwnPropertyDescriptor(HTMLElement.prototype, "offsetHeight");
    addEventListener("nf-thin", (e) => { const v = String(e.detail); if (v[0] === "+") thin.add(v.slice(1)); else thin.delete(v.slice(1)); }); addEventListener("nf-rule", () => thin.clear());
    if (high?.get) Object.defineProperty(HTMLLIElement.prototype, "offsetHeight", { configurable: true, enumerable: true, get() {
      if (thin.size && this.dataset.index && !this.dataset.nfRow) { const a = this.querySelector("article"), l = a && (a.closest("[data-href]")?.dataset.href || a.querySelector('a[href*="/status/"]')?.getAttribute("href")); if (l) { this.dataset.nfRow = "1"; const id = /\/status\/(\d+)/.exec(l)?.[1]; if (id && thin.has(id)) this.classList.add("nf-thin"); } }
      return high.get.call(this);
    } });
    // Xの新しい一覧は、送っているあいだ、見えている投稿の「1つ先」までしか用意しない。勢いよく送ると、投稿が画面に入ってから作られて、下が空いて見える(2026-12-29の「Xスクロールするとカクカクする」。まねは test/xlist.py)。
    // 一覧に画面の大きさを教える係(resize を聞いていて、幅と高さを読むだけの短い関数)にだけ、高さを6割増しで答え、いつも半画面あまり先まで用意させる。ほかの部品が読む高さは、本当のまま。
    // 投稿が並ぶまでは本当の高さで答える(出るのを遅くしないため)。窓を開け閉めすると本当の高さに戻るので、指が触れるたびに伝え直す(同じなら、一覧は何もしない)
    const own = Object.getOwnPropertyDescriptor(window, "innerHeight"), on = window.addEventListener, off = window.removeEventListener, eyes = new Set(); let more = 0;
    if (own?.get && own.configurable) {
      const grow = () => { more = 0.6; try { for (const f of eyes) f(); } catch {} more = 0; }, eye = (f) => { const t = Function.prototype.toString.call(f); return t.length < 200 && t.includes("innerWidth") && t.includes("innerHeight"); };
      Object.defineProperty(window, "innerHeight", { ...own, get: () => { const v = own.get.call(window); return more ? Math.round(v * (1 + more)) : v; } });
      window.addEventListener = function (n, f, o) { if (n === "resize" && o?.passive && typeof f === "function" && eye(f)) { eyes.add(f); setTimeout(grow, 800); } return on.apply(this ?? window, arguments); };
      window.removeEventListener = function (n, f) { if (n === "resize") eyes.delete(f); return off.apply(this ?? window, arguments); };
      on.call(window, "resize", () => setTimeout(grow, 500)); on.call(window, "touchstart", grow, { passive: true, capture: true });
    }
  }
  const go = (p) => { const a = D.createElement("a"); a.href = p; a.hidden = true; a.dataset.nfGo = "1"; D.body.append(a); a.click(); a.remove(); };
  addEventListener("nf-go", (e) => {
    let p = String(e.detail); const bar = D.querySelector("ytm-pivot-bar-renderer"); if (p === "/feed/subscriptions" && bar && !bar.querySelector(".pivot-subs")) p = "/feed/you";   // ログイン前は、この画面がないのでログインの案内へ
    loud = film || p === "/shorts/"; tapAt = film ? 0 : performance.now(); if (loud && !film) D.documentElement.dataset.nfTab = "1"; else delete D.documentElement.dataset.nfTab;
    const tab = !film && { "/": ".pivot-w2w", "/shorts/": ".pivot-shorts", "/feed/subscriptions": ".pivot-subs", "/feed/you": ".pivot-you" }[p], b = tab && D.querySelector("ytm-pivot-bar-renderer " + tab);
    if (b) b.click(); else go(p);
  });
  addEventListener("nf-play", () => { const v = D.querySelector("video"); if (v) v.paused ? v.play().catch(() => {}) : v.pause(); });
  if (YT && !reel) addEventListener("click", (e) => {
    const a = e.target.closest?.("a[href]"); { const s = a && !film && !a.dataset.nfGo && e.isTrusted && /^\/shorts\/([\w-]{11})/.exec(new URL(a.href, location.href).pathname); if (s) { e.preventDefault(); e.stopImmediatePropagation(); say({ short: s[1] }); return; } } if (!a || a.dataset.nfGo || !e.isTrusted) return; const u = new URL(a.href, location.href);
    if (!/^https?:$/.test(u.protocol)) return;
    if (film ? u.pathname === "/watch" && /youtube\.com$/.test(u.hostname) : u.pathname !== "/watch" || !/youtube\.com$/.test(u.hostname) || location.pathname === "/watch") return;
    e.preventDefault(); e.stopImmediatePropagation(); if (film) { say({ away: u.href }); return; }
    // 押した動画の絵の場所。開く画面に、そのまま映しておく
    let box = a, r = null; for (let i = 0; box && i < 7 && !r; i++, box = box.parentElement) for (const x of box.querySelectorAll("img, .video-thumbnail-container-large, ytm-thumbnail-cover")) { const q = x.getBoundingClientRect(); if (q.width > 120 && Math.abs(q.width / q.height - 16 / 9) < 0.12) { r = q; break; } }
    say({ open: u.pathname + u.search, at: r && r.top > 40 ? [r.x, r.y, r.width, r.height] : null });
  }, true);
  const movie = () => {
    const v = D.querySelector("video"), id = location.pathname === "/watch" ? new URLSearchParams(location.search).get("v") || "" : "";
    const on = !!v && !!id && v.currentTime > 0 && v.readyState > 2 && v.src !== "" && !stay(id);   // stay: 前の動画が、まだ映っている
    if (loud && on) { loud = false; const m = D.querySelector("#movie_player"); try { if (!m?.isMutedByMutedAutoplay && m?.isMuted?.()) m.unMute(); } catch {} }   // 下の voice の代わり(YouTubeの作りが変わったとき)
    // 幅の広い画面(iPad)では、動画の枠が幅いっぱいとは限らないので、場所も伝える
    const q = innerWidth > 520 && D.querySelector("#movie_player")?.getBoundingClientRect(), box = q && q.width > 200 && q.top > -4 && q.top < 120 ? [q.x, q.y, q.width, q.height].map(Math.round) : undefined;
    return { v: id, up: !!v || D.readyState === "complete", on, run: !!v && !v.paused, ctl: !!D.querySelector("#player-control-overlay.fadein"), box };
  };
  // 前の動画がまだ映っているあいだは「始まった」と言わない
  let lastId = "", lastSrc = ""; const stay = (id) => { const s = D.querySelector("video")?.src || ""; if (id !== lastId) { if (s === lastSrc && lastSrc) return true; lastId = id; } lastSrc = s; return false; };
  // 動画を下へ払って小さくできるように、ページ側が指の動きを押さえ込むのを止める(シークバーは、そのまま)
  if (film) for (const n of ["touchstart", "touchmove"]) addEventListener(n, (e) => { const t = e.target; if (t.closest?.("#player-container-id") && !t.closest('[role="slider"], input, .ytProgressBarLineHost, .ytPlayerProgressBarHost, [class*="rogressBar"], [class*="rogress-bar"]')) e.preventDefault = () => {}; }, { capture: true, passive: true });
  if (YT) for (const n of ["playing", "pause", "timeupdate", "loadeddata"]) D.addEventListener(n, () => soon(), true);
  // YouTubeは、ページの中を指で触っていないと、動画を始める直前に自分で音を消し、左上に「ミュートを解除」の印を出す(2026-12-29に、公開されているプログラムで確かめた。iPhoneでは touchstart だけを数える)。
  // アプリは、一覧で押された動画を別の画面で開くので、触っていないことになる。自分で押して開いた動画なので、YouTubeが消した音は、流れ始めたらすぐ戻す。続けて流れる次の動画も同じ。
  // 前は「開いて1回だけ」戻していたが、2本目からは、まだ残っている前の動画でその1回を使ってしまい、音が消えたままだった(「何故自動でミュートになる」の知らせ)。本人が消した音と、広告の音には触らない
  const voice = (e) => { const v = e.target, m = location.pathname === "/watch" && v.closest?.("#movie_player"); if (!m || v.paused || (e.type !== "playing" && !(v.currentTime > 0)) || m.classList.contains("ad-showing")) return; try { if (m.isMutedByMutedAutoplay?.()) { m.unMute(); D.documentElement.toggleAttribute("data-nf-loud", !m.isMuted()); } } catch {} };
  if (YT && !reel) for (const n of ["playing", "timeupdate", "volumechange"]) D.addEventListener(n, voice, true);

  // ---- 開く・戻るときに滑らせる
  const base = (p) => YT ? /^\/($|shorts|watch|feed\/(subscriptions|you|library)$)/.test(p) : /^\/($|home$|explore$|notifications|messages$|login|logout|i\/(flow|jf))/.test(p);
  const sign = () => { const m = YT ? D.querySelector("ytm-app, #app") : D.querySelector("#react-root, main"); return (m?.textContent.length || 0) + ":" + (D.querySelector("#layers")?.childElementCount || 0); };
  let at = location.pathname, tapAt = 0, was = "";
  const kind = (p) => !YT && /\/(photo|video)\/\d+/.test(p) ? "zoom" : !YT && /^\/(compose|intent)\//.test(p) ? "up" : "push";
  const settle = (min, max) => { const s = was, t0 = performance.now(); const look = () => { const t = performance.now() - t0; if ((t > min && sign() !== s) || t > max) requestAnimationFrame(() => requestAnimationFrame(() => say({ done: true }))); else requestAnimationFrame(look); }; requestAnimationFrame(look); };
  const slid = (p, back) => { if (film || reel || !h || (back ? base(at) : base(p))) return; if (p === "/results" && !back) D.activeElement?.blur(); was = sign(); say({ slide: kind(back ? at : p), back, from: at }); back ? settle(30, 420) : settle(120, 1500); };
  for (const n of ["pointerup", "click"]) addEventListener(n, (e) => { if (e.isTrusted) tapAt = performance.now(); }, true);   // 検索の候補は、click より先に画面が替わる
  D.addEventListener("keydown", (e) => { if (e.isTrusted && e.key === "Enter") tapAt = performance.now(); }, true);
  const push = history.pushState;
  history.pushState = function (a, b, u) { try { const p = u == null ? at : new URL(u, location.href).pathname; if (p !== at) { if (performance.now() - tapAt < 2000) slid(p, false); at = p; } } catch {} const r = push.apply(this, arguments); soon(); return r; };
  const swap = history.replaceState; history.replaceState = function (a, b, u) { try { const p = u == null ? at : new URL(u, location.href).pathname; if (p !== at && p === "/results" && performance.now() - tapAt < 2000) slid(p, false); } catch {} const r = swap.apply(this, arguments); at = location.pathname; soon(); return r; };
  addEventListener("pageshow", (e) => { if (e.persisted) { told = ""; soon(); say({ done: true }); } });
  let turn = false;
  addEventListener("popstate", () => { const p = location.pathname; if (p !== at) { if (!turn && performance.now() - tapAt < 2000) slid(p, true); at = p; } turn = false; }, true);
  addEventListener("nf-turn", () => { tapAt = performance.now(); history.back(); });
  addEventListener("nf-back", () => { turn = true; was = sign(); history.back(); settle(60, 900); });

  let live = false, hush = false, begun = "";
  if (reel) {
    // ページが受け取った「次に出る動画」の番号だけを読む(広告は除く)
    const list = (j) => { const q = (j.entries || []).map((e) => e.command?.reelWatchEndpoint).filter((c) => c?.videoId && !c.adClientParams?.isAd).map((c) => c.videoId); if (q.length) say({ seq: q }); };
    // 番号つきの住所で開いたときは、一覧が最初からページに書いてある
    D.addEventListener("DOMContentLoaded", () => { try { const s = window.ytInitialReelWatchSequenceResponse; if (s) list(typeof s === "string" ? JSON.parse(s) : s); } catch {} });
    const get = window.fetch; window.fetch = async function (a) {
      const res = await get.apply(this, arguments);
      try { if (/\/reel\/reel_watch_sequence/.test(String(a?.url || a))) res.clone().json().then(list).catch(() => {}); } catch {}
      return res;
    };
    // 払う動きはアプリ側で描く。ページには「指が離れて取り消された」と伝え、ページ自身の送りや長押しを動かさない
    let from = null, gone = false;
    const mine = (t) => t.closest?.("shorts-carousel") && !t.closest('[role="slider"], input, [class*="rogressBar"], [class*="rogress-bar"]');
    addEventListener("touchstart", (e) => { from = e.touches.length === 1 && mine(e.target) ? e.touches[0] : null; gone = false; }, { capture: true, passive: true });
    addEventListener("touchmove", (e) => {
      if (!from) return; const t = e.touches[0]; if (!gone && Math.hypot(t.clientX - from.clientX, t.clientY - from.clientY) > 9) { gone = true; e.target.dispatchEvent(new TouchEvent("touchcancel", { bubbles: true, changedTouches: [t] })); }
      e.stopImmediatePropagation();
    }, { capture: true, passive: true });
    addEventListener("touchend", (e) => { if (gone) e.stopImmediatePropagation(); from = null; }, { capture: true, passive: true });
    addEventListener("click", (e) => {
      if (!e.isTrusted) return; if (gone) { gone = false; e.preventDefault(); e.stopImmediatePropagation(); return; }
      const to = (v) => { e.preventDefault(); e.stopImmediatePropagation(); say(v); };
      if (e.target.closest(".logo-in-player-endpoint, .mobile-topbar-back-arrow")) return to({ away: "/" });
      const b = e.target.closest("button"); if (b && /^(検索|Search)/.test(b.getAttribute("aria-label") || "") && b.getBoundingClientRect().top < 60) return to({ find: 1 });
      const a = e.target.closest("a[href]"); if (a && !a.dataset.nfGo && /^https?:$/.test(new URL(a.href, location.href).protocol)) return to({ away: a.href });
      const m = D.querySelector("#movie_player"), was = m?.isMuted?.(); setTimeout(() => { const now = m?.isMuted?.(); if (live && now !== was) { hush = now; say({ mute: now }); } }, 250);
    }, true);
    // 動き出すまで、少しずつ間をあけて頼み直す。いちど動いたあとは、自分で止めた動画を勝手に動かさない
    let again = 0;
    const start = () => {
      const m = D.querySelector("#movie_player"), v = m?.querySelector("video"); if (!live || !v || begun === location.pathname) return;
      if (v.readyState < 2 || !/^\/shorts\/[\w-]{11}/.test(location.pathname)) { clearTimeout(again); again = setTimeout(start, 150); return; }   // 用意ができる前に頼むと、ページ自身の読み込みが止まってしまう
      try { hush ? m.mute?.() : m.unMute?.(); } catch {}
      if (v.paused) { try { m.playVideo?.(); } catch {} v.play().catch((e) => { D.documentElement.dataset.nfPlay = String(e).slice(0, 80); }); }
      clearTimeout(again); again = setTimeout(start, 150);
    };
    addEventListener("nf-reel", (e) => {
      const d = e.detail, was = live; live = d.on; hush = d.mute; if (live !== was) begun = ""; if (d.list) D.documentElement.dataset.nfList = "1"; else delete D.documentElement.dataset.nfList;
      if (d.id && D.body && !location.pathname.includes(d.id)) { begun = ""; go("/shorts/" + d.id); }
      if (live) start(); else D.querySelector("#movie_player video")?.pause(); soon();
    });
    // ページが自分で消音のまま始めたり、始め直したりすることがあるので、動き出すたびに音をそろえる
    const tune = () => { const m = D.querySelector("#movie_player"); try { if (live && m && m.isMuted() !== hush) hush ? m.mute() : m.unMute(); } catch {} };
    for (const n of ["canplay", "loadeddata", "playing", "timeupdate"]) D.addEventListener(n, (e) => {
      if (n === "playing") tune(); else if (n !== "timeupdate") start(); else if (live && begun !== location.pathname && !e.target.paused && e.target.currentTime > 0) { begun = location.pathname; tune(); setTimeout(tune, 700); }
      soon();
    }, true);
  }
  const reelState = () => {
    const p = location.pathname, id = /^\/shorts\/([\w-]{11})/.exec(p)?.[1] || "", v = D.querySelector("#movie_player video");
    if (!id && shown && !/^\/shorts/.test(p)) { say({ away: p + location.search }); history.back(); }
    if (id) shown = true;
    const hit = D.elementFromPoint(innerWidth / 2, innerHeight * 0.35), face = !!D.querySelector("ytm-reel-player-overlay-renderer");
    return { reel: 1, v: id, can: !!v && !!v.src && v.readyState > 2 && !stay(id), face, busy: !!hit && !!D.querySelector("shorts-carousel") && !D.body.classList.contains("loading") && !hit.closest("shorts-carousel, .player-container") && hit !== D.body && hit !== D.documentElement };
  };

  const seen = (e) => { const r = e?.getBoundingClientRect(); return r && r.width > 0 && r.height > 0 ? r : null; };
  // 見えている投稿の判定が済んでから、まとめて見せる(すき間だらけの一覧を見せない)。長くても1.2秒
  const CARD = YT ? "ytm-rich-item-renderer, ytm-video-with-context-renderer" : "article"; let since = 0, tall = 0, me = null, posts = 0;
  const judged = () => {
    if (!D.documentElement.dataset.nfActive) return true; const a = [...D.querySelectorAll(CARD)].filter((e) => !e.parentElement.closest(CARD)).slice(0, 3); if (!a.length) return true;   // 投稿の中に引用された投稿は、別には判定されない
    since ||= performance.now(); return performance.now() - since > 1200 || a.every((e) => e.dataset.nfState && e.dataset.nfState !== "pending");
  };
  // 出るまでの、どこで時間を使ったか(速さの記録に残す秒数だけ。見ていた物は入らない)。並び: 読み始めた時刻、最初の返事、組み立て、部品(プログラム)が届いた、一覧を頼んだ、一覧が届いた、投稿が並んだ、上の段、出した、短い計算にかかった時間(高速化が使えないと、何倍も長くなる)、サイトの新しい作りか
  const ASK = /\/graphql\/[\w-]+\/\w*Timeline(Ranked)?(Query)?\b/;   // Xが一覧を頼む先。おすすめ・フォロー中のほか、上に並べた話題(野球など)・リスト・コミュニティも(名前は、サイトの作りが変わると変わる。今は HomeTimeline・HomeLatestTimelineQuery・ListTimeline・communityTimelineRankedQuery)
  let laid = 0, crested = 0, lapped = false;
  const laps = () => {
    const R = performance.getEntriesByType("resource"), n = performance.getEntriesByType("navigation")[0], q = R.find((e) => (YT ? /\/youtubei\/v1\/browse/ : ASK).test(e.name)), t = performance.now();
    const parts = Math.max(0, ...R.filter((e) => /\.js\b|\/js\//.test(e.name) && (!q || e.startTime < q.startTime)).map((e) => e.responseEnd)); let s = 0; for (let i = 0; i < 1e6; i++) s = (s + i * 7) % 1013;
    return [performance.timeOrigin, n?.responseStart, n?.domInteractive, parts, q?.startTime, q?.responseEnd, laid, crested, t, performance.now() - t + s * 0, +!!D.querySelector('script[src*="/x-web/"], link[href*="/x-web/"]')].map((x) => Math.round(x || 0));
  };
  // 見えている2枚の絵が出そろったか(読み直しが済んだかを見る)
  const drawn = () => [...D.querySelectorAll(CARD)].slice(0, 2).every((c) => [...c.querySelectorAll("img")].every((i) => i.complete));
  // Xのホームの、いちばん上の段(自分の絵・ロゴ)。ここはアプリの帯で隠すので、高さを一度だけ測る
  // 印の名前が変わっても見つかるように、上の左にある自分の絵からも探す(見つからないと、段の高さも測れない)
  const mine = () => {
    const a = D.querySelector('[data-testid="DashButton_ProfileIcon_Link"]'); if (seen(a)) return a;
    for (const i of D.querySelectorAll('img[src*="/profile_images/"], img[src*="default_profile"]')) { if (i.closest("article, nav, #layers, [role='dialog']")) continue; const r = seen(i); if (r && r.top > -4 && r.top < 90 && r.left < 90 && r.width < 64) return i.closest("button, a, [role='button']") || i; }
    return null;
  };
  const house = () => D.querySelector('[data-testid="AppTabBar_Home_Link"]') || [...D.querySelectorAll('a[href="/home"]')].find((a) => !a.closest("article") && a.getBoundingClientRect().top > innerHeight / 2);
  // Xの下のメニューの上の端。読み直すときに一覧だけを下げ、メニューは動かないように見せるために使う。画面の高さが変わったとき(上の段が決まったとき・iPadの向き)だけ、測り直す
  let base2 = 0, tallness = 0, knob = []; const low = () => { if (tallness !== innerHeight) { tallness = innerHeight; base2 = 0; knob = []; } if (!base2) { const a = house(), r = a && seen(a.closest('[data-testid="BottomBar"], nav') || a); if (r && r.top > innerHeight * 0.7) base2 = Math.round(r.top); } return base2; };
  // 「おすすめ・フォロー中」の段の下の端。引いて読み直すとき、本物のアプリと同じように、この段は動かさない。一番上にいるときに一度だけ測る(送っているあいだは引っ込んでいる)
  let brim = 0; const hem = () => {
    if (brim || scrollY > 3 || !tall) return brim; const l = [...D.querySelectorAll('[role="tablist"]')].find((e) => !e.closest("article, #layers")), r = seen(l); if (!r || r.top < tall - 8 || r.bottom > tall + 88 || r.height < 30) return 0;
    let b = r.bottom; for (let p = l.parentElement; p && p !== D.body; p = p.parentElement) { const q = p.getBoundingClientRect().bottom; if (q > r.bottom + 4) break; b = Math.max(b, q); } return brim = Math.round(b);
  };
  const crest = () => {
    if (me?.isConnected) return true; const e = mine(); if (!e) return !!tall;
    let row = e; for (let p = e.parentElement; p; p = p.parentElement) { const h = p.getBoundingClientRect().height; if (h > 70 || h < row.getBoundingClientRect().height) break; row = p; }
    const h = Math.round(row.getBoundingClientRect().height); if (!tall && row.getBoundingClientRect().top > 12) return false; me = e; tall = h > 39 ? h : 53; row.setAttribute("data-nf-top", ""); return true;
  };
  // 右下に浮いている、投稿のボタン。読み直しで一覧を下げるあいだ、下のメニューと同じように動かないように見せる
  const post = () => {
    if (knob.length || scrollY > 3 || !base2) return knob; const n = D.querySelector("[data-bottom-bar]"), r = seen(D.querySelector('[data-testid="FloatingActionButtons_Tweet_Button"]') || [...(n?.parentElement.children || [])].find((e) => e !== n && seen(e)?.width < 90));
    return r && r.width < 90 && r.left > innerWidth / 2 && r.bottom <= base2 + 4 && r.top > base2 - 140 ? knob = [r.left, r.top, r.width, r.height].map(Math.round) : [];
  };
  // 「35件のポストを表示」「新しいポストを表示」の札。Xが自分で取ってきた新しい投稿は、この札の後ろにしまわれている
  const MORE = /^(\d[\d,.]*\s?\S?\s?件の(新しい)?(ポスト|投稿)を表示|新しい(ポスト|投稿)を表示|Show [\d,.]+\w? (new )?(posts?|Tweets?)|See new (posts|Tweets))$/i;
  const flag = () => [...D.querySelectorAll('button, [role="button"]')].find((e) => (e.getAttribute("aria-keyshortcuts") === "." || MORE.test(e.textContent.trim())) && !e.closest("article, nav, [role='dialog']") && seen(e));
  // 開いた直後や、しばらくぶりに戻ったとき、Xは前に見ていた古い一覧を先に出し、新しい投稿は札の後ろにしまう。まだ何も触っていなくて、一番上にいるあいだだけ、札を押して新しい投稿を出す(本物のアプリも、開くと新しい一覧になる)
  let came = 0, gone = 0, hands = false;
  const greet = () => { if (hands || scrollY > 4 || D.hidden || location.pathname !== "/home" || performance.now() - came > 20000 || D.documentElement.dataset.nfTurn) return; const g = flag(); if (g) { hands = true; g.click(); } };
  // 自分のメニューや共有など、上にかぶさる窓が出ているか。出ているあいだは、アプリの帯を引っ込める
  // 新しいサイトには #layers がなく、窓(自分のメニュー・共有など)は role=dialog だけが付いた箱で出る
  const lid = () => !!D.querySelector('#layers :is([data-testid="mask"], [data-testid="sheetDialog"], [aria-modal="true"])') || (!D.getElementById("layers") && [...D.querySelectorAll('[role="dialog"], [role="alertdialog"], dialog[open]')].some((e) => { const r = seen(e); return r && r.width > innerWidth / 2 && r.top < innerHeight && r.bottom > 0 && !e.closest("article, [inert]") && getComputedStyle(e).visibility !== "hidden"; }));
  // 自分の名前(@…)と絵。アカウントの切り替えの一覧に出すためだけに使う(App/Accounts.swift)
  let kin = "";
  const own = () => {
    if (!YT) { kin ||= me?.querySelector('[data-testid^="UserAvatar-Container-"]')?.dataset.testid.slice(21) || /^@(\w{1,15})$/.exec((me?.localName === "img" ? me : me?.querySelector("img"))?.alt || "")?.[1] || ""; return { signed: true, who: kin && "@" + kin }; }
    let on = false; try { on = !!window.ytcfg?.get?.("LOGGED_IN"); } catch {} if (!on) return {};
    if (!kin && /^\/feed\/(you|library)/.test(location.pathname)) kin = /(?:^|\s)(@[^\s•·]{3,40})/.exec((D.querySelector(".page-container")?.innerText || "").slice(0, 300))?.[1] || "";
    return { signed: true, who: kin, me: D.querySelector('ytm-pivot-bar-renderer img[src^="https://yt3"], ytm-mobile-topbar-renderer img[src^="https://yt3"]')?.src || "" };
  };
  // Xの一覧の作り(a=新しいほう b=前からあるほう c=もっと古い作り。違いは test/xlist.py)と、消した投稿の跡で「詰まっていないと見つけた数/詰められなかった数」(App/ext/content.js)。アプリの速さの記録に残し、Xの作りが変わって空白が出たときに気づけるようにする
  let make = ""; const few = (n) => (n > 99 ? "100+" : n > 19 ? "20+" : n > 4 ? "5+" : n);
  const listing = () => { make ||= D.querySelector("ul[data-virtualized]") ? "a" : D.querySelector("ul > li[data-index]") ? "b" : D.querySelector('[data-testid="cellInnerDiv"]') ? "c" : ""; const n = D.documentElement.dataset.nfHole; return make + (n ? " " + n.split("/").map(few).join("/") : ""); };
  const state = () => {
    if (D.documentElement.dataset.nfPath !== location.pathname) D.documentElement.dataset.nfPath = location.pathname;
    if (film) return movie(); if (reel) return reelState();
    const p = location.pathname; if (!ready) { if (!laid && D.querySelector(CARD)) laid = performance.now(); if (!crested && !YT && p === "/home" && crest()) crested = performance.now(); }
    ready ||= !!D.body && (YT || p !== "/home" || (!!D.querySelector("article") && (crest() || performance.now() - (posts ||= performance.now()) > 700)) || performance.now() > 6000) && judged() && (D.body.innerText || "").replace(/\s/g, "").length > (!YT && /^\/(login|i\/(flow|jf))/.test(p) && D.querySelector("input") ? 0 : 40) && (!YT || performance.now() > 5000 || !/^\/($|results|feed)/.test(p) || [...D.querySelectorAll('.page-container a[href*="/watch"], .page-container a[href*="/shorts/"], .page-container a[href*="ServiceLogin"], .page-container ytm-feed-nudge-renderer')].some((a) => a.getBoundingClientRect().height > 0));   // 起動画面(ロゴだけ)のあいだは、まだ見せない
    if (YT) {
      if (loud && /^\/shorts\//.test(p)) { const v = D.querySelector("#movie_player video"), m = D.querySelector("#movie_player"); if (v?.currentTime > 0 && !v.paused) { loud = false; try { if (m.isMuted?.()) m.unMute(); } catch {} } }   // 自分で開いたショートは、音を出す
      if (/^\/shorts\//.test(p)) return { mode: "none", ready };   // ショートの最中は、位置を測らない(払っている途中の引っかかりになる)
      const b = D.querySelector("ytm-mobile-topbar-renderer"), r = seen(b);
      if (/^\/(watch|shorts|live|results)/.test(p) || seen(D.querySelector('yt-top-bar-view-model[data-mode="shorts"]')) || (b && [...b.querySelectorAll("input, .search-mode")].some(seen))) return { mode: "none", ready };
      if (r) tall = Math.round(r.height);   // 一瞬測れないだけで画面の位置を動かさない
      return { mode: "bar", n: tall, find: !!b?.querySelector(".topbar-button-search-button"), ready, ...own() };
    }
    // Xの上の段は、送ると引っ込む。それに合わせて画面の大きさを変えると、ページ全体が組み直されて引っかかるので、アプリの帯をずっと出しておく
    if (p === "/home") return crest() ? { mode: lid() ? "veil" : "bar", n: tall, me: (me?.localName === "img" ? me : me?.querySelector("img"))?.src || "", top: low(), knob: post(), hat: hem(), list: listing(), ready, ...own() } : { mode: "bar", n: 0, ready, ...(D.querySelector("article") ? { feed: true, signed: true } : {}) };   // 自分の絵が見つからない画面(確認の画面など)でも、ロゴの段は出しておく。消すと、ほかのSNSへ戻れなくなる
    return { mode: p === "/" || /^\/(login|i\/(flow|jf))/.test(p) ? "bar" : "none", n: 0, ready };
  };
  // ページの地の色。アプリは、上の段と下のメニューをこの色に合わせる(ページが名乗る theme-color は、地の色と違うことがある)
  const paper = () => { for (const e of [D.documentElement, D.body]) { const c = getComputedStyle(e).backgroundColor.match(/[\d.]+/g)?.map(Number); if (c?.length === 3 || c?.[3] > .9) return c.slice(0, 3); } };
  const tell = () => { wait = 0; if (!D.body || !h) return; if (!YT && !hands) greet(); const v = state(); if (YT && !film && !reel && !/^\/shorts\//.test(location.pathname)) { const c = paper(); if (c) v.paper = c; } if (v.ready && !film && !reel && !lapped) { lapped = true; v.laps = laps(); } const s = JSON.stringify(v); { const b = v.mode === "bar" && v.n > 0; if (b !== (D.documentElement.dataset.nfBar === "1")) b ? (D.documentElement.dataset.nfBar = "1") : delete D.documentElement.dataset.nfBar; if (v.ready === false) wait ||= setTimeout(tell, 150); } if (!reel && v.ready && !shown) { shown = true; say({ done: true }); } if (s !== told) { told = s; h.postMessage(v).catch(() => { told = ""; }); } };
  if (film) addEventListener("visibilitychange", () => { told = ""; soon(); });   // アプリを閉じているあいだの知らせは届かないことがある。戻ったら、今の様子(流れているか)を伝え直す
  const soon = () => { wait ||= setTimeout(tell, shown && !film && !reel && performance.now() - tapAt > 900 && location.pathname === (YT ? "/" : "/home") ? 300 : 60); };   // 一覧を送っているあいだは上の段が変わらないので、たまに見るだけにする(位置を測るたびに、ページ全体の組み直しが起きるため)。押した直後はすぐ見る
  let late = 0; const after = () => { soon(); clearTimeout(late); late = setTimeout(tell, 450); };   // 上の段が動き終わったあとにも、もう一度見る(途中の位置で「隠れた」と決めたままにしない)
  // Xは、送るたびに全部の行の style が変わる。それを見張ると送っているあいだずっと測り直しになるので、部品の出入りだけを見る
  if (h) { new MutationObserver(soon).observe(D, YT ? { childList: true, subtree: true, attributes: true, attributeFilter: ["class", "style"] } : { childList: true, subtree: true }); for (const n of YT ? ["scroll", "popstate", "resize", "load", "transitionend"] : ["popstate", "resize", "load"]) addEventListener(n, after, { passive: true, capture: true }); }
  if (!YT) {
    for (const n of ["touchstart", "click"]) addEventListener(n, (e) => { if (e.isTrusted) hands = true; if (e.isTrusted && n === "click") real = performance.now(); }, { passive: true, capture: true });
    D.addEventListener("visibilitychange", () => { const n = performance.now(); if (D.hidden) gone = n; else { if (!hands || n - gone > 3e5) { came = n; hands = false; } soon(); } }, true);
    addEventListener("nf-me", () => me?.click());
    // 一覧が滑っているあいだに下のメニューを押したとき(iPhoneは押したことにしないので、アプリから場所が届く)
    let foot = false, real = -1e9; const push = (a) => { foot = true; try { a.click(); } finally { foot = false; } }, ROUND = "[data-bottom-bar] button";
    addEventListener("nf-tap", (e) => {
      if (performance.now() - real < 300) return;   // iPhoneが、ふつうに押したことにしていた
      const [x, y] = e.detail || [], at = () => D.elementFromPoint(x, y)?.closest(`a[data-testid^="AppTabBar_"], [data-testid="BottomBar"] a, [data-testid="BottomBar"] [role="tab"], nav a, ${ROUND}, [data-bottom-bar] ~ *`), a = at(); if (!a) return; if (!a.matches(ROUND)) return push(a);
      // 新しいXの、丸く縮んだメニュー: 押すと広がり、下へ送ると縮む。一覧が止まりきってから押す(先に押すと、滑りの残りで、広がった直後にまた縮む)
      let l = scrollY, still = 0, n = 0; const look = () => { if (scrollY === l) still++; else { l = scrollY; still = 0; } if (still < 3 && ++n < 40) return requestAnimationFrame(look); const b = at(); if (b?.matches(ROUND)) push(b); }; requestAnimationFrame(look);
    });
    // ホームをもう一度押したとき: Xは一瞬で一番上へ飛ぶ。それを止めて、アプリの側で流れるように戻してから読み直す
    addEventListener("click", (e) => {
      const a = (e.isTrusted || foot) && h && ready && location.pathname === "/home" && e.target.closest?.('a[href="/home"], [data-testid="AppTabBar_Home_Link"]'); if (!a || a !== house()) return;
      e.preventDefault(); e.stopImmediatePropagation(); say({ home: true, top: Math.round((a.closest('[data-testid="BottomBar"], nav') || a).getBoundingClientRect().top) });
    }, true);
    // 読み直し: ページごと読み直さず、ホームの印をもう一度押したのと同じにする(新しい投稿だけが届く)。届いたかどうかは、通信の記録か、一番上の投稿が替わったかで見る
    // ホームのほかの画面: X自身の「引っ張って更新」に、下まで引いて離した、と伝える。輪の印(aria-busy)が消えたら済み。できない画面なら、アプリがページごと読み直す
    const busy = (e) => e.isConnected && e.firstElementChild?.getAttribute("aria-busy") === "true";
    const tug = () => {
      const e = [...D.querySelectorAll("[data-nf-pull]")].find((e) => pulls.get(e)?.touchend && seen(e)), f = e && pulls.get(e), t = (y) => ({ touches: [{ clientX: 0, clientY: y }], cancelable: false, defaultPrevented: false, preventDefault() {} });
      try { scrollTo(0, 0); f.touchstart(t(0)); f.touchmove(t(400)); f.touchend(t(400)); } catch { return null; } return busy(e) ? e : null;
    };
    const elsewhere = () => {
      const e = tug(), t0 = performance.now(); let got = 0; if (!e) return say({ fresh: false, no: true, other: true }); D.documentElement.dataset.nfTurn = "1";
      const look = () => {
        const n = performance.now(); if (!got && !busy(e)) { got = n; since = 0; flag()?.click(); }
        if (got ? n - got > 1500 || (n - got > 200 && judged()) : n - t0 > 8500) { delete D.documentElement.dataset.nfTurn; return say({ fresh: !!got, other: true }); } setTimeout(look, 60);
      }; setTimeout(look, 60);
    };
    addEventListener("nf-fresh", () => {
      if (location.pathname !== "/home") return elsewhere();
      const t0 = performance.now(), firsts = () => [...D.querySelectorAll('article a[href*="/status/"]')].slice(0, 2).map((a) => a.getAttribute("href")).join(), was = firsts(); let over = false, first = 0, asked = 0, times = 0, got = 0, lost = 0, moved = 0, opened = 0, eye = null, hits = 0, lift = 0, base = null;
      const root = D.documentElement, had = !!flag(), one = D.querySelector('article a[href*="/status/"]'), href = one?.getAttribute("href"), high = () => one.closest("article").getBoundingClientRect().top + scrollY - lift;
      const press = (g) => { opened = performance.now(); since = 0; hits++; g.click(); };
      // 読み直しの最中に札が差し込まれたら、描かれる前に押す。押しても替わるまで1コマほどかかるので、そのあいだは札を隠し、札のぶん(64)だけ下へ跳ねた今の一覧も、元の高さに見せておく(前は、札と跳ねた一覧が0.05秒ほど見えていた。2026-12-29の指の試験)
      const calm = new MutationObserver(() => {
        if (over || had) return; const g = !moved && flag(); if (g && !opened) { (g.closest("li") || g).dataset.nfFlag = "1"; press(g); }
        const d = g && base !== null && one.isConnected && one.getAttribute("href") === href ? high() - base : 0, v = d > 0 && d < 120 ? -d : 0; if (v !== lift) { lift = v; root.style.setProperty("--nf-lift", v + "px"); }
      });
      const end = (v) => { if (over) return; over = true; eye?.disconnect(); calm.disconnect(); root.style.removeProperty("--nf-lift"); delete root.dataset.nfTurn; say(v); };
      const ask = () => { const b = house(); if (!b) return false; asked = performance.now(); first ||= asked; times++; b.click(); return true; };
      // 一番上へ戻ると、Xは自分でも新しい投稿を取りに行く。その最中に頼んだ分は捨てられ、届いた投稿は札の後ろにしまわれるので、読み直したのに古い投稿と「35件のポストを表示」だけが残っていた(2026-12-29。わけは公開されているプログラムで確かめた)。
      // got = 頼んだ分が届いた時刻、lost = 頼むより前に始まっていた分が届いた時刻(こちらの頼みは、捨てられたかもしれない)
      try { eye = new PerformanceObserver((l) => { for (const e of l.getEntries()) if (first && ASK.test(e.name)) { if (e.startTime < first - 5) lost = performance.now(); else if (!got) { got = performance.now(); since = 0; } } }); eye.observe({ type: "resource" }); } catch {}
      root.dataset.nfTurn = "1"; scrollTo(0, 0); if (one) base = high(); calm.observe(D.querySelector("main") || D.body, { childList: true, subtree: true, attributes: true, attributeFilter: ["style"] }); ask();   // nfTurn: X自身の読み込みの輪を隠す(アプリの輪と2つ並ぶため)
      const look = () => {
        if (over) return; const n = performance.now(), f = firsts();
        if (!first && !ask() && n - t0 > 700 && !flag()) return end({ fresh: false, no: true });   // ホームの印が見つからない(下の丸いメニューは、送っているあいだ縮んでいて、上に着いてから開くので、少しだけ待つ): アプリが、ページごと読み直す
        if (!moved && f && f !== was) { moved = n; since = 0; if (scrollY > 1) scrollTo(0, 0); }
        if (!moved && (!opened || (hits < 3 && n - opened > 400))) {   // 押しても替わらなければ、もう一度押す
          // 新しい投稿が札の後ろにしまわれたら(または、返事が遅いのに札が出ていたら)、札を押して出す。頼みが捨てられたのに札も出なければ、もう一度頼む(前の札から20秒たたないと、Xは次の札を出さない)
          const g = (opened || lost || (got ? n - got > 250 : n - t0 > (first ? 2500 : 700))) && flag();
          if (g) press(g); else if (!opened && lost && !got && n - lost > 300) { lost = 0; if (times < 3) ask(); }
        }
        const at = moved || (opened && opened + 600) || got;
        if (at ? n - at > 1500 || (n - at > (moved ? 200 : 350) && judged()) : n - Math.max(t0, asked) > 4000 || n - t0 > 8500) return end({ fresh: !!at }); setTimeout(look, 60);
      }; setTimeout(look, 60);
    });
  } else if (h && !film && !reel) {
    // YouTubeの読み直し: ページごと読み直すと重いので、ページの中のリンクで、もう一度ホームを開く。ページが自分で新しい一覧だけを受け取り、届くまでは今の一覧が残る
    // (2026-12-28に本物で確かめた。何度続けても、毎回1秒ほど・約25KBで新しくなる)。そのあいだは、アプリが今の一覧の写しを出している
    addEventListener("nf-fresh", () => {
      const list = () => [...D.querySelectorAll('.page-container a[href*="/watch?v="]')].slice(0, 24).map((e) => e.getAttribute("href").slice(9, 20)).join(), was = list(), t0 = performance.now(); let got = 0, came = 0, eye = null;
      const end = (ok) => { eye?.disconnect(); say({ fresh: ok }); };
      if (!was || location.pathname !== "/") return end(false);
      try { eye = new PerformanceObserver((l) => { if (!came && l.getEntries().some((e) => e.startTime >= t0 - 5 && /[?&]pbj=1|\/youtubei\/v1\/browse/.test(e.name))) came = performance.now(); }); eye.observe({ type: "resource" }); } catch {}
      const look = () => {
        const n = performance.now(), f = list(); if (!got && f && (f !== was || (came && n - came > 900))) { got = n; since = 0; }   // 届いたのに顔ぶれが同じなら、それで終わり
        if (got ? n - got > 1200 || (n - got > 60 && judged() && drawn()) : n - t0 > 8000) return end(!!got); setTimeout(look, 50);
      };
      scrollTo(0, 0); tapAt = 0; go("/"); setTimeout(look, 50);
    });
  }
  // ---- アプリを閉じると、動画は小さな窓に移る(App/Pip.swift が頼む)。窓に移った・戻ったことは、アプリにだけ伝える。YouTubeに伝わると、自分で元の大きさに戻してしまうことがある
  // nfHold: 窓を頼まれた直後に、このページを止めておく長さ(ミリ秒)。iPhoneが「窓を出してよい」と返事をする前に、窓を始めてしまわないため
  if (film) for (const n of ["webkitpresentationmodechanged", "enterpictureinpicture", "leavepictureinpicture"]) addEventListener(n, (e) => {
    e.stopImmediatePropagation(); const v = e.target, m = v.webkitPresentationMode || "", t = performance.now(), hold = v.nfHold || 0; say({ pip: m, ev: n });
    if (hold && m === "picture-in-picture") { v.nfHold = 0; while (performance.now() - t < hold); }
  }, true);
  // ---- アプリを閉じても、画面を消しても、音のある動画を流し続ける(YouTubeの動画と、音を出しているXの動画。ショートは除く)
  if (h && (film || !YT)) {
    const P = Document.prototype, real = Object.getOwnPropertyDescriptor(P, "visibilityState")?.get, M = HTMLMediaElement.prototype, play0 = M.play, pause0 = M.pause, now = () => performance.now();
    if (real) {
      const gone = () => real.call(D) !== "visible"; let cur = null, ran = -1e9, left = -1e9, asked = -1e9, cut = -1e9, keep = false, shut = false, box = -1e9;   // box: 最後に、小さな窓に出ていた時刻
      // 流し続けているあいだだけ、ページには「見えている」と伝える(ページ自身が止めてしまうため)
      Object.defineProperty(P, "visibilityState", { configurable: true, enumerable: true, get() { return keep ? "visible" : real.call(this); } });
      Object.defineProperty(P, "hidden", { configurable: true, enumerable: true, get() { return keep ? false : real.call(this) !== "visible"; } });
      const loud = (v) => !v.muted && v.volume > 0;
      const boxed = () => { if (cur?.webkitPresentationMode === "picture-in-picture") box = now(); return now() - box < 1000 && now() - left > 1500; };   // 小さな窓が出ているあいだか、閉じた直後に止まったら、窓の一時停止か×を押したということ。続きは流さない
      const back = () => { if (keep && !boxed() && (gone() || shut) && cur?.isConnected && cur.paused && !cur.ended && now() - left < 6000) play0.call(cur).catch(() => {}); };   // iPhoneが止めた分だけを、続きから流す
      M.pause = function () { if (this === cur && !this.paused) { if (keep && gone() && now() - left < 1000) return; asked = now(); if (gone()) keep = false; } return pause0.apply(this, arguments); };
      M.play = function () { if (this === cur && gone()) { keep = true; } return play0.apply(this, arguments); };
      for (const n of ["playing", "timeupdate"]) D.addEventListener(n, (e) => { const v = e.target; if (v instanceof HTMLVideoElement && !v.paused && loud(v)) { cur = v; ran = now(); boxed(); } }, true);
      // iPhoneは、アプリが閉じ始めたところで先に動画を止め、少したってから「画面が隠れた」と伝えてくる。だれも頼んでいないのに止まった時刻を覚えておく
      D.addEventListener("pause", (e) => { if (e.target !== cur) return; if (asked < ran) cut = now(); if (!gone()) return; if (boxed()) say({ pip: "picture-in-picture", ev: "pause" }); back(); }, true);
      addEventListener("nf-lock", () => { if (gone() && cur?.isConnected && cur.paused && !cur.ended) play0.call(cur).catch(() => {}); });   // 小さな窓が出たまま画面を消すと、iPhoneが動画を止める。アプリが「画面を消したから」と見分けたら、続きを流す
      addEventListener("visibilitychange", (e) => {
        shut = false; if (!gone()) { keep = false; return; }
        left = now(); keep = !!cur?.isConnected && !cur.ended && asked < ran && (left - ran < 1500 || (cut > ran - 1000 && left - cut < 8000)); if (!keep) return;
        e.stopImmediatePropagation(); for (const t of [0, 120, 400, 1000, 2000]) t ? setTimeout(back, t) : back();
      }, true);
      // アプリからの「閉じた」の知らせ。ページに「隠れた」と伝わるのを待たずに、続きを流し始める(音の途切れを短くする)
      addEventListener("nf-bg", () => { if (!keep && !gone() && cur?.isConnected && !cur.ended && cur.paused && asked < ran && cut > ran - 1000 && now() - cut < 8000) { keep = shut = true; left = now(); } back(); });
    }
  }
}

// 画面のどこを横に払っても、SNSを切り替える(App/Sweep.swift。3つのサイトとも)。指の下に、自分で横の動きを使う部品(ストーリーや写真の列・時間のバー・つまみ)があるときだけ、その向きをアプリへ知らせて、先に動いてもらう。
// 列が端まで来ていれば、その向きは知らせない(SNSのほうが切り替わる)。送るのは向きだけ(1=指を左へ 2=指を右へ 3=両方)
{
  const D = document, h = window.webkit?.messageHandlers?.nfside, BAR = 'input, textarea, select, [role="slider"], [contenteditable=""], [contenteditable="true"], [class*="rogressBar"], [class*="rogress-bar"]';
  const wide = (k, q, r) => q.width >= r.width * (k.localName === "li" ? 0.15 : 0.5);   // li は「おすすめの人」のような小さな札の列もある
  // 箱からはみ出して横に並ぶ写真や札が、指の高さにあるか
  const slides = (n, y) => {
    const r = n.getBoundingClientRect(); if (r.width < innerWidth * 0.5 || r.height < 90 || r.height > innerHeight * 1.2) return 0; let w = 0;
    for (const k of [...n.querySelectorAll("li, img, video")].slice(0, 40)) { const q = k.getBoundingClientRect(); if (!wide(k, q, r) || q.top > y || q.bottom < y) continue; if (q.left >= r.right - 4) w |= 1; if (q.right <= r.left + 4) w |= 2; }
    return w;
  };
  const side = (t, y) => {
    let way = 0, row = 0;
    for (let n = t, i = 0; n && n !== D.body && i < 30; i++, n = n.parentElement) {
      if (n.matches(BAR)) return 3; const s = getComputedStyle(n), a = s.touchAction;
      if ((a === "none" || (a.includes("pan-y") && !a.includes("pan-x"))) && n.getBoundingClientRect().height <= innerHeight * 1.2) return 3;   // 一覧全体のような、画面より長い箱に付いている分は数えない
      if (/auto|scroll/.test(s.overflowX)) { const more = n.scrollWidth - n.clientWidth; if (more > 8 && n.clientHeight < innerHeight) row |= 4 | (n.scrollLeft < more - 3 ? 1 : 0) | (n.scrollLeft > 3 ? 2 : 0); }   // 4: iPhoneが自分で送る列がある
      else if (/hidden|clip/.test(s.overflowX)) way |= slides(n, y);
    }
    if (row || way) return (row || way) & 3;
    // インスタの、写真が何枚もある投稿(番号は tools/prefilter.js が、届いた一覧から控える)。上の見分け方で分からなくても、写真の上では、写真を送る動きを先にする
    const many = window[Symbol.for("nf.many")], post = many?.size && t.closest("article"); if (!post) return 0;
    const c = [...post.querySelectorAll('a[href*="/p/"]')].map((a) => /\/p\/([\w-]+)/.exec(a.getAttribute("href"))?.[1]).find((c) => many.has(c)); if (!c) return 0;
    const p = [...post.querySelectorAll("img, video")].map((k) => k.getBoundingClientRect()).find((q) => q.width >= innerWidth * 0.5); return p && y >= p.top && y <= p.bottom ? 3 : 0;
  };
  if (h) addEventListener("touchstart", (e) => {
    if (e.touches.length !== 1 || !(e.target instanceof Element)) return; const w = side(e.target, e.touches[0].clientY); if (w) h.postMessage(w).catch(() => {});
  }, { capture: true, passive: true });
}

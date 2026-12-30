// 表示前フィルター。インスタが受け取った投稿データを画面に組み立てる前に見て、合わない投稿を一覧から抜く。
// データはこの画面の中で見るだけで、保存も送信もしない。辞書(lexicon*.js)と一緒に1つの関数の中で動く。
if (/(^|\.)instagram\.com$/.test(location.hostname)) {
  const D = document, stat = { seen: 0, cut: 0, ocr: 0, late: 0 };
  let cfg = { enabled: true, strictness: "strict", illness: true, gambling: true, religion: true, ocr: true, level: 10, blockAds: true };
  try { Object.assign(cfg, JSON.parse(localStorage.getItem("nf-settings") || "{}")); } catch {}
  // フィルターの設定の印(App/sites.js と同じ)。アプリは、変わっていたら、前の設定で撮った画面の写しを捨てる
  addEventListener("nf-rule", () => window.webkit?.messageHandlers?.nfrule?.postMessage(D.documentElement.dataset.nfRule || "").catch(() => {}));
  for (const n of ["nf-settings", "storage"]) addEventListener(n, () => { try { Object.assign(cfg, JSON.parse(localStorage.getItem("nf-settings") || "{}")); } catch {} });
  const limit = () => 100 - Math.max(1, Math.min(10, Number(cfg.level) || 10)) * 9;
  const bad = (t) => t.length > 1 && scoreByLexicon(t, cfg.strictness, { illness: cfg.illness, gambling: cfg.gambling, religion: cfg.religion }, { lenientLong: true }).score >= limit();
  const known = new Map(); // 投稿の番号 → true(合わない) / false
  const late = [];         // 一覧に入れたあと、表紙の文字で合わないとわかったもの
  const mediaOf = (e) => [e?.node?.media, e?.media, e?.node?.explore_story?.media, e?.media_or_ad, e?.node, e].find((m) => m && typeof m === "object" && (m.image_versions2 || m.video_versions || m.carousel_media) && (m.pk || m.id || m.code));
// 広告: 広告用の印か、リンク付きの投稿が中に入っているもの
  const adMedia = (m) => !!(m && (m.ad_id || m.ad_action || (m.link && m.link_text)));
  function isAd(e, depth = 0) {
    if (!e || typeof e !== "object" || depth > 5) return false;
    if (e.ad || e.ad_id || adMedia(e)) return true;
    if (depth && (e.caption !== undefined || e.image_versions2)) return false; // ふつうの投稿の中までは探さない
    return Object.values(e).some((v) => v && typeof v === "object" && isAd(v, depth + 1));
  }
  const many = (window[Symbol.for("nf.many")] = new Set());   // 写真が何枚もある投稿の番号。その写真の上を横に払ったら、SNSを切り替えずに、写真を送る(App/sites.js の一番下)
  function judge(m) {
    const id = String(m.code || m.pk || m.id); if (m.code && m.carousel_media?.length > 1) { many.add(m.code); if (many.size > 3000) many.delete(many.values().next().value); }
    if (known.has(id)) return known.get(id);
    stat.seen++;
    const text = [m.caption?.text, m.title, m.accessibility_caption, m.clips_metadata?.original_sound_info?.original_audio_title].filter((x) => typeof x === "string").join(" / ").normalize("NFKC").replace(/\s+/g, " ").trim().slice(0, 2000);
    const r = bad(text); known.set(id, r);
    if (known.size > 3000) known.delete(known.keys().next().value);
    if (!r) cover(id, m);
    return r;
  }
  // 絵の中の文字は、見る番が来る前に iPhone の中で読んでおく(写真は2枚目まで)
  const fileOf = (u) => u.split("?")[0].split("/").pop();
  async function cover(id, m) {
    const h = window.webkit?.messageHandlers?.nfocr; if (!cfg.ocr || !h) return;
    const sets = (m.carousel_media?.slice(0, 2) || [m]).map((x) => x.image_versions2?.candidates).filter((c) => c?.length);
    for (const c of sets) {
      const url = c.reduce((a, b) => (Math.abs((b.width || 0) - 720) < Math.abs((a.width || 0) - 720) ? b : a)).url;
      stat.ocr++;
      try {
        const r = await h.postMessage(url);
        if (!bad(r?.text || "")) { if (r && !r.half) dispatchEvent(new CustomEvent("nf-clean", { detail: fileOf(url) })); continue; } // 問題なし: ぼかさなくてよいと伝える。縦書きをまだ見ていない絵(half)は、画面に出たところで、もう一度読む
        known.set(id, true); stat.late++;
        late.push({ user: m.user?.username || "", cap: (m.caption?.text || "").replace(/\s+/g, "").slice(0, 24), code: m.code }); if (late.length > 200) late.shift();
        hideLate(); return;
      } catch {}
    }
  }
  function walk(o, depth) {
    if (!o || typeof o !== "object" || depth > 24) return;
    if (Array.isArray(o)) {
      if (o.length && o.some((e) => mediaOf(e) || (e && typeof e === "object" && isAd(e)))) { // 広告だけが別に届くこともある
        const keep = o.filter((e) => { const m = mediaOf(e); return !((m && judge(m)) || (cfg.blockAds && isAd(e))); });
        if (keep.length < o.length) { stat.cut += o.length - keep.length; o.splice(0, o.length, ...keep); }
      }
      for (const e of o) walk(e, depth + 1);
    } else {
      if (Array.isArray(o.carousel_media)) return; // 1つの投稿の中の写真は、ばらさない
      for (const k in o) { const v = o[k]; if (v && typeof v === "object") walk(v, depth + 1); }
    }
  }
  let due = false, feedAt = 0, askAt = 0;   // 読み直しの最中か、ホームの一覧のデータが届いた時刻、通信を始めた時刻
  const parse = JSON.parse;
  JSON.parse = function (s, f) {
    const o = parse.call(this, s, f);
    if (due && typeof s === "string" && s.length > 500 && /feed__timeline|"feed_items"/.test(s)) feedAt = performance.now();
    if (cfg.enabled && typeof s === "string" && s.length > 500 && s.includes('"image_versions2"')) {
      try { const t = performance.now(); walk(o, 0); stat.ms = Math.max(stat.ms || 0, performance.now() - t); } catch (e) { stat.err = String(e?.message || e); }
      if (D.documentElement) D.documentElement.dataset.nfPre = JSON.stringify(stat);
    }
    return o;
  };
  // 表紙の文字で合わないとわかった動画: 画面に出る前の入れ物ごと見えなくし、音も止める
  function hideLate() {
    if (!late.length || !location.pathname.startsWith("/reel")) return;
    for (const v of D.querySelectorAll("video")) {
      let box = v;
      while (box.parentElement && box.parentElement.querySelectorAll("video").length === 1) box = box.parentElement;
      const text = box.textContent.replace(/\s+/g, "");
      const hit = late.some((l) => (l.code && box.querySelector(`a[href*="${CSS.escape(l.code)}"]`)) || (l.user && text.includes(l.user) && l.cap.length > 3 && text.includes(l.cap)));
      if (hit) { box.classList.add("nf-reel-off"); v.muted = true; if (!v.paused) v.pause(); } else if (box.classList.contains("nf-reel-off")) box.classList.remove("nf-reel-off");
    }
  }
  D.addEventListener("play", hideLate, true);
  // 画面が元々持っている「続きを読み込む」。見つからなければ、送り方は元のまま変えない
  let asked = 0;
  function feedOf(e) {
    const k = Object.keys(e).find((k) => k.startsWith("__reactFiber")); let f = k && e[k];
    for (let i = 0; f && i < 12; i++, f = f.return) if (typeof f.memoizedProps?.loadNextPage === "function" && Array.isArray(f.memoizedProps.edges)) return f.memoizedProps;
    return null;
  }
  // 次に見る2本を先に読み込んでおく(送った瞬間に再生が始まるように)
  function warm() {
    if (!location.pathname.startsWith("/reel")) return;
    const vs = [...D.querySelectorAll("video")], now = vs.findIndex((v) => { const r = v.getBoundingClientRect(); return r.bottom > innerHeight / 2 && r.top < innerHeight / 2; });
    // 弱く払っても、公式アプリのように必ず1本ずつ止まる
    let sc = vs[0]; while (sc && sc !== D.body && !(sc.scrollHeight > sc.clientHeight + 50 && /auto|scroll/.test(getComputedStyle(sc).overflowY))) sc = sc.parentElement;
    const feed = sc && sc !== D.body && feedOf(sc);
    if (sc && sc !== D.body) sc.classList.toggle("nf-snap", !!feed);
    if (feed && !feed.isLoadingNext && sc.scrollTop + sc.clientHeight * 3.5 > sc.scrollHeight && Date.now() - asked > 1500) { asked = Date.now(); feed.loadNextPage(); }
    if (now >= 0) for (const v of vs.slice(now + 1, now + 3)) if (v.preload !== "auto") v.preload = "auto";
  }
  // リール1本ごとの部品に名前を付ける。大きさと位置は下のCSSで本家の寸法に合わせる
  const leaves = (e) => [...e.querySelectorAll("*")].filter((x) => !x.closest("svg") && [...x.childNodes].some((n) => n.nodeType === 3 && n.data.trim()));
  function dress() {
    if (!location.pathname.startsWith("/reel")) return;
    for (const x of D.querySelectorAll(".nf-snap span:not(.nf-gone), .nf-snap ~ * span:not(.nf-gone), .nf-snap div:not(.nf-gone)")) if (!x.childElementCount && /^(↑ ?)?(上にスワイプしてさらに表示|Swipe up for more)$/.test(x.textContent.trim())) x.classList.add("nf-gone");
    for (const like of D.querySelectorAll('.nf-snap svg[aria-label="いいね！"], .nf-snap svg[aria-label="「いいね！」を取り消す"], .nf-snap svg[aria-label="Like"], .nf-snap svg[aria-label="Unlike"]')) {
      let right = like; while (right.parentElement && right.parentElement.getBoundingClientRect().width < innerWidth - 2) right = right.parentElement;
      const over = right.parentElement; if (!over || !over.closest(".nf-snap") || over.childElementCount < 2) continue;
      const left = [...over.children].find((c) => c !== right && !c.classList.contains("nf-prog") && c.querySelector("img")); if (!left) continue;
      over.classList.add("nf-over"); right.classList.add("nf-right"); left.classList.add("nf-left");
      // 「その他」より下は音源の印(絵が付かないこともある)。本家と同じ並びにするため出さない
      const kids = [...right.children], more = kids.findIndex((c) => c.querySelector('svg[aria-label="その他"], svg[aria-label="More"], svg[aria-label="More options"]'));
      for (const c of kids) {
        const disc = !!c.querySelector("a img") || (more >= 0 && kids.indexOf(c) > more); c.classList.toggle("nf-disc", disc); c.classList.toggle("nf-act", !disc);
        const n = disc ? [] : leaves(c); for (const x of n) x.classList.add("nf-count");
        c.classList.toggle("nf-more", !disc && !n.length && (more >= 0 ? c === kids[more] : c === kids.filter((x) => !x.querySelector("a img")).pop()));
      }
      const cap = left.querySelector('[role="presentation"]'), img = left.querySelector("img");
      let user = img; while (user && user.parentElement !== (cap?.parentElement || left) && user.parentElement !== left) user = user.parentElement;
      if (user) {
        user.classList.add("nf-user"); let ava = img; while (ava.parentElement !== user && ava.parentElement.getBoundingClientRect().width < 60) ava = ava.parentElement; ava.classList.add("nf-ava");
        for (const b of user.querySelectorAll('[role="button"], button')) { const x = leaves(b)[0] || b; if (b.querySelector("img") || !/^(フォロー|Follow)/.test(b.textContent.trim())) continue; b.classList.add("nf-fol"); x.classList.toggle("nf-fw", x.textContent.trim() === "フォローする"); }
      }
      for (const a of left.querySelectorAll('svg[aria-label="音源画像"], svg[aria-label="Audio image"]')) { let x = a; while (x.parentElement && x.parentElement !== cap?.parentElement && x.parentElement !== left) x = x.parentElement; if (x !== user && !x.contains(cap)) x.classList.add("nf-disc"); }
      if (!over.querySelector(":scope > .nf-prog")) { const p = D.createElement("i"); p.className = "nf-prog"; p.append(D.createElement("b")); over.append(p); }
    }
  }
  D.addEventListener("timeupdate", (e) => {
    const v = e.target; if (!location.pathname.startsWith("/reel") || !v.duration || !v.closest?.(".nf-snap")) return;
    let x = v; while (x && !x.querySelector(".nf-prog")) x = x.parentElement; const b = x?.querySelector(".nf-prog > b"); if (!b) return;
    const now = v.currentTime / v.duration, was = +b.dataset.at || 0; b.dataset.at = now; b.style.transitionDuration = now < was ? "0s" : ".28s"; b.style.transform = `scaleX(${now.toFixed(4)})`;
  }, true);
  // Web版は指の動きをプログラムで追って動画を送る。それを止めて、iPhone本来のスクロールに任せる(横の動きと2本指はそのまま)
  // 払い始めの「触れた」「中断した」を渡すと、Web版は1回押したと誤解して、音のオン・オフが切り替わる(音量の印も出る)。
  // 触れた知らせは少し待ち、押して離したときか、長押しのときだけ渡す
  let touch = null, held = null;
  function press(e, n) {
    if (n === "pointerdown") {
      clearTimeout(held?.timer); const h = (held = { e, x: e.clientX, y: e.clientY, sent: false }); e.stopImmediatePropagation();
      h.send = () => { h.sent = true; clearTimeout(h.timer); const o = {}; for (const k of ["pointerId", "pointerType", "isPrimary", "width", "height", "pressure", "clientX", "clientY", "screenX", "screenY", "button", "buttons"]) o[k] = e[k]; h.to.dispatchEvent(new PointerEvent("pointerdown", { ...o, bubbles: true, cancelable: true, composed: true, view: window })); };
      h.to = e.target; h.timer = setTimeout(h.send, 260); return;
    }
    if (!held) return;
    if (n === "pointermove") { if (!held.sent && Math.hypot(e.clientX - held.x, e.clientY - held.y) > 8) clearTimeout(held.timer); return; }
    clearTimeout(held.timer); if (!held.sent) { if (n === "pointerup" && Math.hypot(e.clientX - held.x, e.clientY - held.y) <= 8) held.send(); else e.stopImmediatePropagation(); } held = null;
  }
  for (const n of ["touchstart", "touchmove", "touchend", "touchcancel", "pointerdown", "pointermove", "pointerup", "pointercancel"]) addEventListener(n, (e) => {
    if (!location.pathname.startsWith("/reel") || !e.target.closest?.(".nf-snap")) return;
    if (n === "touchstart") { const t = e.touches[0]; touch = e.touches.length === 1 ? { x: t.clientX, y: t.clientY, far: false } : null; }
    if (n === "touchmove" && touch && e.touches.length === 1) { const t = e.touches[0]; if (Math.abs(t.clientY - touch.y) >= Math.abs(t.clientX - touch.x)) e.stopImmediatePropagation(); }
    if (n === "pointermove") e.stopImmediatePropagation();
    if (touch && n === "touchmove" && Math.abs(e.touches[0].clientY - touch.y) > 8 && Math.abs(e.touches[0].clientY - touch.y) >= Math.abs(e.touches[0].clientX - touch.x)) touch.far = true;
    if (touch?.far && n === "touchend") e.stopImmediatePropagation();
    if (e.isTrusted && n.startsWith("pointer")) press(e, n);
  }, { capture: true, passive: true });
  let warmTimer = 0, dressing = 0;
  addEventListener("scroll", () => { if (location.pathname.startsWith("/reel")) warmTimer ||= setTimeout(() => { warmTimer = 0; warm(); dress(); }, 150); }, { passive: true, capture: true });
  // 開いた直後は1本の高さがまだ決まっておらず、途中で止まることがある。止まったあとにずれていたら揃える
  addEventListener("scrollend", (e) => {
    const s = e.target; if (!s?.classList?.contains("nf-snap") || !s.clientHeight) return;
    const off = [...s.children].map((x) => x.getBoundingClientRect()).filter((q) => Math.abs(q.height - s.clientHeight) < s.clientHeight / 4).map((q) => q.top).sort((a, b) => Math.abs(a) - Math.abs(b))[0];
    if (Math.abs(off) > 2 && Math.abs(off) < s.clientHeight / 2 + 1) s.scrollTo({ top: s.scrollTop + off, behavior: "smooth" });
  }, { passive: true, capture: true });
  // 「アプリを利用」などの案内を消す。同じ帯にほかのもの(ログインなど)があるときは、そのボタンだけを消す
  const NAMED = /^(ストーリーズ|Your story)$/;
  const PROMO = /^(アプリを(利用|使用|使う|開く|入手)(する)?|アプリで(開く|見る)|Use the app|Use app|Open app|Get app|Open in app|Get the app)$/;
  // 下のメニューはアプリ側で描くので、Webのものは見えなくして、あるかどうか・未読・プロフィールの場所だけを伝える
  const tell = (n, v) => window.webkit?.messageHandlers?.[n]?.postMessage(v).catch(() => {});
  let nav = null, told = "";
  // 設定・ログイン・本人確認などの住所。ここには、インスタの下のメニューがないか、ページの下にボタンが来る
  const GATE = /^\/(accounts|challenge|auth_platform|consent)(\/|$)/;
  // そのうち、ログインの途中の画面(終わったら、アプリがほかの画面も開き直す)
  const DOOR = /^\/(accounts\/(login|onetap|signup|emailsignup|suspended|password\/reset)|challenge|auth_platform|consent)(\/|$)/;
  // 下のメニューがない画面か。本人確認や同意の画面では、ページの一番下に「次へ」などのボタンが来る。そこにアプリのメニューを出すと、かぶさって押せない(2026-12-29に、本人確認の画面で起きた)。
  // 住所を並べるだけだと、知らない画面でまた起きる。だから「インスタ自身がメニューを出していなければ、アプリも出さない」と決める。
  // 組み立ての途中も「まだ無い」になるので、投稿がなく、押せる物が見えていて、それが0.9秒続いたときだけにする(ホームの住所では、「ログイン」と書かれた物がなければ3秒)
  // sure: 「ログイン」と書かれた物が見えている(ログイン前だと言い切れる)。エラーの画面(「再読み込み」だけが出る)や、とても遅いホームでは、アプリの入口でおおわずに、本物のページをそのまま見せる(ログイン済みでも「ログイン」と出てしまうため)
  let bareAt = 0, bareLook = 0, alone = false, sure = false;
  // ログイン前の最初のページに、覚えているアカウント(「○○として続ける」)が並んでいるか。そのときは、アプリの入口でおおわず、1回で入れる本物のページを見せる。絵が届かなかったときは大きさが測れないので、見えていればあるとみなす
  const saved = () => [...D.querySelectorAll('img[alt*="プロフィール写真"], img[alt*="profile picture" i]')].some((i) => (i.offsetWidth > 35 && i.offsetHeight > 35) || (i.complete && !i.naturalWidth && i.getClientRects().length)) || [...D.querySelectorAll("button, [role='button']")].some((b) => b.offsetWidth && /として(続|ログイン)|^(Continue|Log in) as /i.test(b.textContent));
  const bare = () => {
    let some = false, long = location.pathname === "/";
    if (!(nav?.isConnected && nav.getClientRects().length) && (D.readyState === "complete" || (D.readyState === "interactive" && performance.now() > 8000)) && !D.getElementById("splash-screen") && !D.querySelector("article"))
      for (const e of D.querySelectorAll('button, [role="button"], input, a[href]')) if (e.getClientRects().length && getComputedStyle(e).visibility !== "hidden") { some = true; if (!long || /^(ログイン|Log in)$/.test(e.textContent.trim()) || /\/accounts\/login/.test(e.getAttribute("href") || "")) { long = false; break; } }
    clearTimeout(bareLook); if (!some) { bareAt = 0; return false; }
    bareAt ||= performance.now(); const left = (long ? 3000 : 900) + bareAt - performance.now(); if (left > 0) { bareLook = setTimeout(dock, left + 10); return false; } sure = !long; return true;
  };
  // コメント欄やアカウントの一覧など、上に開いた窓が、メニューの場所まで来ているか。見分け方は2つ。
  // (1) メニューの場所にある物が、役割(dialog)か固定(fixed)の付いた箱の中にある。メッセージの一覧は、一覧そのものが固定の箱かもしれないので、使わない
  // (2) 押したあとに、画面の上の端とメニューの場所が、どちらも本文(main)の外の、同じ1つの箱の中に入った。役割も固定も付いていない窓のため。押す前からそう見えるページ(flat)では、使わない(続けて押したときは、開きかけの窓を数えないように、2秒は見直さない)
  const low = () => D.elementFromPoint(innerWidth / 2, innerHeight - 24);
  function lifted() {
    const a = low(), main = D.querySelector("main"); let e = D.elementFromPoint(innerWidth / 2, 3);
    if (!a || !e || !main || main.offsetHeight < 200 || location.pathname.startsWith("/reel") || a.closest(".nf-snap")) return false;
    while (e && !e.contains(a)) e = e.parentElement;
    return !!e && e !== D.body && e !== D.documentElement && !e.contains(main) && !main.contains(e);
  }
  let pressed = 0, flat = false, over = false, peeks = [];   // pressed: 最後に押した時刻
  function covered() {
    if (!inbox()) for (let e = low(); e && e !== D.body; e = e.parentElement)
      if (!e.classList.contains("nf-snap") && (e.getAttribute("role") === "dialog" || getComputedStyle(e).position === "fixed")) return true;
    return !!pressed && !flat && lifted();
  }
  // 窓は、押したあとに下からせり上がる。その動きは、ページの部品の増え減りでは気づけないので、押したあとに何度か見直す。窓が開いているあいだは、指を離したときも見直す(引き下ろして閉じる窓)
  const peek = () => { peeks.forEach(clearTimeout); peeks = [350, 900, 1800].map((t) => setTimeout(() => dock(), t)); };
  addEventListener("click", (e) => { if (!e.isTrusted) return; const t = performance.now(); if (!over && t - (pressed || -9e9) > 2000) flat = lifted(); pressed = t; peek(); }, { passive: true, capture: true });
  addEventListener("touchend", () => { if (over) peek(); }, { passive: true, capture: true });
  // 投稿が1つもない画面(投稿0件の自分のプロフィールなど)か。投稿が並ぶのを待っていると、いつまでも「組み立て中」のままになる。アプリは、組み立て中の知らせでは下のメニューを引っこめないので、
  // 「アカウントを切り替える」の一番下の「既存のアカウントにログイン」が、メニューに隠れて押せなかった(2026-12-30の「他のアカウントにログインが隠れている」)。
  // 下のメニューがあり、読み込みが済んで、本文の中に押せる物が見えて0.9秒たったら、これで全部とみなす。まだ来そうなとき(読み込み中の輪が回っている・投稿が1件以上あると書いてある・検索の画面)は4秒、ホームは8秒待つ。ショートは、動画が来るまで待つ
  let plainAt = 0, plainLook = 0, plainIn = "";
  const plain = () => {
    const p = location.pathname, some = !!nav?.isConnected && D.readyState === "complete" && !p.startsWith("/reel") && [...D.querySelectorAll("main a[href], main button, main [role='button'], main input")].some((e) => e.getClientRects().length);
    clearTimeout(plainLook); if (!some || p !== plainIn) { plainIn = p; plainAt = 0; } if (!some) return false; plainAt ||= performance.now();
    const more = p.startsWith("/explore") || /投稿\s*[1-9][\d,.]*\s*[万億]?\s*件|(^|[^\d.,])[1-9][\d,.]*\s*[KM]?\s*posts?\b/i.test((D.querySelector("main header") || D.querySelector("main"))?.textContent.slice(0, 400)) || [...D.querySelectorAll('main [role="progressbar"], main [data-visualcompletion="loading-state"], main svg[aria-label^="読み込み"], main svg[aria-label^="Loading"]')].some((e) => e.getClientRects().length);
    const left = (p === "/" ? 8000 : more ? 4000 : 900) + plainAt - performance.now(); if (left > 0) { plainLook = setTimeout(() => dock(), left + 10); return false; } return true;
  };
  // ホームの上の段は、ロゴも「+」もアプリ側で描き、いつも出しておく(App/Logo.swift の Crown)。
  // Web側の段は、送ると引っ込んだり、作り直されて目印が外れたりする。その様子は見ない(前は見ていて、ロゴだけ消えることがあった)。
  // 引っ込めるのは、ホームを離れたときと、上に窓(dialog)がかぶったときだけ
  let homed = false, homedAt = 0;
  const crown = () => {
    if (location.pathname !== "/" || alone) return false;
    homed ||= !!nav?.isConnected && !!D.querySelector(".nf-head"); if (!homed) return false; homedAt ||= performance.now();
    return !D.elementFromPoint(innerWidth / 2, 22)?.closest('[role="dialog"]');
  };
  // お知らせの印(赤い点や数字)が付いているか
  const bell = () => {
    const a = D.querySelector(".nf-heart"); if (!a) return false; const box = a.parentElement?.querySelectorAll("a").length === 1 ? a.parentElement : a;
    for (const e of box.querySelectorAll("*")) { const c = /^rgba?\((\d+), (\d+), (\d+)/.exec(getComputedStyle(e).backgroundColor); if (c && c[1] > 200 && c[2] < 110 && c[3] < 130 && !/, 0\)$/.test(getComputedStyle(e).backgroundColor) && e.getBoundingClientRect().width > 3) return true; }
    return false;
  };
  addEventListener("nf-heart", () => D.querySelector(".nf-heart")?.click());
  // 最初の投稿の判定と絵、それにアプリの段で隠す上の段がそろってから見せる(長くても1.2秒)
  let firstAt = 0, look2 = 0;
  const settled = () => {
    if (location.pathname !== "/") return true; const a = [...D.querySelectorAll("article")].slice(0, 2); if (!a.length) return true;
    firstAt ||= performance.now(); if (performance.now() - firstAt > 1200) return true;
    const on = !!D.documentElement.dataset.nfActive, ok = homed && a.every((e) => !on || (e.dataset.nfState && e.dataset.nfState !== "pending")) && [...a[0].querySelectorAll("img")].every((i) => i.complete);
    if (!ok) { clearTimeout(look2); look2 = setTimeout(() => { head(); dock(); }, 100); } return ok;
  };
  // 読み直し: ページごとではなく、ホームの印をもう一度押したのと同じにする。新しい一覧が届いたかは、受け取ったデータで見る。
  // 押しても通信が始まらない・一覧が届かないときは、すぐ「だめ」と返す(アプリが、ページごと読み直す)
  addEventListener("nf-fresh", () => {
    const b = nav?.querySelector('a[href="/"]'), t0 = performance.now(), end = (ok) => { due = false; dispatchEvent(new CustomEvent("nf-fresh-end", { detail: ok })); }; if (!b || location.pathname !== "/") { setTimeout(end, 0, false); return; }
    // インスタが自分で受け取らなかったときに、ふつうのリンクとしてページごと開き直してしまわないようにする
    const stop = (e) => e.preventDefault(); due = true; askAt = feedAt = 0; scrollTo(0, 0); addEventListener("click", stop); b.click(); removeEventListener("click", stop);
    const look = () => {
      const n = performance.now(); if (feedAt) { if (n - feedAt < 150) firstAt = 0; else if (settled() || n - feedAt > 1500) return end(true); }
      else if (n - t0 > 8000 || (!askAt && n - t0 > 1200)) return end(false);   // 通信が始まっているなら、遅くても待つ(ページごと読み直すほうが、もっと重い)
      setTimeout(look, 60);
    }; setTimeout(look, 60);
  });
  let crowned = 0, crownEnd = 0;
  addEventListener("pageshow", (e) => { if (!e.persisted) return; told = ""; head(); dock(); tell("nfslide", { done: true }); });   // iPhoneが取っておいたページに戻ったときは、作り直されないので、今の様子を伝え直す
  // 部品が並び終わったあとで画像だけが遅れて届いたとき(いつまでも届かないときもある)は、ページの中身が変わらないので、下の見張りでは気づけない。覚えているアカウントの画面で、入口がおおったままになった(試験 #280)
  addEventListener("load", () => dock()); D.addEventListener("load", () => { if (alone) dock(); }, true); setTimeout(() => dock(), 8100);
  const checkCrown = () => { if (told && crown() !== JSON.parse(told).head) dock(); };
  const watchCrown = () => { crowned ||= setTimeout(() => { crowned = 0; checkCrown(); }, 60); clearTimeout(crownEnd); crownEnd = setTimeout(checkCrown, 450); };
  const inbox = () => /^\/direct\/inbox\/?$/.test(location.pathname);
  // 自分のプロフィールの上の段は、本家と同じく「+」を左、設定を右へ。長い名前は折れないように字を小さくする
  function bars() {
    const gear = D.querySelector('a[href^="/accounts/settings"]'), row = gear?.closest("div")?.parentElement, h = row?.querySelector("h1");
    if (h && row.getBoundingClientRect().height < 80) {
      row.classList.add("nf-mine"); gear.classList.add("nf-gear"); h.classList.add("nf-title");
      if (!row.querySelector(".nf-plus")) {
        const b = D.createElement("button"); b.className = "nf-plus"; b.setAttribute("aria-label", "作成");
        b.innerHTML = '<svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M12 3v18M3 12h18"/></svg>';
        b.addEventListener("click", (e) => { e.preventDefault(); e.stopPropagation(); const q = b.getBoundingClientRect(); tell("nfplus", [q.left + q.width / 2, q.bottom - 8]); }); row.append(b);
      }
      const t = [...h.querySelectorAll("span")].find((x) => !x.childElementCount && x.textContent.trim());
      if (t && t.dataset.nfn !== t.textContent) {
        t.dataset.nfn = t.textContent; const c = D.createElement("canvas").getContext("2d"), f = getComputedStyle(t); c.font = `${f.fontWeight} 16px ${f.fontFamily}`;
        t.style.setProperty("font-size", `${Math.min(16, Math.max(11, (16 * (innerWidth - 178)) / c.measureText(t.textContent).width)).toFixed(1)}px`, "important");
      }
    }
    if (inbox()) { // 一覧は下のメニューから来るので、戻る矢印はいらない
      const b = [...D.querySelectorAll('svg[aria-label="戻る"], svg[aria-label="Back"]')].find((e) => { const q = e.getBoundingClientRect(); return q.width && q.top < 60 && q.left < 60; });
      let x = b; while (x?.parentElement && x.parentElement.getBoundingClientRect().width < 80) x = x.parentElement; if (x) x.classList.add("nf-noback");
      // 一番下のチャットが、下のメニューに隠れないように
      let e = D.elementFromPoint(innerWidth / 2, 330); while (e && e !== D.body && !/auto|scroll/.test(getComputedStyle(e).overflowY)) e = e.parentElement;
      if (e && e !== D.body && e !== D.documentElement && e.clientHeight > 300 && !e.classList.contains("nf-list")) e.classList.add("nf-list");
      // 一覧がページごと送られるときは、はみ出すほど長いときだけ余白を足す
      const h = D.documentElement; if (e === h) h.classList.toggle("nf-list", h.scrollHeight - (h.classList.contains("nf-list") ? 92 : 0) > h.clientHeight + 4);
    } else D.documentElement.classList.remove("nf-list");
    if (!inbox()) for (const x of D.querySelectorAll(".nf-noback")) x.classList.remove("nf-noback");
  }
  // ログインの画面: 押したときに画面が拡大されない大きさにし、iPhoneが覚えているパスワードや届いた確認コードを出せるように、欄の種類を書いておく。中身は読まない
  function gate() {
    for (const i of D.querySelectorAll("input:not([data-nf-in])")) {
      i.dataset.nfIn = ""; if (parseFloat(getComputedStyle(i).fontSize) < 16) i.style.setProperty("font-size", "16px", "important");
      if (/^(checkbox|radio|hidden|submit)$/.test(i.type)) continue; const n = `${i.name} ${i.id}`, k = i.type === "password" ? "current-password" : /code|otp|pin/i.test(n) || /^\/auth_platform\/codeentry|\/two_factor/.test(location.pathname) ? "one-time-code" : /user|email|login/i.test(n) ? "username" : "";
      if (k && !i.getAttribute("autocomplete")) i.setAttribute("autocomplete", k); if (k !== "") { i.setAttribute("autocapitalize", "none"); i.setAttribute("autocorrect", "off"); }
    }
  }
  // 出るまでの、どこで時間を使ったか(速さの記録に残す秒数だけ。並びは App/sites.js の laps と同じ)
  let laid = 0, lapped = false;
  const laps = () => {
    const R = performance.getEntriesByType("resource"), n = performance.getEntriesByType("navigation")[0], q = R.find((e) => /\/graphql|\/api\/v1\/feed\/timeline/.test(e.name)), t = performance.now();
    const parts = Math.max(0, ...R.filter((e) => /\.js\b/.test(e.name) && (!q || e.startTime < q.startTime)).map((e) => e.responseEnd)); let s = 0; for (let i = 0; i < 1e6; i++) s = (s + i * 7) % 1013;
    return [performance.timeOrigin, n?.responseStart, n?.domInteractive, parts, q?.startTime, q?.responseEnd, laid, homedAt, t, performance.now() - t + s * 0, 0].map((x) => Math.round(x || 0));
  };
  // ログインの画面にある、パスワードの欄。「表示」を押すと、欄の種類が password から text に替わる。前は種類だけを見ていたので、押した瞬間に「ログインの画面が閉じた」とまちがえ、アプリが「ログインが済んだ」と思って全部を開き直していた(2026-12-30の「パスワード入力して表示したら、再起動が起こる」)。
  // 一度パスワードの欄だったもの(data-nf-key)と、名前や説明がパスワードのものは、見えるようにしたあとも、同じ欄とみなす。中身は読まない
  const SECRET = ['type="password"', "data-nf-key", 'name="password"', 'name="pass"', 'name="enc_password"', 'autocomplete*="password"', 'aria-label*="パスワード"', 'aria-label*="password" i', 'placeholder*="パスワード"', 'placeholder*="password" i'].map((a) => `input[${a}]`).join(",");
  const secret = () => { for (const i of D.querySelectorAll('input[type="password"]:not([data-nf-key])')) i.dataset.nfKey = ""; return [...D.querySelectorAll(SECRET)].some((i) => /^(password|text)$/.test(i.type)); };
  function dock() {
    if (!laid && !lapped && D.querySelector("article")) laid = performance.now();
    if (!nav?.isConnected) {
      nav = null; let e = D.querySelector('a[href^="/direct/inbox"]');
      while (e && e !== D.body && !(getComputedStyle(e).position === "fixed" && e.querySelector('a[href="/explore/"]'))) e = e.parentElement;
      if (e && e !== D.body) nav = e;
    }
    if (nav && !nav.classList.contains("nf-nav")) nav.classList.add("nf-nav");
    const img = nav?.querySelector("a img"), dm = nav?.querySelector('a[href^="/direct/inbox"]'), p = location.pathname, key = secret(), shut = GATE.test(p); alone = !shut && !inbox() && bare();
    over = !alone && !shut && covered(); const splash = !!D.getElementById("splash-screen");
    const v = { nav: !!nav, head: crown(), heart: !!D.querySelector(".nf-heart"), news: bell(), login: key, out: alone && p === "/" && !key && sure, known: alone && p === "/" && !key && saved(), gate: DOOR.test(p) || (key && !shut) || (alone && p === "/"), pop: key && !shut && !!nav, over: over && !!pressed && !!nav && !splash, reels: /^\/reels?(\/|$)/.test(p), bar: !alone && !over && !(inbox() && D.querySelector('[role="dialog"]')) && !key && !shut && !/^\/(stories|create)(\/|$)|^\/direct\/(?!inbox\/?$)/.test(p), side: !alone && !key && !shut && !/^\/(stories|create)(\/|$)/.test(p), me: img?.closest("a").getAttribute("href") || "", img: img?.src || "", unread: !!dm && /\d/.test(dm.textContent + (dm.getAttribute("aria-label") || "")),
      ready: !splash && !!nav && (!!(D.querySelector("article, video, main a[href*='/p/'], main a[href*='/reel/'], main [role='list']")) && settled() || plain()) || shut || alone || (/^\/direct/.test(p) && !splash && !!D.querySelector('[role="button"], [role="textbox"], input')) || key };
    if (key || shut) gate(); if (v.ready && !lapped) { lapped = true; v.laps = laps(); }
    const s = JSON.stringify(v); if (s !== told) { told = s; tell("nfnav", v); setTimeout(() => D.documentElement.classList.toggle("nf-own", !!window.webkit?.messageHandlers?.nfsite && JSON.parse(told).head), v.head ? 60 : 0); }
  }
  // ホームの上の段: 「+」を左、ロゴを真ん中へ。空いた所にフィルターのボタンを置く
  function head() {
    if (location.pathname !== "/") return;
    const logo = D.querySelector('h1 svg[aria-label="Instagram"]'), h1 = logo?.closest("h1"), row = h1?.parentElement, heart = row?.querySelector('a[href^="/notifications"], a[href*="activity"]') || row?.querySelectorAll("a svg")[1]?.closest("a");
    if (!row || !heart) return;
    const plus = [...row.querySelectorAll("a")].find((a) => a !== heart && a.querySelector("svg") && !h1.contains(a)); if (!plus) return;
    row.classList.add("nf-head"); heart.classList.add("nf-heart");
    const move = (e, x, c) => { if (e.classList.contains(c)) return; const r = e.getBoundingClientRect(); if (!r.width) return; e.style.setProperty("--nfx", `${Math.round(x(r) - r.left)}px`); e.classList.add(c); };
    move(plus, (r) => 16 - (r.width - 24) / 2, "nf-shift");
    move(logo.closest('[role="button"]') || logo.parentElement, () => (innerWidth - logo.getBoundingClientRect().width) / 2, "nf-shift");
    for (const x of D.querySelectorAll('[role="button"] span')) if (!x.childElementCount && NAMED.test(x.textContent.trim()) && x.getBoundingClientRect().top < 200 && !x.closest(".nf-menu")) x.classList.add("nf-name");
    if (!row.querySelector(".nf-filter")) {
      const b = D.createElement("button"); b.className = "nf-filter"; b.setAttribute("aria-label", "フィルターの設定");
      b.innerHTML = '<svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M3 7h18M7 12h10M10.5 17h3"/></svg>';
      b.addEventListener("click", (e) => { e.preventDefault(); e.stopPropagation(); tell("nfpop", 0); }); row.append(b);
    }
  }
  addEventListener("click", (e) => { if (e.isTrusted && e.target.closest?.('[role="button"], button')?.querySelector('svg[aria-label="いいね！"], svg[aria-label="Like"]')) tell("nflike", 0); }, true);
  // 「+」を左に移したので、開くメニュー(投稿・ストーリーズ)もその下へ寄せる
  let plusAt = -1e4;
  function menuLeft() {
    if (location.pathname !== "/") return;
    const plus = D.querySelector(".nf-head a.nf-shift"); if (!plus) return;
    const y = plus.getBoundingClientRect().bottom; let box = D.querySelector(".nf-menu");
    if (!box) {
      const it = [...D.querySelectorAll("span, div")].find((e) => { if (e.childElementCount || !/^(ストーリーズ|Story)$/.test(e.textContent.trim())) return false; const r = e.getBoundingClientRect(); return r.width && r.left > innerWidth / 2 && r.top < y + 130; });
      box = it; while (box?.parentElement && box.parentElement.getBoundingClientRect().width < 260) box = box.parentElement;
      if (!box || box.querySelector("img, article") || box.getBoundingClientRect().width < 90) return;
      box.style.setProperty("--nfm", "0px"); box.classList.add("nf-menu");
    }
    // 幅を広げたあとの位置を測ってから寄せる(右端が基準なので、広げると左へ伸びる)
    const now = parseFloat(box.style.getPropertyValue("--nfm")) || 0, off = 10 - box.getBoundingClientRect().left;
    if (Math.abs(off) > 0.5) box.style.setProperty("--nfm", `${Math.round(now + off)}px`);
  }
  addEventListener("click", (e) => { 
    const plus = e.target.closest?.(".nf-head a.nf-shift"); if (!plus) return;
    // 指で押したときは、リールやプロフィールと同じiPhoneのメニューを出す。アプリが代わりに押すとき(create)だけ、元のメニューを見えないまま使う
    if (e.isTrusted && window.webkit?.messageHandlers?.nfplus) { e.preventDefault(); e.stopImmediatePropagation(); const q = plus.getBoundingClientRect(); tell("nfplus", [q.left + q.width / 2, q.bottom - 8]); return; }
    plusAt = performance.now(); const each = () => { menuLeft(); if (performance.now() - plusAt < 1200) requestAnimationFrame(each); }; requestAnimationFrame(each); // 描かれる前に毎回合わせる
  }, true);
  // アカウントや投稿を開くときは、押した瞬間に右から滑らせる(中身はそのあいだに読み込まれる)
  const PAGE = /^\/(?!(reels|explore|direct|accounts|stories|create|notifications|challenge|auth_platform|consent)\/)(p\/[\w-]+|reel\/[\w-]+|[\w.]+)\/((reels|tagged)\/)?$|^\/explore\/(tags|locations)\/|^\/reels\/audio\//;
  let tapAt = 0, tapBack = false, waiting = 0, pass = false, guest = false, depth = 0;
  // 画面が元々持っている、ページを進める係
  function mover() {
    for (const e of D.querySelectorAll("a[href]")) {
      const k = Object.keys(e).find((k) => k.startsWith("__reactFiber")); if (!k) continue;
      for (let f = e[k], i = 0; f && i < 400; i++, f = f.return) { const v = f.memoizedProps?.value; if (v && typeof v === "object" && typeof v.go === "function") return v; }
      return null;
    }
    return null;
  }
  // アプリから「このページを開いて」と頼まれる(重ねて開くために用意された画面のとき)
  addEventListener("nf-go", (e) => {
    const p = e.detail; if (typeof p !== "string" || !PAGE.test(p.split("?")[0])) return;
    if (p.split("?")[0] === location.pathname) { guest = true; trail = [p.split("?")[0]]; deep(0); scrollTo(0, 0); setTimeout(() => tell("nfslide", { done: true }), 30); e.preventDefault(); return; }
    const m = mover(); if (!m) return;
    const old = D.querySelector("main")?.firstElementChild;
    try { m.go(p, {}); } catch { return; }
    guest = true; trail = [p.split("?")[0]]; deep(0); e.preventDefault(); appear(old);
  });
  const deep = (n) => { depth = n; tell("nfdepth", n); };
  // 重ねた画面の中で、何枚奥にいるか。指で引いて戻ったときも合うように、通った道で数える
  let trail = [];
  function step(p, back) {
    if (!guest || p === trail.at(-1)) return;
    const top = trail.at(-1), i = back ? trail.lastIndexOf(p, trail.length - 2) : -1;
    if (i >= 0 && trail.length > 1) trail.length = i + 1; else if (owner(p) && owner(p) === owner(top || "")) trail[trail.length - 1] = p; else trail.push(p);
    deep(trail.length - 1);
  }
  addEventListener("click", (e) => {
    const t = e.target.closest?.("a, button, [role='button'], [role='link']"); if (!t || t.closest(".nf-nav")) return;
    if (guest && depth <= 0 && t.querySelector('svg[aria-label="戻る"], svg[aria-label="Back"]')) { e.preventDefault(); e.stopImmediatePropagation(); tell("nfdepth", -1); return; }
    const a = e.target.closest("a[href]"), open = window.webkit?.messageHandlers?.nfopen, own = e.target.closest("button, [role='button']");
    if (a && open && !pass && !guest && !(own && a.contains(own) && own !== a)) {
      let u = null; try { u = new URL(a.href); } catch {}
      if (u && u.origin === location.origin && u.pathname !== location.pathname && PAGE.test(u.pathname) && !/^\/(stories|create)\//.test(location.pathname)) {
        e.preventDefault(); e.stopImmediatePropagation(); const target = e.target;
        const here = () => { pass = true; try { target.dispatchEvent(new MouseEvent("click", { bubbles: true, cancelable: true, view: window })); } finally { pass = false; } };
        open.postMessage(u.pathname + u.search).then((ok) => { if (!ok) here(); }, here); return;
      }
    }
    tapAt = performance.now(); tapBack = !!t.querySelector('svg[aria-label="戻る"], svg[aria-label="Back"], svg[aria-label="閉じる"], svg[aria-label="Close"]') || /^(閉じる|Close|キャンセル|Cancel)$/.test(t.textContent.trim());
  }, true);
  const isReels = (p) => /^\/reels?(\/|$)/.test(p) && !/^\/reels\/audio/.test(p);
  // 画面の動き方: push は右から、up は下から、zoom は手前へ広がる。null は動かさない(同じアカウントの中の切り替えなど)
  const owner = (p) => p.match(/^\/([\w.]+)\/((reels|tagged|saved|reposts)\/)?$/)?.[1];
  function way(from, to) {
    if (from === to || to === "/" || /^\/(challenge|auth_platform|consent|explore\/search)/.test(to) || /^\/explore\/search/.test(from)) return null;
    if (/^\/stories\//.test(to)) return /^\/stories\//.test(from) ? null : "zoom";
    if (/^\/create\//.test(to)) return /^\/create\//.test(from) ? "push" : "up";
    if (/\/comments\/$/.test(to)) return "up";
    if (isReels(from) && isReels(to)) return null;
    return owner(from) && owner(from) === owner(to) ? null : "push";
  }
  let at = location.pathname;
  const place = () => D.querySelector("main") || D.querySelector('[id^="mount_"]') || D.body;
  const sign = () => { const m = place(); return m ? m.textContent.length + ":" + m.textContent.slice(0, 80) + m.querySelectorAll("img").length : ""; };
  function slid(path, back) {
    const kind = back ? way(path, at) : way(at, path); tapAt = 0; if (!kind) return;
    const old = D.querySelector("main")?.firstElementChild || D.querySelector(".nf-snap");
    tell("nfslide", { back, kind, reels: isReels(path), from: at }); if (!back) appear(old, sign()); else {
      clearInterval(waiting); const was = sign(), t0 = performance.now(); // 前の画面に入れ替わったら、すぐ動かし始める
      const look = () => { if (sign() !== was || performance.now() - t0 > 400) requestAnimationFrame(() => tell("nfslide", { done: true })); else requestAnimationFrame(look); }; requestAnimationFrame(look);
    }
    setTimeout(dock, 30);
  }
  function appear(old, was) {
    clearInterval(waiting); const t0 = performance.now(); let last = "";
    waiting = setInterval(() => {
      const there = !old?.isConnected && D.querySelector("main header, main article, main video, main img");
      // チャットや設定は外側の枠が残るので、中身が入れ替わったかどうかで見る
      const now = there || was === undefined ? "" : sign(), turned = now && now !== was && now === last && place().childElementCount; last = now;
      if (performance.now() - t0 < 1500 && !there && !turned) return;
      clearInterval(waiting); D.documentElement.dataset.nfCover = Math.round(performance.now() - t0); requestAnimationFrame(() => requestAnimationFrame(() => tell("nfslide", { done: true })));
    }, 40);
  }
  // 指で引いて戻るとき: 前の画面に入れ替わったら知らせる(それまでは、アプリ側が前の画面の写しを出している)
  addEventListener("nf-back", () => {
    const was = sign(), t0 = performance.now(); tapAt = 0; history.back();
    const look = () => { if ((sign() !== was && performance.now() - t0 > 60) || performance.now() - t0 > 900) requestAnimationFrame(() => requestAnimationFrame(() => tell("nfslide", { done: true }))); else requestAnimationFrame(look); }; requestAnimationFrame(look);
  });
  const push0 = history.pushState;
  history.pushState = function (a, b, u) {
    try { const p = u == null ? location.pathname : new URL(u, location.href).pathname; if (p !== at) { if (performance.now() - tapAt < 2000) slid(p, tapBack); at = p; step(p, tapBack); } } catch {}
    const r = push0.apply(this, arguments); setTimeout(checkCrown, 0); return r;   // 画面が替わったら、アプリの段もすぐ引っ込める
  };
  const swap0 = history.replaceState;
  history.replaceState = function () { const v = swap0.apply(this, arguments); const p = location.pathname; if (p !== at) { at = p; if (guest) trail[trail.length - 1] = p; } return v; };
  addEventListener("popstate", () => { const p = location.pathname; if (p !== at) { if (tapBack && performance.now() - tapAt < 2000) slid(p, true); at = p; step(p, true); } setTimeout(checkCrown, 0); }, true);
  // 投稿に失敗したとき、Web版は理由を出さないことがあるので、インスタの返事を伝える
  const open0 = XMLHttpRequest.prototype.open;
  XMLHttpRequest.prototype.open = function (m, u) {
    if (due && /graphql|\/api\/v1\/feed\//.test(u)) askAt = performance.now();
    const step = /\/rupload_ig(photo|video)\//.test(u) ? "写真の送信" : /\/create\/configure/.test(u) ? "公開" : "";
    if (step) this.addEventListener("loadend", () => {
      let r = null; try { r = this.responseType === "json" ? this.response : JSON.parse(this.responseText); } catch {}
      if (this.status === 200 && r && r.status !== "fail") return;
      tell("nffail", { step, status: this.status, message: String(r?.message || r?.feedback_message || r?.error_title || r?.error_type || "").slice(0, 300) });
    }, { once: true });
    return open0.apply(this, arguments);
  };
  // ロックダウンモードのiPhoneには FileReader がなく、インスタが選んだ写真を読めずに「画像のみ」と断る。
  // 無いときだけ、使える機能(Blob.arrayBuffer)で同じ働きをするものを置く。モードの設定には触らない
  if (typeof window.FileReader === "undefined") {
    window.FileReader = class FileReader extends EventTarget {
      static EMPTY = 0; static LOADING = 1; static DONE = 2;
      EMPTY = 0; LOADING = 1; DONE = 2; readyState = 0; result = null; error = null; #run = 0;
      onloadstart = null; onprogress = null; onload = null; onerror = null; onabort = null; onloadend = null;
      #fire(type, n = 0) { const e = new ProgressEvent(type, { lengthComputable: true, loaded: n, total: n }); const h = this["on" + type]; if (typeof h === "function") this.addEventListener(type, h, { once: true }); this.dispatchEvent(e); }
      #read(blob, turn) {
        if (this.readyState === 1) throw new DOMException("読み込み中です", "InvalidStateError");
        const run = ++this.#run; this.readyState = 1; this.result = this.error = null;
        blob.arrayBuffer().then(turn).then((r) => {
          if (run !== this.#run) return;
          this.result = r; this.readyState = 2; this.#fire("load", blob.size);
        }, (e) => {
          if (run !== this.#run) return;
          this.error = e; this.readyState = 2; this.#fire("error");
        }).finally(() => { if (run === this.#run && this.readyState === 2) this.#fire("loadend", blob.size); });
      }
      static #bin(b) { const u = new Uint8Array(b); let s = ""; for (let i = 0; i < u.length; i += 32768) s += String.fromCharCode.apply(null, u.subarray(i, i + 32768)); return s; }
      readAsArrayBuffer(b) { this.#read(b, (x) => x); }
      readAsBinaryString(b) { this.#read(b, (x) => FileReader.#bin(x)); }
      readAsText(b, enc) { this.#read(b, (x) => new TextDecoder(enc || "utf-8").decode(x)); }
      readAsDataURL(b) { this.#read(b, (x) => `data:${b.type || "application/octet-stream"};base64,` + btoa(FileReader.#bin(x))); }
      abort() { if (this.readyState !== 1) return; this.#run++; this.readyState = 2; this.result = null; this.#fire("abort"); this.#fire("loadend"); }
    };
  }
  // 写真1枚を選ぶところは、アプリ側の画面で選んでもらい、JPEGにしたものを渡す。
  // ブラウザ任せだと、iPhoneの写真を開けないことがあった。動画も選べるところや複数選ぶところは元のまま
  addEventListener("click", (e) => {
    const t = e.target, h = window.webkit?.messageHandlers?.nfpick;
    if (!h || !(t instanceof HTMLInputElement) || t.type !== "file" || t.multiple || !t.accept || !t.accept.split(",").every((x) => /^\s*image\//.test(x))) return;
    e.preventDefault();
    h.postMessage(0).then((s) => {
      if (!s) return;
      const d = new DataTransfer();
      d.items.add(new File([Uint8Array.from(atob(s), (c) => c.charCodeAt(0))], "photo.jpg", { type: "image/jpeg" }));
      t.files = d.files;
      t.dispatchEvent(new Event("change", { bubbles: true }));
    }).catch(() => {});
  }, true);
  // 選んだ写真を開けないとき、インスタは「画像のみ」としか言わないので、形式と大きさを伝える(中身や名前は伝えない)
  addEventListener("change", async (e) => {
    const f = e.target instanceof HTMLInputElement && e.target.type === "file" && e.target.files[0];
    if (!f || !/^image\//.test(f.type)) return;
    let head = "";
    try { head = [...new Uint8Array(await f.slice(0, 12).arrayBuffer())].map((x) => (x > 31 && x < 127 ? String.fromCharCode(x) : ".")).join(""); } catch (x) { head = "読めない(" + x.name + ")"; }
    const u = URL.createObjectURL(f), i = new Image();
    i.onload = () => URL.revokeObjectURL(u);
    i.onerror = () => { URL.revokeObjectURL(u); tell("nffail", { step: "写真を開く", status: -1, message: `形式 ${f.type}、大きさ ${f.size}、先頭 ${head}` }); };
    i.src = u;
  }, true);
  let timer = 0;
  // 描かれる前に消す。印は属性で付ける(classだと、インスタが描き直したときに外れる)
  function promo(root) {
    if (GATE.test(location.pathname)) return;   // 本人確認では「アプリを開く」が要ることがある
    const w = D.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    for (let n = root.nodeType === 3 ? root : w.nextNode(); n; n = root.nodeType === 3 ? null : w.nextNode()) {
      if (n.data.length > 24 || !PROMO.test(n.data.trim())) continue;
      const t = n.data.trim(); let x = n.parentElement?.closest('a, button, [role="button"]'); if (!x || x.closest("[data-nf-gone]") || x.textContent.trim() !== t) continue;
      while (x.parentElement && x.parentElement !== D.body && x.parentElement.textContent.replace(/閉じる|Close/g, "").trim() === t) x = x.parentElement;
      x.setAttribute("data-nf-gone", "");
    }
  }
  // アカウントのハイライトの列: 画面の端から端まで流れるようにする
  function rows() {
    for (const e of D.querySelectorAll('main [role="menu"] [role="presentation"]:not(.nf-row)')) {
      const r = e.getBoundingClientRect(); if (r.left < 4 || r.left > 24 || r.height > 200 || e.scrollWidth <= e.clientWidth || !/auto|scroll/.test(getComputedStyle(e).overflowX)) continue;
      e.style.setProperty("--nfe", `${Math.round(r.left)}px`); e.style.setProperty("--nfr", `${Math.max(0, Math.round(innerWidth - r.right))}px`); e.classList.add("nf-row"); spread(e);
    }
  }
  // Web版は、送るたびに見える分だけを作り直すので引っかかる。手が空いているあいだに少しずつ全部並べておき、
  // そのあとはiPhone本来のスクロールだけで動かす(並べる範囲を決める、画面が元々持つ関数を使う)
  let busy = 0;
  function lister(e) {
    const k = Object.keys(e).find((k) => k.startsWith("__reactFiber")); let f = k && e[k];
    for (let i = 0; f && i < 14; i++, f = f.return) { const p = f.memoizedProps; if (typeof p?.onVisibilityChange === "function" && p.itemCount > 0 && p.itemWidth) return p; }
    return null;
  }
  function spread(e) {
    let end = 8;
    e.addEventListener("scroll", (x) => { if (lister(e)) x.stopImmediatePropagation(); busy = performance.now(); }, { capture: true, passive: true });
    for (const n of ["touchstart", "touchmove", "touchend"]) e.addEventListener(n, (x) => { x.stopPropagation(); busy = performance.now(); }, { capture: true, passive: true });
    const more = () => {
      if (!e.isConnected) return; const p = lister(e); if (!p) return;
      const need = Math.min(p.itemCount, (e.scrollLeft + e.clientWidth * 2) / p.itemWidth), goal = Math.min(p.itemCount, Math.max(100, Math.ceil(need) + 60));   // 多い人は、近づいた分だけ足す
      if (end >= goal || (performance.now() - busy < 180 && end > need)) { setTimeout(more, end >= goal ? 400 : 120); return; }   // 指で動かしているあいだは、足りないときだけ
      end = Math.min(goal, end + 6); p.onVisibilityChange({ startPct: 0, endPct: end }); setTimeout(more, 90);
    };
    setTimeout(more, 500);
  }
  // リールのコメント: 本家のように、動画を上に小さく残して、その下に一覧を出す。下へ払うか、動画を押すと閉じる
  let cs = null;
  const TOP = 300, UP = 52;
  const finish = () => { const c = cs; if (!c) return; cs = null; for (const t of [0, 350, 800]) setTimeout(() => { if (!cs && c.film?.isConnected) settle(c); }, t); for (const e of [c.back, c.box]) e.classList.remove("nf-cback", "nf-csheet", "nf-cdrag"); c.film?.classList.remove("nf-cfilm", "nf-cdrag", "nf-chide"); };
  function shut() {   // 画面が元々持つ「閉じる」を使う
    const c = cs; if (!c || c.end) return; c.end = true; pose(c.full - c.top, false); c.film?.classList.remove("nf-cfilm", "nf-chide");
    const k = Object.keys(c.back).find((k) => k.startsWith("__reactProps")), p = k && c.back[k];
    setTimeout(() => {
      const ev = (type) => ({ type, target: c.back, currentTarget: c.back, button: 0, key: "Escape", touches: [], changedTouches: [], preventDefault() {}, stopPropagation() {}, persist() {}, nativeEvent: new Event(type) });
      for (const [n, t] of [["onMouseDown", "mousedown"], ["onKeyDown", "keydown"]]) if (c.back.isConnected) try { p?.[n]?.(ev(t)); } catch {}
      setTimeout(() => { if (cs === c && c.back.isConnected) { c.end = false; pose(0, false); c.film?.classList.add("nf-cfilm"); } }, 900);   // 閉じられなかったら元に戻す
    }, 180);
  }
  function pose(y, drag) {
    const c = cs; c.y = y; for (const e of [c.box, c.film]) e?.classList.toggle("nf-cdrag", drag);
    c.box.style.setProperty("--nfd", `${y}px`); if (!c.film) return;
    const room = Math.max(40, c.top - c.off - UP - 10), t = Math.min(1, y / (c.full - c.top)), s = room / c.full; c.film.style.setProperty("--nfs", (s + (1 - s) * t).toFixed(4)); c.film.style.setProperty("--nfy", `${((UP + c.off) * (1 - t)).toFixed(1)}px`);
  }
  function fitSheet() {   // 文字を打つときは、キーボードの上に収める
    const c = cs; if (!c) return; const v = window.visualViewport, h = v?.height || innerHeight, keys = h < c.full - 120;
    c.off = v?.offsetTop || 0; c.top = c.off + (keys ? 60 : TOP); c.film?.classList.toggle("nf-chide", keys); c.box.style.setProperty("--nft", `${c.top}px`); c.box.style.setProperty("--nfh", `${Math.round((v?.offsetTop || 0) + h - c.top)}px`); c.box.style.setProperty("--nfpad", keys ? "0px" : "22px"); if (!keys) settle(c); pose(0, false);
  }
  // キーボードで高さが変わっても、後ろの動画は並べ直させない。閉じたら、元の位置にぴったり戻す
  addEventListener("resize", (e) => { if (cs) e.stopImmediatePropagation(); }, true);
  const settle = (c) => { if (scrollY) scrollTo(0, 0); const t = c.film?.closest(".nf-snap > div")?.getBoundingClientRect().top; if (c.snap && t && Math.abs(t) > 1 && Math.abs(t) < c.full / 2) c.snap.scrollTop += t; };
  window.visualViewport?.addEventListener("resize", fitSheet); window.visualViewport?.addEventListener("scroll", fitSheet);
  function sheet() {
    if (cs) { if (!cs.back.isConnected) finish(); return; }
    if (!location.pathname.startsWith("/reel")) return;
    for (const h of D.querySelectorAll('[role="heading"]')) {
      if (!/^(コメント|Comments)$/.test(h.textContent.trim())) continue;
      let back = h; while (back && back !== D.body && !(back.getAttribute("role") === "presentation" && getComputedStyle(back).position === "fixed")) back = back.parentElement;
      const box = back !== D.body && back?.firstElementChild, main = box?.children[1], roll = main?.children[1]; if (!roll) continue;
      // 今見えている1本。並べる位置(transform)を持つ外側はそのまま、その中身だけを縮める
      let film = [...D.querySelectorAll(".nf-snap video")].find((e) => { const r = e.getBoundingClientRect(); return r.top < innerHeight / 2 && r.bottom > innerHeight / 2; });
      while (film?.parentElement && film.parentElement.getBoundingClientRect().height < innerHeight * 1.2 && !film.parentElement.matches(".nf-snap > div, .nf-snap")) film = film.parentElement;
      cs = { back, box, film, top: TOP, off: 0, y: 0, full: innerHeight, snap: D.querySelector(".nf-snap") }; back.classList.add("nf-cback"); box.classList.add("nf-csheet"); film?.classList.add("nf-cfilm"); main.classList.add("nf-cmain"); roll.classList.add("nf-croll");
      const base = () => { const n = parseFloat((box.style.transform.match(/translateY\(([-\d.]+)px/) || [])[1]); if (n >= 0 && n < innerHeight * 0.7) box.style.setProperty("--nfb", `${n}px`); }; base(); new MutationObserver(base).observe(box, { attributes: true, attributeFilter: ["style"] });
      fitSheet(); grip(cs); return;
    }
  }
  function grip(c) {
    let a = null;
    const list = () => [...c.box.querySelectorAll(".nf-croll *")].find((e) => /auto|scroll/.test(getComputedStyle(e).overflowY) && e.scrollHeight > e.clientHeight);
    c.box.addEventListener("touchstart", (e) => { const t = e.touches[0], l = list(); e.stopPropagation(); a = cs === c && e.touches.length === 1 ? { x: t.clientX, y: t.clientY, l, head: t.clientY < c.top + 72, on: null, last: t.clientY, at: e.timeStamp, v: 0 } : null; }, { capture: true, passive: true });
    c.box.addEventListener("touchmove", (e) => {
      e.stopPropagation(); if (!a || c.end) return; const t = e.touches[0], dy = t.clientY - a.y, dx = t.clientX - a.x;
      if (a.on === null && Math.hypot(dx, dy) > 6) { a.on = dy > Math.abs(dx) && (a.head || !a.l || a.l.scrollTop <= 0); a.y = t.clientY; if (a.on) D.activeElement?.blur?.(); }
      if (!a.on) return; if (e.cancelable) e.preventDefault();
      const dt = e.timeStamp - a.at; if (dt > 0) a.v = a.v * 0.4 + ((t.clientY - a.last) / dt) * 0.6; a.last = t.clientY; a.at = e.timeStamp; pose(Math.max(0, t.clientY - a.y), true);
    }, { capture: true, passive: false });
    for (const n of ["touchend", "touchcancel"]) c.box.addEventListener(n, (e) => { e.stopPropagation(); if (a?.on && !c.end) { if (n === "touchend" && (c.y > 120 || (a.v > 0.45 && c.y > 12))) shut(); else pose(0, false); } a = null; }, { capture: true, passive: true });
    c.back.addEventListener("click", (e) => { if (e.target === c.back && cs === c) { e.stopPropagation(); shut(); } }, true);
  }
  // チャット: Web版は開くと勝手に入力欄を選び、キーボードが出てページごと上へずれる。本家のように、自分で触るまでは出さない
  const inChat = () => /^\/direct\/t\//.test(location.pathname);
  let chatAt = "", touched = false;
  for (const n of ["touchstart", "pointerdown"]) addEventListener(n, () => { touched = true; }, { capture: true, passive: true });
  const focus0 = HTMLElement.prototype.focus;
  HTMLElement.prototype.focus = function () {
    if (inChat()) {
      if (chatAt !== location.pathname) { chatAt = location.pathname; touched = false; }
      if (!touched && this.matches?.('[role="textbox"], textarea, input, [contenteditable="true"]')) return;
    }
    return focus0.apply(this, arguments);
  };
  // カーソルを置くだけでも選ばれるので、選ばれた瞬間にも見る
  addEventListener("focusin", (e) => { if (!inChat()) return; if (chatAt !== location.pathname) { chatAt = location.pathname; touched = false; } if (!touched && e.target.matches?.('[role="textbox"], textarea, input, [contenteditable="true"]')) e.target.blur(); }, true);
  // 打つときは、上の段を残したまま、キーボードの上に収まる高さへ縮める
  let chatBox = null, chatFull = 0;
  function chat() {
    if (!inChat()) { if (chatBox) { chatBox.classList.remove("nf-chat"); chatBox = null; } chatAt = ""; return; }
    if (chatAt !== location.pathname) { chatAt = location.pathname; touched = false; }
    if (!chatBox?.isConnected) {
      let e = D.querySelector('[role="textbox"], textarea'); while (e && e !== D.body && getComputedStyle(e).position !== "fixed") e = e.parentElement; if (!e || e === D.body) return; chatBox = e;
    }
    const v = window.visualViewport; if (!v) return; chatFull = Math.max(chatFull, v.height); const keys = v.height < chatFull - 120;
    if (keys) chatBox.style.setProperty("--nfv", `${Math.round(v.height)}px`); chatBox.classList.toggle("nf-chat", keys); if (scrollY) scrollTo(0, 0);
  }
  window.visualViewport?.addEventListener("resize", chat); window.visualViewport?.addEventListener("scroll", chat);
  const tidy = () => {
    timer = 0; hideLate(); warm(); dress(); head(); dock(); rows(); bars(); chat();
    if (D.body) promo(D.body);
  };
  new MutationObserver((ms) => { for (const m of ms) if (m.type === "characterData") promo(m.target); else for (const n of m.addedNodes) if (n.nodeType === 1 ? n.localName !== "script" && n.localName !== "style" : n.nodeType === 3) promo(n); if (!nav?.isConnected) { head(); dock(); } if (location.pathname === "/") watchCrown(); sheet(); if (location.pathname.startsWith("/reel")) dressing ||= requestAnimationFrame(() => { dressing = 0; dress(); }); if (performance.now() - plusAt < 1200) menuLeft(); if (inbox() || (!D.querySelector(".nf-mine .nf-plus") && D.querySelector('a[href^="/accounts/settings"]'))) bars(); timer ||= setTimeout(tidy, 200); }).observe(D, { childList: true, subtree: true, characterData: true });
  // ホームかロゴを押したら、公式アプリのように一番上へ戻って読み直す(ホームにいるときだけ)
  addEventListener("click", (e) => {
    if (location.pathname !== "/" || !e.isTrusted || !e.target.closest?.('a[href="/"], svg[aria-label="Instagram"]')) return;
    const h = window.webkit?.messageHandlers?.nfhome; if (!h) return;
    e.preventDefault(); e.stopImmediatePropagation(); h.postMessage(0).catch(() => {});
  }, true);
  const css = () => D.documentElement?.append(Object.assign(D.createElement("style"), { textContent: ".nf-chat{height:var(--nfv)!important;min-height:0!important;bottom:auto!important;flex:none!important}#splash-screen{display:none!important}.nf-user a span{white-space:nowrap!important}.nf-own .nf-head,.nf-own .nf-head *{visibility:hidden!important}.nf-cback{background:transparent!important}.nf-csheet{height:var(--nfh)!important;translate:0 calc(var(--nft) - var(--nfb,182px) + var(--nfd,0px))!important;transition:transform .3s,translate .3s cubic-bezier(.2,.8,.2,1)!important;border-radius:16px 16px 0 0!important}.nf-csheet>.nf-cmain{height:calc(var(--nfh) - 28px)!important;box-sizing:border-box;padding-bottom:var(--nfpad)}.nf-croll{overflow:hidden!important;flex:1 1 0!important;min-height:0!important}.nf-croll>div,.nf-croll>div>div,.nf-croll>div>div>div{height:100%!important;min-height:0!important}.nf-croll>div>div>div{display:flex!important;flex-direction:column!important}.nf-croll>div>div>div>:first-child{flex:1 1 0!important;height:auto!important;min-height:0!important;overscroll-behavior:contain}.nf-snap>div>*{transition:transform .3s cubic-bezier(.2,.8,.2,1);transform-origin:50% 0}.nf-cfilm{border-radius:40px;overflow:hidden;transform:translateY(var(--nfy)) scale(var(--nfs))!important}.nf-chide{opacity:0!important}.nf-cfilm .nf-over{opacity:0!important}.nf-csheet.nf-cdrag,.nf-cfilm.nf-cdrag{transition:none!important}.nf-list{padding-bottom:92px!important}.nf-noback{display:none!important}.nf-mine{position:relative}.nf-plus{position:absolute;left:6px;top:50%;margin-top:-22px;width:44px;height:44px;display:grid;place-items:center;background:none;border:0;padding:0;color:inherit}.nf-gear{position:absolute!important;right:54px;top:50%;transform:translateY(-50%);height:24px!important;margin:0!important;z-index:1}.nf-title{position:absolute!important;left:44px!important;right:84px!important;width:auto!important;max-width:none!important;display:flex!important;justify-content:center!important}.nf-title span{white-space:nowrap!important}h1:focus,h2:focus,[tabindex=\"-1\"]:focus{outline:none!important}.nf-row{margin-inline:calc(-1*var(--nfe)) calc(-1*var(--nfr))!important;padding-inline:var(--nfe) 0!important;width:auto!important;max-width:none!important;overscroll-behavior-x:contain;scrollbar-width:none}.nf-gone,[data-nf-gone]{display:none!important}.nf-nav{visibility:hidden!important}.nf-head{position:relative}.nf-snap{scroll-snap-type:y mandatory;overflow-y:scroll!important;touch-action:pan-y!important;overscroll-behavior:contain}.nf-snap *{touch-action:pan-y!important}.nf-snap>div{content-visibility:auto;scroll-snap-align:start;scroll-snap-stop:always}.nf-shift{display:inline-block!important;transform:translateX(var(--nfx))!important}.nf-menu{translate:var(--nfm) 0!important;width:152px!important;max-width:none!important}[data-nf-make] .nf-menu{opacity:0!important}.nf-menu span{overflow:visible!important;text-overflow:clip!important}.nf-name:not(.nf-menu *){font-size:11px!important;letter-spacing:-.3px;overflow:visible!important;text-overflow:clip!important}.nf-snap{height:100vh!important;bottom:auto!important}.nf-disc{display:none!important}.nf-right{position:absolute!important;right:0!important;left:auto!important;bottom:121px!important;top:auto!important;width:64px!important;height:auto!important;margin:0!important;padding:0!important;gap:0!important;display:flex!important;flex-direction:column!important;align-items:center!important}.nf-act{height:72px!important;margin:0!important;padding:0!important;display:flex!important;flex-direction:column!important;align-items:center!important;justify-content:flex-start!important;flex:none!important}.nf-act svg{width:26px!important;height:26px!important;filter:drop-shadow(0 0 1px #0004)}.nf-count{translate:0 5px;font-weight:500!important;text-shadow:0 0 2px #0006}.nf-more{height:26px!important}.nf-more svg{background:url(\"data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 26 26' fill='none' stroke='white' stroke-width='2' stroke-linecap='round'%3E%3Cpath d='M3.5 9h19M3.5 17.5h12'/%3E%3C/svg%3E\")}.nf-more svg>*{display:none}.nf-left{position:absolute!important;left:16px!important;right:72px!important;width:auto!important;bottom:119px!important;top:auto!important;margin:0!important;padding:0!important}.nf-user{height:44px!important;display:flex!important;flex-direction:row!important;align-items:center!important;justify-content:flex-start!important}.nf-ava{zoom:1.125}.nf-fol{height:24px!important;min-height:0!important;padding:0 9px!important;border-radius:8px!important;font-size:12px!important}.nf-fw{font-size:0!important}.nf-fw::after{content:\"フォロー\";font-size:12px}.nf-prog{position:absolute;left:16px;right:16px;bottom:98px;height:2px;border-radius:1px;background:#ffffff40;overflow:hidden;pointer-events:none}.nf-prog>b{display:block;height:100%;background:#ffffffd9;transform-origin:0 0;transform:scaleX(0);transition:transform .28s linear}.nf-filter{position:absolute;right:50px;top:0;width:44px;height:44px;display:grid;place-items:center;background:none;border:0;padding:0;color:inherit}*{-webkit-touch-callout:none;-webkit-tap-highlight-color:transparent}body{-webkit-user-select:none;touch-action:manipulation}input,textarea,[contenteditable]{-webkit-user-select:text}.nf-reel-off{visibility:hidden!important;background:#000}" }));
  D.documentElement ? css() : D.addEventListener("readystatechange", css, { once: true });
}

#!/usr/bin/env python3
"""upstream/(拡張機能の原本)から、アプリに入れる軽い版 App/ext を作る。原本は書き換えない。"""
import hashlib, json, re, shutil, sys
from pathlib import Path
R = Path(__file__).resolve().parent.parent; U, O = R / 'upstream', R / 'App' / 'ext'
SITE = ['https://www.instagram.com/*', 'https://m.youtube.com/*', 'https://www.youtube.com/*', 'https://x.com/*']
CDN = ['https://*.cdninstagram.com/*', 'https://*.fbcdn.net/*', 'https://i.ytimg.com/*', 'https://pbs.twimg.com/*']
def sub(s, a, b):
    assert s.count(a) == 1, f'原本が変わっています: {a[:60]}'; return s.replace(a, b)
shutil.rmtree(O, ignore_errors=True); O.mkdir(parents=True)
for f in ['i18n.js', 'lexicon_words.js', 'lexicon.js', 'prompt.js', 'content.css', 'content.js', 'popup.js', 'LICENSE']: shutil.copy(U / f, O / f)
for d in ['_locales', 'icons', 'rules']: shutil.copytree(U / d, O / d)
m = json.loads((U / 'manifest.json').read_text('utf8'))
m['permissions'] = ['storage', 'declarativeNetRequest', 'nativeMessaging']; m['host_permissions'] = SITE + CDN
m['content_scripts'][0]['matches'] = SITE; m.pop('browser_specific_settings', None)
m['content_security_policy'] = {'extension_pages': "script-src 'self'; object-src 'self'"}
# scripts だけを書くと、アプリの中では日本語が文字化けして辞書の読み込みに失敗する。文字コードを書いたページから読む
m['background'] = {'page': 'background.html', 'persistent': False}
(O / 'background.html').write_text('<!doctype html><meta charset="utf-8">' + ''.join(f'<script src="{x}.js"></script>' for x in ['i18n', 'prompt', 'lexicon_words', 'lexicon', 'ocr', 'background']), 'utf8')
(O / 'manifest.json').write_text(json.dumps(m, ensure_ascii=False, indent=1), 'utf8')
bg = (U / 'background.js').read_text('utf8')
bg = sub(bg, 'if (reason === "install") chrome.tabs.create({ url: chrome.runtime.getURL("guide.html") });', '')
bg = sub(bg, '    out[i] = scores[j];\n    if (!batch[j].ocrFailed)', '    if (useOcr && (items[i].images || []).length && items[i].images.every((u) => ocrFull.has(u))) scores[j].sure = true; // どの絵も最後まで読めた(9で使う)\n    else if (useOcr && (items[i].images || []).some((u) => ocrSoon.has(u))) scores[j].soon = true; // 縦書きを読む用意を待っている\n    out[i] = scores[j];\n    if (!batch[j].ocrFailed && (!useOcr || !(items[i].images || []).length || scores[j].sure))') # 読み終わっていない絵の結果は覚えない(覚えると、あとで読み直しても同じ答えになる)
(O / 'background.js').write_text(bg, 'utf8')
src = (U / 'ocr.js').read_text('utf8'); keep = []
for n in ['cleanLine', 'looksLikeText', 'strongNegative']:
    g = re.search(rf'^(?:function {n}\(.*?^}}|const {n} = .*?;)$', src, re.M | re.S); assert g, n; keep.append(g.group(0))
(O / 'ocr.js').write_text((R / 'tools' / 'ocr.js').read_text('utf8') + '\n'.join(keep) + '\n', 'utf8')
# 設定画面: このアプリで使わない判定方式(外部AI)は隠し、iPhoneの幅に合わせる
css = '#provider,#builtinBox,#claudeBox,label[for=provider],.guide,h1{display:none!important}body{width:auto!important;padding:24px 20px!important;font-size:16px!important}select{font-size:16px!important}input[type=checkbox]{width:22px;height:22px}</style>'
p = sub((U / 'popup.html').read_text('utf8'), '</style>', css)
(O / 'popup.html').write_text(sub(p, '<meta charset="utf-8" />', '<meta charset="utf-8" /><meta name="viewport" content="width=device-width,initial-scale=1">'), 'utf8')
# ---- 軽くする手直し ----
c = (O / 'content.js').read_text('utf8')
# 1. 変わっていない投稿は調べ直さない。中身・画像・動画が変わった投稿だけ印を消す。念のため古くなった分も少しずつ見直す
c = sub(c, '  const InstagramAdapter = {', '''  const igSeen = new WeakMap(); // 投稿 → 最後に調べた時刻
  function igTouch(n) { for (let a = n && (n.nodeType === 1 ? n : n.parentElement)?.closest("article"); a; a = a.parentElement?.closest("article")) igSeen.delete(a); }
  for (const type of ["load", "loadeddata"]) document.addEventListener(type, (e) => { if (e.target.closest?.("article")) { igTouch(e.target); scheduleScan(); } }, true);
  let igBudget = 0;
  function igFresh(el) {
    const t = igSeen.get(el), now = performance.now();
    if (t && el.dataset.nfState && (now - t < 1500 || igBudget-- <= 0)) return true;
    igSeen.set(el, now);
    return false;
  }
  const InstagramAdapter = {''')
c = sub(c, '''        if (el.parentElement && el.parentElement.closest("article")) continue;
        if (igIsContainer(el)) {''', '''        if (el.parentElement && el.parentElement.closest("article")) continue;
        if (igFresh(el)) continue;
        if (igIsContainer(el)) {
          igSeen.delete(el);''')
c = sub(c, '      const out = [];\n      // フィードの投稿\n', '      const out = [], boxes = new Map(); // 同じ投稿を何度も数えない\n      igBudget = 3;\n      // フィードの投稿\n')
c = sub(c, 'if (art && !igIsContainer(art)) continue; // 投稿の中のリンク（日時など）は除く', 'if (art && !boxes.has(art)) boxes.set(art, igIsContainer(art));\n        if (art && !boxes.get(art)) continue; // 投稿の中のリンク（日時など）は除く')
c = sub(c, '          video._nfIdle = null;\n', '          video._nfIdle = null;\n          igTouch(video);\n')
c = sub(c, '    let urgent = false;\n    if (scansThisFrame', '    for (const r of records) igTouch(r.target);\n    let urgent = false;\n    if (scansThisFrame')
# 2. 辞書の準備は、投稿が出る前に済ませておく
c = sub(c, '  function localKeywordResult(item) {', '  setTimeout(() => { if (typeof scoreByLexicon === "function") for (const t of ["準備のための文です", "you are"]) scoreByLexicon(t, "strict", { illness: true, gambling: true, religion: true }, {}); }, 0);\n  function localKeywordResult(item) {')
c = sub(c, 'const OCR_PARALLEL = 1;', 'const OCR_PARALLEL = 3;')   # 本体の文字認識は速いので、3枚ずつ読む
# 4. 先に読んで問題なしとわかった絵は、ぼかさず、読み直さない
c = sub(c, 'item.images && item.images.length > 0;', '''item.images && item.images.length > 0 && !allClean(item.images);
  const nfClean = new Set(), allClean = (urls) => urls.every((u) => nfClean.has(u.split("?")[0].split("/").pop()));
  window.addEventListener("nf-clean", (e) => {
    nfClean.add(String(e.detail)); if (nfClean.size > 1000) nfClean.delete(nfClean.values().next().value);
    for (const el of [...heldEls]) {
      if (!el._nfEntry?.images?.length || !allClean(el._nfEntry.images)) continue;
      for (let i = ocrQueue.length - 1; i >= 0; i--) if (ocrQueue[i].els.includes(el)) ocrQueue.splice(i, 1);
      releaseOcrMedia(el);
    }
  });''')
# 5. 裏の画面では、読み取りは1枚ずつ。待っているあいだ、ぼかしは外さない(表に出たら数え直す)
c = sub(c, 'if (ocrActive >= OCR_PARALLEL || !ocrQueue.length) return;', 'if (ocrActive >= (document.hidden ? 1 : OCR_PARALLEL) || !ocrQueue.length) return;')
c = sub(c, 'while (ocrActive < OCR_PARALLEL && near.length) {', 'while (ocrActive < (document.hidden ? 1 : OCR_PARALLEL) && near.length) {')
c = sub(c, '    el._nfHoldTimer = null;\n    const now = performance.now();\n', '    el._nfHoldTimer = null;\n    if (document.hidden && el.isConnected) { el._nfHoldTimer = setTimeout(() => holdTimeUp(el), 3000); return; }\n    const now = performance.now();\n')
c = sub(c, '  async function ocrOneJob(job) {', '''  document.addEventListener("visibilitychange", () => {
    if (document.hidden) return;
    const now = performance.now(); for (const j of ocrRunning.keys()) ocrRunning.set(j, now); for (const el of heldEls) if (el._nfSeenAt > 0) el._nfSeenAt = now;
    runOcrQueue();
  });
  async function ocrOneJob(job) {''')
# 6. YouTube: 変わっていない動画は調べ直さない(一覧が長くなるほど重くなるため)。読み取り待ちのぼかしは、絵の番号で相手を探し、大きさを測らない
c = sub(c, '  function igTouch(n) {', '  const ytUp = (n) => { for (let a = n && (n.nodeType === 1 ? n : n.parentElement)?.closest(YT_VIDEO_SEL); a; a = a.parentElement?.closest(YT_VIDEO_SEL)) igSeen.delete(a); };\n  function igTouch(n) { if (adapter === YouTubeAdapter) return ytUp(n);')
c = sub(c, '        if (el.parentElement && el.parentElement.closest(YT_VIDEO_SEL)) continue; // 一番外側だけ\n', '        if (igSeen.has(el) && igFresh(el)) continue;\n        if (el.parentElement && el.parentElement.closest(YT_VIDEO_SEL)) continue; // 一番外側だけ\n        igFresh(el);\n')
c = sub(c, '      const out = [];\n      for (const el of document.querySelectorAll(YT_VIDEO_SEL)) {', '      const out = []; igBudget = 3;\n      for (const el of document.querySelectorAll(YT_VIDEO_SEL)) {')
c = sub(c, '    const big = [];\n    for (const m of el.querySelectorAll("img, video")) {', '    const big = [];\n    if (adapter === YouTubeAdapter) {\n      const ids = urls.map((u) => (u.match(/\\/vi\\/([\\w-]{11})\\//) || [])[1]).filter(Boolean), hit = [...el.querySelectorAll("img")].filter((m) => ids.some((i) => (m.currentSrc || m.src).includes(i)));\n      if (hit.length) return hit;\n    }\n    for (const m of el.querySelectorAll("img, video")) {')
# 6a. YouTube: サムネを何種類か試している動画では、画面に出ているのが別の絵(…_custom_1.jpg など)のことがある。出ているほうを読む
c = sub(c, '        const images = id ? [`https://i.ytimg.com/vi/${id}/mqdefault.jpg`] : [];\n        const sig = `${id}|${title}`;', '        const own = id && [...el.querySelectorAll("img")].map((m) => m.currentSrc || m.src || "").find((u) => u.startsWith("https://i.ytimg.com/") && u.includes(`/${id}/`) && /_custom_\\d/.test(u));\n        const images = id ? [own || `https://i.ytimg.com/vi/${id}/mqdefault.jpg`] : [];\n        const sig = `${id}|${title}|${own ? own.split("?")[0] : ""}`;')
# 6b. YouTube: 新しい動画がまとめて届いたとき、1回の描画で判定するのは6ミリ秒まで。残りは透明のまま次の描画で続ける
c = sub(c, '    sweepStale();\n    for (const entry of adapter.collect()) {\n      const { el } = entry;\n', '    sweepStale();\n    let began = 0, fresh = 0;\n    for (const entry of adapter.collect()) {\n      const { el } = entry;\n      began ||= performance.now(); // 集め終わってから数える。毎回、少なくとも2件は進める\n      if (adapter === YouTubeAdapter && !el.dataset.nfState && ++fresh > 2 && performance.now() - began > 6) { scanQueued = true; continue; }\n')
# 6c. X: 1か所変わるたびに全部の投稿を調べ直していた(1コマに最大6回)。変わった投稿だけを調べる。いいねの数などの動きは数えない
c = sub(c, '  function igTouch(n) { if (adapter === YouTubeAdapter) return ytUp(n);', '  function igTouch(n) { if (adapter === YouTubeAdapter) return ytUp(n); if (adapter === XAdapter && n && (n.nodeType === 1 ? n : n.parentElement)?.closest(\'article [role="group"]\')) return;')
c = sub(c, '      const out = [];\n      for (const el of document.querySelectorAll(X_POST_SEL)) {\n        try {\n', '      const out = []; igBudget = 1;\n      for (const el of document.querySelectorAll(X_POST_SEL)) {\n        try {\n        if (igFresh(el)) continue;\n')
# 初めて見る投稿がまとめて届いたら、判定は1コマに6ミリ秒まで。前に判定した投稿(作り直されただけのもの)は待たせない。待たせると点滅する
c = sub(c, '      if (adapter === YouTubeAdapter && !el.dataset.nfState && ++fresh > 2 && performance.now() - began > 6) { scanQueued = true; continue; }\n', '      if ((adapter === YouTubeAdapter || (adapter === XAdapter && !cache.has(`${entry.kind}|${entry.question}|${entry.images.map(imgKey).join(",")}|${entry.text}`))) && !el.dataset.nfState && ++fresh > 2 && performance.now() - began > 6) { scanQueued = true; continue; }\n')
# 6d. 「さらに表示」「続きを読む」を自分で押した投稿は、開いた続きに悪い言葉があっても、もう消さない(2026-12-29の「さらに表示を押したら投稿消えるのは無しにして」)。読むと決めたのは本人で、読んでいる途中で消えるほうが困る。
# 一覧の行は作り直されるので、投稿の番号で覚える。番号が無いもの(コメントなど)は、文の出だしで覚える。押して開いた投稿の画面でも、その投稿は消さない。ページを閉じると忘れる
c = sub(c, '  function scan() {\n    if (!settings.enabled) return;\n', r'''  const MORE = /^(…|\.\.\.)?\s*(さらに表示|続きを読む|もっと見る|もっと読む|全文を表示|(show|read|see|view) more|more)$/i, TAIL = /\s*(…|\.\.\.)?\s*(さらに表示|続きを読む|もっと見る|もっと読む|全文を表示|(show|read|see|view) more|more)?\s*$/i;
  const openIds = new Set(), openTexts = new Set(), seenIds = new Set();   // openIds・openTexts: 「さらに表示」を押した投稿 seenIds: 見えているときに触れた投稿(その投稿の画面を開いたときだけ使う)
  const idIn = (s) => (/\/(?:status|p|reel)\/([\w-]+)/.exec(s || "") || [])[1];
  const idOf = (el) => idIn(el.closest("[data-href]")?.dataset.href) || idIn([...el.querySelectorAll('a[href*="/status/"], a[href*="/p/"], a[href*="/reel/"]')].find((a) => a.querySelector("time"))?.getAttribute("href")) || idIn(location.pathname);
  function wasOpened(el, entry) {
    if (!openIds.size && !openTexts.size && !seenIds.size) return false; const id = idOf(el);
    if (id && (openIds.has(id) || (seenIds.has(id) && idIn(location.pathname) === id))) return true;
    for (const t of openTexts) if (entry.text.startsWith(t)) return true; return false;
  }
  window.addEventListener("click", (e) => {
    const t = e.target; if (!e.isTrusted || !(t instanceof Element)) return; let b = t, hit = null;
    for (let i = 0; b && i < 4 && !hit; i++, b = b.parentElement) { const s = b.textContent.trim(); if (s.length > 16) break; if (MORE.test(s) || b.matches('[data-testid="tweet-text-show-more-link"]')) hit = b; }
    const JUDGED = '[data-nf-state]:not([data-nf-state="skip"])'; let el = t.closest(JUDGED); for (let p = el; (p = p?.parentElement?.closest(JUDGED)); ) el = p;
    if (!el && hit && adapter === YouTubeAdapter) for (let p = hit, i = 0; p && i < 5 && !el; i++, p = p.parentElement) { const a = p.querySelectorAll(JUDGED); if (a.length === 1) el = a[0]; else if (a.length) break; }   // コメントの「続きを読む」は、文の外にある
    if (!el || !/^(ok|revealed|slow)$/.test(el.dataset.nfState)) return; const id = idOf(el); if (id) seenIds.add(id); if (!hit) return;
    if (id) openIds.add(id); else { const s = (el._nfEntry?.text || "").replace(TAIL, ""); if (s.length > 7) openTexts.add(s); } el.dataset.nfState = "revealed";
  }, true);

  function scan() {
    if (!settings.enabled) return;
''')
c = sub(c, '      if (!entry.ad && el.dataset.nfState === "flagged" && keepFlagged(el, entry)) continue;\n', '      if (!entry.ad && wasOpened(el, entry)) { if (el._nfCard) unflag(el); el._nfSig = entry.sig; el._nfEntry = entry; el.dataset.nfState = "revealed"; continue; }\n      if (!entry.ad && el.dataset.nfState === "flagged" && keepFlagged(el, entry)) continue;\n')
# 7. 見た目の決まり(CSS)はサイトごとに分け、そのサイトで使うものだけにする。原本は全サイト分が1つで、YouTubeの全部品に毎回当てるため重い
full = (U / 'content.css').read_text('utf8')
def cut(a, b): i = full.index(a); return full[i:full.index(b, i)]
base = cut('.nf-blurred {', '/* ===== YouTubeのショート棚')
# 読み終わるまでの絵は、ぼかさずに灰色の下地にして、済んだらすっと出す。ふつうのアプリで絵が届くのを待っているときと同じ見た目。ぼかしは1枚ごとに計算が重く、「何かを隠している」感じにもなる
# (絵そのものは枠の外へずらすだけなので、中身は一瞬も見えない)
base = sub(base, '.nf-ocr-wait {\n  filter: blur(18px) !important;\n  transition: none !important;\n}', '.nf-ocr-wait {\n  object-position: 200vw 0 !important;\n  background: rgba(128, 128, 128, .16) !important;\n  transition: none !important;\n  animation: none !important;\n}\n.nf-ocr-wait > *, video.nf-ocr-wait { opacity: 0 !important; }\n.nf-ocr-in { animation: nf-in .22s ease-out; }\n@keyframes nf-in { from { opacity: .2; } }')
hide = '{opacity:0!important;pointer-events:none!important}'
V = ['ytm-rich-item-renderer', 'ytm-video-with-context-renderer', 'ytm-compact-video-renderer', 'ytm-media-item', 'yt-lockup-view-model', 'ytm-shorts-lockup-view-model', 'ytm-shorts-lockup-view-model-v2']; K = f':is({",".join(V)})'
for v in V: assert f'"{v}"' in c, v
H = 'html[data-nf-active] '; ADS = 'html:not([data-nf-ads="show"]) '
yt = base + H + K + ':is(:not([data-nf-state]),[data-nf-state="pending"])' + hide \
   + '\n' + H + '[data-nf-state]:not([data-nf-state="pending"]) ' + K + '{opacity:1!important;pointer-events:auto!important}\n' \
   + H + ':is(.YtmCommentRendererText,.ytCommentsEntryPointTeaserViewModelTeaser):is(:not([data-nf-state]),[data-nf-state="pending"])' + hide + '\n' \
   + 'html[data-nf-yt-shelves="hide"] :is(ytm-reel-shelf-renderer,ytm-rich-section-renderer:has(ytm-shorts-lockup-view-model,ytm-shorts-lockup-view-model-v2),grid-shelf-view-model:has(ytm-shorts-lockup-view-model,ytm-shorts-lockup-view-model-v2)){display:none!important}\n' \
   + ADS + ':is(ad-slot-renderer,ytm-promoted-sparkles-web-renderer,ytm-promoted-video-renderer,ytm-companion-slot,ytm-companion-ad-renderer,ytm-rich-item-renderer:has(ad-slot-renderer)){display:none!important}\n' \
   + cut('html:not([data-nf-ads="show"]) .html5-video-player.ad-showing::after', '/* Quora')
P = ':is(:not([data-nf-state]),[data-nf-state="pending"])'
ig = base + H + 'article:not(article *)' + P + ',' + H + ':is(a[href*="/p/"],a[href*="/reel/"]):not(article *)' + P + hide + '\n'
xx = base + H + 'article:not(article *)' + P + ',' + H + 'article[data-testid="tweet"]' + P + hide + '\n'
# 消した行(li)の高さ。Xの一覧には作り方が2つあり、どちらになるかはXが人ごとに決める(2026-12-30に公開ページのプログラムで確かめた。まねは test/xlist.py):
#   a. ul に data-virtualized が付くほう: 高さ0も受け付ける。送っているあいだは数件先までしか用意せず、高さ0の行は数えずに飛ばすが、1pxでもあると1件と数える。
#      1pxだと、消した投稿が続く所で用意が足りなくなり、次の投稿が画面に入ってから作られて下が空く(2026-12-29の「Xスクロールするとカクカクする」)。だから0にする
#   b. 前からあるほう: 中身があるのに高さ0の行は、測っても無かったことにする。0にすると、もとの高さのまま場所が空く(2026-12-30の「この空白はなんなん」。a だけを確かめて、どちらも0にしたため)。だから見えない1pxの線のままにする
# data-nf-line は、それでも場所が詰まらなかったときに、測り直してもらうための高さ(下の fillGaps)
xx += '.nf-park{object-position:200vw 0!important;background:rgba(128,128,128,.16)!important}.nf-park>*,video.nf-park{opacity:0!important}\n'
xx += 'ul[data-virtualized]>li.nf-thin{height:0!important;max-height:0!important}\n' + ''.join(f'ul>li.nf-thin[data-nf-line="{n}"]{{height:{n}px!important;max-height:{n}px!important}}\n' for n in (1, 2, 3))
# 判定が済んだ投稿は、ぱっと出さずに、すっと浮かび上がらせる(作り直されただけの投稿は、動かずにそのまま出る)。
# 送っている最中に出す投稿(data-nf-now)は、そのまま出す。すっと出すあいだ、1件ごとに別の絵として重ねることになり、送るのと重なるとコマが落ちる
FADE = ':not([data-nf-now]){transition:opacity .18s ease-out}'
yt += '\n' + H + K + '[data-nf-state="ok"]' + FADE + '\n'; ig += H + 'article[data-nf-state="ok"]' + FADE + '\n'; xx += H + 'article[data-nf-state="ok"]' + FADE + '\n'
c = sub(c, '    el.dataset.nfScore = String(result.score);\n    el.dataset.nfReason = result.reason || "";\n    stats.checked++;\n', '    el.dataset.nfScore = String(result.score);\n    el.dataset.nfReason = result.reason || "";\n    if (performance.now() - lastScrollAt < 300) el.dataset.nfNow = "1"; else delete el.dataset.nfNow;\n    stats.checked++;\n')
# YouTubeの和訳(App/words.js): 画面の字が訳に替わっていても、元の文で判定する。訳で判定し直すと、出ていた動画やコメントが、訳したとたんに消えることがある
c = sub(c, '  // 要素の文字（この拡張が入れた警告バナーの文字は除く）\n', """  const nfRaw = (n, t) => { const e = n && (n.matches("[data-nf-out]") ? n : n.querySelector("[data-nf-out]")); return e && normalize(e.textContent) === e.dataset.nfOut ? e.dataset.nfRaw : t; };
  // 要素の文字（この拡張が入れた警告バナーの文字は除く）
""")
c = sub(c, 'const title = normalize((t && (t.getAttribute("title") || t.textContent)) || "");', 'const title = nfRaw(t, normalize((t && (t.getAttribute("title") || t.textContent)) || ""));')
c = sub(c, '        const text = textOf(el);\n        if (text.length < 2) {', '        const text = nfRaw(el, textOf(el));\n        if (text.length < 2) {')
c = sub(c, 'return normalize(h ? h.textContent : document.title', 'return h ? nfRaw(h, normalize(h.textContent)) : normalize(document.title')
# X: 絵の文字を読んだ返事は、送っている最中にも届く。そのまま消すと、見えていた投稿が目の前で消え、画面より上の投稿なら、一覧がその高さだけ飛ぶ(2026-12-30の「Xがスクロール中に途中で消えたりする」。まねは test/xgone.py)。
# だから、いちど元の高さで並んだ投稿(wide)は、次のどちらかになるまで消さずに、絵だけを隠しておく(park)。
#   ・画面より下へ出た(消しても、見えている所は動かない) ・指も一覧も止まっていて、投稿の頭が画面の中にある(今までどおり、その場で詰める)
# 画面より上にあるあいだは、止まっていても消さない。前からある作り(b)は、上へ送ったあとだと、上の高さが変わっても位置を直してくれず、一覧が飛ぶ
c = sub(c, '    if (result.score >= thresholdOf(settings.level)) flag(el, result.score, result.reason);\n    else el.dataset.nfState = "ok";\n  }\n', '''    if (result.score >= thresholdOf(settings.level)) { if (!park(el)) flag(el, result.score, result.reason); }
    else { el.dataset.nfState = "ok"; if (thinIds.size) keepRow(el); }
  }

  // 消した投稿の番号を、ページの側(App/sites.js)にも教えておく。行が作り直されたとき、Xが高さを測る前に、つぶした高さにするため
  const thinIds = new Set(), tellThin = (id, on) => { if (on) { thinIds.delete(id); thinIds.add(id); if (thinIds.size > 800) tellThin(thinIds.values().next().value, false); } else thinIds.delete(id); window.dispatchEvent(new CustomEvent("nf-thin", { detail: (on ? "+" : "-") + id })); };
  const rowId = (el) => idIn(el.closest("[data-href]")?.dataset.href) || idIn(el.querySelector('a[href*="/status/"]')?.getAttribute("href"));   // App/sites.js の thinRow と、同じ見つけ方にする
  function keepRow(el) { const id = rowId(el); if (id && thinIds.has(id)) tellThin(id, false); const r = el.closest("li.nf-thin"); if (r && !cardOwners(r).length) r.classList.remove("nf-thin"); }
  window.addEventListener("nf-rule", () => thinIds.clear());
  const wide = new Set(), parked = new Set(); let fingers = 0, parkTimer = 0;
  if (adapter === XAdapter) for (const n of ["touchstart", "touchend", "touchcancel"]) window.addEventListener(n, (e) => { fingers = e.touches.length; }, { passive: true, capture: true });
  const mayGo = (el) => { const r = el.getBoundingClientRect(); return r.top >= (window.innerHeight || 800) || (r.top >= 0 && !fingers && performance.now() - lastScrollAt > 600); };
  const cover = (el) => { for (const m of holdTargets(el, el._nfEntry || {})) m.classList.add("nf-park"); };
  function unpark(el) { if (!parked.delete(el)) return; for (const m of el.querySelectorAll(".nf-park")) m.classList.remove("nf-park"); }
  function park(el) {
    if (adapter !== XAdapter || settings.action !== "remove" || !wide.has(el._nfSig)) return false;
    if (mayGo(el)) { wide.delete(el._nfSig); unpark(el); return false; }
    el.dataset.nfState = "ok"; cover(el); parked.add(el); parkTimer ||= setTimeout(parkCheck, 200); return true;
  }
  function parkCheck() {
    parkTimer = 0;
    for (const el of [...parked]) {
      if (!el.isConnected || el.dataset.nfState !== "ok" || !settings.enabled) { unpark(el); continue; }   // 行が作り直されたときは、覚えた点(cache)から、また同じ所を通る
      if (mayGo(el)) { wide.delete(el._nfSig); unpark(el); flag(el, Number(el.dataset.nfScore), el.dataset.nfReason); } else cover(el);
    }
    if (parked.size) parkTimer ||= setTimeout(parkCheck, 200);
  }
''')
c = sub(c, '    cache.set(key, result);\n    for (const el of alive) {\n', '    cache.set(key, result);\n    if (adapter === XAdapter && result.score >= thresholdOf(settings.level)) for (const el of alive) if (el._nfSig && !el._nfCard) { wide.add(el._nfSig); if (wide.size > 500) wide.delete(wide.values().next().value); }   // 行が外れていても覚える。上へ戻って作り直されたときに、高さが急に変わらないように\n    for (const el of alive) {\n')
c = sub(c, '    el._nfCard = card;\n', '    el._nfCard = card; if (adapter === XAdapter && card.localName === "li") { const id = rowId(el); if (id) tellThin(id, true); }\n')
c = sub(c, '      if (!entry.ad && wasOpened(el, entry)) { if (el._nfCard) unflag(el);', '      if (!entry.ad && wasOpened(el, entry)) { if (el._nfCard) unflag(el); if (thinIds.size) keepRow(el);')
c = sub(c, '    unflag(el);\n    releaseOcrMedia(el);\n', '    unflag(el); unpark(el);\n    releaseOcrMedia(el);\n')
c = sub(c, '    for (const m of el.querySelectorAll("." + HOLD_CLASS)) m.classList.remove(HOLD_CLASS);\n  }\n\n  // 使い回された', '    const slow = performance.now() - lastScrollAt >= 300; for (const m of el.querySelectorAll("." + HOLD_CLASS)) { m.classList.remove(HOLD_CLASS); if (slow) m.classList.add("nf-ocr-in"); }\n  }\n\n  // 使い回された')
# 新しいXの1行は li。中の投稿が1件なら、その行ごと消す(1つずつ外側へたどると、行がまだ1つしか無いときに、一覧ごと消してしまう)
c = sub(c, "      const legacy = el.closest('[data-testid=\"cellInnerDiv\"]');\n      if (legacy) return legacy;\n", "      const legacy = el.closest('[data-testid=\"cellInnerDiv\"]');\n      if (legacy) return legacy;\n      const row = el.closest('ul > li');\n      if (row && [...row.querySelectorAll('article')].filter((a) => !a.parentElement.closest('article')).length === 1) return row;\n")
# 消した行の場所が詰まったかを、少しあとに確かめる(X)。次の行が上がってきていなければ、行の高さを1pxだけ変えて、測り直してもらう(3回まで)。
# Xの一覧の作りがまた変わったときや、動画を大きく見ているあいだに消えたときに、投稿1件ぶんの空白を残さないため(大きく見ているあいだ、Xは高さの変化を受け取らず、戻ったときに測り直す。
# そのとき高さ0の行は飛ばすので、先に1pxにしておく)。見つけた数と、詰まらなかった数は、アプリの速さの記録に残す(App/sites.js)
c = sub(c, '  // 投稿をカードごと消す（バナーも出さない）。', '''  let filling = false, holes = 0, stuck = 0;
  // 画面が描かれていないあいだ(裏にいるとき・開いている途中)は、Xにも高さの変化が届かない。描かれ始めてから0.4秒待って見る
  const fillSoon = () => { if (!filling) { filling = true; requestAnimationFrame(() => setTimeout(() => requestAnimationFrame(fillGaps), 400)); } };
  function fillGaps() {
    filling = false; let more = false; const now = performance.now(), big = document.fullscreenElement || [...document.querySelectorAll("video")].some((v) => v.webkitDisplayingFullscreen);
    for (const ul of new Set([...document.querySelectorAll("ul > li.nf-thin")].map((e) => e.parentElement))) {
      let rows = [...ul.children].map((e) => [e, e.getBoundingClientRect()]).filter(([, r]) => r.width > 0);
      if (rows.some(([e]) => e.dataset.index)) rows = rows.filter(([e]) => e.dataset.index).sort(([a], [b]) => a.dataset.index - b.dataset.index); else rows.sort(([, a], [, b]) => a.top - b.top || a.bottom - b.bottom);
      for (let i = 0; i + 1 < rows.length; i++) {
        const [e, r] = rows[i], [n, q] = rows[i + 1]; if (!e.classList.contains("nf-thin") || q.top - r.bottom < 24 || n.dataset.index - e.dataset.index > 1 || e._nfFill > 3) continue;
        if (now - e._nfThinAt < 250) { more = true; continue; }   // 消したばかり。Xが並べ直すのを待つ
        const line = String(Math.min(3, Math.round(r.height) + 1)); if (big) { e.dataset.nfLine ||= line; continue; }
        if ((e._nfFill = (e._nfFill || 0) + 1) > 3) { stuck++; continue; }
        if (e._nfFill === 1) holes++;
        e.dataset.nfLine = line; more = true;
      }
    }
    if (holes) document.documentElement.dataset.nfHole = holes + "/" + stuck;
    if (more) fillSoon();
  }
  if (adapter === XAdapter) for (const n of ["fullscreenchange", "webkitendfullscreen"]) document.addEventListener(n, fillSoon, true);

  // 投稿をカードごと消す（バナーも出さない）。''')
c = sub(c, '      igShrinkKeepingView(card, () => card.classList.add(mode));\n', '      if (card.localName === "li" && !card.classList.contains(mode)) { delete card.dataset.nfLine; card._nfFill = 0; card._nfThinAt = performance.now(); fillSoon(); }\n      igShrinkKeepingView(card, () => card.classList.add(mode));\n')
(O / 'content.css').unlink()
for n, t in [('youtube', yt), ('instagram', ig), ('x', xx)]: (O / f'content-{n}.css').write_text(t, 'utf8')
m['content_scripts'][0].pop('css'); m['content_scripts'] += [{'matches': [u for u in SITE if n in u.split('/')[2].split('.')], 'css': [f'content-{n}.css'], 'run_at': 'document_start'} for n in ['youtube', 'instagram', 'x']]
(O / 'manifest.json').write_text(json.dumps(m, ensure_ascii=False, indent=1), 'utf8')
# 8. 絵の文字を読む頼みは、返事が来なければ15秒ごとに頼み直す。拡張機能の裏のページは、30秒なにも届かないとiPhoneに閉じられ、そのとき待っていた返事は二度と来ない。
# 最初の文字認識に30秒より長くかかると、読む枠が3つともふさがったままになり、そのあとの絵が1枚も読まれなかった(試験 #41・#51)。アプリは読み終えた分を覚えているので、頼み直すとすぐ返る
c = sub(c, '      res = await chrome.runtime.sendMessage({ type: "classify", items: [item] });\n', '      res = await askRead(item);\n')
c = sub(c, '  async function ocrOneJobInner(', '''  const askRead = (item) => new Promise((ok) => {
    let left = 9, bad = 0, timer = 0; const end = (r) => { clearInterval(timer); left = 0; ok(r); };
    const miss = () => { if (left > 0) ++bad > 3 ? end(null) : setTimeout(ask, 400 * bad); };   // すぐ断られたときは、少し待って3回まで
    const ask = () => { if (left > 0) chrome.runtime.sendMessage({ type: "classify", items: [item] }).then((r) => (r ? left > 0 && end(r) : miss()), miss); };
    timer = setInterval(() => (--left > 0 ? ask() : end(null)), 15000); ask();
  });
  async function ocrOneJobInner(''')
# 9. 前に読んだ絵を覚えておく。開くたび・読み直すたびに同じ絵を読むと、そのあいだ灰色のまま待たせ、iPhoneも熱くなる。
# 残すのは、絵の住所から作った短い印と点数だけ(絵も、読んだ文字も残さない)。1週間で忘れる。辞書か設定か読み方が変わったら、全部忘れる
stamp = hashlib.sha1(b''.join((R / f).read_bytes().replace(b'\r\n', b'\n') for f in ['upstream/lexicon.js', 'upstream/lexicon_words.js', 'tools/ocr.js', 'App/TextReader.swift'])).hexdigest()[:8]
c = sub(c, '  // ---------- 画像を読み終わるまで、その画像だけぼかす ----------\n', '''  // ---------- 前に読んだ絵 ----------
  const SEEN_KEY = "nfSeen-" + location.hostname.split(".").at(-2), SEEN_MAX = 2500, today = () => Math.floor(Date.now() / 864e5);
  const seenPics = new Map(); let seenTimer = 0;
  const seenSign = () => ["@STAMP@", settings.strictness, settings.illness, settings.gambling, settings.religion].join("|");
  function picMark(u) {
    const p = u.split("?")[0], i = p.indexOf("ytimg.com/"), s = i > 0 ? p.slice(i + 10) : p.split("/").pop(); let a = 0xdeadbeef, b = 0x41c6ce57;
    for (let k = 0; k < s.length; k++) { const x = s.charCodeAt(k); a = Math.imul(a ^ x, 2654435761); b = Math.imul(b ^ x, 1597334677); }
    a = Math.imul(a ^ (a >>> 16), 2246822507) ^ Math.imul(b ^ (b >>> 13), 3266489909); b = Math.imul(b ^ (b >>> 16), 2246822507) ^ Math.imul(a ^ (a >>> 13), 3266489909);
    return (4294967296 * (2097151 & b) + (a >>> 0)).toString(36);
  }
  // 全部の絵を覚えていれば、その中の一番悪い点。1枚でも知らなければ -1
  function seenScore(urls) { let m = 0; if (!urls || !urls.length) return -1; for (const u of urls) { const v = seenPics.get(picMark(u)); if (v === undefined) return -1; m = Math.max(m, v % 101); } return m; }
  function seenLoad(d) { if (!d || d.sig !== seenSign()) return; const t = today() - 7; for (const [k, v] of d.list) if (v / 101 >= t) seenPics.set(k, v); }
  function seenNote(urls, score) {
    if (score && urls.length > 1) return; // 何枚もあると、どの絵のせいか分からない
    for (const u of urls) if (!/^data:/.test(u)) seenPics.set(picMark(u), today() * 101 + score);
    try { if (localStorage.getItem("nf-secret")) return; } catch {} // シークレットモードで見た絵は、残さない(App/sites.js が印を付ける)
    clearTimeout(seenTimer); seenTimer = setTimeout(async () => {
      try {
        const sig = seenSign(), old = (await chrome.storage.local.get({ [SEEN_KEY]: null }))[SEEN_KEY], all = new Map(old && old.sig === sig ? old.list : []);
        for (const [k, v] of seenPics) { all.delete(k); all.set(k, v); }
        await chrome.storage.local.set({ [SEEN_KEY]: { sig, list: [...all].slice(-SEEN_MAX) } });
      } catch {}
    }, 2500);
  }

  // ---------- 画像を読み終わるまで、その画像だけぼかす ----------
'''.replace('@STAMP@', stamp))
c = sub(c, 'item.images && item.images.length > 0 && !allClean(item.images);', 'item.images && item.images.length > 0 && !allClean(item.images) && seenScore(item.images) < 0;')
c = sub(c, '    const before = cache.get(key);\n    if (!before || result.score <= before.score) return; // 画像で点が上がったときだけ反映\n', '    const before = cache.get(key);\n    if (before && result.sure) seenNote(item.images, result.score > before.score ? result.score : 0);\n    if (!result.soon) lateReady();\n    if (before && !result.sure && result.score <= before.score) (result.soon ? readLater : readAgain)(key, item, alive);\n    if (!before || result.score <= before.score) return; // 画像で点が上がったときだけ反映\n')
# 忙しくて時間切れになった絵が、そのまま出続けていた(試験 #178)。画面に残っているあいだに、4回まで読み直す(4秒・20秒・1分・2分あと。アプリのほうは、時間切れが続くと1分休むので、その先まで待つ)。中身が別の投稿に替わっていたら、やめる。
# 時間切れではなく、アプリの用意(縦書きを読む部分。起動のたびに数秒、長いと何分も)がまだのときは、終わるまで待つ(readLater)。終わったかどうかは、15秒ごとに、画面に近い1枚だけを頼んで確かめ、終わっていたら残りも頼む(全部で頼み続けると、そのぶん忙しくなる)
c = sub(c, '  const askRead = (item) => new Promise', '''  function requeue({ key, item, was }) {
    const on = was.filter(([e, s]) => e.isConnected && e._nfEntry && e._nfSig === s && e.dataset.nfState !== "revealed").map(([e]) => e);
    if (!on.length || ocrQueue.some((j) => j.key === key)) return false;
    ocrQueue.push({ key, item, els: on }); runOcrQueue(); return true;
  }
  const waitJob = (key, item, els) => ({ key, item, was: els.map((e) => [e, e._nfSig]) });
  function readAgain(key, item, els) {
    const wait = [4000, 20000, 60000, 130000][item.again = (item.again ?? -1) + 1]; if (!wait) return;
    const job = waitJob(key, item, els); setTimeout(() => requeue(job), wait);
  }
  const late = new Map(); let lateTimer = 0; // 縦書きを読む用意を待っている絵
  function readLater(key, item, els) {
    late.delete(key); late.set(key, waitJob(key, item, els)); if (late.size > 200) late.delete(late.keys().next().value);
    if (!lateTimer) lateTimer = setTimeout(lateCheck, 15000);
  }
  function lateCheck() {
    lateTimer = 0; const far = (j) => Math.abs(topOf(j.was.map(([e]) => e)));
    const near = [...late.values()].map((j) => [j, far(j)]).filter(([, d]) => d < (innerHeight || 800) * 2).sort((a, b) => a[1] - b[1]);
    for (const [j] of near) { late.delete(j.key); if (requeue(j)) return; }
    if (late.size) lateTimer = setTimeout(lateCheck, 15000);
  }
  function lateReady() { if (!late.size) return; clearTimeout(lateTimer); lateTimer = 0; const all = [...late.values()]; late.clear(); all.forEach(requeue); }
  const askRead = (item) => new Promise''')
c = sub(c, '    return { score: Number.isFinite(n) ? Math.max(0, Math.min(100, n)) : 0, reason: reason.slice(0, 80) };\n  }', '    const mine = Number.isFinite(n) ? Math.max(0, Math.min(100, n)) : 0, pic = settings.ocr ? seenScore(item.images) : -1; // 前に読んで合わないと分かっている絵は、読み直さずにすぐ消す\n    return pic > mine ? { score: pic, reason: tr("reasonImage") } : { score: mine, reason: reason.slice(0, 80) };\n  }')
c = sub(c, '  function resetAll() {\n    cache.clear();\n', '  function resetAll() {\n    seenPics.clear();\n    cache.clear();\n')
c = sub(c, '  chrome.storage.sync.get(DEFAULTS).then((s) => {\n    settings = { ...DEFAULTS, ...s };\n', '  Promise.all([chrome.storage.sync.get(DEFAULTS), chrome.storage.local.get({ [SEEN_KEY]: null }).catch(() => ({}))]).then(([s, had]) => {\n    settings = { ...DEFAULTS, ...s };\n    seenLoad(had && had[SEEN_KEY]);\n')
# 3. 設定を、表示前フィルター(画面側で動く)にも伝える
c = sub(c, '  function markAction() {\n', '  function markAction() {\n    try { const v = JSON.stringify(settings); if (localStorage.getItem("nf-settings") !== v) { localStorage.setItem("nf-settings", v); window.dispatchEvent(new Event("nf-settings")); } } catch {}\n'
    # 設定の印を html に書いて、変わったときだけ知らせる(App/sites.js と tools/prefilter.js が受けてアプリへ伝え、アプリは前の設定で撮った画面の写しを捨てる)
    '    { const v = JSON.stringify(settings), d = document.documentElement.dataset; let h = 5381; for (let i = 0; i < v.length; i++) h = ((h * 33) ^ v.charCodeAt(i)) >>> 0; if (d.nfRule !== h.toString(36)) { d.nfRule = h.toString(36); window.dispatchEvent(new Event("nf-rule")); } }\n')
# 表示前フィルター: 辞書ごと1つの関数に閉じ込め、画面側に名前を漏らさない
pre = ''.join((O / f).read_text('utf8') + '\n' for f in ['lexicon_words.js', 'lexicon.js'])
(R / 'App' / 'pre.js').write_text('(() => {\nif (!/(^|\\.)instagram\\.com$/.test(location.hostname)) return;   // ほかのサイトでは、辞書の用意に時間を使わない\n' + pre + (R / 'tools' / 'prefilter.js').read_text('utf8') + '})();\n', 'utf8')
if '--probe' in sys.argv: # 試験のときだけ、かかった時間を画面側に渡す
    c = sub(c, '  function scan() {', '''  const PB = {}, PT = (n, t) => { const d = performance.now() - t, o = PB[n] || (PB[n] = [0, 0, 0]); o[0]++; o[1] += d; o[2] = Math.max(o[2], d); document.documentElement.dataset.probe = Object.entries(PB).map(([k, v]) => `${k}:${v[0]}回 計${v[1].toFixed(0)} 最大${v[2].toFixed(1)}`).join("\\n"); };
  function scan() { const t = performance.now(); scan0(); PT("scan", t); }
  function scan0() {''')
    c = sub(c, '  function localKeywordResult(item) {', '  function localKeywordResult(item) { const t = performance.now(), r = localKeyword0(item); PT("辞書", t); return r; }\n  function localKeyword0(item) {')
    c = sub(c, '    for (const entry of adapter.collect()) {', '    const t1 = performance.now(), found = adapter.collect(); PT("一覧調べ", t1);\n    for (const entry of found) {')
    c = sub(c, '    sweepStale();\n    for', '    { const t = performance.now(); sweepStale(); PT("片付け", t); }\n    for') if '    sweepStale();\n    for' in c else c
    c = sub(c, 'res = await askRead(item);', 'res = await askRead(item); document.documentElement.dataset.ocr = JSON.stringify(res).slice(0, 150);')
(O / 'content.js').write_text(c, 'utf8')
# フィルターの中身の印。変わっていたら、アプリは前の中身で撮った画面の写しを、起動したときに捨てる(App/LastScreen.swift)
body = [p for p in sorted(O.rglob('*'), key=lambda p: p.relative_to(O).as_posix()) if p.is_file()] + [R / 'App' / 'pre.js', R / 'App' / 'TextReader.swift']
(O / 'stamp.txt').write_text(hashlib.sha1(b''.join(p.read_bytes().replace(b'\r\n', b'\n') for p in body)).hexdigest()[:8], 'utf8')
print('App/ext', sum(f.stat().st_size for f in O.rglob('*') if f.is_file()) // 1024, 'KB')

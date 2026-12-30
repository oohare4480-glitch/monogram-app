// YouTubeの題名とコメントを、日本語に入れ替える(2026-12-30の「YouTubeのコメント欄やタイトルが全部和訳される様にして」)。訳すのはアプリ(App/Words.swift)で、iPhoneの中だけで済ませる。ここは、文を集めて渡し、返ってきた文を入れるだけ。
// 元の文は data-nf-raw に残す。フィルターは、今までどおり元の文で判定する(tools/build_ext.py の nfRaw)。訳した文で判定し直すと、出たり消えたりするため
if (/(^|\.)youtube\.com$/.test(location.hostname) && window.webkit?.messageHandlers?.nfwords) {
  const D = document, h = window.webkit.messageHandlers.nfwords;
  // 題名: 一覧・ショートの棚・動画の画面・ショートの画面 / コメント: コメント欄(返信も)と、動画の下の抜粋。実際のページで確かめた(2026-12-30)。InlineMetadata の付く題名は、チャンネルの名前なので除く
  const WHAT = [".media-item-headline", ".shortsLockupViewModelHostMetadataTitle:not(.shortsLockupViewModelHostOutsideMetadataTitleHasInlineMetadata)", ".yt-lockup-metadata-view-model__title", ".ytVideoMetadataViewModelTitle", ".slim-video-information-title", ".ytShortsVideoTitleViewModelShortsVideoTitle", ".YtmCommentRendererText", ".ytCommentsEntryPointTeaserViewModelTeaser"].join(",");
  const KANA = /[\u3040-\u30ff]/, WORD = /\p{L}{2}/u, tidy = (s) => s.replace(/\s+/g, " ").trim();
  const memo = new Map(), hold = new Set(), done = new WeakMap(), made = new WeakMap(); let on = true, asking = false, bad = 0, timer = 0, moved = 0, freed = 0;
  // 訳す部分だけを取り出す。前後の空白と、終わりに並ぶ #札 は、そのまま残す
  const cut = (s) => { const m = /^(\s*)([^]*?)((?:\s*#[^\s#]+)*\s*)$/.exec(s); return m[2] && WORD.test(m[2]) ? m.slice(1) : null; };
  // リンク(#札・@名前・時間・住所)の中の字は、訳さない。全体がリンクの題名は訳す
  const nodes = (el) => { const l = [], w = D.createTreeWalker(el, NodeFilter.SHOW_TEXT); while (w.nextNode()) { const n = w.currentNode, a = n.parentElement.closest("a"); if (!(a && a !== el && el.contains(a) && (a.closest(".YtmCommentRendererText,.ytCommentsEntryPointTeaserViewModelTeaser") || a.textContent.trim() !== el.textContent.trim()))) l.push(n); } return l; };
  const plain = (n) => { const m = made.get(n); return m && m.out === n.nodeValue ? m.raw : n.nodeValue; };
  const put = (el, list) => {
    const raw = [...function* (w) { while (w.nextNode()) yield plain(w.currentNode); }(D.createTreeWalker(el, NodeFilter.SHOW_TEXT))].join(""); let any = false;
    for (const [n, s, p] of list) { const t = memo.get(p[1]); if (!t) continue; const out = p[0] + t + p[2]; made.set(n, { raw: s, out }); if (n.nodeValue !== out) n.nodeValue = out; any = true; }
    if (any) { el.dataset.nfRaw = tidy(raw); el.dataset.nfOut = tidy(el.textContent); } done.set(el, el.textContent);
  };
  const sweep = () => {
    timer = 0; if (!on || D.hidden) return; const ask = [], fill = [], high = innerHeight;
    for (const el of D.querySelectorAll(WHAT)) {
      const now = el.textContent; if (!now || done.get(el) === now) continue;
      const list = nodes(el).map((n) => [n, plain(n)]).map(([n, s]) => [n, s, cut(s)]).filter((x) => x[2]), all = list.map((x) => x[1]).join(" ");
      if (!list.length || KANA.test(all)) { if (el.dataset.nfOut) { delete el.dataset.nfOut; delete el.dataset.nfRaw; } done.set(el, now); continue; }
      const r = el.getBoundingClientRect(); if (r.bottom <= 0 || r.top > high * 3 || !r.width) continue;   // 画面より上の文は、行の数が変わると見ている所がずれるので、見えるまで待つ
      const less = list.filter((x) => !memo.has(x[2][1])); if (!less.length) { fill.push([el, list]); continue; }
      for (const x of less) if (!hold.has(x[2][1])) ask.push([Math.abs(r.top), x[2][1], all]);
    }
    for (const x of fill) put(...x);   // 大きさを全部読み終えてから、まとめて書き換える
    if (ask.length && !asking) send(ask.sort((a, b) => a[0] - b[0]));
  };
  const soon = (ms = 200) => { timer ||= setTimeout(sweep, ms); };
  const send = async (ask) => {
    const seen = new Map(); for (const [, t, c] of ask) if (seen.size < 24 && !seen.has(t)) seen.set(t, c.slice(0, 600)); const t = [...seen.keys()]; asking = true;
    try {
      const r = await h.postMessage({ t, c: [...seen.values()] }); bad = 0; if (r?.off) { on = false; return; }
      // 文字=訳せた 空=訳さなくてよい(日本語・言葉が分からない) null=その言葉の用意がまだ
      t.forEach((k, i) => { const v = r?.out?.[i]; if (typeof v === "string") memo.set(k, v); else hold.add(k); });
      if (hold.size && performance.now() - freed > 20000) { freed = performance.now(); hold.clear(); }   // 失敗した文は、ときどき頼み直す
      while (memo.size > 3000) memo.delete(memo.keys().next().value);
    } catch { if (++bad > 3) on = false; } finally { asking = false; if (on) soon(bad ? 2000 : 0); }
  };
  const restore = () => { for (const el of D.querySelectorAll(WHAT)) { for (const n of nodes(el)) { const m = made.get(n); if (m && m.out === n.nodeValue) n.nodeValue = m.raw; } delete el.dataset.nfOut; delete el.dataset.nfRaw; done.delete(el); } };
  // アプリから: on=入れた off=切った more=言葉の用意ができた
  addEventListener("nf-words", (e) => { if (e.detail === "off") { on = false; restore(); } else { on = true; bad = 0; hold.clear(); if (e.detail === "on") for (const el of D.querySelectorAll(WHAT)) done.delete(el); soon(0); } });
  new MutationObserver(() => soon()).observe(D, { childList: true, subtree: true, characterData: true });
  addEventListener("scroll", () => { const n = performance.now(); if (n - moved > 200) { moved = n; soon(); } }, { passive: true, capture: true });
  D.addEventListener("visibilitychange", () => soon());
}

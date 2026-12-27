// アルゴリズムチェッカー — content script（Quora / YouTube / X / Pinterest / Instagram / そのほかのSNS）
// サイトごとの「アダプター」が判定対象を集め、共通部分がAIに判定を依頼して、ぼかす・隠す・消す。

(() => {
  // 判定が終わるまで対象を見えなくする（content.css の先読み非表示）。無効なら設定読み込み後に外す。
  document.documentElement.dataset.nfActive = "1";

  const DEFAULTS = { uiLang: "auto", enabled: true, provider: "keyword", strictness: "strict", illness: true, gambling: true, religion: true, ytHideShelves: true, blockAds: true, ocr: true, ocrHold: true, level: 10, action: "remove" };

  const MAX_LEN = 1500; // AIに送る最大文字数
  const BATCH = 8;      // 一度に送る件数

  const normalize = (s) => (s || "").replace(/\s+/g, " ").trim();
  // 要素の文字（この拡張が入れた警告バナーの文字は除く）
  const textOf = (el) => {
    if (!el.querySelector(".nf-banner, .nf-vanish-note")) return normalize(el.textContent);
    const walker = document.createTreeWalker(el, NodeFilter.SHOW_TEXT, {
      acceptNode: (n) => (n.parentElement && n.parentElement.closest(".nf-banner, .nf-vanish-note") ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT),
    });
    let out = "";
    while (walker.nextNode()) out += walker.currentNode.nodeValue; // textContent と同じつなぎ方（空白を足さない）
    return normalize(out);
  };

  // ---------- 広告の見分け方 ----------
  // X や Instagram の広告の投稿には、ふつうの投稿にある日時（time）が無く、その代わりに「広告」とだけ書かれた部品がある。
  // 両方そろったときだけ広告とみなす（本文に「広告」と書いただけの投稿を消さないため）
  const AD_LABELS = new Set([
    "ad", "ads", "広告", "promoted", "プロモーション", "sponsored", "スポンサー",
    "anuncio", "anúncio", "annonce", "anzeige", "gesponsert", "sponsorisé", "patrocinado", "sponsorizzato", "advertentie",
    "reklam", "reklama", "реклама", "iklan", "광고", "广告", "廣告", "quảng cáo", "โฆษณา",
  ]);
  function looksLikeAd(el) {
    if (el.querySelector("time")) return false;
    for (const s of el.querySelectorAll("span, a, div")) {
      if (s.childElementCount) continue;
      const t = s.textContent;
      if (t.length <= 16 && AD_LABELS.has(t.trim().toLowerCase())) return true;
    }
    return false;
  }

  // 画像の表示幅。測るたびにページの再レイアウトが起きて重くなるので、画像ごとに覚えておく。
  const imgWidthCache = new WeakMap();
  function shownWidth(img) {
    const src = img.currentSrc || img.src || "";
    const c = imgWidthCache.get(img);
    if (c && c.src === src) return c.w;
    // この拡張が消した・隠した投稿の中の画像は、幅が0に見える。
    // そのまま0として扱うと「画像が無くなった＝中身が変わった」と判定し直して、
    // 表示→消す→表示…を繰り返し、ページがガタつく（スクロール位置が戻る）。そこで元の大きさで代用する。
    if (img.closest(".nf-removed, .nf-hidden, .nf-thin")) {
      return (c && c.w) || Number(img.getAttribute("width")) || img.naturalWidth || 0;
    }
    const w = img.getBoundingClientRect().width || Number(img.getAttribute("width")) || 0;
    if (w > 0) imgWidthCache.set(img, { src, w }); // 0 はまだ読み込み中かもしれないので覚えない
    return w;
  }

  // ---------- その場で判定（キーワード辞書） ----------
  // 辞書（lexicon.js）はこのページにも読み込んであるので、裏側とのやり取りを待たずに判定できる。
  // 待ち時間が無いので、Xのように投稿が次々入れ替わるページでもチカチカしない。
  const tr = (key, subs) => acT(key, subs);
  let IS_JA = AC_LANG === "ja";
  const CATEGORY_EN = {
    "脅し・暴言": "Threat/abuse", "悪口": "Insult", "見下し": "Condescension", "煽り・嘲笑": "Mockery",
    "恨み・憎しみ": "Hatred", "怒り": "Anger", "嫌悪": "Disgust", "絶望": "Despair", "悲しみ": "Sadness",
    "恐怖・不安": "Fear/anxiety", "否定的な評価": "Negativity", "暗い話題": "Dark topic", "病気・健康": "Illness/health",
    "ギャンブル・借金": "Gambling/debt", "トラブル・揉め事": "Trouble/scandal", "宗教": "Religion", "下品・性的な言葉": "Vulgar/sexual",
  };
  function localKeywordResult(item) {
    if (typeof scoreByLexicon !== "function") return null;
    const text = item.kind === "answer" && item.question ? `${item.question}\n${item.text}` : item.text;
    const topics = { illness: settings.illness, gambling: settings.gambling, religion: settings.religion };
    const opts = { lenientLong: item.kind === "insta", ...(item.kind === "answer" ? answerScoringOpts(item.question || "", item.text) : {}) };
    const { score, hits } = scoreByLexicon(text, settings.strictness, topics, opts);
    const shown = hits.filter((h) => h.weight >= 15).slice(0, 4);
    const label = (h) =>
      `${IS_JA ? h.category : CATEGORY_EN[h.category] || h.category}${IS_JA ? "「" : ' "'}${h.word}${IS_JA ? "」" : '"'}`;
    const reason = shown.length ? shown.map(label).join(IS_JA ? "／" : " / ") : tr("reasonNone");
    const n = Math.round(Number(score));
    return { score: Number.isFinite(n) ? Math.max(0, Math.min(100, n)) : 0, reason: reason.slice(0, 80) };
  }

  // 判定対象（エントリ）の形：
  // { el, text, question（文脈：質問や動画タイトル）, images（画像URLの配列）, kind, bannerInside,
  //   extras（一緒にぼかす要素：回答内の画像など） }

  // ================= Quora =================
  // QuoraはDOMのクラス名がよく変わるので、本文セレクタはここにまとめる。
  const QUORA_SEL = [
    ".spacing_log_answer_content",
    ".q-box.qu-userSelect--text",
    ".q-text.qu-wordBreak--break-word",
  ].join(",");
  const QUORA_BODY = ".spacing_log_answer_content"; // 回答の本文（いちばん確かな目印）
  const QUORA_MIN_LEN = 15;

  const QuoraAdapter = {
    collect() {
      const out = [];
      for (const el of document.querySelectorAll(QUORA_SEL)) {
        if (el.closest('[contenteditable="true"], textarea, form')) {
          markSkip(el);
          continue;
        }
        if (el.parentElement && el.parentElement.closest("[data-nf-state]:not([data-nf-state=\"skip\"])")) continue;
        const text = textOf(el);
        // 回答の本文ではない文字（質問タイトル・肩書きなど）は、回答としては判定しない。
        // 本文と別々に消すと、名前や高評価ボタンだけが「抜け殻」として残るため。
        if (el.dataset.nfState === "skip" && el._nfSig === `nb|${text}`) continue;
        if (!quoraIsBody(el)) {
          markSkip(el, `nb|${text}`);
          continue;
        }
        const card = findQuoraCard(el);
        const bound = card !== el ? card : null;
        // 短い回答（「まずは生きること。」など）は、質問タイトルが見つかるときだけ判定する（質問と一緒に読む）
        if (text.length < QUORA_MIN_LEN && !(text.length >= 2 && findQuestion(el, text, bound))) {
          markSkip(el, text);
          continue;
        }
        const imgs = answerImages(el);
        // 画像が後から読み込まれたら判定し直す。カードの範囲が後から確かになったときも（肩書きを読めるようになる）
        const sig = `${text}|${imgs.map((i) => i.src).join(",")}|${el._nfQOwn ? 1 : 0}`;
        if (unchanged(el, sig)) continue;
        // 投稿の操作ボタン（高評価など）がまだ読み込まれていない＝カードの範囲が決まらないうちは、少し待つ
        if (!el._nfQOwn && quoraWait(el)) continue;
        const question = findQuestion(el, text, bound);
        // 回答者の肩書き（「整備士→鬱→生活保護→…」など）も、質問と一緒に判定の材料にする。
        // カードの範囲が確かなときだけ（隣の投稿の文字を混ぜないように）
        const meta = el._nfQOwn ? quoraMeta(el, question) : "";
        out.push({
          el,
          text: text.slice(0, MAX_LEN),
          question: [question, meta].filter(Boolean).join("\n"),
          images: imgs.slice(0, 2).map((i) => i.src),
          kind: "answer",
          bannerInside: false,
          extras: imgs,
          sig,
        });
      }
      // 回答の無い質問だけのカード（「おすすめの質問」など）は、質問タイトルのリンクで判定する
      for (const a of document.querySelectorAll("a[href]")) {
        if (a.closest("nav, header, [data-nf-state]:not([data-nf-state=\"skip\"])")) continue;
        const text = textOf(a);
        if (!isQuestion(text) || text.length < 8) continue;
        if (unchanged(a, text) || (a.dataset.nfState === "skip" && a._nfSig === `ans|${text}`)) continue;
        // 回答付きのカードの質問は、回答のほう（質問も一緒に読む）で判定する
        const card = findQuoraCard(a);
        if (!a._nfQOwn && quoraWait(a)) continue; // 「パスする」などのボタンがまだ無い：少し待つ
        if (card !== a && quoraCardHasAnswer(card, a)) {
          if (a._nfQOwn) markSkip(a, `ans|${text}`); // カードの範囲が確かなときだけ覚えておく
          continue;
        }
        out.push({ el: a, text: text.slice(0, MAX_LEN), question: "", images: [], kind: "question", bannerInside: false, extras: [], sig: text });
      }
      return out;
    },
    card: (el) => findQuoraCard(el),
  };

  // 投稿の操作ボタンがまだ無いときは、最大1.5秒待ってから判定する（ボタンが来たら、その時点ですぐ判定する）
  let quoraRetryTimer = null;
  function quoraWait(el) {
    const now = performance.now();
    if (!el._nfWaitSince) el._nfWaitSince = now;
    if (now - el._nfWaitSince >= 1500) return false;
    if (!quoraRetryTimer) {
      quoraRetryTimer = setTimeout(() => {
        quoraRetryTimer = null;
        scheduleScan();
      }, 1600 - (now - el._nfWaitSince));
    }
    return true;
  }

  // 回答として判定する要素か：本文の目印があれば本文だけ。目印の無い作り（スペースの投稿など）では、
  // 質問タイトル（リンク）や、本文の別にあるカードの肩書きなどを除いた文章。
  function quoraIsBody(el) {
    if (el.matches(QUORA_BODY)) return true;
    if (el.closest("a[href]")) return false;
    for (const a of el.querySelectorAll("a[href]")) if (isQuestion(textOf(a))) return false;
    const card = findQuoraCard(el);
    return !(card !== el && card.querySelector(QUORA_BODY));
  }

  // 質問の行（リンク）のカードに、回答の本文が入っているか（入っていれば回答付きのカード）
  function quoraCardHasAnswer(card, a) {
    if (card.querySelector(QUORA_BODY)) return true;
    for (const c of card.querySelectorAll(QUORA_SEL)) {
      if (a.contains(c) || c.contains(a) || c.closest("a[href]")) continue;
      if (textOf(c).length >= 40) return true;
    }
    return false;
  }

  // 回答に付いている画像（アイコンなどの小さい画像は除く）。画像の文字もAIに読ませる。
  function answerImages(el) {
    const card = findQuoraCard(el);
    if (card === el) return [];
    if (!el._nfQOwn) return [...el.querySelectorAll("img")].filter((img) => /^https:/.test(img.src || "")); // 範囲が不確かなら本文の中だけ
    return [...card.querySelectorAll("img")].filter((img) => {
      if (!/^https:/.test(img.src || "")) return false;
      if (el.contains(img)) return true;
      // 画面に表示されている大きさで判断（アイコンは元画像が大きくても小さく表示される）
      return shownWidth(img) >= 150;
    });
  }

  // 回答のカード：親をたどり「同じ形の兄弟が並ぶ一覧の1項目」かつ「ほかの回答を含まない」一番外側の要素
  // （操作ボタンが見つからない作りの画面だけで使う、予備の方法）
  function findCard(el) {
    let best = null;
    for (let a = el.parentElement, d = 0; a && a !== document.body && d < 15; a = a.parentElement, d++) {
      if (containsOtherAnswer(a, el)) break;
      const p = a.parentElement;
      if (
        p &&
        p.children.length >= 2 &&
        [...p.children].some((c) => c !== a && c.tagName === a.tagName && c.className === a.className)
      ) {
        best = a;
      }
    }
    return best || el;
  }

  // ---- Quoraの投稿カード（名前・肩書き・質問・本文・高評価ボタンまでのまとまり）----
  // 投稿1件には、操作ボタンが1つだけある：回答・投稿は「高評価」、質問だけのカードは「パスする」。
  // そこで「自分のボタンを1つだけ含み、ほかの投稿のボタンを含まない、いちばん外側のまとまり」をカードとする。
  // クラス名・入れ子の深さ・ボタンの作り（button か div か）に左右されない。
  const QUORA_ANCHOR = /^(?:(?:高評価|賛成|Upvote)(?:する)?(?:\s*[·・･]?\s*[\d.,]+\s*(?:万|千|[KkM])?)?|パスする|Pass)$/;
  const QUORA_STOP = 'main, [role="main"], #root, #__next, #mainContent';
  let quoraGen = 0; // スキャンごとに増やす（同じスキャンの中では、カードの計算結果を使い回す）
  const quoraCardMemo = new WeakMap();

  function quoraButtonOf(p) {
    for (let q = p, i = 0; q && i < 4; q = q.parentElement, i++) {
      if (q.tagName === "BUTTON" || q.getAttribute("role") === "button") return q;
    }
    return p;
  }
  // root の中の操作ボタンを list に足す（limit 個になったらやめる）。同じボタンの中の文字は1つと数える
  function quoraAnchorsIn(root, list, limit) {
    if (!root || root.nodeType !== 1 || list.length >= limit) return;
    const w = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
    let n;
    while (list.length < limit && (n = w.nextNode())) {
      const v = n.nodeValue;
      if (v.length > 32) continue;
      const t = v.trim();
      if (!t || !QUORA_ANCHOR.test(t) || !n.parentElement) continue;
      const b = quoraButtonOf(n.parentElement);
      if (!list.some((x) => x === b || x.contains(b) || b.contains(x))) list.push(b);
    }
  }
  // root の中の質問タイトル（「？」で終わるリンク）を set に足す。回答の本文の中のリンクと skip の中は数えない
  function quoraQuestionsIn(root, set, skip) {
    const links = root.matches("a[href]") ? [root] : root.querySelectorAll("a[href]");
    for (const a of links) {
      if (skip && skip.contains(a)) continue;
      if (a.closest(QUORA_BODY)) continue;
      const t = textOf(a);
      if (t.length >= 8 && isQuestion(t)) set.add(t);
    }
  }

  function findQuoraCard(el) {
    const m = quoraCardMemo.get(el);
    if (m && m.gen === quoraGen) return m.card;
    const card = computeQuoraCard(el);
    quoraCardMemo.set(el, { gen: quoraGen, card });
    return card;
  }

  // trace（配列）を渡すと、たどった親と止まった理由を記録する（不具合の報告用）
  function computeQuoraCard(el, trace) {
    const allowedQ = el.matches("a[href]") ? 0 : 1; // 回答カードには自分の質問タイトルが1つある
    const qs = new Set();
    const anchors = [];
    let own = null;
    let card = null;
    let prev = el;
    for (let a = el.parentElement, d = 0; a && a !== document.body && a !== document.documentElement && d < 40; prev = a, a = a.parentElement, d++) {
      if (a.matches(QUORA_STOP)) {
        if (trace) trace.push([a, "stop"]);
        break;
      }
      let why = "";
      // この段より内側で、自分のボタンがもう見つかっているか
      // （ボタンが見つかった段そのものは、投稿の入れ物なので、文字の無い部品（×ボタンなど）も含めて全部入れる）
      const outside = Boolean(own);
      for (const c of a.children) {
        if (c === prev) continue;
        const n0 = anchors.length;
        quoraAnchorsIn(c, anchors, 2);
        if (anchors.length >= 2) {
          why = "2posts"; // ほかの投稿のボタンまで入った
          break;
        }
        const q2 = new Set(qs);
        quoraQuestionsIn(c, q2, el);
        if (q2.size > allowedQ) {
          why = "otherQ"; // ほかの投稿の質問が入った
          break;
        }
        if (outside) {
          // 自分の投稿より外側。後ろに別の投稿の名前の行（プロフィールへのリンク）が並んでいたら、そこで止める
          // （読み込み途中で、ボタンや質問がまだ無い次の投稿を巻き込まないように）
          const after = el.compareDocumentPosition(c) & Node.DOCUMENT_POSITION_FOLLOWING;
          if (after && (c.matches('a[href*="/profile/"]') || c.querySelector('a[href*="/profile/"]'))) {
            why = "nextPost";
            break;
          }
        } else if (anchors.length > n0) {
          // 自分のボタンは本文より後ろ（下）にある。前にあるなら、それは上の投稿のボタン
          if (!(el.compareDocumentPosition(anchors[n0]) & Node.DOCUMENT_POSITION_FOLLOWING)) {
            why = "prevPost";
            break;
          }
          own = anchors[n0];
        }
        for (const t of q2) qs.add(t);
      }
      if (trace) trace.push([a, why || (own ? "own" : "")]);
      if (why) break;
      card = a;
    }
    el._nfQOwn = Boolean(own);
    if (!own) {
      // 操作ボタンが見つからない（作りの違う画面、または読み込みの途中）：これまでの方法で探す
      if (trace) trace.push([el, "fallback"]);
      return findCard(el);
    }
    return card || el;
  }

  // 消した範囲に、別の投稿（別の操作ボタン・別の質問）が入っているか
  function quoraTooWide(card, o) {
    const list = [];
    quoraAnchorsIn(card, list, 2);
    if (list.length >= 2) return true;
    const qs = new Set();
    quoraQuestionsIn(card, qs, o);
    return qs.size > (o.matches("a[href]") ? 0 : 1);
  }
  // 消す範囲を o の新しいカード nc に移す（同じカードを消す理由のある投稿がほかにも残っていれば、カードは消したまま）
  function quoraMoveCard(card, o, nc) {
    if (card._nfOwners) card._nfOwners.delete(o);
    o._nfCard = null;
    const rest = cardOwners(card);
    if (!rest.length) {
      card.classList.remove("nf-removed");
      card._nfOwner = null;
    } else card._nfOwner = rest[0];
    nc.classList.add("nf-removed");
    addOwner(nc, o);
    o._nfCard = nc;
    nc._nfProv = o._nfQOwn ? 0 : card._nfProv || 0;
    scheduleGroupUpdate();
  }

  // ---- 「おすすめの質問」などのまとまり ----
  // 中の質問が全部消えたら、見出し（「おすすめの質問 ›」）だけの箱が残らないように、まとまりごと消す。
  // card（消したカード）の外側で、ほかの投稿（ボタン）も入っている最初の入れ物が「まとまり」
  function quoraGroupOf(card) {
    if (card._nfGroupOf && card._nfGroupOf.isConnected && card._nfGroupOf.contains(card)) return card._nfGroupOf;
    let g = card.parentElement;
    for (let d = 0; g && g !== document.body && d < 8; g = g.parentElement, d++) {
      if (g.matches(QUORA_STOP)) return null;
      const list = [];
      for (const c of g.children) {
        if (c.contains(card)) continue;
        quoraAnchorsIn(c, list, 1);
        if (list.length) break;
      }
      if (list.length) break;
    }
    if (!g || g === document.body) return null;
    card._nfGroupOf = g;
    return g;
  }
  // まとまりの中の投稿が全部消えて、見出しくらいしか残っていないか。
  // 回答の入ったまとまり（＝一覧そのもの）や、投稿の多いまとまりは対象外（一覧ごと消さないように）。
  function quoraGroupEmpty(g) {
    if (!g || !g.isConnected || g.querySelector(QUORA_BODY)) return false;
    const list = [];
    quoraAnchorsIn(g, list, 9);
    if (!list.length || list.length > 8) return false;
    if (list.some((a) => !a.closest(".nf-removed"))) return false; // まだ見えている質問がある
    for (const a of g.querySelectorAll("a[href]")) {
      if (!a.closest(".nf-removed") && isQuestion(textOf(a))) return false;
    }
    let len = 0;
    const w = document.createTreeWalker(g, NodeFilter.SHOW_TEXT);
    let n;
    while ((n = w.nextNode())) {
      if (n.parentElement && n.parentElement.closest(".nf-removed")) continue;
      len += n.nodeValue.trim().length;
      if (len > 40) return false;
    }
    return true;
  }
  function quoraUpdateGroups() {
    for (const t of document.querySelectorAll(".nf-group-hidden")) {
      if (!quoraGroupEmpty(t._nfGroup)) t.classList.remove("nf-group-hidden");
    }
    if (!settings.enabled || settings.action !== "remove") return;
    const seen = new Set();
    for (const card of document.querySelectorAll(".nf-removed")) {
      const g = quoraGroupOf(card);
      if (!g || seen.has(g)) continue;
      seen.add(g);
      if (g.closest(".nf-group-hidden") || !quoraGroupEmpty(g)) continue;
      // まとまりだけを包んでいる外側の入れ物（余白）も一緒に消す
      let target = g;
      for (let d = 0; d < 6; d++) {
        const p = target.parentElement;
        if (!p || p === document.body || p.matches(QUORA_STOP) || p.children.length !== 1) break;
        target = p;
      }
      target.classList.add("nf-group-hidden");
      target._nfGroup = g;
    }
  }
  // 消した・戻したあとに、まとめて1回だけ確かめる（画面に描かれる前に済む）
  let groupQueued = false;
  function scheduleGroupUpdate() {
    if (adapter !== QuoraAdapter || groupQueued) return;
    groupQueued = true;
    Promise.resolve().then(() => {
      groupQueued = false;
      quoraUpdateGroups();
    });
  }

  function containsOtherAnswer(container, el) {
    for (const c of container.querySelectorAll(QUORA_SEL)) {
      if (el.contains(c) || c.contains(el)) continue;
      if (textOf(c).length >= 60) return true;
    }
    return false;
  }

  // 質問タイトル：回答より前にある「？」で終わる文。なければ質問ページのタイトル。
  const QUESTION_SELECTORS = "a[href], h1, h2, strong, .qu-bold, .q-text";
  const isQuestion = (t) => t.length >= 5 && t.length <= 300 && /[?？]\s*$/.test(t);

  // bound：この中（投稿1件のカード）だけで探す（ほかの投稿の質問を文脈にしないため）
  function findQuestion(el, ownText, bound) {
    if (isQuestion(ownText)) return ""; // 質問タイトル自体を判定するときは文脈なし
    let node = el.parentElement;
    for (let depth = 0; node && depth < 12; depth++, node = node.parentElement) {
      if (node === document.body) break;
      let found = "";
      for (const c of node.querySelectorAll(QUESTION_SELECTORS)) {
        if (el.contains(c) || c.contains(el)) continue;
        if (!(c.compareDocumentPosition(el) & Node.DOCUMENT_POSITION_FOLLOWING)) continue;
        const t = textOf(c);
        if (isQuestion(t) && t !== ownText) found = t;
      }
      if (found) return found;
      if (bound && node === bound) break;
    }
    const title = document.title.replace(/\s*[-|]\s*Quora\s*$/i, "").trim();
    if (location.pathname !== "/" && isQuestion(title) && title !== ownText) return title;
    return "";
  }

  // Quoraの回答カードの上の部分（回答者の名前・肩書き・日付など）の文字。
  // 回答本文と質問タイトルは除く。長すぎるものは切る。
  function quoraMeta(el, question) {
    const card = findQuoraCard(el);
    if (!card || card === el) return "";
    const parts = [];
    const w = document.createTreeWalker(card, NodeFilter.SHOW_TEXT);
    let n;
    while ((n = w.nextNode())) {
      if (el.contains(n)) break; // 回答本文に来たら終わり
      if (el.compareDocumentPosition(n) & Node.DOCUMENT_POSITION_FOLLOWING) break;
      const p = n.parentElement;
      if (!p || p.closest(".nf-banner, .nf-vanish-note")) continue;
      // ボタン（フォローなど）の文字は除く。ただし本文まで包む大きな「押せる範囲」はボタンとみなさない
      const b = p.closest("button, [role=button]");
      if (b && !b.contains(el)) continue;
      parts.push(n.nodeValue);
    }
    let t = normalize(parts.join(" "));
    if (question) t = t.split(question).join(" ");
    t = t.replace(/フォロー(?:中)?|回答済み|更新日時|の回答|(?:\d+\s*(?:秒|分|時間|日|週間|か月|ヶ月|年)前)/g, " ");
    return normalize(t).slice(0, 160);
  }

  // ================= YouTube =================
  // 動画カード（ホーム・検索・関連動画・ショート）。YouTubeも構造がよく変わるので、ここにまとめる。
  // スマホ版（m.youtube.com。iPhone の Safari はこちらになる）は、名前が ytm- で始まる別の部品を使う
  // （2026-12-16 に確かめた。ホームは ytm-rich-item-renderer の中に yt-lockup-view-model、
  //   検索と関連動画は ytm-video-with-context-renderer の中に ytm-media-item）
  const YT_VIDEO_SEL = [
    "ytd-rich-item-renderer",
    "ytd-video-renderer",
    "ytd-compact-video-renderer",
    "ytd-grid-video-renderer",
    "ytd-playlist-video-renderer",
    "ytd-reel-item-renderer",
    "yt-lockup-view-model",
    "ytm-shorts-lockup-view-model",
    "ytm-shorts-lockup-view-model-v2",
    "ytm-rich-item-renderer",
    "ytm-video-with-context-renderer",
    "ytm-compact-video-renderer",
    "ytm-media-item",
  ].join(",");
  const YT_TITLE_SEL = [
    "#video-title",
    "#video-title-link",
    "a.yt-lockup-metadata-view-model__title",
    ".yt-lockup-metadata-view-model__title",
    ".shortsLockupViewModelHostMetadataTitle",
    ".shortsLockupViewModelHostOutsideMetadataTitle",
    ".media-item-headline",
    "h3[title]",
    "h3",
  ].join(",");
  // コメント。スマホ版は ytm-comment-renderer の中の .YtmCommentRendererText（コメント欄）と、
  // 動画の下に出るコメントの抜粋（.ytCommentsEntryPointTeaserViewModelTeaser）
  const YT_COMMENT_SEL = [
    "ytd-comment-view-model #content-text",
    "ytd-comment-renderer #content-text",
    "ytm-comment-renderer .YtmCommentRendererText",
    ".ytCommentsEntryPointTeaserViewModelTeaser",
  ].join(",");
  const YT_COMMENT_CARD_SEL = "ytd-comment-view-model, ytd-comment-renderer, ytm-comment-renderer, comments-entry-point-teaser-view-model";

  const YouTubeAdapter = {
    collect() {
      const out = [];
      for (const el of document.querySelectorAll(YT_VIDEO_SEL)) {
        if (el.parentElement && el.parentElement.closest(YT_VIDEO_SEL)) continue; // 一番外側だけ
        const t = el.querySelector(YT_TITLE_SEL);
        const title = normalize((t && (t.getAttribute("title") || t.textContent)) || "");
        if (!title) continue; // 読み込み中。判定前のまま（透明）にしておき、タイトルが入ってから判定する
        const id = videoId(el);
        const images = id ? [`https://i.ytimg.com/vi/${id}/mqdefault.jpg`] : [];
        const sig = `${id}|${title}`;
        if (unchanged(el, sig)) continue;
        out.push({ el, text: title.slice(0, 300), question: "", images, kind: "video", bannerInside: true, sig });
      }

      const videoTitle = currentVideoTitle();
      for (const el of document.querySelectorAll(YT_COMMENT_SEL)) {
        const text = textOf(el);
        if (text.length < 2) {
          markSkip(el, text);
          continue;
        }
        const sig = `${videoTitle}|${text}`;
        if (unchanged(el, sig)) continue;
        out.push({
          el,
          text: text.slice(0, MAX_LEN),
          question: videoTitle,
          images: [],
          kind: "comment",
          bannerInside: false,
          sig,
        });
      }
      return out;
    },
    card: (el, entry) =>
      entry.kind === "comment" ? el.closest(YT_COMMENT_CARD_SEL) || el : el,
  };

  function videoId(el) {
    const a = el.querySelector('a[href*="/watch?v="], a[href*="/shorts/"]');
    const m = a && a.getAttribute("href").match(/(?:[?&]v=|\/shorts\/)([\w-]{11})/);
    return m ? m[1] : "";
  }

  function currentVideoTitle() {
    if (!/^\/(watch|shorts)/.test(location.pathname)) return "";
    // パソコン版は h1、スマホ版は h2.ytVideoMetadataViewModelTitle
    const h = document.querySelector("ytd-watch-metadata h1, h1.ytd-watch-metadata, h2.ytVideoMetadataViewModelTitle");
    return normalize(h ? h.textContent : document.title.replace(/\s*-\s*YouTube\s*$/i, ""));
  }

  // =========================================
  // ================= X（旧Twitter） =================
  // ポスト1件 = article[data-testid="tweet"]。本文は tweetText（引用ポストの本文も含める）、画像は pbs.twimg.com。
  const X_POST_SEL = 'article';
  let xLastError = "";
  const X_IMG_SEL = '[data-testid="tweetPhoto"] img, img[src*="pbs.twimg.com/media"], img[src*="pbs.twimg.com/card_img"], [data-testid="videoThumbnail"] img';

  const XAdapter = {
    // Xのタイムラインは、行（li）を translateY で絶対配置し、高さを測って後ろの行をずらす作り。
    // display:none（高さ0）だと測り直されず空白が残るので、消した行は「高さ1pxの見えない線」にして詰める
    thinRemove: true,
    collect() {
      const out = [];
      for (const el of document.querySelectorAll(X_POST_SEL)) {
        try {
        let textNodes = [...el.querySelectorAll('[data-testid="tweetText"]')];
        // Xが data-testid を変えても読めるように、本文は lang 付きの div でも探す（名前欄は除く）
        if (!textNodes.length) textNodes = [...el.querySelectorAll("div[lang]")].filter((n) => !n.closest('[data-testid="User-Name"]') && !n.parentElement.closest("div[lang]"));
        let text = textNodes.map(textOf).join(" ").trim();
        // それも無い（Xが目印を全部外した）ときは、ポスト全体の文字で判定する
        if (!text) text = textOf(el);
        // 画像＋動画のサムネイル（poster）。動画は再生が始まるとサムネイル画像が video に入れ替わるので、
        // poster も同じ画像として数える（入れ替わるたびに判定し直して、出たり消えたりしないように）
        const media = [
          ...[...el.querySelectorAll(X_IMG_SEL)].map((i) => i.src),
          ...[...el.querySelectorAll("video[poster]")].map((v) => v.getAttribute("poster")),
        ].filter((u) => /^https:/.test(u || ""));
        const bases = new Set();
        const images = [];
        for (const u of media) {
          const b = u.split("?")[0];
          if (!bases.has(b)) {
            bases.add(b);
            images.push(u);
          }
        }
        if (!text && !images.length) {
          markSkip(el); // まだ読み込み中のポスト
          continue;
        }
        // 広告かどうかも目印に入れる（読み込みの途中で日時や「広告」の字が後から入っても、見分け直せるように）
        const ad = adsOn() && looksLikeAd(el);
        const sig = `${ad ? "ad|" : ""}${text}|${[...bases].join(",")}`;
        if (unchanged(el, sig)) continue;
        out.push({
          el,
          text: text.slice(0, MAX_LEN) || "（画像のみのポスト）",
          question: "",
          images: images.slice(0, 2),
          kind: "post",
          bannerInside: true,
          sig,
          ad,
        });
        } catch (e) {
          xLastError = String((e && e.message) || e).slice(0, 80);
        }
      }
      return out;
    },
    // 完全に消すときは、タイムラインの1行（cellInnerDiv）ごと消す
    // タイムラインの1行。Xが cellInnerDiv の目印を外したので、無いときは「このポスト1件だけを含む一番外側の枠」を行とみなす
    // （その外側は、複数のポストを含むタイムライン全体なので、そこで止める）
    card: (el) => {
      const legacy = el.closest('[data-testid="cellInnerDiv"]');
      if (legacy) return legacy;
      let c = el;
      for (let i = 0; i < 8; i++) {
        const p = c.parentElement;
        if (!p || p === document.body || p === document.documentElement || p.id === "react-root" || p.tagName === "MAIN" || p.getAttribute("role") === "main") break;
        let top = 0;
        for (const a of p.querySelectorAll("article")) if (!a.parentElement || !a.parentElement.closest("article")) top++;
        if (top !== 1) break;
        c = p;
      }
      return c;
    },
  };

  // ================= Pinterest =================
  // ピン1件 = [data-grid-item] または [data-test-id="pin"]。タイトル＋画像の説明（alt）＋画像で判定する。
  const PIN_SEL = '[data-grid-item="true"], [data-test-id="pin"], [data-test-id="pinWrapper"]';

  const PinterestAdapter = {
    collect() {
      const out = [];
      for (const el of document.querySelectorAll(PIN_SEL)) {
        if (el.parentElement && el.parentElement.closest(PIN_SEL)) continue; // 一番外側だけ
        const img = el.querySelector('img[src*="pinimg.com"]');
        const title = normalize(
          [...el.querySelectorAll('[data-test-id="pinTitle"], [data-test-id="pin-title"], [data-test-id="pinrep-footer"], h2, h3')]
            .map((t) => t.textContent)
            .join(" ")
        );
        const alt = normalize((img && img.getAttribute("alt")) || "");
        const text = [title, alt].filter(Boolean).join(" / ");
        // 文字を読みやすいよう、少し大きいサイズ（474x）の画像を使う
        const images = img && /^https:/.test(img.src) ? [img.src.replace(/\/(?:\d+x|originals)\//, "/474x/")] : [];
        if (!text && !images.length) {
          markSkip(el);
          continue;
        }
        const sig = `${text}|${images.join(",")}`;
        if (unchanged(el, sig)) continue;
        out.push({
          el,
          text: text.slice(0, MAX_LEN) || "（画像のみのピン）",
          question: "",
          images,
          kind: "pin",
          bannerInside: true,
          sig,
        });
      }
      return out;
    },
    card: (el) => el,
  };

  // ================= Instagram =================
  // フィードの投稿 = article（キャプション＋画像）。プロフィールや発見タブの一覧 = 投稿へのリンク（画像）。
  // Instagramは画像に自動で説明文（alt：「〜というテキストの画像のようです」など）を付けているので、それも判定に使う。
  const IG_IMG_SEL = 'img[src*="cdninstagram.com"], img[src*="fbcdn.net"]';
  const IG_TILE_SEL = 'a[href*="/p/"], a[href*="/reel/"]';

  // 中に別々の投稿へのリンクが3つ以上ある article は、投稿1件ではなく一覧の入れ物
  function igIsContainer(article) {
    const ids = new Set();
    for (const a of article.querySelectorAll(IG_TILE_SEL)) {
      const m = (a.getAttribute("href") || "").match(/\/(?:p|reel)\/([\w-]+)/);
      if (m) ids.add(m[1]);
      if (ids.size >= 3) return true;
    }
    return false;
  }

  // 投稿1件（article、または一覧の入れ物の中の1件）を判定対象にする
  function igPost(el, out) {
        const caption = [...el.querySelectorAll('h1, span[dir="auto"]')]
          .filter((t) => !t.closest("a, header, button, time") && !t.parentElement.closest('span[dir="auto"]'))
          .map(textOf)
          .filter((t) => t.length > 1)
          .join(" ");
        const imgs = [...el.querySelectorAll(IG_IMG_SEL)].filter((i) => {
          const w = shownWidth(i);
          return w >= 150 && /^https:/.test(i.src); // アイコンは除く
        });
        const alts = imgs.map((i) => normalize(i.getAttribute("alt") || "")).filter(Boolean);
        const text = [caption, ...alts].filter(Boolean).join(" / ");
        // 動画（リール）は画像が無いことが多い。表紙画像（poster）か、再生中の画面を切り出して文字を読む
        const frames = [...el.querySelectorAll("video")].map(videoFrame).filter(Boolean);
        const images = [...new Set([...imgs.map((i) => i.src), ...frames])];
        if (!text && !images.length) {
          markSkip(el);
          return;
        }
        const ad = adsOn() && looksLikeAd(el); // 広告の投稿（日時が無く「広告」「Sponsored」と出ている）
        const sig = `${ad ? "ad|" : ""}${text}|${images.join(",")}`;
        if (unchanged(el, sig)) return;
        out.push({
          el,
          text: text.slice(0, MAX_LEN),
          question: "",
          images: images.slice(0, 2),
          kind: "insta",
          bannerInside: true,
          sig,
          ad,
        });
        }

  // 動画の画面を1枚の画像にする（表紙画像があればそのURL、なければ今の画面を切り出す）。
  // 一度切り出したら、その動画ではずっと同じ画像を使う（何度も判定し直さないため）。
  let lastScrollAt = 0; // 最後にスクロールした時刻（重い処理をスクロール中に避けるため）
  function videoFrame(video) {
    if (video._nfFrame) return video._nfFrame;
    const poster = video.getAttribute("poster");
    if (poster && /^https:/.test(poster)) return (video._nfFrame = poster);
    if (video.readyState < 2 || !video.videoWidth) {
      if (!video._nfWait) {
        video._nfWait = true;
        video.addEventListener("loadeddata", scheduleScan, { once: true }); // 画面が出たらもう一度見る
      }
      return "";
    }
    // 切り出しは少し重いので、スクロール中は後回しにして、手が空いたときに行う
    if (performance.now() - lastScrollAt < 1000) {
      if (!video._nfIdle) {
        video._nfIdle = setTimeout(() => {
          video._nfIdle = null;
          scheduleScan();
        }, 1100);
      }
      return "";
    }
    try {
      const scale = Math.min(1, 560 / video.videoWidth);
      const c = document.createElement("canvas");
      c.width = Math.round(video.videoWidth * scale);
      c.height = Math.round(video.videoHeight * scale);
      c.getContext("2d").drawImage(video, 0, 0, c.width, c.height);
      video._nfFrame = c.toDataURL("image/jpeg", 0.75);
    } catch (e) {
      video._nfFrame = "none"; // 切り出せない動画（安全のためブラウザが禁止している）
    }
    return video._nfFrame === "none" ? "" : video._nfFrame;
  }

  // 一覧の入れ物の中から、投稿1件ずつの要素を探す（投稿へのリンクから、ほかの投稿を含まない一番外側まで上がる）
  function igUnits(container) {
    const units = new Set();
    for (const a of container.querySelectorAll(IG_TILE_SEL)) {
      let u = a;
      // ほかの投稿へのリンクを含まない範囲で上がる。ただし、まだ読み込まれていない投稿（リンクが無い）を
      // 巻き込まないよう、画面1.5枚分より高くなったら止める。
      const limit = (window.innerHeight || 800) * 1.5;
      while (
        u.parentElement &&
        u.parentElement !== container &&
        igPostIds(u.parentElement).size <= 1 &&
        u.parentElement.getBoundingClientRect().height <= limit
      )
        u = u.parentElement;
      // 投稿らしい中身（大きな画像か本文）が無いものは対象にしない
      if (u !== a && (u.querySelector(IG_IMG_SEL) || u.querySelector('span[dir="auto"]'))) units.add(u);
    }
    return [...units].filter((u) => ![...units].some((o) => o !== u && o.contains(u)));
  }
  function igPostIds(el) {
    const ids = new Set();
    for (const a of el.querySelectorAll(IG_TILE_SEL)) {
      const m = (a.getAttribute("href") || "").match(/\/(?:p|reel)\/([\w-]+)/);
      if (m) ids.add(m[1]);
      if (ids.size > 1) break;
    }
    return ids;
  }

  // インスタは投稿の高さを覚えて表示位置を決めている（仮想スクロール）。
  // 投稿を消して高さが変わったら、スクロールしたと知らせて、次の投稿の読み込みを確かめさせる。
  // （「画面の大きさが変わった」と知らせると、インスタが前の投稿の位置へスクロールを戻してしまう）
  let igRelayoutTimer = null;
  function igRelayout() {
    if (igRelayoutTimer) return;
    igRelayoutTimer = setTimeout(() => {
      igRelayoutTimer = null;
      window.dispatchEvent(new Event("scroll"));
    }, 50);
  }

  // 保険：スクロールが止まったとき、画面に投稿が1つも無いのに上には投稿がある（＝読み込みが止まった）なら、
  // 少しだけ動かしてインスタに読み込み直させる。
  let igIdleTimer = null;
  if (/(^|\.)instagram\.com$/.test(location.hostname)) {
    window.addEventListener(
      "scroll",
      () => {
        clearTimeout(igIdleTimer);
        igIdleTimer = setTimeout(() => {
          if (!settings.enabled) return;
          const vh = window.innerHeight;
          const arts = [...document.querySelectorAll("article")].filter((a) => !a.classList.contains("nf-thin"));
          if (!arts.length) return;
          const inView = arts.some((a) => {
            const r = a.getBoundingClientRect();
            return r.bottom > 0 && r.top < vh;
          });
          const above = arts.some((a) => a.getBoundingClientRect().bottom <= 0);
          if (!inView && above) {
            jumpLog("nudge");
            window.scrollBy(0, -1);
            requestAnimationFrame(() => window.scrollBy(0, 1));
          }
        }, 250);
      },
      { passive: true }
    );
  }

  // スクロールが勝手に上へ大きく戻ったときの記録（直前にこの拡張がしたこと）と、その補正
  const jumpEvents = [];
  let lastShrinkAt = -1e9;
  function jumpLog(msg) {
    jumpEvents.push(`${Math.round(performance.now())}ms y=${Math.round(scrollY)} ${msg}`);
    if (jumpEvents.length > 15) jumpEvents.shift();
  }
  // 投稿を縮めたぶんの位置合わせ（インスタ用）。
  // 画面より上にある投稿を縮めると、下の内容が上にずれる。見ている内容が動かないよう、同じ量だけ上にスクロールする。
  // ブラウザ自身の位置合わせ（scroll anchoring）は、ブラウザによって有る・無いがばらばらなので、インスタでは止めて（content.css）、ここで行う。
  let igLastY = scrollY;
  function igScrollBy(dy) {
    if (Math.abs(dy) < 0.5) return;
    window.scrollTo({ top: Math.max(0, scrollY + dy), behavior: "instant" });
    igLastY = scrollY; // 自分で動かしたぶんは「勝手に戻った」と見なさない
    jumpLog(`compensate ${Math.round(dy)}`);
  }
  // 縮める前後で「画面に見えている別の投稿」の位置を測り、ずれたぶんだけスクロールして元の見え方に戻す。
  // （投稿の外側の余白まで含めて、正確に合わせられる）
  function igShrinkKeepingView(card, shrink) {
    const r = card.getBoundingClientRect();
    if (r.top >= 0) return shrink(); // 画面の中・下にある投稿：そのまま縮めて詰める
    let anchor = null;
    for (const a of document.querySelectorAll("article")) {
      if (a === card || card.contains(a) || a.contains(card) || a.closest(".nf-thin")) continue;
      const ar = a.getBoundingClientRect();
      if (ar.bottom > 0 && ar.height > 1) {
        anchor = a;
        break;
      }
    }
    const before = anchor ? anchor.getBoundingClientRect().top : 0;
    shrink();
    if (anchor && anchor.isConnected) igScrollBy(anchor.getBoundingClientRect().top - before);
    else igScrollBy(-(Math.min(r.bottom, 0) - r.top - 1));
  }
  if (/(^|\.)instagram\.com$/.test(location.hostname)) {
    let lastUrl = location.href;
    let userUpAt = -1e9;
    const restores = []; // 直した時刻（直しすぎてインスタと引っぱり合いにならないよう、回数を制限する）
    const markUp = () => (userUpAt = performance.now());
    window.addEventListener("wheel", (e) => e.deltaY < 0 && markUp(), { passive: true, capture: true });
    window.addEventListener(
      "keydown",
      (e) => (/^(ArrowUp|PageUp|Home)$/.test(e.key) || (e.key === " " && e.shiftKey)) && markUp(),
      { capture: true }
    );
    // 指で上に戻す操作（指を下へ動かす）だけを「ユーザーが上へ戻した」とみなす。
    // （iPhone・iPadでは、下へ読み進める指の操作まで数えると、インスタが勝手に戻したのを直せなくなる）
    let touchY = null;
    window.addEventListener("touchstart", (e) => (touchY = e.touches[0] ? e.touches[0].clientY : null), { passive: true, capture: true });
    window.addEventListener(
      "touchmove",
      (e) => {
        const y = e.touches[0] ? e.touches[0].clientY : null;
        if (y !== null && touchY !== null && y - touchY > 4) markUp();
        touchY = y;
      },
      { passive: true, capture: true }
    );
    window.addEventListener("pointerdown", (e) => e.pointerType === "mouse" && markUp(), { passive: true, capture: true }); // スクロールバー・クリック
    window.addEventListener(
      "scroll",
      () => {
        const y = scrollY;
        const now = performance.now();
        const samePage = location.href === lastUrl;
        lastUrl = location.href;
        if (samePage && igLastY - y > 300 && now - userUpAt > 800) {
          // 消した投稿を縮めていると、インスタが「位置の補正」をして上へ戻してしまうことがある
          // （縮めた直後だけでなく、インスタが投稿を作り直したときにも起きる）。
          // ユーザーが上へ操作していないのに大きく戻ったときは、元の位置に戻す。
          while (restores.length && now - restores[0] > 3000) restores.shift();
          const ours = now - lastShrinkAt < 1200 || document.querySelector(".nf-thin");
          if (ours && restores.length < 4) {
            restores.push(now);
            jumpLog(`JUMP ${Math.round(igLastY)} -> ${Math.round(y)} (restored)`);
            window.scrollTo({ top: igLastY, behavior: "instant" });
            return; // igLastY はそのまま
          }
          jumpLog(`JUMP ${Math.round(igLastY)} -> ${Math.round(y)}`);
        }
        igLastY = y;
      },
      { passive: true, capture: true }
    );
  }

  const InstagramAdapter = {
    idOf(el) {
      for (const a of el.querySelectorAll(IG_TILE_SEL)) {
        const m = (a.getAttribute("href") || "").match(/\/(?:p|reel)\/([\w-]+)/);
        if (m) return m[1];
      }
      return "";
    },
    relayout: igRelayout,
    thinRemove: true,
    collect() {
      const out = [];
      // フィードの投稿
      for (const el of document.querySelectorAll("article")) {
        if (el.parentElement && el.parentElement.closest("article")) continue;
        if (igIsContainer(el)) {
          markSkip(el); // 投稿1件ではなく、一覧全体を包んでいる article（消すとページ全体が消える）
          for (const unit of igUnits(el)) igPost(unit, out);
          continue;
        }
        igPost(el, out);
      }
      // プロフィール・発見タブの一覧（投稿の中のリンクは除く）
      for (const el of document.querySelectorAll(IG_TILE_SEL)) {
        const art = el.closest("article");
        if (art && !igIsContainer(art)) continue; // 投稿の中のリンク（日時など）は除く
        const img = el.querySelector(IG_IMG_SEL);
        if (!img) {
          markSkip(el);
          continue;
        }
        const text = normalize(img.getAttribute("alt") || "");
        const images = /^https:/.test(img.src) ? [img.src] : [];
        const sig = `${text}|${images.join(",")}`;
        if (unchanged(el, sig)) continue;
        out.push({ el, text: text || "（画像）", question: "", images, kind: "insta", bannerInside: true, sig });
      }
      return out;
    },
    card: (el) => el,
  };

  // ================= そのほかのSNS（設定だけで対応） =================
  // items: 判定する単位（投稿・コメント）のセレクタ。一番外側の要素だけを使う。
  // text:  本文のセレクタ（なければ要素全体の文字）。attrs: 文字として使う属性（Redditのタイトルなど）。
  // inside: true ならバナーを要素の中に入れて中身をぼかす（カード型）。false なら要素の前に入れる（本文型）。
  // ※ どのサイトもHTMLがよく変わるので、合わなくなったらここを直す。
  const SITE_CONFIGS = [
    { name: "TikTok", host: /(^|\.)tiktok\.com$/,
      groups: [
        { items: "[data-e2e='recommend-list-item-container'], [data-e2e='user-post-item'], [data-e2e='search_top-item'], [data-e2e='search-common-link'], [data-e2e='explore-item']",
          text: "[data-e2e='video-desc'], [data-e2e='search-card-video-caption'], [data-e2e='browse-video-desc'], img[alt]", inside: true },
        { items: "[data-e2e='comment-level-1'], [data-e2e='comment-level-2']", inside: false },
      ] },
    { name: "note", host: /(^|\.)note\.com$/,
      groups: [
        { items: ".m-largeNoteWrapper, .o-timelineNoteItem, .o-noteCard, [class*='NoteCard'], [class*='noteCard'], [class*='TimelineNoteItem']", inside: true },
        { items: ".o-commentAreaComment, [class*='commentItem'], [class*='CommentItem']", inside: true },
      ] },
    { name: "Threads", host: /(^|\.)threads\.(net|com)$/,
      groups: [{ items: "div[data-pressable-container='true']", inside: true }] },
    { name: "Facebook", host: /(^|\.)facebook\.com$/,
      groups: [{ items: "div[role='article']", text: "div[dir='auto'], span[dir='auto']", inside: true }] },
    { name: "Reddit", host: /(^|\.)reddit\.com$/,
      groups: [
        { items: "shreddit-post", attrs: ["post-title"], text: "[slot='title'], [slot='text-body']", inside: true },
        { items: "shreddit-comment [slot='comment'], .thing.comment .usertext-body", inside: false },
        { items: ".thing.link", text: "a.title", inside: true },
      ] },
    { name: "Bluesky", host: /(^|\.)bsky\.app$/,
      groups: [{ items: "[data-testid^='feedItem-by-'], [data-testid^='postThreadItem-by-']", text: "[data-testid='postText']", inside: true }] },
    { name: "Yahoo!知恵袋", host: /(^|\.)chiebukuro\.yahoo\.co\.jp$/,
      groups: [{ items: "[class*='ClapLv1AnswerItem'], [class*='AnswerItem'], [class*='QuestionItem'], [class*='answerItem'], [class*='questionItem']", inside: true }] },
    { name: "Yahoo!ニュース", host: /(^|\.)news\.yahoo\.co\.jp$/,
      groups: [{ items: "[class*='CommentItem'], [class*='commentItem'], article[class*='comment'], article[class*='Comment']", inside: true }] },
    { name: "5ちゃんねる", host: /(^|\.)(5ch\.net|5ch\.io|bbspink\.com)$/,
      groups: [{ items: ".post, dl.thread > dd", inside: true }] },
    { name: "LinkedIn", host: /(^|\.)linkedin\.com$/,
      groups: [{ items: ".feed-shared-update-v2, .comments-comment-item, .comments-comment-entity", inside: true }] },
    { name: "Tumblr", host: /(^|\.)tumblr\.com$/,
      groups: [{ items: "article", inside: true }] },
    { name: "Mastodon", host: /(^|\.)(mastodon\.social|mstdn\.jp|pawoo\.net|fedibird\.com|mastodon\.cloud|mas\.to)$/,
      groups: [{ items: ".status, .detailed-status", text: ".status__content, .e-content", inside: true }] },
    { name: "Misskey", host: /(^|\.)(misskey\.io|misskey\.art|nijimiss\.moe)$/,
      groups: [{ items: "article", inside: true }] },
    { name: "はてなブックマーク", host: /(^|\.)b\.hatena\.ne\.jp$/,
      groups: [{ items: ".entry-comment-contents, .js-bookmark-item, li.entry-comment", inside: true }] },
  ];

  function makeGenericAdapter(config) {
    const all = config.groups.map((g) => g.items).join(",");
    return {
      allSelector: all,
      collect() {
        const out = [];
        for (const group of config.groups) {
          for (const el of document.querySelectorAll(group.items)) {
            if (el.parentElement && el.parentElement.closest(all)) continue; // 一番外側だけ
            if (el.closest('[contenteditable="true"], textarea, form')) {
              markSkip(el);
              continue;
            }
            const parts = [];
            for (const a of group.attrs || []) if (el.getAttribute(a)) parts.push(el.getAttribute(a));
            if (group.text) {
              const found = [...el.querySelectorAll(group.text)];
              for (const t of found) {
                if (t.tagName === "IMG") parts.push(t.getAttribute("alt") || "");
                else if (!found.some((o) => o !== t && o.contains(t))) parts.push(textOf(t)); // 入れ子は外側だけ
              }
            }
            let text = normalize([...new Set(parts.filter(Boolean))].join(" "));
            if (!text) text = textOf(el);
            const imgs = group.inside ? bigImages(el) : [];
            if (text.length < 2 && !imgs.length) {
              markSkip(el, text);
              continue;
            }
            const sig = `${text}|${imgs.join(",")}`;
            if (unchanged(el, sig)) continue;
            out.push({
              el,
              text: text.slice(0, MAX_LEN) || "（画像のみ）",
              question: "",
              images: imgs.slice(0, 2),
              kind: "post",
              site: config.name,
              bannerInside: group.inside,
              sig,
            });
          }
        }
        return out;
      },
      card: (el) => el,
    };
  }

  // 画面に大きく表示されている画像（アイコンなどの小さい画像は除く）
  function bigImages(el) {
    return [
      ...new Set(
        [...el.querySelectorAll("img")]
          .filter((img) => /^https:/.test(img.currentSrc || img.src || ""))
          .filter((img) => shownWidth(img) >= 150)
          .map((img) => img.currentSrc || img.src)
      ),
    ];
  }

  // 判定が終わるまで見えなくするCSSを、設定で対応したサイトの分だけページに入れる
  function injectPreHideStyle(selector) {
    const style = document.createElement("style");
    style.textContent =
      `html[data-nf-active] :is(${selector}):not(:is(${selector}) *):is(:not([data-nf-state]), [data-nf-state="pending"])` +
      `{opacity:0 !important;pointer-events:none !important;}`;
    (document.head || document.documentElement).appendChild(style);
  }

  // =========================================
  const host = location.hostname;
  const siteConfig = SITE_CONFIGS.find((c) => c.host.test(host));
  const adapter = /(^|\.)youtube\.com$/.test(host)
    ? YouTubeAdapter
    : /(^|\.)(x|twitter)\.com$/.test(host)
      ? XAdapter
      : /(^|\.)pinterest\./.test(host)
        ? PinterestAdapter
        : /(^|\.)instagram\.com$/.test(host)
          ? InstagramAdapter
          : siteConfig
            ? makeGenericAdapter(siteConfig)
            : QuoraAdapter;
  if (adapter.allSelector) injectPreHideStyle(adapter.allSelector);
  // サイト名を付けておく（content.css の「判定前は見えなくする」をサイトごとに効かせるため）
  document.documentElement.dataset.nfSite =
    adapter === YouTubeAdapter ? "youtube" : adapter === XAdapter ? "x" : adapter === PinterestAdapter ? "pinterest" : adapter === InstagramAdapter ? "instagram" : siteConfig ? "other" : "quora";

  let settings = { ...DEFAULTS };
  // 広告を消すか（全体の入り切りと「広告をブロック」の両方が入りのとき）
  let settingsReady = false; // 保存された設定を読み終えたか（読み終える前に、既定値のまま広告を飛ばさないように）
  const adsOn = () => settingsReady && settings.enabled && settings.blockAds !== false;

  // 強さ（1〜10、10が一番厳しい）→ ぼかす点数のしきい値（10→10点、5→55点、1→91点）
  const thresholdOf = (level) => 100 - Math.max(1, Math.min(10, Number(level) || 10)) * 9;
  const cache = new Map();   // key -> { score, reason }
  const pending = new Map(); // key -> [elements]
  const items = new Map();   // key -> { text, question, images, kind }
  let queue = [];
  let flushTimer = null;
  let scanQueued = false;
  const ocrQueue = []; // 画像の文字（OCR）を後から読む分のキー
  const stats = { checked: 0, flagged: 0, errors: 0, videoAds: 0 };

  // 判定しない要素（短すぎる文・入力欄・タイトルがまだ無いカード）は skip にして、先読み非表示を外す。
  // 中身が変わったら（_nfSig が変わったら）判定し直す。
  function markSkip(el, sig = "") {
    if (el.dataset.nfState === "skip" && el._nfSig === sig) return;
    if (el.dataset.nfState && el.dataset.nfState !== "skip") resetEl(el);
    el.dataset.nfState = "skip";
    el._nfSig = sig;
  }

  // 処理済みで、中身も変わっていない要素は飛ばす（YouTubeは要素を使い回すので中身の変化を見る）
  function unchanged(el, sig) {
    return Boolean(el.dataset.nfState) && el._nfSig === sig;
  }

  // ---------- スキャン ----------
  // Xなどは、一覧の枠（カード）を使い回して中身だけ入れ替える。
  // 消した投稿が入れ替わったあとも枠が消えたままにならないよう、持ち主がいなくなった印を外す。
  // 消したカードの持ち主（そのカードを消す理由になっている投稿）。読み込みの途中などで、1つのカードを複数の投稿が共有することがある
  function addOwner(card, o) {
    (card._nfOwners || (card._nfOwners = new Set())).add(o);
    card._nfOwner = o;
  }
  function cardOwners(card) {
    const live = [];
    for (const o of card._nfOwners || []) {
      if (o.isConnected && card.contains(o) && (o.dataset.nfState === "flagged" || o.dataset.nfState === "ad") && o._nfCard === card) live.push(o);
    }
    return live;
  }

  let quoraRescopeAt = 0;
  // Quora：消したカード（や消したまとまり）の中に、新しく要素が入ってきたもの。
  // 読み込みの途中では、一覧に最初の投稿しか無いことがあり、そのとき「投稿1件分」が一覧全体になってしまう。
  // 次の投稿が入ってきた瞬間に選び直す（画面に描かれる前に）。
  const quoraDirty = new Set();
  function onMutations(records) {
    // このフレームでもう調べたあとでも、すぐ調べ直す変化：
    // ・判定済みで見えている投稿（ok / skip）の中身が変わった（YouTubeが表示中の動画を別の動画に入れ替えるなど）
    // ・見えていた投稿が、新しい要素に作り直された
    // 次のフレームまで待つと、判定前の中身がそのまま一瞬描かれてしまう
    let urgent = false;
    if (scansThisFrame >= SCANS_PER_FRAME) {
      const VISIBLE = '[data-nf-state="ok"], [data-nf-state="skip"]';
      for (const r of records) {
        const t = r.target.nodeType === 1 ? r.target : r.target.parentElement;
        if (t && t.closest(VISIBLE)) {
          urgent = true;
          break;
        }
        for (const n of r.removedNodes) {
          if (n.nodeType === 1 && (n.matches('[data-nf-state="ok"]') || n.querySelector('[data-nf-state="ok"]'))) {
            urgent = true;
            break;
          }
        }
        if (urgent) break;
      }
    }
    if (adapter === QuoraAdapter) {
      for (const r of records) {
        if (r.type !== "childList" || !r.addedNodes.length || r.target.nodeType !== 1) continue;
        const hid = r.target.closest(".nf-removed, .nf-group-hidden");
        if (hid) quoraDirty.add(hid);
      }
    }
    scheduleScan(urgent);
  }

  function sweepStale() {
    sweepHeld();
    // 新しく中身が入ってきた、消したカード・まとまりを選び直す
    if (quoraDirty.size) {
      const dirty = [...quoraDirty];
      quoraDirty.clear();
      for (const card of dirty) {
        if (card.classList.contains("nf-group-hidden")) {
          scheduleGroupUpdate();
          continue;
        }
        if (!card.classList.contains("nf-removed")) continue;
        // 別の投稿が入ってきて広すぎになったときだけ選び直す（読み込み途中の小さい変化では縮めない）
        for (const o of cardOwners(card)) {
          if (!quoraTooWide(card, o)) continue;
          const nc = findQuoraCard(o);
          if (nc !== card && !nc.contains(card)) quoraMoveCard(card, o, nc);
        }
      }
    }
    // 念のための見直し（上で拾えなかった変化）。重いので2秒に1回まで
    const now = performance.now();
    const rescope = adapter === QuoraAdapter && now - quoraRescopeAt > 2000;
    if (rescope) {
      quoraRescopeAt = now;
      scheduleGroupUpdate(); // まとまりに新しい質問が読み込まれたら、また表示する
    }
    for (const card of document.querySelectorAll(".nf-removed, .nf-thin")) {
      const owners = cardOwners(card);
      if (!owners.length) {
        card.classList.remove("nf-removed", "nf-thin");
        if (card._nfNote) card._nfNote.remove();
        card._nfNote = null;
        for (const x of card._nfOwners || []) if (x._nfCard === card) x._nfCard = null;
        card._nfOwner = null;
        card._nfOwners = null;
        continue;
      }
      const o = owners[0];
      card._nfOwner = o;
      // Quora：消した範囲に、あとから別の投稿（別の操作ボタン）が入ってきたら（読み込みで一覧が伸びたときなど）、
      // 範囲が広すぎたということなので、1件分に選び直す。
      // （以前は本文の長さなどで判断していて、肩書きや質問を「別の投稿」と見間違え、本文だけ消して抜け殻を残していた）
      if (adapter !== QuoraAdapter || !card.classList.contains("nf-removed")) continue;
      // 自分の操作ボタンがまだ読み込まれていないうちに決めたカード（小さすぎるかもしれない）は、
      // ボタンが読み込まれたら、投稿1件分の大きさに広げる
      if (card._nfProv > 0) {
        card._nfProv--;
        let settled = true;
        for (const ow of owners) {
          const nc = findQuoraCard(ow);
          if (nc !== card && (ow._nfQOwn || nc.contains(card))) quoraMoveCard(card, ow, nc);
          else if (!ow._nfQOwn) settled = false;
        }
        if (settled) card._nfProv = 0;
        continue;
      }
      if (rescope && card !== o && quoraTooWide(card, o)) {
        const nc = findQuoraCard(o);
        if (nc !== card && !nc.contains(card)) quoraMoveCard(card, o, nc);
      }
    }
  }

  // 同じ投稿で、画像が消えた・入れ替わっただけ（文章と文脈は同じ）か。
  // Xの動画・GIFは、再生が始まるとサムネイル画像が動画に入れ替わり、止まると画像に戻る。
  // そのたびに判定し直すと、画像の文字で消した投稿が、文章だけの判定で「問題なし」になって出たり消えたりする。
  function sameMediaPost(prev, entry) {
    if (!prev || prev.kind !== entry.kind || prev.question !== entry.question || prev.text !== entry.text) return false;
    const base = (u) => String(u).split("?")[0];
    const old = new Set((prev.images || []).map(base));
    const cur = (entry.images || []).map(base);
    return cur.every((u) => old.has(u)) || cur.some((u) => old.has(u));
  }

  function keepFlagged(el, entry) {
    // 画像が入れ替わっただけなら、前の判定（画像の文字で消した結果）のまま消しておく。
    // 判定に使った内容（_nfEntry）は前のまま残す（画像が戻ったときも同じ投稿だと分かるように）
    if (sameMediaPost(el._nfEntry, entry)) {
      el._nfSig = entry.sig;
      return true;
    }
    const key = `${entry.kind}|${entry.question}|${entry.images.join(",")}|${entry.text}`;
    const item = { text: entry.text, question: entry.question, images: entry.images, kind: entry.kind, site: entry.site };
    const result = cache.get(key) || (settings.provider === "keyword" ? localKeywordResult(item) : null);
    if (!result || result.score < thresholdOf(settings.level)) return false;
    cache.set(key, result);
    el._nfSig = entry.sig;
    el._nfEntry = entry;
    el.dataset.nfScore = String(result.score);
    el.dataset.nfReason = result.reason || "";
    return true;
  }

  function scan() {
    if (!settings.enabled) return;
    quoraGen++; // ページが変わったかもしれないので、Quoraのカードは計算し直す
    sweepStale();
    for (const entry of adapter.collect()) {
      const { el } = entry;
      // すでに消している投稿の中身が少し変わっただけ（いいね数・コメントなど）で、まだネガティブなら、
      // いったん表示してから消し直すことはしない（一瞬でも高さが変わると、スクロール位置がずれる）
      if (!entry.ad && el.dataset.nfState === "flagged" && keepFlagged(el, entry)) continue;
      if (el.dataset.nfState) resetEl(el); // 中身が変わった（または skip だった・前は広告だった）ので判定し直す
      if (el.parentElement && el.parentElement.closest("[data-nf-state]:not([data-nf-state=\"skip\"])")) continue; // 外側が判定済みなら中は飛ばす
      // 広告は判定せず、いつもカードごと消す（「ぼかす」「隠す」の設定でも消す）
      if (entry.ad) {
        removeAd(el, entry);
        continue;
      }

      // 判定結果を覚えておく目印。画像のURLは「?」より前だけを使う。
      // Xは動画が再生されるたびに、同じ絵でもURLの後ろ（大きさなどの指定）が変わる。
      // そこまで目印に入れると、作り直されるたびに「初めて見る投稿」になり、
      // 文章だけで「問題なし」と出してしまう→画像を読んでまた消す、を繰り返して点滅する。
      const key = `${entry.kind}|${entry.question}|${entry.images.map(imgKey).join(",")}|${entry.text}`;
      el.dataset.nfState = "pending";
      el._nfSig = entry.sig;
      el._nfEntry = entry;
      el._nfPendingAt = Date.now();

      if (cache.has(key)) {
        apply(el, cache.get(key));
        continue;
      }
      const item = { text: entry.text, question: entry.question, images: entry.images, kind: entry.kind, site: entry.site };
      const local = settings.provider === "keyword" ? localKeywordResult(item) : null;
      if (local) {
        cache.set(key, local);
        // 画像をこれから読むなら、表示する前にぼかしておく（読む前に中身が見えてしまうのを防ぐ）
        if (needsOcr(item) && local.score < thresholdOf(settings.level)) holdOcrMedia(el, entry);
        apply(el, local);
        if (needsOcr(item)) {
          ocrQueue.push({ key, item, els: [el] });
          runOcrQueue();
        }
        continue;
      }
      if (pending.has(key)) {
        pending.get(key).push(el);
      } else {
        pending.set(key, [el]);
        items.set(key, { text: entry.text, question: entry.question, images: entry.images, kind: entry.kind, site: entry.site });
        queue.push(key);
      }
    }
    if (queue.length >= BATCH) flush();
    else if (queue.length && !flushTimer) flushTimer = setTimeout(flush, 20);
  }

  // ページが変わるたびに待ち直す（デバウンス）と、YouTubeのように変化し続けるページでは
  // いつまでも判定が始まらない。そこで「次の描画の前に1回だけ」まとめて走らせる（スロットル）。
  // 変化を見つけたら、画面に描かれる前（同じフレームの中）に調べる。
  // 1フレームに何度も変化が来たときは、描画直前（requestAnimationFrame）にまとめてもう1回だけ調べる。
  // 1フレームに調べる回数の上限。
  // X：Reactが、描画の直前（requestAnimationFrame の中）にポストを作り直すことがある。
  // 上限1回だと、作り直したポストを調べる前に描かれてしまい、判定前（透明）のまま一瞬消える＝チカチカする。
  // Xはポストの数が少なく1回の調べが軽いので、同じフレームの中でも（6回まで）すぐ調べる。
  const SCANS_PER_FRAME = adapter === XAdapter ? 6 : 1;
  let scansThisFrame = 0;
  let frameResetQueued = false;
  function scheduleScan(urgent) {
    // urgent（見えている投稿の中身が変わった）ときは、上限を超えても8回まではすぐ調べる
    if (scansThisFrame < SCANS_PER_FRAME || (urgent && scansThisFrame < 8)) {
      scansThisFrame++;
      scanQueued = false;
      scan();
      if (!frameResetQueued) {
        frameResetQueued = true;
        const next = () => {
          frameResetQueued = false;
          scansThisFrame = 0;
          if (scanQueued) scheduleScan();
        };
        if (typeof requestAnimationFrame === "function" && !document.hidden) requestAnimationFrame(next);
        else setTimeout(next, 50); // 裏のタブでは requestAnimationFrame が止まる
      }
    } else {
      scanQueued = true;
    }
  }

  // 判定が長引いた要素は見えるようにする（万一止まっても、ページが真っ白にならないように）
  // ・判定中のまま6秒たったもの
  // ・判定前は透明にしている要素なのに、4秒たっても一度も判定されていないもの（拡張のバグやサイトの変更への保険）
  const PRE_HIDDEN = [
    YT_VIDEO_SEL, YT_COMMENT_SEL, X_POST_SEL, PIN_SEL, QUORA_SEL,
    "article", 'a[href*="/p/"]', 'a[href*="/reel/"]',
    adapter.allSelector,
  ].filter(Boolean).join(",");
  const firstSeen = new WeakMap();
  setInterval(() => {
    const now = Date.now();
    for (const el of document.querySelectorAll('[data-nf-state="pending"]')) {
      if (now - (el._nfPendingAt || now) > 6000) el.dataset.nfState = "slow";
    }
    if (!document.documentElement.dataset.nfActive) return;
    for (const el of document.querySelectorAll(PRE_HIDDEN)) {
      if (el.dataset.nfState) continue;
      if (!firstSeen.has(el)) firstSeen.set(el, now);
      else if (now - firstSeen.get(el) > 4000) el.dataset.nfState = "slow";
    }
  }, 1000);

  // 「完全に消す」のときは、html に印を付ける（YouTubeで消した跡の空白を詰めるCSSを効かせる）
  function markAction() {
    document.documentElement.dataset.nfAction = settings.enabled ? settings.action : "off";
    document.documentElement.dataset.nfYtShelves = settings.enabled && settings.ytHideShelves ? "hide" : "show";
    // 広告の枠を隠すかどうか。content.css は、ここが show でない限り広告を隠す
    // （設定を読み込む前から隠しておき、広告が一瞬見えないようにするため。切りのときだけ show にして見せる）
    document.documentElement.dataset.nfAds = adsOn() ? "hide" : "show";
  }

  // ---------- 判定依頼 ----------
  async function flush() {
    clearTimeout(flushTimer);
    flushTimer = null;
    while (queue.length) {
      const keys = queue.splice(0, BATCH);
      const batch = keys.map((k) => items.get(k));
      let res;
      try {
        res = await chrome.runtime.sendMessage({ type: "classify", items: batch, skipOcr: true });
      } catch (e) {
        res = { error: String(e && e.message ? e.message : e) };
      }
      keys.forEach((k, i) => {
        const els = pending.get(k) || [];
        pending.delete(k);
        items.delete(k);
        const result = res && res.results && res.results[i];
        if (!res || res.error || typeof (result && result.score) !== "number") {
          stats.errors++;
          els.forEach((el) => (el.dataset.nfState = "error"));
          return;
        }
        cache.set(k, result);
        // 画像がある投稿は、画像の文字（OCR）を後から読んで判定し直す（Claudeは最初から画像を見ている）
        const willOcr = needsOcr(batch[i]) && result.score < thresholdOf(settings.level);
        if (willOcr) els.forEach((el) => holdOcrMedia(el, el._nfEntry));
        els.forEach((el) => apply(el, result));
        if (needsOcr(batch[i])) ocrQueue.push({ key: k, item: batch[i], els });
      });
      runOcrQueue();
      if (res && res.error) console.warn("[NegFilter]", res.error);
    }
  }

  // ---------- 2段階目：画像の文字（OCR） ----------
  const needsOcr = (item) => settings.ocr && settings.provider !== "claude" && item.images && item.images.length > 0;

  // ---------- 画像を読み終わるまで、その画像だけぼかす ----------
  // 画像の文字で消す投稿は、読み取りが終わるまで判定できない。読み取りは時間がかかるので、
  // その間はサムネイルをぼかしておく（タイトルも大きさもそのままなので、ページの形は変わらない）。
  const HOLD_CLASS = "nf-ocr-wait";
  const HOLD_MAX_MS = 12000; // ぼかしてからこれだけたったら、まだ待つかどうかを考える
  const HOLD_LIMIT_MS = 40000; // 画面に見えたまま、ここまで待たされたら諦めて表示する
  const OCR_STUCK_MS = 20000; // 1件の読み取りがこれより長くかかっていたら、止まったとみなす
  const heldEls = new Set();
  const ocrRunning = new Map(); // いま読んでいる分 → 読み始めた時刻
  // ぼかしている投稿が画面に見えているか（画面の中で待たされた時間だけを数えるため）。
  // 自分で位置を測ると、そのたびにページの計算（レイアウト）をやり直させて重くなるので、ブラウザに知らせてもらう
  const holdSeen = new IntersectionObserver((entries) => {
    const now = performance.now();
    for (const e of entries) e.target._nfSeenAt = e.isIntersecting ? e.target._nfSeenAt || now : 0;
  });
  let lastHoldSweep = 0;
  const baseUrl = (u) => String(u || "").split("?")[0];
  // 目印に使う画像の文字列。動画から切り出した画面（data:）はそのまま使う（別の投稿と混ざらないように）
  const imgKey = (u) => (/^data:/.test(u) ? u : baseUrl(u));

  // ぼかす相手：これから読む画像そのもの（アイコンや、読まない画像はぼかさない）。
  // URLが同じものを探す。見つからないときは、大きい画像だけぼかす
  // （YouTubeは、ページに出ている画像とは別の大きさのサムネイルを読むので、URLが一致しない）。
  const HOLD_MIN_W = 100; // これより小さい画像（アイコンなど）はぼかさない

  // X（React Native Web という作りのサイト）では、見えている絵は <img> ではなく、
  // となりの div の背景（style の background-image）に描かれている。<img> は透明（opacity:0）で、
  // 右クリックで保存するためだけに置いてある。透明な <img> をぼかしても見た目は何も変わらず、
  // 読み終わるまで画像がそのまま見えてしまう。そのときは画像の枠（<img> の親）ごとぼかす。
  // 見分けるのは、となりに背景の絵を持つ div があるかどうかだけ（見た目の計算をやり直させないよう、
  // getComputedStyle は使わず、要素に直接書かれた style だけを見る）
  function visibleMedia(m) {
    const p = m.parentElement;
    if (m.tagName !== "IMG" || !p) return m;
    for (const c of p.children) if (c !== m && c.style && c.style.backgroundImage) return p;
    return m;
  }

  function holdTargets(el, entry) {
    const urls = entry.images || [];
    if (!urls.length) return [];
    const bases = urls.filter((u) => !/^data:/.test(u)).map(baseUrl);
    const fromVideo = urls.some((u) => /^data:/.test(u)); // 動画から切り出した画面
    const byUrl = [];
    const big = [];
    for (const m of el.querySelectorAll("img, video")) {
      const isVideo = m.tagName === "VIDEO";
      const src = baseUrl(isVideo ? m.getAttribute("poster") : m.currentSrc || m.src);
      if (src && bases.includes(src)) {
        byUrl.push(visibleMedia(m));
        continue;
      }
      if (isVideo ? fromVideo : shownWidth(m) >= HOLD_MIN_W) big.push(visibleMedia(m));
    }
    return byUrl.length ? byUrl : big;
  }

  function holdOcrMedia(el, entry) {
    if (!settings.ocrHold) return;
    const targets = holdTargets(el, entry || el._nfEntry || {});
    if (!targets.length) return;
    for (const m of targets) m.classList.add(HOLD_CLASS);
    if (!el._nfHeld) {
      el._nfSeenAt = 0;
      holdSeen.observe(el);
    }
    el._nfHeld = true;
    heldEls.add(el);
    clearTimeout(el._nfHoldTimer);
    el._nfHoldTimer = setTimeout(() => holdTimeUp(el), HOLD_MAX_MS);
  }

  // ぼかしてから12秒たったとき。読み取りの順番を待っているだけなら、もう少し待つ
  // （前は12秒で必ず外していたので、読む画像が多いと、消すはずの画像が読み終わる前に一瞬見えていた）。
  // 読み取りそのものが止まっているとき・順番待ちに入っていないときは、諦めて表示する
  function holdTimeUp(el) {
    el._nfHoldTimer = null;
    const now = performance.now();
    const mine = (job) => job.els.includes(el);
    const waiting = ocrQueue.some(mine) || [...ocrRunning.keys()].some(mine);
    const stuck = [...ocrRunning.values()].some((t) => now - t > OCR_STUCK_MS);
    // 画面の外にある間は、待った時間に数えない（見えていないので、ぼかしたままでも困らない）。
    // 画面の中で長く待たされたときだけ、諦めて表示する
    const tooLong = el._nfSeenAt > 0 && now - el._nfSeenAt > HOLD_LIMIT_MS;
    if (!waiting || stuck || tooLong || !el.isConnected) {
      releaseOcrMedia(el);
      return;
    }
    el._nfHoldTimer = setTimeout(() => holdTimeUp(el), 1000);
  }

  function releaseOcrMedia(el) {
    if (el._nfHoldTimer) {
      clearTimeout(el._nfHoldTimer);
      el._nfHoldTimer = null;
    }
    heldEls.delete(el);
    if (!el._nfHeld) return;
    el._nfHeld = false;
    holdSeen.unobserve(el);
    el._nfSeenAt = 0;
    for (const m of el.querySelectorAll("." + HOLD_CLASS)) m.classList.remove(HOLD_CLASS);
  }

  // 使い回された画像などに、ぼかしが残らないようにする（0.4秒に1回まで）
  function sweepHeld() {
    if (!heldEls.size) return;
    const now = performance.now();
    if (now - lastHoldSweep < 400) return;
    lastHoldSweep = now;
    for (const el of [...heldEls]) if (!el.isConnected) releaseOcrMedia(el);
    for (const m of document.querySelectorAll("." + HOLD_CLASS)) {
      const host = m.closest("[data-nf-state]");
      if (!host || !host._nfHeld) m.classList.remove(HOLD_CLASS);
    }
  }

  // 画像の文字読み取りは重いので、1件ずつ、画面の近くにある投稿だけ読む。
  // 遠くにある投稿は、スクロールして近づいてから読む。
  const OCR_PARALLEL = 1;
  let ocrActive = 0;

  // スクロール中は画像の文字読み取りを始めない（重い処理がスクロールと重なると、かくかくする）。
  // 止まってから1秒たったら再開する。
  let ocrResumeTimer = null;
  window.addEventListener("scroll", () => (lastScrollAt = performance.now()), { passive: true, capture: true });
  function runOcrQueue() {
    if (ocrActive >= OCR_PARALLEL || !ocrQueue.length) return;
    const quiet = performance.now() - lastScrollAt;
    // ぼかして待つ設定のときは、早くぼかしを外したいので、スクロールが止まってすぐ読み始める
    const wait = settings.ocrHold ? 250 : 1000;
    if (quiet < wait) {
      clearTimeout(ocrResumeTimer);
      ocrResumeTimer = setTimeout(runOcrQueue, wait + 20 - quiet);
      return;
    }
    const vh = window.innerHeight || 800;
    // 位置は1回だけ測る（並べ替えの中で何度も測ると、そのたびに再レイアウトが起きる）
    const tops = new Map();
    for (let i = ocrQueue.length - 1; i >= 0; i--) {
      const t = topOf(ocrQueue[i].els);
      if (t === Infinity) ocrQueue.splice(i, 1); // ページから消えた
      else tops.set(ocrQueue[i], t);
    }
    // 読む順番：①いま画面に見えている投稿 ②このあとスクロールで出てくる下の投稿（止まっている間に先に読んでおく）
    // ③もう通り過ぎた上の投稿。同じ順位の中では、画面に近いものから
    const near = ocrQueue.filter((j) => tops.get(j) > -vh && tops.get(j) < vh * 3);
    const rank = (t) => (t > -vh * 0.3 && t < vh ? 0 : t >= vh ? 1 : 2);
    near.sort((a, b) => {
      const ta = tops.get(a);
      const tb = tops.get(b);
      return rank(ta) - rank(tb) || Math.abs(ta) - Math.abs(tb);
    });
    while (ocrActive < OCR_PARALLEL && near.length) {
      const job = near.shift();
      ocrQueue.splice(ocrQueue.indexOf(job), 1);
      ocrActive++;
      ocrRunning.set(job, performance.now());
      ocrOneJob(job).finally(() => {
        ocrRunning.delete(job);
        ocrActive--;
        runOcrQueue();
      });
    }
  }
  let ocrScrollTimer = null;
  window.addEventListener(
    "scroll",
    () => {
      if (ocrScrollTimer || !ocrQueue.length) return;
      ocrScrollTimer = setTimeout(() => {
        ocrScrollTimer = null;
        runOcrQueue();
      }, 300);
    },
    { passive: true, capture: true }
  );

  async function ocrOneJob(job) {
    try {
      await ocrOneJobInner(job);
    } finally {
      for (const el of job.els) releaseOcrMedia(el); // 読めても読めなくても、ぼかしは必ず外す
    }
  }

  async function ocrOneJobInner({ key, item, els }) {
    const alive = els.filter((el) => el.isConnected && el._nfEntry && cache.get(key));
    if (!alive.length) return;
    let res;
    try {
      res = await chrome.runtime.sendMessage({ type: "classify", items: [item] });
    } catch (e) {
      return;
    }
    const result = res && res.results && res.results[0];
    if (!result || typeof result.score !== "number") return;
    const before = cache.get(key);
    if (!before || result.score <= before.score) return; // 画像で点が上がったときだけ反映
    cache.set(key, result);
    for (const el of alive) {
      if (el.dataset.nfState === "revealed") continue;
      unflag(el);
      stats.checked--;
      apply(el, result);
    }
  }

  function topOf(els) {
    const el = els.find((e) => e.isConnected);
    if (!el) return Infinity;
    const r = el.getBoundingClientRect();
    if (!r.width && !r.height) return Infinity; // 消した・隠した投稿
    return r.top;
  }

  // ---------- 表示 ----------
  function apply(el, result) {
    if (!el.isConnected) return;
    el.dataset.nfScore = String(result.score);
    el.dataset.nfReason = result.reason || "";
    stats.checked++;
    if (result.score >= thresholdOf(settings.level)) flag(el, result.score, result.reason);
    else el.dataset.nfState = "ok";
  }

  // 投稿をカードごと消す（バナーも出さない）。消せなかった（投稿1件にしては大きすぎた）ときは false
  function removeCard(el, entry) {
    let card = adapter.card(el, entry);
    // インスタ（特にiPhone・iPadの画面）では、投稿が「高さの決まった入れ物」に1つだけ入っていることがある。
    // 投稿だけ縮めると入れ物の高さが残り、黒い空白になる。投稿しか入っていない入れ物ごと縮める。
    if (adapter.thinRemove) {
      for (let i = 0; i < 4; i++) {
        const p = card.parentElement;
        if (!p || p === document.body || p.children.length !== 1) break;
        card = p;
      }
    }
    // 安全装置：画面の3倍より高いものは投稿1件ではない（一覧ごと消すとスクロール位置が先頭に戻ってしまう）
    if (!card._nfMode && card.getBoundingClientRect().height > (window.innerHeight || 800) * 3) return false;
    // インスタは、投稿の高さを覚えて表示位置を決めている（仮想スクロール）。
    // 高さを0にすると位置がずれて、スクロールした先が真っ黒になる。そこで高さは残したまま見えなくする。
    // インスタは「どの投稿が画面に入ったか」を見て次の投稿を読み込む。
    // 高さ0（display:none）だと画面に入ったことにならず、読み込みが止まって下が真っ黒になる。
    // そこでインスタだけは、高さ1pxの見えない線として残す（見た目は詰まる）。
    let mode = "nf-removed";
    if (adapter.thinRemove) {
      // インスタでは、消した投稿は「高さ1pxの見えない線」にする（高さ0だと次の投稿の読み込みが止まるため）。
      // 以前は画面より上の投稿を「高さを残して見えなくする」ようにしていたが、
      // 上に戻ったときに投稿1件分の黒い空白として残ってしまうので、やめた。
      // 代わりに、画面より上の部分が縮むぶんだけスクロール位置を合わせて、見ている内容が動かないようにする。
      const fresh = !card._nfMode;
      mode = "nf-thin";
      card._nfMode = mode;
      if (fresh) {
        const r = card.getBoundingClientRect();
        jumpLog(`${mode} top=${Math.round(r.top)} h=${Math.round(r.height)} id=${adapter.idOf ? adapter.idOf(card) : ""}`);
      }
      lastShrinkAt = performance.now();
      igShrinkKeepingView(card, () => card.classList.add(mode));
    }
    card.classList.add(mode);
    if (adapter.relayout) adapter.relayout();
    addOwner(card, el);
    el._nfCard = card;
    if (adapter === QuoraAdapter) card._nfProv = el._nfQOwn === false ? 40 : 0; // 40回のスキャンの間、広げ直しを試す
    scheduleGroupUpdate();
    return true;
  }

  // 広告を消す。点数は付けない（強さや表示方法を変えたときの、判定し直しの対象にしない）
  function removeAd(el, entry) {
    el._nfSig = entry.sig;
    el._nfEntry = entry;
    el.dataset.nfState = "ad";
    if (!removeCard(el, entry)) el.dataset.nfState = "ok"; // 何も隠さない（間違って一覧ごと消すより安全）
  }

  function flag(el, score, reason) {
    const entry = el._nfEntry || {};
    if (el._nfBanner || el._nfHost || el._nfCard) unflag(el); // 二重にバナーを付けない
    el.dataset.nfState = "flagged";
    stats.flagged++;

    // 完全に消す：バナーも出さず、カードごと非表示にする
    if (settings.action === "remove") {
      if (!removeCard(el, entry)) {
        el.dataset.nfState = "ok"; // 何も隠さない（間違って一覧ごと消すより安全）
        stats.flagged--;
      }
      return;
    }

    const cls = settings.action === "hide" ? "nf-hidden" : "nf-blurred";

    // カードごとぼかす相手：YouTubeなどの動画・投稿カードはその要素、Quoraの回答は質問・投稿者を含むカード
    let host = null;
    if (entry.bannerInside) host = el;
    else if (entry.kind === "answer" || entry.kind === "question") {
      const card = adapter.card(el, entry);
      if (card !== el) host = card;
    }

    if (host) {
      // 同じカードの中で複数（質問と回答など）が引っかかっても、バナーは1枚にまとめる
      if (host._nfBanner && host._nfBanner.isConnected) {
        host._nfMembers.add(el);
        el._nfHost = host;
        updateBanner(host._nfBanner, score, reason);
      } else {
        const banner = makeBanner(host, score, reason);
        host.prepend(banner);
        host._nfBanner = banner;
        host._nfMembers = new Set([el]);
        el._nfHost = host;
      }
      // カードの一番上のバナー以外（質問・投稿者・本文・画像…）をまとめてぼかす
      for (const child of host.children) if (child !== host._nfBanner) child.classList.add(cls);
    } else {
      const banner = makeBanner(el, score, reason);
      el.classList.add(cls);
      el.before(banner);
      el._nfBanner = banner;
      el._nfMembers = new Set([el]);
      // 回答内の画像なども一緒にぼかす／隠す
      el._nfExtras = (entry.extras || []).filter((x) => !el.contains(x));
      el._nfExtras.forEach((x) => x.classList.add(cls));
    }
  }

  // owner：バナーを持っている要素（カード、または本文そのもの）
  function makeBanner(owner, score, reason) {
    const banner = document.createElement("div");
    banner.className = "nf-banner";
    banner._nfScore = score;
    banner._nfReasons = [];
    const label = document.createElement("span");
    label.className = "nf-label";
    const title = document.createElement("strong");
    const why = document.createElement("span");
    why.className = "nf-reason";
    label.append(title, why);
    const btn = document.createElement("button");
    btn.type = "button";
    btn.textContent = tr("bannerShow");
    // サイト側のクリック処理（投稿を開くなど）に横取りされないよう、押した瞬間の段階で止める
    const stop = (ev) => {
      ev.preventDefault();
      ev.stopPropagation();
      ev.stopImmediatePropagation();
    };
    for (const type of ["pointerdown", "mousedown", "pointerup", "mouseup"]) btn.addEventListener(type, stop, true);
    btn.addEventListener(
      "click",
      (ev) => {
        stop(ev);
        reveal(owner);
      },
      true
    );
    banner.append(label, btn);
    updateBanner(banner, score, reason);
    return banner;
  }

  function updateBanner(banner, score, reason) {
    banner._nfScore = Math.max(banner._nfScore || 0, score);
    if (reason && !banner._nfReasons.includes(reason)) banner._nfReasons.push(reason);
    banner.querySelector("strong").textContent = tr("bannerTitle", [String(banner._nfScore)]);
    banner.querySelector(".nf-reason").textContent = banner._nfReasons.length
      ? tr("bannerReason") + banner._nfReasons.join(" ／ ")
      : "";
  }

  // 「表示する」：このバナーにまとめられている投稿をすべて表示する
  function reveal(owner) {
    const members = [...(owner._nfMembers || [owner])];
    for (const m of members) {
      unflag(m);
      m.dataset.nfState = "revealed";
    }
    if (owner._nfBanner) owner._nfBanner.remove();
    owner._nfBanner = null;
  }

  function unflag(el) {
    el.classList.remove("nf-blurred", "nf-hidden");
    const host = el._nfHost;
    if (host) {
      if (host._nfMembers) host._nfMembers.delete(el);
      // カードの中にまだ引っかかっている投稿が残っていれば、ぼかしとバナーはそのまま
      if (!host._nfMembers || host._nfMembers.size === 0) {
        for (const c of host.querySelectorAll(":scope > .nf-blurred, :scope > .nf-hidden")) {
          c.classList.remove("nf-blurred", "nf-hidden");
        }
        if (host._nfBanner) host._nfBanner.remove();
        host._nfBanner = null;
        host._nfMembers = null;
      }
    }
    el._nfHost = null;
    (el._nfExtras || []).forEach((x) => x.classList.remove("nf-blurred", "nf-hidden"));
    el._nfExtras = null;
    if (el._nfCard) {
      const c = el._nfCard;
      if (c._nfOwners) c._nfOwners.delete(el);
      el._nfCard = null;
      if (!cardOwners(c).length) {
        c.classList.remove("nf-removed", "nf-thin");
        scheduleGroupUpdate();
        if (c._nfNote) c._nfNote.remove();
        c._nfNote = null;
      }
    }
    el._nfCard = null;
    if (el._nfBanner) el._nfBanner.remove();
    el._nfBanner = null;
    el._nfMembers = null;
  }

  function resetEl(el) {
    unflag(el);
    releaseOcrMedia(el);
    delete el.dataset.nfState;
    delete el.dataset.nfScore;
    delete el.dataset.nfReason;
    el._nfSig = null;
    el._nfEntry = null;
  }

  // しきい値や表示方法が変わったとき、判定済みの要素に反映し直す
  function refreshAll() {
    stats.flagged = 0;
    if (!adsOn()) document.querySelectorAll('[data-nf-state="ad"]').forEach(resetEl); // 全体を切ったときは、消した広告も戻す
    document.querySelectorAll("[data-nf-score]").forEach((el) => {
      if (el.dataset.nfState === "revealed") return;
      unflag(el);
      const score = Number(el.dataset.nfScore);
      if (settings.enabled && score >= thresholdOf(settings.level)) flag(el, score, el.dataset.nfReason);
      else el.dataset.nfState = "ok";
    });
  }

  // 判定方式が変わったときは、全部やり直す
  function resetAll() {
    cache.clear();
    pending.clear();
    items.clear();
    queue = [];
    Object.assign(stats, { checked: 0, flagged: 0, errors: 0 });
    document.querySelectorAll("[data-nf-state]").forEach(resetEl);
    document.querySelectorAll(".nf-banner").forEach((b) => b.remove());
    scan();
  }

  // ---------- YouTube の動画広告を飛ばす ----------
  // 動画の前や途中に入る広告は、本編と同じ <video> で流れ、その間はプレーヤーに ad-showing という印が付く。
  // 印が付いている間だけ、最後まで早送りする（「スキップ」が出ていれば押す）。終わったら速さを元に戻す。
  // 音は触らない（iPhone では、音を消した動画を後から鳴らそうとすると、止まってしまうことがあるため）。
  // 動画の出来事（再生・時間の進み）は親へは伝わらないが、document で「捕まえる」形にすると全部受け取れる。
  const YT_SKIP_SEL = ".ytp-skip-ad-button, .ytp-ad-skip-button, .ytp-ad-skip-button-modern, .ytp-ad-skip-button-slot button, button[id^='skip-button']";
  const FAST = 16;
  function ytAdTick(e) {
    const v = e.target;
    if (!(v instanceof HTMLVideoElement)) return;
    const player = v.closest(".html5-video-player");
    if (!player) return;
    if (adsOn() && player.classList.contains("ad-showing")) {
      if (!v._nfAd) {
        v._nfAd = true;
        stats.videoAds++;
      }
      try {
        if (v.playbackRate !== FAST) v.playbackRate = FAST;
      } catch {}
      // 長さが分かっていれば、終わりの手前まで飛ばす
      if (Number.isFinite(v.duration) && v.duration > 0.5 && v.currentTime < v.duration - 0.3) {
        try {
          v.currentTime = v.duration - 0.1;
        } catch {}
      }
      const skip = player.querySelector(YT_SKIP_SEL);
      if (skip) skip.click();
      return;
    }
    if (v._nfAd) {
      v._nfAd = false;
      // YouTube が本編の速さに戻していなければ、広告の前の速さ（なければ1倍）に戻す
      if (v.playbackRate === FAST) {
        try {
          v.playbackRate = v._nfRate || 1;
        } catch {}
      }
      return;
    }
    if (v.playbackRate !== FAST) v._nfRate = v.playbackRate; // 本編の速さを覚えておく
  }
  if (adapter === YouTubeAdapter) {
    for (const type of ["loadedmetadata", "durationchange", "playing", "timeupdate"]) document.addEventListener(type, ytAdTick, true);
  }

  // content.css で隠している広告の枠（数を数えるためだけに使う。隠しているのは content.css）
  const AD_BOX_SEL = [
    "ytd-ad-slot-renderer", "ad-slot-renderer", "#player-ads", "ytd-merch-shelf-renderer",
    "[class*='dom_annotate_ad_']", ".dom_annotate_google_ad:not(.dom_annotate_google_ad .dom_annotate_google_ad)",
    "shreddit-ad-post", "shreddit-comments-page-ad", "shreddit-sidebar-ad",
  ].join(",");
  const adCount = () =>
    document.querySelectorAll('[data-nf-state="ad"]').length + (adsOn() ? document.querySelectorAll(AD_BOX_SEL).length + stats.videoAds : 0);

  // ---------- 起動 ----------
  chrome.storage.sync.get(DEFAULTS).then((s) => {
    settings = { ...DEFAULTS, ...s };
    settingsReady = true;
    IS_JA = acSetLang(settings.uiLang) === "ja";
    if (!settings.enabled) delete document.documentElement.dataset.nfActive;
    markAction();
    scan();
    // document_start で動くので、body ができる前から html 全体を見張る
    new MutationObserver(onMutations).observe(document.documentElement, {
      childList: true,
      subtree: true,
      characterData: true,
    });
    document.addEventListener("DOMContentLoaded", scheduleScan);
  });

  chrome.storage.onChanged.addListener((changes, area) => {
    if (area !== "sync") return;
    const prev = { ...settings };
    for (const [k, v] of Object.entries(changes)) settings[k] = v.newValue;
    if (changes.uiLang) IS_JA = acSetLang(settings.uiLang) === "ja";
    if (settings.enabled) document.documentElement.dataset.nfActive = "1";
    else delete document.documentElement.dataset.nfActive;
    markAction();
    if (
      prev.provider !== settings.provider ||
      prev.strictness !== settings.strictness ||
      prev.illness !== settings.illness ||
      prev.gambling !== settings.gambling ||
      prev.religion !== settings.religion ||
      prev.ocr !== settings.ocr ||
      prev.ocrHold !== settings.ocrHold ||
      prev.blockAds !== settings.blockAds ||
      (!prev.enabled && settings.enabled)
    ) {
      resetAll();
    } else {
      refreshAll();
    }
  });

  chrome.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
    if (msg && msg.type === "stats") {
      sendResponse({ ...stats, flagged: document.querySelectorAll('[data-nf-state="flagged"]').length, ads: adCount() });
    }
    if (msg && msg.type === "diag") {
      // 不具合の報告用：このページで拡張機能がしたことの要約（投稿の中身は含めない）
      const count = (sel) => document.querySelectorAll(sel).length;
      const lines = [
        `v${chrome.runtime.getManifest().version} site=${document.documentElement.dataset.nfSite || "-"} lang=${AC_LANG}`,
        `y=${Math.round(scrollY)} vh=${innerHeight} docH=${document.documentElement.scrollHeight} ua=${navigator.userAgent.slice(0, 60)}`,
        `settings: ${settings.provider}/${settings.strictness}/lv${settings.level}/${settings.action}/ocr=${settings.ocr}`,
        `flagged=${count('[data-nf-state="flagged"]')} ok=${count('[data-nf-state="ok"]')} pending=${count('[data-nf-state="pending"]')} slow=${count('[data-nf-state="slow"]')} thin=${count(".nf-thin")} removed=${count(".nf-removed")}`,
        // 画像の文字読み取り：順番待ち・読んでいる最中・ぼかして待っている投稿の数
        `ocr: hold=${settings.ocrHold} queue=${ocrQueue.length} reading=${ocrRunning.size} held=${heldEls.size} blurred=${count("." + HOLD_CLASS)}`,
        // 広告：消した投稿・隠した枠・飛ばした動画広告の数
        `ads: on=${adsOn()} posts=${count('[data-nf-state="ad"]')} boxes=${count(AD_BOX_SEL)} video=${stats.videoAds} player=${count(".html5-video-player.ad-showing")}`,
      ];
      const arts = [...document.querySelectorAll("article")].slice(0, 12);
      if (arts.length) {
        lines.push("-- articles --");
        for (const a of arts) {
          const r = a.getBoundingClientRect();
          const box = a.closest(".nf-thin") ? " THIN" : "";
          // ぼかしている所（X は <img> ではなく画像の枠をぼかすので、DIV と出るのが正しい）
          const held = [...a.querySelectorAll("." + HOLD_CLASS)].map((m) => m.tagName).join("+");
          lines.push(`top=${Math.round(r.top)} h=${Math.round(r.height)} ${a.dataset.nfState || "-"}${box}${held ? " blur=" + held : ""}`);
        }
        const p = arts[0].parentElement;
        if (p) {
          const c = getComputedStyle(p);
          lines.push(`list: kids=${p.children.length} pt=${c.paddingTop} pb=${c.paddingBottom} pos=${c.position}`);
        }
      }
      if (adapter === QuoraAdapter) {
        lines.push("-- quora --");
        quoraGen++;
        const short = (e) => `${e.tagName.toLowerCase()}.${String(e.className || "").split(/\s+/).filter((c) => c && !c.startsWith("nf-")).slice(0, 3).join(".").slice(0, 60)}`;
        const all = [];
        quoraAnchorsIn(document.body, all, 500);
        lines.push(`buttons=${all.length} bodies=${count(QUORA_BODY)} removed=${count(".nf-removed")} groups=${count(".nf-group-hidden")}`);
        for (const el of [...document.querySelectorAll('[data-nf-state="flagged"]')].slice(0, 3)) {
          const trace = [];
          const card = computeQuoraCard(el, trace);
          const now = el._nfCard || null;
          lines.push(`EL ${short(el)} card=${card === el ? "self" : short(card)} hidden=${now ? (now === card ? "card" : short(now)) : "-"} len=${textOf(el).length}`);
          // 長いときは、最初の3段と、カードの前後だけ（iPadの画面に収まるように）
          const ci = trace.findIndex(([a]) => a === card);
          const end = Math.min(trace.length, (ci >= 0 ? ci : trace.length - 1) + 2);
          trace.forEach(([a, why], d) => {
            if (d >= 3 && d < end - 5) {
              if (d === 3) lines.push(" …");
              return;
            }
            if (d >= end) return;
            lines.push(` ${d} ${short(a)} kids=${a.children.length} ${why}${a === card ? " <CARD" : ""}${a.classList.contains("nf-removed") ? " REMOVED" : ""}`);
          });
        }
      }
      if (adapter === YouTubeAdapter) {
        // YouTube：パソコン版（ytd-）とスマホ版（ytm-）のどちらの部品が、いくつ見つかったか。
        // 見つからない部品があれば、YouTube の作りが変わったということ
        lines.push("-- youtube --");
        const parts = ["ytd-rich-item-renderer", "yt-lockup-view-model", "ytm-rich-item-renderer", "ytm-video-with-context-renderer",
          "ytm-shorts-lockup-view-model", "ytm-comment-renderer", "grid-shelf-view-model", "ytm-reel-shelf-renderer"];
        lines.push(parts.map((k) => `${k.replace(/-(renderer|view-model)$/, "")}=${count(k)}`).join(" "));
        const shelves = [...document.querySelectorAll("grid-shelf-view-model, ytm-reel-shelf-renderer, ytd-reel-shelf-renderer, ytm-rich-section-renderer, ytd-rich-section-renderer")];
        lines.push(`videos=${count(YT_VIDEO_SEL)} comments=${count(YT_COMMENT_SEL)} shelves=${document.documentElement.dataset.nfYtShelves || "-"} hidden=${shelves.filter((e) => getComputedStyle(e).display === "none").length}/${shelves.length}`);
      }
      // 消した理由（点数と、引っかかった言葉。投稿の文章そのものは含めない）
      const fl = [...document.querySelectorAll('[data-nf-state="flagged"]')];
      if (fl.length) {
        lines.push("-- flagged --");
        for (const el of fl.slice(0, 14)) {
          const c = el._nfCard;
          const hid = c ? (c.classList.contains("nf-removed") || c.classList.contains("nf-thin") ? "hid" : "SHOWN") : el._nfBanner || el._nfHost ? "blur" : "none";
          lines.push(`${el.dataset.nfScore || "?"} ${el._nfEntry ? el._nfEntry.kind : ""} ${hid} ${String(el.dataset.nfReason || "").slice(0, 50)}`);
        }
      }
      if (adapter === XAdapter) {
        lines.push("-- x --");
        lines.push(`tweet=${count('article[data-testid="tweet"]')} roleArticle=${count('article[role="article"]')} article=${count("article")} tweetText=${count('[data-testid="tweetText"]')} lang=${count("article div[lang]")}`);
        const a0 = document.querySelector("article");
        if (a0) lines.push(`a0 testid=${a0.getAttribute("data-testid") || "-"} role=${a0.getAttribute("role") || "-"} state=${a0.dataset.nfState || "-"}`);
        // 消したポストの外側の作り（空白の原因を調べる用）：ポスト→外側へ、行の候補と、その並びの高さ
        const fl0 = [...document.querySelectorAll('article[data-nf-state="flagged"]')].slice(0, 2);
        for (const a of fl0) {
          const card = a._nfCard;
          let n = a;
          lines.push("chain:");
          for (let i = 0; i < 9 && n && n !== document.body; i++) {
            const cs = getComputedStyle(n);
            const st = (n.getAttribute("style") || "").replace(/\s+/g, "").slice(0, 70);
            lines.push(` ${i} ${n.tagName.toLowerCase()} k=${n.children.length} h=${Math.round(n.getBoundingClientRect().height)} ${cs.display}/${cs.position}${n === card ? " <CARD" : ""}${n.classList.contains("nf-removed") ? " REM" : ""}${st ? " st=" + st : ""}`);
            n = n.parentElement;
          }
        }
        const c0 = fl0[0] && fl0[0]._nfCard;
        if (c0 && c0.parentElement) {
          lines.push("siblings:");
          const kids = [...c0.parentElement.children];
          const at = kids.indexOf(c0);
          kids.slice(Math.max(0, at - 3), at + 6).forEach((k, i) => {
            lines.push(` ${k === c0 ? "*" : " "}h=${Math.round(k.getBoundingClientRect().height)} art=${k.querySelectorAll("article").length}${k.classList.contains("nf-removed") ? " REM" : ""} ${(k.getAttribute("style") || "").replace(/\s+/g, "").slice(0, 60)}`);
          });
        }
        lines.push(`scanErr=${xLastError || "-"} lexicon=${typeof scoreByLexicon} artText=${[...document.querySelectorAll("article")].slice(0, 4).map((a) => textOf(a).length).join("/")}`);
      }
      lines.push("-- log --", ...jumpEvents);
      sendResponse({ text: lines.join("\n") });
    }
  });
})();

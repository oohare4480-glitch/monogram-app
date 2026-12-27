// Quora アルゴリズムチェッカー — service worker
// 判定方式（Chrome内蔵AI / Claude API / キーワード）を切り替えてスコアを返す。

// Chromeはservice worker（importScriptsで読み込む）、Firefoxはmanifestのscriptsで読み込み済み
if (typeof NEG_SYSTEM_PROMPT === "undefined" && typeof importScripts === "function") {
  importScripts("i18n.js", "prompt.js", "lexicon_words.js", "lexicon.js");
}

const DEFAULTS = { enabled: true, provider: "keyword", strictness: "strict", illness: true, gambling: true, religion: true, ytHideShelves: true, blockAds: true, ocr: true, level: 10, action: "remove" };
const LOCAL_DEFAULTS = { apiKey: "", model: "claude-haiku-5-5" };
const t = (key, subs) => acT(key, subs);
// 表示に使われている言語（_locales のどちらが選ばれたか）。バナーやポップアップと必ずそろう。
let IS_JA = AC_LANG === "ja";
// 表示言語の設定（自動／日本語／English）
chrome.storage.sync.get({ uiLang: "auto" }).then((s) => (IS_JA = acSetLang(s.uiLang) === "ja"));
chrome.storage.onChanged.addListener((c, area) => {
  if (area === "sync" && c.uiLang) IS_JA = acSetLang(c.uiLang.newValue) === "ja";
});

// 辞書のカテゴリ名（日本語）→ 英語表示
const CATEGORY_EN = {
  "脅し・暴言": "Threat/abuse", "悪口": "Insult", "見下し": "Condescension", "煽り・嘲笑": "Mockery",
  "恨み・憎しみ": "Hatred", "怒り": "Anger", "嫌悪": "Disgust", "絶望": "Despair", "悲しみ": "Sadness",
  "恐怖・不安": "Fear/anxiety", "否定的な評価": "Negativity", "暗い話題": "Dark topic", "病気・健康": "Illness/health",
  "ギャンブル・借金": "Gambling/debt", "トラブル・揉め事": "Trouble/scandal", "宗教": "Religion", "下品・性的な言葉": "Vulgar/sexual",
};
const categoryLabel = (c) => (IS_JA ? c : CATEGORY_EN[c] || c);

const cache = new Map(); // `${provider}|${text}` -> score
const CACHE_MAX = 3000;

// ---------- 広告の配信元からの読み込みを止める ----------
// 止める先の一覧は rules/ads.json（tools/adblock_domains.txt から作る）。ブラウザ自身が止めるので、ページの中身は読まない。
// 全体の入り切りと「広告をブロック」の両方が入りのときだけ、その一覧を使う（切ると、すぐ止めなくなる）
async function syncAdRules() {
  const dnr = chrome.declarativeNetRequest;
  if (!dnr || !dnr.updateEnabledRulesets) return;
  try {
    const s = await chrome.storage.sync.get({ enabled: true, blockAds: true });
    const on = s.enabled !== false && s.blockAds !== false;
    const now = await dnr.getEnabledRulesets();
    if (now.includes("ads") === on) return;
    await dnr.updateEnabledRulesets(on ? { enableRulesetIds: ["ads"] } : { disableRulesetIds: ["ads"] });
  } catch (e) {
    console.warn("ad rules:", e);
  }
}
syncAdRules();
chrome.storage.onChanged.addListener((c, area) => {
  if (area === "sync" && (c.enabled || c.blockAds)) syncAdRules();
});

// 初めて入れたときに、使い方・設定ガイドを開く
chrome.runtime.onInstalled.addListener(({ reason }) => {
  if (reason === "install") chrome.tabs.create({ url: chrome.runtime.getURL("guide.html") });
});

chrome.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
  if (msg?.type !== "classify") return false;
  classify(msg.items, Boolean(msg.skipOcr))
    .then((results) => sendResponse({ results }))
    .catch((e) => sendResponse({ error: String(e?.message || e) }));
  return true; // 非同期で返す
});

// items: [{ text: 回答本文, question: 質問タイトル（なければ空） }]
// skipOcr: 1段階目（すぐ返す）。画像の文字は読まずに判定する
async function classify(items, skipOcr = false) {
  const { provider, strictness, ocr, illness, gambling, religion } = await chrome.storage.sync.get(DEFAULTS);
  const topics = { illness, gambling, religion }; // 話題フィルター
  const useOcr = ocr && !skipOcr && provider !== "claude";
  const keyOf = (it) => `${provider}|${strictness}|${illness}|${gambling}|${religion}|${useOcr}|${it.kind}|${it.question || ""}|${(it.images || []).join(",")}|${it.text}`;
  const out = new Array(items.length);
  const todo = [];
  items.forEach((it, i) => {
    const k = keyOf(it);
    if (cache.has(k)) out[i] = cache.get(k);
    else todo.push(i);
  });
  if (!todo.length) return out;

  let batch = todo.map((i) => items[i]);
  // Claude以外は画像を見られないので、画像の文字をOCRで読んで本文に足す
  if (useOcr) batch = await withOcrText(batch);
  let scores;
  try {
    if (provider === "claude") scores = await classifyClaude(batch, strictness, topics);
    else if (provider === "builtin") scores = await classifyBuiltin(batch, strictness, topics);
    else scores = batch.map((it) => keywordScore(scoringText(it), strictness, it.ocrText, topics, it.kind, it));
    await chrome.storage.session.set({ lastError: "" });
  } catch (e) {
    // AIが使えないときはキーワード判定で代用し、エラーはポップアップに表示する
    const message = String(e?.message || e);
    await chrome.storage.session.set({ lastError: message });
    console.warn("[NegFilter] fallback to keyword:", message);
    scores = batch.map((it) => keywordScore(scoringText(it), strictness, it.ocrText, topics, it.kind, it));
  }

  todo.forEach((i, j) => {
    out[i] = scores[j];
    if (!batch[j].ocrFailed) cache.set(keyOf(items[i]), scores[j]);
  });
  while (cache.size > CACHE_MAX) cache.delete(cache.keys().next().value);
  return out;
}

// Quoraの回答は質問と一緒に表示されるので、質問文も含めて採点する
// （YouTubeのコメントの文脈＝動画タイトルは採点に含めない）
function scoringText(it) {
  return it.kind === "answer" && it.question ? `${it.question}\n${it.text}` : it.text;
}

// ---------- 画像の文字（OCR） ----------
// Firefox：backgroundページで直接動かす（manifestでocr.jsを読み込み済み）
// Chrome：service workerではWorkerが使えないので、offscreen documentで動かす
let ocrWarn = ""; // 最後の runOcr で、読めなかった画像があればその理由
async function runOcr(urls) {
  if (typeof ocrImages === "function") {
    const text = await ocrImages(urls);
    ocrWarn = ocrTakeError();
    return text;
  }
  if (!chrome.offscreen) throw new Error("このブラウザではOCRを動かせません");
  await ensureOffscreen();
  // 作ったばかりの offscreen はスクリプトの読み込み中で、まだ受け取れないことがあるので少し待って再送する
  for (let attempt = 0; ; attempt++) {
    try {
      const res = await chrome.runtime.sendMessage({ target: "offscreen", type: "ocr", urls });
      if (!res || res.error) throw new Error(res?.error || "OCRの応答がありません");
      ocrWarn = res.warn || "";
      return res.text || "";
    } catch (e) {
      if (attempt >= 8 || !/Receiving end does not exist|Could not establish connection/.test(String(e))) throw e;
      await new Promise((r) => setTimeout(r, 250));
    }
  }
}

async function withOcrText(batch) {
  const out = [];
  for (const it of batch) {
    const urls = it.images || [];
    if (!urls.length) {
      out.push(it);
      continue;
    }
    let ocrText = "";
    const t0 = Date.now();
    try {
      ocrText = await runOcr(urls);
    } catch (e) {
      console.warn("[NegFilter] OCR unavailable:", e?.message || e);
      noteOcr(Date.now() - t0, "", String(e?.message || e));
      out.push({ ...it, ocrFailed: true }); // 失敗した結果は覚えない（次に見たときに読み直す）
      continue;
    }
    noteOcr(Date.now() - t0, ocrText, ocrWarn);
    out.push(ocrText ? { ...it, text: `${it.text}\n画像の文字：${ocrText}`, ocrText } : it); // 区切りの文言は内部用
  }
  return out;
}

// 画像の文字読み取りの様子を、診断表示のために残す（ブラウザを閉じるまで。iPhone で動いているかを確かめる用）
// n=読んだ回数 text=文字が見つかった回数 fail=読めなかった回数 last/max=かかった時間 err=最後に読めなかった理由
let ocrStat = null;
async function noteOcr(ms, text, err) {
  try {
    if (!ocrStat) ocrStat = (await chrome.storage.session.get({ ocrStat: null })).ocrStat || { n: 0, text: 0, fail: 0, last: 0, max: 0, err: "" };
    ocrStat.n++;
    if (text) ocrStat.text++;
    if (err) {
      ocrStat.fail++;
      ocrStat.err = String(err).slice(0, 120);
    }
    if (typeof ocrEngine === "string" && ocrEngine) ocrStat.eng = ocrEngine; // vision＝iPhone の文字認識、tesseract＝同梱のもの
    ocrStat.last = Math.round(ms);
    ocrStat.max = Math.max(ocrStat.max, ocrStat.last);
    await chrome.storage.session.set({ ocrStat });
  } catch {}
}

// ---------- Claude API ----------
const KIND_LABELS = {
  answer: "Quora answer",
  video: "YouTube video (title + thumbnail image)",
  // Quoraの回答は画像付きのことがある
  comment: "YouTube comment",
  post: "X (Twitter) post (text + attached images)",
  pin: "Pinterest pin (title/description + image)",
  insta: "Instagram post (caption, image descriptions + images)",
};

// items: [{ text, question（文脈）, images（画像URLの配列）, kind }]
async function classifyClaude(items, strictness, topics, withImages = true) {
  const { apiKey, model } = await chrome.storage.local.get(LOCAL_DEFAULTS);
  if (!apiKey) throw new Error(t("errNoKey"));
  // Firefox：外部への送信に同意していなければ送らない（キーワード判定で代用される）
  if (typeof browser !== "undefined" && typeof browser.runtime?.getBrowserInfo === "function") {
    const ok = await browser.permissions.contains({ data_collection: ["websiteContent"] }).catch(() => true);
    if (!ok) throw new Error(t("errNoConsent"));
  }

  const clean = (s) => String(s || "").replace(/<\/?(post|context|text|images)[^>]*>/gi, "");
  const content = [
    {
      type: "text",
      text:
        `Rate these ${items.length} posts. Score each post's <text> together with its attached images, if any follow ` +
        `(read any text written inside the images, such as captions and subtitles, and judge it too). ` +
        `For a Quora answer, the question in <context> is displayed with it, so score the question's negativity too ` +
        `(a hostile or inflammatory question makes the post negative). For a YouTube comment, <context> is only background.`,
    },
  ];
  items.forEach((it, i) => {
    const imgs = withImages ? it.images || [] : [];
    const type = it.site ? `${it.site} post or comment` : KIND_LABELS[it.kind] || "post";
    let t = `<post id="${i}" type="${type}">\n`;
    if (it.question) t += `<context>${clean(it.question)}</context>\n`;
    t += `<text>\n${clean(it.text)}\n</text>\n`;
    if (imgs.length) t += `<images>the next ${imgs.length} image(s) belong to this post</images>\n`;
    t += `</post>`;
    content.push({ type: "text", text: t });
    for (const url of imgs) {
      // 動画から切り出した画面（data: URL）は、画像データそのものとして送る
      const m = /^data:(image\/(?:jpeg|png|webp));base64,(.+)$/.exec(url);
      content.push(
        m
          ? { type: "image", source: { type: "base64", media_type: m[1], data: m[2] } }
          : { type: "image", source: { type: "url", url } }
      );
    }
  });
  content.push({
    type: "text",
    text:
      `Reply with JSON only, one item per post in id order, like ` +
      (IS_JA
        ? `{"results":[{"score":12,"reason":"穏やかな意見"},{"score":85,"reason":"サムネに流血の画像"}]}. ` +
          `"reason" is a short Japanese explanation (under 30 characters) of why the post got that score.`
        : `{"results":[{"score":12,"reason":"calm opinion"},{"score":85,"reason":"bloody image in thumbnail"}]}. ` +
          `"reason" is a short English explanation (under 8 words) of why the post got that score.`),
  });

  const res = await fetch("https://api.anthropic.com/v1/messages", {
    method: "POST",
    headers: {
      "content-type": "application/json",
      "x-api-key": apiKey,
      "anthropic-version": "2023-06-01",
      "anthropic-dangerous-direct-browser-access": "true",
    },
    body: JSON.stringify({
      model: model || LOCAL_DEFAULTS.model,
      max_tokens: 100 + items.length * 60,
      system: negSystemPrompt(strictness, topics),
      messages: [{ role: "user", content }],
    }),
  });

  if (!res.ok) {
    const body = await res.text().catch(() => "");
    // サムネ画像が取得できない（削除された動画など）と400になるので、画像なしでやり直す
    if (res.status === 400 && withImages && items.some((it) => (it.images || []).length)) {
      console.warn("[NegFilter] retry without thumbnails:", body.slice(0, 200));
      return classifyClaude(items, strictness, topics, false);
    }
    throw new Error(`Claude APIエラー ${res.status}: ${body.slice(0, 200)}`);
  }
  const data = await res.json();
  const text = (data.content || []).map((c) => c.text || "").join("");
  const match = text.match(/\{[\s\S]*\}/);
  if (!match) throw new Error("Claudeの返答を読み取れませんでした");
  const results = JSON.parse(match[0]).results;
  if (!Array.isArray(results) || results.length !== items.length) {
    throw new Error("Claudeの返答の件数が合いません");
  }
  return results.map((r) => toResult(r?.score, r?.reason));
}

// ---------- Chrome内蔵AI（offscreen document 経由） ----------
let creating = null;
async function ensureOffscreen() {
  if (creating) await creating; // 作成中なら、読み込みが終わるまで待つ
  if (!chrome.offscreen) {
    throw new Error(t("errNoBuiltin"));
  }
  if (await chrome.offscreen.hasDocument()) return;
  if (!creating) {
    creating = chrome.offscreen
      .createDocument({
        url: "offscreen.html",
        reasons: ["DOM_PARSER"],
        justification: "Chrome内蔵AI（Prompt API）で投稿を判定するため",
      })
      .finally(() => (creating = null));
  }
  await creating;
}

async function classifyBuiltin(items, strictness, topics) {
  await ensureOffscreen();
  const res = await chrome.runtime.sendMessage({ target: "offscreen", type: "classify", items, strictness, topics, lang: IS_JA ? "ja" : "en" });
  if (!res) throw new Error("内蔵AIから応答がありません");
  if (res.error) throw new Error(res.error);
  return res.results.map((r) => toResult(r?.score, r?.reason));
}

// ---------- キーワード判定（AIなし）：lexicon.js の重み付き辞書で採点 ----------
function keywordScore(text, strictness = "normal", ocrText = "", topics = {}, kind = "", it = null) {
  const opts = { lenientLong: kind === "insta", ...(kind === "answer" && it ? answerScoringOpts(it.question || "", it.text) : {}) };
  const { score, hits } = scoreByLexicon(text, strictness, topics, opts);
  const shown = hits.filter((h) => h.weight >= 15).slice(0, 4);
  const body = ocrText ? text.slice(0, text.lastIndexOf("\n画像の文字：")) : text;
  // 画像の中の文字で見つかった言葉には（画像）と付ける
  const label = (h) =>
    `${categoryLabel(h.category)}${IS_JA ? "「" : ' "'}${h.word}${IS_JA ? "」" : '"'}` +
    `${ocrText && !body.includes(h.word) ? t("reasonImage") : ""}`;
  const reason = shown.length ? shown.map(label).join(IS_JA ? "／" : " / ") : t("reasonNone");
  return toResult(score, reason);
}

// 判定結果は { score: 0〜100, reason: "理由" } の形にそろえる
function toResult(score, reason) {
  return { score: clamp(score), reason: String(reason || "").slice(0, 80) };
}

function clamp(n) {
  n = Math.round(Number(n));
  if (!Number.isFinite(n)) return 0;
  return Math.max(0, Math.min(100, n));
}

// Chrome内蔵AI（Gemini Nano / Prompt API）で1件ずつ採点する。
// Prompt APIはワーカーでは使えないため、service workerではなくこのoffscreen documentで動かす。

const AI_OPTIONS = {
  expectedInputs: [{ type: "text", languages: ["ja", "en"] }],
  expectedOutputs: [{ type: "text", languages: ["ja", "en"] }],
};

const SCHEMA = {
  type: "object",
  properties: {
    score: { type: "integer", minimum: 0, maximum: 100 },
    reason: { type: "string", maxLength: 60 },
  },
  required: ["score", "reason"],
};

const bases = {}; // strictness -> session
let chain = Promise.resolve();
// 同時に何件も走らせないよう直列化
let LANG = "ja"; // 理由を書く言語（ブラウザの言語に合わせる）

async function getBase(strictness, topics) {
  const id = `${strictness}|${JSON.stringify(topics || {})}`;
  if (bases[id]) return bases[id];
  if (typeof LanguageModel === "undefined") {
    throw new Error("このChromeは内蔵AI（Prompt API）に対応していません");
  }
  const availability = await LanguageModel.availability(AI_OPTIONS);
  if (availability !== "available") {
    throw new Error(`内蔵AIモデルがまだ使えません（状態: ${availability}）。ポップアップの「内蔵AIを準備」を押してください`);
  }
  bases[id] = await LanguageModel.create({
    ...AI_OPTIONS,
    initialPrompts: [{ role: "system", content: negSystemPrompt(strictness, topics) }],
  });
  return bases[id];
}

async function scoreOne({ text, question, kind }, strictness, topics) {
  const session = await (await getBase(strictness, topics)).clone();
  try {
    const q = !question
      ? ""
      : kind === "answer"
        ? `Question (shown with the answer; score its negativity too):\n"""\n${question}\n"""\n`
        : `Context (do not score it):\n"""\n${question}\n"""\n`;
    const reply = await session.prompt(`${q}Post to rate:\n"""\n${text}\n"""\nRate this post. Give "reason" as a short ${LANG === "en" ? "English explanation (under 8 words)" : "Japanese explanation (under 30 characters)"}.`, {
      responseConstraint: SCHEMA,
    });
    const r = JSON.parse(reply);
    return { score: Number(r.score) || 0, reason: String(r.reason || "") };
  } finally {
    session.destroy();
  }
}

chrome.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
  if (msg?.target !== "offscreen" || msg.type !== "classify") return false;
  const job = chain.then(async () => {
    const results = [];
    LANG = msg.lang || "ja";
    for (const it of msg.items) results.push(await scoreOne(it, msg.strictness || "strict", msg.topics));
    return results;
  });
  chain = job.catch(() => {});
  job
    .then((results) => sendResponse({ results }))
    .catch((e) => {
      for (const k of Object.keys(bases)) delete bases[k];
      sendResponse({ error: String(e?.message || e) });
    });
  return true;
});

// 画像の文字（OCR）：ocr.js の ocrImages を使う
chrome.runtime.onMessage.addListener((msg, _sender, sendResponse) => {
  if (msg?.target !== "offscreen" || msg.type !== "ocr") return false;
  ocrImages(msg.urls || [])
    .then((text) => sendResponse({ text, warn: ocrTakeError() }))
    .catch((e) => sendResponse({ error: String(e?.message || e) }));
  return true;
});

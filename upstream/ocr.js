// 画像の文字を読む（OCR）— Tesseract.js を拡張の中で動かす。外部サーバーには送らない。
// Firefoxではbackgroundページ、Chromeではoffscreen documentで動く（どちらもWorkerが使えるページ）。
//
// テロップや字幕は「白や黄色の文字＋濃いふち取り」が多いので、
// その色の画素だけを抜き出して白黒にしてから読むと、写真の上の文字でもよく読める。

const OCR_MIN_CONFIDENCE = 40; // これより自信のない行は捨てる
const ocrCache = new Map();     // url -> text
let ocrSchedulerPromise = null;

// OCRの作業員（Worker）を2つ用意して、画像を並行して読む
function getOcrScheduler() {
  if (!ocrSchedulerPromise) {
    const base = chrome.runtime.getURL("vendor/tesseract/");
    const options = {
      workerPath: base + "worker.min.js",
      corePath: base + "core/",
      langPath: base + "lang/",
      workerBlobURL: false,
      cacheMethod: "none",
      gzip: true,
    };
    const count = 1; // 2つにすると速いが、パソコン全体が重くなる（SNSのスクロールがかくつく）
    ocrSchedulerPromise = (async () => {
      const scheduler = Tesseract.createScheduler();
      const workers = await Promise.all(
        Array.from({ length: count }, () => Tesseract.createWorker("jpn", 1, options))
      );
      workers.forEach((w) => scheduler.addWorker(w));
      return scheduler;
    })().catch((e) => {
      ocrSchedulerPromise = null;
      throw e;
    });
  }
  return ocrSchedulerPromise;
}

// 縦書き用の作業員（名言の画像など、縦書きの文字を読む）。使うときに初めて用意する。
let ocrVertPromise = null;
function getOcrVertWorker() {
  if (!ocrVertPromise) {
    const base = chrome.runtime.getURL("vendor/tesseract/");
    ocrVertPromise = (async () => {
      const w = await Tesseract.createWorker("jpn_vert", 1, {
        workerPath: base + "worker.min.js",
        corePath: base + "core/",
        langPath: base + "lang/",
        workerBlobURL: false,
        cacheMethod: "none",
        gzip: true,
      });
      await w.setParameters({ tessedit_pageseg_mode: "5" }); // 5 = 縦書きのまとまり
      return w;
    })().catch((e) => {
      ocrVertPromise = null;
      throw e;
    });
  }
  return ocrVertPromise;
}

// テスト・互換用
const getOcrWorker = getOcrScheduler;

// 最後に画像を読めなかった理由（診断表示用。ocrTakeError で受け取ると空に戻る）
let ocrLastError = "";
function ocrTakeError() {
  const e = ocrLastError;
  ocrLastError = "";
  return e;
}

// ---------- iPhone：本体の文字認識（Vision）で読む ----------
// iPhone の「ロックダウンモード」では WebAssembly が止められていて、Tesseract が動かない
// （サイトを除外しても、止まったままのことがある。https://bugs.webkit.org/show_bug.cgi?id=273824）。
// Safari 版だけ、アプリの側（appstore/ios-app/SafariWebExtensionHandler.swift）に画像を渡して、
// iPhone に入っている文字認識で読んでもらう。画像は iPhone の外に出ない。
// 使えなかったときは、今までどおり Tesseract で読む。
const OCR_NATIVE_WAIT_MS = 15000;
let ocrEngine = "";        // 最後に使った読み方（診断表示用。vision か tesseract）
let ocrNativeMisses = 0;   // 続けて失敗した回数。3回続いたら、もう頼まない（毎回待たされるのを防ぐ）
let ocrNativeChain = Promise.resolve(); // アプリの側のメモリは少ないので、1枚ずつ頼む

function ocrNativeReady() {
  const api = globalThis.browser || chrome;
  return (
    ocrNativeMisses < 3 &&
    typeof api.runtime.sendNativeMessage === "function" &&
    (api.runtime.getManifest().permissions || []).includes("nativeMessaging") // Safari 版だけに入っている（build.py）
  );
}

async function blobToBase64(blob) {
  const bytes = new Uint8Array(await blob.arrayBuffer());
  let s = "";
  for (let i = 0; i < bytes.length; i += 0x8000) s += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
  return btoa(s);
}

async function ocrNative(blob) {
  const api = globalThis.browser || chrome;
  const image = await blobToBase64(blob);
  const ask = ocrNativeChain.then(() => {
    let timer;
    const wait = new Promise((_, ng) => (timer = setTimeout(() => ng(new Error("vision: 時間切れ")), OCR_NATIVE_WAIT_MS)));
    return Promise.race([api.runtime.sendNativeMessage("application.id", { type: "ocr", image }), wait]).finally(() => clearTimeout(timer));
  });
  ocrNativeChain = ask.catch(() => {});
  const res = await ask;
  if (!res || res.error || !Array.isArray(res.lines)) throw new Error("vision: " + (res?.error || "返事がありません"));
  const found = [];
  for (const line of res.lines) {
    const t = cleanLine(line.text);
    if ((line.confidence >= 0.3 && looksLikeText(t)) || strongNegative(t)) found.push(t);
  }
  return [...new Set(found)].join("");
}

// 画像URLの配列を読み、見つかった文字をまとめて返す（複数の画像は並行して読む）
async function ocrImages(urls) {
  const texts = await Promise.all(
    urls.map(async (url) => {
      if (!ocrCache.has(url)) {
        const job = ocrOne(url).catch((e) => {
          console.warn("[NegFilter] OCR failed:", url, e);
          ocrLastError = String(e?.message || e).slice(0, 120);
          return "";
        });
        ocrCache.set(url, job); // 同じ画像を同時に2回読まない
        if (ocrCache.size > 500) ocrCache.delete(ocrCache.keys().next().value);
      }
      return ocrCache.get(url);
    })
  );
  return texts.filter(Boolean).join(" ");
}

// YouTubeのサムネは小さい版（320px）だと文字がつぶれて読めないので、大きい版から順に試す
function largerVariants(url) {
  const m = url.match(/^(https:\/\/i\.ytimg\.com\/vi\/[\w-]{11}\/)(?:mq|hq|sd)default\.jpg/);
  return m ? [m[1] + "hq720.jpg", m[1] + "sddefault.jpg", m[1] + "hqdefault.jpg", url] : [url];
}

async function fetchImage(url) {
  let lastError;
  for (const u of largerVariants(url)) {
    try {
      const res = await fetch(u);
      if (res.ok) return await res.blob();
      lastError = new Error(`HTTP ${res.status}`);
    } catch (e) {
      lastError = e;
    }
  }
  throw lastError;
}

async function ocrOne(url) {
  const blob = await fetchImage(url);
  if (ocrNativeReady()) {
    try {
      const text = await ocrNative(blob);
      ocrNativeMisses = 0;
      ocrEngine = "vision";
      return text;
    } catch (e) {
      ocrNativeMisses++;
      console.warn("[NegFilter] vision failed:", e);
      // Tesseract も使えないなら、ここで終わり（理由は診断表示に出る）
      if (typeof WebAssembly === "undefined") throw e;
    }
  }
  ocrEngine = "tesseract";
  // WebAssembly が無いと、Tesseract は準備の途中で止まったまま返事をしないことがあるので、始める前にやめる
  if (typeof WebAssembly === "undefined") throw new Error("WebAssembly が使えません（ロックダウンモード？）");
  const bitmap = await createImageBitmap(blob);

  // 小さい画像（サムネなど）は、先になめらかに拡大してから色を判定する（文字の形がつぶれにくい）。
  // 大きい画像は元の解像度で色を判定し、そのあと文字をくっきり拡大する。
  const small = bitmap.width < 700;
  const pre = small ? Math.min(3, 1000 / bitmap.width) : Math.min(1, 1400 / bitmap.width);
  const w = Math.round(bitmap.width * pre);
  const h = Math.round(bitmap.height * pre);
  const canvas = new OffscreenCanvas(w, h);
  const ctx = canvas.getContext("2d", { willReadFrequently: true });
  ctx.imageSmoothingEnabled = true;
  ctx.imageSmoothingQuality = "high";
  ctx.drawImage(bitmap, 0, 0, w, h);
  const src = ctx.getImageData(0, 0, w, h);
  const up = small ? 1 : Math.max(1, Math.min(2, Math.round(1200 / w)));

  const scheduler = await getOcrScheduler();
  const found = [];
  const light = isLightImage(src);
  // 明るい背景の画像（図解・スクショなど）は、そのまま読めば黒い文字が読める。
  // 写真（暗め・色が多い）は、テロップに多い白文字・黄色文字だけを抜き出して読む。
  // 読み方を絞ると、そのぶん速くなる。
  // サムネのテロップは白・黄色のほか、赤・黒・青の文字も多いので、色ごとに抜き出して読む。
  const passes = light
    ? [
        { mask: src, minConf: 55, scale: 1 },
        { mask: toMask(src, isRedText), minConf: OCR_MIN_CONFIDENCE },
      ]
    : [
        { mask: toMask(src, isWhiteText), minConf: OCR_MIN_CONFIDENCE },
        { mask: toMask(src, isYellowText), minConf: OCR_MIN_CONFIDENCE },
        { mask: toMask(src, isRedText), minConf: OCR_MIN_CONFIDENCE },
        { mask: toMask(src, isBlueText), minConf: OCR_MIN_CONFIDENCE },
      ];
  const toBlob = async (mask, scale) => {
    const small = new OffscreenCanvas(w, h);
    small.getContext("2d").putImageData(mask, 0, 0);
    const out = new OffscreenCanvas(w * scale, h * scale);
    const octx = out.getContext("2d");
    octx.imageSmoothingEnabled = false; // ぼかさずに拡大
    octx.drawImage(small, 0, 0, w * scale, h * scale);
    return out.convertToBlob({ type: "image/png" });
  };
  const collect = (data, minConf, into) => {
    for (const block of data.blocks || []) {
      for (const para of block.paragraphs || []) {
        for (const line of para.lines || []) {
          const t = cleanLine(line.text);
          if (line.confidence >= minConf && looksLikeText(t)) into.push(t);
          // 太い縁取り文字（サムネの赤い大文字など）は、読めても自信が低く出る。
          // 自信が低い行でも、はっきりした悪い言葉（強い言葉・悪口・話題フィルター）が入っていれば採用する。
          else if (line.confidence >= 10 && strongNegative(t)) into.push(t);
        }
      }
    }
  };
  for (const { mask, minConf, scale = up } of passes) {
    if (!mask) continue;
    const { data } = await scheduler.addJob("recognize", await toBlob(mask, scale), {}, { blocks: true, text: true });
    collect(data, minConf, found);
  }

  const jpChars = (arr) => (arr.join("").match(/[\u3040-\u30ff\u4e00-\u9fff]/g) || []).length;

  // ほとんど読めなかったときは、2倍に拡大して読み直す。
  // サムネのふち取りの太い文字は、小さいままだと形がつぶれて、読めても「自信なし」として捨てられてしまう。
  // （例：赤い「フランス暴動の黒幕」は、そのままだと自信12で捨てられ、2倍にすると自信72で正しく読める）
  if (jpChars(found) < 4) {
    for (const { mask, minConf, scale = up } of passes) {
      if (!mask) continue;
      const { data } = await scheduler.addJob("recognize", await toBlob(mask, scale * 2), {}, { blocks: true, text: true });
      collect(data, minConf, found);
    }
  }

  // 横書きとしてほとんど読めなかったら、縦書きとして読み直す（名言・詩・お知らせの画像に多い）
  // 明るい画像（名言・お知らせなど）は縦書きが多いので必ず試す。暗い画像は、横書きでほとんど読めなかったときだけ。
  if (light || jpChars(found) < 4) {
    // まずは画像そのまま（写真の中の貼り紙など）。暗い画像は、次に「暗い背景の白い字」を試す
    const masks = light ? [src] : [src, toMask(src, isWhiteText)];
    for (const mask of masks) {
      if (!mask) continue;
      try {
        const vert = await getOcrVertWorker();
        const { data } = await vert.recognize(await toBlob(mask, 1), {}, { blocks: true, text: true });
        const vfound = [];
        collect(data, 50, vfound);
        if (jpChars(vfound) > jpChars(found)) {
          found.length = 0;
          found.push(...vfound);
        }
        if (jpChars(found) >= 6) break;
      } catch (e) {
        console.warn("[NegFilter] vertical OCR failed:", e);
        break;
      }
    }
  }
  // 同じ画像の行はつなげる（字幕が2行に分かれても「命は」「どうでもいい」が1文になるように）
  return [...new Set(found)].join("");
}

const isWhiteText = (r, g, b) =>
  r > 200 && g > 200 && b > 200 && Math.abs(r - g) < 40 && Math.abs(g - b) < 40;
const isYellowText = (r, g, b) => r > 200 && g > 180 && b < 130;
const isDarkText = (r, g, b) => r < 70 && g < 70 && b < 70;
const isRedText = (r, g, b) => r > 150 && r - g > 70 && r - b > 60;
const isBlueText = (r, g, b) => b > 150 && r < 90 && g < 140;

// 画素の6割以上が明るい → 図解やスクショのような「明るい背景に文字」の画像とみなす
function isLightImage(src) {
  const d = src.data;
  let light = 0;
  let total = 0;
  for (let i = 0; i < d.length; i += 16) {
    total++;
    if (d[i] * 0.299 + d[i + 1] * 0.587 + d[i + 2] * 0.114 > 190) light++;
  }
  return light / total >= 0.6;
}

// 指定した色の画素を黒、それ以外を白にする。対象の色がほとんどなければ null
function strongNegative(t) {
  if (typeof scoreByLexicon !== "function" || t.length < 2) return false;
  const { hits } = scoreByLexicon(t, "normal", { illness: true, gambling: true, religion: true });
  return hits.some((h) => h.kind !== "m" && h.weight >= 50);
}

function toMask(src, pick) {
  const out = new ImageData(src.width, src.height);
  const s = src.data;
  const d = out.data;
  let count = 0;
  for (let i = 0; i < s.length; i += 4) {
    const on = pick(s[i], s[i + 1], s[i + 2]);
    if (on) count++;
    const v = on ? 0 : 255;
    d[i] = d[i + 1] = d[i + 2] = v;
    d[i + 3] = 255;
  }
  const ratio = count / (src.width * src.height);
  return ratio < 0.002 || ratio > 0.6 ? null : out;
}

// 空白や、読み間違い・アイコンで混ざりやすい記号（. * | 【】 など）を取り除く
const cleanLine = (t) =>
  (t || "").replace(/[\s.．'‘’`*＊"“”|｜\\/_=<>{}\[\]【】()（）《》〈〉「」『』\-—–~^※・。、,:;]+/g, "");

// 記号だらけの読み間違い行を捨てる
function looksLikeText(t) {
  if (t.length < 3) return false;
  const good = (t.match(/[ぁ-んァ-ヶー一-龠々0-9０-９A-Za-zＡ-Ｚａ-ｚ、。？！?!・〜～]/g) || []).length;
  return good / t.length >= 0.85 && /[ぁ-んァ-ヶ一-龠]{2}/.test(t);
}

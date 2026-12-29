// 画像の文字は iPhone 本体の文字認識(Vision)で読む。アプリ版専用で、Tesseract(約16MB)は使わない。
// 画像の取得・縮小・読み取りはすべてアプリ側の裏の処理で行い、ページの動きを止めない。
const ocrCache = new Map();
const ocrFull = new Set(); // 最後まで読めた絵(この結果だけを、次に開いたときのために覚えてよい)
const ocrSoon = new Set(); // アプリの、縦書きを読む用意がまだ終わっていない絵(待てば読める)
let ocrLastError = "";
function ocrTakeError() { const e = ocrLastError; ocrLastError = ""; return e; }
function ocrImages(urls) {
  return Promise.all(urls.map((url) => {
    if (!ocrCache.has(url)) {
      ocrCache.set(url, (globalThis.browser || chrome).runtime.sendNativeMessage("app", { type: "ocr", url }).then((res) => {
        if (!res || res.error) throw new Error(res?.error || "返事がありません");
        if (res.soon) { ocrSoon.add(url); if (ocrSoon.size > 1000) ocrSoon.delete(ocrSoon.values().next().value); } else ocrSoon.delete(url);
        if (res.half) ocrCache.delete(url); // 縦書きをまだ見ていない。次に頼まれたとき、もう一度読む
        else { ocrFull.add(url); if (ocrFull.size > 1000) ocrFull.delete(ocrFull.values().next().value); }
        const found = res.lines.map((l) => [cleanLine(l.text), l.confidence]).filter(([t, c]) => (c >= 0.3 && looksLikeText(t)) || strongNegative(t));
        return [...new Set(found.map(([t]) => t))].join("");
      }).catch((e) => { ocrLastError = String(e?.message || e).slice(0, 120); ocrCache.delete(url); return ""; }));
      if (ocrCache.size > 500) ocrCache.delete(ocrCache.keys().next().value);
    }
    return ocrCache.get(url);
  })).then((t) => t.filter(Boolean).join(" "));
}

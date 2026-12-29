// read.swift が読んだ、自分で作った絵の文字を、アプリに入っている辞書で採点する。名前の頭が ng の絵は消えて、ok の絵は残るはず。  node read.js read.json App/ext
const fs = require("fs"), vm = require("vm"), [, , file, ext] = process.argv, c = vm.createContext({ console });
for (const f of ["lexicon_words.js", "lexicon.js", "ocr.js"]) vm.runInContext(fs.readFileSync(ext + "/" + f, "utf8"), c);
const score = vm.runInContext('(t) => scoreByLexicon(t.normalize("NFKC"), "strict", { illness: true, gambling: true, religion: true }, { lenientLong: true }).score', c);
const clean = vm.runInContext('(L) => [...new Set(L.map((l) => [cleanLine(l.text), l.confidence]).filter(([t, c]) => (c >= 0.3 && looksLikeText(t)) || strongNegative(t)).map(([t]) => t))].join("")', c);
let bad = 0;
for (const [n, o] of Object.entries(JSON.parse(fs.readFileSync(file, "utf8")))) {
  if (!/^(ng|ok)-/.test(n)) continue;
  const L = o.app.lines, a = score(L.filter((l) => l.confidence >= 0.3).map((l) => l.text).join(" ")), b = score(clean(L)), want = n.startsWith("ng"), ok = want ? a >= 10 && b >= 10 : a < 10 && b < 10;   // a: 表示前フィルター(インスタ)の点 b: 拡張機能(XとYouTubeも)の点
  if (!ok) bad++;
  console.log(`${ok ? "OK" : "NG"} ${n} ${want ? "消える" : "残る"}はず 点${a}/${b} アプリ${o.app.ms}ms 縦書きの読み方${o.live.ms}ms ふつうの読み方${o.hq.ms}ms\n     縦も: ${(o.live.text ?? o.live.err).replace(/\n/g, " / ")}\n     横だけ: ${o.hq.lines.map((l) => l.c[0][0]).join(" / ")}`);
}
console.log(bad ? `RESULT NG ${bad}` : "RESULT OK"); process.exit(bad ? 1 : 0);

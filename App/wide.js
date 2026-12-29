// iPadだけで動かす(App/Pad.swift)。インスタとXのページを、いつも「スマホの幅(470)」で並べさせ、帯の幅いっぱいまで、字も絵もくっきり大きくして見せる。
// アプリの側から大きくするやり方(pageZoom)は、大きくするだけで並べ直さない。帯が611だとページも611で並び、右がはみ出したうえ、Xはパソコン用の並びに替わってしまう。
// そこで、ページの <meta name="viewport"> を書き換える。
//   width         並べる幅。ここだけで決まるので、iPadの向きを変えている途中も、並びは変わらない(大きさだけが帯に合う)
//   minimum-scale 帯の幅÷並べる幅。横へはみ出す部品があるページが、全体に縮んでしまうのを防ぐ。1だけ小さく言う(下の理由)
// initial-scale や maximum-scale は書かない。書くと、向きを変えた瞬間に帯の幅で並べ直されて、Xの並びが替わる
if (/(^|\.)(instagram|x|twitter)\.com$/.test(location.hostname)) {
  const PHONE = 470, V = window.visualViewport; let had = null, last = 0;   // last: 細い窓で、いま並べている幅
  const want = (m) => {
    // 帯の幅 = ページの見えている幅 × 見せている倍率。見えている幅は、きりのいい数に丸められて届くので、向きを変えた直後は1ずれることがある(470が471になる)。
    // そのまま「471ぶんより小さくしない」と書くと、右が1はみ出したまま直らない(iPhoneの部品は、1%より小さい倍率のずれを直さない。試験 #124)。それで、470のまわりは470とみなし、下限は1だけ小さく言う
    // 細い窓でも同じ。替わった直後に399と届き、399で並べて400の帯に合わせて大きくしたあと、今度は400と届く。そこで400に並べ直すと、大きさはそのままなので、右が1はみ出す(試験 #273・#278)。2までの違いなら、並べる幅は変えない(大きさのほうが、帯に合う)
    const w = Math.round(V.width * V.scale), n = w > 200 && w < PHONE - 3 ? (Math.abs(w - last) > 2 ? w : last) : PHONE, fit = /viewport-fit\s*=\s*\w+/.exec(m.content)?.[0];
    if (w > 200) last = n < PHONE ? n : 0;
    return `width=${n}, ${w > 200 ? `minimum-scale=${Math.floor((w - 1) / n * 1e4) / 1e4}, ` : ""}user-scalable=no${fit ? ", " + fit : ""}`;
  };
  const eye = new MutationObserver(() => look());
  const look = () => {
    const m = [...document.querySelectorAll('meta[name="viewport"]')].pop(); if (!m) return;
    if (m !== had) { had = m; eye.disconnect(); eye.observe(m.parentNode, { childList: true }); eye.observe(m, { attributes: true, attributeFilter: ["content"] }); }   // サイトが後から書き換えても、すぐ戻す
    const c = want(m); if (m.content !== c) m.content = c;
  };
  eye.observe(document, { childList: true, subtree: true }); look();
  addEventListener("resize", look); V.addEventListener("resize", look);
}

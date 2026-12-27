// 使い方ガイドの言語切り替え（最初はブラウザの言語に合わせる）
(() => {
  const set = (lang) => {
    document.documentElement.lang = lang;
    document.getElementById("btn-ja").setAttribute("aria-pressed", String(lang === "ja"));
    document.getElementById("btn-en").setAttribute("aria-pressed", String(lang === "en"));
    document.title = lang === "ja" ? "アルゴリズムチェッカー — 使い方" : "Algorithm Checker — Guide";
  };
  set(typeof AC_LANG !== "undefined" ? AC_LANG : (navigator.language || "en").startsWith("ja") ? "ja" : "en");
  try {
    chrome.storage.sync.get({ uiLang: "auto" }).then((s) => set(acSetLang(s.uiLang)));
  } catch (e) {}
  document.getElementById("btn-ja").addEventListener("click", () => set("ja"));
  document.getElementById("btn-en").addEventListener("click", () => set("en"));
})();

// Safari（iPhone・iPad・Mac）で開いたときは、パソコンのブラウザ向けの説明（Chrome・Firefox の入れ方など）を隠し、
// iPhone・iPad の説明をいちばん上（「できること」のすぐ下）に出す。
// Safari の拡張のページは、住所が safari-web-extension: で始まる（念のため UA でも見る）
(() => {
  const ua = navigator.userAgent;
  const safari = location.protocol === "safari-web-extension:" || (/Safari\//.test(ua) && !/Chrome\/|Chromium\/|Edg\/|Firefox\//.test(ua));
  if (!safari) return;
  document.documentElement.classList.add("nf-safari");
  for (const box of document.querySelectorAll("main [data-lang]")) {
    const first = box.querySelector("section");
    const iphone = box.querySelector("section.nf-safari-first");
    if (first && iphone && first !== iphone) first.after(iphone);
  }
})();

const DEFAULTS = { uiLang: "auto", enabled: true, provider: "keyword", strictness: "strict", illness: true, gambling: true, religion: true, ytHideShelves: true, blockAds: true, ocr: true, ocrHold: true, level: 10, action: "remove" };
const LOCAL_DEFAULTS = { apiKey: "", model: "claude-haiku-5-5" };
const AI_OPTIONS = {
  expectedInputs: [{ type: "text", languages: ["ja", "en"] }],
  expectedOutputs: [{ type: "text", languages: ["ja", "en"] }],
};

const $ = (id) => document.getElementById(id);
const IS_FIREFOX = typeof browser !== "undefined" && typeof browser.runtime?.getBrowserInfo === "function";
// Safari（iPhone・iPad・Mac）かどうか。Safari の拡張のページは、住所が safari-web-extension: で始まる（念のため UA でも見る）
const IS_SAFARI = location.protocol === "safari-web-extension:" ||
  (/Safari\//.test(navigator.userAgent) && !/Chrome\/|Chromium\/|Edg\/|Firefox\//.test(navigator.userAgent));
const t = (key, subs) => acT(key, subs);

// data-i18n="キー" の要素に、ブラウザの言語（日本語／英語）の文言を入れる
function localize() {
  document.documentElement.lang = AC_LANG;
  for (const el of document.querySelectorAll("[data-i18n]")) el.textContent = t(el.dataset.i18n);
}

async function init() {
  localize();
  const s = await chrome.storage.sync.get(DEFAULTS);
  acSetLang(s.uiLang);
  localize();
  $("uiLang").value = s.uiLang;
  $("diag").addEventListener("click", showDiag);
  $("uiLang").addEventListener("change", async (e) => {
    await chrome.storage.sync.set({ uiLang: e.target.value });
    location.reload(); // 文言を入れ直す
  });
  const l = await chrome.storage.local.get(LOCAL_DEFAULTS);

  $("enabled").checked = s.enabled;
  // Safari では「Chrome内蔵AI」は使えないので、選べないようにする。選ばれていたら、見た目はキーワード辞書にする
  // （判定のほうは、内蔵AIが使えないときに自分でキーワード辞書に切り替えている）
  if (IS_SAFARI) {
    $("provider").querySelector('option[value="builtin"]')?.remove();
    if (s.provider === "builtin") s.provider = "keyword";
  }
  $("provider").value = s.provider;
  $("strictness").value = s.strictness;
  $("ocr").checked = s.ocr;
  $("ocrHold").checked = s.ocrHold;
  $("ocrHoldBox").classList.toggle("hidden", !s.ocr);
  $("illness").checked = s.illness;
  $("gambling").checked = s.gambling;
  $("religion").checked = s.religion;
  $("ytHideShelves").checked = s.ytHideShelves;
  $("blockAds").checked = s.blockAds;
  $("level").value = s.level;
  showLevel(s.level);
  $("action").value = s.action;
  $("apiKey").value = l.apiKey;
  $("model").value = l.model;
  updateProviderUI(s.provider);

  $("enabled").addEventListener("change", (e) => chrome.storage.sync.set({ enabled: e.target.checked }));
  let currentProvider = s.provider;
  $("provider").addEventListener("change", (e) => {
    const next = e.target.value;
    const apply = () => {
      currentProvider = next;
      chrome.storage.sync.set({ provider: next });
      updateProviderUI(next);
    };
    // Firefox：Claude APIは投稿の文字を外部（Anthropic）に送るので、先に利用者の同意をもらう
    if (next === "claude" && IS_FIREFOX) {
      browser.permissions
        .request({ data_collection: ["websiteContent"] }) // ユーザー操作の中で呼ぶ必要がある
        .then((granted) => {
          if (granted) return apply();
          e.target.value = currentProvider;
          $("error").textContent = t("consentDenied");
        })
        .catch(() => apply()); // 同意の仕組みがない古い環境
      return;
    }
    apply();
  });
  $("illness").addEventListener("change", (e) => chrome.storage.sync.set({ illness: e.target.checked }));
  $("gambling").addEventListener("change", (e) => chrome.storage.sync.set({ gambling: e.target.checked }));
  $("religion").addEventListener("change", (e) => chrome.storage.sync.set({ religion: e.target.checked }));
  $("ytHideShelves").addEventListener("change", (e) => chrome.storage.sync.set({ ytHideShelves: e.target.checked }));
  $("blockAds").addEventListener("change", (e) => chrome.storage.sync.set({ blockAds: e.target.checked }));
  $("ocr").addEventListener("change", (e) => {
    $("ocrHoldBox").classList.toggle("hidden", !e.target.checked);
    chrome.storage.sync.set({ ocr: e.target.checked });
  });
  $("ocrHold").addEventListener("change", (e) => chrome.storage.sync.set({ ocrHold: e.target.checked }));
  $("strictness").addEventListener("change", (e) => chrome.storage.sync.set({ strictness: e.target.value }));
  $("level").addEventListener("input", (e) => showLevel(e.target.value));
  $("level").addEventListener("change", (e) => chrome.storage.sync.set({ level: Number(e.target.value) }));
  $("action").addEventListener("change", (e) => chrome.storage.sync.set({ action: e.target.value }));
  $("apiKey").addEventListener("change", (e) => chrome.storage.local.set({ apiKey: e.target.value.trim() }));
  $("model").addEventListener("change", (e) =>
    chrome.storage.local.set({ model: e.target.value.trim() || LOCAL_DEFAULTS.model })
  );
  $("prepare").addEventListener("click", prepareBuiltin);
  $("guide").addEventListener("click", (e) => {
    e.preventDefault();
    chrome.tabs.create({ url: chrome.runtime.getURL("guide.html") });
  });

  showStats();
  showError();
}

function showLevel(level) {
  $("levelValue").textContent = level;
  $("levelHint").textContent = t(`level${level}`);
}

function updateProviderUI(provider) {
  $("builtinBox").classList.toggle("hidden", provider !== "builtin");
  $("ocrBox").classList.toggle("hidden", provider === "claude");
  $("claudeBox").classList.toggle("hidden", provider !== "claude");
  if (provider === "builtin") checkBuiltin();
}

async function checkBuiltin() {
  const status = $("builtinStatus");
  if (typeof LanguageModel === "undefined") {
    status.textContent = t("builtinUnsupported");
    $("prepare").classList.add("hidden");
    return;
  }
  const a = await LanguageModel.availability(AI_OPTIONS);
  const labels = {
    available: "builtinAvailable",
    downloadable: "builtinDownloadable",
    downloading: "builtinDownloading",
    unavailable: "builtinUnavailable",
  };
  status.textContent = labels[a] ? t(labels[a]) : a;
  $("prepare").classList.toggle("hidden", a !== "downloadable" && a !== "downloading");
}

// モデルのダウンロードにはユーザーのクリックが必要なので、ポップアップから行う
async function prepareBuiltin() {
  const status = $("builtinStatus");
  try {
    const session = await LanguageModel.create({
      ...AI_OPTIONS,
      monitor(m) {
        m.addEventListener("downloadprogress", (e) => {
          status.textContent = t("downloadPct", [String(Math.round(e.loaded * 100))]);
        });
      },
    });
    session.destroy();
    status.textContent = t("builtinReady");
    $("prepare").classList.add("hidden");
  } catch (e) {
    status.textContent = t("builtinFailed") + (e.message || e);
  }
}

// 不具合の報告用：開いているページの状態を表示してコピーする
async function showDiag(e) {
  e.preventDefault();
  const out = $("diagOut");
  out.classList.remove("hidden");
  try {
    const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
    const res = await chrome.tabs.sendMessage(tab.id, { type: "diag" });
    out.textContent = (res && res.text) || "-";
    // 画像の文字読み取りが裏で動いているか（読んだ回数・文字が見つかった回数・失敗の回数と理由・かかった時間）
    const { ocrStat: s } = await chrome.storage.session.get({ ocrStat: null });
    out.textContent += s
      ? `\nocr bg: n=${s.n} text=${s.text} fail=${s.fail} last=${s.last}ms max=${s.max}ms${s.eng ? " eng=" + s.eng : ""}${s.err ? " err=" + s.err : ""}`
      : "\nocr bg: -";
    // iPhone のロックダウンモードでは WebAssembly が使えない（no と出る）
    out.textContent += ` wasm=${typeof WebAssembly === "undefined" ? "no" : "yes"}`;
  } catch (err) {
    out.textContent = t("diagFail") + " (" + (err && err.message) + ")";
  }
  try {
    await navigator.clipboard.writeText(out.textContent);
    out.textContent = t("diagCopied") + "\n" + out.textContent;
  } catch {}
}

async function showStats() {
  const [tab] = await chrome.tabs.query({ active: true, currentWindow: true });
  if (!tab?.id || !/^https:/.test(tab.url || "")) return;
  try {
    const st = await chrome.tabs.sendMessage(tab.id, { type: "stats" });
    if (st) $("stats").textContent = t("statsLine", [String(st.checked), String(st.flagged)]) + (st.ads ? t("statsAds", [String(st.ads)]) : "");
  } catch {
    // 対応していないサイト、または拡張を入れる前から開いていたページ
    const supported = chrome.runtime.getManifest().content_scripts[0].matches.some((m) =>
      new RegExp("^" + m.replace(/[.+?^${}()|[\]\\]/g, "\\$&").replace(/\*/g, ".*") + "$").test(tab.url)
    );
    if (supported) $("stats").textContent = t("statsReload");
  }
}

async function showError() {
  const { lastError } = await chrome.storage.session.get({ lastError: "" });
  if (lastError) $("error").textContent = `⚠️ ${lastError} ${t("fallbackNote")}`;
}

init();

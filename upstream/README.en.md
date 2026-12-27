# Algorithm Checker

A browser extension that finds negative social media posts (insults, mockery, hatred, anger, dark topics, illness topics and more) **before they appear**, and blurs, hides or removes them. Works in Chrome, Edge and Firefox. Supports Japanese and English posts.

日本語: [README.md](README.md)

---

## Install

> **The easiest instructions are in "00_START_HERE_install_guide.html" at the top of the zip** (double-click to open it in a browser; it has an English mode, pictures of each screen, and copy buttons for the addresses).

### Chrome / Edge

1. Unzip `algorithm-checker.zip`
2. Go to `chrome://extensions` (Edge: `edge://extensions`)
3. Turn on **Developer mode** (top right in Chrome, bottom left in Edge)
4. Click **Load unpacked** and choose the unzipped folder (the one containing `manifest.json`)

### Firefox

1. Go to `about:debugging#/runtime/this-firefox`
2. Click **Load Temporary Add-on** and choose `manifest.json` inside the folder
3. In `about:addons` → this extension → **Permissions and data**, allow access to the sites you use

> Temporary add-ons are removed when Firefox restarts. For permanent use, install a version signed on Firefox Add-ons.

After installing, the **setup guide** opens automatically (you can also open it from the link at the bottom of the popup).

---

## Quick setup

1. Open **Algorithm Checker** from the puzzle-piece icon in the toolbar (pinning it is recommended)
2. Choose a **detection method**. If unsure, keep "Keyword dictionary"
3. Choose **what to filter** and the **strength** (defaults: "Strict", strength 10, "Remove completely")
4. Open a supported site, or reload an open tab

## Settings

| Setting | What it does |
|---|---|
| Detection method | **Keyword dictionary**: free, on-device, instant. **Chrome built-in AI**: free, on-device, Chrome only, one-time download of a few GB. **Claude API**: most accurate, understands sarcasm and images, needs an API key, billed per use |
| Read text inside images (OCR) | Reads captions in images and thumbnails on your computer and uses them for judging (nothing is sent out) |
| What to filter | **Standard**: insults, mockery, hatred, anger, disgust. **Strict**: even a little sadness, anxiety or dark topics |
| Topic filters | Hide whole topics whatever the tone: illness/health, gambling/debt, religion (each on/off) |
| Filter strength (1–10) | 10 is the strictest. Around 5–6 means "hide hatred, anger and insults" |
| What to do with negative posts | Remove completely (default) / Blur / Hide (banner only) |

## Supported sites

X (Twitter), YouTube, Instagram, TikTok, Quora, Pinterest, note, Threads, Facebook, Reddit, Bluesky, Yahoo! Chiebukuro, Yahoo! News (comments), 5channel, LinkedIn, Tumblr, Mastodon (mastodon.social, mstdn.jp, pawoo.net, fedibird.com and more), Misskey (misskey.io and more), Hatena Bookmark

Social sites change their page structure often, so filtering on a site may stop working suddenly.

## Troubleshooting

- **Nothing is blurred**: reload the page. In Firefox, allow the site under "Permissions and data" in `about:addons`
- **Too much is blurred**: lower the strength, or set "What to filter" to "Standard"
- **Image posts are blurred a moment later**: reading text in images takes a few seconds (text-only checks are instant)
- **A ⚠️ error appears in the popup**: when the AI is unavailable, the extension falls back to the keyword dictionary automatically

## Privacy

With "Keyword dictionary" and "Chrome built-in AI", **no text or image ever leaves your computer**. Only when "Claude API" is selected are post text and image URLs sent to Anthropic for judging, using the user's own API key. Nothing is sent to the author. See [PRIVACY.md](PRIVACY.md).

---

## For developers

### Files

| File | Role |
|---|---|
| `manifest.json` | Extension settings (sites, permissions) |
| `content.js` / `content.css` | Finds posts on the page, requests judging, blurs them; keeps them invisible until judged |
| `background.js` | Detection-method switching, cache, Claude API, OCR calls |
| `lexicon.js` | Weighted Japanese/English negativity dictionary and the illness/health topic dictionary |
| `prompt.js` | Scoring instructions for the AI |
| `ocr.js` + `vendor/tesseract/` | OCR for text in images (Tesseract.js, Japanese) |
| `offscreen.*` | Hidden page that runs the built-in AI and OCR in Chrome |
| `popup.*` | Settings popup |
| `guide.*` | Setup guide (Japanese / English) |
| `_locales/` | UI translations (Japanese / English) |

### Adding or fixing a site

Add the site's domain and post selectors to `SITE_CONFIGS` in `content.js`, then add the site (and its image server) to `content_scripts.matches` and `host_permissions` in `manifest.json`.

### Publishing

- **Chrome Web Store**: zip the folder and upload it from the [developer dashboard](https://chrome.google.com/webstore/devconsole) (one-time registration fee). You can use `PRIVACY.md` for the privacy section
- **Firefox Add-ons**: submit at [addons.mozilla.org](https://addons.mozilla.org/developers/) (free). You can also get it signed without listing and distribute the .xpi. Be ready to explain the source of the minified code in `vendor/tesseract/` (npm `tesseract.js` 7.0.0, `tesseract.js-core`, `@tesseract.js-data/jpn`)

## License

MIT License ([LICENSE](LICENSE)). For the bundled OCR library, see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

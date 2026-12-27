# アルゴリズムチェッカー

SNSのネガティブな投稿（悪口・煽り・恨み・怒り・暗い話題・病気の話題など）を、**表示される前に**見つけて、ぼかす・隠す・消すブラウザ拡張です。Chrome / Edge / Firefox で使えます。

English: see [README.en.md](README.en.md)

---

## インストール

> **いちばんわかりやすい手順は、zipの中の「00_START_HERE_install_guide.html」（はじめにお読みください：インストール方法）です。** ダブルクリックするとブラウザで開きます（画面の図・アドレスのコピーボタンつき）。

### Chrome / Edge

1. `algorithm-checker.zip` を解凍します
2. アドレスバーに `chrome://extensions`（Edgeは `edge://extensions`）と入力します
3. **デベロッパーモード**をオンにします（Chromeは右上、Edgeは左下）
4. **パッケージ化されていない拡張機能を読み込む**を押して、解凍したフォルダ（`manifest.json` が入っているフォルダ）を選びます

### Firefox

1. アドレスバーに `about:debugging#/runtime/this-firefox` と入力します
2. **一時的なアドオンを読み込む**を押して、フォルダの中の `manifest.json` を選びます
3. `about:addons` → この拡張 → **権限とデータ**で、使うSNSへのアクセスを許可します

> Firefoxの「一時的なアドオン」は、Firefoxを再起動すると消えます。ずっと使うには、Firefoxアドオンストアで署名された版を使ってください。

インストールすると、**使い方・設定ガイド**が自動で開きます（あとからポップアップの下のリンクでも開けます）。

---

## はじめの設定

1. ツールバーのパズルのアイコンから **アルゴリズムチェッカー** を開きます（ピン留めがおすすめ）
2. **判定方法**を選びます。迷ったら最初の「キーワード辞書」のままでOKです
3. **フィルターの対象**と**強さ**を選びます（最初は「厳しめ」「強さ10」、引っかかった投稿は「完全に消す」）
4. 対応しているSNSを開くか、開いているページを再読み込みします

## 設定の説明

| 設定 | 説明 |
|---|---|
| 判定方法 | **キーワード辞書**：無料・端末内・すぐ動く。**Chrome内蔵AI**：無料・端末内・Chrome専用・初回に数GBのダウンロード。**Claude API**：いちばん高精度、皮肉や画像も理解、APIキーが必要で従量課金 |
| 画像の中の文字も読む（OCR） | 画像やサムネのテロップを端末内で読み取って判定に使う（外部に送らない） |
| フィルターの対象 | **標準**：悪口・煽り・恨み・怒り・嫌悪。**厳しめ**：悲しみ・不安・暗い話題まで少しでも |
| 話題フィルター | 口調に関係なく話題ごと隠す：病気・健康／ギャンブル・借金／宗教（それぞれオン／オフ） |
| フィルターの強さ（1〜10） | 10がいちばん厳しい。5〜6で「恨み・怒り・悪口は隠す」くらい |
| ネガティブな投稿の扱い | 完全に消す（最初の設定）／ぼかす／隠す（バナーだけ） |

## 対応しているSNS

X（Twitter）、YouTube、Instagram、TikTok、Quora、Pinterest、note、Threads、Facebook、Reddit、Bluesky、Yahoo!知恵袋、Yahoo!ニュース（コメント）、5ちゃんねる、LinkedIn、Tumblr、Mastodon（mastodon.social / mstdn.jp / pawoo.net / fedibird.com など）、Misskey（misskey.io など）、はてなブックマーク

SNSはページの作りをよく変えるため、ある日とつぜん効かなくなることがあります。

## うまく動かないとき

- **何もぼかされない**：ページを再読み込みする。Firefoxは `about:addons` の「権限とデータ」でサイトへのアクセスを許可する
- **ぼかしすぎる**：強さを下げる、または対象を「標準」にする
- **画像の投稿が少し遅れてぼける**：画像の文字を読むのに数秒かかるため（文字だけの判定は一瞬）
- **ポップアップに⚠️のエラー**：AIが使えないときは自動でキーワード辞書に切り替わっています

## プライバシー

「キーワード辞書」「Chrome内蔵AI」では、投稿の文字も画像も**パソコンの外に一切送りません**。「Claude API」を選んだときだけ、判定のために投稿の文字と画像URLを Anthropic に送ります（利用者自身のAPIキーを使用）。作者のサーバーには何も送りません。詳しくは [PRIVACY.md](PRIVACY.md)。

---

## 開発者向け

### ファイル構成

| ファイル | 役割 |
|---|---|
| `manifest.json` | 拡張の設定（対応サイト・権限） |
| `content.js` / `content.css` | ページ上で投稿を見つけて、判定を頼み、ぼかす。判定前は見えなくする |
| `background.js` | 判定方法の切り替え、キャッシュ、Claude API、OCRの呼び出し |
| `lexicon.js` | 日本語・英語のネガティブ表現辞書（重み付き）と、病気・健康の話題辞書 |
| `prompt.js` | AIへの採点基準 |
| `ocr.js` + `vendor/tesseract/` | 画像の文字を読むOCR（Tesseract.js、日本語） |
| `offscreen.*` | Chromeで内蔵AIとOCRを動かすための裏ページ |
| `popup.*` | 設定画面 |
| `guide.*` | 使い方・設定ガイド（日本語／英語） |
| `_locales/` | 表示の翻訳（日本語／英語） |

### SNSを追加・修正する

`content.js` の `SITE_CONFIGS` に、サイトのドメインと投稿のセレクタを書き足します。あわせて `manifest.json` の `content_scripts.matches` と `host_permissions`（画像のサーバーも）に追加してください。

### ストアで配布する

- **Chrome ウェブストア**：フォルダをzipにして[デベロッパーダッシュボード](https://chrome.google.com/webstore/devconsole)から登録します（登録料が必要）。プライバシーの項目には `PRIVACY.md` の内容を使えます
- **Firefox アドオン**：[addons.mozilla.org](https://addons.mozilla.org/developers/) で登録します（無料）。公開せずに署名だけ受けて .xpi で配ることもできます。`vendor/tesseract/` の圧縮されたコードについて、出どころ（npmの `tesseract.js` 7.0.0、`tesseract.js-core`、`@tesseract.js-data/jpn`）を審査で説明できるようにしておいてください

## ライセンス

MIT License（[LICENSE](LICENSE)）。同梱しているOCRライブラリについては [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) を見てください。

# プライバシーポリシー / Privacy Policy

## 日本語

アルゴリズムチェッカー（以下「本拡張」）は、利用者の個人情報を収集しません。

**本拡張が扱うデータ**
- 対応しているSNSのページに表示された投稿の文字と画像（ネガティブかどうかを判定するため）
- 利用者が選んだ設定（判定方法・強さなど）。ブラウザの拡張用ストレージに保存されます
- Claude APIキー（入力した場合のみ）。利用者のパソコンの中だけに保存され、Anthropic のAPIを呼ぶとき以外には使いません

**データの送信先**
- 判定方法が「キーワード辞書」または「Chrome内蔵AI」のとき：投稿の文字も画像も、パソコンの外には一切送りません。画像の文字の読み取り（OCR）もパソコンの中で行います
- 判定方法が「Claude API」のとき：判定のために、投稿の文字と画像のURLを Anthropic, PBC のサーバー（api.anthropic.com）に送ります。送信は利用者自身のAPIキーで行われ、Anthropic のプライバシーポリシーと利用規約が適用されます
- 本拡張の作者のサーバーには、何も送りません。アクセス解析・広告・トラッキングも行いません
- 広告ブロック：広告の配信元への読み込みは、本拡張に入っている配信元の一覧を使って、ブラウザ自身が止めます。どのページを開いたか、何を止めたかは、本拡張も記録・送信しません

**データの保存**
判定結果は、ページを開いている間だけメモリに一時的に保存され、ブラウザを閉じると消えます。

**お問い合わせ**
配布ページに記載の連絡先までお願いします。

---

## English

Algorithm Checker ("the extension") does not collect any personal information.

**Data the extension handles**
- Text and images of posts shown on supported social media pages, used only to judge whether they are negative
- Your settings (detection method, strength, etc.), saved in the browser's extension storage
- Your Claude API key (only if you enter one). It is stored only on your computer and used only to call Anthropic's API

**Where data goes**
- With "Keyword dictionary" or "Chrome built-in AI": no post text or image ever leaves your computer. Reading text in images (OCR) also happens on your computer
- With "Claude API": post text and image URLs are sent to Anthropic, PBC (api.anthropic.com) for judging, using your own API key. Anthropic's privacy policy and terms apply
- Nothing is ever sent to the extension's author. There is no analytics, advertising or tracking
- Ad blocking: requests to ad servers are stopped by the browser itself, using a list of ad servers included in the extension. The extension does not record or send which pages you open or what was blocked

**Storage**
Judging results are kept in memory only while a page is open and are discarded when the browser closes.

**Contact**
Please use the contact information on the distribution page.

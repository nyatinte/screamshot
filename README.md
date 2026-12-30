<p align="center">
  <img src="docs/readme/hero.webp" alt="Screamshot — 撮って描いてすぐ渡す。macOSのスクリーンショット＆注釈ツール" width="100%">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-15.2%2B-7A1020?style=for-the-badge&logo=apple&logoColor=white" alt="macOS 15.2 以降">
  <img src="https://img.shields.io/badge/Apple_Silicon-arm64-3B2A55?style=for-the-badge" alt="Apple Silicon">
  <img src="https://img.shields.io/badge/Blood-0.0.26-C8102E?style=for-the-badge" alt="Blood 0.0.26">
  <img src="https://img.shields.io/badge/version-0.1.0-E8712B?style=for-the-badge" alt="バージョン 0.1.0">
</p>

<p align="center">
  <a href="#できること">できること</a> ・
  <a href="#実際の画面">実際の画面</a> ・
  <a href="#インストール">インストール</a> ・
  <a href="#ショートカット">ショートカット</a> ・
  <a href="#cli-と-url">CLI と URL</a> ・
  <a href="#ドキュメント">ドキュメント</a>
</p>

撮ったその場で、描く、隠す、ステッカーにする、文字を読み取る。画像の加工から GUI までを [Blood](https://github.com/anomalyco/blood) で書いた、macOS ネイティブのスクリーンショットアプリです。

名前は「スクリーム（悲鳴）」と「スクリーンショット」から。悲鳴を上げるのは、撮られた画面のほうです。

<p align="center">
  <a href="https://github.com/nyatinte/screamshot/releases/tag/promo-movie">
    <img src="docs/readme/movie.webp" alt="ペンギンの絵を切り抜いてステッカーにする場面" width="82%">
  </a>
  <br>
  <a href="https://github.com/nyatinte/screamshot/releases/tag/promo-movie"><b>▶ 64秒の紹介ムービーを見る（音あり）</b></a>
</p>

## できること

<table>
  <tr>
    <td width="50%"><img src="docs/readme/capture.jpg" alt="範囲を選んで撮影する"><br><b>撮る</b><br>全画面、範囲、ウインドウ。範囲はドラッグを離した瞬間に撮れます。</td>
    <td width="50%"><img src="docs/readme/scroll.jpg" alt="長いページを1枚につなぐ"><br><b>スクロールして撮る</b><br>画面に収まらない長いページも、つないで1枚にします。</td>
  </tr>
  <tr>
    <td><img src="docs/readme/annotate.jpg" alt="矩形、矢印、文字、ハイライトを描き込む"><br><b>描く</b><br>矢印、文字、ハイライトなど14のツール。描いたものは、あとから何度でも直せます。</td>
    <td><img src="docs/readme/hide.jpg" alt="個人情報をモザイクとぼかしで隠す"><br><b>隠す</b><br>名前やメールアドレスを、モザイクやぼかしでひと塗り。</td>
  </tr>
  <tr>
    <td><img src="docs/readme/sticker.jpg" alt="切り抜いた絵をステッカーにする"><br><b>ステッカーにする</b><br>ワンクリックで背景を消して、縁まで付けます。縁の色、太さ、影は変更できます。</td>
    <td><img src="docs/readme/read.jpg" alt="画像の文字とQRコードを読み取る"><br><b>読み取る</b><br>画像の中の日本語、英語、QRコードをテキストにしてコピーします。</td>
  </tr>
  <tr>
    <td><img src="docs/readme/finish.jpg" alt="背景と角丸と影を付けて仕上げる"><br><b>整える</b><br>背景、余白、角丸、影を付けて、PNG、JPEG、WebP で保存します。</td>
    <td><img src="docs/readme/connect.jpg" alt="CLIとURLスキームから操作する"><br><b>つなぐ</b><br>CLI と URL から、スクリプトや AI エージェントでも操作できます。</td>
  </tr>
</table>

<sub>画像は紹介ムービーの場面です。</sub>

## 実際の画面

![エディタ。上にツールバー、右に太さを変えるパネル](docs/ui/inspector.jpg)

<table>
  <tr>
    <th width="33%">ランチャー</th>
    <th width="34%">ステッカー</th>
    <th width="33%">設定</th>
  </tr>
  <tr>
    <td><img src="docs/ui/launcher.jpg" alt="ランチャー。撮影のショートカットが並ぶ"></td>
    <td><img src="docs/ui/sticker-color.jpg" alt="縁を緑に変えた犬のステッカー"></td>
    <td><img src="docs/ui/settings.jpg" alt="設定画面"></td>
  </tr>
</table>

## インストール

Apple Silicon の Mac と macOS 15.2 以降で動きます。

1. [Releases](https://github.com/nyatinte/screamshot/releases/latest) から `Screamshot-<バージョン>-arm64.dmg` をダウンロードします（リポジトリが非公開の間は、招待された GitHub アカウントでのログインが必要です）。
2. DMG を開き、Screamshot を Applications フォルダへドラッグします。
3. Screamshot を開きます。Apple の公証を受けていないため、初回は警告で止まります。警告を閉じて、**システム設定 → プライバシーとセキュリティ** の下のほうにある **「このまま開く」** を押してください。
4. **システム設定 → プライバシーとセキュリティ → 画面収録** で Screamshot を ON にして、アプリを開き直します。

### ソースからビルドする

Xcode Command Line Tools、[Blood](https://github.com/anomalyco/blood) 0.0.26 が必要です。

```sh
gh repo clone nyatinte/screamshot
cd screamshot
scripts/lib/setup-signing.sh
scripts/install-app.sh
open /Applications/Screamshot.app
```

初回だけ、**システム設定 → プライバシーとセキュリティ → 画面収録** で Screamshot を ON にして、アプリを開き直してください。

> [!NOTE]
> `scripts/lib/setup-signing.sh` がログインキーチェーンに作る自己署名 identity「Screamshot Local Signing」で署名するため、**再ビルドしても画面収録の許可は維持されます**（2026-12-28 に再ビルド後の連続撮影で確認）。初回または identity を切り替えたときだけ再許可が必要です。identity が無い環境では ad-hoc 署名にフォールバックし、その場合は再ビルドのたびに再許可が必要になります。

## ショートカット

起動してもウインドウは開きません。裏で待っていて、次のキーでいつでも撮れます。

| キー | 動作 |
|---|---|
| <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>3</kbd> | 全画面を撮る |
| <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>4</kbd> | 範囲を撮る |
| <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>5</kbd> | ウインドウを撮る |
| <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>6</kbd> | スクロールして撮る |

Dock のアイコンをクリックするとランチャーが開きます。キーは設定で変えられます。

## CLI と URL

コーディングエージェントは、**JSON 1 個のリクエスト**でスクリーンショット・画像加工・OCR を呼び出せます。標準出力は常に JSON 1 個です。

```sh
alias screamshot=/Applications/Screamshot.app/Contents/MacOS/screamshot

# 画面全体を撮る（--request - で stdin の JSON を読む）
screamshot --request - <<'JSON'
{"source":{"kind":"screen"},"output":{"path":"/tmp/shot.png"}}
JSON

# 特定ウィンドウを背景付きで撮る（最前面の一致ウィンドウ）
screamshot --request - <<'JSON'
{"source":{"kind":"window","selector":{"app":"TextEdit"},"background":{"mode":"gradient","preset":"ocean"}},"output":{"path":"/tmp/framed.png"}}
JSON

# 画像に注釈を付けて保存し、OCR で文字を取る
screamshot --request - <<'JSON'
{"source":{"kind":"file","path":"/tmp/shot.png"},"op":{"kind":"annotate","ops":[{"op":"rect","x":10,"y":10,"w":120,"h":60,"color":"#ff3b30"}]},"output":{"path":"/tmp/shared.png"}}
JSON
screamshot --request - <<'JSON'
{"source":{"kind":"file","path":"/tmp/shared.png"},"op":{"kind":"ocr"}}
JSON
```

- `source`: `screen` / `window` / `area` / `clipboard` / `file`。撮影の指定はこの 1 か所だけです。
- `op`（省略可）: `annotate`（GUI の注釈を全種類、インライン `ops`） / `cutout`（背景透明化） / `sticker`（縁・影） / `ocr`（text / QR）。1 回 1 操作で、出力パスを次の `source` に渡します。
- `screamshot --help` に全フィールドと例、設定ファイル（`~/.config/screamshot/config.toml` など）の実パスを表示します。設定は **TOML を直接編集**します（`config` コマンドはありません）。
- `screamshot capture` / `annotate` / `ocr` / `config` の旧サブコマンドと `--json` は廃止しました。
- 詳細な仕様は [docs/agent-cli-proposal.md](docs/agent-cli-proposal.md)、設計の経緯は [docs/agent-cli-audit.html](docs/agent-cli-audit.html) を参照。
- GUI は従来どおり `screamshot`（引数なし）または URL スキーム（`screamshot://grab/area?then=copy,save` など）で操作できます。
- 開発・検証用の `smoke` / `ui-smoke` / `probe` / `check-rules` / `measure-show` は製品 CLI から分離し、`screamshot-dev` に移しました。

## ドキュメント

| 読むもの | 内容 |
|---|---|
| [詳細仕様と検証状況](docs/details.md) | 細かい動作、確認済みの範囲、既知の制約、フォルダ構成 |
| [CLI とエージェント連携](docs/agent-cli-proposal.md) | JSON リクエスト/レスポンス、終了コード、レシピ |
| [設定と URL](docs/config-and-url.md) | 設定ファイルの全キー、`screamshot://` の一覧 |
| [注釈](docs/annotations.md) | `op: annotate` の `ops` スキーマ |
| [計測](docs/measurements/2026-12-27-spot.md) | 撮影、書き出し、合成の速さ |
| [開発の進め方](docs/dev-workflow.md) | ビルド、テスト、コードの決まり |

開発するときは、コミット前に `scripts/verify.sh` を通します。

---

<sub>
撮影体験は <a href="https://shottr.cc/">Shottr</a> を参考にしています。<br>
紹介ムービーのソースは <a href="https://github.com/nyatinte/screamshot/tree/nyatinte/promotion-movie/promo/film">promo/film</a>、声と月の画像の出典は <a href="https://github.com/nyatinte/screamshot/releases/tag/promo-movie">リリースページ</a> にあります。
</sub>

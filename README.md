<p align="center">
  <img src="assets/readme/hero.webp" alt="Screamshot。よすぎて叫ぶ、スクショツール。macOSのスクリーンショット＆注釈ツール" width="100%">
</p>

<p align="center"><b>日本語</b> ・ <a href="README.en.md">English</a></p>

<p align="center">
  <a href="https://github.com/nyatinte/screamshot/releases/latest"><img src="https://img.shields.io/badge/ダウンロード-DMG-C8102E?style=for-the-badge&logo=apple&logoColor=white" alt="DMG をダウンロード"></a>
  <img src="https://img.shields.io/badge/version-0.2.0-E8712B?style=for-the-badge" alt="0.2.0">
  <img src="https://img.shields.io/badge/macOS-15.2%2B-7A1020?style=for-the-badge" alt="macOS 15.2 以降">
  <img src="https://img.shields.io/badge/Apple_Silicon-arm64-3B2A55?style=for-the-badge" alt="Apple Silicon">
  <img src="https://img.shields.io/badge/Windows_x64-experimental-4A5568?style=for-the-badge" alt="Windows x64 実験的対応">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-2E7D5B?style=for-the-badge" alt="MIT License"></a>
</p>

<p align="center">
  <a href="https://x.com/nyatinte/status/2137388403176198581"><img src="assets/readme/movie.webp" alt="ペンギンの絵を切り抜いてステッカーにする場面" width="82%"></a>
  <br>
  <a href="https://x.com/nyatinte/status/2137388403176198581"><b>▶ 動画を X で見る</b></a>
</p>

> スクショ → 物体検出 → 背景切り抜き → 枠線が簡単にできる！
>
> [@nyatinte](https://x.com/nyatinte/status/2137388403176198581)

## できること

<img src="assets/readme/sticker.webp" alt="ステッカーにする。縁の色も太さも影も、あとから何度でも変えられる" width="100%">

<table>
  <tr>
    <td width="50%"><img src="assets/readme/capture.webp" alt="撮る。全画面、範囲、ウインドウ、スクロール"></td>
    <td width="50%"><img src="assets/readme/scroll.webp" alt="スクロールして撮る。長いページもつないで1枚にする"></td>
  </tr>
  <tr>
    <td><img src="assets/readme/annotate.webp" alt="描く。注釈は何度でも直せる"></td>
    <td><img src="assets/readme/hide.webp" alt="隠す。モザイクとぼかし"></td>
  </tr>
  <tr>
    <td><img src="assets/readme/read.webp" alt="読み取る。画像の文字とQRコードをテキストにする"></td>
    <td><img src="assets/readme/finish.webp" alt="整える。背景、角丸、影を付けてPNG、JPEG、WebPで保存する"></td>
  </tr>
</table>

## 実際の画面

<table>
  <tr>
    <td width="50%"><img src="assets/readme/inspector.webp" alt="エディタ。右のパネルで矢印の太さと色を選ぶ"></td>
    <td width="50%"><img src="assets/readme/optimize.webp" alt="出力設定。形式ごとの容量と画質を見比べて、コピーか書き出しを選ぶ"></td>
  </tr>
  <tr>
    <td align="center">エディタ</td>
    <td align="center">出力設定</td>
  </tr>
</table>

## ショートカット

| <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>3</kbd> | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>4</kbd> | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>5</kbd> | <kbd>⌘</kbd> <kbd>⇧</kbd> <kbd>6</kbd> |
|:---:|:---:|:---:|:---:|
| 全画面 | 範囲 | ウインドウ | スクロール |

どれも好きなキーに変えられます（Windows では `Ctrl` + `Shift` + `3`〜`6`）。**設定 → ホットキー** で、使いたいキーを押すだけです。使わないものは未設定にできます。保存先、ファイル名、画像形式、撮影後の動作も設定で変えられます。

## インストール

1. [DMG をダウンロード](https://github.com/nyatinte/screamshot/releases/latest)して、Screamshot を Applications へドラッグします。
2. 開くと警告で止まるので、**システム設定 → プライバシーとセキュリティ → このまま開く** を押します。
3. 同じ画面の **画面収録** で Screamshot を ON にして、開き直します。

起動後は裏で待っています。Dock のアイコンを押すとランチャーが開きます。

<details>
<summary>Windows x64（実験的）</summary>

Windows x64 版は実験的対応です。単体バイナリ（`Screamshot.exe`）として動作し、システムトレイに常駐します（未署名のため初回は SmartScreen で「詳細情報 → 実行」が必要です）。細かな仕様差は [リファレンスの Windows セクション](docs/reference.md#windows) を参照してください。

ソースからビルドするには Windows x64 環境で [Blood](https://github.com/anomalyco/blood) 0.0.30 を入れ、次を実行します。

```powershell
git clone https://github.com/nyatinte/screamshot.git
cd screamshot
blood build --release -o dist\Screamshot.exe
```

</details>

<details>
<summary>ソースからビルドする（macOS）</summary>

Xcode Command Line Tools と [Blood](https://github.com/anomalyco/blood) 0.0.30 が必要です。

```sh
git clone https://github.com/nyatinte/screamshot.git && cd screamshot
scripts/lib/setup-signing.sh
scripts/install-app.sh
```

</details>

## CLI と URL

スクリプトや AI エージェントからも、撮影、加工、文字の読み取りができます。

```sh
/Applications/Screamshot.app/Contents/MacOS/screamshot --request - <<'JSON'
{"source":{"kind":"window","selector":{"app":"TextEdit"},"background":{"mode":"gradient","preset":"ocean"}},"output":{"path":"/tmp/framed.png"}}
JSON

open 'screamshot://grab/area?then=copy,save'
```

## もっと詳しく

[CLI、設定、URL のリファレンス](docs/reference.md) ・ [コントリビュート](CONTRIBUTING.md)

---

<p align="center">
  作者 <a href="https://github.com/nyatinte">NakamuraTakumi（@nyatinte）</a> ・ <a href="https://x.com/nyatinte">X</a> ・ <a href="https://nyatinte.pages.dev">Web</a>
  <br>
  <sub>コードは <a href="LICENSE">MIT License</a>。アイコンとペンギンの絵は対象外で、無断で使えません ・ <a href="docs/credits.md">クレジット</a> ・ 撮影体験は <a href="https://shottr.cc/">Shottr</a> を参考にしています</sub>
</p>

# Sanguine

**Blood で書く、macOS スクリーンショット & アノテーションツール。**
[Shottr](https://shottr.cc/) の体験をリスペクトしつつ、[Blood](https://github.com/anomalyco/blood) でフルスクラッチに再実装して、
パフォーマンスとカスタマイズ性を突き詰めるためのプロジェクト。

- **名前の由来:** **Sanguine（サンギン）** は「血の色の／血色のよい／楽観的な」という英語で、
  赤チョーク（sanguine）で絵を描くこと・その画材も指す。Blood で書く赤入れ（アノテーション）ツールにふさわしい、
  「血」と「描画」を重ねた名前。
- **旧仮称:** Bloodshot（Blood + shot）。
- **パッケージ名 / 実行ファイル:** `sanguine`
- **バージョン:** 1.0.0（**一部の GUI 操作・`.app` の TCC キャプチャは未検証**。下記「既知の制約・未検証」参照）

## いまの状態

- [x] 基盤: Blood package（`image` + `ui`）、CLI、GUI、計測、ドキュメント
- [x] **M1:** フルスクリーン取得 → GUI 表示 → PNG/JPEG/WebP 保存・コピー、CLI `capture`
- [x] **M2:** 注釈モデル + 単一ラスタライザ（14 ツール + picker）、`annotate` CLI、GUI エディタ
  （選択・移動・リサイズ、Undo/Redo、プロパティ、キャンバス回転/リサイズ/クロップ、Open/Save/Save As/Copy/Pin/OCR）
- [x] **M3:** 設定ファイル（36 キー、flat TOML、`config` CLI、Preferences 4 タブ）、テンプレート保存、
  Save As、Pin、メニューバー、URL スキーム、グローバルホットキー、アプリアイコン + `.app`
- [x] **M4:** カーソルディスプレイ取得、範囲/ウィンドウ/スクロールキャプチャの実装、`--area` / `--delay` / `--repeat`、
 追加キャプチャ（Add Cap）、履歴（Prev/Next）、最終範囲の再取得。GUI + CLI の同一実行ファイル排他をワーカー分離で解消
- [x] **M5:** OCR/QR（Vision、ja-JP/en-US、CLI `ocr` + GUI OCR、QR payload、改行除去・二重スペース防止）
- [x] **M6 / F:** ベンチ（注釈 20 図形、スクロール合成）、計測レポート、設定/URL/注釈ドキュメント

> **v1.0 完了について（重要）:** 2026-12-26 時点で、CLI・注釈・設定/URL・画像/OCR パイプラインは自動テストまたは実測で
> 確認済み。GUI の基本操作（起動、`⌘R` クリーンキャプチャ、矩形描画、保存、コピー、OCR、Preferences 表示、`.app` 起動、
> `sanguine://settings`）も確認済み。ズームは `make ui-smoke` でショートカット状態遷移（125% / fit / 1:1 / fit）、
> OCR は `⌘⇧O`、Pin は `⌘⇧P` で生成（`pin ok=1 id=1`）を検証済み。
> `dist/Sanguine.app/Contents/MacOS/sanguine` をターミナルから直接起動した場合は `.app` バイナリでもキャプチャ/保存/コピー/ズーム/OCR/Pin が成功。
> 範囲キャプチャは新既定ホットキー `cmd+shift+opt+4` でオーバーレイを開き、フリーズ画像表示・ドラッグ選択（Shift 正方形 800×800）・
> Enter 確定、`⌘A` 全画面→Enter を取り込みまで実機確認済み。Text ツールの複数行入力（`hello` / Enter / `world` / Esc）と
> `sanguine://load/clipboard` での画像読み込みも確認済み。
> UI も刷新し、Rect 描画 → Undo → Redo、Text の複数行入力、`sanguine://load/clipboard`、範囲オーバーレイを実機確認済み。
> さらに、GUI のツール一式（Crop 含む。ルーペと画像オーバーレイは後に GUI から削除）、選択の移動/リサイズ、Undo/Redo、ズーム/Pan の見た目とドラッグ、
> **ウィンドウ選択オーバーレイ**（ホバー/クリック/Esc）、**スクロールキャプチャ**（TextEdit で 13 frames → 1140×3000）、
> **Save As**、**Pin のドラッグ/リサイズ**、4 つの既定ホットキー（`cmd+shift+opt+3/4/5/6`）、**メニューバークリック**、
> **Preferences の Apply & Save** を実機確認済み。
> キャプチャ後の Crop 既定化（ドラッグ→Enter で即切り抜き、Esc キャンセル）も確認済み。
> 色プリセット（緑で矩形 → 青へ再着色 → Undo で緑に復帰、紫でテキスト、オレンジでハイライト）を確認。
> ホバーツールチップ（1 行・半透明・短縮文言・上に表示、ツール行は赤黄緑ボタンと非重複、クリック透過でスウォッチ操作可、離すと消える）を確認。
> 常時表示のヘルプバーは廃止（説明はホバーツールチップとステータスバーに集約）。
> GUI から**ルーペと画像オーバーレイ**を削除（ツールは 15 個に。CLI の `annotate` は `magnifier` / `overlay` を互換のため維持）。
> 背景を透明化（合成画像 800×600 の白矩形+オレンジ円 → 207×97 の透過 PNG/WebP、角 alpha=0・被写体 alpha=1 を確認）と、
> 透過プレビューのグレー/白チェッカー柄（`checker.blood`、保存には焼き込まない）を確認。
> 保存形式ピルでの `PNG → JPEG → WebP` 切替・保存拡張子 `.jpg` / `.webp` 追従を確認。
> スクロール撮影を**上下両方向**に対応（現在位置から下へ撮影→上へ折り返して現在位置より上も撮影→上下を結合）。300 行の番号付き検証ターゲットで
> 現在位置より下 12 フレーム・上 6 フレームを結合し、LINE 000〜299 が重複・欠落なく 1 枚になることを確認（RMS 許容判定で横長・左寄せテキストの誤結合も修正）。
> **クリップボードから読み込む**（2 行目ボタン / `⌘⇧L` / 空状態の「クリップボード」/ メニューバー）を追加し、クリップボードの PNG を
> 読み込んでエディタ（1400×900）を開くことを確認。設定画面から `⌘⇧L` でもエディタに復帰して画像が開く。`ui-smoke` に読み込み検証を追加。
> アイコン群を 2 行（1 行目ツール 15 個 / 2 行目ファイル操作 + メタ情報）に分割し、**全アイコンを 40pt ボタン + 20pt シンボルに統一**。
> 1400×900 と 1055×900 の両方でメタ情報が切れずに収まることを確認（狭い窓では画像はフィット縮小）。
> ツール/操作アイコンのホバー説明バー、英字 1 キーのツールショートカット（R=矩形 / L=直線 / T=テキストを実機確認、全 15 ツールに割当、
> テキスト入力中の `rect` 入力がツール切替にならないことも確認）を追加。
> 設定は 700×680 のコンパクトパネルにリサイズ表示し、タブ（一般 / ホットキー / 保存 / 詳細）のレイアウトと、
> スイッチ切替 → 適用して保存 → エディタに戻る（ウィンドウが 1400×900 に復帰）まで実機確認済み。
> UI は日本語第一に切り替え、エディタ・設定（一般/詳細）・空状態・範囲オーバーレイのヒント・システムメニュー
> （`編集` / `表示` / `ウインドウ`）・ネイティブ保存パネル（`保存` / `名前` / `場所` / `キャンセル`）が日本語で表示されることを確認済み。
> ただし **`Open Image…`、Add Cap / Prev / Next、キャンバス変換・プロパティ・Backdrop 系ボタン、URL `grab/*`、`open` 経由の `.app` キャプチャ（TCC 未許可）** は未検証のため、
> **全 must-have を検証し切った「完全な v1.0」とはまだ言えない**（下記「既知の制約・未検証」参照）。
> その後、ツール定義を `tools/` に分割、`make rules` / pstack スキル導入、アイコンを Blood ブランド（血滴 + S）へ刷新、不要ドキュメントを整理。

> **M1 の既知制約は解消:** GUI のキャプチャは専用ワーカー実行（`/tmp/sanguine-capture-worker-<uid>`）に分離したため、
> **GUI 起動中でも同じ実行パスの CLI がキャプチャできる**（実測確認済み）。並列 CLI 同士は依然として排他。
> GUI キャプチャはワーカー分離方式のまま、hide の過剰な待ちを削って **~0.26 秒**（hotkey→capture ログ中央値）に短縮した（CLI は ~0.11–0.18 秒）。

## UI（Shottr 参考のリニューアル）

2026-12-26 に、Shottr の編集体験を参考に GUI を全面的に作り直しました。

| 空状態 | エディタ | 設定 |
|---|---|---|
| ![空状態](docs/ui/empty.jpg) | ![エディタ](docs/ui/editor.jpg) | ![設定](docs/ui/settings.jpg) |

![ホバーツールチップ（「クリップボードから読み込む」にホバー）](docs/ui/tooltip.jpg)

![背景を透明化（被写体を検出して切り抜き）](docs/ui/cutout.jpg)

※ 画面は日本語 UI。CLI は英語のまま。

- **ツールの分割:** ツールは `tools/` に 1 ツール 1 ファイルで定義し、`tools/spec.blood` のレジストリ（`all_tools` / `tool_spec` / ショートカット / 既定注釈 / 色スロット）を介して
  ツールバー・ツールチップ・入力処理が参照する。ツールバーは `all_tools()` を回して生成するため、ボタン一覧の手編集は不要
  （追加手順は [`docs/dev-workflow.md`](docs/dev-workflow.md)）。
- **[hex (blood branch)](https://github.com/anomalyco/hex/tree/blood) の Shot Editor を参考:** `theme.blood` に UI 色を Palette として集約し、`make rules` が
  `gui/theme.blood` 以外の `ui.Color.from_rgb` を拒否する（hex の `theme.blood` / `color-lint` 相当）。
  ツールバーの Undo/Redo・選択なしの Delete・画像なしの Save/Copy/Pin/OCR/背景透明化は hex と同じく**無効状態を減光**し、クリックしても何もしない。
- **アイコン:** Blood 言語のブランド（`#dc1f3a` の血滴・`#0e0e0e` の黒）に Sanguine の白い `S` を重ねたアイコン。
  `make icon` で 16–512@2x の 10 サイズ入り `AppIcon.icns` を再生成できる。
- **トップバー:** 角丸ドックに SF Symbols のツール 15 個（選択 / パン / 矩形 / 楕円 / 直線 / 矢印 / テキスト / ハイライト / フリーハンド / スポットライト / ぼかし / モザイク / 定規 / スポイト / 切り抜き）とファイル操作 12 個
  （Open / **クリップボードから読み込む** / Save / Save As / Copy / Pin / OCR / 背景を透明化 / Undo / Redo / Delete / Settings）を集約。右端に**色・画像サイズ・ズーム**のメタピル（例: `#ff3b30 · 3420 × 2214 · 27%`）。
- **コンパクトなストリップ:** `STYLE` / `BACKDROP` と `CANVAS` / `TRANSFORM` / `ZOOM` / `LAYER` を小さなピルで整理。
- **ステージ:** プレビューを影付きの額縁カードに中央寄せ。空のときはヒーローカードから Fullscreen / Area / Window / Scrolling / クリップボード / Open をすぐ起動できる。
- **クリップボードから読み込む:** 2 行目のクリップボードアイコン、`⌘⇧L`、空状態の「クリップボード」、メニューバーの「クリップボードから読み込む」、URL `sanguine://load/clipboard` から、
  クリップボードの PNG/TIFF 画像を読み込んでエディタ（1400×900）を開く。読み込み時は注釈・背景を新規ドキュメントとしてリセットし、ツールは選択に戻る。
  画像がない／デコードできない場合はステータスに失敗を表示し、エディタを開いたままにする（設定画面から実行してもエディタに復帰）。
- **色プリセット:** スタイルバーに 9 色のスウォッチ（赤 / オレンジ / 黄 / 緑 / 青 / 藍 / 紫 / 白 / 黒）を常時表示。
  クリックで選択中の注釈を即再着色（Undo 可）、未選択なら新規注釈の既定色に適用。選択中の色にはチェックマーク、ホバーで
  `色: 緑 — …` の説明を表示。テキスト / 矩形 / 楕円 / 直線 / 矢印 / フリーハンドは `annotation.color`、
  ハイライトは `highlighter_color`、定規は `ruler_color` をツールに応じて切り替える。塗りがある図形は塗りも同色系に追従。
- **ホバーツールチップ:** ツール／ファイル操作アイコンや色スウォッチにマウスを乗せると、**ホバーした要素の直上に浮かぶ
  1 行のツールチップ**でアイコン・名前・ショートカットキー・短い説明を表示（例: `矩形 R ドラッグで矩形を描画`、
  `OCR / QR 読み取り ⌘⇧O テキストと QR を読み取り`、`色: 緑 色を緑にする`）。背景は半透明（alpha 0.82）・薄い枠・控えめな影で、
  表示時は **fade + 4pt スライドアップ**、消えるときはフェードアウトする。幅 400pt × 高さ約 30pt のコンパクトな 1 行チップ。
  ツール行のツールチップは上部余白に収め、ウィンドウの赤黄緑ボタンと重ならないよう左端を 76pt 以上にクランプ。
  クリック透過で、表示中も下のボタンをそのまま操作できる。常時表示のヘルプバーは廃止し、説明はツールチップと
  ステータスバー（ツール選択時はステータスにフル文を表示）に集約。
- **ツールショートカット:** 英字 1 キーでツールを切替。`V` 選択 / `P` パン / `R` 矩形 / `E` 楕円 / `L` 直線 / `A` 矢印 / `T` テキスト /
  `H` ハイライト / `F` フリーハンド / `S` スポットライト / `B` ぼかし / `M` モザイク / `U` 定規 / `I` スポイト / `C` 切り抜き。
  `⌘⇧L` クリップボードから読み込む。`Z` / `O` は未割当（`⌘Z` Undo / `⌘O` Open は従来どおり）。**Tab / Space / Enter / Esc は使わない**（日本語入力の変換・確定と衝突するため）。
  テキスト編集中は英字が入力文字として優先され、ツールは切り替わらない。`⌘` 系ショートカットとも競合しない。
- **背景を透明化（被写体検出）:** はさみアイコン／`⌘⇧B` で、macOS Vision の前景インスタンスマスクを使って
  メインの被写体を検出し、背景を透明化して被写体の範囲へ自動切り抜き。ベース画像に適用し、注釈は切り抜き分だけ平行移動。
  背景（Backdrop）はオフになる。**プレビューでは透過部分をグレー／白の市松模様（チェッカー柄）で表示**し、透過していることが分かるように。
  保存・コピー・Pin・OCR はチェッカーを焼き込まず、実際の透過のまま扱う。**PNG / WebP は透過を保持**、JPEG は透過を保存できない（形式ピルで切替可）。
- **保存形式（拡張子）切替:** 2 行目の `形式: PNG` ピルをクリックで PNG → JPEG → WebP を循環し、`⌘S` の既定保存先の拡張子と
  `⌘⇧S` の既定ファイル名に反映（`.png` / `.jpg` / `.webp`）。設定の `save.format` も同じ値（「適用して保存」で永続化）。
- **キャプチャ後の Crop ワークフロー:** スクリーンショットを撮るとエディタが **Crop ツール既定**で開く。ドラッグで切り抜き領域を選び
  （外側は暗く、水色の枠＋ハンドルで表示）、**Enter で即切り抜き**。Esc で予定領域をクリア／もう一度 Esc で Select に戻る。
  Open とクリップボード読み込みは Select で開く。
- **設定:** 歯車を押すと **700×680 のコンパクトなパネル**（Shottr の Preferences 風）にリサイズして表示。セグメントタブ（一般 / ホットキー / 保存 / 詳細）、スイッチ、スタイル付き入力欄、`未保存の変更` バッジ、右下に `適用して保存`。閉じると 1400×900 のエディタに戻る。
- **配色:** ニュートラルダーク + 赤アクセント（Sanguine の赤）。選択中のツールは赤で強調、非選択はゴースト表示。
- **UI 言語:** **日本語が第一言語**。エディタ・設定・ステータス・ツール名・オーバーレイのヒント・メニューバーの撮影メニューを日本語化。
  アプリバンドルではシステムメニュー（`編集` / `表示` / `ウインドウ`）と保存・開くパネルも日本語になる。
  CLI のサブコマンド出力・JSON・stderr ログはエージェント向け契約として英語のまま。
- **検証:** ウィンドウ単体キャプチャ（合成テスト画像のみ、デスクトップは含まない）で空状態・エディタ・設定を確認。
  Rect 描画 → Undo → Redo、Text の複数行入力、範囲オーバーレイ、ズーム、OCR、Pin を実機確認済み。
  選択の移動/リサイズと Pan のマウスドラッグは引き続き未検証。

## クイックスタート

```sh
cd ~/Developer/sanguine
export PATH="$HOME/.local/blood:$HOME/.blood/bin:$PATH"
make help                        # 開発ループの高速ターゲット一覧

make verify                      # check + test + smoke + 全 bench（~7 秒）
blood bench --samples 5          # 13 benchmarks（image + annotate + scroll）

make build                       # /tmp/sanguine-bin（warm ~0.5–1 秒）
./sanguine-bin --help
./sanguine-bin capture --fullscreen --out /tmp/shot.png --json
./sanguine-bin capture --area 100,100,800,600 --out /tmp/area.png --json
./sanguine-bin capture --repeat --out /tmp/area-again.png --json
./sanguine-bin annotate --in /tmp/shot.png --ops ops.json --out /tmp/annotated.png --json
./sanguine-bin ocr /tmp/shot.png --json
./sanguine-bin config path
./sanguine-bin config set save.format jpeg
./sanguine-bin                    # GUI を起動（または blood run）

# GUI の自動スモーク（キャプチャ→保存→コピー→ズーム→OCR→Pin。TCC/Accessibility 必要、~7–10 秒）
make ui-smoke

# アプリバンドル（アイコン + URL スキーム付き）
make app                          # -> dist/Sanguine.app
make install                      # -> /Applications/Sanguine.app（INSTALL_DIR=... で変更可）
open /Applications/Sanguine.app
open 'sanguine://settings'
```

### アプリとして使う（画面収録の許可）

`make app` / `make install` で通常の `.app` としてビルド・インストールでき、`open` で起動できる（起動・ウィンドウ表示・
日本語システムメニュー・保存パネルまで確認済み）。**撮影だけは初回に画面収録の許可が必要**:

1. `open /Applications/Sanguine.app` で起動する
2. システム設定 → プライバシーとセキュリティ → **画面収録** で `Sanguine` を ON にする
3. Sanguine を終了して開き直す（`⌘Q` → 再起動）

未許可のまま `⌘⇧⌥3` などを押すと、撮影は行われずアプリ内に
「フルスクリーンの撮影に失敗しました: 画面収録の権限が必要です。…」と表示される（アプリ自体は起動・編集できる）。
開発中に `dist/Sanguine.app/Contents/MacOS/sanguine` をターミナルから直接起動する場合は、ターミナル側の画面収録権限で動作する。
ad-hoc 署名なので、再ビルド後に画面収録の再許可を求められる場合がある。

開発ループの実測とコツは [`docs/dev-workflow.md`](docs/dev-workflow.md) を参照。編集時は `make check F=<file>`、
CLI は `make smoke`（~0.3 秒）、GUI は `make ui-smoke`、コミット前に `make verify`（~7–13 秒）。

必要なもの: **macOS 15.2+ arm64**（検証は macOS 27.0.1 / Apple M5）、Xcode Command Line Tools、Blood 0.0.22、
Screen Recording 権限（TCC）。CLI の Screen Recording は実行元（ターミナル等）に、`.app` はバンドルに許可が必要。
`blood` が見つからない場合は `export PATH="$HOME/.local/blood:$HOME/.blood/bin:$PATH"`。
`make icon`（`scripts/make-icon.swift` + `sips` + `iconutil`）で `assets/icon-1024.png` と `assets/AppIcon.icns` を再生成できる（生成物はコミット）。
  アイコンは Blood のブランド（クリムゾン `#dc1f3a` の血滴 + 白い S、`#0e0e0e` の黒）に寄せている。

### 設定ファイル

すべての設定は **`~/.config/sanguine/config.toml`**（`SANGUINE_CONFIG` / `XDG_CONFIG_HOME` で上書き可）に集約。
36 キー。CLI から読み書きできる:

```sh
sanguine config path
sanguine config list
sanguine config set save.format jpeg
sanguine config set save.template 'sanguine-{date}-{time}'
sanguine config set annotation.color '#0a84ff'
sanguine config set hotkeys.area 'cmd+shift+opt+4'
```

GUI の Preferences（Settings ボタン / メニューバー / `sanguine://settings`）も同じファイルを編集する。
キー一覧・範囲・URL ルート・ホットキー形式は [`docs/config-and-url.md`](docs/config-and-url.md)。

## 主な機能

- **キャプチャ:** フルスクリーン（カーソル下のディスプレイ）、範囲（ドラッグ、サイズ表示、Esc/Enter、矢印 1px、Shift 正方形）、
  ウィンドウ（ホバーでハイライト、クリック）、スクロール（**上下両方向**: 現在位置から下へ撮ってから上へ折り返し、重なり合成、`scroll.max_height`）、
  遅延（`--delay N` / Delayed Capture）、直前の範囲（`--repeat`）、Add Capture。
- **注釈:** Rect / Ellipse / Line / Arrow / Text（CoreText、日本語・複数行）/ Highlighter / Freehand / Spotlight / Blur /
  Pixelate / Ruler / Picker / Crop、背景（backdrop: 単色/グラデーション、角丸、影、余白）。
  ※ GUI のツールは 15 個（ルーペ / 画像オーバーレイは GUI から削除）。`annotate` CLI は `magnifier` / `overlay` も引き続き対応。
  選択・移動・リサイズ、Undo/Redo、前面へ、複製、削除、プロパティ（色・線幅・塗り・不透明度・フォントサイズ）、
  キャンバス回転/リサイズ/クロップ、ズーム（Fit / 100% / ±、Pan ツール）。GUI と `annotate` CLI は同じモデル/ラスタライザを使う。
- **出力:** Save（設定の保存先・テンプレート・形式・JPEG 品質・Retina 1x 保存）、Save As（PNG/JPEG/WebP）、Copy、
  Pin（常に手前・ドラッグ移動・スクロールでリサイズ）、OCR/QR（結果テキストをクリップボードへ）。
- **OCR/QR:** Vision（ja-JP/en-US）+ `VNDetectBarcodesRequest`。改行除去オプション、二重スペース防止、QR payload を含む JSON。
- **自動化:** CLI（`--json`、安定した終了コード、stdout/stderr 分離）、`sanguine://` URL スキーム（`grab/*`, `ocr`, `show`,
  `settings`, `load/clipboard`, `then=copy,save,edit,pin`）、グローバルホットキー（Carbon、設定可能）、メニューバー。
- **設定:** 36 キーの flat TOML、CLI `config`、Preferences、テンプレート `{date}` `{time}` `{unix_ms}`。

詳細: [`docs/features.md`](docs/features.md) / [`docs/annotations.md`](docs/annotations.md) /
[`docs/config-and-url.md`](docs/config-and-url.md) / [`docs/cli-and-agent.md`](docs/cli-and-agent.md)。

## 計測（M1 → v1 の要約）

- エンコード改善: CLI PNG encode 98.8 → **53.0 ms**（total 206.9 → **156.4 ms**）、JPEG encode 43.5 → **21.2 ms**、
  WebP encode 42.8 → 39.3 ms。`bench_encode_rgba_png` 72.4 → **52.8 ms**、JPEG 31.3 → **11.0 ms**、WebP 34.7 → **13.9 ms**。
- 新規: `bench_annotate_flatten`（20 図形、3420×2214）**4.44 ms**、`bench_scroll_stitch`（10 strips → 3420×4920）**5.20 ms**。
- GUI キャプチャは自ウィンドウ除外のため ~1 秒に退行していたが、hide の固定 0.4 秒 pump と 60ms settle を外し、
  実測 **hotkey→capture ログ 0.21–0.37 秒（中央値 0.26 秒）** に短縮（M1 は 56.8 ms）。詳細は
  [`docs/measurements/2026-12-27-spot.md`](docs/measurements/2026-12-27-spot.md)（最適化後のスポット計測）。
- **ミューテーションテスト:** [mizchi/mutator](https://github.com/mizchi/mutator) の外部ランナーとして Blood 用アダプタ
  [`scripts/mutator_blood.py`](scripts/mutator_blood.py) を実装。`make mutation` で `viewport.blood` / `scroll.blood` を対象に実行できる。
  2026-12-27 の結果は **72 候補 / 41 kill / 31 等価（非等価の生存 0）**。追加テスト 8 本で 19 個を新たに kill した。
  詳細と限界は [`docs/mutation-testing.md`](docs/mutation-testing.md)。
- **Shottr との比較:** 直接の head-to-head は未計測。2026-12-27 のスポット計測では、
  GUI の hotkey→capture ログが最適化後 **0.21–0.37 秒**（中央値 0.26 秒。worker capture 128–245ms）で、
  Shottr の公称「17ms grab / ~165ms show」よりまだ遅い（旧 0.75–1.03 秒から約 3 倍高速化）。一方、エンコード（PNG 51ms / JPEG 10ms / WebP 14ms）、
  注釈 20 図形 3.5ms、スクロール結合 5.2ms などのバックエンドと CLI は速い。
  **「ベンチマーク的に Shottr より良い」とはまだ言えない**。詳細は
  [`docs/measurements/2026-12-27-spot.md`](docs/measurements/2026-12-27-spot.md)。

## リポジトリ構成（v1）

```
sanguine/
├── package.blood / package.lock
├── main.blood                 # capture / annotate / ocr / config / hidden worker / GUI
├── cli.blood                  # capture 引数・ヘルプ・JSON・終了コード
├── annotate_cmd.blood         # annotate CLI + parser tests
├── ocr_cmd.blood              # OCR CLI
├── config_cmd.blood           # config CLI
├── annotations.blood          # AnnOp / Doc / Backdrop / CanvasSpec / ops JSON
├── raster.blood               # 単一ラスタライザ、canvas 変換、選択枠
├── core.blood                 # キャプチャ、エンコード、クリップボード、最終範囲
├── worker.blood               # GUI キャプチャワーカー（__capture-worker）
├── gui.blood                  # GUI エントリ（起動・draw・run）
├── gui/                       # GUI 機能モジュール（namespace sanguine.gui）
│   ├── messages.blood         # GuiMsg
│   ├── session.blood          # ワーカー・ホットキー登録・セッション・load_new_document
│   ├── capture.blood          # フルスクリーン/範囲/ウィンドウ/スクロール/開く/クリップボード
│   ├── url.blood              # URL ディスパッチ
│   ├── pointer.blood          # キャンバスのポインタ・選択・テキスト入力・ズーム
│   ├── input.blood            # ショートカット・ツール選択・色/背景の操作
│   ├── prefs.blood            # 設定フィールド・循環・適用・設定画面 body
│   ├── actions.blood          # action_help / handle_msg / 保存形式 helpers
│   ├── widgets.blood          # ボタン・色スウォッチ・ラベル等の UI 部品
│   ├── theme.blood            # セマンティック Palette（UI 色はここだけ）
│   ├── tooltip.blood          # ホバーツールチップ
│   ├── editor.blood           # エディタ本体
│   ├── render.blood           # refresh / render_full（gui_core 由来）
│   ├── io.blood               # 保存/コピー/Pin/OCR/背景透明化（gui_core 由来）
│   └── history.blood          # Undo/Redo/履歴/キャンバス変換（gui_core 由来）
├── gui_core.blood             # GuiState / HistEntry / 色プリセット / 共通 helper
├── raster.blood               # 単一ラスタライザのコア（合成・背景・キャンバス変換・選択枠）
├── raster/draw_shapes.blood   # 図形・テキスト・フリーハンド・定規の描画
├── raster/draw_effects.blood  # ハイライト/スポットライト/ぼかし/モザイク/ルーペ/オーバーレイ
├── settings.blood             # Config スキーマ・ホットキー・テンプレート・パス
├── settings/values.blood      # キー値の get/set・検証
├── settings/io.blood          # TOML parse/render・load/save
├── settings/tests.blood       # 設定テスト
├── .agents/skills/            # pstack スキル（no-comments / correct / tdd / how / why / principle-*）
├── scripts/check_rules.py     # コメント規約・アイコン/plist ルール（make rules）
├── scripts/make-icon.sh/.swift# アイコン生成（make icon）
├── tools/                     # ツール定義（1 ツール 1 ファイル + レジストリ）
│   ├── tool.blood             # Tool enum
│   ├── spec.blood             # all_tools / ToolSpec / shortcut / default_op_for の集約
│   ├── <name>.blood           # select, pan, rect, ellipse, line, arrow, text, highlight,
│   │                          # freehand, spotlight, blur, pixelate, ruler, picker, crop
│   ├── toolbar.blood          # 40pt のツール/アクションボタン描画
│   └── registry_tests.blood   # ツール登録の不変条件テスト
├── url.blood / scroll.blood / ocr.blood / annotations.blood / checker.blood
├── native/
│   ├── sanguine_mac.m         # ScreenCaptureKit / クリップボード / ワーカー生成
│   ├── sanguine_ui.m          # メニューバー / Carbon ホットキー / URL / Pin / パネル / オーバーレイ / スクロール
│   ├── sanguine_text.m        # CoreText 1 行描画
│   └── sanguine_vision.m      # Vision OCR/QR
├── assets/                    # icon-1024.png / AppIcon.icns（Blood 血滴 + S、CFBundleIconFile=AppIcon で同梱）
├── packaging/Info.plist       # bundle id / URL scheme / icon / version
├── scripts/build-app.sh       # dist/Sanguine.app を生成
├── scripts/smoke.sh           # ヘッドレス CLI スモーク（TCC 不要）
├── scripts/ui-smoke.sh        # GUI スモーク（キャプチャ→保存→コピー）
├── scripts/ui_probe.swift     # ui-smoke 用 CGEvent/AX ドライバ
├── Makefile                   # check/test/build/smoke/ui-smoke/bench/verify
├── bench/                     # image_bench, annotate_bench, scroll_bench, run.sh, results/
├── docs/
│   ├── dev-workflow.md        # 開発ループ・ツール追加手順・プラットフォーム制約・ルール
│   ├── annotations.md         # 注釈 ops JSON スキーマ
│   ├── config-and-url.md      # 設定 36 キー・URL・ホットキー
│   ├── cli-and-agent.md       # CLI / エージェント契約
│   ├── features.md            # 機能インベントリ（Shottr 比較・実装状況）
│   ├── mutation-testing.md    # mizchi/mutator によるミューテーションテスト
│   ├── measurements/2026-12-27-spot.md
│   └── ui/                    # editor / empty / settings / tooltip / cutout のスクリーンショット
└── AGENTS.md
```

## 設計の柱

- **OS に近い部分だけ FFI、それ以外は全部 Blood。** 画像処理・注釈・合成・設定・テンプレート・URL 解釈・スクロール合成・
  OCR 後処理は Blood。ScreenCaptureKit / Vision / AppKit / Carbon は `native/` の薄い層に閉じ込める。
- **単一ラスタライザ。** 注釈はベクタのレイヤーとして保持し、表示・保存・コピー・Pin・CLI で同じ `render_doc` を使う。
- **エージェント第一級。** 非対話 CLI、`--json`、安定した終了コード、stdout はデータ / stderr はログ。
  設定は 1 ファイルに集約し、`config get/set` で機械的に変更できる。契約は [`docs/cli-and-agent.md`](docs/cli-and-agent.md)。
- **測ってから速くする。** 新規パイプラインには `bench_*` を追加し、`bench/results/` に生データを残す。
- **日本語ドキュメント、英語コード。**

## 既知の制約・未検証

- `.app` に Screen Recording を許可した環境でのバンドル版キャプチャ（TCC 未許可）。`.app` を Terminal から直接起動すると Terminal の TCC を継承する
- メニューバーのステータスアイコンはこの Mac のメニューバーが満杯だと macOS のオーバーフローで隠れる（項目を整理すると表示）
- `Open Image…` のパス、Add Cap / Prev / Next ボタン、キャンバス変換・プロパティ・Backdrop ボタン、URL `grab/*` は未検証
- 背景透明化は合成画像のみ検証（実写真・複数被写体・注釈付き画像は未確認）。チェッカー柄は 400% 表示のみ確認
- ツールチップのアニメーション途中フレーム、1055 幅でのクランプは未確認
- `annotate` CLI の `magnifier` / `overlay` は GUI から削除済みだが互換のため維持

## 次の一手

1. `.app` に Screen Recording を許可した環境でバンドル版キャプチャを確認
2. 未検証のボタン（Open Image / Add Cap / Prev / Next / キャンバス変換 / プロパティ / Backdrop）と URL `grab/*` を確認
3. 背景透明化を実写真・複数被写体・注釈付き画像で確認し、チェッカー柄を等倍・縮小でも確認
4. 残りのツールショートカット・ホバーアクションを実機確認
5. v1.1: クラウド共有、手描き風/アーチ矢印/スマート選択/オブジェクト消去、印刷、ドラッグアウト、通知アニメ、テーマ切替

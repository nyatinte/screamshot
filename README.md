# Screamshot

**Blood で書く、macOS スクリーンショット & アノテーションツール。**
[Shottr](https://shottr.cc/) の体験をリスペクトしつつ、[Blood](https://github.com/anomalyco/blood) でフルスクラッチに再実装して、
パフォーマンスとカスタマイズ性を突き詰めるためのプロジェクト。

- **名前の由来:** **Screamshot** は「スクリーム（悲鳴）+ スクリーンショット」。撮られた画面のほうが悲鳴を上げる、という意味を込めた名前。
- **表示名:** アプリ名は **Screamshot** に統一。アプリ内（ウインドウ・ランチャー・メニュー項目・権限/状態案内・ツールチップ）に加え、OS バンドルの表示名（Finder / Dock / システムのアプリメニュー）も英語 `Screamshot`。
- **旧称:** Sanguine（サンギン）。
- **実行ファイル / CLI:** `screamshot`（Blood パッケージ名・`namespace` は内部名 `sanguine` のまま）
- **バージョン:** 1.0.0（v1.0 完成。検証状況と残る外部環境依存は下記参照）

## いまの状態

- [x] 基盤: Blood package（`image` + `ui`）、CLI、GUI、計測、ドキュメント
- [x] **M1:** フルスクリーン取得 → GUI 表示 → PNG/JPEG/WebP 保存・コピー、CLI `capture`
- [x] **M2:** 注釈モデル + 単一ラスタライザ（14 op + backdrop）、`annotate` CLI、GUI エディタ（15 ツール）
  （選択・移動・リサイズ、Undo/Redo、プロパティ、キャンバス回転/リサイズ/クロップ、Open/Save/Save As/Copy/Pin/OCR）
- [x] **M3:** 設定ファイル（39 キー、flat TOML、`config` CLI、Preferences 4 タブ）、テンプレート保存、
  Save As、Pin、メニューバー、URL スキーム、グローバルホットキー、アプリアイコン + `.app`
- [x] **M4:** カーソルディスプレイ取得、範囲/ウィンドウ/スクロールキャプチャの実装、`--area` / `--delay` / `--repeat`、
 追加キャプチャ（Add Cap）、履歴（Prev/Next）、最終範囲の再取得。GUI + CLI の同一実行ファイル排他をワーカー分離で解消
- [x] **M5:** OCR/QR（Vision、ja-JP/en-US、CLI `ocr` + GUI OCR、QR payload、改行除去・二重スペース防止）
- [x] **M6 / F:** ベンチ（注釈 20 図形、スクロール合成）、計測レポート、設定/URL/注釈ドキュメント

> **v1.0 完了（検証済み）:** CLI・注釈・設定/URL・画像/OCR は自動テストまたは実測済み。GUI は以下を実機検証済み:
> - **基本:** 常駐起動（ウィンドウ非表示）、Dock/`open -a`/URL でのランチャー復帰、ランチャーの最近の撮影復元、close→hide（赤ボタン/`⌘W`）、起動時スプラッシュ（`general.show_splash`、既定 false）、グローバルホットキー撮影、`⌘R` クリーンキャプチャ、保存/コピー、`.app` 直接起動、`open` 経由 URL、アプリメニュー「撮影」と Dock 右クリックメニュー。
> - **キャプチャ:** 範囲（ドラッグを離すと即撮影 / `Space` でウィンドウ選択に切替 / `⌘A` 全画面 / Shift 正方形 / Esc キャンセル）、ウィンドウ（ホバー / クリック / URL）、
>   スクロール上下（上端開始・下端開始・URL、300 行ターゲット）、遅延、再撮影、履歴 Prev/Next、追加撮影、
>   `--area` / `--repeat` / `--delay`、キャンセル時に after_capture が誤発火しないこと。
> - **エディタ:** 15 ツールと全ショートカット、選択 / 移動 / リサイズ、クリックで Undo を汚さないこと、Undo/Redo（注釈・ステッカー・透明化・切り抜き/回転/リサイズの画像スナップショット）、
>   プロパティ（色 / 線幅 / 塗り / 不透明度 / フォントサイズ、非対応の注釈では拒否）、Backdrop（有効 / モード / 余白 / 角丸 / 影）、
>   キャンバス変換（左回転 / 右回転 / 半分 / 2倍）、履歴 Prev/Next、Crop、ズーム（Fit / 100% / ± / Pan、表示率とログの整合）、
>   ホバーツールチップ（アンカー修正・1055 幅・フェード途中フレーム）、右側インスペクタ（テキストはサイズ、矩形・線・矢印などは太さをスライダーで調整。選択中の注釈は Undo 可）、テキストの背景ラベル（既定は赤背景 + 白文字、透明へ切替可、背景色は選択色）、通常コピー / 保存成功後の自動クローズ。
> - **ファイル / 出力:** Open（PNG/JPEG ほか対応形式）、Save / Save As、Copy、Pin（ドラッグ / リサイズ）、OCR/QR、形式切替、
>   クリップボード読込（ボタン / `⌘⇧L` / ランチャーのショートカット / メニュー / URL / 設定画面から）、背景透明化（実写真・複数被写体・注釈付き・被写体なし）、ステッカー（ワンクリック透明化＋白枠、枠色/幅/影/HEX/枠外し、保存透過、設定記憶、JPEG→PNG 自動切替）、Undo/Redo（透明化・ステッカー・注釈・キャンバス変換、画像スナップショット）、
>   透過プレビューの市松模様（Fit / 100% / 約400%・保存は透過のまま）。
> - **設定 / 自動化:** Preferences 4 タブ、Apply & Save、Reload、設定 39 キー、URL 全ルート（`show` / `settings` / `load/clipboard` /
>   `grab/fullscreen` / `area` / `window` / `scrolling` / `delayed` / `repeat` / `append` / `ocr`）と `then=copy,save,edit,pin`、
>   メニュー「撮影」・Dock メニュー・ステータスメニューの有効/無効検証、画面収録の権限確認メニュー。
> - **自動検証:** `scripts/ui-smoke.sh` が全 15 ツールショートカット、クリップボード読込、設定画面からの撮影、ズーム、OCR、Pin をログ/PNG で検証。`blood lint` はプロジェクトの warning 0 / advice 0。
> **`open` 起動の `.app` の Screen Recording 許可も検証済み（2026-12-27）:** この Mac でユーザーが許可→再起動後、常駐状態からの `⌘⇧⌥3` で
> 3420×2214 のフルスクリーン撮影が成功し、`screamshot://grab/fullscreen?then=edit` も成功した。未許可時の失敗表示・権限メニューも確認済み。
> ad-hoc 署名のため **再ビルド / 再インストールのたびに TCC がリセットされ再許可が必要**（2026-12-27 実測）。ターミナルから直接起動した `.app` / CLI は起動元の TCC を継承して動作する。
> 後から追加した改善: セマンティックテーマ `gui/editor/theme.blood` と色リント、無効アクションの減光、全操作の構造化ログ、
> GUI/設定/ラスタの機能別ファイル分割、`hex` (blood) の Shot Editor を参考にした UI 規約。
> **M1 の既知制約は解消:** GUI のキャプチャは専用ワーカー実行（`/tmp/screamshot-capture-worker-<uid>`）に分離したため、
> **GUI 起動中でも同じ実行パスの CLI がキャプチャできる**（実測確認済み）。並列 CLI 同士は依然として排他。
> GUI キャプチャはワーカー分離方式のまま、hide の過剰な待ちを削って **~0.26 秒**（hotkey→capture ログ中央値）に短縮した（CLI は ~0.11–0.18 秒）。

## UI（Shottr 参考のリニューアル）

2026-12-26 に、Shottr の編集体験を参考に GUI を全面的に作り直しました。

| ランチャー（最近の撮影 + ショートカット） | エディタ | 設定 |
|---|---|---|
| ![ランチャー](docs/ui/launcher.jpg) | ![エディタ](docs/ui/editor.jpg) | ![設定](docs/ui/settings.jpg) |

![右側インスペクタ（矩形の「太さ」スライダー）](docs/ui/inspector.jpg)

![テキストの背景ラベル（赤背景 + 白文字。`fill` 指定で描画した例）](docs/ui/text-label.jpg)

![ホバーツールチップ（「クリップボードから読み込む」にホバー）](docs/ui/tooltip.jpg)

![背景を透明化（被写体を検出して切り抜き）](docs/ui/cutout.jpg)

![ステッカー（白枠 12px）](docs/ui/sticker.jpg)

![ステッカー（カラーパネルで枠色 #00ff45）](docs/ui/sticker-color.jpg)

![ネイティブカラーパネル（NSColorPanel）](docs/ui/color-panel.jpg)

![ステッカー + Backdrop（切り抜きに背景・影）](docs/ui/sticker-backdrop.jpg)

![画像最適化バー（6プリセット・推定サイズ）](docs/ui/optimize.jpg)

※ 画面は日本語 UI。CLI は英語のまま。

- **ツールの分割:** ツールは `tools/` に 1 ツール 1 ファイルで定義し、`tools/spec.blood` のレジストリ（`all_tools` / `tool_spec` / ショートカット / 既定注釈 / 色スロット）を介して
  ツールバー・ツールチップ・入力処理が参照する。ツールバーは `all_tools()` を回して生成するため、ボタン一覧の手編集は不要
  （追加手順は [`docs/dev-workflow.md`](docs/dev-workflow.md)）。
- **[hex (blood branch)](https://github.com/anomalyco/hex/tree/blood) の Shot Editor を参考:** `theme.blood` に UI 色を Palette として集約し、`python3 scripts/check_rules.py` が
  `gui/editor/theme.blood` 以外の `ui.Color.from_rgb` を拒否する（hex の `theme.blood` / `color-lint` 相当）。
  ツールバーの Undo/Redo・選択なしの Delete・画像なしの Save/Copy/Pin/OCR/背景透明化は hex と同じく**無効状態を減光**し、クリックしても何もしない。
- **アイコン:** 「叫ぶウインドウ」— 月明かりの下で叫ぶウインドウとキャプチャブラケットのイラスト。
  正本は `assets/final.svg`（1024）と `assets/small.svg`（16/32px 用の簡略版）。`scripts/make-icon.sh` が SVG から
  `assets/icon-1024.png` と 16–512@2x の 10 サイズ入り `assets/AppIcon.icns` を生成する（SVG 全体を 824/1024 に収めて中央配置してから、macOS 標準の余白 100/1024・スクワークル角丸を適用。角の外側は透明。16/32px は `small.svg`、それ以外は `final.svg`。`small.svg` は 16px でも目と口が読めるよう調整）。
- **ロゴフォント / ロゴマーク:** ランチャー中央の `Screamshot` は **Chalkduster**（macOS 標準のホラー調チョークフォント）。起動時に `ui.Window.font` で `ui.FACE_USER` スロットへ登録し、30pt で表示する（登録失敗時はシステムフォント 22pt にフォールバック）。上部のマークは **アプリアイコン**（`assets/icon-1024.png` を同梱し 76×76 で表示）に置き換えた（読み込み失敗時は従来の `camera.viewfinder` にフォールバック）。
- **トップバー:** 角丸ドックに SF Symbols のツール 15 個（選択 / パン / 矩形 / 楕円 / 直線 / 矢印 / テキスト / ハイライト / フリーハンド / スポットライト / ぼかし / モザイク / 定規 / スポイト / 切り抜き）とファイル操作 12 個
  （Open / **クリップボードから読み込む** / Save / Save As / Copy / Pin / OCR / 背景を透明化 / Undo / Redo / Delete / Settings）を集約。右端に**色・画像サイズ・ズーム**のメタピル（例: `#ff3b30 · 3420 × 2214 · 27%`）。
- **コンパクトなストリップ:** `STYLE` / `BACKDROP` と `CANVAS` / `TRANSFORM` / `ZOOM` / `LAYER` を小さなピルで整理。
- **常駐起動:** 起動すると **ウィンドウを表示せず常駐**する（旧「準備完了」ページは廃止）。`⌘⇧⌥3`〜`⌘⇧⌥6` のグローバルホットキーで撮影すると結果が表示される。Dock アイコンをクリック（または `open -a /Applications/Screamshot.app`）すると **720×560 のランチャー**が開き、最近の撮影（現在のセッションの履歴、最新 5 件）とショートカット一覧を表示する。`⌘O` / `⌘⇧L` / `⌘R` などのウィンドウショートカットはこの表示中に使える。`screamshot://show` でも表示できる。Dock 右クリックメニュー・メニュー「撮影」は常駐中も利用可能。
- **閉じる = ランチャーへ戻る:** 赤ボタン / `⌘W` でウィンドウを閉じると、**アプリは終了せず常駐に戻り、ランチャー表示へ切り替わる**（現在の編集内容は履歴へ同期され、ランチャーの「最近の撮影」の最新として残る）。終了は `⌘Q` またはメニュー「Screamshot を終了」。
- **起動時ランチャー（スプラッシュ）:** 設定 `general.show_splash`（既定 **false**、Preferences → 一般「起動時にランチャーを表示（スプラッシュ）」）を ON にすると、起動時に 720×560 のランチャーを表示する。既定は完全非表示の常駐。
- **ランチャーの最近の撮影:** 履歴の最新 5 件を新しい順に表示。クリック、または **`1`〜`5` キー**（`1` = 最新）で 1400×900 のエディタに復元する（`RestoreRecent` / `RestoreRecentLatest`）。履歴は**現在のセッション内のみ**（再起動をまたぐ永続化は未対応）。
- **ステージ:** プレビューを影付きの額縁カードに中央寄せ。画像がないときは **ツールバー類を出さず、ショートカットのヒントだけ**を中央に表示する。撮影または画像読み込みで通常のエディタに切り替わる。
- **クリップボードから読み込む:** 2 行目のクリップボードアイコン、`⌘⇧L`（ウィンドウ表示中）、メニューバーの「クリップボードから読み込む」、Dock メニュー、URL `screamshot://load/clipboard` から、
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
- **背景を透明化（被写体検出）:** 画像読み込み後に 2 行目へ表示される **「背景を透明化」ラベルボタン**／はさみアイコン／`⌘⇧B`／
  メニュー「撮影」→「背景を透明化」／Dock 右クリックメニューから実行。macOS Vision の前景インスタンスマスクを使って
  メインの被写体を検出し、背景を透明化して被写体の範囲へ自動切り抜き。ベース画像に適用し、注釈は切り抜き分だけ平行移動。
  背景（Backdrop）はオフになる。**`⌘Z` で透明化を Undo できる**（透明化前の画像・注釈・背景をスナップショットから復元、Redo も可）。**プレビューでは透過部分をグレー／白の市松模様（チェッカー柄）で表示**し、透過していることが分かるように。
  **内部の穴補完:** Vision のマスクが背景と同系色の被写体内部（例: 紫の背景に紫の帽子）を背景と誤判定して穴を開けることがあるため、**被写体に囲まれた閉じた透過領域（alpha < 128）を自動で埋める**（既定 ON）。
  設定 `general.fill_cutout_holes`（Preferences → 詳細「切り抜きの内部の穴を埋める」、既定 true）で OFF にすると従来どおり穴を残す。腕と体の間など本来の背景の隙間も埋まる場合があるため、その場合は OFF にする。
  保存・コピー・Pin・OCR はチェッカーを焼き込まず、実際の透過のまま扱う。**PNG / WebP は透過を保持**、JPEG は透過を保存できない（形式ピルで切替可）。
- **ステッカー（切り抜き後の枠）:** 切り抜き後のインラインバー、または 2 行目の **「ステッカー」** ボタンから作成。
  - 透明化していない画像で「ステッカー」を押すと、**背景を透明化 → 白枠追加を 1 クリック**で実行（すでに透過済みの画像では枠だけ追加）。
  - デフォルトは **白 `#ffffff`・枠幅 12px・影 OFF**。**アプリ起動中は最後に使った色・幅・影を記憶**し、次の画像でも同じ設定を使う（再起動で白・12px・OFF に戻る。新規画像では枠とバーだけリセットされる）。被写体のシルエット（アルファ）の外側に枠を膨張させ、キャンバスは枠の分だけ広がる。
  - **縁は 2× スーパーサンプリングで滑らかに描画**（2× グリッドの距離変換 + 4 サブサンプル平均 + 50% コンターのシルエット）。薄い alpha フリンジは枠に含めず、切り抜き端の微小ノイズによる突起を抑える。被写体そのものはぼかさない。
  - **透過保護:** ステッカーを ON にした時点で保存形式が JPEG なら、**PNG に自動で切り替える**（ステータスに表示）。ON 後に自分で JPEG を選んだ場合はそのまま。
  - インラインバーで **枠色**（9 色スウォッチ + `#rrggbb` の HEX 入力 + **`カラー…` でネイティブ NSColorPanel**）、**枠幅**（4 / 8 / 12 / 16 / 24 / 32px を −/+ で循環）、
    **影**（ON/OFF）、**枠を外す**、**閉じる** を操作。変更はプレビュー・保存・コピー・Pin・OCR に即反映される。
  - 枠は描画時に合成する非破壊処理。何度でも色・幅・影を変更でき、「枠を外す」で元の透過切り抜きに戻る。透過は PNG / WebP で保持。
  - 注釈は枠の上に描画され、枠は切り抜きベースのシルエットだけを対象にする。複数の独立した被写体にはそれぞれ枠が付く。
  - 画像の読み込み・追加撮影・履歴の Prev/Next では、枠とバーをリセットする（記憶した色・幅・影は保持）。
  - **Undo / Redo 対応:** ステッカーの ON/OFF・色・幅・影は `⌘Z` / `⌘⇧Z` 対象（透明化も含め、操作順に Undo できる）。Undo は画像・注釈・ステッカーの変更をまとめて扱う。
- **カラーピッカー（ネイティブ NSColorPanel）:** スタイルバー / ステッカーバーの **`カラー…`** を押すと macOS 標準のカラーパネルを開き、任意の色を選択できる。
  スタイルバーでは選択中の注釈（未選択なら現在ツールの既定色）、ステッカーバーでは枠色へ即時反映（Undo 可）。既存の 9 色スウォッチ + HEX 入力と併用できる。
- **画像最適化（書き出しプリセット）:** 2 行目の **`最適化`** を押すと最適化バーを表示。用途別の 6 プリセットで、推定サイズと出力寸法を確認しながら保存できる。
  - `原寸PNG`（可逆・原寸）/ `高画質`（JPEG 90・原寸）/ `Web/SNS`（JPEG 80・長辺 1600px）/ `軽量`（JPEG 70・長辺 1280px）/ `最小`（JPEG 60・長辺 1000px）/ `透過WebP`（WebP 可逆・長辺 1600px・アルファ保持）。
  - 透過画像では既定で `透過WebP` を選択。JPEG 系を選ぶと `透過なし` を表示（アルファは失われる）。
  - `保存` は設定の保存先フォルダへ `テンプレート名-<slug>.<ext>`（例: `screamshot-20261227-211211-web.jpg`）で保存し、ステータスにパス・寸法・実サイズを表示。
  - 最適化バーでプリセットを切り替えると再計測（`optimize measure ...`）、保存時に現在の画像から再エンコード（`optimize ok=1 ...`）。`save.retina_1x` は適用しない。
- **撮影音:** GUI の撮影成功時（フルスクリーン / 範囲 / ウィンドウ / 遅延 / 再撮影 / 追加撮影 / スクロール / URL の `grab/*`）に、短いシステム音 **Tink** を鳴らす（読み込み・開く・OCR などでは鳴らない。CLI `capture` も無音）。設定 **`general.screenshot_sound`**（既定 **true**、Preferences → 一般「サウンド」→「撮影時にスクリーンショット音を鳴らす」）で OFF にできる。ログは `screenshot sound ok=1 rc=0` / `sound skipped=1`。
- **保存形式（拡張子）切替:** 2 行目の `形式: PNG` ピルをクリックで PNG → JPEG → WebP を循環し、`⌘S` の既定保存先の拡張子と
  `⌘⇧S` の既定ファイル名に反映（`.png` / `.jpg` / `.webp`）。設定の `save.format` も同じ値（「適用して保存」で永続化）。
- **キャプチャ後の Crop ワークフロー:** スクリーンショットを撮るとエディタが **Crop ツール既定**で開く。ドラッグで切り抜き領域を選び
  （外側は暗く、水色の枠＋ハンドルで表示）、**Enter で即切り抜き**。Esc で予定領域をクリア／もう一度 Esc で Select に戻る。
  Open とクリップボード読み込みは Select で開く。
- **設定:** 歯車を押すと **700×680 のコンパクトなパネル**（Shottr の Preferences 風）にリサイズして表示。セグメントタブ（一般 / ホットキー / 保存 / 詳細）、スイッチ、スタイル付き入力欄、`未保存の変更` バッジ、右下に `適用して保存`。閉じると 1400×900 のエディタに戻る。
- **配色:** ニュートラルダーク + 赤アクセント（Screamshot の赤）。選択中のツールは赤で強調、非選択はゴースト表示。
- **UI 言語:** **日本語が第一言語**。エディタ・設定・ステータス・ツール名・オーバーレイのヒント・メニューバーの撮影メニューを日本語化。
  アプリバンドルではシステムメニュー（`編集` / `表示` / `ウインドウ`）と保存・開くパネルも日本語になる。
  CLI のサブコマンド出力・JSON・stderr ログはエージェント向け契約として英語のまま。
- **検証:** ウィンドウ単体キャプチャ（合成テスト画像のみ、デスクトップは含まない）でランチャー・エディタ・設定・ツールチップ・背景透明化を確認。
  Rect 描画 → Undo → Redo、Text の複数行入力、範囲オーバーレイ、ズーム、OCR、Pin、選択の移動/リサイズ、Pan のドラッグを実機確認済み。

## クイックスタート

```sh
cd ~/Developer/sanguine
export PATH="$HOME/.local/blood:$HOME/.blood/bin:$PATH"

scripts/verify.sh                # check + lint + rules + test + smoke + 全 bench（~7–14 秒）
blood bench --samples 5          # 13 benchmarks（image + annotate + scroll）

blood build --release -o /tmp/sanguine-bin   # warm ~0.5–1 秒
/tmp/sanguine-bin --help
/tmp/sanguine-bin capture --fullscreen --out /tmp/shot.png --json
/tmp/sanguine-bin capture --area 100,100,800,600 --out /tmp/area.png --json
/tmp/sanguine-bin capture --repeat --out /tmp/area-again.png --json
/tmp/sanguine-bin annotate --in /tmp/shot.png --ops ops.json --out /tmp/annotated.png --json
/tmp/sanguine-bin ocr /tmp/shot.png --json
/tmp/sanguine-bin config path
/tmp/sanguine-bin config set save.format jpeg
/tmp/sanguine-bin                    # GUI を起動（常駐。起動時は非表示）

# GUI の自動スモーク（常駐起動→グローバルホットキーで撮影→保存→コピー→ズーム→15 ツール→設定画面撮影→OCR→Pin。TCC/Accessibility 必要、~12–15 秒）
scripts/ui-smoke.sh

# アプリバンドル（アイコン + URL スキーム付き）
scripts/build-app.sh             # -> dist/Screamshot.app
scripts/install-app.sh           # -> /Applications/Screamshot.app（引数でインストール先を変更可）
open /Applications/Screamshot.app
open 'screamshot://settings'

```

### アプリとして使う（画面収録の許可）

`scripts/build-app.sh` / `scripts/install-app.sh` で通常の `.app` としてビルド・インストールでき、`open` で起動できる（起動・ウィンドウ表示・
日本語システムメニュー・保存パネルまで確認済み）。**撮影だけは初回に画面収録の許可が必要**:

1. `open /Applications/Screamshot.app` で起動する
2. システム設定 → プライバシーとセキュリティ → **画面収録** で `Screamshot` を ON にする
3. Screamshot を終了して開き直す（`⌘Q` → 再起動）

未許可のまま `⌘⇧⌥3` などを押すと、撮影は行われずアプリ内に
「フルスクリーンの撮影に失敗しました: 画面収録の権限が必要です。…」と表示される（アプリ自体は起動・編集できる）。
開発中に `dist/Screamshot.app/Contents/MacOS/screamshot` をターミナルから直接起動する場合は、ターミナル側の画面収録権限で動作する。
ad-hoc 署名なので、**再ビルド / 再インストールのたびに画面収録の再許可が必要**になる（2026-12-27 実測: スムージング改修後の再インストールで TCC がリセットされ、再許可が必要になった）。
現在の `/Applications/Screamshot.app` は 2026-12-28 の **Blood 0.0.25 移行バッチ**（Space ウィンドウ選択 / 自動クローズ / 右インスペクタを含む）で再インストール済み。再インストールでリセットされた画面収録の TCC は 2026-12-28 に **再許可済み**で、`.app` で以下を確認した: `screamshot://grab/fullscreen?then=save` → 3420×2214・869,717 B（エディタ 1400×900）、範囲オーバーレイ `⌘⇧⌥4` → Space → Finder ウィンドウをクリック → 保存で 1840×984（920×492pt の Finder ウィンドウ）、保存成功後の自動クローズ（ウィンドウ 0・プロセス生存）、クリップボード読み込み + コピー自動クローズ。確認用のテスト撮影ファイルは削除済み。再インストールのたびに ad-hoc 署名変更で TCC がリセットされる。

開発ループの実測とコツは [`docs/dev-workflow.md`](docs/dev-workflow.md) を参照。編集時は `blood check <file>`、
CLI は `blood build --release -o /tmp/sanguine-bin` の後に `scripts/smoke.sh`（~0.3 秒）、GUI は同じ binary で `scripts/ui-smoke.sh`、
コミット前に `scripts/verify.sh`（check + lint + rules + test + smoke + bench、~7–14 秒）。`Makefile` は使わず、`blood` の標準コマンドと `scripts/` に集約している。

必要なもの: **macOS 15.2+ arm64**（検証は macOS 27.0.1 / Apple M5）、Xcode Command Line Tools、Blood 0.0.25（`package.blood` の `toolchain: "0.0.25"` で固定）、
Screen Recording 権限（TCC）。CLI の Screen Recording は実行元（ターミナル等）に、`.app` はバンドルに許可が必要。
`blood` が見つからない場合は `export PATH="$HOME/.local/blood:$HOME/.blood/bin:$PATH"`。
`scripts/make-icon.sh`（`sips` + `scripts/make-icon.swift` + `iconutil`）で SVG 正本（`assets/final.svg` / `assets/small.svg`）から `assets/icon-1024.png` と `assets/AppIcon.icns` を再生成できる（生成物はコミット）。
  アイコンは「叫ぶウインドウ」— 月明かりの下で叫ぶウインドウとキャプチャブラケットのイラスト。

### 設定ファイル

すべての設定は **`~/.config/screamshot/config.toml`**（`SCREAMSHOT_CONFIG` / `XDG_CONFIG_HOME` で上書き可）に集約。
39 キー。CLI から読み書きできる:

```sh
screamshot config path
screamshot config list
screamshot config set save.format jpeg
screamshot config set save.template 'screamshot-{date}-{time}'
screamshot config set annotation.color '#0a84ff'
screamshot config set hotkeys.area 'cmd+shift+opt+4'
```

GUI の Preferences（Settings ボタン / メニューバー / `screamshot://settings`）も同じファイルを編集する。
キー一覧・範囲・URL ルート・ホットキー形式は [`docs/config-and-url.md`](docs/config-and-url.md)。

## 主な機能

- **キャプチャ:** フルスクリーン（カーソル下のディスプレイ）、範囲（**ドラッグを離した瞬間に撮影**、サイズ表示、Esc キャンセル、`⌘A` 全画面、Shift 正方形）、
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
- **自動化:** CLI（`--json`、安定した終了コード、stdout/stderr 分離）、`screamshot://` URL スキーム（`grab/*`, `ocr`, `show`,
  `settings`, `load/clipboard`, `then=copy,save,edit,pin`）、グローバルホットキー（Carbon、設定可能）、メニューバー
  （アプリメニュー「撮影」・Dock 右クリックメニュー・ステータスメニュー。画像なし等では項目が無効化される）。
- **設定:** 39 キーの flat TOML、CLI `config`、Preferences、テンプレート `{date}` `{time}` `{unix_ms}`。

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
  [`scripts/lib/mutator_blood.py`](scripts/lib/mutator_blood.py) を実装。`scripts/mutation.sh` で `core/viewport.blood` / `core/scroll.blood` を対象に実行できる。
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
├── package.blood / package.lock / main.blood   # エントリ（CLI / worker / GUI）
├── cli/                       # CLI コマンド（namespace sanguine.cli）
│   ├── cli.blood              # capture 引数・ヘルプ・JSON・終了コード・共有出力
│   ├── annotate_cmd.blood     # annotate CLI + parser tests
│   ├── ocr_cmd.blood          # OCR CLI
│   └── config_cmd.blood       # config CLI
├── core/                      # 実行基盤・キャプチャ・スクロール（namespace sanguine）
│   ├── core.blood             # FFI 境界、ScreenCaptureKit、エンコード、クリップボード、最終範囲、画像 crop
│   ├── format.blood           # 保存形式名・拡張子からの形式推論
│   ├── version.blood          # VERSION 定数（CLI とヘルプで共有）
│   ├── worker.blood           # GUI キャプチャワーカー（__capture-worker）
│   ├── scroll.blood           # スクロール合成（重なり探索・結合・テスト）
│   └── viewport.blood         # プレビューの fit/zoom/pan/crop 数学
├── annotate/                  # 注釈モデル・ステッカー（namespace sanguine）
│   ├── annotations.blood      # AnnOp / Doc / Backdrop / CanvasSpec / ops JSON
│   ├── sticker.blood          # ステッカー枠生成（アルファ膨張・任意色・影）
│   ├── ann_tests.blood        # 注釈・ラスタライズのテスト
│   └── sticker_tests.blood    # ステッカー枠・幅循環のテスト
├── vision/                    # Vision 連携（namespace sanguine）
│   ├── ocr.blood              # OCR / QR 後処理
│   └── cutout.blood           # 前景マスクによる背景透明化
├── url/url.blood              # screamshot:// URL パーサ（namespace sanguine.url）
├── gui/                       # GUI（namespace sanguine.gui）
│   ├── app.blood              # 起動・draw・run
│   ├── state/                 # 状態・メッセージ・セッション
│   │   ├── core.blood         # GuiState / HistEntry / 色プリセット / 共通 helper
│   │   ├── messages.blood     # GuiMsg
│   │   └── session.blood      # ワーカー・ホットキー登録・load_new_document
│   ├── editor/                # エディタ描画・テーマ・部品
│   │   ├── editor.blood       # エディタ本体
│   │   ├── toolbar.blood      # 40pt のツール/アクションボタン描画
│   │   ├── widgets.blood      # ボタン・色スウォッチ・ラベル
│   │   ├── theme.blood        # セマンティック Palette（UI 色はここだけ）
│   │   └── checker.blood      # 透過プレビューの市松模様
│   ├── canvas/                # キャンバス操作
│   │   ├── render.blood       # refresh / render_full
│   │   ├── pointer.blood      # ポインタ・選択・テキスト入力・ズーム
│   │   ├── input.blood        # キー・ショートカット・色/背景・ツール選択
│   │   └── history.blood      # Undo/Redo/履歴/キャンバス変換
│   ├── flows/                 # 撮影・入出力・URL・最適化のフロー
│   │   ├── actions.blood      # action_help / handle_msg / 保存形式
│   │   ├── capture.blood      # フルスクリーン/範囲/ウィンドウ/スクロール/開く/クリップボード
│   │   ├── io.blood           # 保存/コピー/Pin/OCR/背景透明化
│   │   ├── url.blood          # URL ディスパッチ
│   │   └── optimize.blood     # 画像最適化プリセット（エンコード・保存・バー）
│   ├── panels/                # パネル・インスペクタ
│   │   ├── inspector.blood    # 右側インスペクタ
│   │   ├── prefs.blood        # 設定フィールド・循環・適用・設定画面
│   │   ├── launcher.blood     # ランチャー（最近の撮影 + ショートカット）・起動スプラッシュ
│   │   ├── tooltip.blood      # ホバーツールチップ
│   │   └── sticker.blood      # ステッカーバー・色/幅/影/枠外しの操作
│   └── tests/                 # GUI のテスト（actions / input / prefs / optimize）
│       ├── actions_tests.blood
│       ├── input_tests.blood
│       ├── prefs_tests.blood
│       └── optimize_tests.blood
├── raster/                    # 単一ラスタライザ（namespace sanguine）
│   ├── core.blood             # 合成・背景・キャンバス変換・選択枠・render_doc
│   ├── draw_shapes.blood      # 図形・テキスト・フリーハンド・定規
│   └── draw_effects.blood     # ハイライト/スポットライト/ぼかし/モザイク/ルーペ/オーバーレイ
├── settings/                  # 設定（namespace sanguine.settings）
│   ├── core.blood             # Config スキーマ・ホットキー・テンプレート・パス
│   ├── values.blood           # キー値の get/set・検証
│   ├── io.blood               # TOML parse/render・load/save
│   ├── tests.blood            # 設定・値・パスのテスト（894 行）
│   └── hotkey_tests.blood     # ホットキーのテスト（181 行）
├── tools/                     # ツール定義（1 ツール 1 ファイル + レジストリ）
│   ├── tool.blood             # Tool enum
│   ├── spec.blood             # all_tools / ToolSpec / ToolStyle / shortcut / default_op_for
│   ├── registry_tests.blood   # ツール登録の不変条件テスト
│   ├── shape/                 # rect / ellipse / line / arrow
│   ├── ink/                   # text / freehand / highlight / ruler
│   ├── effect/                # blur / pixelate / spotlight
│   └── cursor/                # select / pan / picker / crop
├── native/
│   ├── sanguine_mac.m         # ScreenCaptureKit / クリップボード / ワーカー生成
│   ├── sanguine_ui.m          # メニューバー / Carbon ホットキー / URL / Pin / パネル / オーバーレイ / スクロール
│   ├── sanguine_text.m        # CoreText 1 行描画
│   └── sanguine_vision.m      # Vision OCR/QR・前景マスク
├── assets/                    # final.svg / small.svg（正本）/ icon-1024.png / AppIcon.icns（叫ぶウインドウ）
├── packaging/Info.plist       # bundle id / URL scheme / icon / version
├── scripts/
│   ├── verify.sh              # check + lint + rules + test + smoke + bench（--fast で bench 省略）
│   ├── build-app.sh           # dist/Screamshot.app を生成
│   ├── install-app.sh         # .app をビルドして /Applications 等へインストール
│   ├── check_rules.py         # コメント規約・色リント・1000 行上限・1 フォルダ 10 ファイル・モジュール依存境界/非循環・アイコン/plist ルール
│   ├── make-icon.sh/.swift    # SVG → icon-1024.png / AppIcon.icns（sips + マスク + iconutil）
│   ├── smoke.sh               # ヘッドレス CLI スモーク（TCC 不要）
│   ├── ui-smoke.sh            # GUI スモーク（キャプチャ→保存→コピー→ツール→設定→OCR→Pin）
│   ├── mutation.sh            # ミューテーション実行 / 候補一覧 / セットアップ
│   └── lib/                   # スクリプト補助
│       ├── mutator_blood.py   # mizchi/mutator 用 Blood アダプタ
│       └── ui_probe.swift     # ui-smoke 用 CGEvent/AX ドライバ
├── bench/                     # image_bench, annotate_bench, scroll_bench, run.sh, results/
├── docs/
│   ├── dev-workflow.md        # 開発ループ・ツール追加手順・プラットフォーム制約・ルール
│   ├── annotations.md         # 注釈 ops JSON スキーマ
│   ├── config-and-url.md      # 設定 39 キー・URL・ホットキー
│   ├── cli-and-agent.md       # CLI / エージェント契約
│   ├── features.md            # 機能インベントリ（Shottr 比較・実装状況）
│   ├── mutation-testing.md    # ミューテーションテスト
│   ├── measurements/2026-12-27-spot.md
│   └── ui/                    # launcher / editor / settings / settings-details / tooltip / cutout / sticker / sticker-color / sticker-backdrop / optimize / color-panel
├── .agents/skills/            # pstack スキル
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

- **`open` 経由で起動した `.app` の Screen Recording 許可:** 2026-12-27 にユーザーが許可→再起動し、常駐状態からの `⌘⇧⌥3` 撮影（3420×2214）と
  `screamshot://grab/fullscreen?then=edit` の成功を確認。未許可時の失敗メッセージ・権限メニュー（`permission open=1`）も確認済み。
  **ad-hoc 署名なので、再ビルド / 再インストールのたびに TCC がリセットされ再許可が必要**（2026-12-27 実測）。ターミナルから直接起動した `.app` / CLI は起動元の TCC を継承して動作する。
- **常駐起動 / ランチャー:** 起動時はウィンドウ非表示。Dock クリック / `open -a` / `screamshot://show` で 720×560 のランチャー（最近の撮影 + ショートカット）を表示する。赤ボタン / `⌘W` で閉じるとアプリは終了せず、ランチャーへ戻る。終了は `⌘Q` / メニュー。`⌘O` / `⌘⇧L` / `⌘R` 等のウィンドウショートカットは**ランチャーまたはエディタ表示中のみ**有効。最近の撮影は現在のセッションの履歴のみで、再起動をまたぐ永続化は未対応。起動時ランチャーは `general.show_splash`（既定 false）で有効化。
- **メニューバーのステータスアイコン:** この Mac ではメニューバーが満杯のため macOS のオーバーフローで隠れる。同じ操作はアプリメニュー「撮影」と
  Dock 右クリックメニューから実行でき、どちらも画像なし・履歴なし等で項目が無効化される（検証済み）。
- **スクロール撮影:** 固定ヘッダ / 固定フッターや大きな空白領域では重なりを検出できず `NoOverlap` になり得る（上端・下端開始は検証済み）。
- **背景透明化:** 実写真（犬 / 人物+犬 / 人物+花）で確認。被写体に重なる草など背景の一部が残る場合がある（Vision の前景マスクの性質）。被写体なし画像では
  失敗メッセージを出し、画像・履歴を変更しないことを確認。複数被写体は 1 つの前景として結合される。
- **`annotate` CLI:** `magnifier` / `overlay` は GUI から削除済みだが互換のため維持。
- **ステッカー:** 枠は切り抜きベースのアルファ（被写体シルエット）にのみ付く。注釈がシルエット外へはみ出しても注釈は枠に包まれない。
  `annotate` CLI / URL / 設定ファイルには未対応（GUI のみ、設定キーは増やしていない）。枠色は 9 色 + `#rrggbb` の HEX 入力、
  枠幅は 4–32px のプリセット、影は固定オフセット・ぼかしの簡易ドロップシャドウ。近接して重なる被写体は 1 つの枠に統合される。
  Backdrop との同時使用と Crop 後の再計算は GUI スクリプトでの自動検証が未追加（実装済み）。履歴 Prev/Next のリセットは実機確認済み。
- **未対応 / 対象外:** v1.0 must-have は検証済み（`open` 起動 `.app` の TCC 成功経路も 2026-12-27 に確認）。再ビルド時の ad-hoc 署名変更に伴う再許可はユーザー操作が必要。

## 今後の候補（v1.1 以降）

- クラウド共有、手描き風 / アーチ矢印 / スマート選択 / オブジェクト消去、印刷、ドラッグアウト、通知アニメ、ライト/ダークテーマ切替
- hex の純 Blood ベクターアイコン、ポップオーバー型 picker、テキストスタイル、Crop アスペクトプリセット（`docs/dev-workflow.md` 参照）

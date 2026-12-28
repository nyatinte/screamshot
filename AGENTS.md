This is a Blood package (`package.blood` + `.blood` files).
Run `blood guide` for syntax/laws, `blood guide std` for typed stdlib signatures, and `blood guide list` for all topics.
Run `blood check` and `blood test` after edits (both auto-sync disk).

# Screamshot (project rules)

Screamshot は Blood で書く macOS スクリーンショット & アノテーションツール。`https://shottr.cc/` の体験を Blood で再実装し、
性能とカスタマイズ性で超えるのが目標。まず `README.md`、`docs/details.md`、`docs/features.md`、`docs/measurements/` を読むこと。
アプリ名は **`Screamshot`** に統一（アプリ内のウインドウ・ランチャー・メニュー項目・権限/状態案内・ツールチップに加え、OS バンドルの `ja.lproj` / `en.lproj` の表示名も `Screamshot`）。実行ファイル・CLI・バンドルは `screamshot` / `Screamshot.app`。内部の `namespace sanguine`・パッケージ名 `sanguine`・`sg_*`・`native/sanguine_*.m` は旧名のまま残す（ユーザーに見える実行ファイル・CLI・アプリ名・開発用バイナリ `/tmp/screamshot-bin` は `screamshot` / `Screamshot`）。

- **言語:** ドキュメントは日本語、コードの識別子・コミットメッセージは英語。
- **計測ファースト:** 画像処理・注釈・合成の新規パイプライン段階には `bench_*` ベンチ（`blood bench` が拾う）を足す。
  計測結果は `./bench/run.sh <YYYY-MM-DD>` で `bench/results/` に保存。過去の日付の結果は上書きしない。
- **個人情報:** 実際の画面キャプチャ（デスクトップや通知を含む）を `bench/fixtures` やリポジトリにコミットしない。
  ベンチは合成画像か、配布可能な素材で行う。
- **OS 依存は薄く:** ScreenCaptureKit / Vision / グローバルホットキー / クリップボード等の FFI は専用の薄い層に閉じ込め、
  画像処理・注釈モデル・設定・テンプレートは Blood で書く。
- **非破壊:** 注釈はベクタのレイヤーとして保持し、書き出し時にラスタライズする。Rasterize は明示操作。
- **権限:** キャプチャ系の自動テスト・計測には macOS の Screen Recording 権限が必要。権限が無い環境では
  「取得できなかった」ことを記録し、数値を捏造しない。
- **完了条件:** 変更後は `blood check` と `blood test`、パフォーマンスに関わる変更なら `blood bench` を通す。

## 開発ループ（高速化）

詳細と実測: [`docs/dev-workflow.md`](docs/dev-workflow.md)。要点:

- 編集中は **変更ファイルだけ** チェック: `blood check <file>`（全体は `blood check`、70ms 前後）。
- テストは全体が 2–3 秒（キャッシュ済み）。出力を絞るなら `blood test -k <pattern>`、失敗再実行は `blood test --failed`。
- CLI/設定/注釈を触ったら **`blood build --release -o /tmp/screamshot-bin` の後に `scripts/smoke.sh`**（TCC 不要・~0.3–0.4 秒。annotate 10 ops + overlay + canvas + エラー経路 + config）。GUI のキャプチャ/保存/コピー/ズーム/OCR/Pin を触ったら
  **同じ binary で `scripts/ui-smoke.sh`**（TCC + Accessibility、~12–15 秒、隔離 HOME/SCREAMSHOT_CONFIG、ログ+ファイル検証。インストール済み `Screamshot.app` が常駐しているとグローバルホットキーが競合するため、一時バイナリの ui-smoke 前に `.app` を終了する。全 14 ツール・設定画面からの撮影も含む。コピー/保存の自動クローズを確認したら再撮影して続行する順序。ロック画面中は機能検証のみで注記が出る。OCR は Pin より先に実行）。
  画面が寝ている/権限が無い環境では SKIP される。`ui-smoke` はクリーンキャプチャの目視までは保証しない。
- 性能系は `blood bench -k annotate --samples 5` / `blood bench -k scroll --samples 5`、計測保存は `./bench/run.sh <name>`。
- コミット前は **`scripts/verify.sh`**（check + lint + rules + test + smoke + 全 bench、~7–14 秒）。`blood lint` はプロジェクトの warning 0 / advice 0（2026-12-28 に advice 23 件を解消。pkg/ui・image 側の advice は残る）。
- **ツールチェーン:** `package.blood` の `toolchain: "0.0.25"` で **Blood 0.0.25** に固定（2026-12-28 移行）。プロジェクト内では `blood` が自動で 0.0.25 を使う。`package.lock` の `.Blood` 依存（`ui` / `image` / `abi` / `ui.*` + 新規 `color` / `gpu` / `motion`）も 0.0.25 の commit `427981f4d5a5` に更新済み。`color` は直接依存（`Dep { name: "color", source: .Blood }`）。更新は `blood pkg update`、切替は `blood toolchain use 0.0.25`（既定 toolchain は 0.0.22 のままでよい）。0.0.23 以降は `.blood` が workspace store として無視され、`warning: ignoring ".blood" for the workspace store` が出るが無害（`.blood` は削除しない）。0.0.24 移行ルール `blood rewrite --to 0.0.24 --from 0.0.23` は 0 ファイル変更だった。
- Undo/Redo は `gui/state/core.blood` の `UndoEntry`（Ops / Sticker / Image）を `gui/canvas/history.blood` で処理する。透明化・切り抜き・回転・リサイズは Image スナップショット（最大 8 件、全体は 64 件）。切り抜き/回転/リサイズは変換前に `image_undo_entry` を取り、`after_canvas_change` の後に `push_undo_entry` する。ステッカーは `gui/panels/sticker.blood` の各操作で `record_sticker_undo` を呼ぶ。
- テストの実効性は **`scripts/mutation.sh`**（mizchi/mutator + `scripts/lib/mutator_blood.py`、既定 core/viewport + core/scroll、~4–5 分・Missed が残ると exit 2）で確認する。
  結果・等価ミュータントの分類・限界は [`docs/mutation-testing.md`](docs/mutation-testing.md)。`scripts/verify.sh` には含めない。
- 通常の GUI イテレーションは `blood build --release -o /tmp/screamshot-bin` + `scripts/ui-smoke.sh`。**アプリバンドルは必要なときだけ:**
  `scripts/build-app.sh`（または `scripts/install-app.sh`）は Info.plist / アイコン / URL / バンドル版 TCC を確認するときだけ（`.app` キャプチャは Screen Recording 許可が必要）。
- **常駐起動 / ランチャー:** GUI は起動時にウィンドウを表示しない（`resident hidden=1`）。Dock クリック / `open -a` / `screamshot://show` は action 210（`.Reopen`）→ 720×560 のランチャー（最近の撮影 + ショートカット）を表示。赤ボタン / `⌘W` は `SgWindowDelegate` が横取りして action 211（`.HideToLauncher`）→ 履歴同期してランチャーへ隠す（終了は `⌘Q` / アプリメニュー）。起動時ランチャーは `general.show_splash`（既定 false）。ランチャーの最近の撮影は現在セッションの `s.history` 最新 5 件のみ（再起動をまたぐ永続化は未対応）。`ui-smoke` は起動後にグローバルホットキー `⌘⇧⌥3` を送って起こす。ランチャーでは `1`〜`5` キーで最近の撮影を復元（`RestoreRecentLatest`）。ウィンドウショートカット（`⌘O` / `⌘⇧L` / `⌘R` 等）はウィンドウ表示中のみ。
- `.blood/` のインクリメンタルキャッシュは消さない。`blood build --release` は warm 0.5–1.0 秒。
  `--dev` は release より速くならず、`--engine vm` も速くない。実画面スクリーンショットは読まず、
  `screamshot[gui]: capture_fullscreen ok=1 ... / save ok=1 ... / copy ok=1 ...` のログと一時ファイルで確認する
  （実画面はコミットしない）。手動の目視は hide ロジックやレイアウト変更時の最小限にする。
- 画面スリープ中はキャプチャが `capture_failed`（NSError なし）になる。`caffeinate -u -t 1` で起こしてから検証する。
- **切り抜きの穴補完:** `vision/cutout.blood` の `fill_enclosed_holes` が、背景から到達できない alpha < 128 の内部領域を補完する（既定 ON、`general.fill_cutout_holes`、Preferences → 詳細）。ネイティブ `sg_subject_cutout` は透明ピクセルの RGB を保持して返す（Blood 側で外側背景の RGB はゼロ化）。OFF のときは従来の切り抜き。`vision/cutout_tests.blood` の 2 テスト。
- **範囲選択の Space ウィンドウ選択:** `native/sanguine_ui.m` の `SgPickerView` で Space（keyCode 49、修飾キーなし）を押すと範囲 ↔ ウィンドウ選択をトグル。`windowRectUnderCursor:` で layer 0 のウィンドウをホバー選択しクリックで撮影。`sg_pick_region` の meta は 20 バイト（offset 16 に最終 mode）。`pick_rect` は `(x,y,w,h,final_mode)` を返し、Space 経由のウィンドウ撮影は `mode=1` ログ・`save_last_area` しない。影・角丸透過はなし（矩形切り抜き）。
- **エクスポート後の自動クローズ:** `.Copy` / `.Save` / `.SaveAs` / `.OptimizeSave` の成功時に `hide_to_launcher` でウィンドウを閉じる（`launcher hide=1`、ランチャーは自動表示しない）。失敗・Save As キャンセル・`after_capture_copy/save` の自動処理では閉じない。`optimize_save` は bool を返す。
- **右側インスペクタ:** `gui/panels/inspector.blood` の `inspector_overlay`（`gui/app.blood` でツールチップより下に重ねる）。選択中の注釈または現在ツールの kind に応じて、色対応なら **色プリセット9スウォッチ + `カラー…`**、`op_accepts_width` なら「太さ」2–24 px step 1、`op_accepts_opacity` なら「不透明度」0–100% step 5、`op_accepts_font` なら「サイズ」12–96 px step 2、`op_accepts_strength`（Blur/Pixelate）なら「強さ」2–48 px step 1、Text/Rect/Ellipse なら「背景 / 塗り」トグル（`.FillToggle`）を表示。`GuiMsg.SetInspectorWidth` / `.SetInspectorFontSize` / `.SetInspectorStrength` / `.SetInspectorOpacity` → 各 setter（未選択は cfg 更新、選択中は begin_undo → 更新 → refresh、テキストは `update_text_bounds`）。ログ `inspector width=...` / `font=...` / `strength=...` / `opacity=... selected=...`。高さは `258 + (sticker_bar?38:0) + (opt_bar?38:0)`、右余白 24。**左 stylebar は背景コントロール（背景 あり/なし・モード・余白・角丸・影）だけ**に整理し、線/塗り/不透明度/サイズ/色は右インスペクタへ移動。
- **キャンバス操作 / ジェスチャー:** 2本指スクロールでパン（`gesture ok=1 kind=pan`、`invert=0/1`）。向きは `general.scroll_pan_invert`（既定 false = 2026-12-28 に反転した向き、true = 従来の向き。Preferences → 一般 → スクロール、`screamshot config set`）。ピンチは native `NSEventMaskMagnify` local monitor が `blood_ui_post_event(..., EV_SCROLL, cmd)` に変換し、`wheel_event` がカーソル位置アンカーでズーム（`gesture ok=1 kind=zoom`）。`⌘`+スクロールでもズーム（ピンチアウト / 上スクロールで拡大）。Select の空ドラッグでもパン。**Pan ツールは削除**（14 ツール、`p` ショートカット削除、`tools/cursor/pan.blood` 削除、index 再採番、ui-smoke は14ツール `V R E L A T H F S B M U I C`）。Text ツールのまま既存テキストをクリック/ドラッグで選択・移動できる（`select ok=1 index=... tool=text`）。Select でのテキスト選択・移動も従来どおり。
- **スポットライト複数:** 全 Spotlight 楕円の**和集合の外側だけ**を、最大 opacity の色で1回だけ減光する（重なり部分は両方明るいまま）。全 op 描画後に `draw_spotlights_union` を1回実行（`render_doc` / `render_doc_shapes` / `annotate` CLI 共通）。`annotate/ann_tests.blood` に重なりテスト。
- **モザイク / ぼかしの強さ:** インスペクタ「強さ」2–48 px。選択中は `op.block` / `op.radius`、未選択は `annotation.pixelate_block` / `annotation.blur_radius` を更新。`GuiMsg.SetInspectorStrength`、ログ `inspector strength=... selected=...`。
- **ツールチップ:** `gui/panels/tooltip.blood` の背景を `tooltip_bg.with_alpha(0.97)`（旧 0.82）にし、枠 0.16・影 0.28 へ強化してほぼ不透明にした。`docs/ui` の古い画像は旧透明度のまま。
- **スポイト拡大鏡:** Picker 中はカーソル付近に 24×24 セル×4 px の拡大鏡（十字 + 中央セル枠）をプレビューへ描画し、status に `スポイト: #rrggbb（クリックで取得）` を表示。保存画像には入らない。`sanguine.draw_picker_loupe`。
- **右上メタ / 色 UI:** 右上は `900 × 600 · 98%` のみ（色スウォッチ・HEX を削除）。右インスペクタに色プリセットを集約し、左 stylebar の色パレットと `カラー…` は削除。`GuiMsg.SetColor` で選択中は背景色/文字色、未選択は cfg を更新。
- **UI 表示・描画の最適化（2026-12-28）:** 描画は `raster/cache.blood` の `RenderCache`（ステッカー / 背景 / 注釈フラット化 / 表示範囲プレビュー）に集約。`refresh` はドキュメント変更時、`refresh_overlay` は選択・ズーム/パン・クロップ範囲・Picker・ツール切替用で、どちらも変わった段だけを作り直す。`s.base` は必ず `set_base_image` で差し替える（`base_gen` がキャッシュキー）。保存・コピー・Pin・OCR は `ensure_flat_ready` の結果を借用する。縮小は書き出しが `image.resize`、プレビューだけ `downsample_half_fast_into`。色スウォッチは `color_preset_rgba` + `ui_color_of_rgba` + `swatch_check_color(rgba)` で毎フレームの HEX パースを廃止し、アクティブ色の小文字化は 1 回だけ。`current_color_hex` の未選択時は `tool_style` の clone をやめて cfg から直接返す。ランチャーへ隠すと画像・キャッシュ・Undo を解放する。
- **画像リサイズの Undo:** 半分 / 2倍は `image_undo_entry` → `after_canvas_change` → `push_undo_entry` で画像スナップショットを積む。2026-12-28 に GUI で 半分 → `⌘Z` → 3600×2400 復元、保存画像 3600×2400 を確認（Undo は動作。ズーム/パンは Undo 時に全体表示へ戻る）。
- **ロゴフォント / ロゴマーク:** ランチャーの `Screamshot` ロゴは Chalkduster（`gui/app.blood` で `ui.Window.font(mut sh, ui.FACE_USER, "/System/Library/Fonts/Supplemental/Chalkduster.ttf", 0u8)` を起動時に登録し、`GuiState.logo_face = ui.FACE_USER`）。`gui/panels/launcher.blood` は `FACE_USER` のとき 30pt、失敗時はシステム 22pt。上部マークは Blood の `sanguine.app_icon_png()`（`core/app_icon.blood`: 実行ファイルの `Contents/Resources/icon-1024.png` → 開発時 `assets/icon-1024.png` を `std.sys.Fs.read` で読む）→ `load_launcher_logo` → `ui.Window.upload_image` で `GuiState.logo_image` に保持し、76×76 で表示（失敗時は `camera.viewfinder`）。`scripts/build-app.sh` が `icon-1024.png` を同梱。ログ `logo_font ok=...` / `launcher_logo ok=...`。`docs/ui/launcher.jpg` で確認。
- **撮影音:** Blood の `sanguine.play_screenshot_sound()`（`core/mac.blood` から直接 `NSSound.soundNamed:` を呼び、Tink → フォールバック Glass）を呼ぶ。`gui/flows/capture.blood` の `play_capture_sound` を各 GUI 撮影成功パス（fullscreen/selection/repeat/add/scroll）から呼び、`general.screenshot_sound`（既定 true、Preferences → 一般「サウンド」）で ON/OFF。ログは `sound ok=1 rc=0` / `sound skipped=1`。CLI `capture` は無音。Preferences の一般タブは gap 3 で 700×680 に収める（スクロール設定の行を追加したため 6→3 に詰めた）。
- **画像最適化:** `gui/flows/optimize.blood` の 6 プリセット（原寸PNG / 高画質 / Web/SNS / 軽量 / 最小 / 透過WebP）。`render_full` → 長辺上限で `image.resize` → `sanguine.encode_image`。`opt_*` 状態は `refresh` で `opt_measured=false` にし、保存時に再エンコード。透過画像は既定で `透過WebP`、JPEG は `透過なし` 表示。保存先は `save.dir`/`save.template` に `-<slug>.<ext>`。`save.retina_1x` は適用しない。`gui/tests/optimize_tests.blood` 2 テスト。
- **テキスト背景:** テキストは `fill` を背景色として持つ（空 = 透明、`color` は文字色）。GUI 新規テキストは既定ラベル（`fill = cfg.annotation.color`、`color = "#ffffff"`、`GuiState.text_label` 既定 true）。選択色はラベル時は背景色、透明時は文字色。`toggle_fill`（`.FillToggle` / インスペクタ「背景」/ `塗り`）で切替・Undo 可（ログ `text_bg on=1|0 selected=...`）。パディングは `TEXT_BG_PAD_X=12` / `TEXT_BG_PAD_Y=8` / 半径 10、`update_text_bounds` と `draw_selection_overlay` の空ラベルプレビューを連動。CLI は `fill` 指定時のみ背景、既定は透明。`docs/ui/text-label.jpg`。
- **色:** `sanguine.parse_color` は `pkg/color.parse_hex` のラッパー（`#rgb` / `#rgba` / `#rrggbb` / `#rrggbbaa`）。`gui/editor/widgets.blood` のスウォッチチェック色は `color.Rgb.relative_luminance` > 0.4 で判定（ハードコード色リストなし）。
- **カラーピッカー:** 注釈/ステッカーの `カラー…` はネイティブ `NSColorPanel`（`native/sanguine_ui.m` の `sg_color_panel_open(rgba)` / `sg_take_picked_color`、action 220 → `.ColorPicked`）。HEX 解析は Blood の `parse_color` で行い、native は RGBA だけ受け取る。`GuiState.color_pick_target`（0=注釈、1=ステッカー）で適用先を保持。`gui/canvas/input.blood` の `open_color_picker` / `apply_picked_color`。HEX は不透明 sRGB 6 桁。TCC 不要。
- **native / Blood 境界（2026-12-28）:** bloodcast 流に、OS の薄い呼び出しは Blood から直接 FFI できるものは Blood へ寄せた。`core/platform.blood` に残る native 境界（`SanguineOs`: ScreenCaptureKit / AppKit ウインドウ・メニュー・パネル・ピッカー / Carbon ホットキー / CoreText / Vision / CGEvent スクロール / worker 起動）を集約し、`core/mac.blood` が **直接 ObjC FFI**（`@objc_class` / `@objc`）でクリップボード（PNG 書き込み・PNG/TIFF 読み込み・テキスト）、撮影音（`NSSound`）、ファイルパネル（`NSOpenPanel` / `NSSavePanel`）、`remove_file`（`unlink`）を担当、`core/app_icon.blood` がアプリアイコン読み込みを Blood だけで担当、カラーパネルの HEX 解析も Blood へ移動。`package.blood` の `ffi.symbols` に必要な ObjC クラス・セレクタ・`memcpy`・`objc_autoreleasePool*` を追加。`Mac` サービスは `main.blood` の `provide` と GUI の `needs` に伝播。native に残すのは AppKit のビュー/コールバック状態（メニュー・ピッカー・ピン・delegate）、ScreenCaptureKit、Vision、CoreText、CGEvent スクロール、NSColorPanel、Carbon ホットキー、worker 起動（34 個の `sg_*` 入口・2805 行。常駐キャプチャ daemon / 共有メモリ IPC / 直接 RGBA Vision・Pin / CoreText キャッシュを含む）。
- **TCC と署名:** `scripts/build-app.sh` は `scripts/lib/setup-signing.sh` がログインキーチェーンに作る自己署名 identity「Screamshot Local Signing」で署名する（Apple の trust 不要、`codesign` 用の安定 anchor）。designated requirement は `identifier "dev.screamshot.app" and certificate leaf = H"4725c0e961bf057396a521203a741608c813B3E6"` で固定され、**再ビルドしても TCC は維持される**（2026-12-28 実測: 初回再許可→再ビルド→再許可なしで撮影成功）。identity が無い/使えない場合は ad-hoc にフォールバックし `build-app.sh` が警告する（その場合のみ再ビルドで TCC リセット）。新マシンでは `scripts/lib/setup-signing.sh` を 1 回実行→初回だけ画面収録を許可→以後は再許可不要。秘密鍵はログインキーチェーンのみに置きリポジトリへ入れない（配布用署名ではない）。`.app` の再ビルドは必要なときだけまとめて行う。lint / テストだけの変更では再インストールしない。
- **設定キー:** 40 キー（`general.show_splash` / `general.fill_cutout_holes` / `general.screenshot_sound` / `general.scroll_pan_invert` を追加）。キーを増やすときは `settings/core.blood`・`values.blood`・`io.blood`・`cli/config_cmd.blood`・`cli/cli.blood` のヘルプ・`scripts/smoke.sh` の件数・`settings/tests.blood`・Preferences・`docs/config-and-url.md` を同時に更新する。

## pstack / ルール（no-comments / correct）

- pstack スキルを `.agents/skills/` に導入済み（`no-comments` / `correct` / `tdd` / `how` / `why` / `principle-*`）。
  該当作業では該当する `.agents/skills/<name>/SKILL.md` を読む。`no-comments` はコメントを削るのではなく、
  制約を型・テスト・レジストリ・lint・ルールへ移す（`correct` / `principle-encode-lessons-in-structure`）。
- **コメント規約（`python3 scripts/check_rules.py` で強制）:**
  - コードコメントは **公開 API の doc コメント（`///`）のみ**。Blood は `pub` の item / field / variant に付く `///` だけ、
    Objective-C は `///` のみ。Shell / Python はコメントなし（shebang と Python docstring は可）、Swift もコメントなし。
  - ナレーション・バナー（`// ----`）・TODO/FIXME/IMPORTANT・`do not remove`・「とりあえず」は禁止。
    テスト内の説明コメントも禁止（テスト名と assert で表す）。
  - プラットフォーム / 依存ライブラリの非自明な制約はコメントではなく `docs/dev-workflow.md` の
    「プラットフォーム制約」節や `docs/measurements/` に書く。再発する間違いは `python3 scripts/check_rules.py` の検査・テスト・
    `tools/registry_tests.blood` のような不変条件テストへ移す。
  - アイコンは `assets/AppIcon.icns` + `CFBundleIconFile=AppIcon` + `build-app.sh` の同梱を `python3 scripts/check_rules.py` が検査する。Info.plist の `CFBundleDisplayName` / `CFBundleName` / `CFBundleExecutable` / `CFBundleIdentifier` / URL scheme が `Screamshot` / `screamshot` であることも検査する。
  - **旧名の残り:** ユーザーに見える名前は `Screamshot` / `screamshot`。開発用バイナリは `/tmp/screamshot-bin`（旧 `sanguine-bin` は禁止）、アプリ成果物は `dist/Screamshot.app`（旧 `dist/Sanguine.app` は禁止）。`python3 scripts/check_rules.py` が scripts/docs/Info.plist の旧名と `dist/Sanguine.app` の残存を失敗にする。TCC の画面収録一覧に旧 `sanguine-bin` が残った場合はシステム設定の「−」で削除できる（TCC DB は直接編集しない）。
  - **UI カラー:** `ui.Color.from_rgb` は `gui/editor/theme.blood` のみ。それ以外は `dark_palette()` の Palette トークンを使う（`python3 scripts/check_rules.py` が検査）。
    hex (blood branch) の `theme.blood` / `color-lint` と同様に、色を UI 各所へ直書きしない。
  - **無効状態:** 実行できないアクション（画像なしの Save/Copy/Pin/OCR/背景透明化、Undo/Redo 不可、未選択の Delete）は
    アイコンを減光し、クリックは `GuiMsg.Noop` にする（hex Shot Editor の enabled 相当）。
  - **モジュール分割・境界:** `.blood` はテスト含め **1000 行超で `python3 scripts/check_rules.py` が失敗**（800 行前後が分割目安）。**1 ディレクトリ直下のコードファイル（`.blood` / `.m` / `.swift` / `.sh` / `.py` / `.c` / `.h`）は 10 個まで**（超えたら失敗）。現在の構成: `gui/` は `state/` / `editor/` / `canvas/` / `flows/` / `panels/` / `tests/` + `app.blood`、`tools/` は `shape/` / `ink/` / `effect/` / `cursor/` + `tool.blood` / `spec.blood` / `registry_tests.blood`、`scripts/lib/` に `ui_probe.swift` / `mutator_blood.py` / `setup-signing.sh`。`core/` は `core.blood` / `platform.blood` / `mac.blood` / `app_icon.blood` / `format.blood` / `version.blood` / `worker.blood` / `scroll.blood` / `snapshot.blood` / `viewport.blood` の 10 ファイル + `core/tests/`（`encode_tests.blood` / `scroll_tests.blood`）。`check_rules.py` は 全 Blood ディレクトリの `blood map <dir> --deps --json` をトップレベルモジュールへ集約してプロジェクト内のモジュール依存を取得し、**ALLOWED_MODULE_DEPS にない新しい辺・不明なトップレベルモジュール・モジュール循環を失敗**にする（`blood` が必要。探索は `BLOOD` / PATH / `~/.blood/bin` / `~/.local/blood`）。2026-12-28 時点の DAG: `core` / `settings` / `annotate` / `vision` / `url` は依存なし、`raster -> annotate, core`、`tools -> annotate, settings`、`gui -> annotate, core, raster, settings, tools, url, vision`、`cli -> annotate, core, raster, settings, vision`、`bench -> annotate, core, raster`。ツール既定値は `ToolStyle { ann, text_label }`（`tools/spec.blood`）を受け取り、`GuiState` を tools へ漏らさない。旧 `tools/toolbar.blood` は `gui/editor/toolbar.blood` へ移動。`VERSION` は `core/version.blood`、`crop_image` は `core/core.blood`、保存形式 helper は `core/format.blood`。
    ルート直下の `.blood` は `main.blood` と `package.blood` のみ。CLI は `cli/`、実行基盤・スクロールは `core/`、注釈モデルは `annotate/`、
    Vision は `vision/`、URL は `url/`、GUI は `gui/`、設定は `settings/`、ラスタは `raster/`、ツールは `tools/` に機能別ファイルで置く。
    `gui/app.blood` は起動・`draw`・`run` のみ。一覧は `docs/dev-workflow.md`「モジュール分割（cli / core / annotate / vision / url / gui / raster / settings）」。
- **完了条件:** `python3 scripts/check_rules.py` と `scripts/verify.sh`（check + lint + rules + test + smoke + bench）を通す。`scripts/verify.sh --fast` は bench 抜き。

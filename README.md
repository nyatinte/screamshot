# Sanguine

**Blood で書く、macOS スクリーンショット & アノテーションツール。**
[Shottr](https://shottr.cc/) の体験をリスペクトしつつ、[Blood](https://github.com/anomalyco/blood) でフルスクラッチに再実装して、
パフォーマンスとカスタマイズ性を突き詰めるためのプロジェクト。

- **名前の由来:** **Sanguine（サンギン）** は「血の色の／血色のよい／楽観的な」という意味の英語で、
  赤チョーク（sanguine）で絵を描くこと・その画材も指す。Blood で書く赤入れ（アノテーション）ツールにふさわしい、
  「血」と「描画」を重ねた名前。
- **旧仮称:** Bloodshot（Blood + shot）。2026-12-26、Kit Langton 氏の **BLOODSHOT — a code-first film studio
  written in Blood**（`anomalyco/bloodshot`）や、同名の Linux 向けスクリーンショットツール（Blood 製）が既に存在したため
  Sanguine に改名した。
- **パッケージ名 / 実行ファイル:** `sanguine`
- **バージョン:** 0.1.0（2026-12-26: **M1 キャプチャ縦通し実装・計測済み**）

## なぜ作るか

Shottr は 2MB 級の配布サイズで 17ms で画面を掴み、~165ms で見せる、非常に良くできたネイティブアプリ。
その体験の「速さ」と「道具としての気持ちよさ」を保ちながら、次の 2 点で超える。

1. **パフォーマンス** — ホットパス（キャプチャ → 注釈ラスタライズ → PNG/JPEG エンコード → 保存/コピー）を
   Blood のゼロ RC・SIMD・並列処理で自前実装し、ベンチマークで毎回測る。OS 側の固定費（ScreenCaptureKit / Vision）は
   薄い FFI で叩き、それ以外の層を最適化する。
2. **カスタマイズ性** — 設定ファイル、ホットキー、テンプレート、注釈プリセット、パイプラインの挙動を
   ユーザーがコード（Blood）として読み書き・差し替えできる。ビルドし直せば自分仕様の Shottr になる。

## いまの状態（2026-12-26）

- [x] プロジェクト命名・リポジトリ作成（Blood package `sanguine`、依存: `image` + `ui`）
- [x] **機能探索:** Shottr の機能インベントリ + UI スクリーンショットからのツールバー／設定観察 → [`docs/features.md`](docs/features.md)
- [x] **初期計測:** Shottr.app / macOS `screencapture` / Blood image pipeline → [`docs/measurements/2026-12-26.md`](docs/measurements/2026-12-26.md)
- [x] 再現可能なベンチ: `bench/image_bench.blood` + `bench/run.sh` + `bench/capture_probe.py`
- [x] 名称衝突の回避: Bloodshot → **Sanguine** に改名（リポジトリ・Pi Roam プロジェクト・パッケージ）
- [x] **M1: キャプチャ縦通し（2026-12-26 完了）**
  - フルスクリーン取得（ScreenCaptureKit、メインディスプレイ 3420×2214 px）→ `pkg/ui` ウィンドウに画像表示
  - GUI: ボタン / `⌘R` でキャプチャ、`⌘S` で PNG を `~/Pictures/Sanguine/sanguine-<unix_ms>.png` に保存、`⌘C` で PNG をクリップボードへ
  - CLI: `sanguine capture --fullscreen --out <path> [--format png|jpeg|webp] [--quality 1-100] [--json]`
    （PNG 既定、JPEG は 4:2:0・品質既定 90、WebP は lossless。stdout は JSON 1 個、終了コード 0/1/2/3）
  - 共有コア: `core.blood` の `capture_fullscreen` / `encode_rgba` / `copy_png_to_clipboard` を CLI と GUI が共有
  - OS 境界: [`native/sanguine_mac.m`](native/sanguine_mac.m) に画面取得と NSPasteboard だけを隔離
  - 計測・スパイク・制約: [`docs/m1-notes.md`](docs/m1-notes.md) / CLI 契約: [`docs/cli-and-agent.md`](docs/cli-and-agent.md)
- [ ] M2: 注釈コア（矩形・楕円・矢印・テキスト・ハイライト・フリーハンド・ぼかし・モザイク・スポットライト・ルーラ・カラーピッカー。Undo/Redo）

> **M1 の既知制約（重要）:** macOS 27 では、一度キャプチャしたプロセスが終了するまで、同じ実行ファイルパスの
> 別プロセスは ScreenCaptureKit でキャプチャできない。そのため **GUI を起動したまま同じ `sanguine` で CLI を実行すると
> `capture_failed` になる**。CLI は GUI を終了してから実行する。詳細は [`docs/m1-notes.md`](docs/m1-notes.md#15-スパイクで見つかった-macos-の制約重要)。

## クイックスタート

```sh
cd ~/Developer/sanguine
export PATH="$HOME/.local/blood:$HOME/.blood/bin:$PATH"

blood check
blood test
blood bench --samples 5           # image pipeline 12 ベンチ（既存 8 + M1 追加 4）

blood build --release -o /tmp/sanguine-bin
./sanguine-bin --help
./sanguine-bin capture --help
./sanguine-bin capture --fullscreen --out /tmp/shot.png --json
./sanguine-bin capture --fullscreen --out /tmp/shot.jpg --format jpeg --quality 80 --json
./sanguine-bin capture --fullscreen --out /tmp/shot.webp --format webp --json

./sanguine-bin                    # GUI を起動（または blood run）
# ウィンドウ内: Capture Fullscreen / Save PNG / Copy PNG、または ⌘R / ⌘S / ⌘C

SAMPLES=5 ./bench/run.sh 2026-12-26.m1   # M1 のベンチ JSON を保存（既存を残すなら別名を付ける）
python3 bench/capture_probe.py           # macOS screencapture の再実測（TCC 必要）
```

必要なもの: **macOS 15.2+ arm64**（検証は macOS 27.0.1 / Apple M5。15.0/15.1 向けの旧 API フォールバックは
未検証）、Xcode Command Line Tools、Blood 0.0.22、Screen Recording 権限（TCC）。
`blood` が見つからない場合は `export PATH="$HOME/.local/blood:$HOME/.blood/bin:$PATH"`。
`magick`（ImageMagick）は検証用。

## リポジトリ構成

```
sanguine/
├── package.blood          # 依存: image, ui（allow_ffi + callback）、ffi.macos: native/sanguine_mac.m
├── package.lock
├── main.blood             # エントリ（capture → CLI、引数なし → GUI）+ test
├── core.blood             # 共有キャプチャ / PPM ブリッジ / エンコード / クリップボード
├── cli.blood              # 引数解析・ヘルプ・JSON・終了コード（純粋テスト 8 件を含む）
├── gui.blood              # M1 最小エディタウィンドウ
├── native/
│   └── sanguine_mac.m     # 薄い ObjC ヘルパ（ScreenCaptureKit / NSPasteboard）
├── bench/
│   ├── image_bench.blood  # blood bench が拾う bench_*（3420×2214 / 1600×1200 + M1 追加 4）
│   ├── run.sh             # bench を日付付き JSON で保存
│   ├── capture_probe.py   # screencapture のレイテンシ実測
│   └── results/           # 計測結果（JSON）。実画面画像は置かない
├── docs/
│   ├── features.md        # 機能探索: Shottr 機能インベントリと Sanguine 実装メモ
│   ├── cli-and-agent.md   # CLI・エージェント連携の設計契約（--json / 終了コード / 出力形式）
│   ├── m1-notes.md        # M1 のスパイク結論・実装・計測・比較・制約
│   ├── measurements/
│   │   └── 2026-12-26.md  # 初期計測レポート
│   └── prompts/
│       ├── m1-kickoff.md    # M1 をエージェントに渡す最初のワンショットプロンプト
│       └── v1-completion.md # M2〜M6 を一気通貫で v1.0 完成版まで仕上げるプロンプト
├── AGENTS.md              # エージェント向け作業ルール
└── README.md
```

## 設計の柱（たたき台）

- **OS に近い部分だけ FFI、それ以外は全部 Blood。** 画面キャプチャ（ScreenCaptureKit）とクリップボード（NSPasteboard）は
  [`native/sanguine_mac.m`](native/sanguine_mac.m)、ウィンドウは `pkg/ui` に閉じ込める。画像処理・注釈・合成・設定・
  テンプレートは Blood パッケージとして書く。
- **エージェント第一級。** CLI を最初から第一級の操作面にする。非対話・`--json` で機械可読・安定した終了コード・
  stdout はデータ / stderr はログ。GUI と同じコアを共有し、将来の URL スキーム / Shortcuts も同じアクション表に載せる。
  契約は [`docs/cli-and-agent.md`](docs/cli-and-agent.md)。
- **非破壊レイヤー。** 注釈はベクタのモデルとして保持し、表示・書き出し時にラスタライズする。Rasterize（Merge）は明示操作。
- **測ってから速くする。** 新しいパイプライン段階には `bench_*` を足し、`blood bench --save/--compare` で前後比較する。
  M1 では生 RGBA → PPM → `pkg/image` encode の段階を追加し、`bench_rgba_to_ppm_screen` と
  `bench_encode_rgba_{png,jpeg,webp}_screen` を足した。
- **設定はコード。** 既定値は Blood の定数・構造体で持ち、ユーザー設定ファイル（TOML など）で上書き。
  最終的にはパイプラインのフックをユーザーが Blood で書ける余地を残す。
- **日本語ドキュメント、英語コード。** 識別子・コミットメッセージは英語、設計メモは日本語。

## 次の一手

1. **M2 注釈コア:** ベクタの注釈モデルとラスタライザ（矩形・楕円・矢印・テキスト・ハイライト・フリーハンド・ぼかし・
   モザイク・スポットライト・ルーラ・カラーピッカー、Undo/Redo）。各注釈のラスタライズをベンチ化する。
2. **M1 の最適化・残課題**（[`docs/m1-notes.md`](docs/m1-notes.md) §6）:
   - `pkg/image` に生 RGBA コンストラクタを追加して PPM ブリッジ（約 21 ms）を削除
   - 取得バッファの再利用・ゼロ埋め回避・RGBA 変換の直行化（Shottr の 17 ms に近づける）
   - 同一実行ファイルパスの ScreenCaptureKit 排他を、キャプチャワーカー分離または直列化で解消
   - present / scanout を含む表示時間の計測フック
   - macOS 15.0/15.1 フォールバック、マルチディスプレイ、HDR/P3 の検証
3. **M3 出力・UX:** クリップボード、Save As、テンプレート、サムネイル、ピン、ホットキー、メニューバー、URL スキーム、macOS Shortcuts。

詳細な機能一覧・フェーズ分けは [`docs/features.md`](docs/features.md)、CLI・エージェント契約は
[`docs/cli-and-agent.md`](docs/cli-and-agent.md)、M1 の計測とスパイクは
[`docs/m1-notes.md`](docs/m1-notes.md)、初期計測の生データと解釈は
[`docs/measurements/2026-12-26.md`](docs/measurements/2026-12-26.md) を参照。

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
- **バージョン:** 0.1.0（2026-12-26 時点はスキャフォールド + 初期計測済み。キャプチャ本体はこれから）

## なぜ作るか

Shottr は 2MB 級の配布サイズで 17ms で画面を掴み、~165ms で見せる、非常に良くできたネイティブアプリ。
その体験の「速さ」と「道具としての気持ちよさ」を保ちながら、次の 2 点で超える。

1. **パフォーマンス** — ホットパス（キャプチャ → 注釈ラスタライズ → PNG/JPEG エンコード → 保存/コピー）を
   Blood のゼロ RC・SIMD・並列処理で自前実装し、ベンチマークで毎回測る。OS 側の固定費（ScreenCaptureKit / Vision）は
   薄い FFI で叩き、それ以外の層を最適化する。
2. **カスタマイズ性** — 設定ファイル、ホットキー、テンプレート、注釈プリセット、パイプラインの挙動を
   ユーザーがコード（Blood）として読み書き・差し替えできる。ビルドし直せば自分仕様の Shottr になる。

## いまの状態（2026-12-26）

- [x] プロジェクト命名・リポジトリ作成（Blood package `sanguine`、依存: `image`）
- [x] **機能探索:** Shottr の機能インベントリ + UI スクリーンショットからのツールバー／設定観察 → [`docs/features.md`](docs/features.md)
- [x] **初期計測:** Shottr.app / macOS `screencapture` / Blood image pipeline → [`docs/measurements/2026-12-26.md`](docs/measurements/2026-12-26.md)
- [x] 再現可能なベンチ: `bench/image_bench.blood` + `bench/run.sh` + `bench/capture_probe.py`
- [x] 名称衝突の回避: Bloodshot → **Sanguine** に改名（リポジトリ・Pi Roam プロジェクト・パッケージ）
- [ ] M1: フルスクリーンキャプチャ → エディタ表示 → PNG 保存/コピーの縦通し。CLI `capture --fullscreen --out ... --format png|jpeg|webp --json`（これから）
  - 仕様: [`docs/cli-and-agent.md`](docs/cli-and-agent.md) / 最初の依頼: [`docs/prompts/m1-kickoff.md`](docs/prompts/m1-kickoff.md)

## クイックスタート

```sh
cd ~/Developer/sanguine
blood check
blood test
blood run                         # → "sanguine 0.1.0 — a screenshot tool written in Blood"
blood bench --samples 5           # image pipeline baseline（約 6 秒）
./bench/run.sh 2026-12-26         # 日付付き JSON を bench/results/ に保存
python3 bench/capture_probe.py    # macOS screencapture の実測（Screen Recording 権限が必要）
```

必要なもの: macOS 15+ arm64（このマシンは macOS 27.0.1 / Apple M5）、Blood 0.0.22。
`blood` が見つからない場合は `export PATH="$HOME/.local/blood:$HOME/.blood/bin:$PATH"`。

## リポジトリ構成

```
sanguine/
├── package.blood          # Package { name: "sanguine", entry: "sanguine.main", deps: [image] }
├── package.lock
├── main.blood             # エントリ（いまは banner のみ）+ test
├── bench/
│   ├── image_bench.blood  # blood bench が拾う bench_* 関数（3420x2214 / 1600x1200）
│   ├── run.sh             # bench を日付付き JSON で保存
│   ├── capture_probe.py   # screencapture のレイテンシ実測
│   └── results/           # 計測結果（JSON）
├── docs/
│   ├── features.md        # 機能探索: Shottr 機能インベントリと Sanguine 実装メモ
│   ├── cli-and-agent.md   # CLI・エージェント連携の設計契約（--json / 終了コード / 出力形式）
│   ├── prompts/
│   │   └── m1-kickoff.md  # M1 をエージェントに渡す最初のワンショットプロンプト（完了条件付き）
│   └── measurements/
│       └── 2026-12-26.md  # 初期計測レポート
├── AGENTS.md              # エージェント向け作業ルール
└── README.md
```

## 設計の柱（たたき台）

- **OS に近い部分だけ FFI、それ以外は全部 Blood。** 画面キャプチャ（ScreenCaptureKit）、OCR/QR（Vision）、
  グローバルホットキー、クリップボード、メニューバー常駐は Objective-C ブリッジ経由。画像処理・注釈・合成・設定・
  テンプレートは Blood パッケージとして書く。
- **エージェント第一級。** CLI を最初から第一級の操作面にする。非対話・`--json` で機械可読・安定した終了コード・
  stdout はデータ / stderr はログ。GUI と同じコアを共有し、将来の URL スキーム / Shortcuts も同じアクション表に載せる。
  契約は [`docs/cli-and-agent.md`](docs/cli-and-agent.md)。
- **非破壊レイヤー。** 注釈はベクタのモデルとして保持し、表示・書き出し時にラスタライズする。Rasterize（Merge）は明示操作。
- **測ってから速くする。** 新しいパイプライン段階には `bench_*` を足し、`blood bench --save/--compare` で前後比較する。
- **設定はコード。** 既定値は Blood の定数・構造体で持ち、ユーザー設定ファイル（TOML など）で上書き。
  最終的にはパイプラインのフックをユーザーが Blood で書ける余地を残す。
- **日本語ドキュメント、英語コード。** 識別子・コミットメッセージは英語、設計メモは日本語。

## 次の一手

1. **M1（縦通し）:** `pkg/objc` で ScreenCaptureKit を呼ぶ最小キャプチャ + `pkg/ui` のウィンドウ + PNG/JPEG/WebP 書き出し +
   クリップボード。CLI `capture --fullscreen --out ... --format png|jpeg|webp --json` を同じコアで実装。
   この時点で「capture → show」の実測を追加し、Shottr の 17ms / ~165ms と比べる。
2. `pkg/ui` / `pkg/objc` のできること・できないことを小さなスパイクで確認（全画面オーバーレイ、マルチディスプレイ、常時最前面ピン）。
3. 注釈モデルとラスタライザの設計（[`docs/features.md`](docs/features.md) の M2）。

詳細な機能一覧・フェーズ分けは [`docs/features.md`](docs/features.md)、CLI・エージェント契約は
[`docs/cli-and-agent.md`](docs/cli-and-agent.md)、計測の生データと解釈は
[`docs/measurements/2026-12-26.md`](docs/measurements/2026-12-26.md) を参照。

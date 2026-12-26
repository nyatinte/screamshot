This is a Blood package (`package.blood` + `.blood` files).
Run `blood guide` for syntax/laws, `blood guide std` for typed stdlib signatures, and `blood guide list` for all topics.
Run `blood check` and `blood test` after edits (both auto-sync disk).

# Bloodshot (project rules)

Blood で書く macOS スクリーンショット & アノテーションツール。`https://shottr.cc/` の体験を Blood で再実装し、
性能とカスタマイズ性で超えるのが目標。まず `README.md`、`docs/features.md`、`docs/measurements/` を読むこと。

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

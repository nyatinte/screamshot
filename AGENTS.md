# Screamshot

Blood で書いた macOS のスクリーンショット＆注釈アプリ。`https://shottr.cc/` の体験を、速さとカスタマイズ性で超えるのが目標。

- 使い方は `README.md`、CLI・設定・URL の仕様は `docs/reference.md`、リリースは `docs/releasing.md` にある。
- Blood の文法は `blood guide`、標準ライブラリは `blood guide std` で調べる。
- 変更の理由と過去の調査は `git log` と `git log -S <語>` で探す。

## コメントと文書

コードにコメントを書かない。`///` も書かない。意図は名前、型、名前付き定数、テスト名と assert で表す。守らせたい決まりは `check-rules` に足す。macOS や Blood の都合でコードから読み取れないことは、下の「macOS と Blood の制約」に1行で書く。

文書は最小限にする。コード、テスト、`--help` から分かることは書かない。

- 調査の記録、計測結果、検証のログ、提案書、作業の経緯をリポジトリに置かない。残す価値がある理由と数値はコミットメッセージに書く。
- `docs/` に置くのは、利用者向けの仕様（`reference.md`）、リリース手順、クレジットだけ。画像は `assets/` に置く（README 用は WebP にして `assets/readme/` に置く）。
- 仕様を変えたら、同じコミットで `docs/reference.md` を直す。日付や「以前は」を付けて書き足さず、今の仕様に書き換える。
- このファイルに足すのは、コードを読んでも分からず、知らないと間違える決まりだけ。型、テスト、`check-rules` で守れるものはそちらに入れる。

## 進め方

| 場面 | コマンド |
|---|---|
| 編集中 | `blood check <file>`、`blood test -k <pattern>` |
| CLI・設定・注釈を変えた | 下の2つをビルドして `/tmp/screamshot-dev-bin smoke --bin /tmp/screamshot-bin` |
| GUI を変えた | 同じバイナリで `/tmp/screamshot-dev-bin ui-smoke --bin /tmp/screamshot-bin` |
| 性能に関わる変更 | `blood bench -k <pattern> --samples 5` を変更の前後で比べる |
| コミット前 | `scripts/verify.sh`（`--fast` でベンチを省く） |

```sh
blood build --release -o /tmp/screamshot-bin
blood build --release -o /tmp/screamshot-dev-bin devtool_main.blood
```

- `ui-smoke` は画面収録とアクセシビリティの許可が要る。前面を取り合うので、ほかの dev 版や別の `ui-smoke` と同時に動かさない。`/Applications` の本番アプリは起動したままでよい。
- 画面が眠っていると撮影は `capture_failed` になる。`caffeinate -u -t 1` で起こす。
- GUI の結果は `screamshot[gui]: …` のログと保存されたファイルで確かめる。撮影できなかったときは、できなかったと報告する。
- `blood lint` は warning も advice も0件を保つ。
- `.blood/` のキャッシュは消さない。

## 決まり

- 文書は日本語、識別子とコミットメッセージは英語で書く。
- 実際の画面を写した画像をコミットしない。ベンチとテストには合成画像を使う。
- 名前は `Screamshot` / `screamshot` にそろえる。`native/` の C 関数の接頭辞は `scream_`。
- 公開（push、リリース、`/Applications` への導入）は、指示があったときだけ行う。
- 該当する作業では `.agents/skills/<name>/SKILL.md` を読む。

`screamshot-dev check-rules` は、コメント、`docs/` に置くファイル、モジュールの依存（`platform` 契約と `platform/macos`・`platform/windows` の 2 階層を含む）、OS 境界、`ACTION_*` 定義の Blood↔C 同期、ファイルの大きさ、UI の色、アイコン（`.icns` / `.ico`）と plist を検査する。

## 設計

- OS に触るコードは `platform/` だけに置く。GUI と CLI は `Desktop`、`Capture`、`CaptureSession`、`AppShell`、`TextRaster`、`ScreamshotVision` のサービスだけを使う。macOS は Blood から直接呼べる API を `platform/macos/objc.blood`、コールバックや状態を持つものを `native/*.m` に書き、Windows は `platform/windows/win_sys.blood` と `native/screamshot_win_*.c` に書く。
- 注釈はベクタのまま持ち、書き出すときに描く。元の画像は `set_base_image` で差し替える。直接代入すると `RenderCache` が古い画像を使い続ける。
- 編集操作の Undo は `commit_ops(before, group)` で積む。切り抜き・回転・リサイズ・透明化は `image_undo_entry`、テキスト編集は `end_edit`、操作のリセットは `reset_interaction` を使う。何も変わらない操作では積まない。
- 透過のある画像を JPEG で保存しない。その画像だけ PNG で保存し、設定の `save.format` は変えない。
- CLI は設定ファイルを読まない。同じリクエストには同じ結果を返す。
- 画面を見れば分かる結果や使い方を UI に書かない。`s.status` には、失敗の理由や保存先のように画面では分からないことだけを出す。
- 設定キーを足すときは `settings/` の `core`・`values`・`io` とテスト、設定画面、`docs/reference.md` をそろえる。

## macOS と Blood の制約

- 同じ実行パスのプロセスは、片方が撮影すると、その終了までもう片方が撮影できない。このため GUI は、実行パスごとに別名でコピーしたワーカー（`/tmp/screamshot-capture-worker-<uid>-<hash>`）に撮影させる。
- ScreenCaptureKit の `excludingApplications` は黒い画像を返し、`excludingWindows` は失敗やクラッシュを起こす。自分のウインドウを写さないときは `[NSApp hide:]` で隠す。
- `[NSApp unhide:]` を UI のイベント処理から同期で呼ぶと戻ってこない。
- 撮影前とピッカーの表示中にメインウインドウを出したりアプリを前面にしたりすると、macOS が別のデスクトップへ切り替わる。
- `desktopImageURLForScreen:` は、もうないファイルや表示中と違う壁紙を返すことがある。壁紙は壁紙ウインドウを撮影して取り、このパスは撮れなかったときだけ使う。
- `CGDisplayPixelsWide()` は Retina で論理サイズを返す。ピクセル数はディスプレイモードから取る。
- `pkg/ui` の `set_logical_size` は `EV_RESIZE` を送らないので、Blood 側で送る。
- 画面収録の許可は署名に紐づく。`scripts/lib/setup-signing.sh` で作る「Screamshot Local Signing」で署名すると、再ビルドしても許可が残る。ad-hoc 署名では毎回消える。
- `/Applications/Screamshot.app` だけが本番の設定と履歴を使う。それ以外の場所から動かすと dev になる。`SCREAMSHOT_PROFILE` で切り替えられる。
- Blood の版は `package.blood` の `toolchain` で固定している。`ignoring ".blood" for the workspace store` の警告は無害。

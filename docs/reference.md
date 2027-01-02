# リファレンス

## CLI

```text
screamshot --request <file|->    JSON を1つ渡すと、JSON が1つ返る
screamshot --help                入力の全項目、エラーコード、例
```

1回の呼び出しで行う加工は1つです。続けて加工するときは、前の `output.path` を次の `source.path` に渡します。CLI は設定ファイルを読みません。

PNG には撮影した画面の倍率を書き込みます（Retina なら 144 dpi）。入力の PNG に倍率があれば引き継ぎます。JPEG と WebP には書き込みません。

### 注釈（`op.kind: "annotate"`）

```json
{"source":{"kind":"file","path":"/tmp/in.png"},
 "op":{"kind":"annotate","ops":[{"op":"arrow","x1":40,"y1":40,"x2":200,"y2":120}]},
 "output":{"path":"/tmp/out.png"}}
```

座標は画像のピクセルです。色は `#rgb`、`#rgba`、`#rrggbb`、`#rrggbbaa` で書きます。`ops` は512個までです。

| `op` | 必須 | 省略できる項目（既定値） |
|---|---|---|
| `rect` `ellipse` | `x y w h` | `color`（`#ff3b30`）`fill`（なし）`width`（4）`opacity`（1） |
| `line` `arrow` | `x1 y1 x2 y2` | `color`（`#ff3b30`）`width`（4）`opacity`（1） |
| `ruler` | `x1 y1 x2 y2` | `line` と同じ項目と `size`（32） |
| `freehand` | `points`（`[[x,y],…]`、2点以上） | `color`（`#ff3b30`）`width`（4）`opacity`（1） |
| `text` | `x y text` | `color`（`#ff3b30`）`fill`（なし）`size`（40）`opacity`（1） |
| `highlight` | `x y w h` | `color`（`#ffeb3b`）`opacity`（0.4） |
| `spotlight` | `x y w h` | `color`（`#000000`）`opacity`（0.55） |
| `blur` | `x y w h` | `radius`（12） |
| `pixelate` | `x y w h` | `block`（12） |
| `magnifier` | `x y w h` | `zoom`（2）`src_x` `src_y`（`x` `y`）`color`（`#ff3b30`）`width`（3）`opacity`（1） |
| `overlay` | `x y w h` | `src`（画像のパス。省くと元の画像）`opacity`（1） |

`op` には `ops` のほかに次の2つを書けます。

- `backdrop`: `enabled`（`false`）`mode`（`gradient`）`color`（`#111827`）`color2`（`#312e81`）`margin`（`24`）`radius`（`12`）`shadow`（`true`）
- `canvas`: `crop`（`[x,y,w,h]`）→ `rotate`（0 / 90 / -90 / 270）→ `resize`（`[w,h]`）の順に、注釈より先に適用します。

`width` `size` `radius` `block` の範囲は GUI と設定ファイルで同じ表を使います（width 1–100、size 4–400、blur の radius 1–100、pixelate の block 2–200）。

## エディタ

| 操作 | 内容 |
|---|---|
| `⌘V` | クリップボードの画像を貼り付けます。画像を開いていなければ、その画像を開きます |
| リサイズ中に `⇧` | 画像を選択中は、縦横比を保つ／自由に変形の設定を押している間だけ反転します。図形は `⇧` で縦横をそろえます |

貼り付けた画像は原寸で置きます。幅か高さが元の画像の半分を超えるときは、縦横比を保って縮小します。カーソルが画像の上にあればその位置、なければ表示範囲の中央に置きます。Finder でコピーした画像ファイルも貼り付けられます。

画像を選択すると、インスペクタで「縦横比を保つ」と「自由に変形」を切り替えられます。既定は「縦横比を保つ」です。縦横比が画像の元の比率と 1% を超えてずれているときは「元の比率に戻す」が表示され、中心と面積を保ったまま比率を戻します。

画像を選択すると、インスペクタで見た目を「そのまま」「白フチ」「影」「白フチと影」から選べます。白フチは画像の不透明な部分の輪郭に沿って白いフチを付け、影は下方向に薄い影を落とします。フチの太さは画像の短い辺の約 3%（4〜64 px）で自動的に決まり、「太さ」スライダでも変えられます。「背景を切り抜く」を押すと、選択中の画像を切り抜いて透明にし、被写体の位置と大きさを保ったまま残します。選んだ見た目は同じセッションで次に貼り付ける画像にも適用され、スライダでフチの太さを変えたあとはその太さを使います。

矩形・楕円・直線・矢印・テキスト・フリーハンド・拡大鏡・画像が画像の外にはみ出すと、キャンバスがその部分まで広がります。広がった側では、はみ出した要素の外側にも余白が残ります。余白の幅は、背景を付けていないときも、背景の「余白」の設定と同じです。広がった部分は背景が無ければ透明になり、保存時は PNG になります。画像を内側に戻すと、キャンバスも元の大きさに戻ります。

ハイライト・スポットライト・ぼかし・モザイク・定規・スポイトは画像への効果や計測なので、キャンバスを広げません。切り抜きで外れた注釈は、移動・リサイズ・微調整するまでキャンバスを広げません。

## 設定ファイル

macOS では `$SCREAMSHOT_CONFIG`、`$XDG_CONFIG_HOME/screamshot/config.toml`、`~/.config/screamshot/config.toml` の順に探します。Windows では `$SCREAMSHOT_CONFIG`、`%APPDATA%\screamshot\config.toml` の順に探し、dev 版は `screamshot-dev` を使います。1行に `キー = 値` を1つ書きます。`[section]` は使えません。知らないキーや範囲外の値はエラーになります。

| キー | 既定値 | 値 |
|---|---|---|
| `save.dir` | `~/Pictures/Screamshot`（Windows は `%USERPROFILE%\Pictures\Screamshot`） | 保存先 |
| `save.format` | `png` | `png` / `jpeg` / `webp` |
| `save.jpeg_quality` | `90` | 1–100 |
| `save.template` | `screamshot-{date}-{time}` | `{date}` `{time}` `{unix_ms}` が使える |
| `save.retina_1x` | `false` | 保存する画像を表示倍率に合わせた 1x のサイズにする（コピーとピンは等倍） |
| `general.after_capture.show` | `true` | 撮影後にエディタを開く |
| `general.after_capture.copy` | `false` | 撮影後にコピーする |
| `general.after_capture.save` | `false` | 撮影後に保存する |
| `general.close_after_export` | `true` | 保存かコピーのあとにエディタを閉じる |
| `general.hide_preview` | `false` | 旧設定。`true` だと撮影後にエディタを開かない |
| `general.screenshot_sound` | `true` | 撮影音を鳴らす |
| `general.show_splash` | `false` | 起動時にランチャーを開く |
| `general.launch_at_login` | `false` | ログイン時に起動する |
| `general.fill_cutout_holes` | `true` | 切り抜いた被写体の内側の穴を埋める |
| `general.delay_seconds` | `3` | 0–60。遅延撮影の秒数 |
| `general.ocr_strip_newlines` | `false` | 読み取った文字の改行を除く |
| `general.scroll_pan_invert` | `false` | スクロールでの移動方向を逆にする |
| `general.window_background` | `trim` | `trim` / `wallpaper` / `transparent` / `solid` / `gradient`。`wallpaper` は、そのウインドウがある画面に表示中の壁紙を使う |
| `general.window_background_color` | `#ffffff` | `solid` の色 |
| `general.window_background_preset` | `sunset` | `gradient` の色。`sunset` / `ocean` / `aurora` / `mint` / `peach` / `midnight` |
| `scroll.max_height` | `20000` | 100–100000 px |
| `scroll.step_px` | `200` | 1–10000 px |
| `scroll.settle_ms` | `500` | 0–10000 ms。短くするとスクロールの途中が写り、つながらないことがある |
| `scroll.overlap_min` | `24` | 0–10000 px |
| `annotation.color` | `#ff3b30` | `#rrggbb` |
| `annotation.fill` | `false` | 図形を塗る |
| `annotation.width` | `12.0` | 1–100 |
| `annotation.opacity` | `1.0` | 0–1 |
| `annotation.font_size` | `80` | 4–400 |
| `annotation.highlighter_color` | `#ffeb3b` | `#rrggbb` |
| `annotation.highlighter_opacity` | `0.4` | 0–1 |
| `annotation.spotlight_opacity` | `0.55` | 0–1 |
| `annotation.blur_radius` | `12` | 1–100 |
| `annotation.pixelate_block` | `12` | 2–200 |
| `annotation.ruler_color` | `#ff3b30` | `#rrggbb` |
| `annotation.backdrop_enabled` | `false` | 新しい画像に背景を付ける |
| `annotation.backdrop_color` | `#ffffff` | 左上の色 |
| `annotation.backdrop_color2` | `#e5e7eb` | 右下の色 |
| `annotation.backdrop_margin` | `32` | 0–500 |
| `annotation.backdrop_radius` | `16` | 0–200 |
| `annotation.backdrop_shadow` | `true` | 影を付ける |
| `hotkeys.fullscreen` | `cmd+shift+3` | `""` で無効 |
| `hotkeys.area` | `cmd+shift+4` | 同上 |
| `hotkeys.window` | `cmd+shift+5` | 同上 |
| `hotkeys.scroll` | `cmd+shift+6` | 同上 |

Windows では `cmd` は `Ctrl`、`opt` は `Alt`、`shift` は `Shift` として扱います。

エディタで選んだツールごとの色や太さは、この設定ではなく `~/Library/Application Support/Screamshot/tool-styles.json`（Windows は `%APPDATA%\Screamshot\tool-styles.json`）に保存されます。直近の履歴は同じ場所の `history`（macOS は `~/Library/Application Support/Screamshot/history`、Windows は `%APPDATA%\Screamshot\history`）に保存されます。dev 版はどちらも `Screamshot Dev` を使います。

## Windows

単体の `Screamshot.exe` として動作します。実行ファイル名に `dev` または `-bin` を含む場合だけ dev 版になり、それ以外は配置場所に関わらず本番として設定と履歴を使います。`SCREAMSHOT_PROFILE` で切り替えられます。

撮影はワーカーのコピーを使わず、同じプロセスで行います。全画面の撮影は、すべてのモニターを含む仮想画面全体を写します。アイコンはベクタで描画します。被写体の切り抜き（`cutout`）とステッカー（`sticker`）に対応します。`ocr` は `Windows.Media.Ocr` で文字を読み取ります。QR コードの検出は macOS のみです。

## URL

| URL | 動作 |
|---|---|
| `screamshot://grab/fullscreen` | 全画面を撮る |
| `screamshot://grab/area` | 範囲を撮る |
| `screamshot://grab/window` | ウインドウを撮る |
| `screamshot://grab/scrolling` | スクロールして撮る |
| `screamshot://grab/delayed` | `general.delay_seconds` 秒後に全画面を撮る |
| `screamshot://grab/delayed=N` | N 秒後（1–60）に全画面を撮る |
| `screamshot://grab/repeat` | 直前と同じ範囲を撮る |
| `screamshot://ocr` | 開いている画像の文字と QR コードをコピーする |
| `screamshot://load/clipboard` | クリップボードの画像を開く |
| `screamshot://show` | ウインドウを開く |
| `screamshot://settings` | 設定を開く |

末尾に `?then=copy,save,edit,pin` を付けると、成功したあとに並べた順で実行します。`then` があって `edit` がないときは、エディタを開きません。

Windows でも `screamshot://` に対応します。実行中のインスタンスがあれば URL を渡して終了し、なければ起動して処理します。

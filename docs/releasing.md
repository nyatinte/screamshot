# リリース手順

配布先は GitHub Releases。

1. バージョンを上げる。対象は `core/version.blood`、`package.blood`、`packaging/Info.plist`、`packaging/Info-dev.plist`、`README.md` と `README.en.md` のバッジ。`CFBundleVersion` もリリースごとに 1 増やす。
2. `scripts/release.sh` を実行する。チェックとテストを通し、`dist/release/` に DMG、ZIP、`SHA256SUMS.txt` を作る。DMG と ZIP は中身を取り出し、署名、arm64、`--version` を確かめる。
3. GUI を変えたときは `screamshot-dev ui-smoke` も通す。
4. リリースノートをリポジトリの外のファイルに書く。前の版からの変更は `git log`、書き方は公開済みのリリースを参考にする。
5. `main` に push してから `scripts/release.sh --publish <ノートのファイル>` を実行する。ノートの内容がそのままリリースページに載る。未コミットの変更がある、`origin/main` と一致しない、同じタグがある場合は止まる。

## 署名

「Screamshot Local Signing」という自己署名を使う（作成は `scripts/lib/setup-signing.sh`）。証明書が無いと、リリースは作らずに止まる。

- この証明書は、作成した Mac のログインキーチェーンにしかない。失くして作り直すと、更新した人は画面収録の許可を取り直すことになる。
- Apple の公証は受けていない。ダウンロードしたアプリの初回起動は警告で止まり、「このまま開く」での許可が要る。
- Developer ID に切り替えるには、Apple Developer Program に加入して証明書を入れ、`SCREAMSHOT_SIGN_IDENTITY` に指定する。公証には hardened runtime と `notarytool` の手順を `scripts/release.sh` に足す必要がある。

macOS 版は GitHub Actions では作らない。署名の証明書がこの Mac にしかないため、手元で実行する。

## Windows（実験的）

Windows x64 版は `.github/workflows/release-windows.yml` を使い、GitHub Actions（`windows-latest`）でビルドする。

- 検証用の成果物だけ欲しいときは `gh workflow run release-windows.yml --ref <branch>` を実行する（Release は作らず Artifact のみ作成）。
- プレリリースを公開するときは `v*-win.*` 形式のタグを push する。未署名バイナリ（`.exe` / `.zip` / `SHA256SUMS-windows.txt`）が GitHub Releases の prerelease として公開される。
- 通常の macOS リリース公開では自動実行されない。

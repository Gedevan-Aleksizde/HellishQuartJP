# Hellish Quart JP

このリポジトリでプラグイン・依存関係・配布パッケージをビルドします。
ゲーム内でYAMLの対象言語を選択した場合だけ訳文を適用します。

## ビルド

Git、uv、.NET SDK 9.0.320、Visual Studio 2022のC++ビルドツールとWindows SDK、Unity Editor 2023.2.20f1が必要です。
EXE の作成には NSIS 3.08 以降の 3.x も必要です。
このフォルダを作業ディレクトリにして実行してください。

```powershell
uv sync --locked
uv run --locked python -m unittest discover -s tests -v
# ZIP と EXE の両方を作成
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ./tools/Build-All.ps1

# ZIP と配布フォルダだけを作成
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ./tools/Build-Distribution.ps1

# 作成済みの配布フォルダから EXE を作成
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ./tools/Build-Installer.ps1
```

配布バージョンと対象言語は `build.yaml` に保存してコミットします。`VERSION.txt` は使用しません。

```yaml
version: "2026.11.28.1"
language:
  code: ja
  name: Japanese
  aliases: [日本語]
  font: Yu Mincho
```

`code` はゲームの言語コード、`name` はI2で使われる言語名、`aliases` は追加の言語名です。
`font` を空文字列にするとゲーム標準フォントを維持します。
例えばフランス語なら `code: fr`、`name: French`、`aliases: [Français]`、`font: Arial` にします。
翻訳元は `../po/<code>/<code>.po`、出力先は `dist/HellishQuart-<code>/` です。
ZIP名は `HellishQuartJP-<version>-<code>-Unity2023.2.22-win-x64.zip` です。
設定を替える場合は `-ConfigFile`、翻訳元を替える場合は `-PoFile` を指定します。
`-Version` はバージョンだけを一時的に上書きし、YAMLを変更しません。

```powershell
# YAMLの言語へ取り込む（POの省略時は ../po/<code>/<code>.po）
uv run --locked python tools/catalog.py import ../po/ja/game-strings.tsv
# 別のYAML・POを使う
uv run --locked python tools/catalog.py import game-strings.tsv translations/fr.po --config build-fr.yaml
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ./tools/Build-Distribution.ps1 -ConfigFile build-fr.yaml -PoFile translations/fr.po
```

新しい抽出TSVには `translation` と `language` 列があり、異なる言語の訳文は取り込みません。
旧TSVの `japanese` 列は日本語にだけ取り込みます。他言語では英文とIDだけを利用し、新規の訳文は空欄にします。
既存POの訳文・確認用フラグは保持します。異なる言語のPOを誤って指定するとエラーになります。
PO/MOは単数エントリに対応します。既存のPOヘッダー（複数形規則など）は保持しますが、複数形エントリの編集・実行時選択は未対応です。

`fuzzy` の訳文も収録し、POのフラグは変更しません。
依存ソースは `external/` のsubmodule、NuGet依存関係は `dependencies/locks/` で固定します。
復元処理はBepInExとDoorstopだけを対象とし、旧版のMelonLoader・XUnityのsubmoduleは使用しません。
詳細は [依存関係の復元手順](dependencies/README.md) を参照してください。

## ゲーム内テキストの再取得

I2 のデータに加え、シーン・プレハブの UI、字幕、旧 TextMesh の文字列をゲームのアセットから取得できます。
既存の PO は書き換えず、不足する項目だけを末尾に追加します。既存の訳文・コメント・フラグを保持します。
ゲームのアセットには書き込みません。抽出用ライブラリも `uv.lock` で固定しています。

```powershell
uv run --locked python tools/extract_assets.py --game 'C:/Program Files (x86)/Steam/steamapps/common/Hellish Quart' --merge-po
```

取得結果は `../po/<code>/game-assets.tsv`、読み取りエラーの一覧は隣の `game-assets.report.json` に保存します。
I2 が付いた UI に他言語のプレビュー文が保存されている場合は、その ID から英文を取得します。
I2 が付いていない文字列は、アセットに保存されている原文のまま取得します。
未使用の仮表示やクレジットも含まれるため、新規項目は表示箇所のコメントを確認してください。

実行中に組み立てられる文字列を調べる場合は、導入先の `HQJP/BepInEx/config/hellishquartjp.localization.cfg` で次を有効にします。

```ini
[Developer]
CaptureUntranslatedText = true
```

対象言語で画面を開くと、辞書にない表示文を `HQJP/Work/observed-strings.tsv` に記録します。調査後は無効に戻してください。
この差分だけを PO に追加する場合は、次を実行します。通常の完全な I2 データの取り込みと区別し、既存項目を obsolete にしません。

```powershell
uv run --locked python tools/extract_assets.py --observed 'C:/Program Files (x86)/Steam/steamapps/common/Hellish Quart/HQJP/Work/observed-strings.tsv' --merge-po
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ./tools/Test-Localization.ps1
```

## インストーラー

出力先はこのリポジトリの `dist/`（親リポジトリからは `public/dist/`）です。
EXE 名は `HellishQuart-<code>-<version>-setup.exe`、ZIP 名は `HellishQuartJP-<version>-<code>-Unity2023.2.22-win-x64.zip` です。
どちらも `build.yaml` のバージョンと対象言語を使用します。
`Build-All.ps1` は YAML のコピーを作り、両形式を同じ設定でビルドします。
`-ConfigFile`、`-Version`、`-PoFile` は ZIP のビルドと同じように指定できます。
NSIS の場所を指定する場合は `-MakeNsis 'C:/path/to/makensis.exe'` を付けます。

EXE は Steam の設定と各ライブラリのアプリ情報からゲームの場所を検出します。
候補が複数ある場合は選択でき、検出できない場合はゲームフォルダを指定します。
利用者の PC に Python、.NET SDK、NSIS を入れる必要はありません。
書き込みに管理者権限が必要な場合だけ、補助プログラムの昇格を求めます。

既存ファイルの置き換えは確認後に行います。初期設定ではバックアップを保存しません。有効にした場合だけ、元のファイルを `HQJP/Installer/backups/` に保存します。
更新時は設定を引き継ぎ、アンインストール時は導入したファイルのハッシュを照合します。
導入後に変更されたファイルは残し、変更されていないファイルは削除または元のファイルへ復元します。
ゲーム本体の EXE、Data、セーブデータは書き換えません。
ZIP を手動導入した状態から EXE へ移行した場合は、手動導入時のファイルが復元対象になります。

詳しい動作と検証方法は [installer/README.md](installer/README.md) を参照してください。

バックアップ設定画面の「今回上書きするファイルのバックアップを残す」は、初期状態ではオフです。チェックを入れた場合だけ、バックアップを保存します。
サイレント実行も初期設定はバックアップなしです。保存する場合は `/BACKUP` を付けます。明示的に保存しない場合は `/NOBACKUP` を指定でき、両方指定した場合は `/NOBACKUP` を優先します。`/D=...` を指定する場合は最後に置きます。
この設定で新たに上書きした元ファイルは、アンインストール時に復元できません。過去の導入で保存したバックアップは削除せず、復元に使用します。
失敗時の復元用の一時ファイルはこの設定にかかわらず作成し、処理が成功したら削除します。

# **I wish official support for localization**

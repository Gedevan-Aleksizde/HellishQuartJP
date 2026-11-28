# Hellish Quart JP

このリポジトリでプラグイン・依存関係・配布パッケージをビルドします。
ゲーム内でYAMLの対象言語を選択した場合だけ訳文を適用します。

## ビルド

Git、uv、.NET SDK 9.0.320、Visual Studio 2022のC++ビルドツールとWindows SDK、Unity Editor 2023.2.20f1が必要です。
このフォルダを作業ディレクトリにして実行してください。

```powershell
uv sync --locked
uv run --locked python -m unittest discover -s tests -v
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ./tools/Build-Distribution.ps1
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
翻訳元は `../po/<code>/<code>.po`、出力先は `dist/HellishQuartJP-<code>/` です。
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

# **I wish official support for localization**

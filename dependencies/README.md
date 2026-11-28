# 依存関係の復元

このリポジトリ（public）を作業ディレクトリにして実行します。
翻訳元のPOは管理対象に含めず、既定では `build.yaml` の言語コードに応じて `../po/<code>/<code>.po` を参照します。
別の配置では `Build-Distribution.ps1 -PoFile <POのパス>` を指定してください。
配布フォルダとZIPは、このリポジトリの `dist/` だけに出力します。

必要な開発環境はGit、uv、.NET SDK 9.0.320、Visual Studio 2022のC++ビルドツールとWindows SDK、Unity Editor 2023.2.20f1です。
SDKは `global.json`、Pythonは `.python-version` で指定します。

```powershell
git submodule update --init --recursive -- external/BepInEx external/UnityDoorstop
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ./tools/Restore-Dependencies.ps1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ./tools/Build-Distribution.ps1
```

配布ビルドは復元処理も実行します。Unity Editorを別の場所にインストールした場合は、両スクリプトの `-UnityEditorDirectory` にそのフォルダを指定してください。

- BepInEx 5.4.23.6とDoorstop 4.6.0は `external/` のsubmoduleです。コミットはgitlinkと `runtime.json` で固定し、変更済みソースではビルドを停止します。
- HarmonyX、Mono.Cecil、MonoModなどはNuGetで復元します。`locks/` に各プロジェクトの解決済みバージョンとコンテンツハッシュを保存し、通常のビルドでは更新しません。
- Doorstopはxmake 3.1.1とMSVCでx64向けにビルドします。xmakeの公式配布アーカイブは初回だけ取得し、アーカイブと実行ファイルのSHA-256を検証します。BepInExとDoorstopの配布済みDLLは取得しません。
- Monoのクラスライブラリ15個は指定のUnity Editorからコピーします。`runtime.json` のSHA-256と一致するものだけを使います。これはUnity向けのライブラリで、NuGetの一般的な.NET参照アセンブリとは別に管理します。
- 生成物は `build/dependencies/`、xmakeは `build/tools/` に置きます。いずれもGit管理対象外です。
- 配布物には正確な依存元を示す `HQJP/DEPENDENCIES.json` と、ビルドに使用したDoorstopのソースZIPを含めます。

## バージョンを更新するとき

submoduleのコミットを更新し、`runtime.json` のコミット・バージョンを合わせます。NuGetの依存関係を更新する場合は、プロジェクトルートで次を実行してロックファイルの差分を確認してください。

```powershell
dotnet restore external/BepInEx/BepInEx.Preloader/BepInEx.Preloader.csproj --force-evaluate --configfile NuGet.Config /p:CustomBeforeMicrosoftCommonProps="$PWD/tools/build/Dependency.props"
```

Monoやxmakeのハッシュも、取得元と実ファイルを確認した上で更新します。通常の配布ビルドはロックファイルを変更しません。

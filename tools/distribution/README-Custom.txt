Hellish Quart JP - 独自プラグイン版
配布版 @VERSION@ / 対象言語 @LANGUAGE_NAME@（@LANGUAGE_CODE@） / Windows x64 / Unity 2023.2.22f1

導入
ゲームを終了し、HellishQuartJP フォルダの中身を Hellish Quart.exe と同じ場所へ
コピーしてください。同名ファイルはすべて上書きします。
ゲーム本体の言語は @LANGUAGE_NAME@ にしてください。他の言語は変更しません。

XUnity AutoTranslator は使用しません。BepInEx と独自プラグインが、ゲームの
I2 Localization の翻訳取得と、直接表示される UI テキストをメモリ上で置き換えます。
ゲーム本来の EXE、DLL、アセット、セーブファイルは上書きしません。
旧版の BepInEx や XUnity のファイルが残っていても、専用のローダーフォルダを使うため
この配布版からは読み込みません。旧ファイルを削除する操作は不要です。

辞書：HQJP/Translations/@LANGUAGE_CODE@.mo
プラグイン：HQJP/BepInEx/plugins/HellishQuartJP.dll
設定：HQJP/BepInEx/config/hellishquartjp.localization.cfg
ログ：HQJP/BepInEx/LogOutput.log
フォント設定：@FONT_NAME@（空欄の場合はゲーム標準フォント）
フォント名は設定の Display / Font で変更できます。フォント自体は同梱していません。
前版の BepInEx/config や AutoTranslator/Config.ini は、この版の設定先ではありません。

翻訳は GNU MO 形式のバイナリ辞書にまとめています。オンライン機械翻訳は行いません。
ゲームの言語設定が対象言語の場合だけ訳文を適用します。他の言語は変更しません。
辞書にない文章は元の表示を維持します。バイナリ化は暗号化ではありません。
辞書には確認待ち（fuzzy）の訳文も収録しています。PO の確認用フラグは維持します。
翻訳作業用 PO は開発側で管理し、配布 ZIP には含めません。

フォント作成に必要な削減済み API だけを HQJP.FontPatcher がメモリ上で補います。
UnityEngine の DLL を丸ごと配布・差し替えする処理はありません。

動作確認の範囲
Steam buildid 26432078 / Unity 2023.2.22f1 の Windows x64 版が対象です。
画面描画なしのゲームコピーで、I2、UGUI、TextMeshPro の置換と日本語フォント、
セーブの読み書きを検証しています。実画面のレイアウト、全文章の翻訳、長時間プレイ、
Linux / Steam Deck / GOG 版や他の Mod との併用は未確認です。

アンインストール
本 Mod だけを導入している場合は、追加した version.dll、winhttp.dll、doorstop_config.ini、
HQJP フォルダ、README-HellishQuartJP.txt を削除してください。
他の Mod と共有するローダーを使っている場合は、共有ファイルを削除しないでください。

配布元：https://github.com/Gedevan-Aleksizde/HellishQuartJP
同梱物のライセンスと出典：HQJP/THIRD-PARTY-NOTICES.txt、HQJP/Licenses

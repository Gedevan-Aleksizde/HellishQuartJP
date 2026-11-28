Unicode true
!include "MUI2.nsh"
!include "LogicLib.nsh"
!include "FileFunc.nsh"
!include "x64.nsh"
!include "nsDialogs.nsh"
!include "${DEFINES}"
!addplugindir /x86-unicode "${HASH_PLUGIN_DIR}"
Name "Hellish Quart - ${LANGUAGE_NAME}"
OutFile "${OUTPUT_FILE}"
InstallDir ""
RequestExecutionLevel user
SetCompressor /SOLID lzma
CRCCheck force
BrandingText "Hellish Quart ${PRODUCT_VERSION}"
VIProductVersion "${NUMERIC_VERSION}"
VIAddVersionKey "ProductName" "Hellish Quart Translation"
VIAddVersionKey "ProductVersion" "${PRODUCT_VERSION}"
VIAddVersionKey "FileVersion" "${PRODUCT_VERSION}"
VIAddVersionKey "FileDescription" "Hellish Quart ${LANGUAGE_NAME} translation installer"
VIAddVersionKey "LegalCopyright" "Hellish Quart translation contributors"

Var Support
Var Action
Var Arguments
Var ResultCode
Var ResultMessage
Var InstallKey
Var CandidateCount
Var CandidateDialog
Var CandidateCombo
Var ExplicitDir
Var ReplaceExisting
Var NeedsAdmin
Var BackupExisting
Var BackupCheckbox

!define MUI_ABORTWARNING
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_LICENSE "${LICENSE_FILE}"
Page custom CandidatesPage CandidatesLeave
!define MUI_PAGE_CUSTOMFUNCTION_LEAVE ValidateDirectory
!insertmacro MUI_PAGE_DIRECTORY
Page custom BackupPage BackupLeave
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_SHOWREADME "$INSTDIR\README.md"
!define MUI_FINISHPAGE_SHOWREADME_NOTCHECKED
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"
!insertmacro MUI_LANGUAGE "Japanese"

LangString ChooseGame ${LANG_ENGLISH} "Choose the installed copy of Hellish Quart. You can also browse to another game folder on the next page."
LangString ChooseGame ${LANG_JAPANESE} "導入するHellish Quartを選択してください。次の画面で別のゲームフォルダを指定することもできます。"
LangString ReplacePrompt ${LANG_ENGLISH} "Existing or modified files were found. Continue with replacement using the selected backup option?"
LangString ReplacePrompt ${LANG_JAPANESE} "既存ファイル、または前回の導入後に変更されたファイルがあります。選択したバックアップ設定で上書きします。続行しますか？"
LangString Failure ${LANG_ENGLISH} "The operation could not be completed:"
LangString Failure ${LANG_JAPANESE} "処理を完了できませんでした："
LangString Preserved ${LANG_ENGLISH} "Files changed after installation were preserved. Any required original backups remain in HQJP\Installer\backups."
LangString Preserved ${LANG_JAPANESE} "導入後に変更されたファイルは残しました。復元用の元ファイルがある場合はHQJP\Installer\backupsに保存されています。"

LangString BackupTitle ${LANG_ENGLISH} "Existing-file backups"
LangString BackupTitle ${LANG_JAPANESE} "既存ファイルのバックアップ"
LangString BackupOption ${LANG_ENGLISH} "Keep backups of files replaced by this installation"
LangString BackupOption ${LANG_JAPANESE} "今回上書きするファイルのバックアップを残す"
LangString BackupExplanation ${LANG_ENGLISH} "Uncheck to overwrite without creating permanent backups. Replaced files cannot be restored by uninstall. Existing backups from earlier installations are retained. Temporary recovery files are still used during installation and removed after success."
LangString BackupExplanation ${LANG_JAPANESE} "チェックを外すと、バックアップを残さずに上書きします。今回置き換えた元ファイルはアンインストール時に復元できません。過去に作成したバックアップは保持します。処理中は失敗時の復元用に一時ファイルを作り、成功後に削除します。"

!macro SupportFunctions PREFIX
Function ${PREFIX}VerifySupport
    Push "${SUPPORT_SHA256}"
    Push "$Support"
    HQJPHash::Verify
    Pop $0
    ${If} $0 != 1
        SetErrorLevel 2
        IfSilent +2
        MessageBox MB_ICONSTOP|MB_OK "Installer support is missing, modified or damaged. Reinstall the translation package."
        Quit
    ${EndIf}
FunctionEnd

Function ${PREFIX}RunSupport
    Call ${PREFIX}VerifySupport
    Delete "$PLUGINSDIR\result.ini"
    StrCpy $Arguments '$\"$Action$\" $\"$INSTDIR$\"'
    ${If} $Action == "check"
    ${OrIf} $Action == "install"
        StrCpy $Arguments '$Arguments $\"$PLUGINSDIR\payload$\" $\"$PLUGINSDIR\manifest.ini$\"'
    ${EndIf}
    ${If} $Action == "install"
    ${AndIf} $BackupExisting == 0
        StrCpy $Arguments '$Arguments --no-backup'
    ${EndIf}
    StrCpy $Arguments '$Arguments $\"$PLUGINSDIR\result.ini$\"'
    ${If} $NeedsAdmin == 1
    ${AndIf} $Action != "check"
        IfSilent support_need_admin_${PREFIX}
        ClearErrors
        ExecShellWait "runas" "$Support" "$Arguments" SW_HIDE
        IfErrors support_launch_error_${PREFIX}
    ${Else}
        nsExec::ExecToStack '$\"$Support$\" $Arguments'
        Pop $ResultCode
        Pop $0
        ${If} $ResultCode == "error"
            Goto support_launch_error_${PREFIX}
        ${EndIf}
    ${EndIf}
    ReadINIStr $ResultCode "$PLUGINSDIR\result.ini" "Result" "Code"
    ReadINIStr $ResultMessage "$PLUGINSDIR\result.ini" "Result" "Message"
    ReadINIStr $InstallKey "$PLUGINSDIR\result.ini" "Result" "InstallKey"
    ${If} $ResultCode == ""
        Goto support_launch_error_${PREFIX}
    ${EndIf}
    ${If} $ResultCode == 740
    ${AndIf} $Action != "check"
    ${AndIf} $NeedsAdmin != 1
        StrCpy $NeedsAdmin 1
        Call ${PREFIX}RunSupport
    ${EndIf}
    Return
support_need_admin_${PREFIX}:
    StrCpy $ResultCode 740
    StrCpy $ResultMessage "Run the installer with write access to the game folder."
    Return
support_launch_error_${PREFIX}:
    StrCpy $ResultCode 2
    StrCpy $ResultMessage "The operation was cancelled or the support process could not start."
FunctionEnd

Function ${PREFIX}ShowFailure
    DetailPrint "$ResultMessage"
    SetErrorLevel $ResultCode
    IfSilent +2
    MessageBox MB_ICONSTOP|MB_OK "$(Failure)$\r$\n$ResultMessage"
FunctionEnd
!macroend
!insertmacro SupportFunctions ""
!insertmacro SupportFunctions "un."

Function .onInit
    ${IfNot} ${RunningX64}
        MessageBox MB_ICONSTOP|MB_OK "64-bit Windows is required."
        SetErrorLevel 2
        Quit
    ${EndIf}
    SetRegView 64
    InitPluginsDir
    SetOutPath "$PLUGINSDIR"
    File /oname=Support.exe "${SUPPORT_FILE}"
    File /oname=manifest.ini "${MANIFEST_FILE}"
    StrCpy $Support "$PLUGINSDIR\Support.exe"
    Call VerifySupport
    StrCpy $ExplicitDir 0
    ${If} $INSTDIR != ""
        StrCpy $ExplicitDir 1
    ${EndIf}
    StrCpy $BackupExisting 0
    StrCpy $ReplaceExisting 0
    ${GetParameters} $0
    ClearErrors
    ${GetOptions} $0 "/REPLACEEXISTING" $1
    ${IfNot} ${Errors}
        StrCpy $ReplaceExisting 1
    ${EndIf}
    ClearErrors
    ${GetOptions} $0 "/BACKUP" $1
    ${IfNot} ${Errors}
        StrCpy $BackupExisting 1
    ${EndIf}
    ClearErrors
    ${GetOptions} $0 "/NOBACKUP" $1
    ${IfNot} ${Errors}
        StrCpy $BackupExisting 0
    ${EndIf}
    ${IfNot} ${Silent}
        !insertmacro MUI_LANGDLL_DISPLAY
    ${EndIf}
    nsExec::ExecToStack '$\"$Support$\" detect $\"$PLUGINSDIR\steam.ini$\"'
    Pop $0
    Pop $1
    ReadINIStr $CandidateCount "$PLUGINSDIR\steam.ini" "Steam" "Count"
    ${If} $ExplicitDir == 0
    ${AndIf} $CandidateCount > 0
        ReadINIStr $INSTDIR "$PLUGINSDIR\steam.ini" "Steam" "0"
    ${EndIf}
    ${If} ${Silent}
        StrCpy $Action "validate"
        Call RunSupport
        ${If} $ResultCode != 0
            Call ShowFailure
            Quit
        ${EndIf}
    ${EndIf}
FunctionEnd

Function CandidatesPage
    ${If} $CandidateCount <= 1
    ${OrIf} $ExplicitDir == 1
        Abort
    ${EndIf}
    nsDialogs::Create 1018
    Pop $CandidateDialog
    ${NSD_CreateLabel} 0 0 100% 35u "$(ChooseGame)"
    Pop $0
    ${NSD_CreateDropList} 0 45u 100% 100u ""
    Pop $CandidateCombo
    StrCpy $0 0
    ${DoWhile} $0 < $CandidateCount
        ReadINIStr $1 "$PLUGINSDIR\steam.ini" "Steam" "$0"
        ${NSD_CB_AddString} $CandidateCombo $1
        IntOp $0 $0 + 1
    ${Loop}
    ${NSD_CB_SelectString} $CandidateCombo $INSTDIR
    nsDialogs::Show
FunctionEnd
Function CandidatesLeave
    ${NSD_GetText} $CandidateCombo $INSTDIR
FunctionEnd
Function BackupPage
    !insertmacro MUI_HEADER_TEXT "$(BackupTitle)" ""
    nsDialogs::Create 1018
    Pop $0
    ${NSD_CreateCheckbox} 0 5u 100% 24u "$(BackupOption)"
    Pop $BackupCheckbox
    ${NSD_SetState} $BackupCheckbox $BackupExisting
    ${NSD_CreateLabel} 0 40u 100% 95u "$(BackupExplanation)"
    Pop $0
    nsDialogs::Show
FunctionEnd
Function BackupLeave
    ${NSD_GetState} $BackupCheckbox $BackupExisting
FunctionEnd
Function ValidateDirectory
    StrCpy $Action "validate"
    Call RunSupport
    ${If} $ResultCode != 0
        Call ShowFailure
        Abort
    ${EndIf}
    ReadINIStr $INSTDIR "$PLUGINSDIR\result.ini" "Result" "Game"
FunctionEnd

Section "Install"
    SetOutPath "$PLUGINSDIR\payload"
    File /r "${PACKAGE_DIR}\*"
    WriteUninstaller "$PLUGINSDIR\payload\Uninstall-HellishQuartTranslation.exe"
    StrCpy $Action "check"
    Call RunSupport
    ${If} $ResultCode == 740
        StrCpy $NeedsAdmin 1
    ${ElseIf} $ResultCode != 0
        Call ShowFailure
        Abort
    ${EndIf}
    ReadINIStr $0 "$PLUGINSDIR\result.ini" "Result" "Conflicts"
    ${If} $0 > 0
    ${AndIf} $ReplaceExisting != 1
        IfSilent refuse_replacement
        MessageBox MB_OKCANCEL|MB_ICONQUESTION "$(ReplacePrompt)" IDOK replace_ok
refuse_replacement:
        StrCpy $ResultCode 3
        StrCpy $ResultMessage "Existing-file replacement was not authorized."
        Call ShowFailure
        Abort
replace_ok:
    ${EndIf}
    StrCpy $Action "install"
    Call RunSupport
    ${If} $ResultCode != 0
        Call ShowFailure
        Abort
    ${EndIf}
    WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\$InstallKey" "DisplayName" "Hellish Quart - ${LANGUAGE_NAME}"
    WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\$InstallKey" "DisplayVersion" "${PRODUCT_VERSION}"
    WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\$InstallKey" "InstallLocation" "$INSTDIR"
    WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\$InstallKey" "UninstallString" '$\"$INSTDIR\Uninstall-HellishQuartTranslation.exe$\"'
    WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\$InstallKey" "DisplayIcon" "$INSTDIR\Hellish Quart.exe"
    WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\$InstallKey" "NoModify" 1
    WriteRegDWORD HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\$InstallKey" "NoRepair" 1
    SetErrorLevel 0
SectionEnd

Function un.onInit
    SetRegView 64
    InitPluginsDir
    StrCpy $Support "$PLUGINSDIR\Support.exe"
    CopyFiles /SILENT "$INSTDIR\HQJP\Installer\Support.exe" "$Support"
    Call un.VerifySupport
FunctionEnd
Section "Uninstall"
    StrCpy $Action "uninstall"
    Call un.RunSupport
    ${If} $ResultCode != 0
        Call un.ShowFailure
        Abort
    ${EndIf}
    DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\$InstallKey"
    ReadINIStr $0 "$PLUGINSDIR\result.ini" "Result" "Preserved"
    ${If} $0 > 0
        DetailPrint "$(Preserved)"
        IfSilent +2
        MessageBox MB_OK "$(Preserved)"
    ${EndIf}
    SetErrorLevel 0
SectionEnd

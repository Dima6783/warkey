; Установщик для Windows. Собирает make_release.py: makensis -DVERSION=1.4 -DOUT=<файл> windows.nsi
; Ставит игру для одного пользователя, права администратора не нужны.
Unicode true
!include "MUI2.nsh"
!include "FileFunc.nsh"
Name "WARKEY"
OutFile "${OUT}"
InstallDir "$LOCALAPPDATA\Programs\WARKEY"
InstallDirRegKey HKCU "Software\LMC\WARKEY" "Dir"
RequestExecutionLevel user
SetCompressor /SOLID lzma
ManifestDPIAware true
VIProductVersion "${VERSION}.0.0"
VIAddVersionKey /LANG=0 "ProductName" "WARKEY"
VIAddVersionKey /LANG=0 "ProductVersion" "${VERSION}"
VIAddVersionKey /LANG=0 "FileVersion" "${VERSION}"
VIAddVersionKey /LANG=0 "FileDescription" "WARKEY setup"
VIAddVersionKey /LANG=0 "CompanyName" "LMC"
VIAddVersionKey /LANG=0 "LegalCopyright" "LMC, MIT License"
!define KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\WARKEY"
!define MUI_ICON "warkey.ico"
!define MUI_UNICON "warkey.ico"
!define MUI_FINISHPAGE_RUN "$INSTDIR\Warkey.exe"
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "English"
!insertmacro MUI_LANGUAGE "Russian"
!insertmacro MUI_LANGUAGE "Turkish"
!insertmacro MUI_LANGUAGE "Ukrainian"
LangString GAME ${LANG_ENGLISH} "Game"
LangString GAME ${LANG_RUSSIAN} "Игра"
LangString GAME ${LANG_TURKISH} "Oyun"
LangString GAME ${LANG_UKRAINIAN} "Гра"
LangString DESK ${LANG_ENGLISH} "Desktop shortcut"
LangString DESK ${LANG_RUSSIAN} "Ярлык на рабочем столе"
LangString DESK ${LANG_TURKISH} "Masaüstü kısayolu"
LangString DESK ${LANG_UKRAINIAN} "Ярлик на робочому столі"
LangString BUSY ${LANG_ENGLISH} "WARKEY is running. Close the game and try again."
LangString BUSY ${LANG_RUSSIAN} "WARKEY запущена. Закройте игру и попробуйте снова."
LangString BUSY ${LANG_TURKISH} "WARKEY açık. Oyunu kapatıp tekrar deneyin."
LangString BUSY ${LANG_UKRAINIAN} "WARKEY запущена. Закрийте гру й спробуйте знову."

; Файл запущенной игры нельзя открыть на запись
!macro CheckBusy un
Function ${un}CheckBusy
  IfFileExists "$INSTDIR\Warkey.exe" 0 done
  again:
  ClearErrors
  FileOpen $0 "$INSTDIR\Warkey.exe" a
  IfErrors 0 free
  MessageBox MB_RETRYCANCEL|MB_ICONEXCLAMATION "$(BUSY)" /SD IDCANCEL IDRETRY again
  SetErrorLevel 2
  Abort
  free:
  FileClose $0
  done:
FunctionEnd
!macroend
!insertmacro CheckBusy ""
!insertmacro CheckBusy "un."

Section "$(GAME)" SecGame
  SectionIn RO
  Call CheckBusy
  SetOutPath "$INSTDIR"
  File "..\builds\windows\Warkey.exe"
  File "/oname=LICENSE.txt" "..\LICENSE"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  CreateShortcut "$SMPROGRAMS\WARKEY.lnk" "$INSTDIR\Warkey.exe"
  WriteRegStr HKCU "Software\LMC\WARKEY" "Dir" "$INSTDIR"
  WriteRegStr HKCU "${KEY}" "DisplayName" "WARKEY"
  WriteRegStr HKCU "${KEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "${KEY}" "Publisher" "LMC"
  WriteRegStr HKCU "${KEY}" "URLInfoAbout" "https://dima6783.github.io/warkey/"
  WriteRegStr HKCU "${KEY}" "DisplayIcon" "$INSTDIR\Warkey.exe"
  WriteRegStr HKCU "${KEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegStr HKCU "${KEY}" "QuietUninstallString" '"$INSTDIR\Uninstall.exe" /S'
  WriteRegDWORD HKCU "${KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${KEY}" "NoRepair" 1
  ${GetSize} "$INSTDIR" "/S=0K" $0 $1 $2
  WriteRegDWORD HKCU "${KEY}" "EstimatedSize" $0
SectionEnd

Section "$(DESK)" SecDesk
  CreateShortcut "$DESKTOP\WARKEY.lnk" "$INSTDIR\Warkey.exe"
SectionEnd

; Удаляем только свои файлы. Настройки и карты игрока лежат в AppData и остаются
Section "Uninstall"
  Call un.CheckBusy
  Delete "$INSTDIR\Warkey.exe"
  Delete "$INSTDIR\LICENSE.txt"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  Delete "$SMPROGRAMS\WARKEY.lnk"
  Delete "$DESKTOP\WARKEY.lnk"
  DeleteRegKey HKCU "${KEY}"
  DeleteRegKey HKCU "Software\LMC\WARKEY"
  DeleteRegKey /ifempty HKCU "Software\LMC"
SectionEnd

; GemFilter 安装器（NSIS 3, Unicode）
Unicode true
ManifestDPIAware true
SetCompressor /SOLID lzma
RequestExecutionLevel admin

!define VERSION "1.1"
!define NAME "地渊珠宝匠 仓库筛选模组 GemFilter"
!define EXE_REL "GCMC\Binaries\Win64\GCMC-Win64-Shipping.exe"
!define WIN64_REL "GCMC\Binaries\Win64"
!define UNINST_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\GemFilter_AbyssalLapidary"
!ifndef PAYLOAD
  !define PAYLOAD "payload"
!endif
!ifndef OUTFILE
  !define OUTFILE "GemFilter_Setup.exe"
!endif

Name "${NAME} v${VERSION}"
OutFile "${OUTFILE}"
InstallDir ""
BrandingText "GemFilter v${VERSION}"

!include "MUI2.nsh"
!include "LogicLib.nsh"
!include "FileFunc.nsh"

!define MUI_ABORTWARNING
!define MUI_WELCOMEPAGE_TITLE "${NAME} v${VERSION}"
!define MUI_WELCOMEPAGE_TEXT "矿石仓库筛选模组。安装前请退出游戏。"
!insertmacro MUI_PAGE_WELCOME
!define MUI_DIRECTORYPAGE_TEXT_TOP "游戏目录（Abyssal Lapidary 文件夹）："
!define MUI_DIRECTORYPAGE_TEXT_DESTINATION "游戏目录"
!define MUI_PAGE_CUSTOMFUNCTION_LEAVE CheckGameDir
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!define MUI_FINISHPAGE_TEXT "安装完成。仓库 → 齿轮 → 「筛选」窗口。"
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "SimpChinese"

Var W

; ---------- 自动定位游戏目录 ----------
; 在 $0 指定的 Steam 库里找游戏，找到则设置 $INSTDIR
Function TryLib
  ${If} $INSTDIR == ""
  ${AndIf} ${FileExists} "$0\steamapps\common\Abyssal Lapidary\${EXE_REL}"
    StrCpy $INSTDIR "$0\steamapps\common\Abyssal Lapidary"
  ${EndIf}
FunctionEnd

; 从 vdf 的一行 `"path"  "F:\\SteamLibrary"` 里取出路径，结果放在 $0（找不到为空）
Function ParsePathLine
  ; 输入 $1 = 行
  Push $2
  Push $3
  Push $4
  Push $5
  StrCpy $0 ""
  ; 找到 "path"
  StrCpy $2 0
  StrLen $5 $1
  loop1:
    IntCmp $2 $5 done 0 done
    StrCpy $3 $1 6 $2
    StrCmp $3 '"path"' found1
    IntOp $2 $2 + 1
    Goto loop1
  found1:
    IntOp $2 $2 + 6
  ; 跳到下一个引号
  loop2:
    IntCmp $2 $5 done 0 done
    StrCpy $3 $1 1 $2
    IntOp $2 $2 + 1
    StrCmp $3 '"' 0 loop2
  ; 读到结束引号，把转义的双反斜杠还原成单个
  loop3:
    IntCmp $2 $5 done 0 done
    StrCpy $3 $1 1 $2
    StrCmp $3 '"' done
    StrCmp $3 '\' 0 +3
      IntOp $2 $2 + 1
      StrCpy $3 $1 1 $2
    StrCpy $0 "$0$3"
    IntOp $2 $2 + 1
    Goto loop3
  done:
  Pop $5
  Pop $4
  Pop $3
  Pop $2
FunctionEnd

Function .onInit
  StrCpy $INSTDIR ""
  ; 1) 上次安装记录
  ReadRegStr $0 HKLM "${UNINST_KEY}" "GameDir"
  ${If} $0 != ""
    Call TryLib_Direct
  ${EndIf}
  ; 2) Steam 主目录和各个库
  ReadRegStr $R0 HKCU "Software\Valve\Steam" "SteamPath"
  ${If} $R0 == ""
    ReadRegStr $R0 HKLM "SOFTWARE\WOW6432Node\Valve\Steam" "InstallPath"
  ${EndIf}
  ${If} $R0 != ""
    StrCpy $0 $R0
    Call TryLib
    ClearErrors
    FileOpen $R1 "$R0\steamapps\libraryfolders.vdf" r
    ${IfNot} ${Errors}
      readloop:
        ClearErrors
        FileRead $R1 $1
        IfErrors readdone
        Call ParsePathLine
        ${If} $0 != ""
          Call TryLib
        ${EndIf}
        Goto readloop
      readdone:
      FileClose $R1
    ${EndIf}
  ${EndIf}
  ; 3) 常见位置
  ${If} $INSTDIR == ""
    StrCpy $0 "C:\Program Files (x86)\Steam"
    Call TryLib
  ${EndIf}
FunctionEnd

Function TryLib_Direct
  ${If} ${FileExists} "$0\${EXE_REL}"
    StrCpy $INSTDIR $0
  ${EndIf}
FunctionEnd

Function CheckGameDir
  ${IfNot} ${FileExists} "$INSTDIR\${EXE_REL}"
    MessageBox MB_ICONEXCLAMATION "没有找到游戏，请选择 Abyssal Lapidary 文件夹。"
    Abort
  ${EndIf}
FunctionEnd

; ---------- 安装 ----------
Section "Install"
  StrCpy $W "$INSTDIR\${WIN64_REL}"

  ; 游戏运行时 dwmapi.dll 被占用：尝试以写方式打开来判断
  ${If} ${FileExists} "$W\dwmapi.dll"
    ClearErrors
    FileOpen $0 "$W\dwmapi.dll" a
    ${If} ${Errors}
      MessageBox MB_ICONSTOP "请先退出游戏。"
      Abort
    ${EndIf}
    FileClose $0
  ${EndIf}

  ; UE4SS：缺了才部署，已有的不覆盖
  StrCpy $R9 "0"
  ${IfNot} ${FileExists} "$W\ue4ss\UE4SS.dll"
  ${OrIfNot} ${FileExists} "$W\dwmapi.dll"
    DetailPrint "部署 UE4SS 运行库…"
    StrCpy $R9 "1"
    SetOutPath "$W"
    SetOverwrite on
    File "${PAYLOAD}\dwmapi.dll"
    SetOutPath "$W\ue4ss"
    File "${PAYLOAD}\ue4ss\UE4SS.dll"
    File "${PAYLOAD}\ue4ss\LICENSE"
    SetOverwrite off
    File "${PAYLOAD}\ue4ss\UE4SS-settings.ini"
    SetOutPath "$W\ue4ss\UE4SS_SDK_Backends"
    File "${PAYLOAD}\ue4ss\UE4SS_SDK_Backends\UE4SS.json"
    SetOutPath "$W\ue4ss\Mods\shared\UEHelpers"
    File "${PAYLOAD}\ue4ss\Mods\shared\UEHelpers\UEHelpers.lua"
    SetOutPath "$W\ue4ss\Mods"
    File "${PAYLOAD}\ue4ss\Mods\mods.txt"
    SetOverwrite on
  ${Else}
    DetailPrint "已检测到 UE4SS，保留现有安装。"
    ; 共享库缺失时补上（不覆盖已有的）
    SetOverwrite off
    SetOutPath "$W\ue4ss\Mods\shared\UEHelpers"
    File "${PAYLOAD}\ue4ss\Mods\shared\UEHelpers\UEHelpers.lua"
    SetOverwrite on
  ${EndIf}

  ; 本模组：先清掉旧脚本，再写入
  DetailPrint "安装 GemFilter v${VERSION}…"
  ; 删除旧名称 GemSorter 的安装
  ${If} ${FileExists} "$W\ue4ss\Mods\GemSorter\*.*"
    RMDir /r "$W\ue4ss\Mods\GemSorter"
    DeleteRegKey HKLM "Software\Microsoft\Windows\CurrentVersion\Uninstall\GemSorter_AbyssalLapidary"
  ${EndIf}
  RMDir /r "$W\ue4ss\Mods\GemFilter\Scripts"
  RMDir /r "$W\ue4ss\Mods\GemFilter\icons"
  SetOutPath "$W\ue4ss\Mods\GemFilter"
  File "${PAYLOAD}\mod\enabled.txt"
  SetOutPath "$W\ue4ss\Mods\GemFilter\Scripts"
  File "${PAYLOAD}\mod\Scripts\*.lua"
  SetOutPath "$W\ue4ss\Mods\GemFilter\icons"
  File "${PAYLOAD}\mod\icons\*.png"

  ; 记录是否由本安装器部署了 UE4SS（卸载时询问是否一并删除）
  ${If} $R9 == "1"
    FileOpen $0 "$W\ue4ss\Mods\GemFilter\ue4ss_installed_by_gemfilter.txt" w
    FileWrite $0 "1"
    FileClose $0
  ${EndIf}

  WriteUninstaller "$W\ue4ss\Mods\GemFilter\uninstall.exe"
  WriteRegStr HKLM "${UNINST_KEY}" "DisplayName" "${NAME}"
  WriteRegStr HKLM "${UNINST_KEY}" "DisplayVersion" "${VERSION}"
  WriteRegStr HKLM "${UNINST_KEY}" "Publisher" "weiss0106"
  WriteRegStr HKLM "${UNINST_KEY}" "GameDir" "$INSTDIR"
  WriteRegStr HKLM "${UNINST_KEY}" "UninstallString" '"$W\ue4ss\Mods\GemFilter\uninstall.exe"'
  WriteRegDWORD HKLM "${UNINST_KEY}" "NoModify" 1
  WriteRegDWORD HKLM "${UNINST_KEY}" "NoRepair" 1
SectionEnd

; ---------- 卸载 ----------
; 卸载器位于 Win64\ue4ss\Mods\GemFilter\，$INSTDIR 就是这个文件夹
Section "Uninstall"
  StrCpy $W "$INSTDIR\..\..\.."
  GetFullPathName $W $W
  StrCpy $R9 "0"
  ${If} ${FileExists} "$INSTDIR\ue4ss_installed_by_gemfilter.txt"
    StrCpy $R9 "1"
  ${EndIf}

  RMDir /r "$INSTDIR\Scripts"
  RMDir /r "$INSTDIR\icons"
  Delete "$INSTDIR\hidden_state.txt"
  Delete "$INSTDIR\enabled.txt"
  Delete "$INSTDIR\ue4ss_installed_by_gemfilter.txt"
  Delete "$INSTDIR\uninstall.exe"
  RMDir "$INSTDIR"
  DeleteRegKey HKLM "${UNINST_KEY}"

  ${If} $R9 == "1"
    MessageBox MB_YESNO|MB_ICONQUESTION "同时删除 UE4SS？（还有其他 UE4SS 模组请选「否」）" /SD IDNO IDNO skipue
      Delete "$W\dwmapi.dll"
      RMDir /r "$W\ue4ss"
    skipue:
  ${EndIf}
SectionEnd

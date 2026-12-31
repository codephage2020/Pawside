; 爪爪 Windows 安装程序脚本 (NSIS 3 Unicode)
; Windows 预览版 1 · 内置桌宠体验

Unicode True
SetCompressor /SOLID lzma
; 同一组文件重新构建时忽略本机编译时间。
SetDateSave off
ManifestDPIAware true
RequestExecutionLevel user

!include "MUI2.nsh"
!include "x64.nsh"
!include "FileFunc.nsh"

!define APP_NAME "爪爪"
!define APP_EN_NAME "Pawside"
; Keep existing preferences, uninstall registration and window discovery across upgrades.
!define PROFILE_ID "PawTrio"
!define APP_EXE "${APP_EN_NAME}.exe"
!define APP_VERSION "0.1.0"
!define APP_VERSION_FULL "0.1.0.0"
!define APP_PUBLISHER "爪爪"
!define UNINSTALL_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\${PROFILE_ID}"
!define RUN_KEY "Software\Microsoft\Windows\CurrentVersion\Run"
!define PREF_KEY "Software\${PROFILE_ID}"

!ifndef OUTPUT_FILE
  !define OUTPUT_FILE "..\..\爪爪-Windows-Setup.exe"
!endif

Name "${APP_NAME}"
Caption "${APP_NAME} ${APP_VERSION} 安装程序"
OutFile "${OUTPUT_FILE}"
InstallDir "$LOCALAPPDATA\Programs\${APP_EN_NAME}"
InstallDirRegKey HKCU "${UNINSTALL_KEY}" "InstallLocation"
BrandingText "${APP_NAME} · Windows 预览版 1"
ShowInstDetails show
ShowUninstDetails show

; 版本资源信息
VIProductVersion "${APP_VERSION_FULL}"
VIFileVersion "${APP_VERSION_FULL}"
VIAddVersionKey /LANG=2052 "ProductName" "${APP_NAME}"
VIAddVersionKey /LANG=2052 "FileDescription" "${APP_NAME} · ${APP_EN_NAME} Windows 安装程序"
VIAddVersionKey /LANG=2052 "CompanyName" "${APP_PUBLISHER}"
VIAddVersionKey /LANG=2052 "FileVersion" "${APP_VERSION_FULL}"
VIAddVersionKey /LANG=2052 "ProductVersion" "${APP_VERSION}"
VIAddVersionKey /LANG=2052 "LegalCopyright" "${APP_PUBLISHER}"

; Modern UI 2 配置
!define MUI_ICON "Pawside.ico"
!define MUI_UNICON "Pawside.ico"
!define MUI_ABORTWARNING
!define MUI_UNABORTWARNING

!define MUI_WELCOMEPAGE_TITLE "欢迎安装${APP_NAME} · Windows 预览版 1"
!define MUI_WELCOMEPAGE_TEXT "用内置桌宠体验桌面陪伴。工作时一起专注，休息时抛个球、换身衣服或做张贴纸。日常互动可离线使用。$\r$\n$\r$\n适用于 64 位 Windows 10 或 11。控制台需要 Microsoft Edge WebView2 运行时。$\r$\n$\r$\n将为当前用户安装。已有安装版会更新并沿用原有设置。"

!define MUI_COMPONENTSPAGE_NODESC

!define MUI_FINISHPAGE_TITLE "安装完成"
!define MUI_FINISHPAGE_TEXT "启动${APP_NAME}后，在控制台选择出场的宠物、搭配服饰或制作贴纸。$\r$\n$\r$\n随时点击任务栏通知区域的爪印图标，重新打开控制台。右键点击爪印可打开快捷菜单。"
!define MUI_FINISHPAGE_RUN "$INSTDIR\${APP_EXE}"
!define MUI_FINISHPAGE_RUN_TEXT "立即启动 ${APP_NAME}"

; 安装页面
!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

; 卸载页面
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

; 语言
!insertmacro MUI_LANGUAGE "SimpChinese"

; 优雅关闭已运行的爪爪实例（安装前与卸载前复用）
!macro CloseRunningApp un
Function ${un}CloseRunningPawside
  StrCpy $1 0
  loop:
    FindWindow $0 "${PROFILE_ID}Overlay" "${APP_NAME}"
    IntCmp $0 0 done
    SendMessage $0 ${WM_CLOSE} 0 0 /TIMEOUT=1000
    Sleep 250
    IntOp $1 $1 + 1
    IntCmp $1 12 done loop done
  done:
FunctionEnd
!macroend

!insertmacro CloseRunningApp ""
!insertmacro CloseRunningApp "un."

Function .onInit
  ${IfNot} ${RunningX64}
    MessageBox MB_OK|MB_ICONSTOP "${APP_NAME} 仅支持 64 位 Windows 10 或 Windows 11 系统。"
    Abort
  ${EndIf}
FunctionEnd

Section "${APP_NAME} 主程序（必选）" SecCore
  SectionIn RO

  Call CloseRunningPawside

  SetOutPath "$INSTDIR"
  File "${APP_EXE}"
  File "paw.exe"
  File "WebView2Loader.dll"
  WriteUninstaller "$INSTDIR\Uninstall.exe"

  ; Replace only the previous installation in this directory.
  ReadRegStr $0 HKCU "${UNINSTALL_KEY}" "InstallLocation"
  ${If} $0 == "$INSTDIR"
    ReadRegStr $1 HKCU "${RUN_KEY}" "${PROFILE_ID}"
    ${If} $1 == '"$INSTDIR\${PROFILE_ID}.exe" --minimized'
      WriteRegStr HKCU "${RUN_KEY}" "${APP_EN_NAME}" '"$INSTDIR\${APP_EXE}" --minimized'
      DeleteRegValue HKCU "${RUN_KEY}" "${PROFILE_ID}"
    ${EndIf}
    Delete "$INSTDIR\${PROFILE_ID}.exe"
  ${EndIf}

  ; 计算安装大小 (KB) 并写入“已安装的应用”卸载信息
  ${GetSize} "$INSTDIR" "/S=0K" $0 $1 $2
  IntFmt $0 "0x%08X" $0

  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayName" "${APP_NAME} · ${APP_EN_NAME}"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayVersion" "${APP_VERSION}"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "Publisher" "${APP_PUBLISHER}"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "DisplayIcon" "$INSTDIR\${APP_EXE},0"
  WriteRegStr HKCU "${UNINSTALL_KEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegStr HKCU "${UNINSTALL_KEY}" "QuietUninstallString" '"$INSTDIR\Uninstall.exe" /S'
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "NoRepair" 1
  WriteRegDWORD HKCU "${UNINSTALL_KEY}" "EstimatedSize" "$0"
SectionEnd

Section "创建桌面快捷方式" SecDesktop
  SetOutPath "$INSTDIR"
  CreateShortcut "$DESKTOP\${APP_NAME}.lnk" "$INSTDIR\${APP_EXE}" "" "$INSTDIR\${APP_EXE}" 0
SectionEnd

Section "创建开始菜单快捷方式" SecStartMenu
  SetOutPath "$INSTDIR"
  CreateDirectory "$SMPROGRAMS\${APP_NAME}"
  CreateShortcut "$SMPROGRAMS\${APP_NAME}\${APP_NAME}.lnk" "$INSTDIR\${APP_EXE}" "" "$INSTDIR\${APP_EXE}" 0
  CreateShortcut "$SMPROGRAMS\${APP_NAME}\卸载 ${APP_NAME}.lnk" "$INSTDIR\Uninstall.exe" "" "$INSTDIR\Uninstall.exe" 0
SectionEnd

Section /o "开机自动启动（可选）" SecAutoStart
  WriteRegStr HKCU "${RUN_KEY}" "${APP_EN_NAME}" '"$INSTDIR\${APP_EXE}" --minimized'
SectionEnd

Section "Uninstall"
  Call un.CloseRunningPawside

  Delete "$INSTDIR\${APP_EXE}"
  Delete "$INSTDIR\paw.exe"
  Delete "$INSTDIR\WebView2Loader.dll"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"

  Delete "$DESKTOP\${APP_NAME}.lnk"
  Delete "$SMPROGRAMS\${APP_NAME}\${APP_NAME}.lnk"
  Delete "$SMPROGRAMS\${APP_NAME}\卸载 ${APP_NAME}.lnk"
  RMDir "$SMPROGRAMS\${APP_NAME}"

  DeleteRegValue HKCU "${RUN_KEY}" "${APP_EN_NAME}"
  DeleteRegKey HKCU "${UNINSTALL_KEY}"

  IfSilent skip_user_data
  MessageBox MB_YESNO|MB_ICONQUESTION|MB_DEFBUTTON2 "是否同时删除安装版的本地数据？包括偏好设置、换装、陪伴记录和自定义叫声。删除后无法恢复。" IDNO skip_user_data
    DeleteRegKey HKCU "${PREF_KEY}"
    RMDir /r "$LOCALAPPDATA\${APP_EN_NAME}"
    RMDir /r "$LOCALAPPDATA\${PROFILE_ID}"
  skip_user_data:
SectionEnd

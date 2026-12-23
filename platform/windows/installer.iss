; 資料助秘眼動查詢遊戲 Windows 安裝程式（Inno Setup 6）
; 用法：ISCC /DAppVersion=0.1.0 installer.iss
; 安裝到使用者資料夾，不需系統管理員權限；程式內更新會用 /SILENT 覆蓋安裝並自動重開。

#ifndef AppVersion
  #define AppVersion "0.1.0"
#endif
#define AppName "資料助秘眼動查詢遊戲"
#define AppExe "ZMSEyeGlobe.exe"

[Setup]
AppId={{D077079D-6C70-4962-982C-61F6D686E74A}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=吳玉柱 先生 與 Claude AI Opus 5.6
AppPublisherURL=https://achir1015.github.io/zms-eyeglobe/
AppSupportURL=https://github.com/achir1015/zms-eyeglobe
AppUpdatesURL=https://github.com/achir1015/zms-eyeglobe/releases
DefaultDirName={localappdata}\Programs\ZMSEyeGlobe
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\..\..\build\release
OutputBaseFilename=ZMSEyeGlobe-Setup
SetupIconFile=..\icon.ico
UninstallDisplayIcon={app}\{#AppExe}
UninstallDisplayName={#AppName}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=force
RestartApplications=no
VersionInfoVersion={#AppVersion}.0
VersionInfoProductName={#AppName}
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
Name: "cht"; MessagesFile: "ChineseTraditional.isl"

[Tasks]
Name: "desktopicon"; Description: "建立桌面捷徑"; GroupDescription: "其他工作："

[Files]
Source: "..\..\..\build\windows\{#AppExe}"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\..\..\build\windows\*.dll"; DestDir: "{app}"; Flags: ignoreversion
; 管理伺服器（帳號、權限、學習紀錄存在 MariaDB；Quest 從區網連線）
Source: "..\..\server\dist\ZMSGlobeServer\*"; DestDir: "{app}\server"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{group}\資料助秘眼動查詢管理伺服器"; Filename: "{app}\server\ZMSGlobeServer.exe"
Name: "{group}\解除安裝 {#AppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon
Name: "{autodesktop}\眼動查詢管理伺服器"; Filename: "{app}\server\ZMSGlobeServer.exe"; Tasks: desktopicon

[UninstallRun]
; 只停止裝在本程式資料夾裡的伺服器與資料庫（不影響其他資料助秘系統的 MariaDB）
Filename: "powershell.exe"; Parameters: "-NoProfile -Command ""Get-CimInstance Win32_Process | Where-Object {{ $_.ExecutablePath -like '{app}\server\*' }} | ForEach-Object {{ Stop-Process -Id $_.ProcessId -Force }}"""; Flags: runhidden; RunOnceId: "StopServer"

[Messages]
cht.FinishedLabel=安裝完成。%n%n帳號、成績與資料庫存放在：%n%LOCALAPPDATA%\ZMSGlobeServer%n（更新或解除安裝都不會刪除資料）。%nQuest Pro 要上傳紀錄時，請在電腦開啟「眼動查詢管理伺服器」並讓它開著。

[Run]
; 不加 skipifsilent：程式內更新（/SILENT）完成後也會自動重新開啟
Filename: "{app}\{#AppExe}"; Description: "立即開啟資料助秘眼動查詢遊戲"; Flags: nowait postinstall

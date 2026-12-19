; AnyDeck x64 按当前用户安装，静默安装时由验证脚本单独启动。
[Setup]
AppId=AnyDeck
AppName=AnyDeck
AppVersion={#AppVersion}
AppPublisher=solomanlove
DefaultDirName={localappdata}\Programs\AnyDeck
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayName=AnyDeck
UninstallDisplayIcon={app}\any_deck.exe
SetupIconFile=runner\resources\app_icon.ico
OutputDir=..\build\windows\dist
OutputBaseFilename=AnyDeck-{#AppVersion}-windows-x64-setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ChangesAssociations=yes

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{userprograms}\AnyDeck"; Filename: "{app}\any_deck.exe"; WorkingDir: "{app}"; AppUserModelID: "solomanlove.AnyDeck"

; 只加入“打开方式”列表，保留用户为各文件类型选择的默认程序。
[Registry]
Root: HKCU; Subkey: "Software\Classes\AnyDeck.AndroidPackage"; ValueType: string; ValueData: "AnyDeck Android Package"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\AnyDeck.AndroidPackage\DefaultIcon"; ValueType: string; ValueData: """{app}\any_deck.exe"",0"
Root: HKCU; Subkey: "Software\Classes\AnyDeck.AndroidPackage\shell\open\command"; ValueType: string; ValueData: """{app}\any_deck.exe"" --open-package ""%1"""
Root: HKCU; Subkey: "Software\Classes\.apk\OpenWithProgids"; ValueType: string; ValueName: "AnyDeck.AndroidPackage"; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.apks\OpenWithProgids"; ValueType: string; ValueName: "AnyDeck.AndroidPackage"; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.aab\OpenWithProgids"; ValueType: string; ValueName: "AnyDeck.AndroidPackage"; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.xapk\OpenWithProgids"; ValueType: string; ValueName: "AnyDeck.AndroidPackage"; Flags: uninsdeletevalue

[Run]
Filename: "{app}\any_deck.exe"; WorkingDir: "{app}"; Description: "AnyDeck"; Flags: nowait postinstall skipifsilent

[Code]
// 只移除与本次卸载路径一致的登录项，保留其他安装的偏好。
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  Key, Command: String;
begin
  if CurUninstallStep = usUninstall then begin
    Key := 'Software\Microsoft\Windows\CurrentVersion\Run';
    if RegQueryStringValue(HKCU, Key, 'AnyDeck', Command) and
       (CompareText(Command, ExpandConstant('"{app}\any_deck.exe"')) = 0) then
      RegDeleteValue(HKCU, Key, 'AnyDeck');
  end;
end;

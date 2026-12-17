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

[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{userprograms}\AnyDeck"; Filename: "{app}\any_deck.exe"; WorkingDir: "{app}"

[Run]
Filename: "{app}\any_deck.exe"; WorkingDir: "{app}"; Description: "AnyDeck"; Flags: nowait postinstall skipifsilent

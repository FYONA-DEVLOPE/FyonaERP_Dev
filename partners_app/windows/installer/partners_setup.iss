; FYONA Partners — Windows one-file setup (per-user, no administrator prompt).
#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif
#ifndef OutDir
  #define OutDir "..\..\build\windows\installer"
#endif

[Setup]
AppId={{9F4C2A61-3D7E-4B85-A1C9-6E0B52D7F3A8}
AppName=FYONA Partners
AppVersion={#AppVersion}
AppVerName=FYONA Partners {#AppVersion}
AppPublisher=FYONA
DefaultDirName={localappdata}\Programs\FYONA Partners
DefaultGroupName=FYONA Partners
DisableProgramGroupPage=yes
DisableDirPage=yes
DisableReadyPage=yes
DisableWelcomePage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir={#OutDir}
OutputBaseFilename=FYONA-Partners-Setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\fyona_partners.exe
UninstallDisplayName=FYONA Partners
WizardStyle=modern
Compression=lzma2/ultra64
SolidCompression=yes
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\FYONA Partners"; Filename: "{app}\fyona_partners.exe"
Name: "{autodesktop}\FYONA Partners"; Filename: "{app}\fyona_partners.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\fyona_partners.exe"; Description: "{cm:LaunchProgram,FYONA Partners}"; Flags: nowait postinstall skipifsilent

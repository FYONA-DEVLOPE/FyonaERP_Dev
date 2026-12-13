; FYONA ERP — computer edition, one-file setup (owner 11-12).
; Built in CI from build/windows/x64/runner/Release. Installs for the
; current user only (no administrator prompt), keeps the merchant's data
; (it lives in the user's AppData, not here) when updating or removing.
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
AppId={{2C3F19B7-6FD9-4E23-A9C4-324CD4EABDEB}
AppName=FYONA ERP
AppVersion={#AppVersion}
AppVerName=FYONA ERP {#AppVersion}
AppPublisher=FYONA
DefaultDirName={localappdata}\Programs\FYONA ERP
DefaultGroupName=FYONA ERP
DisableProgramGroupPage=yes
DisableDirPage=yes
DisableReadyPage=yes
DisableWelcomePage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir={#OutDir}
OutputBaseFilename=FYONA-ERP-Setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\fyona_flutter.exe
UninstallDisplayName=FYONA ERP
WizardStyle=modern
; Smallest file: LZMA2 at its strongest, all files as one solid block.
Compression=lzma2/ultra64
SolidCompression=yes
LZMAUseSeparateProcess=yes
LZMANumBlockThreads=4
CloseApplications=yes
RestartApplications=no
; With a certificate (docs/WINDOWS_SIGNING_AR.md): the setup and the
; uninstaller are signed too. ISCC /DSigned "/Sfyona=<sign command> $f"
#ifdef Signed
SignTool=fyona
SignedUninstaller=yes
#endif

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\FYONA ERP"; Filename: "{app}\fyona_flutter.exe"
Name: "{autodesktop}\FYONA ERP"; Filename: "{app}\fyona_flutter.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\fyona_flutter.exe"; Description: "{cm:LaunchProgram,FYONA ERP}"; Flags: nowait postinstall skipifsilent
; An update started from inside FYONA (owner 12-12): the setup runs without
; questions and opens FYONA again by itself when it has finished.
Filename: "{app}\fyona_flutter.exe"; Flags: nowait; Check: StartedByFyona

[Code]
function StartedByFyona: Boolean;
begin
  Result := ExpandConstant('{param:fyonaupdate|0}') = '1';
end;

{ An open FYONA is closed here, before the files are looked at.
  An update started from inside FYONA: FYONA closes itself after starting the
  setup; a copy that is still there is ended. On the Windows 10 and Windows 11
  desktops of the lab the silent setup otherwise stopped at the open program
  (exit code 5), 12-12.
  A setup the merchant opens by hand (owner 13-12): Windows' page «the
  following applications are using files … fyona_flutter» is not shown; FYONA
  is asked to close first, as its own ✕ does, and ended only if it stays. }
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  Code, Tries: Integer;
begin
  Result := '';
  if not StartedByFyona then
  begin
    Exec(ExpandConstant('{sys}\taskkill.exe'), '/IM fyona_flutter.exe', '', SW_HIDE, ewWaitUntilTerminated, Code);
    if Code = 0 then Sleep(3000);
  end;
  for Tries := 1 to 3 do
  begin
    Exec(ExpandConstant('{sys}\taskkill.exe'), '/F /IM fyona_flutter.exe', '', SW_HIDE, ewWaitUntilTerminated, Code);
    if Code <> 0 then Break;  { nothing left to close }
    Sleep(1500);
  end;
  { Lab, Windows 10 desktop, 13-12: an ended FYONA was still leaving when the
    files were replaced («file in use», setup answered 5). Wait until Windows
    no longer lists it (at most 20 seconds) before any file is touched. }
  for Tries := 1 to 40 do
  begin
    Exec(ExpandConstant('{cmd}'), '/C tasklist /FI "IMAGENAME eq fyona_flutter.exe" /NH | find /I "fyona_flutter.exe"', '', SW_HIDE, ewWaitUntilTerminated, Code);
    if Code <> 0 then Break;  { gone }
    Sleep(500);
  end;
end;

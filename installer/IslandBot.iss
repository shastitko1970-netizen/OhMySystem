#define AppExe "island_bot.exe"
#define ReleasePage "https://github.com/shastitko1970-netizen/IslandBot/releases"
[Setup]
AppId={{C9A47965-A649-4214-A423-4B16AA92B081}
AppName=IslandBot
AppVersion={#AppVersion}
AppPublisher=IslandBot contributors
AppPublisherURL=https://github.com/shastitko1970-netizen/IslandBot
AppUpdatesURL={#ReleasePage}
VersionInfoVersion={#AppVersion}.0
DefaultDirName={localappdata}\Programs\IslandBot
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
WizardStyle=modern
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
DisableProgramGroupPage=yes
DisableDirPage=yes
UsePreviousAppDir=no
CloseApplications=no
RestartApplications=no
Compression=lzma2/fast
SolidCompression=yes
OutputDir=..\.tools

#ifdef SmokeTest
Uninstallable=no
CreateUninstallRegKey=no
UsePreviousTasks=no
UsePreviousLanguage=no
OutputBaseFilename=IslandBot-Smoke
#else
OutputBaseFilename=IslandBot-{#AppVersion}-windows-x64-setup
#endif

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

[Files]
; Payload is the identical allowlisted distribution used for the portable ZIP.
Source: "..\dist\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

#ifndef SmokeTest
[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked
[Icons]
Name: "{userprograms}\IslandBot"; Filename: "{app}\{#AppExe}"
Name: "{userdesktop}\IslandBot"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,IslandBot}"; Flags: nowait postinstall skipifsilent

[CustomMessages]
english.Quit=Save your notes and temporary files first. Close IslandBot now to install the update?
russian.Quit=Сначала сохраните заметки и временные файлы. Закрыть IslandBot сейчас для установки обновления?
english.Running=Exit IslandBot through its tray icon, then try again.
russian.Running=Завершите IslandBot через значок в трее и повторите попытку.

[Code]
function IslandWindow(Cls, Name: String): HWND;
  external 'FindWindowW@user32.dll stdcall';
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  W: HWND;
  I: Integer;
begin
  Result := '';
  W := IslandWindow('FLUTTER_RUNNER_WIN32_WINDOW', 'IslandBot');
  if W = 0 then Exit;
  if not WizardSilent then
    if MsgBox(CustomMessage('Quit'), mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
    begin
      { WM_CLOSE runs the normal Dart flush and may be refused during file IO. }
      PostMessage(W, $0010, 0, 0);
      for I := 1 to 80 do
      begin
        Sleep(100);
        if IslandWindow('FLUTTER_RUNNER_WIN32_WINDOW', 'IslandBot') = 0 then Exit;
      end;
    end;
  Result := CustomMessage('Running');
end;

function InitializeUninstall(): Boolean;
begin
  Result := IslandWindow('FLUTTER_RUNNER_WIN32_WINDOW', 'IslandBot') = 0;
  if not Result then SuppressibleMsgBox(CustomMessage('Running'), mbError, MB_OK, IDOK);
end;
#endif

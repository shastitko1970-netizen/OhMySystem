#define AppExe "OhMySystem.exe"
#define ReleasePage "https://github.com/shastitko1970-netizen/OhMySystem/releases"
[Setup]
AppId={{C9A47965-A649-4214-A423-4B16AA92B081}
AppName=Oh My System (OMS)
UninstallDisplayName=Oh My System (OMS) · OhMySystem
AppVersion={#AppVersion}
AppPublisher=Oh My System contributors
AppPublisherURL=https://github.com/shastitko1970-netizen/OhMySystem
AppUpdatesURL={#ReleasePage}
VersionInfoVersion={#FileVersion}
VersionInfoProductVersion={#FileVersion}
VersionInfoProductTextVersion={#AppVersion}
DefaultDirName={localappdata}\Programs\OhMySystem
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
OutputBaseFilename=OhMySystem-Smoke
#else
OutputBaseFilename=OhMySystem-{#AppVersion}-windows-x64-setup
#endif

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "russian"; MessagesFile: "compiler:Languages\Russian.isl"

Name: "ukrainian"; MessagesFile: "compiler:Languages\Ukrainian.isl"

[Files]
; Payload is the identical allowlisted distribution used for the portable ZIP.
Source: "..\dist\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

#ifndef SmokeTest
[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked
Name: "startup"; Description: "{cm:StartAtLogin}"; Flags: unchecked; Check: FirstInstall

[Registry]
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "OhMySystem"; ValueData: """{app}\{#AppExe}"""; Tasks: startup; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: none; ValueName: "OhMySystem"; Flags: uninsdeletevalue

[Icons]
Name: "{userprograms}\Oh My System (OMS)"; Filename: "{app}\{#AppExe}"
Name: "{userdesktop}\Oh My System (OMS)"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExe}"; Parameters: "--migrate-startup"; Flags: runhidden waituntilterminated
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,Oh My System}"; Flags: nowait postinstall skipifsilent

[UninstallRun]
Filename: "{app}\{#AppExe}"; Parameters: "--remove-startup"; Flags: runhidden waituntilterminated; RunOnceId: "RemoveOmsStartup"

[CustomMessages]
english.StartAtLogin=Start Oh My System when I sign in
russian.StartAtLogin=Запускать Oh My System при входе в Windows
ukrainian.StartAtLogin=Запускати Oh My System під час входу у Windows
ukrainian.Quit=Спершу збережіть нотатки й тимчасові файли. Закрити Oh My System для встановлення оновлення?
ukrainian.Running=Закрийте Oh My System через піктограму в області сповіщень і повторіть спробу.
english.Quit=Save your notes and temporary files first. Close Oh My System now to install the update?
russian.Quit=Сначала сохраните заметки и временные файлы. Закрыть Oh My System сейчас для установки обновления?
english.Running=Exit Oh My System through its tray icon, then try again.
russian.Running=Завершите Oh My System через значок в трее и повторите попытку.

[Code]
function FirstInstall(): Boolean;
begin
  Result := not FileExists(ExpandConstant('{app}\{#AppExe}'));
end;
function IslandWindow(Cls, Name: String): HWND;
  external 'FindWindowW@user32.dll stdcall';
function RunningWindow(): HWND;
begin
  Result := IslandWindow('FLUTTER_RUNNER_WIN32_WINDOW', 'Oh My System');
  if Result = 0 then Result := IslandWindow('FLUTTER_RUNNER_WIN32_WINDOW', 'IslandBot');
end;
function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  W: HWND;
  I: Integer;
begin
  Result := '';
  W := RunningWindow();
  if W = 0 then Exit;
  if not WizardSilent then
    if MsgBox(CustomMessage('Quit'), mbConfirmation, MB_YESNO or MB_DEFBUTTON2) = IDYES then
    begin
      { WM_CLOSE runs the normal Dart flush and may be refused during file IO. }
      PostMessage(W, $0010, 0, 0);
      for I := 1 to 80 do
      begin
        Sleep(100);
        if RunningWindow() = 0 then Exit;
      end;
    end;
  Result := CustomMessage('Running');
end;

function InitializeUninstall(): Boolean;
begin
  Result := RunningWindow() = 0;
  if not Result then SuppressibleMsgBox(CustomMessage('Running'), mbError, MB_OK, IDOK);
end;
#endif

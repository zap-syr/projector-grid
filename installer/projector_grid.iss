; A test build passes /DAppName="..." to install side by side with the real
; app: its own folder, uninstall entry and firewall rule name.
#ifndef AppName
#define AppName "Projector Grid"
#endif
#define AppExeName "projector_grid.exe"
#define AppPublisher "Aleksei Vlasov"

[Setup]
AppName={#AppName}
AppVersion={#AppVersion}
AppPublisher={#AppPublisher}
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
; An info page, not LicenseFile: GPL section 9 does not require acceptance to run the program.
InfoBeforeFile=LICENSE.md
OutputDir=installer\output\
OutputBaseFilename=ProjectorGrid_Setup
Compression=lzma
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
WizardStyle=modern
SetupIconFile=windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExeName}
VersionInfoVersion={#AppVersion}
SourceDir=..\

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
; Windows puts the app's icon in a toast's header only for an AUMID that a
; Start menu shortcut carries; both must match DesktopNotificationService.
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExeName}"; AppUserModelID: "ProjectorGrid.ProjectorGrid"; AppUserModelToastActivatorCLSID: "B6C4A1E2-5F3D-4E8A-9C71-2D0F8E6A4B13"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}"; Tasks: desktopicon

[Run]
; Web Access (TCP) and OSC (UDP) listen on ports the user can change, so the
; rule allows the program, not a port. Many machines have firewall
; notifications off and block it silently; where the prompt does show, a
; Cancel leaves a block rule for the exe that outranks any allow rule, so
; that goes first. Windows names the prompt's rules after the exe's
; FileDescription, the same name as ours, so deleting by that name clears
; both and keeps rules an admin added under another name. Sites' show
; networks are usually unidentified, i.e. Public, hence any profile, limited
; to the local subnet.
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall delete rule name=""{#AppName}"" program=""{app}\{#AppExeName}"""; StatusMsg: "Configuring Windows Firewall..."; Flags: runhidden
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall add rule name=""{#AppName}"" dir=in action=allow program=""{app}\{#AppExeName}"" enable=yes profile=any remoteip=localsubnet"; StatusMsg: "Configuring Windows Firewall..."; Flags: runhidden
Filename: "{app}\{#AppExeName}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent
; The update started from the app: a silent install with /RELAUNCH=1 starts the
; app again as the user who ran Setup, not elevated, on the same config folder.
Filename: "{app}\{#AppExeName}"; Parameters: "{code:RelaunchParams}"; Flags: nowait runasoriginaluser; Check: ShouldRelaunch

[UninstallRun]
Filename: "{sys}\netsh.exe"; Parameters: "advfirewall firewall delete rule name=""{#AppName}"" program=""{app}\{#AppExeName}"""; Flags: runhidden; RunOnceId: "RemoveFirewallRule"

[Code]
const
  // Created by the app for as long as it runs (windows/runner/main.cpp).
  RunningMutex = 'ProjectorGridRunning';
  WaitStepMs = 250;
  WaitLimitMs = 60000;

// A silent install (the app's own update) waits for the app to exit instead
// of closing it: the app is still asking about unsaved changes and putting
// the projectors back. After the limit Setup stops and changes nothing.
function InitializeSetup(): Boolean;
var
  Waited: Integer;
  StartedFile: String;
begin
  Result := True;
  // The app starts Setup as the normal user; Setup raises its own permission
  // prompt, and this runs after it is accepted. The app waits for this file
  // before it closes.
  StartedFile := ExpandConstant('{param:STARTED|}');
  if StartedFile <> '' then
    SaveStringToFile(StartedFile, 'started', False);
  if WizardSilent and CheckForMutexes(RunningMutex) then
  begin
    Log('Waiting for Projector Grid to exit');
    Waited := 0;
    while CheckForMutexes(RunningMutex) and (Waited < WaitLimitMs) do
    begin
      Sleep(WaitStepMs);
      Waited := Waited + WaitStepMs;
    end;
    if CheckForMutexes(RunningMutex) then
    begin
      Log('Projector Grid is still running after 60 seconds, Setup stops');
      Result := False;
    end;
  end;
end;

function ShouldRelaunch(): Boolean;
begin
  Result := WizardSilent and (ExpandConstant('{param:RELAUNCH|0}') = '1');
end;

// The restarted app gets the config folder it ran with back; empty for the
// real profile.
function RelaunchParams(Param: String): String;
var
  Dir: String;
begin
  Dir := ExpandConstant('{param:CONFIGDIR|}');
  if Dir = '' then
    Result := ''
  else
    Result := '--config-dir="' + Dir + '"';
end;

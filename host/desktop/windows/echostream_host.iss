[Setup]
AppId={{7B972159-1545-4DEB-A73E-BB86B1952FF4}
AppName=Echostream Host
AppVersion={#HostVersion}
DefaultDirName={autopf}\Echostream Host
DefaultGroupName=Echostream Host
UninstallDisplayIcon={app}\echostream_host.exe
OutputDir={#OutputDir}
OutputBaseFilename=EchostreamHostSetup
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
PrivilegesRequired=admin
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Tasks]
Name: "gamepad"; Description: "Set up gamepad support for streamed games"; Check: GamepadDriverMissing

[Files]
Source: "{#BundleDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#RuntimeDir}\msvcp140.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#RuntimeDir}\vcruntime140.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#RuntimeDir}\vcruntime140_1.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#DriverInstaller}"; DestDir: "{app}\prerequisites"; DestName: "ViGEmBusSetup.exe"; Flags: ignoreversion

[Icons]
Name: "{group}\Echostream Host"; Filename: "{app}\echostream_host.exe"

[Run]
Filename: "{app}\echostream_host.exe"; Description: "Open Echostream Host"; Flags: nowait postinstall skipifsilent runasoriginaluser; Check: CanLaunchHost

[Code]
var
  DriverNeedsRestart: Boolean;

function GamepadDriverMissing: Boolean;
begin
  Result := not RegKeyExists(HKLM, 'SYSTEM\CurrentControlSet\Services\ViGEmBus');
end;

function CanLaunchHost: Boolean;
begin
  Result := not DriverNeedsRestart;
end;

function NeedRestart: Boolean;
begin
  Result := DriverNeedsRestart;
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  ExitCode: Integer;
  Launched: Boolean;
  ErrorText: String;
begin
  if (CurStep <> ssPostInstall) or not WizardIsTaskSelected('gamepad') or
    not GamepadDriverMissing then
    Exit;

  Launched := Exec(ExpandConstant('{app}\prerequisites\ViGEmBusSetup.exe'),
    '/exenoui /qn /norestart', '', SW_HIDE, ewWaitUntilTerminated, ExitCode);
  DriverNeedsRestart := Launched and ((ExitCode = 1641) or (ExitCode = 3010));
  if DriverNeedsRestart then
    Exit;
  if Launched and (ExitCode = 0) and not GamepadDriverMissing then
    Exit;

  ErrorText := Format('Gamepad setup did not complete (code %d). You can retry from Overview in Echostream Host.', [ExitCode]);
  Log(ErrorText);
  if not WizardSilent then
    MsgBox(ErrorText, mbInformation, MB_OK);
end;

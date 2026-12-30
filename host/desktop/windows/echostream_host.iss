[Setup]
AppId={{7B972159-1545-4DEB-A73E-BB86B1952FF4}
AppName=EchoStream Host
AppVersion={#HostVersion}
DefaultDirName={autopf}\EchoStream Host
DefaultGroupName=EchoStream Host
UninstallDisplayIcon={app}\echostream_host.exe
OutputDir={#OutputDir}
OutputBaseFilename=EchoStreamHostSetup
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
Source: "{#BundleDir}\*"; DestDir: "{app}"; Excludes: "\engine\sunshine.exe,\engine\source-revision.txt,\engine\catalog-profile.patch,\engine\scripts\*"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#RuntimeDir}\msvcp140.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#RuntimeDir}\vcruntime140.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#RuntimeDir}\vcruntime140_1.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#DriverInstaller}"; DestDir: "{app}\prerequisites"; DestName: "ViGEmBusSetup.exe"; Flags: ignoreversion
Source: "{#SudoVdaBundle}\nefconc.exe"; Flags: dontcopy
Source: "{#SudoVdaBundle}\sudovda.cat"; Flags: dontcopy
Source: "{#SudoVdaBundle}\sudovda.cer"; Flags: dontcopy
Source: "{#SudoVdaBundle}\SudoVDA.dll"; Flags: dontcopy
Source: "{#SudoVdaBundle}\SudoVDA.inf"; Flags: dontcopy

[Icons]
Name: "{group}\EchoStream Host"; Filename: "{app}\echostream_host.exe"

[InstallDelete]
Type: files; Name: "{app}\engine\sunshine.exe"
Type: files; Name: "{app}\engine\source-revision.txt"
Type: files; Name: "{app}\engine\catalog-profile.patch"

[Run]
Filename: "{app}\echostream_host.exe"; Description: "Open EchoStream Host"; Flags: nowait postinstall skipifsilent runasoriginaluser; Check: CanLaunchHost

[Code]
var
  DriverNeedsRestart: Boolean;

function VirtualDisplayDriverReady: Boolean;
var
  Locator, Services, Devices: Variant;
begin
  Result := False;
  try
    Locator := CreateOleObject('WbemScripting.SWbemLocator');
    Services := Locator.ConnectServer('.', 'root\cimv2');
    Devices := Services.ExecQuery(
      'SELECT DeviceID FROM Win32_PnPEntity WHERE Name = "SudoMaker Virtual Display Adapter" AND ConfigManagerErrorCode = 0');
    Result := Devices.Count > 0;
  except
    Log('Could not check the SudoVDA device status.');
  end;
end;

function InstallDriverCommand(const Tool, Args: String): Boolean;
var
  ExitCode: Integer;
begin
  Result := Exec(Tool, Args, ExpandConstant('{tmp}'), SW_HIDE, ewWaitUntilTerminated, ExitCode) and (ExitCode = 0);
  if not Result then
    Log(Format('SudoVDA setup command failed with code %d.', [ExitCode]));
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var
  CertUtil, Nefcon: String;
begin
  Result := '';
  if VirtualDisplayDriverReady then Exit;

  ExtractTemporaryFile('nefconc.exe');
  ExtractTemporaryFile('sudovda.cat');
  ExtractTemporaryFile('sudovda.cer');
  ExtractTemporaryFile('SudoVDA.dll');
  ExtractTemporaryFile('SudoVDA.inf');
  CertUtil := ExpandConstant('{sys}\certutil.exe');
  Nefcon := ExpandConstant('{tmp}\nefconc.exe');
  if not InstallDriverCommand(CertUtil, '-addstore -f Root "sudovda.cer"') or
    not InstallDriverCommand(CertUtil, '-addstore -f TrustedPublisher "sudovda.cer"') or
    not InstallDriverCommand(Nefcon, '--create-device-node --class-name Display --class-guid "4D36E968-E325-11CE-BFC1-08002BE10318" --hardware-id root\sudomaker\sudovda') or
    not InstallDriverCommand(Nefcon, '--install-driver --inf-path "SudoVDA.inf"') or
    not VirtualDisplayDriverReady then
    Result := 'The required SudoVDA virtual display driver could not be installed.';
end;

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

procedure InstallStreamingAudio;
var
  ExitCode: Integer;
  MessageText: String;
begin
  ExitCode := 1;
  if not Exec(ExpandConstant('{app}\engine\echostream_host_engine.exe'),
    '--install-steam-streaming-speakers', ExpandConstant('{app}\engine'), SW_HIDE,
    ewWaitUntilTerminated, ExitCode) then
    ExitCode := 1;
  case ExitCode of
    0: Exit;
    3010:
      begin
        DriverNeedsRestart := True;
        Exit;
      end;
    2: MessageText := 'Steam Streaming Speakers was not found. Install Steam and run EchoStream Host Setup again to enable phone-only audio.';
  else
    MessageText := 'Steam Streaming Speakers setup did not complete. Setup can finish, but PC speakers may stay audible while streaming.';
  end;
  Log(Format('Streaming audio setup returned %d. %s', [ExitCode, MessageText]));
  if not WizardSilent then
    MsgBox(MessageText, mbInformation, MB_OK);
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  ExitCode: Integer;
  Launched: Boolean;
  ErrorText: String;
begin
  if CurStep <> ssPostInstall then
    Exit;
  InstallStreamingAudio;
  if not WizardIsTaskSelected('gamepad') or not GamepadDriverMissing then
    Exit;

  Launched := Exec(ExpandConstant('{app}\prerequisites\ViGEmBusSetup.exe'),
    '/exenoui /qn /norestart', '', SW_HIDE, ewWaitUntilTerminated, ExitCode);
  if Launched and ((ExitCode = 1641) or (ExitCode = 3010)) then
  begin
    DriverNeedsRestart := True;
    Exit;
  end;
  if Launched and (ExitCode = 0) and not GamepadDriverMissing then
    Exit;

  ErrorText := Format('Gamepad setup did not complete (code %d). You can retry from Overview in EchoStream Host.', [ExitCode]);
  Log(ErrorText);
  if not WizardSilent then
    MsgBox(ErrorText, mbInformation, MB_OK);
end;

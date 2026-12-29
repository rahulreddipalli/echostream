import 'dart:io';

import 'package:path/path.dart' as p;

enum GamepadSupport { unknown, missing, inactive, ready }

class WindowsGamepad {
  static Future<ProcessResult> _run(String script, {Map<String, String>? env}) {
    final powershell = p.join(
      Platform.environment['SystemRoot'] ?? r'C:\Windows',
      'System32',
      'WindowsPowerShell',
      'v1.0',
      'powershell.exe',
    );
    return Process.run(
        powershell,
        [
          '-NoLogo',
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          script,
        ],
        environment: env);
  }

  static Future<GamepadSupport> status() async {
    if (!Platform.isWindows) return GamepadSupport.unknown;
    try {
      final result = await _run(r'''
$ErrorActionPreference = 'Stop'
$driver = Get-CimInstance Win32_SystemDriver -Filter "Name = 'ViGEmBus'"
if ($null -eq $driver) { 'Missing' }
elseif ($driver.Started) { 'Ready' }
else { 'Inactive' }
''');
      if (result.exitCode != 0) return GamepadSupport.unknown;
      return switch (result.stdout.toString().trim()) {
        'Missing' => GamepadSupport.missing,
        'Ready' => GamepadSupport.ready,
        'Inactive' => GamepadSupport.inactive,
        _ => GamepadSupport.unknown,
      };
    } on ProcessException {
      return GamepadSupport.unknown;
    }
  }

  /// Installs the signed driver with a Windows elevation prompt.
  /// Returns whether Windows Setup requested a reboot.
  static Future<bool> install() async {
    if (await status() != GamepadSupport.missing) return false;
    final bundled = File(p.join(p.dirname(Platform.resolvedExecutable),
        'prerequisites', 'ViGEmBusSetup.exe'));
    final temporary = await Directory.systemTemp.createTemp('echo-gamepad-');
    try {
      final result = await _run(r'''
$ErrorActionPreference = 'Stop'
$installer = $env:ECHO_VIGEM_BUNDLED
if (!(Test-Path -LiteralPath $installer -PathType Leaf)) {
  $installer = $env:ECHO_VIGEM_DOWNLOAD
  Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/nefarius/ViGEmBus/releases/download/v1.22.0/ViGEmBus_1.22.0_x64_x86_arm64.exe' -OutFile $installer
}
if ((Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash -ne '89220A7865076B342892F98865F3499FB7C4CFD673159E89D352C360FD014C6A') { exit 2 }
try {
  $setup = Start-Process -FilePath $installer -Verb RunAs -ArgumentList '/exenoui /qn /norestart' -Wait -PassThru
} catch {
  $errorCause = $_.Exception
  while ($null -ne $errorCause) {
    if ($errorCause -is [ComponentModel.Win32Exception] -and $errorCause.NativeErrorCode -eq 1223) { exit 1223 }
    $errorCause = $errorCause.InnerException
  }
  throw
}
exit $setup.ExitCode
''', env: {
        'ECHO_VIGEM_BUNDLED': bundled.path,
        'ECHO_VIGEM_DOWNLOAD': p.join(temporary.path, 'ViGEmBusSetup.exe'),
      });
      return switch (result.exitCode) {
        0 => false,
        1641 || 3010 => true,
        1223 || 1602 => throw StateError('Gamepad setup was cancelled.'),
        2 => throw StateError('The gamepad installer failed verification.'),
        _ => throw StateError(
            'Gamepad setup failed (Windows code ${result.exitCode}).'),
      };
    } finally {
      try {
        await temporary.delete(recursive: true);
      } on FileSystemException {
        // Windows may still be releasing the installer file.
      }
    }
  }
}

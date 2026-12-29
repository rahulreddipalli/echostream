param(
    [string]$Iscc = 'ISCC.exe',
    [string]$Bundle = (Join-Path $PSScriptRoot 'build/windows/x64/runner/Release'),
    [string]$Output = (Join-Path $PSScriptRoot 'build/installer'),
    [string]$SudoVdaBundle
)

$ErrorActionPreference = 'Stop'
$Bundle = (Resolve-Path -LiteralPath $Bundle).Path
foreach ($relative in @('echostream_host.exe', 'data/app.so', 'engine/echostream_host_engine.exe', 'engine/LICENSE', 'engine/SOURCE-NOTICES.md')) {
    if (!(Test-Path -LiteralPath (Join-Path $Bundle $relative) -PathType Leaf)) {
        throw "Missing $relative. Build the Flutter Release bundle and stage the native engine first."
    }
}
$compiler = (Get-Command $Iscc -CommandType Application -ErrorAction Stop).Source
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
$visualStudio = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
$redistRoot = Join-Path $visualStudio 'VC/Redist/MSVC'
$runtime = Get-ChildItem -Path "$redistRoot/*/x64/Microsoft.VC*.CRT/msvcp140.dll" -File |
    Sort-Object { [version]$_.Directory.Parent.Parent.Name } -Descending |
    Select-Object -First 1 -ExpandProperty DirectoryName
if (!$runtime) { throw 'The Visual Studio x64 redistributable files are missing.' }
$staging = New-Item -ItemType Directory -Path $Output -Force
if (!$SudoVdaBundle) { $SudoVdaBundle = Join-Path $staging.FullName 'sudovda' }
# Apollo 0.4.6 Windows release, drivers/sudovda.
$sudovdaHashes = @{
    'nefconc.exe' = '9DBA1F1A9E2B21843C4A0CA6C6FFA9E747250DD6E42C8C14325CA069AD43EA8F'
    'sudovda.cat' = '2F9189DE5604BEC9D86F51640CC540639E394D9AD0F8E689129375E95F2D22F8'
    'sudovda.cer' = '6ACCDCD519F6179D967DB4EAA20ECF25A732BA30E87F4CFFEBC768B2C13C9007'
    'SudoVDA.dll' = '47EE263CB5DE9382C6630A2D7F3DAFEC4A49419F953BEEC869CA5DD0C460FF63'
    'SudoVDA.inf' = 'AD69AC682756F0CF339B081FAC7E6E8159FDF2CA01CA69DF8945C7246C286925'
}
foreach ($file in $sudovdaHashes.Keys) {
    $path = Join-Path $SudoVdaBundle $file
    if (!(Test-Path -LiteralPath $path -PathType Leaf) -or
        (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ne $sudovdaHashes[$file]) {
        throw "Missing or unverified $file. Extract drivers/sudovda from the official Apollo 0.4.6 release and pass -SudoVdaBundle."
    }
}
$SudoVdaBundle = (Resolve-Path -LiteralPath $SudoVdaBundle).Path
$driver = Join-Path $staging.FullName 'ViGEmBusSetup.exe'
if (!(Test-Path -LiteralPath $driver)) {
    $url = 'https://github.com/nefarius/ViGEmBus/releases/download/v1.22.0/ViGEmBus_1.22.0_x64_x86_arm64.exe'
    Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile "$driver.download"
    Move-Item -LiteralPath "$driver.download" -Destination $driver
}
$expectedHash = '89220A7865076B342892F98865F3499FB7C4CFD673159E89D352C360FD014C6A'
if ((Get-FileHash -LiteralPath $driver -Algorithm SHA256).Hash -ne $expectedHash -or
    (Get-AuthenticodeSignature -LiteralPath $driver).Status -ne 'Valid') {
    throw "Driver verification failed. Remove $driver before retrying."
}
$hostVersion = (Select-String -LiteralPath (Join-Path $PSScriptRoot 'pubspec.yaml') -Pattern '^version:\s*([^+\s]+)').Matches[0].Groups[1].Value
$definition = Join-Path $PSScriptRoot 'windows/echostream_host.iss'
& $compiler "/DBundleDir=$Bundle" "/DRuntimeDir=$runtime" "/DOutputDir=$($staging.FullName)" "/DDriverInstaller=$driver" "/DSudoVdaBundle=$SudoVdaBundle" "/DHostVersion=$hostVersion" $definition
if ($LASTEXITCODE -ne 0) { throw "Inno Setup failed with exit code $LASTEXITCODE." }

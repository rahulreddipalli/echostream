param(
    [string]$Iscc = 'ISCC.exe',
    [string]$Bundle = (Join-Path $PSScriptRoot 'build/windows/x64/runner/Release'),
    [string]$Output = (Join-Path $PSScriptRoot 'build/installer')
)

$ErrorActionPreference = 'Stop'
$Bundle = (Resolve-Path -LiteralPath $Bundle).Path
foreach ($relative in @('echostream_host.exe', 'data/app.so', 'engine/sunshine.exe', 'engine/LICENSE', 'engine/source-revision.txt', 'engine/catalog-profile.patch')) {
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
& $compiler "/DBundleDir=$Bundle" "/DRuntimeDir=$runtime" "/DOutputDir=$($staging.FullName)" "/DDriverInstaller=$driver" "/DHostVersion=$hostVersion" $definition
if ($LASTEXITCODE -ne 0) { throw "Inno Setup failed with exit code $LASTEXITCODE." }

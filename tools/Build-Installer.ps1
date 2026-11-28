[CmdletBinding()]
param([string] $ConfigFile = '', [string] $Version = '', [string] $MakeNsis = '')
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$settings = & (Join-Path $PSScriptRoot 'Read-BuildConfig.ps1') -ConfigFile $ConfigFile -Version $Version
if (!$ConfigFile) { $ConfigFile = Join-Path $root 'build.yaml' }
$ConfigFile = (Resolve-Path -LiteralPath $ConfigFile).Path
if (!$MakeNsis) {
    $command = Get-Command makensis.exe -ErrorAction SilentlyContinue
    if ($command) { $MakeNsis = $command.Source }
    else { $MakeNsis = Join-Path ${env:ProgramFiles(x86)} 'NSIS/Bin/makensis.exe' }
}
if (!(Test-Path -LiteralPath $MakeNsis)) { throw 'Install NSIS 3.08 or newer, or specify -MakeNsis.' }
$nsisVersion = & $MakeNsis /VERSION
if ($LASTEXITCODE -ne 0 -or $nsisVersion -notmatch '^v3\.(\d+)' -or [int]$Matches[1] -lt 8) { throw 'NSIS 3.08 or newer (version 3.x) is required.' }
$toolLock = Get-Content -LiteralPath (Join-Path $root 'dependencies/runtime.json') -Raw | ConvertFrom-Json
$toolRoot = Join-Path $root 'build/tools/xmake-3.1.1'
$xmake = Join-Path $toolRoot 'xmake/xmake.exe'
if (!(Test-Path -LiteralPath $xmake)) {
    New-Item -ItemType Directory -Path $toolRoot -Force | Out-Null
    $archive = Join-Path $toolRoot 'xmake.zip'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest -UseBasicParsing -Uri $toolLock.xmake.url -OutFile $archive
    if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $toolLock.xmake.sha256) { throw 'xmake archive hash mismatch.' }
    Expand-Archive -LiteralPath $archive -DestinationPath $toolRoot -Force
}
if ((Get-FileHash -LiteralPath $xmake -Algorithm SHA256).Hash -ne $toolLock.xmake.exeSha256) { throw 'xmake executable hash mismatch.' }
& $xmake f -P (Join-Path $root 'installer') -p windows -a x64 -m release -y
if ($LASTEXITCODE -ne 0) { throw 'Installer native build configuration failed.' }
& $xmake build -P (Join-Path $root 'installer') -y setup-support
if ($LASTEXITCODE -ne 0) { throw 'Installer support build failed.' }
& $xmake build -P (Join-Path $root 'installer') -y setup-tests
if ($LASTEXITCODE -ne 0) { throw 'Installer tests build failed.' }
& $xmake f -P (Join-Path $root 'installer') -p windows -a x86 -m release -y
if ($LASTEXITCODE -ne 0) { throw 'Installer hash configuration failed.' }
& $xmake build -P (Join-Path $root 'installer') -y setup-hash
if ($LASTEXITCODE -ne 0) { throw 'Installer native build failed.' }
& (Join-Path $root 'build/installer/native/x64/InstallerTests.exe')
if ($LASTEXITCODE -ne 0) { throw 'Installer native behavior tests failed.' }
$uv = (Get-Command uv -ErrorAction Stop).Source
& $uv run --locked --project $root python (Join-Path $PSScriptRoot 'generate_installer.py') --config $ConfigFile --version $settings.version
if ($LASTEXITCODE -ne 0) { throw 'Installer payload verification failed.' }
& $MakeNsis /INPUTCHARSET UTF8 ('/DDEFINES=' + (Join-Path $root 'build/installer/defines.nsh')) (Join-Path $root 'installer/setup.nsi')
if ($LASTEXITCODE -ne 0) { throw 'NSIS installer compilation failed.' }
@{ NSIS=$nsisVersion; Xmake=$toolLock.xmake.version; Architecture='Windows x64 support, x86 Unicode NSIS plugin' } |
    ConvertTo-Json | Set-Content -LiteralPath (Join-Path $root 'build/installer/toolchain.json') -Encoding UTF8
$exe = Join-Path $root ("dist/HellishQuart-$($settings.language.code)-$($settings.version)-setup.exe")
Write-Output "Installer: $exe"
Write-Output ('Installer SHA256: ' + (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash)

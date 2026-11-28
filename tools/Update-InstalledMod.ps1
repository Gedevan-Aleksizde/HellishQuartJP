[CmdletBinding()]
param(
    [string] $ConfigFile = '',
    [string] $GameDirectory = 'C:/Program Files (x86)/Steam/steamapps/common/Hellish Quart'
)

$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$settings = & (Join-Path $PSScriptRoot 'Read-BuildConfig.ps1') -ConfigFile $ConfigFile
$source = (Resolve-Path -LiteralPath (Join-Path $root ('dist/' + $settings.package_name))).Path
$game = (Resolve-Path -LiteralPath $GameDirectory).Path.TrimEnd('\')
if (!(Test-Path -LiteralPath (Join-Path $game 'Hellish Quart.exe'))) { throw 'Not the game directory.' }
if ((Get-Item -LiteralPath (Join-Path $game 'UnityPlayer.dll')).VersionInfo.ProductVersion -notlike '2023.2.22f1*') {
    throw 'This package was tested with Unity 2023.2.22f1 only.'
}
if (Get-Process -Name 'Hellish Quart' -ErrorAction SilentlyContinue) { throw 'Close the game before updating.' }

$entries = @(Import-Csv -LiteralPath (Join-Path $source 'HQJP/SHA256.csv'))
$entries += [pscustomobject]@{
    File = 'HQJP/SHA256.csv'
    SHA256 = (Get-FileHash -LiteralPath (Join-Path $source 'HQJP/SHA256.csv')).Hash
}
$changes = @()
foreach ($entry in $entries) {
    $relative = $entry.File.Replace('/', '\')
    if ($relative -notmatch '^(BepInEx\\|HQJP\\|version\.dll$|winhttp\.dll$|doorstop_config\.ini$|\.doorstop_version$|README-HellishQuartJP\.txt$|README\.md$)') {
        throw "Unexpected package file: $relative"
    }
    $from = [IO.Path]::GetFullPath((Join-Path $source $relative))
    $to = [IO.Path]::GetFullPath((Join-Path $game $relative))
    if (!$from.StartsWith($source + '\', [StringComparison]::OrdinalIgnoreCase) -or
        !$to.StartsWith($game + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'Invalid package path.' }
    if ((Get-FileHash -LiteralPath $from).Hash -ne $entry.SHA256) { throw "Package hash mismatch: $relative" }
    $previous = if (Test-Path -LiteralPath $to) { (Get-FileHash -LiteralPath $to).Hash } else { $null }
    if ($previous -ne $entry.SHA256) {
        $changes += [pscustomobject]@{ File = $relative; Source = $from; Target = $to; PreviousHash = $previous; SHA256 = $entry.SHA256 }
    }
}

$backup = Join-Path $root ('bak/distribution/installed-mod-backup-' + (Get-Date -Format 'yyyyMMdd-HHmmss-fff'))
if ($changes.Count) {
    New-Item -ItemType Directory -Path $backup -Force | Out-Null
    foreach ($change in $changes) {
        if ($change.PreviousHash) {
            $saved = Join-Path $backup $change.File
            New-Item -ItemType Directory -Path (Split-Path $saved) -Force | Out-Null
            Copy-Item -LiteralPath $change.Target -Destination $saved
        }
    }
    $changes | Select-Object File, PreviousHash, SHA256 | ConvertTo-Json |
        Set-Content -LiteralPath (Join-Path $backup 'changes.json') -Encoding UTF8
    foreach ($change in $changes) {
        New-Item -ItemType Directory -Path (Split-Path $change.Target) -Force | Out-Null
        Copy-Item -LiteralPath $change.Source -Destination $change.Target -Force
        if ((Get-FileHash -LiteralPath $change.Target).Hash -ne $change.SHA256) {
            throw "Installed file hash mismatch: $($change.File)"
        }
        Write-Output ('Updated ' + $change.File)
    }
}
$version = (Get-Content -LiteralPath (Join-Path $game 'HQJP/version.json') -Raw | ConvertFrom-Json).Version
Write-Output "Installed package verified: $version"
Write-Output "Updated files: $($changes.Count)"
if ($changes.Count) { Write-Output "Previous Mod files: $backup" }

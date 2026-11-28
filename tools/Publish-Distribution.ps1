[CmdletBinding()]
param([string] $ConfigFile = '')
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$settings = & (Join-Path $PSScriptRoot 'Read-BuildConfig.ps1') -ConfigFile $ConfigFile
$package = Join-Path $root ('dist/' + $settings.package_name)
$manifest = Join-Path $package 'HQJP/version.json'
if (!(Test-Path -LiteralPath $manifest)) { throw 'Run Build-Distribution.ps1 first.' }
$version = (Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json).Version
if ($version -notmatch '^[0-9A-Za-z._-]+$') { throw 'Invalid package version.' }
$zip = Join-Path $root ("dist/HellishQuartJP-$version-$($settings.language.code)-Unity2023.2.22-win-x64.zip")
if (!(Test-Path -LiteralPath $zip)) { throw 'Distribution ZIP is missing.' }
foreach ($entry in Import-Csv -LiteralPath (Join-Path $package 'HQJP/SHA256.csv')) {
    $file = [IO.Path]::GetFullPath((Join-Path $package $entry.File))
    if (!$file.StartsWith($package + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'Invalid package path.' }
    if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $entry.SHA256) { throw "Package hash mismatch: $($entry.File)" }
}
Write-Output "Package: $package"
Write-Output "ZIP: $zip"
Write-Output 'Distribution artifacts remain in dist; no additional publication copy is made.'

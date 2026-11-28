[CmdletBinding()]
param([string] $ConfigFile = '', [string] $Version = '', [string] $PoFile = '',
    [string] $ManagedDirectory = 'C:/Program Files (x86)/Steam/steamapps/common/Hellish Quart/Hellish Quart_Data/Managed',
    [string] $UnityEditorDirectory = 'C:/Program Files/Unity/Hub/Editor/2023.2.20f1', [string] $MakeNsis = '')
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$settings = & (Join-Path $PSScriptRoot 'Read-BuildConfig.ps1') -ConfigFile $ConfigFile -Version $Version
if (!$ConfigFile) { $ConfigFile = Join-Path $root 'build.yaml' }
# Both outputs use the same snapshot even if the editable YAML changes during a build.
$snapshot = Join-Path $root 'build/release-config.yaml'
New-Item -ItemType Directory -Path (Split-Path $snapshot) -Force | Out-Null
Copy-Item -LiteralPath (Resolve-Path -LiteralPath $ConfigFile).Path -Destination $snapshot -Force
if (!$PoFile) { $PoFile = $settings.po_file }
& (Join-Path $PSScriptRoot 'Build-Distribution.ps1') -ConfigFile $snapshot -Version $settings.version -PoFile $PoFile -ManagedDirectory $ManagedDirectory -UnityEditorDirectory $UnityEditorDirectory
& (Join-Path $PSScriptRoot 'Build-Installer.ps1') -ConfigFile $snapshot -Version $settings.version -MakeNsis $MakeNsis

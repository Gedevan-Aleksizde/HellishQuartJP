[CmdletBinding()]
param([string] $ConfigFile = '', [string] $Version = '')
$ErrorActionPreference = 'Stop'
$projectRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
if (!$ConfigFile) { $ConfigFile = Join-Path $projectRoot 'build.yaml' }
$ConfigFile = (Resolve-Path -LiteralPath $ConfigFile).Path
$uv = (Get-Command uv -CommandType Application -ErrorAction Stop).Source
$configArgs = @('run','--locked','--project',$projectRoot,'python',(Join-Path $PSScriptRoot 'build_config.py'),'--config',$ConfigFile)
if (![string]::IsNullOrWhiteSpace($Version)) { $configArgs += @('--version',$Version) }
$json = & $uv @configArgs
if ($LASTEXITCODE -ne 0) { throw 'Cannot load YAML build configuration.' }
$json | ConvertFrom-Json

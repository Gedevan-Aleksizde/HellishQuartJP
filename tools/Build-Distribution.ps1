[CmdletBinding()]
param([string] $Version = '',
    [string] $ConfigFile = '',
    [string] $PoFile = '',
    [string] $ManagedDirectory = 'C:/Program Files (x86)/Steam/steamapps/common/Hellish Quart/Hellish Quart_Data/Managed',
    [string] $UnityEditorDirectory = 'C:/Program Files/Unity/Hub/Editor/2023.2.20f1')
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$settings = & (Join-Path $PSScriptRoot 'Read-BuildConfig.ps1') -ConfigFile $ConfigFile -Version $Version
$Version = $settings.version
$language = $settings.language
if (!$ConfigFile) { $ConfigFile = Join-Path $root 'build.yaml' }
$ConfigFile = (Resolve-Path -LiteralPath $ConfigFile).Path
$dependencies = Join-Path $root 'build/dependencies'
$sources = Join-Path $PSScriptRoot 'distribution'
$package = [IO.Path]::GetFullPath((Join-Path $root ('dist/' + $settings.package_name)))
$uv = (Get-Command uv -CommandType Application -ErrorAction Stop).Source
if (!$PoFile) { $PoFile = $settings.po_file }
if (!(Test-Path -LiteralPath $PoFile -PathType Leaf)) { throw 'PO file not found. Use -PoFile to specify the translation source.' }
$PoFile = (Resolve-Path -LiteralPath $PoFile).Path
foreach ($name in @('UnityEngine.CoreModule.dll', 'UnityEngine.dll')) {
    if (!(Test-Path -LiteralPath (Join-Path $ManagedDirectory $name))) { throw "Missing compile reference: $name" }
}
# Validate inputs before replacing the previous distribution.
foreach ($relative in @('tools/build_config.py', 'tools/Read-BuildConfig.ps1', 'pyproject.toml', 'uv.lock', '.python-version', 'tools/catalog.py', 'src/Plugin.cs', 'src/MoCatalog.cs', 'src/FontPatcher.cs', 'LICENSE', 'dependencies/runtime.json')) {
    if (!(Test-Path -LiteralPath (Join-Path $root $relative) -PathType Leaf)) { throw "Missing build input: $relative" }
}
& (Join-Path $PSScriptRoot 'Restore-Dependencies.ps1') -UnityEditorDirectory $UnityEditorDirectory
& $uv sync --locked --project $root
if ($LASTEXITCODE -ne 0) { throw 'uv environment synchronization failed.' }
if (Test-Path -LiteralPath $package) {
    if ($package -ne [IO.Path]::GetFullPath((Join-Path $root ('dist/' + $settings.package_name))) -or
        ((Get-Item -LiteralPath $package).Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        (Get-ChildItem -LiteralPath $package -Recurse -Directory | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint })) {
        throw 'Unsafe build directory.'
    }
    Remove-Item -LiteralPath $package -Recurse -Force
}
$hqjp = Join-Path $package 'HQJP'
$bep = Join-Path $hqjp 'BepInEx'
foreach ($dir in @('BepInEx/core','BepInEx/plugins','BepInEx/patchers','BepInEx/config','Mono','Translations','Licenses','Sources')) {
    New-Item -ItemType Directory -Path (Join-Path $hqjp $dir) -Force | Out-Null
}
$dependencyLock = Get-Content -LiteralPath (Join-Path $root 'dependencies/runtime.json') -Raw | ConvertFrom-Json
foreach ($name in $dependencyLock.bepinexAssemblies) { Copy-Item -LiteralPath (Join-Path $dependencies ('BepInEx/core/' + $name)) -Destination (Join-Path $bep 'core') }
Copy-Item -LiteralPath (Join-Path $dependencies 'DEPENDENCIES.json') -Destination (Join-Path $hqjp 'DEPENDENCIES.json')
foreach ($file in $dependencyLock.mono.files) { Copy-Item -LiteralPath (Join-Path $dependencies ('Mono/' + $file.name)) -Destination (Join-Path $hqjp 'Mono') }
foreach ($name in @('version.dll','winhttp.dll')) { Copy-Item -LiteralPath (Join-Path $dependencies 'winhttp.dll') -Destination (Join-Path $package $name) }
Copy-Item -LiteralPath (Join-Path $dependencies '.doorstop_version') -Destination $package
$ini = Get-Content -LiteralPath (Join-Path $dependencies 'doorstop_config.ini') -Raw
$ini = [regex]::Replace($ini, '(?m)^target_assembly\s*=.*$', 'target_assembly=HQJP\BepInEx\core\BepInEx.Preloader.dll')
$ini = [regex]::Replace($ini, '(?m)^dll_search_path_override\s*=.*$', 'dll_search_path_override=HQJP\Mono;HQJP\BepInEx\core;HQJP\BepInEx\plugins')
$ini | Set-Content -LiteralPath (Join-Path $package 'doorstop_config.ini') -Encoding ASCII
@('[Logging]','UnityLogListening = false','[Logging.Console]','Enabled = false') | Set-Content -LiteralPath (Join-Path $bep 'config/BepInEx.cfg') -Encoding ASCII
@('[Localization]',('LanguageCode = ' + $language.code),('LanguageName = ' + $language.name),('LanguageAliases = ' + ($language.aliases -join '|')),'[Display]',('Font = ' + $language.font),'[Developer]','ExportOnStartup = false') | Set-Content -LiteralPath (Join-Path $bep 'config/hellishquartjp.localization.cfg') -Encoding UTF8
$compiler = Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
$refs = @('BepInEx/core/BepInEx.dll','BepInEx/core/0Harmony.dll','Mono/mscorlib.dll','Mono/netstandard.dll','Mono/System.dll','Mono/System.Core.dll') |
    ForEach-Object { '/reference:' + (Join-Path $hqjp $_) }
$refs += @('UnityEngine.CoreModule.dll','UnityEngine.dll') | ForEach-Object { '/reference:' + (Join-Path $ManagedDirectory $_) }
& $compiler /nologo /noconfig /nostdlib+ /target:library ('/out:' + (Join-Path $bep 'plugins/HellishQuartJP.dll')) $refs (Join-Path $root 'src/MoCatalog.cs') (Join-Path $root 'src/Plugin.cs')
if ($LASTEXITCODE -ne 0) { throw 'Plugin compilation failed.' }
& $compiler /nologo /target:library ('/reference:' + (Join-Path $bep 'core/Mono.Cecil.dll')) ('/out:' + (Join-Path $bep 'patchers/HQJP.FontPatcher.dll')) (Join-Path $root 'src/FontPatcher.cs')
if ($LASTEXITCODE -ne 0) { throw 'Font patcher compilation failed.' }
& $uv run --locked --project $root python (Join-Path $PSScriptRoot 'catalog.py') compile $PoFile (Join-Path $hqjp ('Translations/' + $language.code + '.mo')) --include-fuzzy --config $ConfigFile
if ($LASTEXITCODE -ne 0) { throw 'MO compilation failed.' }
(Get-Content -LiteralPath (Join-Path $sources 'README-Custom.txt') -Raw -Encoding UTF8).Replace('@VERSION@',$Version).Replace('@LANGUAGE_CODE@',$language.code).Replace('@LANGUAGE_NAME@',$language.name).Replace('@FONT_NAME@',$language.font).Replace('@PACKAGE_NAME@',$settings.package_name) | Set-Content -LiteralPath (Join-Path $package 'README-HellishQuartJP.txt') -Encoding UTF8
(Get-Content -LiteralPath (Join-Path $sources 'README-Package.md') -Raw -Encoding UTF8).Replace('@VERSION@',$Version).Replace('@LANGUAGE_CODE@',$language.code).Replace('@LANGUAGE_NAME@',$language.name).Replace('@FONT_NAME@',$language.font).Replace('@PACKAGE_NAME@',$settings.package_name) | Set-Content -LiteralPath (Join-Path $package 'README.md') -Encoding UTF8
Copy-Item -LiteralPath (Join-Path $sources 'NOTICE-Custom.txt') -Destination (Join-Path $hqjp 'THIRD-PARTY-NOTICES.txt')
foreach ($name in @('BepInEx-MIT.txt','Doorstop-LGPL-2.1.txt','MonoMod-MIT.txt','HarmonyX-MIT.txt','Harmony-MIT.txt','Mono.Cecil-MIT.txt','Mono-LICENSE.txt')) {
    Copy-Item -LiteralPath (Join-Path $sources ('licenses/' + $name)) -Destination (Join-Path $hqjp 'Licenses')
}
Copy-Item -LiteralPath (Join-Path $root 'LICENSE') -Destination (Join-Path $hqjp 'Licenses/HellishQuartJP-Apache-2.0.txt')
Copy-Item -LiteralPath (Join-Path $dependencies 'UnityDoorstop-4.6.0-source.zip') -Destination (Join-Path $hqjp 'Sources')
Get-ChildItem -LiteralPath (Join-Path $root 'src') -Filter *.cs | Copy-Item -Destination (Join-Path $hqjp 'Sources')
@{ Package='HellishQuartJP'; Version=$Version; PluginVersion='2.1.0'; LanguageCode=$language.code; LanguageName=$language.name; OS='Windows x64';
    GameBuildTested='26432078'; UnityPlayerTested='2023.2.22f1'; BepInEx='5.4.23.6'; Doorstop='4.6.0';
    UsesXUnity=$false; CatalogFormat='GNU MO'; Catalog=('HQJP/Translations/' + $language.code + '.mo'); PrivateLoader='HQJP/BepInEx';
    UnityEngineReplacementDLLs=$false; MonoClassLibraries='Unity Editor 2023.2.20f1 / unityjit-win32'; OnlineTranslation=$false
} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $hqjp 'version.json') -Encoding UTF8
$files = @(Get-ChildItem -LiteralPath $package -Recurse -File)
if ($files | Where-Object { $_.Name -match 'XUnity|AutoTranslator|UnityEngine.*\.dll|Assembly-CSharp|Diagnostics|Smoke|TestIsolation' -or $_.Extension -in @('.log','.es3','.po','.tsv') }) { throw 'Forbidden dependency or test artifact in release.' }
$rows = @($files | Sort-Object FullName | ForEach-Object { [pscustomobject]@{ File=$_.FullName.Substring($package.Length+1).Replace('\','/'); SHA256=(Get-FileHash -LiteralPath $_.FullName).Hash } })
$rows | Export-Csv -LiteralPath (Join-Path $hqjp 'SHA256.csv') -NoTypeInformation -Encoding UTF8
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = Join-Path $root ('dist/' + $settings.zip_name)
if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
$archive = [IO.Compression.ZipFile]::Open($zip,[IO.Compression.ZipArchiveMode]::Create)
try { foreach ($file in Get-ChildItem -LiteralPath $package -Recurse -File) {
    [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive,$file.FullName,($settings.package_name+'/'+$file.FullName.Substring($package.Length+1).Replace('\','/')),[IO.Compression.CompressionLevel]::Optimal) | Out-Null
} } finally { $archive.Dispose() }
Write-Output "Package: $package"
Write-Output "ZIP: $zip"
Write-Output ('ZIP SHA256: '+(Get-FileHash -LiteralPath $zip).Hash)

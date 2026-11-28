[CmdletBinding()]
param([string] $UnityEditorDirectory = 'C:/Program Files/Unity/Hub/Editor/2023.2.20f1')
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$lock = Get-Content -LiteralPath (Join-Path $root 'dependencies/runtime.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$output = Join-Path $root 'build/dependencies'
$properties = '/p:CustomBeforeMicrosoftCommonProps=' + (Join-Path $root 'tools/build/Dependency.props')
$nuget = Join-Path $root 'NuGet.Config'
$preloader = Join-Path $root 'external/BepInEx/BepInEx.Preloader/BepInEx.Preloader.csproj'
Get-Command git,dotnet -CommandType Application -ErrorAction Stop | Out-Null

# Check the Unity inputs before starting a build; never use old vendor DLLs.
$monoRoot = Join-Path $UnityEditorDirectory 'Editor/Data/MonoBleedingEdge/lib/mono/unityjit-win32'
foreach ($file in $lock.mono.files) {
    $source = Join-Path $monoRoot $file.source
    if (!(Test-Path -LiteralPath $source -PathType Leaf)) { throw "Missing Unity $($lock.mono.unityVersion) library: $source" }
    if ((Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -ne $file.sha256) { throw "Unexpected Unity Mono library: $source" }
}

Push-Location -LiteralPath $root
try {
    & git submodule update --init --recursive -- external/BepInEx external/UnityDoorstop
    if ($LASTEXITCODE -ne 0) { throw 'Submodule initialization failed.' }
    foreach ($source in $lock.sources) {
        $sourcePath = Join-Path $root $source.path
        $head = & git -C $sourcePath rev-parse HEAD
        if ($LASTEXITCODE -ne 0 -or $head -ne $source.commit) { throw "Unexpected source commit: $($source.path)" }
        $dirty = & git -C $sourcePath status --porcelain --untracked-files=no
        if ($LASTEXITCODE -ne 0 -or $dirty) { throw "Dependency source has local changes: $($source.path)" }
    }

    # NuGet's content hashes and the resolved transitive versions are committed.
    & dotnet restore $preloader --locked-mode --configfile $nuget $properties --verbosity minimal
    if ($LASTEXITCODE -ne 0) { throw 'Locked NuGet restore failed.' }
    $bepOutput = Join-Path $output 'BepInEx/core'
    & dotnet publish $preloader -c Release --no-restore $properties -o $bepOutput --verbosity minimal
    if ($LASTEXITCODE -ne 0) { throw 'BepInEx source build failed.' }
    foreach ($name in $lock.bepinexAssemblies) {
        if (!(Test-Path -LiteralPath (Join-Path $bepOutput $name))) { throw "Missing rebuilt dependency: $name" }
    }

    # Call xmake directly: upstream build.ps1 does not quote paths with spaces.
    $doorstop = Join-Path $root 'external/UnityDoorstop'
    $toolRoot = Join-Path $root 'build/tools/xmake-3.1.1'
    $xmake = Join-Path $toolRoot 'xmake/xmake.exe'
    if (!(Test-Path -LiteralPath $xmake)) {
        New-Item -ItemType Directory -Path $toolRoot -Force | Out-Null
        $archive = Join-Path $toolRoot 'xmake.zip'
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -UseBasicParsing -Uri $lock.xmake.url -OutFile $archive
        if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $lock.xmake.sha256) { throw 'xmake archive hash mismatch.' }
        Expand-Archive -LiteralPath $archive -DestinationPath $toolRoot -Force
    }
    if ((Get-FileHash -LiteralPath $xmake -Algorithm SHA256).Hash -ne $lock.xmake.exeSha256) { throw 'xmake executable hash mismatch.' }
    Push-Location -LiteralPath $doorstop
    try {
        & $xmake f -p windows -a x64 -m release -y
        if ($LASTEXITCODE -ne 0) { throw 'Doorstop configuration failed. Install Visual Studio C++ tools and Windows SDK.' }
        & $xmake build -y doorstop_x64
        if ($LASTEXITCODE -ne 0) { throw 'Doorstop source build failed.' }
    } finally { Pop-Location }
    $native = Join-Path $doorstop 'build/windows/x64/release'
    Copy-Item -LiteralPath (Join-Path $native 'doorstop.dll') -Destination (Join-Path $output 'winhttp.dll') -Force
    Copy-Item -LiteralPath (Join-Path $native '.doorstop_version') -Destination $output -Force
    Copy-Item -LiteralPath (Join-Path $doorstop 'assets/windows/doorstop_config.ini') -Destination $output -Force
    if ((Get-Content -LiteralPath (Join-Path $output '.doorstop_version') -Raw).Trim() -ne '4.6.0') { throw 'Unexpected rebuilt Doorstop version.' }

    $monoOutput = Join-Path $output 'Mono'
    New-Item -ItemType Directory -Path $monoOutput -Force | Out-Null
    foreach ($file in $lock.mono.files) {
        Copy-Item -LiteralPath (Join-Path $monoRoot $file.source) -Destination (Join-Path $monoOutput $file.name) -Force
    }
    # Supply the exact LGPL source corresponding to the rebuilt native DLL.
    & git -C $doorstop archive --format=zip --prefix=UnityDoorstop/ ('--output=' + (Join-Path $output 'UnityDoorstop-4.6.0-source.zip')) $lock.sources[2].commit
    if ($LASTEXITCODE -ne 0) { throw 'Doorstop source archive creation failed.' }
    Copy-Item -LiteralPath (Join-Path $root 'dependencies/runtime.json') -Destination (Join-Path $output 'DEPENDENCIES.json') -Force
    Write-Output "Dependencies rebuilt from pinned sources: $output"
} finally { Pop-Location }

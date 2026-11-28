$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$scratch = [IO.Path]::GetFullPath((Join-Path $env:TEMP 'hqjp-save-test'))
$game = Join-Path $scratch 'game'
$runtime = Join-Path $game 'HQJP/Runtime'
$save = Join-Path $scratch 'save'
if (!(Test-Path -LiteralPath (Join-Path $save 'HQuart.es3'))) { throw 'Missing isolated save copy.' }
Add-Type -Path (Join-Path $root 'build/dependencies/BepInEx/core/Mono.Cecil.dll')
$core = Join-Path $runtime 'UnityEngine.CoreModule.dll'
$assembly = [Mono.Cecil.AssemblyDefinition]::ReadAssembly($core)
try {
    $method = $assembly.MainModule.GetType('UnityEngine.Application').Methods |
        Where-Object Name -eq 'get_persistentDataPath'
    $method.ImplAttributes = [Mono.Cecil.MethodImplAttributes]::IL
    $method.Body = New-Object Mono.Cecil.Cil.MethodBody($method)
    $il = $method.Body.GetILProcessor()
    $il.Append($il.Create([Mono.Cecil.Cil.OpCodes]::Ldstr, $save))
    $il.Append($il.Create([Mono.Cecil.Cil.OpCodes]::Ret))
    $assembly.Write($core + '.test')
} finally { $assembly.Dispose() }
Move-Item -LiteralPath ($core + '.test') -Destination $core -Force

$refs = @('BepInEx/core/BepInEx.dll', 'BepInEx/core/0Harmony.dll',
    'HQJP/Runtime/mscorlib.dll', 'HQJP/Runtime/netstandard.dll',
    'HQJP/Runtime/System.dll', 'HQJP/Runtime/System.Core.dll',
    'HQJP/Runtime/UnityEngine.CoreModule.dll') | ForEach-Object { '/reference:' + (Join-Path $game $_) }
$refs += '/reference:' + (Join-Path $env:TEMP 'hqjp-investigation/unity-libraries/UnityEngine.dll')
& (Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe') `
    /nologo /noconfig /nostdlib+ /target:library `
    ('/out:' + (Join-Path $game 'BepInEx/plugins/HQJP.SaveDiagnostics.dll')) `
    $refs (Join-Path $PSScriptRoot 'SaveDiagnostics.cs')
if ($LASTEXITCODE -ne 0) { throw 'Save diagnostics compilation failed.' }
Write-Output 'Test-only persistentDataPath redirects all game save operations to the copied save directory.'

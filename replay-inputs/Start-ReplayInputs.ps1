param(
    [ValidateSet('TM2', 'Turbo', 'Both')]
    [string] $Game = 'Both'
)

$ErrorActionPreference = 'Stop'
$output = Join-Path $PSScriptRoot 'bin/1.7.0-cache-recovery'
$decoder = Join-Path $output 'ReplayInputs.exe'
if (!(Test-Path -LiteralPath $decoder)) {
    dotnet build (Join-Path $PSScriptRoot 'ReplayInputs.csproj') -c Release -o $output
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

$openplanetFolders = switch ($Game) {
    'TM2' { 'Openplanet4' }
    'Turbo' { 'OpenplanetTurbo' }
    'Both' { 'Openplanet4'; 'OpenplanetTurbo' }
}

foreach ($folder in $openplanetFolders) {
    $openplanetRoot = Join-Path $env:USERPROFILE $folder
    $legacyStorage = Join-Path $openplanetRoot 'PluginStorage/tm-ghosts2-0.7.2'
    $storage = Join-Path $openplanetRoot 'PluginStorage/slopReplay'
    if (!(Test-Path -LiteralPath (Join-Path $openplanetRoot 'Plugins/slopReplay.op') -PathType Leaf)) {
        if (!(Test-Path -LiteralPath (Join-Path $openplanetRoot 'Plugins/tm-ghosts2-0.7.2.op') -PathType Leaf)) {
            Write-Warning "Install slopReplay.op in $folder/Plugins first."
            continue
        }
        $storage = $legacyStorage
    }
    $watchArgs = "--watch `"$storage`""
    $helperArgs = @($watchArgs)
    if ($folder -eq 'OpenplanetTurbo') {
        $helperArgs += "--serve-turbo `"$storage`""
    }
    $runningHelpers = Get-CimInstance -ClassName Win32_Process -Filter "Name = 'ReplayInputs.exe'"
    foreach ($arguments in $helperArgs) {
        foreach ($instance in $runningHelpers) {
            if (!$instance.CommandLine -or !$instance.CommandLine.Contains($arguments.Split(' ')[0] + ' ')) {
                continue
            }
            $runningStorage = $instance.CommandLine.TrimEnd().TrimEnd('"').Replace('/', '\')
            $sameStorage = $runningStorage.EndsWith($storage, [StringComparison]::OrdinalIgnoreCase)
            $oldStorage = $storage -ne $legacyStorage -and $runningStorage.EndsWith($legacyStorage, [StringComparison]::OrdinalIgnoreCase)
            if ((!$sameStorage -or $instance.ExecutablePath -eq $decoder) -and !$oldStorage) { continue }
            # Each helper holds a per-storage mutex until it exits.
            $previous = Get-Process -Id $instance.ProcessId -ErrorAction SilentlyContinue
            if ($previous -and $previous.Path -eq $instance.ExecutablePath) {
                Stop-Process -InputObject $previous
                if (!$previous.WaitForExit(5000)) { throw 'The previous replay helper did not stop.' }
            }
        }
        Start-Process -FilePath $decoder -ArgumentList $arguments -WindowStyle Hidden
    }
}

param(
    [ValidateSet('TM2', 'Turbo', 'Both')]
    [string] $Game = 'Both'
)

$ErrorActionPreference = 'Stop'
$output = Join-Path $PSScriptRoot 'bin/1.5.5'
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
    $storage = [IO.Path]::GetFullPath((Join-Path $env:USERPROFILE "$folder/PluginStorage/tm-ghosts2-0.7.2"))
    $watchArgs = "--watch `"$storage`""
    $helperArgs = @($watchArgs)
    if ($folder -eq 'OpenplanetTurbo') {
        $helperArgs += "--serve-turbo `"$storage`""
    }
    $runningHelpers = Get-CimInstance -ClassName Win32_Process -Filter "Name = 'ReplayInputs.exe'"
    foreach ($arguments in $helperArgs) {
        foreach ($instance in $runningHelpers) {
            if (!$instance.CommandLine -or $instance.ExecutablePath -eq $decoder -or
                !$instance.CommandLine.TrimEnd().TrimEnd('"').Replace('/', '\').EndsWith($storage, [StringComparison]::OrdinalIgnoreCase) -or
                !$instance.CommandLine.Contains($arguments.Split(' ')[0] + ' ')) {
                continue
            }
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

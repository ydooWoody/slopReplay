param(
    [ValidateSet('TM2', 'Turbo', 'Both')]
    [string] $Game = 'Both'
)

$ErrorActionPreference = 'Stop'
$output = Join-Path $PSScriptRoot 'bin/1.2.1'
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
    $storage = Join-Path $env:USERPROFILE "$folder/PluginStorage/tm-ghosts2-0.7.2"
    Start-Process -FilePath $decoder -ArgumentList "--watch `"$storage`"" -WindowStyle Hidden
    if ($folder -eq 'OpenplanetTurbo') {
        $serverArgs = "--serve-turbo `"$storage`""
        foreach ($instance in Get-CimInstance -ClassName Win32_Process -Filter "Name = 'ReplayInputs.exe'") {
            if (!$instance.CommandLine -or $instance.ExecutablePath -eq $decoder -or
                !$instance.CommandLine.TrimEnd().EndsWith(" $serverArgs", [StringComparison]::OrdinalIgnoreCase)) {
                continue
            }
            # The Turbo converter owns a per-storage mutex. Release it before starting the upgraded server.
            $oldServer = Get-Process -Id $instance.ProcessId -ErrorAction SilentlyContinue
            if ($oldServer -and $oldServer.Path -eq $instance.ExecutablePath) {
                Stop-Process -InputObject $oldServer
                if (!$oldServer.WaitForExit(5000)) { throw 'The previous Turbo replay helper did not stop.' }
            }
        }
        Start-Process -FilePath $decoder -ArgumentList $serverArgs -WindowStyle Hidden
    }
}

param(
    [ValidateSet('TM2', 'Turbo', 'Both')]
    [string] $Game = 'Both'
)

$ErrorActionPreference = 'Stop'
$output = Join-Path $PSScriptRoot 'bin/1.2'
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
        Start-Process -FilePath $decoder -ArgumentList "--serve-turbo `"$storage`"" -WindowStyle Hidden
    }
}

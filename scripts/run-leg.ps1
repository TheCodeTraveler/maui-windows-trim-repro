# Publishes the app with a leg's properties, runs it and asserts the result. It deletes the leg's old output first,
# so a stale results.json from an earlier run can never be read. CI and the README run this same script.
param(
    [Parameter(Mandatory)][ValidateSet('control', 'control-legacy', 'bug-default', 'bug-legacy', 'fix-default', 'fix-legacy')][string]$Leg
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent

$properties = @{
    'control'        = @{ Trim = 'false'; Legacy = 'false'; Workaround = 'false' }
    'control-legacy' = @{ Trim = 'false'; Legacy = 'true';  Workaround = 'false' }
    'bug-default'    = @{ Trim = 'true';  Legacy = 'false'; Workaround = 'false' }
    'bug-legacy'     = @{ Trim = 'true';  Legacy = 'true';  Workaround = 'false' }
    'fix-default'    = @{ Trim = 'true';  Legacy = 'false'; Workaround = 'true' }
    'fix-legacy'     = @{ Trim = 'true';  Legacy = 'true';  Workaround = 'true' }
}[$Leg]

$publishDirectory = Join-Path $root "artifacts/publish/$Leg"
$resultsPath = Join-Path $root "artifacts/results/$Leg.json"
$logPath = Join-Path $root "artifacts/logs/$Leg.publish.log"
foreach ($path in $publishDirectory, $resultsPath, $logPath) { Remove-Item $path -Recurse -Force -ErrorAction SilentlyContinue }
New-Item -ItemType Directory -Force (Split-Path $resultsPath), (Split-Path $logPath) | Out-Null

dotnet publish (Join-Path $root 'MauiWindowsTrimRepro.csproj') -c Release `
    "-p:Trim=$($properties.Trim)" "-p:Legacy=$($properties.Legacy)" "-p:Workaround=$($properties.Workaround)" `
    -o $publishDirectory 2>&1 | Tee-Object -FilePath $logPath
if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed with exit code $LASTEXITCODE." }

$env:REPRO_RESULTS = $resultsPath
$app = Start-Process -FilePath (Join-Path $publishDirectory 'MauiWindowsTrimRepro.exe') -PassThru
if (-not $app.WaitForExit(120000)) {
    Stop-Process -Id $app.Id -Force
    Write-Host '::error::The app did not exit within 120 seconds.'
    exit 1
}
Write-Host "App exit code: $($app.ExitCode)"

& (Join-Path $PSScriptRoot 'assert-results.ps1') -Leg $Leg -Results $resultsPath -PublishLog $logPath
exit $LASTEXITCODE

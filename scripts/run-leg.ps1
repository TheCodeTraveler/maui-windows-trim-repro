# Builds the app with a leg's properties, runs it and asserts the result. Build deletes the leg's old output first and
# Run deletes the old results first, so a stale results.json can never be read. -Phase defaults to all three, which is
# what the README runs; CI runs each phase as its own step so a build failure is not reported as a run failure.
param(
    [Parameter(Mandatory)][ValidateSet('control', 'control-legacy', 'bug-default', 'bug-legacy', 'fix-default', 'fix-legacy')][string]$Leg,
    [ValidateSet('All', 'Build', 'Run', 'Assert')][string]$Phase = 'All'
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
$runsBuild = $Phase -in 'All', 'Build'
$runsRun = $Phase -in 'All', 'Run'
$runsAssert = $Phase -in 'All', 'Assert'

if ($runsBuild) {
    foreach ($path in $publishDirectory, $logPath) { Remove-Item $path -Recurse -Force -ErrorAction SilentlyContinue }
    New-Item -ItemType Directory -Force (Split-Path $logPath) | Out-Null

    dotnet publish (Join-Path $root 'MauiWindowsTrimRepro.csproj') -c Release `
        "-p:Trim=$($properties.Trim)" "-p:Legacy=$($properties.Legacy)" "-p:Workaround=$($properties.Workaround)" `
        -o $publishDirectory 2>&1 | Tee-Object -FilePath $logPath
    if ($LASTEXITCODE -ne 0) { throw "dotnet publish failed with exit code $LASTEXITCODE." }

    $assemblies = 'Microsoft.Maui.Controls.dll', 'Microsoft.WinUI.dll', 'WinRT.Runtime.dll', 'Microsoft.Windows.SDK.NET.dll'
    $lines = @("### Build versions ($Leg)", '', '| Assembly | FileVersion | Size (bytes) |', '|---|---|---|')
    foreach ($name in $assemblies) {
        $file = Get-Item (Join-Path $publishDirectory $name) -ErrorAction SilentlyContinue
        if ($file) { $lines += "| $name | $($file.VersionInfo.FileVersion) | $($file.Length) |" }
        else { $lines += "| $name | not found | |" }
    }
    $coreLib = Get-Item (Join-Path $publishDirectory 'System.Private.CoreLib.dll') -ErrorAction SilentlyContinue
    $lines += "| System.Private.CoreLib.dll | $(if ($coreLib) { $coreLib.VersionInfo.FileVersion } else { 'not found' }) | $(if ($coreLib) { $coreLib.Length }) |"
    $assets = Join-Path $root 'obj/project.assets.json'
    if (Test-Path $assets) {
        $libraries = (Get-Content $assets -Raw | ConvertFrom-Json).libraries.PSObject.Properties.Name
        $lines += '', 'Resolved packages:', ''
        foreach ($package in 'Microsoft.WindowsAppSDK/', 'Microsoft.Maui.Controls/') {
            foreach ($match in @($libraries | Where-Object { $_.StartsWith($package, [System.StringComparison]::OrdinalIgnoreCase) })) { $lines += "- $match" }
        }
    }
    $lines | Write-Host
    if ($env:GITHUB_STEP_SUMMARY) { $lines + '' | Add-Content -Path $env:GITHUB_STEP_SUMMARY }
}

if ($runsRun) {
    Remove-Item $resultsPath -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force (Split-Path $resultsPath) | Out-Null

    $env:REPRO_RESULTS = $resultsPath
    $app = Start-Process -FilePath (Join-Path $publishDirectory 'MauiWindowsTrimRepro.exe') -PassThru
    if (-not $app.WaitForExit(120000)) {
        Stop-Process -Id $app.Id -Force
        Write-Host '::error::The app did not exit within 120 seconds.'
        exit 1
    }
    Write-Host "App exit code: $($app.ExitCode)"
}

if ($runsAssert) {
    & (Join-Path $PSScriptRoot 'assert-results.ps1') -Leg $Leg -Results $resultsPath -PublishLog $logPath
    exit $LASTEXITCODE
}

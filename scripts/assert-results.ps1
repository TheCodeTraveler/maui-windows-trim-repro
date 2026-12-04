# Compares a leg's results.json with what that leg must show, writes an expected-vs-observed table to the job
# summary and exits 1 on any mismatch. A missing file or "ran": false fails, so a leg cannot pass without running.
param(
    [Parameter(Mandatory)][string]$Leg,
    [Parameter(Mandatory)][string]$Results,
    [string]$PublishLog
)

$ErrorActionPreference = 'Stop'

$itemProperties = 'Container', 'FormsDataTemplate', 'Item', 'ItemHeight', 'ItemSpacing', 'ItemWidth', 'MauiContext'
$groupProperties = 'FooterItemTemplateContext', 'HeaderItemTemplateContext', 'Items'

$legs = @{
    'control-legacy' = @{ Config = 'trim=none;legacy=true;workaround=false'; Describe = 'No trimming, legacy CollectionView handler'; Switch = 'False' }
    'control'        = @{ Config = 'trim=none;legacy=false;workaround=false'; Describe = 'No trimming'; Switch = 'unset' }
    'bug-default'    = @{ Config = 'trim=full;legacy=false;workaround=false'; Describe = 'TrimMode=full, default handlers (CarouselView is always the legacy handler)'; Switch = 'unset' }
    'bug-legacy'     = @{ Config = 'trim=full;legacy=true;workaround=false'; Describe = 'TrimMode=full, legacy CollectionView handler'; Switch = 'False' }
    'fix-default'    = @{ Config = 'trim=full;legacy=false;workaround=true'; Describe = 'TrimMode=full, default handlers, DynamicDependency roots'; Switch = 'unset' }
    'fix-legacy'     = @{ Config = 'trim=full;legacy=true;workaround=true'; Describe = 'TrimMode=full, legacy CollectionView handler, DynamicDependency roots'; Switch = 'False' }
}
if (-not $legs.ContainsKey($Leg)) { throw "Unknown leg '$Leg'." }
$expectedLeg = $legs[$Leg]

$rows = [System.Collections.Generic.List[object]]::new()
function Check([string]$What, [string]$Expected, [string]$Observed, [bool]$Ok) {
    $rows.Add([pscustomobject]@{ What = $What; Expected = $Expected; Observed = $Observed; Ok = $Ok })
}

if (-not (Test-Path $Results)) {
    Check 'results.json written by the app' 'exists' 'missing (the app did not run to completion)' $false
}
else {
    $r = Get-Content $Results -Raw | ConvertFrom-Json
    Write-Host "C10-MARKER leg=$Leg $($r | ConvertTo-Json -Compress)"
    Check 'app ran' 'true' "$($r.ran)" ($r.ran -eq $true)
    Check 'build configuration' $expectedLeg.Config "$($r.config)" ($r.config -eq $expectedLeg.Config)
    Check 'CollectionView2 runtime switch' $expectedLeg.Switch "$($r.collectionView2Switch)" ($r.collectionView2Switch -eq $expectedLeg.Switch)

    $itemKept = @($r.itemTemplateContextProperties)
    $groupKept = @($r.groupTemplateContextProperties)

    $keptBySetEquality = {
        param([string[]]$Expected, [string[]]$Observed)
        $null -eq (Compare-Object $Expected $Observed -CaseSensitive)
    }
    $bugItemSignature = & $keptBySetEquality @('Item') $itemKept
    $bugItemExpected = 'Item'

    switch ($Leg) {
        { $_ -in 'control', 'control-legacy', 'fix-default', 'fix-legacy' } {
            Check 'ItemTemplateContext properties kept' ($itemProperties -join ', ') ($itemKept -join ', ') (& $keptBySetEquality $itemProperties $itemKept)
            Check 'GroupTemplateContext properties kept' ($groupProperties -join ', ') ($groupKept -join ', ') (& $keptBySetEquality $groupProperties $groupKept)
            Check 'CarouselView items realized' '> 0' "$($r.carousel)" ($r.carousel -gt 0)
            Check 'CollectionView items realized' '> 0' "$($r.collection)" ($r.collection -gt 0)
            if ($Leg -in 'fix-legacy', 'fix-default', 'control', 'control-legacy') {
                Check 'Grouped CollectionView items realized' '> 0' "$($r.grouped)" ($r.grouped -gt 0)
            }
        }
        'bug-default' {
            Check 'ItemTemplateContext properties kept' $bugItemExpected ($itemKept -join ', ') $bugItemSignature
            Check 'CarouselView items realized' '0 (bug)' "$($r.carousel)" ($r.carousel -eq 0)
            Check 'Grouped CollectionView items realized' '> 0' "$($r.grouped)" ($r.grouped -gt 0)
            Check 'CollectionView items realized (CollectionView2 does not bind by reflection)' '> 0' "$($r.collection)" ($r.collection -gt 0)
        }
        'bug-legacy' {
            Check 'ItemTemplateContext properties kept' $bugItemExpected ($itemKept -join ', ') $bugItemSignature
            Check 'GroupTemplateContext.Items kept' 'removed' ($groupKept -join ', ') (($groupKept -notcontains 'Items') -and ($groupKept -notcontains '<type removed>'))
            Check 'CarouselView items realized' '0 (bug)' "$($r.carousel)" ($r.carousel -eq 0)
            Check 'CollectionView items realized' '0 (bug)' "$($r.collection)" ($r.collection -eq 0)
            Check 'Grouped CollectionView items realized' '0 (bug)' "$($r.grouped)" ($r.grouped -eq 0)
        }
    }

    if ($Leg -like 'bug-*') {
        if ($PublishLog -and (Test-Path $PublishLog)) {
            $trimWarnings = @(Select-String -Path $PublishLog -Pattern 'warning IL\d+' | ForEach-Object { $_.Line.Trim() } | Sort-Object -Unique)
            $trimWarnings | ForEach-Object { Write-Host "  $_" }
            $namingWarnings = @($trimWarnings | Where-Object { $_ -match 'ItemTemplateContext|GroupTemplateContext' })
            Check 'trim warnings naming ItemTemplateContext or GroupTemplateContext' '0' "$($namingWarnings.Count)" ($namingWarnings.Count -eq 0)
            if ($Leg -eq 'bug-legacy') {
                Check 'trim warnings in the publish log (warning ILnnnn)' '0' "$($trimWarnings.Count)" ($trimWarnings.Count -eq 0)
            }
        }
        else {
            Check 'publish log present' 'exists' 'missing' $false
        }
    }
}

$passed = -not ($rows | Where-Object { -not $_.Ok })
$lines = @("### Leg ``$Leg``: $($expectedLeg.Describe)", '', '| Check | Expected | Observed | Result |', '|---|---|---|---|')
foreach ($row in $rows) {
    $mark = if ($row.Ok) { 'ok' } else { 'FAIL' }
    $lines += "| $($row.What) | $($row.Expected) | $($row.Observed) | $mark |"
}
$lines += ''
$lines += if ($passed) { "**Leg ${Leg}: as expected.**" } else { "**Leg ${Leg}: NOT as expected.**" }
$lines | ForEach-Object { Write-Host $_ }
if ($env:GITHUB_STEP_SUMMARY) { $lines | Add-Content -Path $env:GITHUB_STEP_SUMMARY }

if (-not $passed) { exit 1 }

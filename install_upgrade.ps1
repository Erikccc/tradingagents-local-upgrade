param(
    [string]$TargetWorkRoot = "",
    [switch]$WhatIfOnly
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$UpgradeRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
if ([string]::IsNullOrWhiteSpace($TargetWorkRoot)) {
    $TargetWorkRoot = (Get-Location).Path
}
$TargetWorkRoot = (Resolve-Path $TargetWorkRoot).Path

$RequiredSourceDirs = @("scripts", "config", "docs")
foreach ($dir in $RequiredSourceDirs) {
    $sourceDir = Join-Path $UpgradeRoot $dir
    if (-not (Test-Path $sourceDir)) {
        throw "Upgrade source directory not found: $sourceDir"
    }
}

$TradingAgentsDir = Join-Path $TargetWorkRoot "TradingAgents"
if (-not (Test-Path $TradingAgentsDir)) {
    Write-Warning "TradingAgents upstream repo was not found at: $TradingAgentsDir"
    Write-Warning "Clone TauricResearch/TradingAgents into the target work root before running full agents."
}

$CopyMap = @(
    @{ Source = "scripts"; Target = "scripts" },
    @{ Source = "config"; Target = "config" },
    @{ Source = "docs"; Target = "notes" }
)

Write-Host "Upgrade root: $UpgradeRoot"
Write-Host "Target work root: $TargetWorkRoot"
Write-Host ""

foreach ($item in $CopyMap) {
    $sourceDir = Join-Path $UpgradeRoot $item.Source
    $targetDir = Join-Path $TargetWorkRoot $item.Target
    Write-Host "Copy $($item.Source) -> $($item.Target)"
    if (-not $WhatIfOnly) {
        New-Item -ItemType Directory -Force -Path $targetDir | Out-Null
        Get-ChildItem -Path $sourceDir -File | ForEach-Object {
            Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $targetDir $_.Name) -Force
        }
    }
}

$RuntimeDirs = @("logs", "cache", "memory")
foreach ($dir in $RuntimeDirs) {
    $targetDir = Join-Path $TargetWorkRoot $dir
    Write-Host "Ensure runtime dir: $dir"
    if (-not $WhatIfOnly) {
        New-Item -ItemType Directory -Force -Path $targetDir | Out-Null
    }
}

Write-Host ""
if ($WhatIfOnly) {
    Write-Host "Dry run complete. No files were copied."
} else {
    Write-Host "Upgrade installed."
    Write-Host "Try:"
    Write-Host "  .\scripts\run_daily_scanner.ps1 -Theme memory_storage -AnalysisDate 2026-07-01 -TopN 6"
}

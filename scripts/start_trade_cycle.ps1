param(
    [string]$Ticker,
    [string]$CycleId = "",
    [string]$InitialReport = "",
    [string]$ActionPlan = "",
    [string]$EntryDate,
    [string]$EntryPrice = "",
    [string]$EntryNote = "",
    [string]$Side = "long",
    [string]$PositionSize = "",
    [string]$Horizon = "2w",
    [string]$Style = "short_trade",
    [string]$Thesis = "",
    [string]$VenvPython = "",
    [string]$RepoRoot = ""
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$WorkRoot = Resolve-Path (Join-Path $ScriptDir "..")
if ([string]::IsNullOrWhiteSpace($VenvPython)) {
    $VenvPython = Join-Path $WorkRoot ".venvs\tradingagents\Scripts\python.exe"
}
if ([string]::IsNullOrWhiteSpace($RepoRoot)) {
    $RepoRoot = Join-Path $WorkRoot "TradingAgents"
}
$VenvPython = (Resolve-Path $VenvPython).Path
$RepoRoot = (Resolve-Path $RepoRoot).Path
$Runner = (Resolve-Path (Join-Path $ScriptDir "trade_cycle.py")).Path

$ArgsList = @(
    $Runner,
    "--repo-root", $RepoRoot,
    "start",
    "--ticker", $Ticker,
    "--entry-date", $EntryDate,
    "--side", $Side,
    "--horizon", $Horizon,
    "--style", $Style
)
if (-not [string]::IsNullOrWhiteSpace($CycleId)) { $ArgsList += @("--cycle-id", $CycleId) }
if (-not [string]::IsNullOrWhiteSpace($InitialReport)) { $ArgsList += @("--initial-report", (Resolve-Path $InitialReport).Path) }
if (-not [string]::IsNullOrWhiteSpace($ActionPlan)) { $ArgsList += @("--action-plan", (Resolve-Path $ActionPlan).Path) }
if (-not [string]::IsNullOrWhiteSpace($EntryPrice)) { $ArgsList += @("--entry-price", $EntryPrice) }
if (-not [string]::IsNullOrWhiteSpace($EntryNote)) { $ArgsList += @("--entry-note", $EntryNote) }
if (-not [string]::IsNullOrWhiteSpace($PositionSize)) { $ArgsList += @("--position-size", $PositionSize) }
if (-not [string]::IsNullOrWhiteSpace($Thesis)) { $ArgsList += @("--thesis", $Thesis) }

& $VenvPython @ArgsList
exit $LASTEXITCODE

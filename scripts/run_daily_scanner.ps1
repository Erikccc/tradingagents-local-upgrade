param(
    [string]$Theme = "memory_storage",
    [string]$Tickers = "",
    [string]$AnalysisDate = "",
    [string]$Benchmark = "SPY",
    [string]$GrowthBenchmark = "QQQ",
    [double]$MinScore = 0.62,
    [int]$TopN = 5,
    [double]$MinDollarVolume = 50000000,
    [string]$OutputRoot = "",
    [string]$VenvPython = ""
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$WorkRoot = Split-Path -Parent $ScriptDir
$WorkspaceRoot = Split-Path -Parent $WorkRoot

if ([string]::IsNullOrWhiteSpace($AnalysisDate)) {
    $AnalysisDate = (Get-Date).AddDays(-1).ToString("yyyy-MM-dd")
}

if ([string]::IsNullOrWhiteSpace($VenvPython)) {
    $VenvPython = Join-Path $WorkRoot ".venvs\tradingagents\Scripts\python.exe"
}
if (-not (Test-Path $VenvPython)) {
    throw "Python venv not found: $VenvPython"
}

if ([string]::IsNullOrWhiteSpace($OutputRoot)) {
    $OutputRoot = Join-Path (Join-Path $WorkRoot "logs") (Get-Date -Format "yyyy-MM-dd")
}

$ArgsList = @(
    (Join-Path $ScriptDir "daily_scanner.py"),
    "--theme", $Theme,
    "--analysis-date", $AnalysisDate,
    "--benchmark", $Benchmark,
    "--growth-benchmark", $GrowthBenchmark,
    "--min-score", "$MinScore",
    "--top-n", "$TopN",
    "--min-dollar-volume", "$MinDollarVolume",
    "--output-root", $OutputRoot,
    "--cache-dir", (Join-Path $WorkRoot "cache")
)

if (-not [string]::IsNullOrWhiteSpace($Tickers)) {
    $ArgsList += @("--tickers", $Tickers)
}

Push-Location $WorkspaceRoot
try {
    & $VenvPython @ArgsList
    exit $LASTEXITCODE
} finally {
    Pop-Location
}

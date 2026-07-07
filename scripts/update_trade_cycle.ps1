param(
    [string]$Ticker,
    [string]$CycleId = "",
    [string]$AnalysisDate = "",
    [string]$Note = "",
    [string]$Model = "gpt-5.4-mini",
    [string]$ReasoningEffort = "medium",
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

$OpenAIKey = [Environment]::GetEnvironmentVariable("OPENAI_API_KEY", "Process")
if ([string]::IsNullOrWhiteSpace($OpenAIKey)) { $OpenAIKey = [Environment]::GetEnvironmentVariable("OPENAI_API_KEY", "User") }
if ([string]::IsNullOrWhiteSpace($OpenAIKey)) { $OpenAIKey = [Environment]::GetEnvironmentVariable("OPENAI_API_KEY", "Machine") }
if ([string]::IsNullOrWhiteSpace($OpenAIKey)) { throw "OPENAI_API_KEY is not set in Process/User/Machine environment." }
$env:OPENAI_API_KEY = $OpenAIKey
$env:PYTHONUTF8 = "1"
$env:PYTHONIOENCODING = "utf-8"

$ArgsList = @(
    $Runner,
    "--repo-root", $RepoRoot,
    "--cache-dir", (Join-Path $WorkRoot "cache"),
    "update",
    "--ticker", $Ticker,
    "--model", $Model,
    "--reasoning-effort", $ReasoningEffort
)
if (-not [string]::IsNullOrWhiteSpace($CycleId)) { $ArgsList += @("--cycle-id", $CycleId) }
if (-not [string]::IsNullOrWhiteSpace($AnalysisDate)) { $ArgsList += @("--analysis-date", $AnalysisDate) }
if (-not [string]::IsNullOrWhiteSpace($Note)) { $ArgsList += @("--note", $Note) }

& $VenvPython @ArgsList
exit $LASTEXITCODE

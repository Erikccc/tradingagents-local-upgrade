param(
    [string]$Ticker = "NVDA",
    [string]$AnalysisDate = "2026-06-22",
    [string]$Model = "qwen3:14b",
    [string]$RepoRoot = "",
    [string]$VenvPython = ""
)

$ErrorActionPreference = "Stop"

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$WorkspaceRoot = Resolve-Path (Join-Path $ScriptDir "..")

if ([string]::IsNullOrWhiteSpace($RepoRoot)) {
    $RepoCandidate = Join-Path $WorkspaceRoot "TradingAgents"
    if (-not (Test-Path $RepoCandidate)) {
        $RepoCandidate = Join-Path $WorkspaceRoot "work\TradingAgents"
    }
    $RepoRoot = $RepoCandidate
}
if ([string]::IsNullOrWhiteSpace($VenvPython)) {
    $PythonCandidate = Join-Path $WorkspaceRoot ".venvs\tradingagents\Scripts\python.exe"
    if (-not (Test-Path $PythonCandidate)) {
        $PythonCandidate = Join-Path $WorkspaceRoot "work\.venvs\tradingagents\Scripts\python.exe"
    }
    $VenvPython = $PythonCandidate
}

$RepoRoot = (Resolve-Path $RepoRoot).Path
$VenvPython = (Resolve-Path $VenvPython).Path

$WorkRoot = Split-Path -Parent $RepoRoot
$LogDate = Get-Date -Format "yyyy-MM-dd"
$LogsRoot = Join-Path (Join-Path $WorkRoot "logs") $LogDate
$CacheRoot = Join-Path $WorkRoot "cache"
$MemoryRoot = Join-Path $WorkRoot "memory"
$Stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$SafeTicker = ($Ticker.Trim().ToUpperInvariant() -replace '[^A-Z0-9._-]+', '_').Trim('_')
if ([string]::IsNullOrWhiteSpace($SafeTicker)) {
    $SafeTicker = "UNKNOWN"
}
$SafeTickerLower = $SafeTicker.ToLowerInvariant()
$SafeDate = ($AnalysisDate -replace '[^0-9A-Za-z._-]+', '_').Trim('_')
if ([string]::IsNullOrWhiteSpace($SafeDate)) {
    $SafeDate = "date"
}
$RunDir = Join-Path $LogsRoot ("tradingagents_" + $SafeTickerLower + "_" + $SafeDate + "_ollama_minimal_" + $Stamp)
$ResultsDir = Join-Path $RunDir "tradingagents_results"

New-Item -ItemType Directory -Force $RunDir, $ResultsDir, $CacheRoot, $MemoryRoot | Out-Null

$env:PYTHONUTF8 = "1"
$env:PYTHONIOENCODING = "utf-8"
$env:TRADINGAGENTS_RESULTS_DIR = $ResultsDir
$env:TRADINGAGENTS_CACHE_DIR = $CacheRoot
$env:TRADINGAGENTS_MEMORY_LOG_PATH = Join-Path $MemoryRoot "trading_memory.md"
$env:TRADINGAGENTS_LLM_PROVIDER = "ollama"
$env:TRADINGAGENTS_LLM_BACKEND_URL = "http://localhost:11434/v1"
$env:OLLAMA_BASE_URL = "http://localhost:11434/v1"
$env:TRADINGAGENTS_QUICK_THINK_LLM = $Model
$env:TRADINGAGENTS_DEEP_THINK_LLM = $Model
$env:TRADINGAGENTS_OUTPUT_LANGUAGE = "Chinese"
$env:TRADINGAGENTS_MAX_DEBATE_ROUNDS = "1"
$env:TRADINGAGENTS_MAX_RISK_ROUNDS = "1"
$env:TRADINGAGENTS_CHECKPOINT_ENABLED = "false"
$env:TRADINGAGENTS_TEMPERATURE = "0.2"

$ExistingPythonPath = [Environment]::GetEnvironmentVariable("PYTHONPATH", "Process")
if ([string]::IsNullOrWhiteSpace($ExistingPythonPath)) {
    $env:PYTHONPATH = $RepoRoot
} else {
    $env:PYTHONPATH = $RepoRoot + ";" + $ExistingPythonPath
}

$RunnerPath = Join-Path $RunDir "_run_tradingagents_ollama_minimal.py"
$PdfExporter = (Resolve-Path (Join-Path $ScriptDir "markdown_report_to_pdf.py")).Path

@'
from __future__ import annotations

import argparse
import csv
import json
import logging
import os
import shutil
import subprocess
import sys
import threading
import time
import traceback
import urllib.request
from datetime import datetime
from pathlib import Path


def safe_filename(value: str) -> str:
    cleaned = "".join(
        ch if ch.isalnum() or ch in "._-" else "_"
        for ch in str(value).strip()
    ).strip("._-")
    return cleaned or "UNKNOWN"


def run_cmd(args: list[str], timeout: int = 15) -> dict:
    try:
        proc = subprocess.run(
            args,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=timeout,
        )
        return {
            "args": args,
            "returncode": proc.returncode,
            "stdout": proc.stdout,
            "stderr": proc.stderr,
            "error": None,
        }
    except Exception as exc:
        return {
            "args": args,
            "returncode": None,
            "stdout": "",
            "stderr": "",
            "error": repr(exc),
        }


def ollama_ps_cli() -> dict:
    candidates: list[str] = []
    found = shutil.which("ollama")
    if found:
        candidates.append(found)
    local_appdata = os.environ.get("LOCALAPPDATA")
    if local_appdata:
        candidates.append(str(Path(local_appdata) / "Programs" / "Ollama" / "ollama.exe"))

    seen: set[str] = set()
    attempts = []
    for candidate in candidates:
        if candidate in seen:
            continue
        seen.add(candidate)
        result = run_cmd([candidate, "ps"], timeout=10)
        attempts.append(result)
        if result["returncode"] == 0:
            return {"ok": True, "result": result, "attempts": attempts}
    return {"ok": False, "result": None, "attempts": attempts}


def ollama_ps_api() -> dict:
    try:
        with urllib.request.urlopen("http://localhost:11434/api/ps", timeout=10) as response:
            data = response.read().decode("utf-8", errors="replace")
        return {"ok": True, "data": json.loads(data), "raw": data, "error": None}
    except Exception as exc:
        return {"ok": False, "data": None, "raw": "", "error": repr(exc)}


class Sampler:
    def __init__(self, run_dir: Path, interval_seconds: float = 2.0) -> None:
        self.run_dir = run_dir
        self.interval_seconds = interval_seconds
        self.stop_event = threading.Event()
        self.thread = threading.Thread(target=self._loop, daemon=True)
        self.gpu_path = run_dir / "gpu_samples.csv"
        self.ollama_api_path = run_dir / "ollama_ps_api_samples.jsonl"
        self.ollama_cli_path = run_dir / "ollama_ps_cli_samples.txt"
        self.gpu_path.write_text(
            "sample_time,gpu_timestamp,name,memory_total_mib,memory_used_mib,utilization_gpu_percent\n",
            encoding="utf-8",
        )

    def start(self) -> None:
        self.thread.start()

    def stop(self) -> None:
        self.stop_event.set()
        self.thread.join(timeout=10)

    def _loop(self) -> None:
        while not self.stop_event.is_set():
            sample_time = datetime.now().isoformat(timespec="seconds")
            gpu = run_cmd([
                "nvidia-smi",
                "--query-gpu=timestamp,name,memory.total,memory.used,utilization.gpu",
                "--format=csv,noheader,nounits",
            ], timeout=10)
            if gpu["returncode"] == 0 and gpu["stdout"].strip():
                line = gpu["stdout"].strip().splitlines()[0]
                with self.gpu_path.open("a", encoding="utf-8", newline="") as f:
                    f.write(sample_time + "," + line + "\n")
            else:
                with self.gpu_path.open("a", encoding="utf-8", newline="") as f:
                    f.write(sample_time + ",ERROR,,,,\n")

            api = ollama_ps_api()
            with self.ollama_api_path.open("a", encoding="utf-8") as f:
                f.write(json.dumps({"sample_time": sample_time, **api}, ensure_ascii=False) + "\n")

            cli = ollama_ps_cli()
            with self.ollama_cli_path.open("a", encoding="utf-8") as f:
                f.write(f"\n--- {sample_time} ---\n")
                if cli["ok"]:
                    f.write(cli["result"]["stdout"])
                    if cli["result"]["stderr"]:
                        f.write("\nSTDERR:\n" + cli["result"]["stderr"])
                else:
                    f.write(json.dumps(cli["attempts"], ensure_ascii=False, indent=2))
                    f.write("\n")

            self.stop_event.wait(self.interval_seconds)


def summarize_gpu(gpu_path: Path) -> dict:
    if not gpu_path.exists():
        return {}
    samples = []
    with gpu_path.open("r", encoding="utf-8", newline="") as f:
        reader = csv.DictReader(f)
        for row in reader:
            if row.get("gpu_timestamp") == "ERROR":
                continue
            try:
                samples.append({
                    "sample_time": row["sample_time"],
                    "gpu_timestamp": row["gpu_timestamp"],
                    "name": row["name"].strip(),
                    "memory_total_mib": int(row["memory_total_mib"]),
                    "memory_used_mib": int(row["memory_used_mib"]),
                    "utilization_gpu_percent": int(row["utilization_gpu_percent"]),
                })
            except Exception:
                continue
    if not samples:
        return {"samples": 0}
    util_values = [s["utilization_gpu_percent"] for s in samples]
    memory_values = [s["memory_used_mib"] for s in samples]
    max_memory = max(samples, key=lambda s: s["memory_used_mib"])
    max_util = max(samples, key=lambda s: s["utilization_gpu_percent"])
    return {
        "samples": len(samples),
        "gpu_name": samples[0]["name"],
        "memory_total_mib": samples[0]["memory_total_mib"],
        "memory_used_mib_min": min(memory_values),
        "memory_used_mib_max": max(memory_values),
        "memory_used_mib_at_max_sample_time": max_memory["sample_time"],
        "utilization_gpu_percent_avg": round(sum(util_values) / len(util_values), 2),
        "utilization_gpu_percent_max": max(util_values),
        "utilization_gpu_percent_at_max_sample_time": max_util["sample_time"],
    }


def summarize_ollama_api(path: Path, model: str) -> dict:
    if not path.exists():
        return {}
    active_samples = []
    with path.open("r", encoding="utf-8") as f:
        for line in f:
            try:
                item = json.loads(line)
            except Exception:
                continue
            data = item.get("data") or {}
            for m in data.get("models", []):
                if m.get("name") == model or m.get("model") == model:
                    active_samples.append({
                        "sample_time": item.get("sample_time"),
                        "name": m.get("name") or m.get("model"),
                        "size": m.get("size"),
                        "size_vram": m.get("size_vram"),
                        "context_length": m.get("context_length"),
                        "details": m.get("details"),
                    })
    if not active_samples:
        return {"active_samples": 0}
    max_vram = max(active_samples, key=lambda s: s.get("size_vram") or 0)
    contexts = sorted({s.get("context_length") for s in active_samples if s.get("context_length")})
    return {
        "active_samples": len(active_samples),
        "model": model,
        "context_lengths": contexts,
        "max_size_vram_bytes": max_vram.get("size_vram"),
        "max_size_vram_gb": round((max_vram.get("size_vram") or 0) / (1024 ** 3), 2),
        "details": max_vram.get("details"),
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo-root", required=True)
    parser.add_argument("--run-dir", required=True)
    parser.add_argument("--ticker", required=True)
    parser.add_argument("--date", required=True)
    parser.add_argument("--model", required=True)
    parser.add_argument("--pdf-exporter", required=True)
    args = parser.parse_args()

    repo_root = Path(args.repo_root).resolve()
    run_dir = Path(args.run_dir).resolve()
    run_dir.mkdir(parents=True, exist_ok=True)
    sys.path.insert(0, str(repo_root))

    log_file = run_dir / "python_runner.log"
    logging.basicConfig(
        filename=log_file,
        filemode="w",
        level=logging.INFO,
        format="%(asctime)s %(levelname)s %(name)s: %(message)s",
        encoding="utf-8",
    )
    logging.getLogger().addHandler(logging.StreamHandler(sys.stdout))

    command_info = {
        "entry": "cli.main.run_analysis via non-interactive harness",
        "repo_root": str(repo_root),
        "ticker": args.ticker,
        "analysis_date": args.date,
        "provider": "ollama",
        "model": args.model,
        "analysts": ["market", "news"],
        "research_depth": 1,
        "output_language": "Chinese",
    }
    (run_dir / "run_command.json").write_text(
        json.dumps(command_info, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )

    sampler = Sampler(run_dir)
    start = time.perf_counter()
    success = False
    error_text = None
    final_report = None
    final_report_pdf = None
    pdf_export = {}
    stats = {}
    probe = {}
    prompt_answers = []

    sampler.start()
    try:
        from tradingagents.llm_clients import create_llm_client

        probe_llm = create_llm_client(
            provider="ollama",
            model=args.model,
            base_url="http://localhost:11434/v1",
        ).get_llm()
        probe_response = probe_llm.invoke("Please reply in Chinese only: TradingAgents local Ollama path is ready.")
        probe = {
            "content": getattr(probe_response, "content", ""),
            "additional_kwargs": getattr(probe_response, "additional_kwargs", {}),
            "response_metadata": getattr(probe_response, "response_metadata", {}),
        }
        (run_dir / "ollama_probe.json").write_text(
            json.dumps(probe, ensure_ascii=False, indent=2, default=str),
            encoding="utf-8",
        )
        if not str(probe.get("content") or "").strip():
            raise RuntimeError("Ollama probe returned empty content; possible Qwen3 thinking/body compatibility issue.")

        import cli.main as cli_main
        from cli.models import AnalystType

        captured_stats = []
        original_stats_cls = cli_main.StatsCallbackHandler

        class CapturingStatsCallbackHandler(original_stats_cls):
            def __init__(self) -> None:
                super().__init__()
                captured_stats.append(self)

        cli_main.StatsCallbackHandler = CapturingStatsCallbackHandler
        cli_main.message_buffer = cli_main.MessageBuffer()

        report_save_path = run_dir / "saved_report"

        def fixed_selections() -> dict:
            return {
                "ticker": args.ticker,
                "asset_type": "stock",
                "analysis_date": args.date,
                "analysts": [AnalystType.MARKET, AnalystType.NEWS],
                "research_depth": 1,
                "llm_provider": "ollama",
                "backend_url": "http://localhost:11434/v1",
                "shallow_thinker": args.model,
                "deep_thinker": args.model,
                "google_thinking_level": None,
                "openai_reasoning_effort": None,
                "anthropic_effort": None,
                "output_language": "Chinese",
            }

        def auto_prompt(text: str, default=None, **kwargs):
            clean = str(text).strip()
            if "Save report" in clean:
                answer = "Y"
            elif "Save path" in clean:
                answer = str(report_save_path)
            elif "Display full report" in clean:
                answer = "N"
            else:
                answer = default if default is not None else ""
            prompt_answers.append({"prompt": clean, "answer": answer})
            return answer

        cli_main.get_user_selections = fixed_selections
        cli_main.typer.prompt = auto_prompt

        cli_main.DEFAULT_CONFIG["news_article_limit"] = 3
        cli_main.DEFAULT_CONFIG["global_news_article_limit"] = 2
        cli_main.DEFAULT_CONFIG["global_news_lookback_days"] = 3
        cli_main.DEFAULT_CONFIG["max_recur_limit"] = 80

        cli_main.run_analysis(checkpoint=False)

        if captured_stats:
            stats = captured_stats[-1].get_stats()
        final_report_path = report_save_path / "complete_report.md"
        named_report_path = report_save_path / (
            f"{safe_filename(args.ticker).upper()}_"
            f"{safe_filename(args.date)}_complete_report.md"
        )
        if final_report_path.exists():
            if named_report_path.exists() and named_report_path != final_report_path:
                named_report_path.unlink()
            final_report_path.replace(named_report_path)
        final_report = str(named_report_path)
        success = named_report_path.exists()
        if not success:
            raise RuntimeError(f"Expected final report not found: {final_report}")
        final_report_pdf_path = named_report_path.with_suffix(".pdf")
        pdf_cmd = [
            sys.executable,
            str(Path(args.pdf_exporter).resolve()),
            "--input",
            str(named_report_path),
            "--output",
            str(final_report_pdf_path),
            "--title",
            f"{args.ticker.upper()} {args.date} Complete Report",
        ]
        pdf_result = subprocess.run(
            pdf_cmd,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=180,
        )
        pdf_export = {
            "command": pdf_cmd,
            "returncode": pdf_result.returncode,
            "stdout": pdf_result.stdout,
            "stderr": pdf_result.stderr,
            "output": str(final_report_pdf_path),
        }
        (run_dir / "pdf_export.json").write_text(
            json.dumps(pdf_export, ensure_ascii=False, indent=2, default=str),
            encoding="utf-8",
        )
        if pdf_result.returncode != 0 or not final_report_pdf_path.exists():
            raise RuntimeError(
                "PDF export failed; see pdf_export.json for details."
            )
        final_report_pdf = str(final_report_pdf_path)

    except Exception:
        success = False
        error_text = traceback.format_exc()
        (run_dir / "error_traceback.txt").write_text(error_text, encoding="utf-8")
        print(error_text)
    finally:
        elapsed = time.perf_counter() - start
        sampler.stop()

    gpu_summary = summarize_gpu(run_dir / "gpu_samples.csv")
    ollama_summary = summarize_ollama_api(run_dir / "ollama_ps_api_samples.jsonl", args.model)
    cli_last = ollama_ps_cli()
    (run_dir / "ollama_ps_cli_final.json").write_text(
        json.dumps(cli_last, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )

    tokens_out = stats.get("tokens_out") or 0
    approx_tokens_per_second = round(tokens_out / elapsed, 2) if tokens_out else None
    summary = {
        "success": success,
        "error": error_text,
        "elapsed_seconds": round(elapsed, 2),
        "approx_output_tokens_per_second": approx_tokens_per_second,
        "stats": stats,
        "probe_content": probe.get("content"),
        "final_report": final_report,
        "final_report_pdf": final_report_pdf,
        "pdf_export": pdf_export,
        "run_dir": str(run_dir),
        "tradingagents_results_dir": os.environ.get("TRADINGAGENTS_RESULTS_DIR"),
        "prompt_answers": prompt_answers,
        "gpu": gpu_summary,
        "ollama_api": ollama_summary,
        "ollama_cli_final_ok": cli_last.get("ok"),
    }
    (run_dir / "summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2, default=str),
        encoding="utf-8",
    )

    print(json.dumps(summary, ensure_ascii=False, indent=2, default=str))
    return 0 if success else 1


if __name__ == "__main__":
    raise SystemExit(main())
'@ | Set-Content -Path $RunnerPath -Encoding UTF8

$CommandInfo = @"
Outer PowerShell command:
powershell -NoProfile -ExecutionPolicy Bypass -File "$PSCommandPath" -Ticker "$Ticker" -AnalysisDate "$AnalysisDate" -Model "$Model"

Inner Python command:
& "$VenvPython" "$RunnerPath" --repo-root "$RepoRoot" --run-dir "$RunDir" --ticker "$Ticker" --date "$AnalysisDate" --model "$Model" --pdf-exporter "$PdfExporter"
"@
$CommandInfo | Set-Content -Path (Join-Path $RunDir "actual_command.txt") -Encoding UTF8

Push-Location $RepoRoot
try {
    & $VenvPython $RunnerPath --repo-root $RepoRoot --run-dir $RunDir --ticker $Ticker --date $AnalysisDate --model $Model --pdf-exporter $PdfExporter 2>&1 |
        Tee-Object -FilePath (Join-Path $RunDir "console_transcript.txt")
    $ExitCode = $LASTEXITCODE
} finally {
    Pop-Location
}

Write-Host ""
Write-Host "Run directory: $RunDir"
Write-Host "Summary: $(Join-Path $RunDir 'summary.json')"
Write-Host "Console transcript: $(Join-Path $RunDir 'console_transcript.txt')"

exit $ExitCode

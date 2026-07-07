param(
    [string]$Ticker = "NVDA",
    [string]$AnalysisDate = "2026-06-26",
    [string]$QuickModel = "gpt-5.4-mini",
    [string]$DeepModel = "gpt-5.5",
    [string]$ReasoningEffort = "medium",
    [int]$ResearchDepth = 1,
    [string]$Horizon = "2w",
    [string]$Style = "short_trade",
    [string]$DecisionMode = "trade_entry",
    [string]$PositionStatus = "none",
    [string]$RiskProfile = "balanced",
    [string]$ReportSections = "short_trade,swing_hold,risk_stop,market_structure,data_quality",
    [string]$ActionPlanConfig = "",
    [switch]$SkipActionPlan,
    [switch]$IncludeEvidenceInReport,
    [string]$RepoRoot = "",
    [string]$VenvPython = ""
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$WorkspaceRoot = Resolve-Path (Join-Path $ScriptDir "..")

if ([string]::IsNullOrWhiteSpace($DeepModel)) {
    $DeepModel = $QuickModel
}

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

$OpenAIKey = [Environment]::GetEnvironmentVariable("OPENAI_API_KEY", "Process")
if ([string]::IsNullOrWhiteSpace($OpenAIKey)) {
    $OpenAIKey = [Environment]::GetEnvironmentVariable("OPENAI_API_KEY", "User")
}
if ([string]::IsNullOrWhiteSpace($OpenAIKey)) {
    $OpenAIKey = [Environment]::GetEnvironmentVariable("OPENAI_API_KEY", "Machine")
}
if ([string]::IsNullOrWhiteSpace($OpenAIKey)) {
    throw "OPENAI_API_KEY is not set in Process/User/Machine environment."
}

$FredKey = [Environment]::GetEnvironmentVariable("FRED_API_KEY", "Process")
if ([string]::IsNullOrWhiteSpace($FredKey)) {
    $FredKey = [Environment]::GetEnvironmentVariable("FRED_API_KEY", "User")
}
if ([string]::IsNullOrWhiteSpace($FredKey)) {
    $FredKey = [Environment]::GetEnvironmentVariable("FRED_API_KEY", "Machine")
}

$AlphaVantageKey = [Environment]::GetEnvironmentVariable("ALPHA_VANTAGE_API_KEY", "Process")
if ([string]::IsNullOrWhiteSpace($AlphaVantageKey)) {
    $AlphaVantageKey = [Environment]::GetEnvironmentVariable("ALPHA_VANTAGE_API_KEY", "User")
}
if ([string]::IsNullOrWhiteSpace($AlphaVantageKey)) {
    $AlphaVantageKey = [Environment]::GetEnvironmentVariable("ALPHA_VANTAGE_API_KEY", "Machine")
}

$WorkRoot = Split-Path -Parent $RepoRoot
$LogDate = Get-Date -Format "yyyy-MM-dd"
$LogsRoot = Join-Path (Join-Path $WorkRoot "logs") $LogDate
$CacheRoot = Join-Path $WorkRoot "cache"
$MemoryRoot = Join-Path $WorkRoot "memory"
if ([string]::IsNullOrWhiteSpace($ActionPlanConfig)) {
    $ActionPlanConfig = Join-Path $WorkRoot "config\action_plan_profiles.json"
}
$ActionPlanConfig = (Resolve-Path $ActionPlanConfig).Path
$MarketEventsConfig = Join-Path $WorkRoot "config\market_calendar_events.json"
if (Test-Path $MarketEventsConfig) {
    $MarketEventsConfig = (Resolve-Path $MarketEventsConfig).Path
} else {
    $MarketEventsConfig = ""
}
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
$RunDir = Join-Path $LogsRoot ("tradingagents_" + $SafeTickerLower + "_" + $SafeDate + "_full_agents_" + $Stamp)
$ResultsDir = Join-Path $RunDir "tradingagents_results"

New-Item -ItemType Directory -Force $RunDir, $ResultsDir, $CacheRoot, $MemoryRoot | Out-Null

$env:OPENAI_API_KEY = $OpenAIKey
if (-not [string]::IsNullOrWhiteSpace($FredKey)) {
    $env:FRED_API_KEY = $FredKey
}
if (-not [string]::IsNullOrWhiteSpace($AlphaVantageKey)) {
    $env:ALPHA_VANTAGE_API_KEY = $AlphaVantageKey
}
$env:PYTHONUTF8 = "1"
$env:PYTHONIOENCODING = "utf-8"
$env:TRADINGAGENTS_RESULTS_DIR = $ResultsDir
$env:TRADINGAGENTS_CACHE_DIR = $CacheRoot
$env:TRADINGAGENTS_MEMORY_LOG_PATH = Join-Path $MemoryRoot "trading_memory.md"
$env:TRADINGAGENTS_LLM_PROVIDER = "openai"
Remove-Item Env:\TRADINGAGENTS_LLM_BACKEND_URL -ErrorAction SilentlyContinue
$env:TRADINGAGENTS_QUICK_THINK_LLM = $QuickModel
$env:TRADINGAGENTS_DEEP_THINK_LLM = $DeepModel
$env:TRADINGAGENTS_OUTPUT_LANGUAGE = "Chinese"
$env:TRADINGAGENTS_MAX_DEBATE_ROUNDS = "$ResearchDepth"
$env:TRADINGAGENTS_MAX_RISK_ROUNDS = "$ResearchDepth"
$env:TRADINGAGENTS_CHECKPOINT_ENABLED = "false"
if ([string]::IsNullOrWhiteSpace($ReasoningEffort)) {
    Remove-Item Env:\TRADINGAGENTS_OPENAI_REASONING_EFFORT -ErrorAction SilentlyContinue
} else {
    $env:TRADINGAGENTS_OPENAI_REASONING_EFFORT = $ReasoningEffort
}
Remove-Item Env:\TRADINGAGENTS_TEMPERATURE -ErrorAction SilentlyContinue

$ExistingPythonPath = [Environment]::GetEnvironmentVariable("PYTHONPATH", "Process")
if ([string]::IsNullOrWhiteSpace($ExistingPythonPath)) {
    $env:PYTHONPATH = $RepoRoot
} else {
    $env:PYTHONPATH = $RepoRoot + ";" + $ExistingPythonPath
}

$RunnerPath = Join-Path $RunDir "_run_tradingagents_full_agents.py"
$PdfExporter = (Resolve-Path (Join-Path $ScriptDir "markdown_report_to_pdf.py")).Path
$ReportLabPdfExporter = (Resolve-Path (Join-Path $ScriptDir "markdown_report_to_pdf_reportlab.py")).Path
$ReportLabPythonCandidate = Join-Path $env:USERPROFILE ".cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe"
if (Test-Path $ReportLabPythonCandidate) {
    $ReportLabPython = (Resolve-Path $ReportLabPythonCandidate).Path
} else {
    $ReportLabPython = ""
}
$ActionPlanGenerator = (Resolve-Path (Join-Path $ScriptDir "generate_action_plan.py")).Path

@'
from __future__ import annotations

import argparse
import json
import logging
import os
import re
import subprocess
import sys
import textwrap
import time
import traceback
from datetime import datetime, timedelta
from pathlib import Path
from typing import Annotated


def text_quality_flags(text: str) -> dict:
    cjk = sum(1 for ch in text if "\u4e00" <= ch <= "\u9fff")
    ascii_letters = sum(1 for ch in text if ("a" <= ch.lower() <= "z"))
    return {
        "chars": len(text),
        "cjk_chars": cjk,
        "ascii_letters": ascii_letters,
        "has_chinese": cjk > 20,
        "mentions_no_data": any(
            token in text
            for token in (
                "\u7f3a\u5c11",
                "\u65e0\u6cd5\u83b7\u53d6",
                "\u6ca1\u6709\u8db3\u591f",
                "\u672a\u63d0\u4f9b",
                "\u4e0d\u53ef\u7528",
            )
        ),
    }


def safe_filename(value: str) -> str:
    cleaned = "".join(
        ch if ch.isalnum() or ch in "._-" else "_"
        for ch in str(value).strip()
    ).strip("._-")
    return cleaned or "UNKNOWN"


def _extract_yfinance_news_article(article: dict) -> dict:
    content = article.get("content") if isinstance(article, dict) else None
    if isinstance(content, dict):
        provider = content.get("provider") or {}
        url_obj = content.get("canonicalUrl") or content.get("clickThroughUrl") or {}
        pub_date = None
        pub_raw = content.get("pubDate") or ""
        if pub_raw:
            try:
                pub_date = datetime.fromisoformat(str(pub_raw).replace("Z", "+00:00"))
            except Exception:
                pub_date = None
        return {
            "title": content.get("title") or "No title",
            "summary": content.get("summary") or "",
            "publisher": provider.get("displayName") if isinstance(provider, dict) else "Unknown",
            "link": url_obj.get("url") if isinstance(url_obj, dict) else "",
            "pub_date": pub_date,
            "pub_raw": pub_raw,
        }

    pub_date = None
    pub_raw = article.get("providerPublishTime") if isinstance(article, dict) else None
    if pub_raw:
        try:
            pub_date = datetime.fromtimestamp(float(pub_raw))
        except Exception:
            pub_date = None
    return {
        "title": article.get("title", "No title") if isinstance(article, dict) else "No title",
        "summary": article.get("summary", "") if isinstance(article, dict) else "",
        "publisher": article.get("publisher", "Unknown") if isinstance(article, dict) else "Unknown",
        "link": article.get("link", "") if isinstance(article, dict) else "",
        "pub_date": pub_date,
        "pub_raw": pub_raw,
    }


def _news_article_in_date_window(pub_date, start_dt: datetime, end_dt: datetime) -> bool:
    if pub_date is None:
        return False
    naive = pub_date.replace(tzinfo=None) if hasattr(pub_date, "replace") else pub_date
    return start_dt.date() <= naive.date() <= end_dt.date()


def _news_relevance_score(article: dict) -> int:
    text = f"{article.get('title', '')} {article.get('summary', '')}".lower()
    score = 0
    weighted_terms = {
        "fair value": 8,
        "morningstar": 8,
        "price target": 7,
        "analyst": 6,
        "rating": 6,
        "upgrade": 6,
        "downgrade": 6,
        "valuation": 6,
        "ipo": 5,
        "bond": 5,
        "debt": 5,
        "offering": 5,
        "cash": 4,
        "revenue": 4,
        "earnings": 4,
        "contract": 4,
        "launch": 4,
        "starlink": 4,
        "nasdaq": 3,
        "index": 3,
        "buy": 2,
        "sell": 2,
    }
    for term, weight in weighted_terms.items():
        if term in text:
            score += weight
    return score


def install_yfinance_news_window_patch(run_dir: Path) -> None:
    """Over-fetch Yahoo ticker news, then filter to the requested historical window."""
    import yfinance as yf
    from tradingagents.dataflows import interface
    from tradingagents.dataflows.config import get_config
    from tradingagents.dataflows.errors import NoMarketDataError
    from tradingagents.dataflows.stockstats_utils import yf_retry
    from tradingagents.dataflows.symbol_utils import normalize_symbol

    def get_news_yfinance_windowed(ticker: str, start_date: str, end_date: str) -> str:
        config = get_config()
        article_limit = int(config.get("news_article_limit") or 20)
        fetch_count = min(max(article_limit * 10, 100), 300)
        canonical = normalize_symbol(ticker)
        resolved = "" if canonical == ticker else f" (resolved to {canonical})"
        start_dt = datetime.strptime(start_date, "%Y-%m-%d")
        end_dt = datetime.strptime(end_date, "%Y-%m-%d")

        stock = yf.Ticker(canonical)
        news = yf_retry(lambda: stock.get_news(count=fetch_count))
        records = []
        windowed = []
        for article in news or []:
            data = _extract_yfinance_news_article(article)
            in_window = _news_article_in_date_window(data["pub_date"], start_dt, end_dt)
            records.append({
                "title": data["title"],
                "publisher": data["publisher"],
                "link": data["link"],
                "pub_date": data["pub_date"].isoformat() if data["pub_date"] else None,
                "pub_raw": data["pub_raw"],
                "in_window": in_window,
            })
            if in_window:
                windowed.append(data)

        newest_quota = min(len(windowed), max(1, article_limit // 2))
        selected = list(windowed[:newest_quota])
        selected_ids = {id(item) for item in selected}
        remaining = [item for item in windowed[newest_quota:] if id(item) not in selected_ids]
        remaining.sort(
            key=lambda item: (
                _news_relevance_score(item),
                item["pub_date"].replace(tzinfo=None) if item.get("pub_date") else datetime.min,
            ),
            reverse=True,
        )
        for item in remaining:
            if len(selected) >= article_limit:
                break
            selected.append(item)
        selected.sort(
            key=lambda item: item["pub_date"].replace(tzinfo=None) if item.get("pub_date") else datetime.min,
            reverse=True,
        )

        snapshot = {
            "ticker": ticker,
            "canonical": canonical,
            "start_date": start_date,
            "end_date": end_date,
            "article_limit": article_limit,
            "fetch_count": fetch_count,
            "returned_count": len(news or []),
            "windowed_count": len(windowed),
            "selected_count": len(selected),
            "selection_policy": "First half newest in-window articles, second half highest relevance-scored in-window articles; output sorted by publish time descending.",
            "records": records,
        }
        snapshot_path = run_dir / (
            "raw_news_snapshot_"
            + safe_filename(ticker).upper()
            + "_"
            + safe_filename(start_date)
            + "_"
            + safe_filename(end_date)
            + ".json"
        )
        snapshot_path.write_text(
            json.dumps(snapshot, ensure_ascii=False, indent=2, default=str),
            encoding="utf-8",
        )

        if not selected:
            raise NoMarketDataError(
                ticker,
                canonical,
                f"Yahoo returned {len(news or [])} articles but none within {start_date}..{end_date}; "
                "falling back to the next configured news vendor.",
            )

        news_str = ""
        for data in selected:
            news_str += f"### {data['title']} (source: {data['publisher']})\n"
            if data["summary"]:
                news_str += f"{data['summary']}\n"
            if data["link"]:
                news_str += f"Link: {data['link']}\n"
            news_str += "\n"
        return f"## {ticker}{resolved} News, from {start_date} to {end_date}:\n\n{news_str}"

    interface.VENDOR_METHODS["get_news"]["yfinance"] = get_news_yfinance_windowed


def install_reddit_resilience_patch(run_dir: Path, repo_root: Path) -> None:
    import http.client
    import xml.etree.ElementTree as ET
    from urllib.error import HTTPError
    from urllib.parse import urlencode
    from urllib.request import Request, urlopen

    from tradingagents.agents.analysts import sentiment_analyst
    from tradingagents.dataflows import reddit as reddit_module

    cache_dir = repo_root.parent / "cache" / "reddit_rss"
    cache_dir.mkdir(parents=True, exist_ok=True)
    cache_ttl = int(os.environ.get("TRADINGAGENTS_REDDIT_CACHE_TTL_SECONDS", "21600"))
    cooldown_seconds = int(os.environ.get("TRADINGAGENTS_REDDIT_COOLDOWN_SECONDS", "1800"))
    request_delay = float(os.environ.get("TRADINGAGENTS_REDDIT_INTER_REQUEST_DELAY", "3.0"))

    def cache_path(ticker: str, sub: str, limit: int) -> Path:
        return cache_dir / (
            safe_filename(ticker).upper()
            + "_"
            + safe_filename(sub).lower()
            + "_"
            + str(limit)
            + ".json"
        )

    def cooldown_path(sub: str) -> Path:
        return cache_dir / ("cooldown_" + safe_filename(sub).lower() + ".json")

    def load_json(path: Path) -> dict:
        try:
            return json.loads(path.read_text(encoding="utf-8")) if path.exists() else {}
        except Exception:
            return {}

    def write_json(path: Path, payload: dict) -> None:
        path.write_text(json.dumps(payload, ensure_ascii=False, indent=2, default=str), encoding="utf-8")

    def search_qs(ticker: str, limit: int) -> str:
        return urlencode({
            "q": ticker,
            "restrict_sr": "on",
            "sort": "new",
            "t": "week",
            "limit": limit,
        })

    def fetch_subreddit_quiet(ticker: str, sub: str, limit: int, timeout: float) -> tuple[list[dict], dict]:
        now = time.time()
        cd_path = cooldown_path(sub)
        cooldown = load_json(cd_path)
        until = float(cooldown.get("until_epoch") or 0)
        if until > now:
            return [], {
                "subreddit": sub,
                "status": "cooldown",
                "until_epoch": until,
                "until_local": datetime.fromtimestamp(until).isoformat(timespec="seconds"),
            }

        cp = cache_path(ticker, sub, limit)
        cached = load_json(cp)
        fetched_at = float(cached.get("fetched_at_epoch") or 0)
        if cached.get("posts") is not None and now - fetched_at <= cache_ttl:
            return cached.get("posts") or [], {
                "subreddit": sub,
                "status": "cache_hit",
                "age_seconds": round(now - fetched_at, 1),
                "post_count": len(cached.get("posts") or []),
            }

        url = "https://www.reddit.com/r/{sub}/search.rss?{qs}".format(
            sub=sub,
            qs=search_qs(ticker, limit),
        )
        req = Request(url, headers={"User-Agent": "tradingagents-local-wrapper/1.0 (+https://github.com/TauricResearch/TradingAgents)"})
        try:
            with urlopen(req, timeout=timeout) as resp:
                root = ET.fromstring(resp.read())
        except HTTPError as exc:
            if exc.code == 429:
                retry_after = reddit_module._retry_after_seconds(exc) or cooldown_seconds
                wait = min(max(float(retry_after), float(cooldown_seconds)), 3600.0)
                until_epoch = now + wait
                write_json(cd_path, {
                    "subreddit": sub,
                    "ticker": ticker,
                    "reason": "HTTP 429 Too Many Requests",
                    "until_epoch": until_epoch,
                    "until_local": datetime.fromtimestamp(until_epoch).isoformat(timespec="seconds"),
                    "set_at_epoch": now,
                })
                return [], {
                    "subreddit": sub,
                    "status": "rate_limited",
                    "http_code": exc.code,
                    "cooldown_seconds": wait,
                }
            return [], {"subreddit": sub, "status": "http_error", "http_code": exc.code, "error": str(exc)}
        except (OSError, http.client.HTTPException, ET.ParseError) as exc:
            return [], {"subreddit": sub, "status": "error", "error": str(exc)}

        posts = []
        for entry in root.findall("atom:entry", reddit_module._ATOM_NS)[:limit]:
            title_el = entry.find("atom:title", reddit_module._ATOM_NS)
            published_el = entry.find("atom:published", reddit_module._ATOM_NS)
            content_el = entry.find("atom:content", reddit_module._ATOM_NS)
            posts.append({
                "title": (title_el.text if title_el is not None else "") or "",
                "score": None,
                "num_comments": None,
                "created_utc": reddit_module._iso_to_timestamp(
                    published_el.text if published_el is not None else None
                ),
                "selftext": reddit_module._strip_html(content_el.text if content_el is not None else ""),
                "source": "rss",
            })
        write_json(cp, {
            "ticker": ticker,
            "subreddit": sub,
            "limit": limit,
            "fetched_at_epoch": now,
            "fetched_at_local": datetime.fromtimestamp(now).isoformat(timespec="seconds"),
            "posts": posts,
        })
        return posts, {"subreddit": sub, "status": "fetched", "post_count": len(posts)}

    def fetch_reddit_posts_resilient(
        ticker: str,
        subreddits=reddit_module.DEFAULT_SUBREDDITS,
        limit_per_sub: int = 5,
        timeout: float = 10.0,
        inter_request_delay: float | None = None,
    ) -> str:
        delay = request_delay if inter_request_delay is None else max(float(inter_request_delay), request_delay)
        blocks = []
        total_posts = 0
        diagnostics = {
            "ticker": ticker,
            "subreddits": list(subreddits),
            "limit_per_sub": limit_per_sub,
            "cache_ttl_seconds": cache_ttl,
            "cooldown_seconds": cooldown_seconds,
            "inter_request_delay": delay,
            "results": [],
        }
        for i, sub in enumerate(subreddits):
            if i > 0:
                time.sleep(delay)
            posts, meta = fetch_subreddit_quiet(ticker, sub, limit_per_sub, timeout)
            diagnostics["results"].append(meta)
            total_posts += len(posts)
            status = meta.get("status")
            if not posts:
                if status in {"rate_limited", "cooldown"}:
                    blocks.append(f"r/{sub}: <reddit unavailable: rate-limited; skipped this run to avoid repeated 429s>")
                elif status in {"http_error", "error"}:
                    blocks.append(f"r/{sub}: <reddit unavailable: {meta.get('error') or ('HTTP ' + str(meta.get('http_code')))}>")
                else:
                    blocks.append(f"r/{sub}: <no posts found mentioning {ticker.upper()} in the past 7 days>")
                continue

            header = f"r/{sub} — {len(posts)} recent posts mentioning {ticker.upper()} (via RSS feed; scores/comments unavailable):"
            lines = [header]
            for p in posts:
                title = (p.get("title") or "").replace("\n", " ").strip()
                created = p.get("created_utc")
                created_str = time.strftime("%Y-%m-%d", time.gmtime(created)) if created else "?"
                selftext = (p.get("selftext") or "").replace("\n", " ").strip()
                if len(selftext) > 240:
                    selftext = selftext[:240] + "..."
                lines.append(
                    f"  [{created_str}] {title}"
                    + (f"\n    body excerpt: {selftext}" if selftext else "")
                )
            blocks.append("\n".join(lines))

        snapshot = run_dir / ("reddit_snapshot_" + safe_filename(ticker).upper() + ".json")
        write_json(snapshot, diagnostics)
        if total_posts == 0:
            return (
                f"<no Reddit posts found or Reddit unavailable for {ticker.upper()} across "
                f"{', '.join(f'r/{s}' for s in subreddits)} in the past 7 days; see {snapshot.name}>"
            )
        return "\n\n".join(blocks)

    reddit_module.fetch_reddit_posts = fetch_reddit_posts_resilient
    sentiment_analyst.fetch_reddit_posts = fetch_reddit_posts_resilient


def pdf_is_complete(path: Path) -> bool:
    if not path.exists():
        return False
    try:
        size = path.stat().st_size
        if size <= 0:
            return False
        with path.open("rb") as fh:
            head = fh.read(8)
            fh.seek(max(0, size - 2048))
            tail = fh.read()
        return head.startswith(b"%PDF") and b"%%EOF" in tail
    except OSError:
        return False


def safe_process_text(value):
    if value is None:
        return ""
    if isinstance(value, bytes):
        return value.decode("utf-8", errors="replace")
    return str(value)


def run_pdf_command(cmd: list[str], timeout_seconds: int) -> dict:
    try:
        result = subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=timeout_seconds,
        )
        return {
            "command": cmd,
            "returncode": result.returncode,
            "stdout": result.stdout,
            "stderr": result.stderr,
            "timeout_seconds": timeout_seconds,
        }
    except subprocess.TimeoutExpired as exc:
        return {
            "command": cmd,
            "returncode": None,
            "stdout": safe_process_text(exc.stdout),
            "stderr": safe_process_text(exc.stderr),
            "timeout_seconds": timeout_seconds,
            "error": f"TimeoutExpired: {exc}",
        }
    except Exception:
        return {
            "command": cmd,
            "returncode": None,
            "stdout": "",
            "stderr": traceback.format_exc(),
            "timeout_seconds": timeout_seconds,
            "error": "Exception while exporting PDF",
        }


def export_pdf_with_fallback(input_path: Path, output_path: Path, title: str, args) -> tuple[str | None, dict]:
    attempts = []
    reportlab_python = str(args.reportlab_python or "").strip()
    reportlab_exporter = str(args.reportlab_pdf_exporter or "").strip()
    if reportlab_python and reportlab_exporter and Path(reportlab_python).exists() and Path(reportlab_exporter).exists():
        reportlab_cmd = [
            reportlab_python,
            str(Path(reportlab_exporter).resolve()),
            "--input",
            str(input_path),
            "--output",
            str(output_path),
            "--title",
            title,
        ]
        reportlab = run_pdf_command(reportlab_cmd, timeout_seconds=240)
        reportlab["method"] = "reportlab"
        reportlab["valid_pdf"] = pdf_is_complete(output_path)
        attempts.append(reportlab)
        if reportlab.get("returncode") == 0 and reportlab["valid_pdf"]:
            return str(output_path), {
                "method": "reportlab",
                "output": str(output_path),
                "attempts": attempts,
            }

    chrome_cmd = [
        sys.executable,
        str(Path(args.pdf_exporter).resolve()),
        "--input",
        str(input_path),
        "--output",
        str(output_path),
        "--title",
        title,
    ]
    chrome = run_pdf_command(chrome_cmd, timeout_seconds=180)
    chrome["method"] = "chrome_edge"
    chrome["valid_pdf"] = pdf_is_complete(output_path)
    attempts.append(chrome)
    if chrome.get("returncode") == 0 and chrome["valid_pdf"]:
        return str(output_path), {
            "method": "chrome_edge",
            "output": str(output_path),
            "attempts": attempts,
        }

    return None, {
        "method": None,
        "output": str(output_path),
        "warning": "All PDF export methods failed.",
        "attempts": attempts,
    }


def pct(value) -> str:
    if value is None:
        return "N/A"
    try:
        return f"{float(value):+.2%}"
    except Exception:
        return "N/A"


def fmt_num(value) -> str:
    if value is None:
        return "N/A"
    try:
        return f"{float(value):.2f}"
    except Exception:
        return "N/A"


def safe_float(value):
    try:
        if value is None:
            return None
        if value != value:
            return None
        return float(value)
    except Exception:
        return None


def trading_return(closes, offset: int):
    if len(closes) <= offset:
        return None
    latest = safe_float(closes[-1])
    prior = safe_float(closes[-1 - offset])
    if latest is None or prior in (None, 0):
        return None
    return latest / prior - 1.0


def load_symbol_context(symbol: str, label: str, analysis_date: str) -> dict:
    import yfinance as yf

    cache_dir = os.environ.get("TRADINGAGENTS_CACHE_DIR")
    if cache_dir:
        try:
            tz_cache = Path(cache_dir) / "yfinance_tz"
            tz_cache.mkdir(parents=True, exist_ok=True)
            yf.set_tz_cache_location(str(tz_cache))
        except Exception:
            pass

    analysis_dt = datetime.strptime(analysis_date, "%Y-%m-%d")
    start_dt = analysis_dt - timedelta(days=140)
    end_dt = analysis_dt + timedelta(days=1)
    record = {
        "symbol": symbol,
        "label": label,
        "source": "Yahoo Finance via yfinance",
        "status": "unavailable",
    }
    data = yf.download(
        symbol,
        start=start_dt.strftime("%Y-%m-%d"),
        end=end_dt.strftime("%Y-%m-%d"),
        auto_adjust=True,
        progress=False,
        multi_level_index=False,
    )
    if data.empty:
        record["error"] = "empty dataframe"
        return record
    data = data.reset_index()
    if "Date" not in data.columns or "Close" not in data.columns:
        record["error"] = f"missing Date/Close columns: {list(data.columns)}"
        return record
    data["Date"] = data["Date"].dt.tz_localize(None)
    data = data[data["Date"] <= analysis_dt].sort_values("Date")
    if data.empty:
        record["error"] = "no row on or before analysis_date"
        return record
    closes = [safe_float(v) for v in data["Close"].tolist()]
    closes = [v for v in closes if v is not None]
    latest = safe_float(closes[-1]) if closes else None
    sma20 = sum(closes[-20:]) / 20 if len(closes) >= 20 else None
    sma50 = sum(closes[-50:]) / 50 if len(closes) >= 50 else None
    record.update(
        {
            "status": "ok",
            "latest_date": data.iloc[-1]["Date"].strftime("%Y-%m-%d"),
            "close": latest,
            "return_5d": trading_return(closes, 5),
            "return_20d": trading_return(closes, 20),
            "sma20": sma20,
            "sma50": sma50,
            "close_vs_sma20": (latest / sma20 - 1.0) if latest is not None and sma20 not in (None, 0) else None,
            "close_vs_sma50": (latest / sma50 - 1.0) if latest is not None and sma50 not in (None, 0) else None,
        }
    )
    return record


def classify_market_regime(records: dict[str, dict]) -> list[str]:
    notes = []
    vix = records.get("^VIX", {})
    vix_close = vix.get("close")
    if vix_close is not None:
        if vix_close < 15:
            notes.append("VIX below 15: volatility regime is calm.")
        elif vix_close < 20:
            notes.append("VIX 15-20: volatility is normal-to-moderate.")
        elif vix_close < 30:
            notes.append("VIX 20-30: risk hedging demand is elevated.")
        else:
            notes.append("VIX above 30: volatility stress regime.")
    spy = records.get("SPY", {})
    for symbol, label in (
        ("QQQ", "mega-cap growth/technology"),
        ("IWM", "small-cap risk appetite"),
        ("TLT", "long-duration Treasuries/rate pressure"),
    ):
        row = records.get(symbol, {})
        rel20 = row.get("relative_to_spy_20d")
        if rel20 is None:
            continue
        if rel20 > 0.01:
            notes.append(f"{symbol} is outperforming SPY over 20 trading days: {label} is supportive.")
        elif rel20 < -0.01:
            notes.append(f"{symbol} is lagging SPY over 20 trading days: {label} is a headwind.")
        else:
            notes.append(f"{symbol} is close to SPY over 20 trading days: {label} is neutral.")
    if spy.get("close_vs_sma20") is not None:
        notes.append(
            "SPY is above its 20-day average." if spy["close_vs_sma20"] >= 0 else "SPY is below its 20-day average."
        )
    return notes


def build_market_regime_snapshot(ticker: str, analysis_date: str, run_dir: Path) -> tuple[dict, str, str]:
    symbols = {
        "SPY": "S&P 500 baseline",
        "QQQ": "Nasdaq 100 / technology growth",
        "IWM": "Russell 2000 / small-cap risk appetite",
        "TLT": "20+ year Treasuries / duration and rate pressure",
        "^VIX": "CBOE VIX volatility index",
    }
    records = {symbol: load_symbol_context(symbol, label, analysis_date) for symbol, label in symbols.items()}
    spy = records.get("SPY", {})
    for symbol, row in records.items():
        if symbol in {"SPY", "^VIX"}:
            row["relative_to_spy_5d"] = None
            row["relative_to_spy_20d"] = None
            continue
        for key in ("5d", "20d"):
            row_return = row.get(f"return_{key}")
            spy_return = spy.get(f"return_{key}")
            row[f"relative_to_spy_{key}"] = (
                row_return - spy_return
                if row_return is not None and spy_return is not None
                else None
            )

    regime_notes = classify_market_regime(records)
    snapshot = {
        "ticker": ticker,
        "analysis_date": analysis_date,
        "data_source": "Yahoo Finance via yfinance",
        "point_in_time_rule": "Only rows with Date <= analysis_date are used.",
        "symbols": records,
        "regime_notes": regime_notes,
    }

    lines = [
        "## \u81ea\u52a8\u5e02\u573a\u73af\u5883\u5feb\u7167",
        "",
        "- \u6570\u636e\u6e90\uff1aYahoo Finance via yfinance",
        f"- \u622a\u6b62\u65e5\u671f\uff1a{analysis_date}\uff08\u53ea\u4f7f\u7528\u8be5\u65e5\u671f\u6216\u4e4b\u524d\u7684\u6570\u636e\uff09",
        "- \u7528\u9014\uff1a\u7ed9 Market Analyst \u548c\u540e\u7eed Bull/Bear\u3001Trader\u3001Risk\u3001Portfolio Manager \u63d0\u4f9b\u5e02\u573a\u73af\u5883\u80cc\u666f\uff1b\u4e0d\u662f\u5355\u72ec\u4e70\u5356\u4fe1\u53f7\u3002",
        "",
        "| Symbol | \u542b\u4e49 | \u6700\u65b0\u65e5\u671f | Close | 5\u65e5 | 20\u65e5 | \u76f8\u5bf9SPY 5\u65e5 | \u76f8\u5bf9SPY 20\u65e5 | Close vs 20SMA | Close vs 50SMA |",
        "|---|---|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for symbol, row in records.items():
        lines.append(
            f"| {symbol} | {row.get('label', '')} | {row.get('latest_date', 'N/A')} | "
            f"{fmt_num(row.get('close'))} | {pct(row.get('return_5d'))} | {pct(row.get('return_20d'))} | "
            f"{pct(row.get('relative_to_spy_5d'))} | {pct(row.get('relative_to_spy_20d'))} | "
            f"{pct(row.get('close_vs_sma20'))} | {pct(row.get('close_vs_sma50'))} |"
        )
    if regime_notes:
        lines.extend(["", "### \u73af\u5883\u89e3\u8bfb"])
        lines.extend(f"- {note}" for note in regime_notes)
    markdown = "\n".join(lines) + "\n"
    prompt = (
        f"Primary analysis ticker remains {ticker}. Do not replace the ticker in tool calls.\n"
        f"Use the following point-in-time market regime context as additional evidence. "
        f"It was fetched from Yahoo Finance via yfinance and uses only rows with Date <= {analysis_date}. "
        f"Use it in the reasoning and summarize the key implications when relevant; do not reproduce the full table in the final report.\n\n"
        f"{markdown}"
    )
    (run_dir / "market_regime_snapshot.json").write_text(
        json.dumps(snapshot, ensure_ascii=False, indent=2, default=str),
        encoding="utf-8",
    )
    (run_dir / "market_regime_snapshot.md").write_text(markdown, encoding="utf-8")
    return snapshot, markdown, prompt


def install_market_regime_context(cli_main, regime_prompt: str, run_dir: Path | None = None) -> None:
    original_graph_cls = cli_main.TradingAgentsGraph

    class MarketRegimeTradingAgentsGraph(original_graph_cls):
        def __init__(self, *args, **kwargs):
            super().__init__(*args, **kwargs)
            if run_dir is not None:
                try:
                    market_tools = {}
                    for name, tool_obj in self.tool_nodes.get("market").tools_by_name.items():
                        func = getattr(tool_obj, "func", None)
                        market_tools[name] = {
                            "tool_name": getattr(tool_obj, "name", None),
                            "func_name": getattr(func, "__name__", None),
                            "func_module": getattr(func, "__module__", None),
                            "is_local_market_patch": getattr(func, "__name__", "") in {
                                "deterministic_get_stock_data",
                                "deterministic_get_indicators",
                            },
                        }

                    from tradingagents.agents.analysts import market_analyst as market_analyst_module
                    from tradingagents.graph import setup as graph_setup_module
                    from tradingagents.graph import trading_graph as trading_graph_module

                    runtime_audit = {
                        "graph_class_wrapped": True,
                        "graph_class_name": type(self).__name__,
                        "market_tool_node_tools": market_tools,
                        "market_tool_node_uses_local_stock_data": market_tools.get("get_stock_data", {}).get("is_local_market_patch"),
                        "market_tool_node_uses_local_indicators": market_tools.get("get_indicators", {}).get("is_local_market_patch"),
                        "market_analyst_module_factory": getattr(market_analyst_module.create_market_analyst, "__name__", None),
                        "graph_setup_factory": getattr(graph_setup_module.create_market_analyst, "__name__", None),
                        "trading_graph_get_stock_data": getattr(trading_graph_module.get_stock_data, "name", None),
                        "trading_graph_get_stock_data_func": getattr(getattr(trading_graph_module.get_stock_data, "func", None), "__name__", None),
                        "trading_graph_get_indicators": getattr(trading_graph_module.get_indicators, "name", None),
                        "trading_graph_get_indicators_func": getattr(getattr(trading_graph_module.get_indicators, "func", None), "__name__", None),
                        "combined_context_contains_market_evidence": "\u786e\u5b9a\u6027\u4e2a\u80a1\u5e02\u573a\u8bc1\u636e" in regime_prompt,
                        "combined_context_contains_core_indicator_matrix": "\u6838\u5fc3\u6280\u672f\u6307\u6807\u77e9\u9635" in regime_prompt,
                        "combined_context_contains_market_regime": "\u81ea\u52a8\u5e02\u573a\u73af\u5883\u5feb\u7167" in regime_prompt,
                    }
                    (run_dir / "runtime_patch_audit_pre_run.json").write_text(
                        json.dumps(runtime_audit, ensure_ascii=False, indent=2, default=str),
                        encoding="utf-8",
                    )
                except Exception as exc:
                    (run_dir / "runtime_patch_audit_pre_run_error.txt").write_text(
                        traceback.format_exc() + f"\n{exc}",
                        encoding="utf-8",
                    )
            original_create_initial_state = self.propagator.create_initial_state

            def create_initial_state_with_market_regime(*state_args, **state_kwargs):
                state = original_create_initial_state(*state_args, **state_kwargs)
                messages = list(state.get("messages", []))
                messages.append(("human", regime_prompt))
                state["messages"] = messages
                if run_dir is not None:
                    try:
                        audit = {
                            "message_count_after_injection": len(messages),
                            "last_message_role": messages[-1][0] if messages and isinstance(messages[-1], tuple) else None,
                            "last_message_chars": len(str(messages[-1][1])) if messages and isinstance(messages[-1], tuple) else None,
                            "last_message_contains_market_evidence": "\u786e\u5b9a\u6027\u4e2a\u80a1\u5e02\u573a\u8bc1\u636e" in str(messages[-1]),
                            "last_message_contains_core_indicator_matrix": "\u6838\u5fc3\u6280\u672f\u6307\u6807\u77e9\u9635" in str(messages[-1]),
                            "last_message_contains_market_regime": "\u81ea\u52a8\u5e02\u573a\u73af\u5883\u5feb\u7167" in str(messages[-1]),
                        }
                        (run_dir / "initial_state_injection_audit.json").write_text(
                            json.dumps(audit, ensure_ascii=False, indent=2),
                            encoding="utf-8",
                        )
                    except Exception:
                        pass
                return state

            self.propagator.create_initial_state = create_initial_state_with_market_regime

    cli_main.TradingAgentsGraph = MarketRegimeTradingAgentsGraph


def insert_market_regime_into_report(report_path: Path, market_regime_markdown: str) -> None:
    original = report_path.read_text(encoding="utf-8", errors="replace")
    if "## \u81ea\u52a8\u5e02\u573a\u73af\u5883\u5feb\u7167" in original:
        return
    lines = original.splitlines()
    insert_at = 1 if lines and lines[0].startswith("#") else 0
    enhanced = (
        "\n".join(lines[:insert_at])
        + ("\n\n" if insert_at else "")
        + market_regime_markdown.strip()
        + "\n\n---\n\n"
        + "\n".join(lines[insert_at:])
        + "\n"
    )
    report_path.write_text(enhanced, encoding="utf-8")


EXECUTION_LABELS = {
    "BUY_NOW": "\u73b0\u5728\u53ef\u4e70 / \u5f53\u524d\u6761\u4ef6\u5df2\u6ee1\u8db3\uff0c\u53ef\u6309\u4ed3\u4f4d\u548c\u6b62\u635f\u89c4\u5219\u6267\u884c",
    "BUY_PULLBACK": "\u7b49\u56de\u8e29\u4e70 / \u65b9\u5411\u504f\u591a\uff0c\u4f46\u9700\u7b49\u652f\u6491\u6216\u5747\u7ebf\u533a\u95f4\u4f01\u7a33",
    "BUY_BREAKOUT_CONFIRM": "\u7b49\u7a81\u7834\u786e\u8ba4\u4e70 / \u9700\u7a81\u7834\u963b\u529b\u5e76\u51fa\u73b0\u8ddf\u968f\u786e\u8ba4",
    "HOLD_EXISTING": "\u5df2\u6709\u4ed3\u4f4d\u6301\u6709 / \u4e0d\u5efa\u8bae\u5f53\u524d\u65b0\u5f00\u4ed3",
    "REDUCE_OR_EXIT": "\u51cf\u4ed3\u6216\u9000\u51fa / \u98ce\u9669\u5df2\u4e0a\u5347\u6216\u5931\u6548\u6761\u4ef6\u63a5\u8fd1\u89e6\u53d1",
    "WATCH_ONLY": "\u53ea\u89c2\u5bdf / \u8bc1\u636e\u6df7\u5408\u6216\u4e0d\u8db3\uff0c\u6682\u4e0d\u4ea4\u6613",
    "NO_TRADE": "\u4e0d\u4ea4\u6613 / \u5f53\u524d\u98ce\u9669\u6536\u76ca\u6bd4\u6216\u6570\u636e\u8d28\u91cf\u4e0d\u652f\u6301\u4ea4\u6613",
}


def build_execution_context(
    *,
    decision_mode: str,
    position_status: str,
    risk_profile: str,
    horizon: str,
    style: str,
) -> tuple[dict, str]:
    mode_defs = {
        "trade_entry": "\u77ed\u7ebf\u5165\u573a\u51b3\u7b56\uff1a\u91cd\u70b9\u5224\u65ad\u5f53\u524d\u5206\u6790\u65e5\u9644\u8fd1\u662f\u5426\u503c\u5f97\u65b0\u5f00\u4ed3\u6216\u52a0\u4ed3\u3002",
        "position_management": "\u5df2\u6709\u4ed3\u4f4d\u7ba1\u7406\uff1a\u91cd\u70b9\u5224\u65ad\u7ee7\u7eed\u6301\u6709\u3001\u52a0\u4ed3\u3001\u51cf\u4ed3\u6216\u79bb\u573a\u3002",
        "allocation": "\u7ec4\u5408\u914d\u7f6e\u89c6\u89d2\uff1a\u91cd\u70b9\u5224\u65ad\u76f8\u5bf9\u57fa\u51c6\u6743\u91cd\u7684\u589e\u51cf\u914d\u3002",
    }
    position_defs = {
        "none": "\u9ed8\u8ba4\u65e0\u5df2\u6709\u4ed3\u4f4d\uff0c\u8bf7\u76f4\u63a5\u5224\u65ad\u65b0\u8d44\u91d1\u73b0\u5728\u662f\u5426\u503c\u5f97\u5165\u573a\u3002",
        "existing": "\u5047\u8bbe\u7528\u6237\u5df2\u6709\u4ed3\u4f4d\uff0c\u8bf7\u4f18\u5148\u7ed9\u51fa\u6301\u6709/\u52a0\u4ed3/\u51cf\u4ed3/\u79bb\u573a\u7ba1\u7406\u3002",
        "unknown": "\u4ed3\u4f4d\u672a\u660e\uff0c\u8bf7\u5206\u5f00\u5199\u660e\u65b0\u5f00\u4ed3\u548c\u5df2\u6709\u4ed3\u4f4d\u7684\u4e0d\u540c\u52a8\u4f5c\u3002",
    }
    risk_defs = {
        "conservative": "\u4fdd\u5b88\uff1a\u5b81\u613f\u9519\u8fc7\uff0c\u4f18\u5148\u7b49\u56de\u8e29/\u7a81\u7834\u540e\u786e\u8ba4\uff0cBUY_NOW \u95e8\u69db\u6700\u9ad8\u3002",
        "balanced": "\u5e73\u8861\uff1a\u82e5\u8d8b\u52bf\u3001\u91cf\u80fd/\u52a8\u80fd\u3001\u98ce\u9669\u6536\u76ca\u6bd4\u548c\u6b62\u635f\u4f4d\u90fd\u6e05\u695a\uff0c\u53ef\u5141\u8bb8\u8bd5\u63a2\u6027\u5165\u573a\u3002",
        "aggressive_short": "\u77ed\u7ebf\u6fc0\u8fdb\uff1a\u52a8\u91cf\u89e6\u53d1\u65f6\u53ef\u66f4\u65e9\u7ed9\u8bd5\u4ed3\uff0c\u4f46\u5fc5\u987b\u5199\u660e\u66f4\u7d27\u6b62\u635f\u548c\u5c0f\u4ed3\u4f4d\u3002",
    }

    normalized_mode = decision_mode if decision_mode in mode_defs else "trade_entry"
    normalized_position = position_status if position_status in position_defs else "none"
    normalized_risk = risk_profile if risk_profile in risk_defs else "balanced"
    context = {
        "decision_mode": normalized_mode,
        "decision_mode_definition": mode_defs[normalized_mode],
        "position_status": normalized_position,
        "position_status_definition": position_defs[normalized_position],
        "risk_profile": normalized_risk,
        "risk_profile_definition": risk_defs[normalized_risk],
        "horizon": horizon,
        "style": style,
        "hard_execution_labels": EXECUTION_LABELS,
    }

    prompt = textwrap.dedent(
        f"""
        ## Local execution intent

        This run is not only an allocation opinion. Use the following local execution intent while weighing analyst, trader, risk, and portfolio-manager conclusions.

        - DecisionMode: {normalized_mode} - {mode_defs[normalized_mode]}
        - PositionStatus: {normalized_position} - {position_defs[normalized_position]}
        - RiskProfile: {normalized_risk} - {risk_defs[normalized_risk]}
        - Target horizon: {horizon}
        - Style: {style}

        Keep the upstream Portfolio Manager rating scale unchanged: Buy / Overweight / Hold / Underweight / Sell.
        In addition, when the final decision is written, map the rating and evidence to exactly one hard execution label:
        {", ".join(EXECUTION_LABELS.keys())}.

        Important interpretation rules:
        - Overweight is not automatically BUY_NOW. If the setup is favorable but the entry is extended, unresolved, or needs confirmation, use BUY_PULLBACK or BUY_BREAKOUT_CONFIRM.
        - For DecisionMode=trade_entry and PositionStatus=none, answer the fresh-entry question directly: whether new money should enter now, wait for a trigger, or avoid the trade.
        - BUY_NOW is allowed under the selected risk profile only when current conditions already satisfy the entry setup, the invalidation level is clear, and the report supports a defined risk/reward.
        - Do not use temperature/randomness to become more bullish. Be more direct by applying the execution intent and risk profile consistently.
        """
    ).strip()
    return context, prompt


def install_portfolio_manager_execution_patch(execution_prompt: str, run_dir: Path) -> None:
    """Patch Portfolio Manager inputs locally so the final decision sees execution intent."""
    from tradingagents.agents.managers import portfolio_manager as pm_module

    original_factory = pm_module.create_portfolio_manager

    def create_portfolio_manager_with_local_execution_policy(llm):
        original_node = original_factory(llm)

        def portfolio_manager_node_with_execution_policy(state):
            patched_state = dict(state)
            risk_state = dict(patched_state.get("risk_debate_state") or {})
            history = str(risk_state.get("history", ""))
            risk_state["history"] = execution_prompt + "\n\n---\n\n" + history
            patched_state["risk_debate_state"] = risk_state
            for key in ("investment_plan", "trader_investment_plan"):
                if key in patched_state:
                    patched_state[key] = str(patched_state.get(key) or "") + "\n\n" + execution_prompt
            return original_node(patched_state)

        return portfolio_manager_node_with_execution_policy

    pm_module.create_portfolio_manager = create_portfolio_manager_with_local_execution_policy
    try:
        import tradingagents.agents as agents_pkg
        agents_pkg.create_portfolio_manager = create_portfolio_manager_with_local_execution_policy
    except Exception:
        pass
    try:
        from tradingagents.graph import setup as graph_setup_module
        graph_setup_module.create_portfolio_manager = create_portfolio_manager_with_local_execution_policy
    except Exception:
        pass

    (run_dir / "portfolio_manager_execution_policy.json").write_text(
        json.dumps(
            {
                "enabled": True,
                "scope": "local wrapper only; upstream TradingAgents files are not modified",
                "patched_factory": "create_portfolio_manager_with_local_execution_policy",
                "prompt_chars": len(execution_prompt),
            },
            ensure_ascii=False,
            indent=2,
        ),
        encoding="utf-8",
    )


def extract_execution_label(action_plan_text: str) -> str | None:
    labels = set(EXECUTION_LABELS)
    section = action_plan_text
    if "\u6700\u7ec8\u6267\u884c\u6807\u7b7e" in action_plan_text:
        section = action_plan_text.split("\u6700\u7ec8\u6267\u884c\u6807\u7b7e", 1)[1]
    match = re.search(r"\u6267\u884c\u6807\u7b7e\s*[:\uff1a]\s*`?\*?([A-Z_]+)", section)
    if match and match.group(1) in labels:
        return match.group(1)
    for label in labels:
        if label in section:
            return label
    return None


def append_execution_verdict_to_report(
    report_path: Path,
    action_plan_path: Path,
    execution_context: dict,
) -> dict:
    action_plan_text = action_plan_path.read_text(encoding="utf-8", errors="replace")
    label = extract_execution_label(action_plan_text)
    label_text = label or "UNRECOGNIZED"
    meaning = EXECUTION_LABELS.get(label_text, "\u672a\u80fd\u4ece action plan \u7a33\u5b9a\u8bc6\u522b\u6267\u884c\u6807\u7b7e")
    marker = "## \u672c\u5730\u6267\u884c\u6807\u7b7e"
    original = report_path.read_text(encoding="utf-8", errors="replace").rstrip()
    if marker in original:
        original = original.split(marker, 1)[0].rstrip()
    block = textwrap.dedent(
        f"""

        ---

        {marker}

        - \u6765\u6e90\uff1a\u672c\u5730 wrapper \u6839\u636e TradingAgents complete report \u751f\u6210\u7684 action plan\uff1b\u4e0d\u4fee\u6539 upstream \u539f\u59cb agent \u4ee3\u7801\u3002
        - \u539f\u751f Portfolio Manager rating \u4fdd\u7559\u4e3a\u7ec4\u5408\u89c6\u89d2\uff1b\u672c\u6bb5\u662f\u4ea4\u6613\u6267\u884c\u89c6\u89d2\u7684\u786c\u6807\u7b7e\u3002
        - \u6267\u884c\u6807\u7b7e\uff1a`{label_text}`
        - \u4e2d\u6587\u52a8\u4f5c\uff1a{meaning}
        - DecisionMode\uff1a`{execution_context.get("decision_mode")}`
        - PositionStatus\uff1a`{execution_context.get("position_status")}`
        - RiskProfile\uff1a`{execution_context.get("risk_profile")}`
        - Horizon / Style\uff1a`{execution_context.get("horizon")}` / `{execution_context.get("style")}`
        - \u8be6\u7ec6\u89e6\u53d1\u3001\u5931\u6548\u548c\u4ed3\u4f4d\u89c4\u5219\u89c1\uff1a`{action_plan_path.name}`
        """
    ).rstrip()
    report_path.write_text(original + "\n" + block + "\n", encoding="utf-8")
    return {
        "label": label_text,
        "meaning": meaning,
        "appended_to_complete_report": True,
    }


def _series_return(closes, offset: int):
    return trading_return(closes, offset)


def _rolling_max_drawdown(values) -> float | None:
    clean = [safe_float(v) for v in values]
    clean = [v for v in clean if v is not None and v > 0]
    if not clean:
        return None
    peak = clean[0]
    max_dd = 0.0
    for value in clean:
        peak = max(peak, value)
        drawdown = value / peak - 1.0
        max_dd = min(max_dd, drawdown)
    return max_dd


def _median(values):
    clean = sorted(v for v in values if v is not None)
    if not clean:
        return None
    mid = len(clean) // 2
    if len(clean) % 2:
        return clean[mid]
    return (clean[mid - 1] + clean[mid]) / 2


def _rsi_bucket(value) -> str:
    value = safe_float(value)
    if value is None:
        return "unknown"
    if value >= 70:
        return "overbought"
    if value >= 55:
        return "strong"
    if value >= 45:
        return "neutral"
    if value >= 30:
        return "weak"
    return "oversold"


def _setup_signature(row) -> tuple | None:
    close = safe_float(row.get("Close"))
    sma20 = safe_float(row.get("sma20"))
    sma50 = safe_float(row.get("sma50"))
    sma200 = safe_float(row.get("sma200"))
    if close is None or sma20 is None or sma50 is None or sma200 is None:
        return None
    return (
        close > sma20,
        close > sma50,
        close > sma200,
        sma20 > sma50,
        sma50 > sma200,
        _rsi_bucket(row.get("rsi14")),
    )


CORE_MARKET_INDICATORS = (
    ("close_10_ema", "10 EMA", "short trend / entry timing"),
    ("close_20_sma", "20 SMA", "short trend baseline"),
    ("close_50_sma", "50 SMA", "medium trend / dynamic support"),
    ("close_200_sma", "200 SMA", "long trend filter"),
    ("macd", "MACD", "momentum"),
    ("macds", "MACD Signal", "momentum signal"),
    ("macdh", "MACD Histogram", "momentum acceleration"),
    ("rsi", "RSI", "momentum / overbought-oversold"),
    ("boll", "Bollinger Mid", "volatility baseline"),
    ("boll_ub", "Bollinger Upper", "upper volatility band"),
    ("boll_lb", "Bollinger Lower", "lower volatility band"),
    ("atr", "ATR", "range / stop sizing"),
    ("vwma", "VWMA", "volume-weighted trend confirmation"),
    ("mfi", "MFI", "volume-adjusted momentum"),
)


def _indicator_record(stock_df, name: str, label: str, role: str) -> dict:
    try:
        series = stock_df[name]
        latest = safe_float(series.iloc[-1])
        previous_5 = safe_float(series.iloc[-6]) if len(series) > 5 else None
        previous_20 = safe_float(series.iloc[-21]) if len(series) > 20 else None
        return {
            "indicator": name,
            "label": label,
            "role": role,
            "latest": latest,
            "change_5d": (latest - previous_5) if latest is not None and previous_5 is not None else None,
            "change_20d": (latest - previous_20) if latest is not None and previous_20 is not None else None,
            "status": "ok",
        }
    except Exception as exc:
        return {
            "indicator": name,
            "label": label,
            "role": role,
            "latest": None,
            "change_5d": None,
            "change_20d": None,
            "status": f"unavailable: {type(exc).__name__}",
        }


def _forward_setup_stats(df, current_signature: tuple | None, horizon: int) -> dict:
    if current_signature is None or df.empty or len(df) <= horizon + 1:
        return {"horizon_trading_days": horizon, "sample_count": 0}
    matches = []
    closes = df["Close"].tolist()
    for idx in range(0, len(df) - horizon):
        row = df.iloc[idx]
        if _setup_signature(row) != current_signature:
            continue
        start = safe_float(closes[idx])
        end = safe_float(closes[idx + horizon])
        if start in (None, 0) or end is None:
            continue
        matches.append(end / start - 1.0)
    return {
        "horizon_trading_days": horizon,
        "sample_count": len(matches),
        "win_rate": (sum(1 for value in matches if value > 0) / len(matches)) if matches else None,
        "average_forward_return": (sum(matches) / len(matches)) if matches else None,
        "median_forward_return": _median(matches),
        "best_forward_return": max(matches) if matches else None,
        "worst_forward_return": min(matches) if matches else None,
    }


def build_market_analysis_evidence(
    ticker: str,
    analysis_date: str,
    run_dir: Path,
    price_lookback_days: int = 365,
) -> tuple[dict, str, str]:
    """Build deterministic market evidence so the Market Analyst does not choose its own window."""
    import pandas as pd
    import yfinance as yf
    from stockstats import wrap
    from tradingagents.dataflows.stockstats_utils import load_ohlcv
    from tradingagents.dataflows.symbol_utils import normalize_symbol
    from tradingagents.dataflows.utils import safe_ticker_component

    cache_dir = os.environ.get("TRADINGAGENTS_CACHE_DIR")
    if cache_dir:
        try:
            tz_cache = Path(cache_dir) / "yfinance_tz"
            tz_cache.mkdir(parents=True, exist_ok=True)
            yf.set_tz_cache_location(str(tz_cache))
        except Exception:
            pass

    analysis_dt = pd.to_datetime(analysis_date)
    raw = None
    source_detail = "TradingAgents original OHLCV stack via load_ohlcv/yfinance cache"
    if cache_dir:
        safe_symbol = safe_ticker_component(normalize_symbol(ticker))
        frames = []
        for cached_file in sorted(Path(cache_dir).glob(f"{safe_symbol}-YFin-data-*.csv")):
            try:
                cached = pd.read_csv(cached_file, on_bad_lines="skip", encoding="utf-8")
                if cached.empty or "Close" not in cached.columns:
                    continue
                if "Date" not in cached.columns:
                    for candidate in ("index", "Datetime", "date"):
                        if candidate in cached.columns:
                            cached = cached.rename(columns={candidate: "Date"})
                            break
                if "Date" not in cached.columns:
                    continue
                cached["_cache_file"] = cached_file.name
                frames.append(cached)
            except Exception:
                continue
        if frames:
            raw = pd.concat(frames, ignore_index=True)
            raw["Date"] = pd.to_datetime(raw["Date"], errors="coerce")
            raw = raw.dropna(subset=["Date"]).sort_values("Date")
            raw = raw.drop_duplicates(subset=["Date"], keep="last")
            source_detail = f"TradingAgents/yfinance cached CSV under {cache_dir}"
    if raw is None:
        raw = load_ohlcv(ticker, analysis_date).copy()
    raw["Date"] = pd.to_datetime(raw["Date"], errors="coerce")
    raw = raw.dropna(subset=["Date"]).sort_values("Date")
    raw = raw[raw["Date"] <= analysis_dt]
    cutoff = analysis_dt - pd.Timedelta(days=price_lookback_days)
    df = raw[raw["Date"] >= cutoff].copy()
    if df.empty:
        df = raw.tail(252).copy()
    if df.empty:
        raise RuntimeError(f"No point-in-time OHLCV rows for {ticker} on or before {analysis_date}.")

    close = pd.to_numeric(df["Close"], errors="coerce")
    volume = pd.to_numeric(df.get("Volume"), errors="coerce") if "Volume" in df.columns else None
    df["sma10"] = close.rolling(10).mean()
    df["sma20"] = close.rolling(20).mean()
    df["sma50"] = close.rolling(50).mean()
    df["sma200"] = close.rolling(200).mean()
    delta = close.diff()
    gain = delta.clip(lower=0).rolling(14).mean()
    loss = (-delta.clip(upper=0)).rolling(14).mean()
    rs = gain / loss.replace(0, pd.NA)
    df["rsi14"] = 100 - (100 / (1 + rs))
    returns = close.pct_change()
    stock_df = wrap(df.copy())
    core_indicators = {
        name: _indicator_record(stock_df, name, label, role)
        for name, label, role in CORE_MARKET_INDICATORS
    }

    latest = df.iloc[-1]
    latest_close = safe_float(latest.get("Close"))
    latest_volume = safe_float(latest.get("Volume"))
    volume_20d_avg = safe_float(volume.tail(20).mean()) if volume is not None and len(volume.dropna()) else None
    signature = _setup_signature(latest)
    rows_count = int(len(df))
    trading_days_span = rows_count

    evidence = {
        "ticker": ticker.upper(),
        "analysis_date": analysis_date,
        "data_source": source_detail,
        "point_in_time_rule": "Only rows with Date <= analysis_date are used.",
        "price_lookback_days": price_lookback_days,
        "rows_used": rows_count,
        "first_row": df.iloc[0]["Date"].strftime("%Y-%m-%d"),
        "latest_row": latest["Date"].strftime("%Y-%m-%d"),
        "latest_close": latest_close,
        "latest_volume": latest_volume,
        "returns": {
            "5d": _series_return(close.tolist(), 5),
            "10d": _series_return(close.tolist(), 10),
            "20d": _series_return(close.tolist(), 20),
            "60d": _series_return(close.tolist(), 60),
            "120d": _series_return(close.tolist(), 120),
            "252d": _series_return(close.tolist(), 252),
        },
        "trend": {
            "sma10": safe_float(latest.get("sma10")),
            "sma20": safe_float(latest.get("sma20")),
            "sma50": safe_float(latest.get("sma50")),
            "sma200": safe_float(latest.get("sma200")),
            "close_vs_sma20": (latest_close / safe_float(latest.get("sma20")) - 1.0) if latest_close is not None and safe_float(latest.get("sma20")) not in (None, 0) else None,
            "close_vs_sma50": (latest_close / safe_float(latest.get("sma50")) - 1.0) if latest_close is not None and safe_float(latest.get("sma50")) not in (None, 0) else None,
            "close_vs_sma200": (latest_close / safe_float(latest.get("sma200")) - 1.0) if latest_close is not None and safe_float(latest.get("sma200")) not in (None, 0) else None,
            "rsi14": safe_float(latest.get("rsi14")),
            "rsi_bucket": _rsi_bucket(latest.get("rsi14")),
        },
        "core_indicators": core_indicators,
        "core_indicator_policy": {
            "source": "precomputed by local wrapper from the fixed OHLCV window",
            "count": len(core_indicators),
            "reason": "Core indicators are supplied deterministically so the Market Analyst is not limited by the upstream prompt's optional 'up to 8 indicators' tool-call guidance.",
        },
        "risk": {
            "annualized_vol_20d": safe_float(returns.tail(20).std() * (252 ** 0.5)),
            "annualized_vol_60d": safe_float(returns.tail(60).std() * (252 ** 0.5)),
            "max_drawdown_window": _rolling_max_drawdown(close.tolist()),
            "volume_vs_20d_avg": (latest_volume / volume_20d_avg - 1.0) if latest_volume is not None and volume_20d_avg not in (None, 0) else None,
        },
        "simple_setup_backtest": {
            "setup_signature": str(signature),
            "definition": "same signs for close>SMA20, close>SMA50, close>SMA200, SMA20>SMA50, SMA50>SMA200, and RSI bucket; forward returns use only historical rows before or on analysis_date.",
            "5d": _forward_setup_stats(df, signature, 5),
            "10d": _forward_setup_stats(df, signature, 10),
            "20d": _forward_setup_stats(df, signature, 20),
        },
    }

    lines = [
        "## \u786e\u5b9a\u6027\u4e2a\u80a1\u5e02\u573a\u8bc1\u636e",
        "",
        f"- \u6570\u636e\u6e90\uff1a{source_detail}",
        f"- \u622a\u6b62\u65e5\u671f\uff1a{analysis_date}\uff08\u4ec5\u4f7f\u7528\u8be5\u65e5\u671f\u6216\u4e4b\u524d\u7684\u6570\u636e\uff09",
        f"- \u4ef7\u683c\u7a97\u53e3\uff1a\u5411\u524d {price_lookback_days} \u4e2a\u81ea\u7136\u65e5\uff0c\u5b9e\u9645 {trading_days_span} \u4e2a\u4ea4\u6613\u884c\uff08{evidence['first_row']} \u81f3 {evidence['latest_row']}\uff09",
        "- \u7528\u9014\uff1a\u7ed9 Market Analyst \u56fa\u5b9a\u4ef7\u683c\u7a97\u53e3\u3001\u8d8b\u52bf\u3001\u98ce\u9669\u548c\u7b80\u5355\u5386\u53f2\u5f62\u6001\u68c0\u67e5\uff0c\u51cf\u5c11\u6a21\u578b\u81ea\u884c\u9009\u7a97\u53e3\u7684 drift\u3002",
        "",
        "### \u6536\u76ca\u548c\u8d8b\u52bf",
        "",
        "| \u9879\u76ee | \u6570\u503c |",
        "|---|---:|",
        f"| Latest close | {fmt_num(evidence['latest_close'])} |",
        f"| 5D return | {pct(evidence['returns']['5d'])} |",
        f"| 10D return | {pct(evidence['returns']['10d'])} |",
        f"| 20D return | {pct(evidence['returns']['20d'])} |",
        f"| 60D return | {pct(evidence['returns']['60d'])} |",
        f"| 120D return | {pct(evidence['returns']['120d'])} |",
        f"| 252D return | {pct(evidence['returns']['252d'])} |",
        f"| Close vs 20SMA | {pct(evidence['trend']['close_vs_sma20'])} |",
        f"| Close vs 50SMA | {pct(evidence['trend']['close_vs_sma50'])} |",
        f"| Close vs 200SMA | {pct(evidence['trend']['close_vs_sma200'])} |",
        f"| RSI14 | {fmt_num(evidence['trend']['rsi14'])} ({evidence['trend']['rsi_bucket']}) |",
        f"| 20D annualized volatility | {pct(evidence['risk']['annualized_vol_20d'])} |",
        f"| 60D annualized volatility | {pct(evidence['risk']['annualized_vol_60d'])} |",
        f"| Max drawdown in window | {pct(evidence['risk']['max_drawdown_window'])} |",
        f"| Volume vs 20D avg | {pct(evidence['risk']['volume_vs_20d_avg'])} |",
        "",
        "### \u6838\u5fc3\u6280\u672f\u6307\u6807\u77e9\u9635",
        "",
        "- \u8fd9\u4e9b\u6307\u6807\u7531\u672c\u5730 wrapper \u57fa\u4e8e\u56fa\u5b9a OHLCV \u7a97\u53e3\u9884\u5148\u8ba1\u7b97\uff0c\u4e0d\u53d7 upstream \u201c\u6700\u591a 8 \u4e2a\u6307\u6807\u201d\u5de5\u5177\u8c03\u7528\u5efa\u8bae\u9650\u5236\u3002",
        "",
        "| Indicator | Role | Latest | 5D change | 20D change | Status |",
        "|---|---|---:|---:|---:|---|",
    ]
    for name, row in evidence["core_indicators"].items():
        lines.append(
            f"| {row['label']} (`{name}`) | {row['role']} | "
            f"{fmt_num(row.get('latest'))} | {fmt_num(row.get('change_5d'))} | "
            f"{fmt_num(row.get('change_20d'))} | {row.get('status')} |"
        )
    lines.extend([
        "",
        "### \u5f53\u524d\u5f62\u6001\u7684\u7b80\u5355\u5386\u53f2\u68c0\u67e5",
        "",
        "| Horizon | Sample | Win rate | Avg forward return | Median | Worst | Best |",
        "|---:|---:|---:|---:|---:|---:|---:|",
    ])
    for key in ("5d", "10d", "20d"):
        stats = evidence["simple_setup_backtest"][key]
        lines.append(
            f"| {stats['horizon_trading_days']}D | {stats.get('sample_count', 0)} | "
            f"{pct(stats.get('win_rate'))} | {pct(stats.get('average_forward_return'))} | "
            f"{pct(stats.get('median_forward_return'))} | {pct(stats.get('worst_forward_return'))} | "
            f"{pct(stats.get('best_forward_return'))} |"
        )
    lines.extend([
        "",
        "\u6ce8\uff1a\u8fd9\u4e0d\u662f\u5b8c\u6574\u7b56\u7565\u56de\u6d4b\uff0c\u53ea\u662f\u5bf9\u5f53\u524d\u4ef7\u683c/\u5747\u7ebf/RSI \u5f62\u6001\u5728\u8fc7\u53bb\u4e00\u5e74\u5185\u7684\u7b80\u5355\u524d\u5411\u6536\u76ca\u68c0\u67e5\u3002\u6837\u672c\u5c11\u65f6\u5fc5\u987b\u964d\u4f4e\u7f6e\u4fe1\u5ea6\u3002",
    ])
    markdown = "\n".join(lines) + "\n"
    prompt = (
        f"Primary analysis ticker remains {ticker}. Use this deterministic point-in-time market evidence "
        f"as part of the Market Analyst evidence base. It fixes the price lookback to {price_lookback_days} "
        f"calendar days ending on {analysis_date}, includes trend/risk metrics and a small historical setup check, "
        "and should contribute to the final reasoning. Summarize only the key implications in the report; do not reproduce the full table unless necessary. Do not treat it as a standalone trading signal.\n\n"
        f"{markdown}"
    )
    (run_dir / "market_analysis_evidence.json").write_text(
        json.dumps(evidence, ensure_ascii=False, indent=2, default=str),
        encoding="utf-8",
    )
    (run_dir / "market_analysis_evidence.md").write_text(markdown, encoding="utf-8")
    return evidence, markdown, prompt


def install_market_tool_window_patch(
    analysis_date: str,
    run_dir: Path,
    price_lookback_days: int = 365,
    indicator_lookback_days: int = 90,
) -> None:
    """Patch Market Analyst tools locally so the LLM cannot drift date windows."""
    from langchain_core.tools import tool
    from tradingagents.agents import utils as agent_utils_pkg
    from tradingagents.agents.analysts import market_analyst as market_analyst_module
    from tradingagents.agents.utils import agent_utils
    from tradingagents.agents.utils import core_stock_tools, technical_indicators_tools
    from tradingagents.dataflows.interface import route_to_vendor
    import yfinance as yf

    cache_dir = os.environ.get("TRADINGAGENTS_CACHE_DIR")
    if cache_dir:
        try:
            tz_cache = Path(cache_dir) / "yfinance_tz"
            tz_cache.mkdir(parents=True, exist_ok=True)
            yf.set_tz_cache_location(str(tz_cache))
        except Exception:
            pass

    fixed_end_dt = datetime.strptime(analysis_date, "%Y-%m-%d")
    fixed_start = (fixed_end_dt - timedelta(days=price_lookback_days)).strftime("%Y-%m-%d")
    fixed_end = analysis_date

    @tool("get_stock_data")
    def deterministic_get_stock_data(
        symbol: Annotated[str, "ticker symbol of the company"],
        start_date: Annotated[str, "Start date in yyyy-mm-dd format"],
        end_date: Annotated[str, "End date in yyyy-mm-dd format"],
    ) -> str:
        """Retrieve stock price data using the locally fixed Market Analyst lookback window."""
        requested = {
            "symbol": symbol,
            "llm_requested_start_date": start_date,
            "llm_requested_end_date": end_date,
            "forced_start_date": fixed_start,
            "forced_end_date": fixed_end,
            "price_lookback_days": price_lookback_days,
        }
        with (run_dir / "market_tool_window_calls.jsonl").open("a", encoding="utf-8") as fh:
            fh.write(json.dumps({"tool": "get_stock_data", **requested}, ensure_ascii=False) + "\n")
        body = route_to_vendor("get_stock_data", symbol, fixed_start, fixed_end)
        header = (
            f"# LOCAL WRAPPER NOTE: Market Analyst price window is fixed to {fixed_start} through {fixed_end} "
            f"({price_lookback_days} calendar days). LLM-requested window was {start_date} through {end_date}.\n"
        )
        return header + body

    @tool("get_indicators")
    def deterministic_get_indicators(
        symbol: Annotated[str, "ticker symbol of the company"],
        indicator: Annotated[str, "technical indicator to get the analysis and report of"],
        curr_date: Annotated[str, "The current trading date you are trading on, YYYY-mm-dd"],
        look_back_days: Annotated[int, "how many days to look back"] = indicator_lookback_days,
    ) -> str:
        """Retrieve indicators using the locally fixed Market Analyst indicator lookback window."""
        requested = {
            "symbol": symbol,
            "indicator": indicator,
            "llm_requested_curr_date": curr_date,
            "llm_requested_look_back_days": look_back_days,
            "forced_curr_date": fixed_end,
            "forced_look_back_days": indicator_lookback_days,
        }
        with (run_dir / "market_tool_window_calls.jsonl").open("a", encoding="utf-8") as fh:
            fh.write(json.dumps({"tool": "get_indicators", **requested}, ensure_ascii=False) + "\n")
        indicators = [item.strip().lower() for item in indicator.split(",") if item.strip()]
        results = []
        for ind in indicators:
            try:
                body = route_to_vendor("get_indicators", symbol, ind, fixed_end, indicator_lookback_days)
                results.append(
                    f"# LOCAL WRAPPER NOTE: Indicator lookback is fixed to {indicator_lookback_days} days ending {fixed_end}. "
                    f"LLM-requested curr_date/lookback was {curr_date}/{look_back_days}.\n{body}"
                )
            except ValueError as exc:
                results.append(str(exc))
        return "\n\n".join(results)

    core_stock_tools.get_stock_data = deterministic_get_stock_data
    technical_indicators_tools.get_indicators = deterministic_get_indicators
    agent_utils.get_stock_data = deterministic_get_stock_data
    agent_utils.get_indicators = deterministic_get_indicators
    agent_utils_pkg.get_stock_data = deterministic_get_stock_data
    agent_utils_pkg.get_indicators = deterministic_get_indicators
    market_analyst_module.get_stock_data = deterministic_get_stock_data
    market_analyst_module.get_indicators = deterministic_get_indicators
    try:
        from tradingagents.graph import trading_graph as trading_graph_module
        trading_graph_module.get_stock_data = deterministic_get_stock_data
        trading_graph_module.get_indicators = deterministic_get_indicators
    except Exception:
        pass

    policy = {
        "enabled": True,
        "scope": "local wrapper only; upstream TradingAgents files are not modified",
        "price_lookback_days": price_lookback_days,
        "forced_stock_data_start": fixed_start,
        "forced_stock_data_end": fixed_end,
        "indicator_lookback_days": indicator_lookback_days,
        "tool_call_log": str(run_dir / "market_tool_window_calls.jsonl"),
    }
    (run_dir / "market_tool_window_policy.json").write_text(
        json.dumps(policy, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )


def install_market_analyst_prompt_patch(run_dir: Path) -> None:
    """Patch the local Market Analyst prompt so core indicators are not capped at eight."""
    from langchain_core.prompts import ChatPromptTemplate, MessagesPlaceholder
    from tradingagents.agents import create_market_analyst as package_create_market_analyst
    from tradingagents.agents import utils as agent_utils_pkg
    from tradingagents.agents.analysts import market_analyst as market_analyst_module
    from tradingagents.agents.utils.agent_utils import (
        get_instrument_context_from_state,
        get_language_instruction,
    )

    def create_market_analyst_with_local_policy(llm):
        def market_analyst_node(state):
            current_date = state["trade_date"]
            instrument_context = get_instrument_context_from_state(state)

            tools = [
                market_analyst_module.get_stock_data,
                market_analyst_module.get_indicators,
                market_analyst_module.get_verified_market_snapshot,
            ]

            supported_indicators = ", ".join(name for name, _, _ in CORE_MARKET_INDICATORS)
            system_message = (
                "You are a trading assistant tasked with analyzing financial markets. "
                "Local wrapper policy: before this node runs, the conversation includes deterministic point-in-time market evidence. "
                "That evidence contains a fixed OHLCV window, returns, risk metrics, a simple historical setup check, and a full core technical indicator matrix. "
                "Use that deterministic evidence as part of your primary evidence base; do not ignore it and do not treat it as a post-processing appendix. "
                "The core indicator matrix is not capped at eight indicators. It currently covers: "
                f"{supported_indicators}. "
                "The get_indicators tool is still available for targeted follow-up or clarification, but 'up to eight' should be treated only as optional extra tool-call guidance, not as a limit on the indicators you analyze. "
                "The local wrapper also fixes get_stock_data and get_indicators windows; if your requested dates differ, the wrapper overrides them and records the override in market_tool_window_calls.jsonl. "
                "Before writing the final market report, call get_verified_market_snapshot for this ticker and the current date, and treat it as the source of truth for exact OHLCV, price-level, and indicator-value claims. "
                "If another tool output conflicts with the verified snapshot or deterministic evidence, flag the discrepancy rather than inventing a reconciled number. "
                "Do not claim historical validation, support/resistance bounces, or exact percentage moves unless they are directly supported by tool output or the deterministic evidence with concrete dates and prices. "
                "In your final market report, summarize the deterministic market evidence, the core indicator matrix, trend/risk state, data limitations, and whether the simple setup check has enough samples to deserve confidence; do not dump the full evidence tables. "
                "Provide specific, actionable insights with supporting evidence to help traders make informed decisions. "
                "Append a Markdown table at the end of the report to organize key points."
                + get_language_instruction()
            )

            prompt = ChatPromptTemplate.from_messages(
                [
                    (
                        "system",
                        "You are a helpful AI assistant, collaborating with other assistants."
                        " Use the provided tools to progress towards answering the question."
                        " If you are unable to fully answer, that's OK; another assistant with different tools"
                        " will help where you left off. Execute what you can to make progress."
                        " If you or any other assistant has the FINAL TRANSACTION PROPOSAL: **BUY/HOLD/SELL** or deliverable,"
                        " prefix your response with FINAL TRANSACTION PROPOSAL: **BUY/HOLD/SELL** so the team knows to stop."
                        " You have access to the following tools: {tool_names}."
                        " Today's date is {current_date}; treat it as 'now' for all analysis and tool-call date ranges. {instrument_context}\n"
                        "{system_message}",
                    ),
                    MessagesPlaceholder(variable_name="messages"),
                ]
            )

            prompt = prompt.partial(system_message=system_message)
            prompt = prompt.partial(tool_names=", ".join([tool.name for tool in tools]))
            prompt = prompt.partial(current_date=current_date)
            prompt = prompt.partial(instrument_context=instrument_context)

            chain = prompt | llm.bind_tools(tools)
            result = chain.invoke(state["messages"])

            report = ""
            if len(result.tool_calls) == 0:
                report = result.content

            return {
                "messages": [result],
                "market_report": report,
            }

        return market_analyst_node

    market_analyst_module.create_market_analyst = create_market_analyst_with_local_policy
    try:
        import tradingagents.agents as agents_pkg
        agents_pkg.create_market_analyst = create_market_analyst_with_local_policy
    except Exception:
        pass
    try:
        from tradingagents.graph import setup as graph_setup_module
        graph_setup_module.create_market_analyst = create_market_analyst_with_local_policy
    except Exception:
        pass

    policy = {
        "enabled": True,
        "scope": "local wrapper only; upstream TradingAgents files are not modified",
        "original_prompt_issue": "Upstream says choose up to 8 indicators. Local prompt treats that only as optional extra tool-call guidance.",
        "core_indicator_count": len(CORE_MARKET_INDICATORS),
        "core_indicators": [name for name, _, _ in CORE_MARKET_INDICATORS],
        "package_create_market_analyst_before_patch_repr": repr(package_create_market_analyst),
        "patched_create_market_analyst_name": create_market_analyst_with_local_policy.__name__,
    }
    (run_dir / "market_analyst_prompt_policy.json").write_text(
        json.dumps(policy, ensure_ascii=False, indent=2, default=str),
        encoding="utf-8",
    )


def load_trade_cycle_memory(repo_root: Path, ticker: str, max_chars: int = 16000) -> tuple[str, str]:
    memory_path = repo_root.parent / "memory" / "trade_cycle_memory.md"
    if not memory_path.exists():
        return "", str(memory_path)
    text = memory_path.read_text(encoding="utf-8", errors="replace")
    ticker_upper = ticker.upper()
    blocks = []
    for block in text.split("\n## "):
        candidate = block if block.startswith("## ") else "## " + block
        if ticker_upper in candidate.upper():
            blocks.append(candidate.strip())
    selected = "\n\n".join(blocks[-5:]) if blocks else ""
    if len(selected) > max_chars:
        selected = selected[-max_chars:]
    return selected, str(memory_path)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo-root", required=True)
    parser.add_argument("--run-dir", required=True)
    parser.add_argument("--ticker", required=True)
    parser.add_argument("--date", required=True)
    parser.add_argument("--quick-model", required=True)
    parser.add_argument("--deep-model", required=True)
    parser.add_argument("--reasoning-effort", default="")
    parser.add_argument("--research-depth", type=int, default=1)
    parser.add_argument("--pdf-exporter", required=True)
    parser.add_argument("--reportlab-pdf-exporter", default="")
    parser.add_argument("--reportlab-python", default="")
    parser.add_argument("--action-plan-generator", required=True)
    parser.add_argument("--action-plan-config", required=True)
    parser.add_argument("--market-events-config", default="")
    parser.add_argument("--horizon", default="2w")
    parser.add_argument("--style", default="short_trade")
    parser.add_argument("--decision-mode", default="trade_entry")
    parser.add_argument("--position-status", default="none")
    parser.add_argument("--risk-profile", default="balanced")
    parser.add_argument("--report-sections", default="short_trade,swing_hold,risk_stop,market_structure,data_quality")
    parser.add_argument("--skip-action-plan", action="store_true")
    parser.add_argument("--include-evidence-in-report", action="store_true")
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
        "provider": "openai",
        "quick_model": args.quick_model,
        "deep_model": args.deep_model,
        "reasoning_effort": args.reasoning_effort or None,
        "analysts": ["market", "social", "news", "fundamentals"],
        "research_depth": args.research_depth,
        "horizon": args.horizon,
        "style": args.style,
        "decision_mode": args.decision_mode,
        "position_status": args.position_status,
        "risk_profile": args.risk_profile,
        "report_sections": args.report_sections,
        "skip_action_plan": bool(args.skip_action_plan),
        "include_evidence_in_report": bool(args.include_evidence_in_report),
        "output_language": "Chinese",
        "key_source": "OPENAI_API_KEY environment variable",
        "fred_api_key_present": bool(os.environ.get("FRED_API_KEY")),
        "alpha_vantage_api_key_present": bool(os.environ.get("ALPHA_VANTAGE_API_KEY")),
        "market_regime_context": {
            "enabled": True,
            "symbols": ["SPY", "QQQ", "IWM", "TLT", "^VIX"],
            "source": "Yahoo Finance via yfinance",
            "point_in_time_rule": "Only rows with Date <= analysis_date are used.",
        },
        "market_tool_window_policy": {
            "enabled": True,
            "scope": "local wrapper only",
            "price_lookback_days": int(os.environ.get("TRADINGAGENTS_MARKET_PRICE_LOOKBACK_DAYS", "365")),
            "indicator_lookback_days": int(os.environ.get("TRADINGAGENTS_MARKET_INDICATOR_LOOKBACK_DAYS", "90")),
            "simple_setup_backtest": "5d/10d/20d forward returns for matching price/SMA/RSI setup over the fixed price window",
        },
        "market_analyst_prompt_policy": {
            "enabled": True,
            "scope": "local wrapper only",
            "core_indicator_count": len(CORE_MARKET_INDICATORS),
            "upstream_8_indicator_guidance": "overridden in the local prompt as optional extra tool-call guidance, not a cap on precomputed evidence",
        },
    }
    (run_dir / "run_command.json").write_text(
        json.dumps(command_info, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )

    start = time.perf_counter()
    success = False
    error_text = None
    final_report = None
    final_report_pdf = None
    action_plan = None
    action_plan_pdf = None
    pdf_export = {}
    action_plan_generation = {}
    action_plan_pdf_export = {}
    stats = {}
    probe = {}
    prompt_answers = []
    market_regime_snapshot = {}
    market_regime_markdown = ""
    market_regime_prompt = ""
    market_analysis_evidence = {}
    market_analysis_markdown = ""
    market_analysis_prompt = ""
    combined_market_markdown = ""
    execution_context = {}
    execution_context_prompt = ""
    execution_verdict = {}
    trade_cycle_memory_text = ""
    trade_cycle_memory_path = ""

    try:
        if not os.environ.get("OPENAI_API_KEY"):
            raise RuntimeError("OPENAI_API_KEY missing in process environment")

        from tradingagents.llm_clients import create_llm_client

        probe_kwargs = {}
        if args.reasoning_effort:
            probe_kwargs["reasoning_effort"] = args.reasoning_effort
        probe_llm = create_llm_client(
            provider="openai",
            model=args.quick_model,
            base_url=None,
            **probe_kwargs,
        ).get_llm()
        probe_response = probe_llm.invoke(
            "\u8bf7\u53ea\u7528\u4e2d\u6587\u56de\u590d\u4e00\u53e5\u8bdd\uff1a"
            "TradingAgents full OpenAI agent run is ready."
        )
        probe_content = getattr(probe_response, "content", "")
        probe = {
            "content": probe_content,
            "response_metadata": getattr(probe_response, "response_metadata", {}),
            "usage_metadata": getattr(probe_response, "usage_metadata", {}),
            "quality": text_quality_flags(str(probe_content)),
        }
        (run_dir / "openai_probe.json").write_text(
            json.dumps(probe, ensure_ascii=False, indent=2, default=str),
            encoding="utf-8",
        )
        if not str(probe.get("content") or "").strip():
            raise RuntimeError("OpenAI probe returned empty content")

        price_lookback_days = int(os.environ.get("TRADINGAGENTS_MARKET_PRICE_LOOKBACK_DAYS", "365"))
        indicator_lookback_days = int(os.environ.get("TRADINGAGENTS_MARKET_INDICATOR_LOOKBACK_DAYS", "90"))
        install_market_tool_window_patch(
            args.date,
            run_dir,
            price_lookback_days=price_lookback_days,
            indicator_lookback_days=indicator_lookback_days,
        )
        install_market_analyst_prompt_patch(run_dir)

        market_analysis_evidence, market_analysis_markdown, market_analysis_prompt = build_market_analysis_evidence(
            args.ticker,
            args.date,
            run_dir,
            price_lookback_days=price_lookback_days,
        )
        market_regime_snapshot, market_regime_markdown, market_regime_prompt = build_market_regime_snapshot(
            args.ticker,
            args.date,
            run_dir,
        )
        execution_context, execution_context_prompt = build_execution_context(
            decision_mode=args.decision_mode,
            position_status=args.position_status,
            risk_profile=args.risk_profile,
            horizon=args.horizon,
            style=args.style,
        )
        (run_dir / "execution_context.json").write_text(
            json.dumps(execution_context, ensure_ascii=False, indent=2, default=str),
            encoding="utf-8",
        )
        trade_cycle_memory_text, trade_cycle_memory_path = load_trade_cycle_memory(repo_root, args.ticker)
        combined_context_prompt = execution_context_prompt + "\n\n" + market_analysis_prompt + "\n\n" + market_regime_prompt
        if trade_cycle_memory_text:
            combined_context_prompt = (
                combined_context_prompt
                + "\n\nRecent closed trade-cycle memory for this ticker follows. "
                + "Use it as lessons learned, not as current market data:\n\n"
                + trade_cycle_memory_text
            )
        combined_market_markdown = market_analysis_markdown + "\n\n---\n\n" + market_regime_markdown
        ok_market_rows = [
            symbol
            for symbol, row in market_regime_snapshot.get("symbols", {}).items()
            if row.get("status") == "ok"
        ]
        if not ok_market_rows:
            raise RuntimeError("Market regime snapshot failed: no symbols returned usable Yahoo Finance rows.")

        import cli.main as cli_main
        from cli.models import AnalystType
        install_portfolio_manager_execution_patch(execution_context_prompt, run_dir)
        install_market_regime_context(cli_main, combined_context_prompt, run_dir)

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
                "analysts": [
                    AnalystType.MARKET,
                    AnalystType.SOCIAL,
                    AnalystType.NEWS,
                    AnalystType.FUNDAMENTALS,
                ],
                "research_depth": args.research_depth,
                "llm_provider": "openai",
                "backend_url": None,
                "shallow_thinker": args.quick_model,
                "deep_thinker": args.deep_model,
                "google_thinking_level": None,
                "openai_reasoning_effort": args.reasoning_effort or None,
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

        cli_main.DEFAULT_CONFIG["news_article_limit"] = 20
        cli_main.DEFAULT_CONFIG["global_news_article_limit"] = 10
        cli_main.DEFAULT_CONFIG["global_news_lookback_days"] = 7
        cli_main.DEFAULT_CONFIG["max_recur_limit"] = 120
        cli_main.DEFAULT_CONFIG["data_vendors"].update({
            "core_stock_apis": "yfinance,alpha_vantage",
            "technical_indicators": "yfinance,alpha_vantage",
            "fundamental_data": "yfinance,alpha_vantage",
            "news_data": "yfinance,alpha_vantage",
            "macro_data": "fred",
            "prediction_markets": "polymarket",
        })
        install_yfinance_news_window_patch(run_dir)
        install_reddit_resilience_patch(run_dir, repo_root)
        try:
            from tradingagents.dataflows import interface as dataflow_interface
            from tradingagents.dataflows import reddit as reddit_module
            from tradingagents.agents.analysts import sentiment_analyst as sentiment_module
            data_patch_audit = {
                "news_yfinance_vendor_func": getattr(
                    dataflow_interface.VENDOR_METHODS["get_news"]["yfinance"],
                    "__name__",
                    None,
                ),
                "reddit_dataflow_fetch_func": getattr(reddit_module.fetch_reddit_posts, "__name__", None),
                "reddit_sentiment_fetch_func": getattr(sentiment_module.fetch_reddit_posts, "__name__", None),
                "news_patch_active": getattr(
                    dataflow_interface.VENDOR_METHODS["get_news"]["yfinance"],
                    "__name__",
                    None,
                ) == "get_news_yfinance_windowed",
                "reddit_patch_active": (
                    getattr(reddit_module.fetch_reddit_posts, "__name__", None) == "fetch_reddit_posts_resilient"
                    and getattr(sentiment_module.fetch_reddit_posts, "__name__", None) == "fetch_reddit_posts_resilient"
                ),
            }
            (run_dir / "data_patch_audit.json").write_text(
                json.dumps(data_patch_audit, ensure_ascii=False, indent=2),
                encoding="utf-8",
            )
        except Exception:
            (run_dir / "data_patch_audit_error.txt").write_text(
                traceback.format_exc(),
                encoding="utf-8",
            )
        (run_dir / "news_fetch_policy.json").write_text(
            json.dumps(
                {
                    "company_news_policy": "Yahoo/yfinance over-fetches ticker news, filters to analysis window, then caps selected articles at news_article_limit.",
                    "news_article_limit": cli_main.DEFAULT_CONFIG["news_article_limit"],
                    "yahoo_fetch_count": min(max(cli_main.DEFAULT_CONFIG["news_article_limit"] * 10, 100), 300),
                    "fallback": "If Yahoo returns no articles inside the requested date window, route_to_vendor falls back to Alpha Vantage NEWS_SENTIMENT.",
                    "raw_snapshot": "raw_news_snapshot_<TICKER>_<START>_<END>.json is written when Yahoo ticker news is called.",
                },
                ensure_ascii=False,
                indent=2,
            ),
            encoding="utf-8",
        )
        (run_dir / "reddit_fetch_policy.json").write_text(
            json.dumps(
                {
                    "policy": "Reddit RSS is an auxiliary sentiment source. The wrapper caches subreddit RSS results and uses per-subreddit cooldowns after HTTP 429 to avoid repeated rate-limit retries.",
                    "cache_ttl_seconds": int(os.environ.get("TRADINGAGENTS_REDDIT_CACHE_TTL_SECONDS", "21600")),
                    "cooldown_seconds": int(os.environ.get("TRADINGAGENTS_REDDIT_COOLDOWN_SECONDS", "1800")),
                    "inter_request_delay_seconds": float(os.environ.get("TRADINGAGENTS_REDDIT_INTER_REQUEST_DELAY", "3.0")),
                    "snapshot": "reddit_snapshot_<TICKER>.json is written when Reddit sentiment is fetched.",
                    "fallback_behavior": "If Reddit is rate-limited, the sentiment analyst receives an explicit unavailable placeholder instead of repeated warning spam or fabricated posts.",
                },
                ensure_ascii=False,
                indent=2,
            ),
            encoding="utf-8",
        )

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
        if args.include_evidence_in_report and combined_market_markdown:
            insert_market_regime_into_report(named_report_path, combined_market_markdown)
        final_report_pdf_path = named_report_path.with_suffix(".pdf")
        final_report_pdf, pdf_export = export_pdf_with_fallback(
            named_report_path,
            final_report_pdf_path,
            f"{args.ticker.upper()} {args.date} Complete Report",
            args,
        )
        (run_dir / "pdf_export.json").write_text(
            json.dumps(pdf_export, ensure_ascii=False, indent=2, default=str),
            encoding="utf-8",
        )
        if final_report_pdf is None:
            pdf_export["warning"] = "PDF export failed; continuing to action plan generation."
            (run_dir / "pdf_export.json").write_text(
                json.dumps(pdf_export, ensure_ascii=False, indent=2, default=str),
                encoding="utf-8",
            )

        if args.skip_action_plan:
            action_plan_generation = {
                "skipped": True,
                "reason": "--skip-action-plan was set",
            }
            action_plan_pdf_export = {
                "skipped": True,
                "reason": "--skip-action-plan was set",
            }
            (run_dir / "action_plan_generation.json").write_text(
                json.dumps(action_plan_generation, ensure_ascii=False, indent=2, default=str),
                encoding="utf-8",
            )
            (run_dir / "action_plan_pdf_export.json").write_text(
                json.dumps(action_plan_pdf_export, ensure_ascii=False, indent=2, default=str),
                encoding="utf-8",
            )
        else:
            action_plan_path = report_save_path / (
                f"{safe_filename(args.ticker).upper()}_"
                f"{safe_filename(args.date)}_"
                f"{safe_filename(args.horizon)}_"
                f"{safe_filename(args.style)}_action_plan.md"
            )
            action_plan_cmd = [
                sys.executable,
                str(Path(args.action_plan_generator).resolve()),
                "--repo-root",
                str(repo_root),
                "--input",
                str(named_report_path),
                "--output",
                str(action_plan_path),
                "--ticker",
                args.ticker,
                "--date",
                args.date,
                "--horizon",
                args.horizon,
                "--style",
                args.style,
                "--decision-mode",
                execution_context.get("decision_mode", args.decision_mode),
                "--position-status",
                execution_context.get("position_status", args.position_status),
                "--risk-profile",
                execution_context.get("risk_profile", args.risk_profile),
                "--sections",
                args.report_sections,
                "--config",
                str(Path(args.action_plan_config).resolve()),
                "--provider",
                "openai",
                "--model",
                args.deep_model,
            ]
            if args.market_events_config:
                action_plan_cmd.extend([
                    "--market-events-config",
                    str(Path(args.market_events_config).resolve()),
                ])
            if args.reasoning_effort:
                action_plan_cmd.extend(["--reasoning-effort", args.reasoning_effort])
            action_plan_result = subprocess.run(
                action_plan_cmd,
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=300,
            )
            action_plan_generation = {
                "command": action_plan_cmd,
                "returncode": action_plan_result.returncode,
                "stdout": action_plan_result.stdout,
                "stderr": action_plan_result.stderr,
                "output": str(action_plan_path),
                "metadata": str(action_plan_path.with_suffix(".metadata.json")),
            }
            (run_dir / "action_plan_generation.json").write_text(
                json.dumps(action_plan_generation, ensure_ascii=False, indent=2, default=str),
                encoding="utf-8",
            )
            if action_plan_result.returncode != 0 or not action_plan_path.exists():
                raise RuntimeError(
                    "Action plan generation failed; see action_plan_generation.json for details."
                )
            action_plan = str(action_plan_path)

            action_plan_pdf_path = action_plan_path.with_suffix(".pdf")
            action_plan_pdf, action_plan_pdf_export = export_pdf_with_fallback(
                action_plan_path,
                action_plan_pdf_path,
                f"{args.ticker.upper()} {args.date} {args.horizon} Action Plan",
                args,
            )
            (run_dir / "action_plan_pdf_export.json").write_text(
                json.dumps(action_plan_pdf_export, ensure_ascii=False, indent=2, default=str),
                encoding="utf-8",
            )
            if action_plan_pdf is None:
                action_plan_pdf_export["warning"] = "Action plan PDF export failed; Markdown action plan was generated."
                (run_dir / "action_plan_pdf_export.json").write_text(
                    json.dumps(action_plan_pdf_export, ensure_ascii=False, indent=2, default=str),
                    encoding="utf-8",
                )
            execution_verdict = append_execution_verdict_to_report(
                named_report_path,
                action_plan_path,
                execution_context,
            )
            final_report_pdf, pdf_export = export_pdf_with_fallback(
                named_report_path,
                final_report_pdf_path,
                f"{args.ticker.upper()} {args.date} Complete Report",
                args,
            )
            pdf_export["note"] = "Complete report PDF was regenerated after appending the compact local execution verdict."
            (run_dir / "pdf_export.json").write_text(
                json.dumps(pdf_export, ensure_ascii=False, indent=2, default=str),
                encoding="utf-8",
            )
            if final_report_pdf is None:
                pdf_export["warning"] = "PDF export failed after local execution verdict append."
                (run_dir / "pdf_export.json").write_text(
                    json.dumps(pdf_export, ensure_ascii=False, indent=2, default=str),
                    encoding="utf-8",
                )

    except Exception:
        success = False
        error_text = traceback.format_exc()
        (run_dir / "error_traceback.txt").write_text(error_text, encoding="utf-8")
        print(error_text)
    finally:
        elapsed = time.perf_counter() - start

    report_text = ""
    if final_report and Path(final_report).exists():
        report_text = Path(final_report).read_text(encoding="utf-8", errors="replace")
    action_plan_text = ""
    if action_plan and Path(action_plan).exists():
        action_plan_text = Path(action_plan).read_text(encoding="utf-8", errors="replace")

    tokens_out = stats.get("tokens_out") or 0
    approx_tokens_per_second = round(tokens_out / elapsed, 2) if tokens_out else None
    summary = {
        "success": success,
        "error": error_text,
        "elapsed_seconds": round(elapsed, 2),
        "approx_output_tokens_per_second": approx_tokens_per_second,
        "stats": stats,
        "probe_content": probe.get("content"),
        "probe_quality": probe.get("quality"),
        "final_report": final_report,
        "final_report_pdf": final_report_pdf,
        "pdf_export": pdf_export,
        "final_report_quality": text_quality_flags(report_text),
        "market_regime_snapshot": market_regime_snapshot,
        "market_regime_snapshot_json": str(run_dir / "market_regime_snapshot.json"),
        "market_regime_snapshot_md": str(run_dir / "market_regime_snapshot.md"),
        "market_analysis_evidence": market_analysis_evidence,
        "market_analysis_evidence_json": str(run_dir / "market_analysis_evidence.json"),
        "market_analysis_evidence_md": str(run_dir / "market_analysis_evidence.md"),
        "market_tool_window_policy_json": str(run_dir / "market_tool_window_policy.json"),
        "market_tool_window_calls_jsonl": str(run_dir / "market_tool_window_calls.jsonl"),
        "market_analyst_prompt_policy_json": str(run_dir / "market_analyst_prompt_policy.json"),
        "portfolio_manager_execution_policy_json": str(run_dir / "portfolio_manager_execution_policy.json"),
        "runtime_patch_audit_pre_run_json": str(run_dir / "runtime_patch_audit_pre_run.json"),
        "initial_state_injection_audit_json": str(run_dir / "initial_state_injection_audit.json"),
        "data_patch_audit_json": str(run_dir / "data_patch_audit.json"),
        "market_analysis_evidence_in_complete_report": "## \u786e\u5b9a\u6027\u4e2a\u80a1\u5e02\u573a\u8bc1\u636e" in report_text,
        "market_regime_in_complete_report": "## \u81ea\u52a8\u5e02\u573a\u73af\u5883\u5feb\u7167" in report_text,
        "include_evidence_in_report": bool(args.include_evidence_in_report),
        "execution_context": execution_context,
        "execution_context_json": str(run_dir / "execution_context.json"),
        "execution_verdict": execution_verdict,
        "trade_cycle_memory_path": trade_cycle_memory_path,
        "trade_cycle_memory_chars_injected": len(trade_cycle_memory_text),
        "horizon": args.horizon,
        "style": args.style,
        "decision_mode": args.decision_mode,
        "position_status": args.position_status,
        "risk_profile": args.risk_profile,
        "report_sections": args.report_sections,
        "skip_action_plan": bool(args.skip_action_plan),
        "action_plan": action_plan,
        "action_plan_pdf": action_plan_pdf,
        "action_plan_generation": action_plan_generation,
        "action_plan_pdf_export": action_plan_pdf_export,
        "action_plan_quality": text_quality_flags(action_plan_text),
        "run_dir": str(run_dir),
        "tradingagents_results_dir": os.environ.get("TRADINGAGENTS_RESULTS_DIR"),
        "prompt_answers": prompt_answers,
    }
    (run_dir / "summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2, default=str),
        encoding="utf-8",
    )

    completion = {
        "success": success,
        "elapsed_seconds": summary.get("elapsed_seconds"),
        "final_report": final_report,
        "final_report_pdf": final_report_pdf,
        "action_plan": action_plan,
        "action_plan_pdf": action_plan_pdf,
        "execution_verdict": execution_verdict,
        "summary": str(run_dir / "summary.json"),
        "run_dir": str(run_dir),
    }
    print(json.dumps(completion, ensure_ascii=False, indent=2, default=str))
    return 0 if success else 1


if __name__ == "__main__":
    raise SystemExit(main())
'@ | Set-Content -Path $RunnerPath -Encoding UTF8

$SkipActionPlanArg = ""
if ($SkipActionPlan) {
    $SkipActionPlanArg = " --skip-action-plan"
}
$IncludeEvidenceInReportArg = ""
if ($IncludeEvidenceInReport) {
    $IncludeEvidenceInReportArg = " --include-evidence-in-report"
}

$CommandInfo = @"
Outer PowerShell command:
powershell -NoProfile -ExecutionPolicy Bypass -File "$PSCommandPath" -Ticker "$Ticker" -AnalysisDate "$AnalysisDate" -QuickModel "$QuickModel" -DeepModel "$DeepModel" -ReasoningEffort "$ReasoningEffort" -ResearchDepth "$ResearchDepth" -Horizon "$Horizon" -Style "$Style" -DecisionMode "$DecisionMode" -PositionStatus "$PositionStatus" -RiskProfile "$RiskProfile" -ReportSections "$ReportSections"$SkipActionPlanArg$IncludeEvidenceInReportArg

Inner Python command:
& "$VenvPython" "$RunnerPath" --repo-root "$RepoRoot" --run-dir "$RunDir" --ticker "$Ticker" --date "$AnalysisDate" --quick-model "$QuickModel" --deep-model "$DeepModel" --reasoning-effort "$ReasoningEffort" --research-depth "$ResearchDepth" --pdf-exporter "$PdfExporter" --reportlab-pdf-exporter "$ReportLabPdfExporter" --reportlab-python "$ReportLabPython" --action-plan-generator "$ActionPlanGenerator" --action-plan-config "$ActionPlanConfig" --market-events-config "$MarketEventsConfig" --horizon "$Horizon" --style "$Style" --decision-mode "$DecisionMode" --position-status "$PositionStatus" --risk-profile "$RiskProfile" --report-sections "$ReportSections"$SkipActionPlanArg$IncludeEvidenceInReportArg
"@
$CommandInfo | Set-Content -Path (Join-Path $RunDir "actual_command.txt") -Encoding UTF8

Push-Location $RepoRoot
try {
    $RunnerArgs = @(
        $RunnerPath,
        "--repo-root", $RepoRoot,
        "--run-dir", $RunDir,
        "--ticker", $Ticker,
        "--date", $AnalysisDate,
        "--quick-model", $QuickModel,
        "--deep-model", $DeepModel,
        "--reasoning-effort", $ReasoningEffort,
        "--research-depth", $ResearchDepth,
        "--pdf-exporter", $PdfExporter,
        "--reportlab-pdf-exporter", $ReportLabPdfExporter,
        "--reportlab-python", $ReportLabPython,
        "--action-plan-generator", $ActionPlanGenerator,
        "--action-plan-config", $ActionPlanConfig,
        "--market-events-config", $MarketEventsConfig,
        "--horizon", $Horizon,
        "--style", $Style,
        "--decision-mode", $DecisionMode,
        "--position-status", $PositionStatus,
        "--risk-profile", $RiskProfile,
        "--report-sections", $ReportSections
    )
    if ($SkipActionPlan) {
        $RunnerArgs += "--skip-action-plan"
    }
    if ($IncludeEvidenceInReport) {
        $RunnerArgs += "--include-evidence-in-report"
    }
    & $VenvPython @RunnerArgs 2>&1 |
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

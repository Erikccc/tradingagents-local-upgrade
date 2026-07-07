param(
    [string]$Ticker = "NVDA",
    [string]$AnalysisDate = "2026-06-26",
    [string]$QuickModel = "gpt-5.4-mini",
    [string]$DeepModel = "gpt-5.5",
    [string]$ReasoningEffort = "medium",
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
$RunDir = Join-Path $LogsRoot ("tradingagents_" + $SafeTickerLower + "_" + $SafeDate + "_minimal_" + $Stamp)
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
$env:TRADINGAGENTS_MAX_DEBATE_ROUNDS = "1"
$env:TRADINGAGENTS_MAX_RISK_ROUNDS = "1"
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

$RunnerPath = Join-Path $RunDir "_run_tradingagents_minimal.py"
$PdfExporter = (Resolve-Path (Join-Path $ScriptDir "markdown_report_to_pdf.py")).Path

@'
from __future__ import annotations

import argparse
import json
import logging
import os
import subprocess
import sys
import time
import traceback
from datetime import datetime
from pathlib import Path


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
    for term, weight in {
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
    }.items():
        if term in text:
            score += weight
    return score


def install_yfinance_news_window_patch(run_dir: Path) -> None:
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
        news = yf_retry(lambda: yf.Ticker(canonical).get_news(count=fetch_count))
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
            json.dumps(
                {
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
                },
                ensure_ascii=False,
                indent=2,
                default=str,
            ),
            encoding="utf-8",
        )
        if not selected:
            raise NoMarketDataError(
                ticker,
                canonical,
                f"Yahoo returned {len(news or [])} articles but none within {start_date}..{end_date}; falling back to the next configured news vendor.",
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


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--repo-root", required=True)
    parser.add_argument("--run-dir", required=True)
    parser.add_argument("--ticker", required=True)
    parser.add_argument("--date", required=True)
    parser.add_argument("--quick-model", required=True)
    parser.add_argument("--deep-model", required=True)
    parser.add_argument("--reasoning-effort", default="")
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
        "provider": "openai",
        "quick_model": args.quick_model,
        "deep_model": args.deep_model,
        "reasoning_effort": args.reasoning_effort or None,
        "analysts": ["market", "news"],
        "research_depth": 1,
        "output_language": "Chinese",
        "key_source": "OPENAI_API_KEY environment variable",
        "fred_api_key_present": bool(os.environ.get("FRED_API_KEY")),
        "alpha_vantage_api_key_present": bool(os.environ.get("ALPHA_VANTAGE_API_KEY")),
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
    pdf_export = {}
    stats = {}
    probe = {}
    prompt_answers = []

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
            "TradingAgents OpenAI API path is ready."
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
        cli_main.DEFAULT_CONFIG["max_recur_limit"] = 80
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

    report_text = ""
    if final_report and Path(final_report).exists():
        report_text = Path(final_report).read_text(encoding="utf-8", errors="replace")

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
        "run_dir": str(run_dir),
        "tradingagents_results_dir": os.environ.get("TRADINGAGENTS_RESULTS_DIR"),
        "prompt_answers": prompt_answers,
    }
    (run_dir / "summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2, default=str),
        encoding="utf-8",
    )

    print(json.dumps(summary, ensure_ascii=True, indent=2, default=str))
    return 0 if success else 1


if __name__ == "__main__":
    raise SystemExit(main())
'@ | Set-Content -Path $RunnerPath -Encoding UTF8

$CommandInfo = @"
Outer PowerShell command:
powershell -NoProfile -ExecutionPolicy Bypass -File "$PSCommandPath" -Ticker "$Ticker" -AnalysisDate "$AnalysisDate" -QuickModel "$QuickModel" -DeepModel "$DeepModel" -ReasoningEffort "$ReasoningEffort"

Inner Python command:
& "$VenvPython" "$RunnerPath" --repo-root "$RepoRoot" --run-dir "$RunDir" --ticker "$Ticker" --date "$AnalysisDate" --quick-model "$QuickModel" --deep-model "$DeepModel" --reasoning-effort "$ReasoningEffort" --pdf-exporter "$PdfExporter"
"@
$CommandInfo | Set-Content -Path (Join-Path $RunDir "actual_command.txt") -Encoding UTF8

Push-Location $RepoRoot
try {
    & $VenvPython $RunnerPath --repo-root $RepoRoot --run-dir $RunDir --ticker $Ticker --date $AnalysisDate --quick-model $QuickModel --deep-model $DeepModel --reasoning-effort $ReasoningEffort --pdf-exporter $PdfExporter 2>&1 |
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

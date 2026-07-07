from __future__ import annotations

import argparse
import json
import os
import re
import sys
import time
import traceback
from datetime import datetime, timedelta
from pathlib import Path
from typing import Any

import yfinance as yf


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_CYCLES_DIR = ROOT / "memory" / "trade_cycles"
DEFAULT_MEMORY_PATH = ROOT / "memory" / "trade_cycle_memory.md"
DEFAULT_INDEX_PATH = ROOT / "memory" / "trade_cycles_index.json"


def safe_name(value: str) -> str:
    cleaned = re.sub(r"[^A-Za-z0-9._-]+", "_", str(value).strip()).strip("._-")
    return cleaned or "UNKNOWN"


def today_str() -> str:
    return datetime.now().strftime("%Y-%m-%d")


def now_stamp() -> str:
    return datetime.now().strftime("%Y%m%d_%H%M%S")


def read_text(path: str | Path | None, max_chars: int | None = None) -> str:
    if not path:
        return ""
    p = Path(path)
    if not p.exists():
        return ""
    text = p.read_text(encoding="utf-8", errors="replace")
    if max_chars and len(text) > max_chars:
        return text[:max_chars] + "\n\n[TRUNCATED]\n"
    return text


def write_json(path: Path, payload: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(payload, ensure_ascii=False, indent=2, default=str) + "\n", encoding="utf-8")


def load_json(path: Path, default: Any) -> Any:
    if not path.exists():
        return default
    return json.loads(path.read_text(encoding="utf-8"))


def append_text(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    existing = path.read_text(encoding="utf-8", errors="replace") if path.exists() else ""
    sep = "\n\n" if existing.strip() else ""
    path.write_text(existing.rstrip() + sep + text.strip() + "\n", encoding="utf-8")


def pct(value: float | None) -> str:
    if value is None:
        return "N/A"
    return f"{value:+.2%}"


def fmt_num(value: float | None) -> str:
    if value is None:
        return "N/A"
    return f"{value:.2f}"


def safe_float(value: Any) -> float | None:
    try:
        if value is None:
            return None
        val = float(value)
        if val != val:
            return None
        return val
    except Exception:
        return None


def set_yfinance_cache(cache_dir: Path | None) -> None:
    if not cache_dir:
        return
    try:
        tz_cache = cache_dir / "yfinance_tz"
        tz_cache.mkdir(parents=True, exist_ok=True)
        yf.set_tz_cache_location(str(tz_cache))
    except Exception:
        pass


def get_ohlcv(symbol: str, analysis_date: str, lookback_days: int = 140) -> dict[str, Any]:
    analysis_dt = datetime.strptime(analysis_date, "%Y-%m-%d")
    start_dt = analysis_dt - timedelta(days=lookback_days)
    end_dt = analysis_dt + timedelta(days=1)
    data = yf.download(
        symbol,
        start=start_dt.strftime("%Y-%m-%d"),
        end=end_dt.strftime("%Y-%m-%d"),
        auto_adjust=True,
        progress=False,
        multi_level_index=False,
    )
    if data.empty:
        return {"symbol": symbol, "status": "unavailable", "error": "empty dataframe"}
    data = data.reset_index()
    if "Date" not in data.columns or "Close" not in data.columns:
        return {"symbol": symbol, "status": "unavailable", "error": f"missing columns: {list(data.columns)}"}
    data["Date"] = data["Date"].dt.tz_localize(None)
    data = data[data["Date"] <= analysis_dt].sort_values("Date")
    if data.empty:
        return {"symbol": symbol, "status": "unavailable", "error": "no row on or before analysis_date"}

    closes = [safe_float(v) for v in data["Close"].tolist()]
    closes = [v for v in closes if v is not None]
    latest_close = closes[-1] if closes else None
    previous_close = closes[-2] if len(closes) >= 2 else None
    sma20 = sum(closes[-20:]) / 20 if len(closes) >= 20 else None
    sma50 = sum(closes[-50:]) / 50 if len(closes) >= 50 else None

    def ret(offset: int) -> float | None:
        if latest_close is None or len(closes) <= offset:
            return None
        prior = closes[-1 - offset]
        return latest_close / prior - 1 if prior else None

    row = data.iloc[-1]
    return {
        "symbol": symbol,
        "status": "ok",
        "latest_date": row["Date"].strftime("%Y-%m-%d"),
        "open": safe_float(row.get("Open")),
        "high": safe_float(row.get("High")),
        "low": safe_float(row.get("Low")),
        "close": latest_close,
        "volume": safe_float(row.get("Volume")),
        "day_return": latest_close / previous_close - 1 if latest_close is not None and previous_close else None,
        "return_5d": ret(5),
        "return_20d": ret(20),
        "sma20": sma20,
        "sma50": sma50,
        "close_vs_sma20": latest_close / sma20 - 1 if latest_close is not None and sma20 else None,
        "close_vs_sma50": latest_close / sma50 - 1 if latest_close is not None and sma50 else None,
    }


def build_market_snapshot(ticker: str, analysis_date: str, cache_dir: Path | None = None) -> dict[str, Any]:
    set_yfinance_cache(cache_dir)
    symbols = {
        ticker.upper(): "cycle ticker",
        "SPY": "S&P 500 baseline",
        "QQQ": "Nasdaq 100 / technology growth",
        "IWM": "Russell 2000 / small-cap risk appetite",
        "TLT": "20+ year Treasuries / duration and rate pressure",
        "^VIX": "CBOE VIX volatility index",
    }
    records = {sym: {**get_ohlcv(sym, analysis_date), "label": label} for sym, label in symbols.items()}
    spy = records.get("SPY", {})
    for sym, row in records.items():
        if sym in {"SPY", "^VIX"}:
            row["relative_to_spy_5d"] = None
            row["relative_to_spy_20d"] = None
            continue
        for suffix in ("5d", "20d"):
            a = row.get(f"return_{suffix}")
            b = spy.get(f"return_{suffix}")
            row[f"relative_to_spy_{suffix}"] = a - b if a is not None and b is not None else None
    return {
        "ticker": ticker.upper(),
        "analysis_date": analysis_date,
        "source": "Yahoo Finance via yfinance",
        "point_in_time_rule": "Only rows with Date <= analysis_date are used.",
        "symbols": records,
    }


def market_snapshot_markdown(snapshot: dict[str, Any]) -> str:
    lines = [
        "## 市场与持仓快照",
        "",
        f"- 数据源：{snapshot.get('source')}",
        f"- 截止日期：{snapshot.get('analysis_date')}",
        "",
        "| Symbol | 含义 | 最新日期 | Close | 当日 | 5日 | 20日 | 相对SPY 5日 | 相对SPY 20日 | vs 20SMA | vs 50SMA |",
        "|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for sym, row in snapshot.get("symbols", {}).items():
        lines.append(
            f"| {sym} | {row.get('label', '')} | {row.get('latest_date', 'N/A')} | "
            f"{fmt_num(row.get('close'))} | {pct(row.get('day_return'))} | {pct(row.get('return_5d'))} | "
            f"{pct(row.get('return_20d'))} | {pct(row.get('relative_to_spy_5d'))} | "
            f"{pct(row.get('relative_to_spy_20d'))} | {pct(row.get('close_vs_sma20'))} | {pct(row.get('close_vs_sma50'))} |"
        )
    return "\n".join(lines) + "\n"


def cycle_dir_for(cycles_dir: Path, ticker: str, cycle_id: str) -> Path:
    return cycles_dir / f"{safe_name(ticker).upper()}_{safe_name(cycle_id)}"


def load_cycle(cycle_path: Path) -> dict[str, Any]:
    state_path = cycle_path / "cycle_state.json"
    if not state_path.exists():
        raise FileNotFoundError(f"cycle_state.json not found: {state_path}")
    return json.loads(state_path.read_text(encoding="utf-8"))


def save_cycle(cycle_path: Path, state: dict[str, Any]) -> None:
    write_json(cycle_path / "cycle_state.json", state)


def update_index(index_path: Path, state: dict[str, Any], cycle_path: Path) -> None:
    index = load_json(index_path, [])
    key = state["cycle_id"]
    index = [item for item in index if item.get("cycle_id") != key]
    index.append(
        {
            "cycle_id": key,
            "ticker": state["ticker"],
            "status": state["status"],
            "cycle_path": str(cycle_path),
            "entry_date": state.get("entry", {}).get("date"),
            "last_update_date": state.get("last_update_date"),
            "closed_date": state.get("closed", {}).get("date"),
            "updated_at": datetime.now().isoformat(timespec="seconds"),
        }
    )
    write_json(index_path, sorted(index, key=lambda x: (x.get("status", ""), x.get("updated_at", ""))))


def find_cycle(cycles_dir: Path, index_path: Path, ticker: str, cycle_id: str | None = None) -> Path:
    if cycle_id:
        path = cycle_dir_for(cycles_dir, ticker, cycle_id)
        if path.exists():
            return path
        raise FileNotFoundError(f"Cycle not found: {path}")
    index = load_json(index_path, [])
    matches = [
        item for item in index
        if item.get("ticker", "").upper() == ticker.upper() and item.get("status") == "open"
    ]
    if not matches:
        raise FileNotFoundError(f"No open cycle found for {ticker}. Pass -CycleId or start a cycle first.")
    matches.sort(key=lambda x: x.get("updated_at", ""), reverse=True)
    return Path(matches[0]["cycle_path"])


def make_llm(args):
    repo_root = Path(args.repo_root).resolve()
    sys.path.insert(0, str(repo_root))
    from tradingagents.llm_clients import create_llm_client

    kwargs = {}
    if getattr(args, "reasoning_effort", ""):
        kwargs["reasoning_effort"] = args.reasoning_effort
    return create_llm_client(
        provider="openai",
        model=args.model,
        base_url=None,
        **kwargs,
    ).get_llm()


def invoke_llm(args, prompt: str) -> str:
    if not os.environ.get("OPENAI_API_KEY"):
        raise RuntimeError("OPENAI_API_KEY is required for update/close trade cycle reports.")
    llm = make_llm(args)
    response = llm.invoke(prompt)
    return str(getattr(response, "content", "")).strip()


def command_start(args) -> int:
    cycles_dir = Path(args.cycles_dir).resolve()
    memory_path = Path(args.memory_path).resolve()
    index_path = Path(args.index_path).resolve()
    cycle_id = args.cycle_id or f"{args.entry_date}_{args.style}_{now_stamp()}"
    cycle_path = cycle_dir_for(cycles_dir, args.ticker, cycle_id)
    cycle_path.mkdir(parents=True, exist_ok=True)
    (cycle_path / "updates").mkdir(exist_ok=True)
    (cycle_path / "snapshots").mkdir(exist_ok=True)

    initial_report_path = str(Path(args.initial_report).resolve()) if args.initial_report else ""
    action_plan_path = str(Path(args.action_plan).resolve()) if args.action_plan else ""
    initial_report_excerpt = read_text(initial_report_path, max_chars=20000)
    action_plan_excerpt = read_text(action_plan_path, max_chars=12000)

    state = {
        "cycle_id": cycle_id,
        "ticker": args.ticker.upper(),
        "status": "open",
        "created_at": datetime.now().isoformat(timespec="seconds"),
        "horizon": args.horizon,
        "style": args.style,
        "side": args.side,
        "position_size": args.position_size,
        "entry": {
            "date": args.entry_date,
            "price": safe_float(args.entry_price),
            "note": args.entry_note,
        },
        "source_reports": {
            "initial_report": initial_report_path,
            "action_plan": action_plan_path,
        },
        "thesis": {
            "manual": args.thesis,
            "initial_report_excerpt_chars": len(initial_report_excerpt),
            "action_plan_excerpt_chars": len(action_plan_excerpt),
        },
        "updates": [],
        "last_update_date": None,
    }
    save_cycle(cycle_path, state)
    update_index(index_path, state, cycle_path)

    start_md = [
        f"# Trade Cycle Start: {args.ticker.upper()}",
        "",
        f"- Cycle ID: `{cycle_id}`",
        f"- Status: `open`",
        f"- Entry date: `{args.entry_date}`",
        f"- Entry price: `{args.entry_price or 'N/A'}`",
        f"- Side: `{args.side}`",
        f"- Position size: `{args.position_size or 'N/A'}`",
        f"- Horizon: `{args.horizon}`",
        f"- Style: `{args.style}`",
        "",
        "## Manual Thesis",
        "",
        args.thesis or "N/A",
        "",
        "## Source Reports",
        "",
        f"- Initial report: `{initial_report_path or 'N/A'}`",
        f"- Action plan: `{action_plan_path or 'N/A'}`",
    ]
    (cycle_path / "cycle_start.md").write_text("\n".join(start_md) + "\n", encoding="utf-8")

    print(json.dumps({"success": True, "cycle_path": str(cycle_path), "cycle_id": cycle_id}, ensure_ascii=False, indent=2))
    return 0


def command_update(args) -> int:
    cycles_dir = Path(args.cycles_dir).resolve()
    index_path = Path(args.index_path).resolve()
    cycle_path = find_cycle(cycles_dir, index_path, args.ticker, args.cycle_id)
    state = load_cycle(cycle_path)
    if state.get("status") != "open":
        raise RuntimeError(f"Cycle is not open: {state.get('status')}")

    analysis_date = args.analysis_date or today_str()
    snapshot = build_market_snapshot(state["ticker"], analysis_date, Path(args.cache_dir).resolve() if args.cache_dir else None)
    snapshot_md = market_snapshot_markdown(snapshot)
    snap_path = cycle_path / "snapshots" / f"{analysis_date}_market_snapshot.json"
    snap_md_path = cycle_path / "snapshots" / f"{analysis_date}_market_snapshot.md"
    write_json(snap_path, snapshot)
    snap_md_path.write_text(snapshot_md, encoding="utf-8")

    initial_report = read_text(state.get("source_reports", {}).get("initial_report"), max_chars=18000)
    action_plan = read_text(state.get("source_reports", {}).get("action_plan"), max_chars=12000)
    previous_updates = []
    for item in state.get("updates", [])[-5:]:
        path = item.get("report_path")
        if path:
            previous_updates.append(read_text(path, max_chars=5000))

    prompt = f"""
你是 TradingAgents 交易周期跟踪助手。现在不是重新生成完整 complete report，而是更新一个已经根据 TradingAgents 初始结论开仓/准备开仓的交易周期。

请只基于以下材料生成每日持仓更新报告，输出中文 Markdown。不要假装已经运行完整 TradingAgents，不要给长期配置报告。

必须包含这些固定章节：
1. 今日结论：继续持有 / 加仓 / 减仓 / 止损 / 止盈 / 暂不执行
2. 原始 thesis 是否仍成立
3. 入场、止损、止盈、失效条件检查
4. 市场环境变化：明确引用 SPY、QQQ、IWM、TLT、VIX
5. 明日操作计划
6. 风险提示
7. 结构化字段：action, confidence, thesis_status, stop_status, take_profit_status, invalidation_status

<cycle_state>
{json.dumps(state, ensure_ascii=False, indent=2, default=str)}
</cycle_state>

<today_market_snapshot>
{snapshot_md}
</today_market_snapshot>

<manual_note>
{args.note or ""}
</manual_note>

<initial_complete_report_excerpt>
{initial_report}
</initial_complete_report_excerpt>

<action_plan_excerpt>
{action_plan}
</action_plan_excerpt>

<previous_updates>
{chr(10).join(previous_updates)}
</previous_updates>
""".strip()

    started = time.perf_counter()
    report = invoke_llm(args, prompt)
    elapsed = time.perf_counter() - started
    if not report:
        raise RuntimeError("OpenAI returned empty update report.")

    report_path = cycle_path / "updates" / f"{analysis_date}_daily_update.md"
    report_path.write_text(report + "\n", encoding="utf-8")
    metadata = {
        "date": analysis_date,
        "cycle_id": state["cycle_id"],
        "ticker": state["ticker"],
        "model": args.model,
        "reasoning_effort": args.reasoning_effort,
        "elapsed_seconds": round(elapsed, 2),
        "report_path": str(report_path),
        "market_snapshot_json": str(snap_path),
        "market_snapshot_md": str(snap_md_path),
    }
    write_json(cycle_path / "updates" / f"{analysis_date}_daily_update.metadata.json", metadata)

    state.setdefault("updates", []).append(metadata)
    state["last_update_date"] = analysis_date
    save_cycle(cycle_path, state)
    update_index(index_path, state, cycle_path)

    print(json.dumps({"success": True, **metadata, "cycle_path": str(cycle_path)}, ensure_ascii=False, indent=2))
    return 0


def command_close(args) -> int:
    cycles_dir = Path(args.cycles_dir).resolve()
    memory_path = Path(args.memory_path).resolve()
    index_path = Path(args.index_path).resolve()
    cycle_path = find_cycle(cycles_dir, index_path, args.ticker, args.cycle_id)
    state = load_cycle(cycle_path)
    if state.get("status") == "closed":
        raise RuntimeError("Cycle is already closed.")

    close_date = args.close_date or today_str()
    state["closed"] = {
        "date": close_date,
        "price": safe_float(args.close_price),
        "reason": args.reason,
        "result_note": args.result_note,
    }

    update_texts = []
    for item in state.get("updates", []):
        path = item.get("report_path")
        if path:
            update_texts.append(read_text(path, max_chars=6000))

    prompt = f"""
你是 TradingAgents 交易周期复盘助手。请把下面这整个 trade cycle 压缩成未来可复用的 memory。

输出中文 Markdown，必须包含：
1. Cycle outcome
2. 初始 thesis 哪些对了
3. 初始 thesis 哪些错了或失效
4. 持仓期间最关键的信号
5. 执行纪律：是否遵守入场/止损/止盈/减仓计划
6. 下次同类交易应记住的 3-5 条经验
7. 一段 150-300 字的 memory 摘要，供未来 agent 读取

<cycle_state>
{json.dumps(state, ensure_ascii=False, indent=2, default=str)}
</cycle_state>

<updates>
{chr(10).join(update_texts)}
</updates>
""".strip()

    started = time.perf_counter()
    summary = invoke_llm(args, prompt)
    elapsed = time.perf_counter() - started
    if not summary:
        raise RuntimeError("OpenAI returned empty cycle summary.")

    summary_path = cycle_path / "cycle_close_summary.md"
    summary_path.write_text(summary + "\n", encoding="utf-8")
    state["status"] = "closed"
    state["closed"]["summary_path"] = str(summary_path)
    state["closed"]["closed_at"] = datetime.now().isoformat(timespec="seconds")
    save_cycle(cycle_path, state)
    update_index(index_path, state, cycle_path)

    memory_entry = "\n".join(
        [
            f"## {state['ticker']} Trade Cycle {state['cycle_id']}",
            "",
            f"- Status: closed",
            f"- Entry: {state.get('entry', {}).get('date')} @ {state.get('entry', {}).get('price')}",
            f"- Exit: {close_date} @ {args.close_price or 'N/A'}",
            f"- Side: {state.get('side')}",
            f"- Horizon/style: {state.get('horizon')} / {state.get('style')}",
            f"- Cycle path: `{cycle_path}`",
            "",
            summary.strip(),
        ]
    )
    append_text(memory_path, memory_entry)
    print(
        json.dumps(
            {
                "success": True,
                "cycle_path": str(cycle_path),
                "summary_path": str(summary_path),
                "memory_path": str(memory_path),
                "elapsed_seconds": round(elapsed, 2),
            },
            ensure_ascii=False,
            indent=2,
        )
    )
    return 0


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="Manage TradingAgents trade cycles.")
    parser.add_argument("--cycles-dir", default=str(DEFAULT_CYCLES_DIR))
    parser.add_argument("--memory-path", default=str(DEFAULT_MEMORY_PATH))
    parser.add_argument("--index-path", default=str(DEFAULT_INDEX_PATH))
    parser.add_argument("--repo-root", default=str(ROOT / "TradingAgents"))
    parser.add_argument("--cache-dir", default=str(ROOT / "cache"))
    sub = parser.add_subparsers(dest="command", required=True)

    start = sub.add_parser("start")
    start.add_argument("--ticker", required=True)
    start.add_argument("--cycle-id", default="")
    start.add_argument("--initial-report", default="")
    start.add_argument("--action-plan", default="")
    start.add_argument("--entry-date", required=True)
    start.add_argument("--entry-price", default="")
    start.add_argument("--entry-note", default="")
    start.add_argument("--side", default="long")
    start.add_argument("--position-size", default="")
    start.add_argument("--horizon", default="2w")
    start.add_argument("--style", default="short_trade")
    start.add_argument("--thesis", default="")
    start.set_defaults(func=command_start)

    update = sub.add_parser("update")
    update.add_argument("--ticker", required=True)
    update.add_argument("--cycle-id", default="")
    update.add_argument("--analysis-date", default="")
    update.add_argument("--note", default="")
    update.add_argument("--model", default="gpt-5.4-mini")
    update.add_argument("--reasoning-effort", default="medium")
    update.set_defaults(func=command_update)

    close = sub.add_parser("close")
    close.add_argument("--ticker", required=True)
    close.add_argument("--cycle-id", default="")
    close.add_argument("--close-date", default="")
    close.add_argument("--close-price", default="")
    close.add_argument("--reason", default="")
    close.add_argument("--result-note", default="")
    close.add_argument("--model", default="gpt-5.5")
    close.add_argument("--reasoning-effort", default="medium")
    close.set_defaults(func=command_close)

    return parser


def main() -> int:
    parser = build_parser()
    args = parser.parse_args()
    try:
        return args.func(args)
    except Exception:
        print(traceback.format_exc())
        return 1


if __name__ == "__main__":
    raise SystemExit(main())

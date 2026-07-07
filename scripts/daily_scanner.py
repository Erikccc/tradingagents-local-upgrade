from __future__ import annotations

import argparse
import csv
import json
import math
import re
import sys
from dataclasses import dataclass
from datetime import datetime, timedelta
from pathlib import Path
from typing import Any

import pandas as pd


CORE_CONTEXT_SYMBOLS = {
    "SPY": "S&P 500 baseline",
    "QQQ": "Nasdaq 100 / growth",
    "IWM": "Russell 2000 / risk appetite",
    "TLT": "20+ year Treasuries / duration",
    "^VIX": "CBOE VIX volatility index",
}

STATUS_LABELS = {
    "strong_buy_setup": "强候选，值得深跑",
    "buy_candidate_wait_confirm": "候选，等待确认",
    "hold_watch": "观察/持有，不急着深跑",
    "risk_elevated": "风险升高",
    "ignore": "暂时忽略",
    "data_missing": "数据缺失",
}

SETUP_LABELS = {
    "breakout_momentum_setup": "突破/动量候选",
    "pullback_setup": "回踩候选",
    "relative_strength_setup": "相对强度候选",
    "risk_breakdown": "风险破位",
    "none": "无明确 setup",
}

SCORE_MODEL = [
    ("趋势结构", 28, "收盘价是否站上 SMA20/SMA50/SMA200/EMA10/VWMA20。"),
    ("动能", 24, "RSI、MACD、5日和20日收益是否改善。"),
    ("相对强度", 18, "相对 SPY/QQQ 是否更强。"),
    ("成交量与流动性", 14, "相对成交量是否放大，20日成交额是否过关。"),
    ("风险与市场环境", 16, "ATR%、VIX、SPY 是否支持风险资产。"),
]

REFERENCE_RANGES = [
    {"indicator": "RSI14", "range": "<30", "meaning": "超卖，可能反弹，但不等于可以买"},
    {"indicator": "RSI14", "range": "30-42", "meaning": "偏弱"},
    {"indicator": "RSI14", "range": "42-50", "meaning": "修复中"},
    {"indicator": "RSI14", "range": "50-70", "meaning": "健康强势区，scanner 最偏好"},
    {"indicator": "RSI14", "range": "70-78", "meaning": "偏热，追高要小心"},
    {"indicator": "RSI14", "range": ">78", "meaning": "过热，风险标签"},
    {"indicator": "ATR%", "range": "<=4.5%", "meaning": "波动可控"},
    {"indicator": "ATR%", "range": "4.5%-7.5%", "meaning": "波动偏高"},
    {"indicator": "ATR%", "range": ">7.5%", "meaning": "波动很高，止损空间和仓位要更保守"},
    {"indicator": "相对成交量", "range": ">=1.3x", "meaning": "放量，有确认意义"},
    {"indicator": "相对成交量", "range": "0.9-1.3x", "meaning": "正常"},
    {"indicator": "相对成交量", "range": "<0.9x", "meaning": "缩量，信号打折"},
    {"indicator": "趋势", "range": "SMA20/SMA50/SMA200", "meaning": "站上越多越强，3/3最强，0/3最弱"},
    {"indicator": "MACD", "range": "hist > 0 且改善", "meaning": "动能较好"},
    {"indicator": "相对强度", "range": "20日相对 SPY/QQQ > 0", "meaning": "跑赢基准，加分"},
    {"indicator": "VIX", "range": "<20 / 20-25 / >25", "meaning": "温和 / 偏高 / 高波动"},
]


@dataclass
class ScannerConfig:
    tickers: list[str]
    theme: str
    analysis_date: str
    benchmark: str
    growth_benchmark: str
    min_score: float
    top_n: int
    min_dollar_volume: float
    output_dir: Path
    cache_dir: Path


def safe_filename(value: str) -> str:
    cleaned = re.sub(r"[^A-Za-z0-9._-]+", "_", value.strip())
    return cleaned.strip("_") or "scanner"


def script_paths() -> tuple[Path, Path, Path]:
    script_dir = Path(__file__).resolve().parent
    work_root = script_dir.parent
    workspace_root = work_root.parent
    return workspace_root, work_root, script_dir


def load_universe(path: Path, theme: str, tickers_arg: str | None) -> tuple[list[str], str]:
    if tickers_arg:
        return normalize_tickers(tickers_arg.split(",")), "custom"
    data = json.loads(path.read_text(encoding="utf-8"))
    universes = data.get("universes", {})
    if theme not in universes:
        available = ", ".join(sorted(universes))
        raise ValueError(f"Unknown theme '{theme}'. Available themes: {available}")
    tickers = universes[theme].get("tickers", [])
    return normalize_tickers(tickers), theme


def normalize_tickers(values: list[str]) -> list[str]:
    result: list[str] = []
    seen = set()
    for value in values:
        ticker = str(value).strip().upper()
        if not ticker or ticker in seen:
            continue
        seen.add(ticker)
        result.append(ticker)
    return result


def set_yfinance_cache(cache_dir: Path) -> None:
    try:
        import yfinance as yf

        tz_cache = cache_dir / "yfinance_tz"
        tz_cache.mkdir(parents=True, exist_ok=True)
        yf.set_tz_cache_location(str(tz_cache))
    except Exception:
        pass


def download_history(symbols: list[str], analysis_date: str, cache_dir: Path) -> dict[str, pd.DataFrame]:
    import yfinance as yf

    set_yfinance_cache(cache_dir)
    end_dt = datetime.strptime(analysis_date, "%Y-%m-%d") + timedelta(days=2)
    start_dt = datetime.strptime(analysis_date, "%Y-%m-%d") - timedelta(days=430)
    raw = yf.download(
        tickers=symbols,
        start=start_dt.strftime("%Y-%m-%d"),
        end=end_dt.strftime("%Y-%m-%d"),
        auto_adjust=False,
        group_by="ticker",
        progress=False,
        threads=True,
    )
    frames: dict[str, pd.DataFrame] = {}
    if raw.empty:
        return frames

    for symbol in symbols:
        try:
            if isinstance(raw.columns, pd.MultiIndex):
                frame = raw[symbol].copy()
            else:
                frame = raw.copy()
        except Exception:
            continue
        if frame.empty:
            continue
        frame = frame.reset_index()
        date_col = "Date" if "Date" in frame.columns else frame.columns[0]
        frame = frame.rename(
            columns={
                date_col: "date",
                "Open": "open",
                "High": "high",
                "Low": "low",
                "Close": "close",
                "Adj Close": "adj_close",
                "Volume": "volume",
            }
        )
        keep = [c for c in ["date", "open", "high", "low", "close", "adj_close", "volume"] if c in frame.columns]
        frame = frame[keep].copy()
        frame["date"] = pd.to_datetime(frame["date"]).dt.tz_localize(None)
        frame = frame[frame["date"] <= pd.to_datetime(analysis_date)]
        frame = frame.dropna(subset=["close"]).sort_values("date").reset_index(drop=True)
        if not frame.empty:
            frames[symbol] = frame
    return frames


def sma(series: pd.Series, window: int) -> float | None:
    if len(series) < window:
        return None
    value = series.rolling(window).mean().iloc[-1]
    return none_if_nan(value)


def ema(series: pd.Series, span: int) -> float | None:
    if len(series) < span:
        return None
    value = series.ewm(span=span, adjust=False).mean().iloc[-1]
    return none_if_nan(value)


def none_if_nan(value: Any) -> float | None:
    try:
        number = float(value)
    except Exception:
        return None
    if math.isnan(number) or math.isinf(number):
        return None
    return number


def pct_change(closes: pd.Series, days: int) -> float | None:
    if len(closes) <= days:
        return None
    latest = none_if_nan(closes.iloc[-1])
    prior = none_if_nan(closes.iloc[-1 - days])
    if latest is None or prior in (None, 0):
        return None
    return latest / prior - 1.0


def compute_rsi(closes: pd.Series, window: int = 14) -> float | None:
    if len(closes) <= window:
        return None
    delta = closes.diff()
    gain = delta.clip(lower=0).rolling(window).mean()
    loss = (-delta.clip(upper=0)).rolling(window).mean()
    rs = gain / loss.replace(0, pd.NA)
    rsi = 100 - (100 / (1 + rs))
    value = rsi.iloc[-1]
    if pd.isna(value):
        last_loss = loss.iloc[-1]
        last_gain = gain.iloc[-1]
        if last_loss == 0 and last_gain and last_gain > 0:
            return 100.0
        return None
    return none_if_nan(value)


def compute_macd(closes: pd.Series) -> tuple[float | None, float | None, float | None, float | None]:
    if len(closes) < 35:
        return None, None, None, None
    ema12 = closes.ewm(span=12, adjust=False).mean()
    ema26 = closes.ewm(span=26, adjust=False).mean()
    macd = ema12 - ema26
    signal = macd.ewm(span=9, adjust=False).mean()
    hist = macd - signal
    hist_delta = hist.iloc[-1] - hist.iloc[-2] if len(hist) >= 2 else pd.NA
    return (
        none_if_nan(macd.iloc[-1]),
        none_if_nan(signal.iloc[-1]),
        none_if_nan(hist.iloc[-1]),
        none_if_nan(hist_delta),
    )


def compute_atr(frame: pd.DataFrame, window: int = 14) -> float | None:
    required = {"high", "low", "close"}
    if len(frame) <= window or not required.issubset(frame.columns):
        return None
    high = frame["high"]
    low = frame["low"]
    close = frame["close"]
    prior_close = close.shift(1)
    tr = pd.concat(
        [(high - low).abs(), (high - prior_close).abs(), (low - prior_close).abs()],
        axis=1,
    ).max(axis=1)
    return none_if_nan(tr.rolling(window).mean().iloc[-1])


def compute_vwma(frame: pd.DataFrame, window: int = 20) -> float | None:
    if len(frame) < window or "volume" not in frame.columns:
        return None
    recent = frame.tail(window)
    volume_sum = none_if_nan(recent["volume"].sum())
    if volume_sum in (None, 0):
        return None
    return none_if_nan((recent["close"] * recent["volume"]).sum() / volume_sum)


def compute_snapshot(symbol: str, frame: pd.DataFrame) -> dict[str, Any]:
    closes = frame["close"].astype(float)
    latest = frame.iloc[-1]
    close = none_if_nan(latest.get("close"))
    volume = none_if_nan(latest.get("volume"))
    sma20 = sma(closes, 20)
    sma50 = sma(closes, 50)
    sma200 = sma(closes, 200)
    ema10 = ema(closes, 10)
    vwma20 = compute_vwma(frame, 20)
    atr14 = compute_atr(frame, 14)
    rsi14 = compute_rsi(closes, 14)
    macd, macd_signal, macd_hist, macd_hist_delta = compute_macd(closes)
    avg_volume20 = none_if_nan(frame["volume"].tail(21).head(20).mean()) if "volume" in frame.columns and len(frame) >= 21 else None
    rel_volume = volume / avg_volume20 if volume is not None and avg_volume20 not in (None, 0) else None
    dollar_volume20 = none_if_nan((frame["close"].tail(20) * frame["volume"].tail(20)).mean()) if "volume" in frame.columns and len(frame) >= 20 else None
    return {
        "ticker": symbol,
        "latest_date": pd.to_datetime(latest["date"]).strftime("%Y-%m-%d"),
        "close": close,
        "volume": volume,
        "return_1d": pct_change(closes, 1),
        "return_5d": pct_change(closes, 5),
        "return_20d": pct_change(closes, 20),
        "return_60d": pct_change(closes, 60),
        "sma20": sma20,
        "sma50": sma50,
        "sma200": sma200,
        "ema10": ema10,
        "vwma20": vwma20,
        "rsi14": rsi14,
        "macd": macd,
        "macd_signal": macd_signal,
        "macd_hist": macd_hist,
        "macd_hist_delta": macd_hist_delta,
        "atr14": atr14,
        "atr14_pct": atr14 / close if atr14 is not None and close not in (None, 0) else None,
        "relative_volume": rel_volume,
        "dollar_volume20": dollar_volume20,
        "history_rows": len(frame),
    }


def ratio_delta(a: float | None, b: float | None) -> float | None:
    if a is None or b in (None, 0):
        return None
    return a / b - 1.0


def add_relative_fields(rows: dict[str, dict[str, Any]], benchmark: str, growth_benchmark: str) -> None:
    bench = rows.get(benchmark, {})
    growth = rows.get(growth_benchmark, {})
    for row in rows.values():
        for days in ("5d", "20d", "60d"):
            key = f"return_{days}"
            row[f"relative_to_{benchmark}_{days}"] = (
                row.get(key) - bench.get(key)
                if row.get(key) is not None and bench.get(key) is not None
                else None
            )
            row[f"relative_to_{growth_benchmark}_{days}"] = (
                row.get(key) - growth.get(key)
                if row.get(key) is not None and growth.get(key) is not None
                else None
            )


def status_label(status: str) -> str:
    return STATUS_LABELS.get(status, status)


def setup_labels(setups: list[str] | str) -> str:
    if isinstance(setups, str):
        codes = [part.strip() for part in setups.split(",") if part.strip()]
    else:
        codes = setups
    if not codes:
        codes = ["none"]
    return "、".join(SETUP_LABELS.get(code, code) for code in codes)


def rsi_zone(value: float | None) -> str:
    if value is None:
        return "缺失"
    if value < 30:
        return "超卖(<30)"
    if value < 42:
        return "偏弱(30-42)"
    if value < 50:
        return "修复中(42-50)"
    if value <= 70:
        return "健康强势(50-70)"
    if value <= 78:
        return "偏热(70-78)"
    return "过热(>78)"


def atr_zone(value: float | None) -> str:
    if value is None:
        return "缺失"
    if value <= 0.045:
        return "可控(<=4.5%)"
    if value <= 0.075:
        return "偏高(4.5%-7.5%)"
    return "很高(>7.5%)"


def relative_volume_zone(value: float | None) -> str:
    if value is None:
        return "缺失"
    if value >= 1.3:
        return "放量(>=1.3x)"
    if value >= 0.9:
        return "正常(0.9-1.3x)"
    return "缩量(<0.9x)"


def trend_zone(row: dict[str, Any]) -> str:
    close = row.get("close")
    checks = [
        ("SMA20", row.get("sma20")),
        ("SMA50", row.get("sma50")),
        ("SMA200", row.get("sma200")),
    ]
    available = [(name, value) for name, value in checks if close is not None and value is not None]
    if not available:
        return "缺失"
    above = [name for name, value in available if close > value]
    if len(above) == len(available):
        return f"趋势强({len(above)}/{len(available)}均线上方)"
    if len(above) >= 2:
        return f"趋势尚可({len(above)}/{len(available)}均线上方)"
    if len(above) == 1:
        return f"趋势偏弱({len(above)}/{len(available)}均线上方)"
    return "趋势弱(关键均线下方)"


def macd_zone(hist: float | None, hist_delta: float | None) -> str:
    if hist is None:
        return "缺失"
    if hist > 0 and (hist_delta is None or hist_delta >= 0):
        return "多头且改善"
    if hist > 0:
        return "多头但走弱"
    if hist_delta is not None and hist_delta > 0:
        return "空头但改善"
    return "空头偏弱"


def relative_strength_zone(value: float | None) -> str:
    if value is None:
        return "缺失"
    if value >= 0.03:
        return "明显跑赢(>=3%)"
    if value > 0:
        return "小幅跑赢"
    if value > -0.03:
        return "接近基准"
    return "明显跑输(<-3%)"


def score_row(row: dict[str, Any], market: dict[str, dict[str, Any]], config: ScannerConfig) -> dict[str, Any]:
    reasons: list[str] = []
    risks: list[str] = []
    setups: list[str] = []
    score = 0.0
    max_score = 0.0

    close = row.get("close")
    sma20 = row.get("sma20")
    sma50 = row.get("sma50")
    sma200 = row.get("sma200")
    ema10 = row.get("ema10")
    vwma20 = row.get("vwma20")
    rsi14 = row.get("rsi14")
    macd_hist = row.get("macd_hist")
    macd_hist_delta = row.get("macd_hist_delta")
    rel_spy20 = row.get(f"relative_to_{config.benchmark}_20d")
    rel_qqq20 = row.get(f"relative_to_{config.growth_benchmark}_20d")
    rel_volume = row.get("relative_volume")
    dollar_volume20 = row.get("dollar_volume20")
    atr_pct = row.get("atr14_pct")
    ret5 = row.get("return_5d")
    ret20 = row.get("return_20d")

    def add(points: float, max_points: float, reason: str | None = None) -> None:
        nonlocal score, max_score
        score += points
        max_score += max_points
        if reason:
            reasons.append(reason)

    # Trend: 28 points.
    if close is not None and sma20 is not None:
        add(6 if close > sma20 else 0, 6, "收盘价站上SMA20" if close > sma20 else None)
    if close is not None and sma50 is not None:
        add(7 if close > sma50 else 0, 7, "收盘价站上SMA50" if close > sma50 else None)
    if close is not None and sma200 is not None:
        add(7 if close > sma200 else 0, 7, "收盘价站上SMA200" if close > sma200 else None)
    if close is not None and ema10 is not None:
        add(4 if close > ema10 else 0, 4, "收盘价站上EMA10" if close > ema10 else None)
    if close is not None and vwma20 is not None:
        add(4 if close > vwma20 else 0, 4, "收盘价站上VWMA20" if close > vwma20 else None)

    # Momentum: 24 points.
    if rsi14 is not None:
        if 50 <= rsi14 <= 70:
            add(8, 8, f"RSI健康强势({rsi14:.1f})")
        elif 42 <= rsi14 < 50:
            add(4, 8, f"RSI修复中({rsi14:.1f})")
        elif rsi14 > 78:
            add(1, 8)
            risks.append(f"RSI过热({rsi14:.1f})")
        else:
            add(0, 8)
    if macd_hist is not None:
        add(6 if macd_hist > 0 else 0, 6, "MACD柱线为正" if macd_hist > 0 else None)
    if macd_hist_delta is not None:
        add(4 if macd_hist_delta > 0 else 0, 4, "MACD柱线改善" if macd_hist_delta > 0 else None)
    if ret5 is not None:
        add(3 if ret5 > 0 else 0, 3, "5日收益为正" if ret5 > 0 else None)
    if ret20 is not None:
        add(3 if ret20 > 0 else 0, 3, "20日收益为正" if ret20 > 0 else None)

    # Relative strength: 18 points.
    if rel_spy20 is not None:
        add(9 if rel_spy20 > 0 else 0, 9, f"20日相对{config.benchmark}跑赢" if rel_spy20 > 0 else None)
    if rel_qqq20 is not None:
        add(6 if rel_qqq20 > 0 else 0, 6, f"20日相对{config.growth_benchmark}跑赢" if rel_qqq20 > 0 else None)
    rel_spy5 = row.get(f"relative_to_{config.benchmark}_5d")
    if rel_spy5 is not None:
        add(3 if rel_spy5 > 0 else 0, 3, f"5日相对{config.benchmark}跑赢" if rel_spy5 > 0 else None)

    # Volume/liquidity: 14 points.
    if rel_volume is not None:
        if rel_volume >= 1.3:
            add(6, 6, f"成交量放大({rel_volume:.2f}x)")
        elif rel_volume >= 0.9:
            add(3, 6)
        else:
            add(0, 6)
    if dollar_volume20 is not None:
        if dollar_volume20 >= config.min_dollar_volume:
            add(8, 8, "20日成交额通过流动性阈值")
        else:
            add(0, 8)
            risks.append("流动性低于阈值")

    # Risk: 16 points, with penalties.
    if atr_pct is not None:
        if atr_pct <= 0.045:
            add(6, 6, f"ATR可控({atr_pct:.1%})")
        elif atr_pct <= 0.075:
            add(3, 6)
            risks.append(f"ATR偏高({atr_pct:.1%})")
        else:
            add(0, 6)
            risks.append(f"ATR很高({atr_pct:.1%})")
    vix = market.get("^VIX", {}).get("close")
    if vix is not None:
        if vix < 20:
            add(5, 5, f"VIX温和({vix:.1f})")
        elif vix < 25:
            add(2, 5)
            risks.append(f"VIX偏高({vix:.1f})")
        else:
            add(0, 5)
            risks.append(f"VIX很高({vix:.1f})")
    spy = market.get(config.benchmark, {})
    if spy.get("close") is not None and spy.get("sma20") is not None:
        if spy["close"] > spy["sma20"]:
            add(5, 5, f"{config.benchmark}站上SMA20")
        else:
            add(1, 5)
            risks.append(f"{config.benchmark}低于SMA20")

    if close is not None and sma50 is not None and close < sma50:
        risks.append("低于SMA50")
    if close is not None and sma200 is not None and close < sma200:
        risks.append("低于SMA200")

    if close is not None and sma20 is not None and atr_pct is not None:
        distance_to_sma20 = abs(close / sma20 - 1.0)
        if close >= sma50 if sma50 is not None else True:
            if distance_to_sma20 <= max(0.015, atr_pct * 0.55):
                setups.append("pullback_setup")
    if ret20 is not None and ret20 > 0.06 and close is not None and sma20 is not None and close > sma20:
        setups.append("breakout_momentum_setup")
    if rel_spy20 is not None and rel_spy20 > 0.03:
        setups.append("relative_strength_setup")
    if close is not None and sma50 is not None and close < sma50 and ret5 is not None and ret5 < -0.03:
        setups.append("risk_breakdown")

    normalized = score / max_score if max_score else 0.0
    if "risk_breakdown" in setups or ("低于SMA200" in risks and normalized < 0.55):
        status = "risk_elevated"
    elif normalized >= 0.75 and setups:
        status = "strong_buy_setup"
    elif normalized >= config.min_score and setups:
        status = "buy_candidate_wait_confirm"
    elif normalized >= 0.48:
        status = "hold_watch"
    else:
        status = "ignore"

    recommended_full_run = status in {"strong_buy_setup", "buy_candidate_wait_confirm"}
    if normalized >= 0.72 and status == "hold_watch":
        recommended_full_run = True

    setup_code_text = ",".join(sorted(set(setups))) or "none"
    return {
        "score": round(normalized, 4),
        "score_points": round(score, 2),
        "score_max_points": round(max_score, 2),
        "status": status,
        "status_zh": status_label(status),
        "setups": setup_code_text,
        "setup_labels": setup_labels(setup_code_text),
        "reasons": "; ".join(reasons[:8]),
        "risks": "; ".join(risks[:8]),
        "rsi_zone": rsi_zone(rsi14),
        "atr_zone": atr_zone(atr_pct),
        "relative_volume_zone": relative_volume_zone(rel_volume),
        "trend_zone": trend_zone(row),
        "macd_zone": macd_zone(macd_hist, macd_hist_delta),
        "relative_strength_zone": relative_strength_zone(rel_spy20),
        "recommended_full_run": recommended_full_run,
    }


def build_market_summary(market_rows: dict[str, dict[str, Any]], benchmark: str) -> list[str]:
    notes: list[str] = []
    vix = market_rows.get("^VIX", {}).get("close")
    if vix is not None:
        if vix < 15:
            notes.append(f"VIX {vix:.1f}：波动较低。")
        elif vix < 20:
            notes.append(f"VIX {vix:.1f}：正常到中等波动。")
        elif vix < 25:
            notes.append(f"VIX {vix:.1f}：波动偏高，需要更多确认。")
        else:
            notes.append(f"VIX {vix:.1f}：高波动，降低信号置信度。")
    spy = market_rows.get(benchmark, {})
    if spy.get("close") is not None and spy.get("sma20") is not None:
        notes.append(f"{benchmark} {'站上' if spy['close'] > spy['sma20'] else '低于'} SMA20。")
    qqq_rel = market_rows.get("QQQ", {}).get(f"relative_to_{benchmark}_20d")
    if qqq_rel is not None:
        notes.append(f"QQQ 20日相对 {benchmark}：{qqq_rel:+.2%}。")
    iwm_rel = market_rows.get("IWM", {}).get(f"relative_to_{benchmark}_20d")
    if iwm_rel is not None:
        notes.append(f"IWM 20日相对 {benchmark}：{iwm_rel:+.2%}。")
    tlt_rel = market_rows.get("TLT", {}).get(f"relative_to_{benchmark}_20d")
    if tlt_rel is not None:
        notes.append(f"TLT 20日相对 {benchmark}：{tlt_rel:+.2%}。")
    return notes


def percent(value: Any) -> str:
    number = none_if_nan(value)
    return "N/A" if number is None else f"{number:+.2%}"


def number(value: Any, digits: int = 2) -> str:
    n = none_if_nan(value)
    return "N/A" if n is None else f"{n:.{digits}f}"


def write_csv(path: Path, rows: list[dict[str, Any]]) -> None:
    if not rows:
        path.write_text("", encoding="utf-8")
        return
    with path.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=list(rows[0].keys()))
        writer.writeheader()
        writer.writerows(rows)


def write_summary(path: Path, payload: dict[str, Any]) -> None:
    rows = payload["ranked_rows"]
    lines = [
        f"# 每日 Scanner - {payload['theme']} - {payload['analysis_date']}",
        "",
        "这是一个确定性日线预筛选器：不运行 TradingAgents，不调用 LLM，不直接给最终买卖结论。",
        "它只回答：哪些股票今天值得再花时间/Token 跑完整 TradingAgents。",
        "",
        "## 1. 市场环境",
        "",
    ]
    for note in payload["market_notes"]:
        lines.append(f"- {note}")
    lines.extend(
        [
            "",
            "## 2. 候选排序",
            "",
            "| 排名 | 股票 | 状态 | 分数 | 建议深跑 | 收盘 | 5日 | 20日 | RSI参考 | ATR参考 | 相对量参考 | 趋势参考 | Setup | 风险 |",
            "|---:|---|---|---:|---|---:|---:|---:|---|---|---|---|---|---|",
        ]
    )
    for idx, row in enumerate(rows, start=1):
        lines.append(
            "| {rank} | {ticker} | {status} | {score:.2f} ({points}/{max_points}) | {full_run} | {close} | {ret5} | {ret20} | {rsi} / {rsi_zone} | {atr} / {atr_zone} | {rvol} / {rvol_zone} | {trend_zone} | {setups} | {risks} |".format(
                rank=idx,
                ticker=row["ticker"],
                status=f"{row.get('status_zh', status_label(row['status']))} `{row['status']}`",
                score=float(row["score"]),
                points=number(row.get("score_points"), 1),
                max_points=number(row.get("score_max_points"), 1),
                full_run="是" if row["recommended_full_run"] else "否",
                close=number(row.get("close")),
                ret5=percent(row.get("return_5d")),
                ret20=percent(row.get("return_20d")),
                rsi=number(row.get("rsi14"), 1),
                atr=percent(row.get("atr14_pct")),
                rsi_zone=row.get("rsi_zone", ""),
                atr_zone=row.get("atr_zone", ""),
                rvol=number(row.get("relative_volume"), 2),
                rvol_zone=row.get("relative_volume_zone", ""),
                trend_zone=row.get("trend_zone", ""),
                setups=row.get("setup_labels") or row.get("setups") or "无",
                risks=row.get("risks") or "无明显风险标签",
            )
        )
    lines.extend(["", "## 3. 建议深跑 TradingAgents 的股票", ""])
    selected = [row for row in rows if row.get("recommended_full_run")]
    if selected:
        for row in selected:
            lines.append(
                f"- {row['ticker']}：分数 {float(row['score']):.2f}，状态 `{row['status']}`。"
                f"如果要进一步确认新闻、基本面、风险和执行计划，再跑 full agents。"
            )
    else:
        lines.append("- 没有股票达到建议深跑阈值。")

    lines.extend(["", "## 4. Score 怎么算", ""])
    lines.append("总分不是涨跌概率，也不是收益预测。它是“是否值得深跑 full agents”的优先级分：")
    lines.append("")
    lines.append("```text")
    lines.append("score = 实际得分 / 可用满分")
    lines.append("```")
    lines.append("")
    lines.append("| 模块 | 满分 | 规则含义 |")
    lines.append("|---|---:|---|")
    for name, points, description in SCORE_MODEL:
        lines.append(f"| {name} | {points} | {description} |")
    lines.append("")
    lines.append("当前状态阈值：")
    lines.append("")
    lines.append("| 状态 | 条件 |")
    lines.append("|---|---|")
    lines.append("| `strong_buy_setup` | score >= 0.75 且存在有效 setup |")
    lines.append(f"| `buy_candidate_wait_confirm` | score >= {payload['min_score']:.2f} 且存在有效 setup |")
    lines.append("| `hold_watch` | score >= 0.48 但还不够触发深跑 |")
    lines.append("| `risk_elevated` | 出现风险破位，或跌破 SMA200 且分数偏低 |")
    lines.append("| `ignore` | 没有明确 setup 或分数偏低 |")

    lines.extend(["", "## 5. 指标参考区间", ""])
    lines.append("| 指标 | 参考区间 | 怎么理解 |")
    lines.append("|---|---|---|")
    lines.append("| RSI14 | <30 | 超卖，可能反弹，但不等于可以买 |")
    lines.append("| RSI14 | 30-42 | 偏弱区 |")
    lines.append("| RSI14 | 42-50 | 修复中 |")
    lines.append("| RSI14 | 50-70 | 健康强势区，scanner 最偏好 |")
    lines.append("| RSI14 | 70-78 | 偏热，追高要小心 |")
    lines.append("| RSI14 | >78 | 过热，风险标签 |")
    lines.append("| ATR% | <=4.5% | 波动可控 |")
    lines.append("| ATR% | 4.5%-7.5% | 波动偏高 |")
    lines.append("| ATR% | >7.5% | 波动很高，止损空间和仓位都要更保守 |")
    lines.append("| 相对成交量 | >=1.3x | 放量，有确认意义 |")
    lines.append("| 相对成交量 | 0.9-1.3x | 正常 |")
    lines.append("| 相对成交量 | <0.9x | 缩量，信号打折 |")
    lines.append("| 趋势 | 收盘价站上 SMA20/SMA50/SMA200 越多越强 | 3/3 最强，0/3 最弱 |")
    lines.append("| MACD | hist > 0 且改善 | 动能较好 |")
    lines.append("| 相对强度 | 20日相对 SPY/QQQ > 0 | 跑赢基准，加分 |")
    lines.append("| VIX | <20 | 环境较温和 |")
    lines.append("| VIX | 20-25 | 波动偏高，需要确认 |")
    lines.append("| VIX | >25 | 高波动，降低信号置信度 |")

    lines.extend(
        [
            "",
            "## 6. 数据规则",
            "",
            "- 数据源：Yahoo Finance via yfinance。",
            f"- 时间规则：只使用 `Date <= {payload['analysis_date']}` 的日线数据。",
            "- 输出文件：`ranked_candidates.csv`、`scanner_results.json`、`summary.md`。",
            "- scanner 不读取新闻、财报、FRED、Polymarket、Reddit，也不替代 complete report / action plan。",
        ]
    )
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")


def make_run_dir(work_root: Path, output_root: str | None, theme: str, analysis_date: str) -> Path:
    if output_root:
        root = Path(output_root).resolve()
    else:
        root = work_root / "logs" / datetime.now().strftime("%Y-%m-%d")
    timestamp = datetime.now().strftime("%Y%m%d_%H%M%S")
    return root / f"daily_scanner_{safe_filename(theme)}_{analysis_date}_{timestamp}"


def main(argv: list[str] | None = None) -> int:
    workspace_root, work_root, _ = script_paths()
    parser = argparse.ArgumentParser(description="Deterministic daily scanner for TradingAgents candidate selection.")
    parser.add_argument("--theme", default="memory_storage")
    parser.add_argument("--tickers", default="")
    parser.add_argument("--analysis-date", required=True)
    parser.add_argument("--universes", default=str(work_root / "config" / "universes.json"))
    parser.add_argument("--benchmark", default="SPY")
    parser.add_argument("--growth-benchmark", default="QQQ")
    parser.add_argument("--min-score", type=float, default=0.62)
    parser.add_argument("--top-n", type=int, default=5)
    parser.add_argument("--min-dollar-volume", type=float, default=50_000_000)
    parser.add_argument("--output-root", default="")
    parser.add_argument("--cache-dir", default=str(work_root / "cache"))
    args = parser.parse_args(argv)

    tickers, theme = load_universe(Path(args.universes), args.theme, args.tickers or None)
    if not tickers:
        raise ValueError("No tickers supplied.")
    run_dir = make_run_dir(work_root, args.output_root or None, theme, args.analysis_date)
    run_dir.mkdir(parents=True, exist_ok=True)
    config = ScannerConfig(
        tickers=tickers,
        theme=theme,
        analysis_date=args.analysis_date,
        benchmark=args.benchmark.upper(),
        growth_benchmark=args.growth_benchmark.upper(),
        min_score=args.min_score,
        top_n=args.top_n,
        min_dollar_volume=args.min_dollar_volume,
        output_dir=run_dir,
        cache_dir=Path(args.cache_dir).resolve(),
    )

    all_symbols = normalize_tickers(tickers + list(CORE_CONTEXT_SYMBOLS) + [config.benchmark, config.growth_benchmark])
    frames = download_history(all_symbols, args.analysis_date, config.cache_dir)
    rows = {symbol: compute_snapshot(symbol, frame) for symbol, frame in frames.items()}
    add_relative_fields(rows, config.benchmark, config.growth_benchmark)

    market_rows = {symbol: rows.get(symbol, {"ticker": symbol, "status": "missing"}) for symbol in CORE_CONTEXT_SYMBOLS}
    market_notes = build_market_summary(market_rows, config.benchmark)

    ranked_rows: list[dict[str, Any]] = []
    missing: list[str] = []
    for ticker in tickers:
        row = rows.get(ticker)
        if row is None:
            missing.append(ticker)
            ranked_rows.append(
                {
                    "ticker": ticker,
                    "status": "data_missing",
                    "score": 0.0,
                    "recommended_full_run": False,
                    "setups": "none",
                    "reasons": "",
                    "risks": "no yfinance rows returned",
                    "latest_date": "",
                    "close": None,
                    "return_5d": None,
                    "return_20d": None,
                    "rsi14": None,
                    "atr14_pct": None,
                }
            )
            continue
        scored = score_row(row, market_rows, config)
        ranked_rows.append({**row, **scored})

    ranked_rows = sorted(
        ranked_rows,
        key=lambda r: (
            -float(r.get("score") or 0),
            0 if r.get("recommended_full_run") else 1,
            r.get("ticker", ""),
        ),
    )
    for idx, row in enumerate(ranked_rows, start=1):
        row["rank"] = idx
        row["suggested_command"] = (
            f'.\\work\\scripts\\run_tradingagents_full_agents.ps1 -Ticker {row["ticker"]} '
            f'-AnalysisDate {args.analysis_date} -Horizon 2w -Style short_trade'
            if row.get("recommended_full_run")
            else ""
        )

    success = len(missing) < len(tickers)
    payload = {
        "success": success,
        "generated_at": datetime.now().isoformat(timespec="seconds"),
        "workspace_root": str(workspace_root),
        "run_dir": str(run_dir),
        "theme": theme,
        "analysis_date": args.analysis_date,
        "tickers": tickers,
        "benchmark": config.benchmark,
        "growth_benchmark": config.growth_benchmark,
        "data_source": "Yahoo Finance via yfinance",
        "point_in_time_rule": f"Only rows with Date <= {args.analysis_date} are used.",
        "score_formula": "score = score_points / score_max_points",
        "score_model": [
            {"module": name, "max_points": points, "description": description}
            for name, points, description in SCORE_MODEL
        ],
        "reference_ranges": REFERENCE_RANGES,
        "min_score": config.min_score,
        "top_n": config.top_n,
        "missing_tickers": missing,
        "market_context": market_rows,
        "market_notes": market_notes,
        "ranked_rows": ranked_rows,
    }
    (run_dir / "scanner_results.json").write_text(
        json.dumps(payload, ensure_ascii=False, indent=2, default=str),
        encoding="utf-8",
    )
    write_csv(run_dir / "ranked_candidates.csv", ranked_rows)
    write_summary(run_dir / "summary.md", payload)

    completion = {
        "success": success,
        "run_dir": str(run_dir),
        "summary": str(run_dir / "summary.md"),
        "ranked_candidates": str(run_dir / "ranked_candidates.csv"),
        "recommended_full_run": [
            {"ticker": row["ticker"], "score": row["score"], "status": row["status"]}
            for row in ranked_rows
            if row.get("recommended_full_run")
        ][: config.top_n],
        "missing_tickers": missing,
    }
    print(json.dumps(completion, ensure_ascii=False, indent=2))
    return 0 if success else 2


if __name__ == "__main__":
    raise SystemExit(main())

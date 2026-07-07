from __future__ import annotations

import argparse
import json
import os
import sys
import textwrap
import time
from pathlib import Path
from typing import Any


def load_json(path: Path) -> dict[str, Any]:
    if not path.exists():
        return {}
    return json.loads(path.read_text(encoding="utf-8"))


def safe_filename(value: str) -> str:
    cleaned = "".join(ch if ch.isalnum() or ch in "._-" else "_" for ch in str(value).strip())
    return cleaned.strip("._-") or "UNKNOWN"


def normalize_horizon(raw: str, config: dict[str, Any]) -> tuple[str, dict[str, Any]]:
    value = (raw or config.get("default", {}).get("horizon") or "2w").strip()
    aliases = config.get("horizon_aliases", {})
    key = aliases.get(value, value)
    horizons = config.get("horizons", {})
    if key not in horizons:
        key = config.get("default", {}).get("horizon", "2w")
    return key, horizons.get(key, {})


def normalize_style(raw: str, config: dict[str, Any]) -> tuple[str, dict[str, Any]]:
    value = (raw or config.get("default", {}).get("style") or "short_trade").strip()
    styles = config.get("styles", {})
    if value not in styles:
        value = config.get("default", {}).get("style", "short_trade")
    return value, styles.get(value, {})


def parse_sections(raw: str, style_cfg: dict[str, Any], config: dict[str, Any]) -> list[str]:
    if raw:
        requested = [item.strip() for item in raw.split(",") if item.strip()]
    else:
        requested = style_cfg.get("include_sections") or config.get("default", {}).get("sections") or []
    known = config.get("sections", {})
    return [item for item in requested if item in known]


def compact_event_note(trade_date: str, market_events: dict[str, Any]) -> dict[str, Any] | None:
    events = market_events.get("events", {})
    event = events.get(trade_date)
    if not event:
        return None
    defaults = market_events.get("default_adjustments", {})
    merged_adjustments = dict(defaults)
    merged_adjustments.update(event.get("adjustments", {}))
    return {
        "date": trade_date,
        "label": event.get("label"),
        "event_types": event.get("event_types", []),
        "severity": event.get("severity"),
        "confidence": event.get("confidence"),
        "source_notes": event.get("source_notes", []),
        "adjustments": merged_adjustments,
    }


def build_prompt(
    *,
    ticker: str,
    trade_date: str,
    report_text: str,
    horizon_key: str,
    horizon_cfg: dict[str, Any],
    style_key: str,
    style_cfg: dict[str, Any],
    decision_mode: str,
    position_status: str,
    risk_profile: str,
    sections: list[str],
    config: dict[str, Any],
    event_note: dict[str, Any] | None,
) -> str:
    section_defs = {key: config.get("sections", {}).get(key, {}) for key in sections}
    execution_labels = config.get("execution_labels", {})
    decision_modes = config.get("decision_modes", {})
    position_statuses = config.get("position_statuses", {})
    risk_profiles = config.get("risk_profiles", {})
    return textwrap.dedent(
        f"""
        你是一个严格的交易报告后处理器。你的任务不是重新预测股价，而是把 TradingAgents 已经生成的完整报告整理成一个标准化 action plan。

        只能使用原始报告和下面的本地规则。不要编造原始报告没有提供的数据、价位、新闻、财务数字或概率。如果原始报告没有明确证据，就写“原始报告未明确提供”。

        标的: {ticker}
        分析日期: {trade_date}
        目标时间窗口 key: {horizon_key}
        目标时间窗口定义: {json.dumps(horizon_cfg, ensure_ascii=False)}
        交易风格 key: {style_key}
        交易风格定义: {json.dumps(style_cfg, ensure_ascii=False)}
        决策模式 key: {decision_mode}
        决策模式定义: {json.dumps(decision_modes.get(decision_mode, {}), ensure_ascii=False)}
        当前仓位状态 key: {position_status}
        当前仓位状态定义: {json.dumps(position_statuses.get(position_status, {}), ensure_ascii=False)}
        风险档位 key: {risk_profile}
        风险档位定义: {json.dumps(risk_profiles.get(risk_profile, {}), ensure_ascii=False)}
        需要输出的标准段落: {json.dumps(section_defs, ensure_ascii=False)}
        硬执行标签定义: {json.dumps(execution_labels, ensure_ascii=False)}
        特殊市场结构事件: {json.dumps(event_note, ensure_ascii=False) if event_note else "None"}

        输出要求:
        1. 使用中文 Markdown。
        2. 标题必须是: # {ticker.upper()} {trade_date} Action Plan
        3. 必须包含这些一级或二级段落:
           - 时间窗口与适用场景
           - 短线交易计划
           - 波段持有计划
           - 风险止损方案
           - 市场结构事件调整
           - 数据质量与置信度
           - 最终执行标签
        4. “短线交易计划”聚焦 1-10 个交易日，尤其是 {horizon_cfg.get("duration", "目标窗口")}。
        5. “波段持有计划”聚焦 2-8 周，不要扩展成 3-6 个月配置，除非原始报告明确支持。
        6. “风险止损方案”必须写触发条件、失效条件、仓位/追高限制，但不要给确定收益承诺。
        7. 如果命中特殊市场结构日，成交量、ATR、单日突破/跌破必须降权，并要求后续正常交易日确认。
        8. Reddit、StockTwits、Polymarket 只能作为辅助证据，不能单独支撑买卖结论。
        8a. 如果决策模式是 trade_entry 且仓位状态是 none，必须明确回答“空仓新资金现在是否入场”；不要只写已有仓位如何管理。
        8b. 如果风险档位是 balanced，允许在趋势、触发、失效和风险收益比都清楚时给 BUY_NOW；不要因为原始 rating 是 Overweight 就自动降为“等待确认”。
        8c. 如果风险档位是 aggressive_short，可以接受小仓位试探性 BUY_NOW，但必须写更紧的止损和仓位限制。
        8d. 如果风险档位是 conservative，BUY_NOW 门槛最高，优先等待确认。
        9. “最终执行标签”必须只选择一个硬执行标签，且标签必须完全等于以下之一:
           - BUY_NOW
           - BUY_PULLBACK
           - BUY_BREAKOUT_CONFIRM
           - HOLD_EXISTING
           - REDUCE_OR_EXIT
           - WATCH_ONLY
           - NO_TRADE
        10. 不要再使用“可执行 / 候选可执行，等待确认 / 仅观察 / 不可执行”作为最终等级；可以在解释里提到历史语义，但最终标签必须是上面 7 个之一。
        11. BUY_NOW 的门槛必须严格：只有当原始报告支持偏多、当前分析日价格已经满足入场触发、没有未完成的特殊市场结构日确认要求、且报告给出明确失效位时，才能使用 BUY_NOW。
        12. 如果命中特殊市场结构日，并且本地规则要求后续正常交易日确认，通常不能给 BUY_NOW；应根据原始报告的触发条件选择 BUY_PULLBACK、BUY_BREAKOUT_CONFIRM、HOLD_EXISTING、WATCH_ONLY 或 NO_TRADE。
        13. 如果方向偏多但当前价格接近阻力/布林上轨/短线过热，应优先选择 BUY_PULLBACK 或 BUY_BREAKOUT_CONFIRM，而不是 BUY_NOW。
        14. “最终执行标签”段落必须包含:
            - 执行标签：例如 BUY_PULLBACK
            - 中文动作：例如 等回踩买
            - 现在是否可下单：是 / 否 / 仅已有仓位
            - 触发条件：明确价位或条件；原始报告未提供则写未明确提供
            - 失效条件：明确价位或条件；原始报告未提供则写未明确提供
            - 仓位建议：只使用原始报告或本地规则支持的表达，不编造百分比
        15. 最后加一个简短表格，总结执行标签、方向、当前动作、触发、失效、置信度、需要确认的事项。

        原始 TradingAgents 完整报告:
        <complete_report>
        {report_text}
        </complete_report>
        """
    ).strip()


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate a standardized local action plan from a TradingAgents complete report.")
    parser.add_argument("--repo-root", required=True)
    parser.add_argument("--input", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--ticker", required=True)
    parser.add_argument("--date", required=True)
    parser.add_argument("--horizon", default="")
    parser.add_argument("--style", default="")
    parser.add_argument("--decision-mode", default="trade_entry")
    parser.add_argument("--position-status", default="none")
    parser.add_argument("--risk-profile", default="balanced")
    parser.add_argument("--sections", default="")
    parser.add_argument("--config", required=True)
    parser.add_argument("--market-events-config", default="")
    parser.add_argument("--provider", default="openai")
    parser.add_argument("--model", required=True)
    parser.add_argument("--reasoning-effort", default="")
    args = parser.parse_args()

    repo_root = Path(args.repo_root).resolve()
    sys.path.insert(0, str(repo_root))

    input_path = Path(args.input).resolve()
    output_path = Path(args.output).resolve()
    config_path = Path(args.config).resolve()
    market_events_path = Path(args.market_events_config).resolve() if args.market_events_config else None

    report_text = input_path.read_text(encoding="utf-8", errors="replace")
    config = load_json(config_path)
    market_events = load_json(market_events_path) if market_events_path else {}

    horizon_key, horizon_cfg = normalize_horizon(args.horizon, config)
    style_key, style_cfg = normalize_style(args.style, config)
    sections = parse_sections(args.sections, style_cfg, config)
    event_note = compact_event_note(args.date, market_events)

    prompt = build_prompt(
        ticker=args.ticker,
        trade_date=args.date,
        report_text=report_text,
        horizon_key=horizon_key,
        horizon_cfg=horizon_cfg,
        style_key=style_key,
        style_cfg=style_cfg,
        decision_mode=args.decision_mode,
        position_status=args.position_status,
        risk_profile=args.risk_profile,
        sections=sections,
        config=config,
        event_note=event_note,
    )

    if args.provider == "openai" and not os.environ.get("OPENAI_API_KEY"):
        raise RuntimeError("OPENAI_API_KEY missing in process environment")

    from tradingagents.llm_clients import create_llm_client

    kwargs: dict[str, Any] = {}
    if args.reasoning_effort:
        kwargs["reasoning_effort"] = args.reasoning_effort

    start = time.perf_counter()
    llm = create_llm_client(
        provider=args.provider,
        model=args.model,
        base_url=None,
        **kwargs,
    ).get_llm()
    response = llm.invoke(prompt)
    content = getattr(response, "content", "")
    if isinstance(content, list):
        content = "\n".join(str(item) for item in content)
    content = str(content).strip()
    if not content:
        raise RuntimeError("Action-plan LLM returned empty content")

    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_text(content + "\n", encoding="utf-8")

    metadata = {
        "success": True,
        "input": str(input_path),
        "output": str(output_path),
        "ticker": args.ticker,
        "date": args.date,
        "provider": args.provider,
        "model": args.model,
        "reasoning_effort": args.reasoning_effort or None,
        "horizon": horizon_key,
        "style": style_key,
        "decision_mode": args.decision_mode,
        "position_status": args.position_status,
        "risk_profile": args.risk_profile,
        "sections": sections,
        "market_structure_event": event_note,
        "elapsed_seconds": round(time.perf_counter() - start, 2),
        "usage_metadata": getattr(response, "usage_metadata", {}),
        "response_metadata": getattr(response, "response_metadata", {}),
    }
    output_path.with_suffix(".metadata.json").write_text(
        json.dumps(metadata, ensure_ascii=False, indent=2, default=str),
        encoding="utf-8",
    )
    print(json.dumps(metadata, ensure_ascii=False, indent=2, default=str))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

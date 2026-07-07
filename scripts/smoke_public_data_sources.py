from __future__ import annotations

import argparse
import json
import time
from datetime import datetime, timezone
from pathlib import Path

from tradingagents.dataflows.polymarket import get_prediction_markets
from tradingagents.dataflows.stocktwits import fetch_stocktwits_messages


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--output", required=True)
    parser.add_argument("--polymarket-topic", default="Fed rate cut")
    parser.add_argument("--stocktwits-ticker", default="NVDA")
    args = parser.parse_args()

    results = {
        "tested_at_utc": datetime.now(timezone.utc).isoformat(),
        "checks": [],
    }

    start = time.perf_counter()
    try:
        text = get_prediction_markets(args.polymarket_topic, limit=3)
        ok = (
            "Polymarket prediction markets" in text
            and "No open prediction markets" not in text
            and "unavailable" not in text.lower()
        )
        results["checks"].append(
            {
                "name": "polymarket_gamma_public_search",
                "ok": bool(ok),
                "elapsed_seconds": round(time.perf_counter() - start, 3),
                "topic": args.polymarket_topic,
                "chars": len(text),
                "preview": text[:900],
            }
        )
    except Exception as exc:
        results["checks"].append(
            {
                "name": "polymarket_gamma_public_search",
                "ok": False,
                "topic": args.polymarket_topic,
                "error": type(exc).__name__ + ": " + str(exc),
            }
        )

    start = time.perf_counter()
    try:
        text = fetch_stocktwits_messages(args.stocktwits_ticker, limit=5, timeout=15.0)
        ok = "Total:" in text and "unavailable" not in text.lower()
        results["checks"].append(
            {
                "name": "stocktwits_public_symbol_stream",
                "ok": bool(ok),
                "elapsed_seconds": round(time.perf_counter() - start, 3),
                "ticker": args.stocktwits_ticker,
                "chars": len(text),
                "preview": text[:900],
            }
        )
    except Exception as exc:
        results["checks"].append(
            {
                "name": "stocktwits_public_symbol_stream",
                "ok": False,
                "ticker": args.stocktwits_ticker,
                "error": type(exc).__name__ + ": " + str(exc),
            }
        )

    output_path = Path(args.output)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_text(json.dumps(results, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps(results, ensure_ascii=False, indent=2))
    return 0 if all(item.get("ok") for item in results["checks"]) else 2


if __name__ == "__main__":
    raise SystemExit(main())

# Daily Scanner 使用说明

更新时间：2026-06-28

这个 scanner 是 TradingAgents 前面的轻量筛选层。它不调用 GPT，不运行 full agents，不生成交易建议，只用确定性日线数据把股票池分成：

```text
strong_buy_setup
buy_candidate_wait_confirm
hold_watch
risk_elevated
ignore
data_missing
```

## 1. 什么时候用

适合每天盘后先扫一遍股票池，找“值得深跑 TradingAgents”的少数候选。

不要每天对几十只股票都跑 full agents。推荐流程是：

```text
daily scanner
-> 只挑 strong_buy_setup / buy_candidate_wait_confirm
-> 跑 run_tradingagents_full_agents.ps1
-> 如果开仓，再进入 trade cycle daily update
```

## 2. 常用命令

在项目根目录运行：

```powershell
.\work\scripts\run_daily_scanner.ps1 -Theme memory_storage -AnalysisDate 2026-06-26
```

只扫自定义股票：

```powershell
.\work\scripts\run_daily_scanner.ps1 -Tickers "MU,SNDK,WDC" -AnalysisDate 2026-06-26
```

调整阈值：

```powershell
.\work\scripts\run_daily_scanner.ps1 -Theme semiconductors_ai -AnalysisDate 2026-06-26 -MinScore 0.65 -TopN 5
```

## 3. 输出文件

输出目录在：

```text
work/logs/YYYY-MM-DD/daily_scanner_<theme>_<analysis_date>_<timestamp>/
```

主要文件：

```text
summary.md              人看的扫描摘要
ranked_candidates.csv   排名表，可筛选/排序
scanner_results.json    完整结构化结果
```

## 4. 当前 v1 使用的数据

数据源：

```text
Yahoo Finance via yfinance
```

只使用：

```text
Date <= AnalysisDate
```

计算内容：

```text
close
volume
1d / 5d / 20d / 60d return
SMA20 / SMA50 / SMA200
EMA10
VWMA20
RSI14
MACD
ATR14 / ATR%
relative volume
20d dollar volume
relative strength vs SPY / QQQ
SPY / QQQ / IWM / TLT / VIX market context
```

## 5. Score 怎么算

`score` 不是上涨概率，也不是收益预测。它只是“是否值得继续跑完整 TradingAgents”的优先级分：

```text
score = 实际得分 / 可用满分
```

当前权重：

| 模块 | 满分 | 含义 |
|---|---:|---|
| 趋势结构 | 28 | 收盘价是否站上 SMA20/SMA50/SMA200/EMA10/VWMA20 |
| 动能 | 24 | RSI、MACD、5日和20日收益是否改善 |
| 相对强度 | 18 | 20日/5日是否跑赢 SPY/QQQ |
| 成交量与流动性 | 14 | 相对成交量是否放大，20日成交额是否过关 |
| 风险与市场环境 | 16 | ATR%、VIX、SPY 是否支持风险资产 |

状态阈值：

| 状态 | 条件 |
|---|---|
| `strong_buy_setup` | score >= 0.75 且存在有效 setup |
| `buy_candidate_wait_confirm` | score >= `MinScore`，默认 0.62，且存在有效 setup |
| `hold_watch` | score >= 0.48 但还不够触发深跑 |
| `risk_elevated` | 出现风险破位，或跌破 SMA200 且分数偏低 |
| `ignore` | 没有明确 setup 或分数偏低 |

## 6. 指标参考区间

| 指标 | 参考区间 | 含义 |
|---|---|---|
| RSI14 | <30 | 超卖，可能反弹，但不等于可以买 |
| RSI14 | 30-42 | 偏弱 |
| RSI14 | 42-50 | 修复中 |
| RSI14 | 50-70 | 健康强势区，scanner 最偏好 |
| RSI14 | 70-78 | 偏热，追高要小心 |
| RSI14 | >78 | 过热，风险标签 |
| ATR% | <=4.5% | 波动可控 |
| ATR% | 4.5%-7.5% | 波动偏高 |
| ATR% | >7.5% | 波动很高，止损空间和仓位要更保守 |
| 相对成交量 | >=1.3x | 放量，有确认意义 |
| 相对成交量 | 0.9-1.3x | 正常 |
| 相对成交量 | <0.9x | 缩量，信号打折 |
| 趋势 | 站上 SMA20/SMA50/SMA200 越多越强 | 3/3 最强，0/3 最弱 |
| MACD | hist > 0 且改善 | 动能较好 |
| 相对强度 | 20日相对 SPY/QQQ > 0 | 跑赢基准，加分 |
| VIX | <20 | 环境较温和 |
| VIX | 20-25 | 波动偏高，需要确认 |
| VIX | >25 | 高波动，降低信号置信度 |

## 7. 状态含义

| 状态 | 含义 | 下一步 |
|---|---|---|
| `strong_buy_setup` | 多个趋势/动能/相对强度条件同时满足 | 可以考虑跑 full agents |
| `buy_candidate_wait_confirm` | 有候选买点，但还需要确认 | 可以跑 full agents 或等下一天 |
| `hold_watch` | 还没触发买点，但值得观察 | 不急着跑 full agents |
| `risk_elevated` | 跌破关键位或波动风险明显 | 优先看风险，不当买点 |
| `ignore` | 没有有效 setup | 跳过 |
| `data_missing` | 数据源没返回有效日线 | 不做判断 |

## 8. 重要限制

scanner 是规则筛选器，不是最终交易建议。它不会读取新闻、财报、FRED、Polymarket、Reddit，也不会判断公司基本面。它只回答：

```text
这只股票今天值不值得花钱跑一次完整 TradingAgents？
```

最终判断仍然要看：

```text
complete_report
action_plan
trade cycle update
```

# TradingAgents 本地使用说明

更新时间：2026-06-29

这份文档记录当前 Codex sandbox 里的 TradingAgents 本地配置、默认模型、默认数据源、运行方式和常用中文指令。它是本地 wrapper 使用说明，不是 TauricResearch/TradingAgents 官方 README。

## 1. 当前目录

| 用途 | 路径 |
|---|---|
| TradingAgents 原项目 | `work/TradingAgents` |
| Python venv | `work/.venvs/tradingagents` |
| 运行脚本 | `work/scripts` |
| 日志和报告 | `work/logs/YYYY-MM-DD` |
| 数据/cache | `work/cache` |
| memory 路径 | `work/memory/trading_memory.md` |
| 主题股票池 | `work/config/universes.json` |
| action plan 规则 | `work/config/action_plan_profiles.json` |
| 特殊市场结构日 | `work/config/market_calendar_events.json` |
| trade cycle 说明 | `work/notes/trade_cycle_usage_zh.md` |
| 本说明文档 | `work/notes/tradingagents_local_usage_zh.md` |

说明：我们尽量保持 `work/TradingAgents` 为 upstream 原装逻辑。现在主要改的是 `work/scripts` 和 `work/config` 里的本地 wrapper/配置。

## 2. 默认模型和 LLM 设置

当前主要运行脚本：

```powershell
.\work\scripts\run_tradingagents_full_agents.ps1
```

默认 LLM 设置：

| 项目 | 当前默认 |
|---|---|
| Provider | `openai` |
| Quick model | `gpt-5.4-mini` |
| Deep model | `gpt-5.5` |
| Reasoning effort | `medium` |
| Temperature | 未设置；wrapper 会清掉 `TRADINGAGENTS_TEMPERATURE` |
| 输出语言 | `Chinese` |
| Research depth | `1` |
| Horizon | `2w`，用于后处理 action plan |
| Style | `short_trade`，用于后处理 action plan |
| DecisionMode | `trade_entry`，默认按“空仓/新资金是否入场”来判断 |
| PositionStatus | `none`，默认假设当前无仓位；已有持仓时请显式改成 `existing` |
| RiskProfile | `balanced`，默认平衡风险档位 |
| Checkpoint | `false` |

含义：

- `quick model` 负责较轻的 agent 调用，速度和成本更友好。
- `deep model` 负责更重的判断和综合，当前用 `gpt-5.5`。
- `reasoning effort=medium` 是质量、速度和成本之间的平衡点。
- `temperature` 目前不显式设置。金融分析优先稳定，暂时不提高随机性；是否更容易给 `BUY_NOW` 不应该靠 temperature 调，而应该靠 `DecisionMode`、`PositionStatus`、`RiskProfile` 和执行标签规则。

## 3. 默认日期

当前脚本默认日期：

```text
2026-06-26
```

这是 2026-06-27 星期六时，最近一个已收盘美股交易日。

以后如果你说：

```text
最近一个已收盘交易日
```

运行前应该按当时日期重新确认。如果是周末，通常取上一个周五；如果是美股交易日盘中，通常取上一个完整收盘日，除非你明确要求用当天盘中数据。

## 4. 默认 analysts 和流程

`run_tradingagents_full_agents.ps1` 默认开启四个可选 analyst：

| Analyst | 作用 |
|---|---|
| Market Analyst | 价格、OHLCV、技术指标、验证价格快照 |
| Sentiment Analyst | StockTwits、Reddit、相关情绪数据 |
| News Analyst | 个股新闻、宏观新闻、FRED、Polymarket |
| Fundamentals Analyst | 公司基本面、资产负债表、现金流、利润表 |

TradingAgents 固定团队还会继续运行：

| 团队 | 作用 |
|---|---|
| Bull Researcher | 构建多头论点 |
| Bear Researcher | 构建空头/风险论点 |
| Research Manager | 汇总牛熊论点，形成投资计划 |
| Trader | 把投资计划转成交易建议 |
| Risk Analysts | 激进/中性/保守三方审查 |
| Portfolio Manager | 最终综合，生成 final decision |

简化流程：

```text
原始数据
  -> 四个 Analyst 报告
  -> Bull / Bear 辩论
  -> Research Manager
  -> Trader
  -> Risk Team
  -> Portfolio Manager final decision
```

本地 full agents wrapper 还会在正式运行前自动拉取一份市场环境快照，并注入 Market Analyst 的输入：

| 环境数据 | 用途 |
|---|---|
| `SPY` | 大盘基准 |
| `QQQ` | 科技/成长相对强弱 |
| `IWM` | 小盘风险偏好 |
| `TLT` | 长债/利率压力背景 |
| `^VIX` | 市场波动率/避险情绪 |

这份快照会保存为 `market_regime_snapshot.json` 和 `market_regime_snapshot.md`，并注入给 agent 作为分析上下文。默认不再把完整表格插入最终 `complete_report.md`，避免报告前几页被数据表占满；如果需要把证据表也写进报告，可以运行时加 `-IncludeEvidenceInReport`。

## 5. 默认数据窗口

当前 wrapper 覆盖了以下数据窗口：

| 项目 | 当前默认 |
|---|---:|
| Market Analyst 个股 OHLCV 固定窗口 | `365` 个自然日，截止到 `AnalysisDate` |
| Market Analyst 技术指标输出窗口 | `90` 天，截止到 `AnalysisDate` |
| 确定性个股市场证据 | `365` 个自然日，含 5/10/20/60/120/252 日收益、核心技术指标矩阵、波动率、成交量和简单形态前向收益检查 |
| 市场环境快照 | `140` 个自然日，覆盖 `SPY/QQQ/IWM/TLT/^VIX` |
| 公司新闻数量 | `20` |
| 全球/宏观新闻数量 | `10` |
| 全球/宏观新闻 lookback | `7` 天 |
| max recur limit | `120` |

含义：

- 默认不再用之前的轻量测试窗口。
- 当前更适合正式单票分析，但成本和耗时会比 smoke test 高。
- 主题/板块批量跑时，如果 ticker 很多，成本会按 ticker 数量放大。

重要区别：

- TauricResearch/TradingAgents upstream 原始逻辑里，`get_stock_data(symbol,start_date,end_date)` 的日期范围由 LLM 在工具调用时传入；`get_indicators(..., look_back_days=30)` 的默认输出窗口是 30 天。
- 本地 `run_tradingagents_full_agents.ps1` 为了减少 drift，会在 wrapper 层固定 Market Analyst 工具窗口：OHLCV 固定为向前 365 个自然日，技术指标固定为 90 天。这个改动不写入 upstream repo。
- 本地 wrapper 还会 patch Market Analyst 的运行时 prompt，把 upstream “最多 8 个指标”降级为“额外工具调用建议”，不是核心证据限制。核心指标会由 wrapper 预先计算并注入 agent 输入。
- 每次 full agents 运行会额外保存：
  - `market_tool_window_policy.json`：本次固定窗口规则。
  - `market_tool_window_calls.jsonl`：模型原本请求的日期/窗口，以及 wrapper 实际强制使用的日期/窗口。
  - `market_analyst_prompt_policy.json`：Market Analyst 本地 prompt patch 规则。
  - `execution_context.json`：本次执行意图，包括 DecisionMode、PositionStatus、RiskProfile、Horizon、Style。
  - `portfolio_manager_execution_policy.json`：Portfolio Manager 本地执行意图 patch 是否启用。
  - `runtime_patch_audit_pre_run.json`：正式 graph 创建后，Market ToolNode 是否真的绑定到本地 deterministic 工具。
  - `initial_state_injection_audit.json`：初始 state 里是否真的注入确定性证据和市场环境。
  - `data_patch_audit.json`：Yahoo 新闻和 Reddit patch 是否真的接入 dataflow。
  - `market_analysis_evidence.md/json`：确定性个股趋势、核心技术指标、风险和简单历史形态检查。
  - `market_regime_snapshot.md/json`：SPY、QQQ、IWM、TLT、VIX 市场环境。
  - 默认情况下，最终 `complete_report.md` 不再插入完整证据表；agent 会用这些数据思考，原表留在审计文件里。需要插回正文时使用 `-IncludeEvidenceInReport`。

## 6. 数据源和 API

当前 wrapper 的数据源配置：

| 数据类型 | 默认 vendor 链 | API/Key |
|---|---|---|
| 股票价格 / OHLCV | `yfinance,alpha_vantage` | Yahoo keyless；Alpha Vantage 使用 `ALPHA_VANTAGE_API_KEY` |
| 技术指标 | `yfinance,alpha_vantage` | 同上 |
| 市场环境快照 | `yfinance` | 自动拉取 `SPY/QQQ/IWM/TLT/^VIX`，keyless |
| 基本面 | `yfinance,alpha_vantage` | 同上 |
| 公司新闻 | `yfinance,alpha_vantage` | 同上；full wrapper 会对 Yahoo ticker news 多抓取后按分析窗口过滤 |
| 宏观数据 | `fred` | `FRED_API_KEY` |
| 预测市场 | `polymarket` | keyless |
| StockTwits 情绪 | StockTwits public API | keyless |
| Reddit 情绪 | Reddit RSS | keyless；wrapper 有缓存和 429 cooldown |
| LLM | OpenAI API | `OPENAI_API_KEY` |

Vendor 链的意思：

```text
yfinance,alpha_vantage
```

表示先试 Yahoo/yfinance。如果 Yahoo 为空、失败、限流或数据不可用，再尝试 Alpha Vantage。这样既能补 Yahoo 的缺口，又不会无脑消耗 Alpha Vantage 免费额度。

公司新闻有一个额外保护：full wrapper 不再只抓 Yahoo 最新 `news_article_limit=20` 条后过滤，因为活跃 ticker 的新标题会把分析窗口内的旧新闻挤掉，造成“窗口内新闻为空”的假象。当前逻辑是先多抓 Yahoo ticker news，按 `AnalysisDate` 对应窗口过滤，再最多保留 20 条喂给 agent；如果 Yahoo 过滤后仍为空，会让 vendor router 继续 fallback 到 Alpha Vantage `NEWS_SENTIMENT`。每次 Yahoo 公司新闻调用会写出 `raw_news_snapshot_<TICKER>_<START>_<END>.json`，用于检查哪些标题被抓到、哪些被日期过滤。

Reddit 也有一个额外保护：full/minimal wrapper 会缓存 Reddit RSS 结果，并在某个 subreddit 返回 `HTTP 429 Too Many Requests` 后对该 subreddit 设置 cooldown。cooldown 期间后续运行会跳过该 subreddit，而不是每只股票都重复请求、重复刷 warning。每次 Reddit 调用会写出 `reddit_snapshot_<TICKER>.json`，记录每个 subreddit 是 `fetched`、`cache_hit`、`rate_limited` 还是 `cooldown`。

不要把 API key 写进文档或 repo。当前 wrapper 会从 Process/User/Machine 环境变量读取：

```text
OPENAI_API_KEY
FRED_API_KEY
ALPHA_VANTAGE_API_KEY
```

### 6.1 数据源、agent 和权重关系

TradingAgents 当前没有在代码里写死类似 `Yahoo=40%`、`Reddit=10%` 这样的数学权重。实际流程是：

```text
数据源
  -> 对应 analyst 生成分报告
  -> Bull / Bear 用所有分报告辩论
  -> Research Manager 形成 investment plan
  -> Trader 转成交易计划
  -> Risk Team 从激进 / 中性 / 保守三角度审查
  -> Portfolio Manager 给最终 decision
```

所以“权重”不是固定公式，而是由各个 agent 在 prompt 中定性融合。下面的权重是本地使用时的**解释权重 / 可信度建议**，用于读报告和复盘，不代表 upstream 代码里的硬编码。

| 数据源 / 工具 | 主要提供什么 | 主要进入哪个 agent | 对结果的贡献方式 | 建议解释权重 |
|---|---|---|---|---|
| `get_verified_market_snapshot` | 精确 OHLCV、价格水平、指标快照 | Market Analyst | 精确价格、成交量、指标值的 source of truth | 很高。精确数值优先信这个 |
| 确定性个股市场证据 | 固定 365 天价格窗口、5/10/20/60/120/252 日收益、核心技术指标矩阵、波动率、成交量、简单形态前向收益检查 | Market Analyst；后续团队通过 Market Report 间接读取 | 约束 Market Analyst 的趋势和风险判断，减少 LLM 自选窗口和“最多 8 指标”造成的 drift | 很高，尤其短线和波段 |
| yfinance OHLCV | 历史价格、成交量、基础行情 | Market Analyst | 趋势、支撑阻力、波动、量价关系 | 很高，尤其短线 |
| yfinance technical indicators | EMA/SMA、MACD、RSI、ATR、Bollinger、VWMA 等 | Market Analyst | 技术趋势和风险框架 | 高，但特殊市场结构日要降权 |
| 自动市场环境快照 | SPY、QQQ、IWM、TLT、VIX 的 5日/20日表现、相对 SPY 强弱、均线位置 | Market Analyst；后续团队通过 Market Report 间接读取 | 判断大盘、科技、小盘、利率、波动率背景，避免只看单票指标 | 中到高。短线和指数/高 beta 股票更高 |
| Alpha Vantage OHLCV / indicators | Yahoo 失败、为空、限流时的备用行情和指标 | Market Analyst | 作为 vendor fallback，不是默认和 Yahoo 叠加投票 | 高，但要看是否实际触发 |
| yfinance / Alpha Vantage fundamentals | 公司概况、财务报表、现金流、利润表、资产负债表 | Fundamentals Analyst | 公司质量、估值、长期基本面风险 | 中到高；长期高，短线中等 |
| yfinance / Alpha Vantage company news | 个股新闻、公司事件、催化剂 | News Analyst；Sentiment Analyst 也会预取新闻 | 解释近期上涨/下跌的事件背景 | 中到高，取决于新闻质量和新鲜度 |
| yfinance / Alpha Vantage global news | 宏观/全球新闻标题 | News Analyst | 宏观风险、市场叙事、行业背景 | 中等，个股相关性强时提高 |
| FRED | CPI、PCE、失业率、联邦基金利率、10Y、收益率曲线、VIX 等宏观序列 | News Analyst | 给宏观判断提供可验证数据，不只靠新闻叙事 | 中等；宏观敏感股更高 |
| Polymarket Gamma API | 市场隐含概率，前瞻事件概率 | News Analyst | 辅助判断市场对 Fed、经济、地缘、政策事件的定价 | 低到中。是事件概率，不是股价预测 |
| StockTwits public API | 个股 cashtag 消息、Bullish/Bearish 用户标签 | Sentiment Analyst | 快速散户情绪、拥挤度、短线叙事 | 低到中。样本大且一致时提高 |
| Reddit RSS | r/wallstreetbets、r/stocks、r/investing 讨论 | Sentiment Analyst | 社区关注度、叙事主题、反身性/拥挤风险 | 低到中。按互动量和 subreddit 性质看 |
| OpenAI / Ollama LLM | 不是市场数据源；负责理解、总结、辩论、结构化输出 | 所有 LLM agent | 决定如何融合证据和表达结论 | 模型能力影响很大，但不提供事实数据 |

### 6.2 不同时间周期下的建议权重

短线交易（几天到两周）建议按这个顺序读：

| 层级 | 重点 | 大概解释权重 |
|---|---|---:|
| 第一层 | 价格、成交量、verified snapshot、关键技术指标 | 40%-55% |
| 第二层 | 公司新闻、行业催化、宏观事件、FRED | 20%-30% |
| 第三层 | StockTwits / Reddit 情绪、Polymarket 事件概率 | 10%-20% |
| 第四层 | 基本面 | 10%-20%，除非有财报/指引/重大基本面变化 |

中长期配置（3-6 个月以上）建议换成：

| 层级 | 重点 | 大概解释权重 |
|---|---|---:|
| 第一层 | 基本面、盈利质量、现金流、行业格局 | 30%-45% |
| 第二层 | 宏观/FRED、利率、周期、行业政策 | 20%-30% |
| 第三层 | 价格趋势和技术结构 | 20%-30% |
| 第四层 | 社交情绪和短线预测市场 | 0%-10%，主要当作风险提示 |

### 6.3 每个数据源怎么影响最终 decision

- Market Analyst 的市场数据会直接影响 Bull/Bear、Trader 和 Risk Team，因为价格、趋势和波动是交易计划的基础。
- Fundamentals Analyst 的报告会影响 Research Manager 的投资评级，特别是 `Buy / Overweight / Hold / Underweight / Sell` 的长期合理性。
- News Analyst 把公司新闻、宏观新闻、FRED 和 Polymarket 合成一个“事件和宏观背景”。它对短期催化、风险事件、市场预期变化很重要。
- Sentiment Analyst 把新闻、StockTwits、Reddit 合成情绪分数和置信度。它更像“拥挤度 / 叙事热度 / 反身性风险”，不应该单独当交易信号。
- Research Manager 不直接重新拉数据，而是读 Market/Sentiment/News/Fundamentals 四份报告和 Bull/Bear 辩论。
- Trader 主要读 Research Manager 的 investment plan，把观点转成交易建议。
- Risk Team 会重新引用四份 analyst 报告和 Trader 计划，从激进、中性、保守三种角度挑战。
- Portfolio Manager 主要读 Research Manager、Trader 和 Risk Team 的 debate history，输出最终 decision。因此越早期 analyst 报告中的错误，越可能被后面的 agent 放大；越明确的 source limitation，越能帮助后面 agent 降权。

### 6.4 特殊数据源的使用注意

- Polymarket 不是“股价预测器”。它只能说明某些事件的市场隐含概率，例如降息、衰退、政策、地缘事件。只有当这些事件和目标股票有明确关系时，才应该提高权重。
- Reddit 和 StockTwits 是情绪源，不是事实源。它们可以提示拥挤交易、散户追涨、恐慌、热门叙事，但不能替代价格、财报和新闻。
- FRED 是宏观事实源，可靠性高，但到单票通常是间接影响。对银行、地产、半导体周期股、高估值成长股，FRED 权重应提高。
- Yahoo/yfinance 和 Alpha Vantage 是行情/基本面数据源。当前配置是 vendor chain：先 Yahoo，失败或不可用时再 Alpha Vantage；不是两个同时平均。
- 特殊市场结构日，例如期权结算、Russell reconstitution、季末调仓，会污染成交量、ATR 和单日突破信号。命中 `work/config/market_calendar_events.json` 的日期时，短线置信度应自动降一级。

## 7. 输出文件

每次运行会生成一个新的日志目录，例如：

```text
work/logs/YYYY-MM-DD/tradingagents_TICKER_DATE_full_agents_YYYYMMDD_HHMMSS
```

常用文件：

| 文件 | 作用 |
|---|---|
| `actual_command.txt` | 实际外层/内层运行命令 |
| `console_transcript.txt` | 终端输出记录 |
| `summary.json` | 成功状态、耗时、tokens、报告路径 |
| `execution_context.json` | 本次执行意图：DecisionMode / PositionStatus / RiskProfile / Horizon / Style |
| `portfolio_manager_execution_policy.json` | 确认 Portfolio Manager 已收到本地执行意图注入 |
| `openai_probe.json` | OpenAI smoke/probe 结果 |
| `market_analysis_evidence.json/md` | 固定窗口个股证据和核心指标矩阵；默认只作审计和 agent 输入，不再写进 complete report |
| `market_regime_snapshot.json/md` | SPY/QQQ/IWM/TLT/^VIX 市场环境快照；默认只作审计和 agent 输入，不再写进 complete report |
| `saved_report/TICKER_DATE_complete_report.md` | 完整 Markdown 报告 |
| `saved_report/TICKER_DATE_complete_report.pdf` | 同名 PDF 报告，wrapper 会自动从 Markdown 导出 |
| `pdf_export.json` | PDF 导出命令、返回码和输出路径 |
| `saved_report/TICKER_DATE_HORIZON_STYLE_action_plan.md` | 标准化 action plan，含短线交易计划、波段持有计划、风险止损方案 |
| `saved_report/TICKER_DATE_HORIZON_STYLE_action_plan.pdf` | action plan 同名 PDF |
| `action_plan_generation.json` | action plan 生成命令、返回码和输出路径 |
| `action_plan_pdf_export.json` | action plan PDF 导出命令、返回码和输出路径 |
| `saved_report/...` | 分阶段报告目录 |

PDF 现在默认生成。当前导出链路使用本机 Chrome/Edge headless print-to-PDF；如果机器找不到 Chrome/Edge，可以设置 `CHROME_PATH` 指向浏览器可执行文件。

Action plan 现在也默认生成。它会在 complete report 之后额外调用一次 deep model，把完整报告整理成固定格式；因此 full agents 的 OpenAI API 用量会比只生成 complete report 略高。生成 action plan 后，wrapper 会把一个很短的“本地执行标签”追加到 complete report 末尾，并重新导出 complete report PDF；详细触发/失效/仓位规则仍以 action plan 为准。

## 8. Memory 当前状态

配置路径：

```text
work/memory/trading_memory.md
```

当前注意点：

- CLI wrapper 路径主要用于跑报告和保存结果。
- TradingAgents 的 memory 读写逻辑更完整地在 `propagate()` 路径里生效。
- 之前的 CLI stream 跑法没有生成 `trading_memory.md`。
- 等数据源和 wrapper 稳定后，再切 `propagate()` 路线更适合长期积累决策记忆。

### 8.1 Trade cycle memory

现在新增本地 trade cycle 工作流，用来管理“根据 TradingAgents 初始结论开仓后的持仓周期”：

| 脚本 | 用途 |
|---|---|
| `work/scripts/start_trade_cycle.ps1` | 根据 complete report/action plan 开始一个交易周期 |
| `work/scripts/update_trade_cycle.ps1` | 持仓期间生成每日 update 报告，不跑完整 complete report |
| `work/scripts/close_trade_cycle.ps1` | 离场后复盘整笔交易，并写入 trade cycle memory |

保存位置：

```text
work/memory/trade_cycles/
work/memory/trade_cycle_memory.md
work/memory/trade_cycles_index.json
```

后续 `run_tradingagents_full_agents.ps1` 会自动读取同 ticker 的已关闭 trade cycle memory，并注入给 agent 作为历史交易经验。详细说明见：

```text
work/notes/trade_cycle_usage_zh.md
```

## 9. 单票运行方式

你可以直接让我跑，例如：

```text
跑 NVDA，下周走势，短线，最近一个已收盘交易日
```

我会理解为：

```text
ticker = NVDA
horizon = short
date = 最近一个已收盘交易日
model = quick gpt-5.4-mini / deep gpt-5.5
reasoning = medium
data window = 20 公司新闻 / 10 宏观新闻 / 7 天
```

PowerShell 直接运行示例：

```powershell
.\work\scripts\run_tradingagents_full_agents.ps1 -Ticker NVDA -AnalysisDate 2026-06-26
```

这个默认会额外生成：

```text
saved_report/NVDA_2026-06-26_2w_short_trade_action_plan.md
saved_report/NVDA_2026-06-26_2w_short_trade_action_plan.pdf
```

指定不同 ticker：

```powershell
.\work\scripts\run_tradingagents_full_agents.ps1 -Ticker TSLA -AnalysisDate 2026-06-26
```

指定模型或 reasoning：

```powershell
.\work\scripts\run_tradingagents_full_agents.ps1 `
  -Ticker NVDA `
  -AnalysisDate 2026-06-26 `
  -QuickModel gpt-5.4-mini `
  -DeepModel gpt-5.5 `
  -ReasoningEffort medium
```

指定“两周短线交易” action plan：

```powershell
.\work\scripts\run_tradingagents_full_agents.ps1 `
  -Ticker MU `
  -AnalysisDate 2026-06-26 `
  -Horizon 2w `
  -Style short_trade `
  -ReportSections short_trade,swing_hold,risk_stop,market_structure,data_quality
```

指定“空仓新资金是否现在入场”的执行意图：

```powershell
.\work\scripts\run_tradingagents_full_agents.ps1 `
  -Ticker MU `
  -AnalysisDate 2026-06-29 `
  -Horizon 2w `
  -Style short_trade `
  -DecisionMode trade_entry `
  -PositionStatus none `
  -RiskProfile balanced
```

如果你已经有仓位，例如想问“已有 RKLB 两周波段怎么管理”，用：

```powershell
.\work\scripts\run_tradingagents_full_agents.ps1 `
  -Ticker RKLB `
  -AnalysisDate 2026-06-29 `
  -Horizon 2w `
  -Style short_trade `
  -DecisionMode position_management `
  -PositionStatus existing `
  -RiskProfile balanced
```

## 10. 时间周期说法

建议以后使用这几个自然语言模式：

| 你说 | 系统理解 |
|---|---|
| 下周走势、未来 5 个交易日、短线 | `-Horizon 1w` 或 `-Horizon 2w`，`-Style short_trade` |
| 未来两周、下两周、短线交易 | `-Horizon 2w`，`-Style short_trade` |
| 短期走势、波段、未来 2-6 周 | `-Horizon swing_2_8w`，`-Style swing_hold` |
| 长期走势、投资意见、配置建议 | `-Horizon position_3_6m`，`-Style position` |

例子：

```text
跑 NVDA，未来5个交易日，重点短线交易，不做3-6个月配置建议。
```

```text
跑 AAPL，长期走势和投资意见，偏3-6个月配置视角。
```

```text
跑 TSLA，未来2-6周波段走势，给支撑阻力和风险点。
```

当前 full wrapper 已经有 `-Horizon`、`-Style`、`-ReportSections`、`-DecisionMode`、`-PositionStatus`、`-RiskProfile` 参数。它们不会修改 `work/TradingAgents` upstream 文件；其中 `DecisionMode/PositionStatus/RiskProfile` 会在运行时注入给 Portfolio Manager 和 action plan，`Horizon/Style/ReportSections` 主要用于完整报告之后的本地标准化 action plan。

当前 action plan 配置文件：

```text
work/config/action_plan_profiles.json
```

默认映射：

| 参数 | 默认 | 含义 |
|---|---|---|
| `-Horizon 1w` | 可选 | 未来 1-5 个交易日 |
| `-Horizon 2w` | 默认 | 未来 6-10 个交易日 / 未来两周 |
| `-Horizon swing_2_8w` | 可选 | 波段 2-8 周 |
| `-Horizon position_3_6m` | 可选 | 3-6 个月配置 |
| `-Style short_trade` | 默认 | 短线交易，输出短线交易计划为主 |
| `-Style swing_hold` | 可选 | 波段持有计划为主 |
| `-Style position` | 可选 | 中期配置视角 |
| `-DecisionMode trade_entry` | 默认 | 直接判断空仓新资金现在是否入场、等触发或不交易 |
| `-DecisionMode position_management` | 可选 | 已有仓位管理，重点看持有/加仓/减仓/离场 |
| `-DecisionMode allocation` | 可选 | 组合配置视角，适合中期权重判断 |
| `-PositionStatus none` | 默认 | 当前无仓位 |
| `-PositionStatus existing` | 可选 | 已有仓位 |
| `-PositionStatus unknown` | 可选 | 仓位未知，报告会分开写新开仓和已有仓位 |
| `-RiskProfile conservative` | 可选 | 更保守，BUY_NOW 门槛最高 |
| `-RiskProfile balanced` | 默认 | 平衡档；趋势、触发、失效位和风险收益比清楚时可给 BUY_NOW |
| `-RiskProfile aggressive_short` | 可选 | 短线激进，允许更早小仓试探，但必须更紧止损 |
| `-IncludeEvidenceInReport` | 默认不加 | 把固定个股证据和市场环境原表插回 complete report；平时不建议 |

注意：这不是严格价格预测模型。它是把 TradingAgents complete report 后处理成固定格式的“情景计划 / 执行计划”。

action plan 的最终结论现在使用硬执行标签，不再只写“候选可执行，等待确认”：

| 标签 | 中文动作 | 含义 |
|---|---|---|
| `BUY_NOW` | 现在可买 | 当前分析日价格已经满足入场条件，可以按仓位和止损规则执行 |
| `BUY_PULLBACK` | 等回踩买 | 方向偏多，但当前价格不够合适，等回踩到支撑/均线区并企稳 |
| `BUY_BREAKOUT_CONFIRM` | 等突破确认买 | 方向偏多，但要等突破关键阻力并完成跟随确认 |
| `HOLD_EXISTING` | 已有仓位持有 | 适合管理已有仓位，不建议当前新开 |
| `REDUCE_OR_EXIT` | 减仓或退出 | 风险升高或失效条件触发，应降风险 |
| `WATCH_ONLY` | 只观察 | 证据混合或条件不足，暂不交易 |
| `NO_TRADE` | 不交易 | 交易计划无效、风险回报不合适或数据不足 |

如果分析日期命中特殊市场结构日，例如 Russell 重构、季末再平衡、期权到期，`BUY_NOW` 门槛会更高；偏多结果通常会被拆成 `BUY_PULLBACK` 或 `BUY_BREAKOUT_CONFIRM`，并写明需要几个正常交易日确认。

## 11. 主题/板块运行方式

主题配置文件：

```text
work/config/universes.json
```

主题运行的推荐流程：

```text
你说：跑存储股，下周走势，短线排序
  -> 读取 universes.json
  -> 找到 memory_storage 股票池
  -> 对 active tickers 逐个跑 TradingAgents
  -> 收集每只股票的 TICKER_DATE_complete_report.md / TICKER_DATE_complete_report.pdf / final decision / summary.json
  -> 再做一个板块 summary
  -> 输出强弱排序、共同风险、最佳/最差候选、组合建议
```

也就是说，主题分析不是把一堆 ticker 一次性塞给一个 agent。更稳的做法是：

```text
每只股票单独跑一遍
再统一汇总
```

这样每个 ticker 都能完整经过 Market / News / Sentiment / Fundamentals / Research / Risk / Portfolio 流程，最后汇总时再比较。

当前还没有自动化的 `run_group_analysis.ps1`。如果你现在说“跑存储股”，我可以按这个流程手动执行；下一步可以把它固化成：

```powershell
.\work\scripts\run_group_analysis.ps1 -Theme memory_storage -Horizon 2w -Style short_trade
```

## 12. 当前主题股票池

| 标签 | 中文名 | Active tickers |
|---|---|---|
| `mega_tech` | 大科技 | `MSFT, AAPL, GOOGL, AMZN, META, NVDA, TSLA` |
| `semiconductors_ai` | AI 半导体 | `NVDA, AMD, AVGO, TSM, ASML, ARM, MRVL, QCOM, INTC` |
| `semiconductor_equipment` | 半导体设备 | `ASML, AMAT, LRCX, KLAC, TER` |
| `memory_storage` | 存储股 | `MU, SNDK, WDC, STX, NTAP, SIMO` |
| `cloud_datacenter` | 云和数据中心 | `MSFT, AMZN, GOOGL, ORCL, DELL, SMCI, VRT, ANET` |
| `software_saas` | 软件 / SaaS | `CRM, NOW, ADBE, SNOW, DDOG, MDB, PLTR, NET` |
| `cybersecurity` | 网络安全 | `CRWD, PANW, ZS, FTNT, NET, OKTA` |
| `quantum` | 量子计算 | `IONQ, RGTI, QBTS, QUBT` |
| `robotics_automation` | 机器人 / 自动化 | `ISRG, TER, SYM, ABBNY, ROCK, TSLA` |
| `airlines` | 航空股 | `DAL, UAL, AAL, LUV, ALK, JBLU` |
| `space` | 航天 / 太空 | `SPCX, RKLB, ASTS, LUNR, SPCE, PL, SATL, BA` |
| `defense` | 国防军工 | `LMT, NOC, RTX, GD, HII, LHX` |
| `electric_vehicles` | 电动车 | `TSLA, RIVN, LCID, NIO, XPEV, LI` |
| `energy_oil_gas` | 能源 / 油气 | `XOM, CVX, COP, SLB, OXY, EOG` |
| `nuclear_uranium` | 核能 / 铀 | `CEG, VST, CCJ, UUUU, LEU, SMR` |
| `solar_renewables` | 太阳能 / 新能源 | `FSLR, ENPH, SEDG, RUN, NEE` |
| `large_banks` | 大银行 | `JPM, BAC, WFC, C, GS, MS` |
| `fintech` | 金融科技 | `V, MA, PYPL, SQ, COIN, HOOD` |
| `crypto_equities` | 加密相关股票 | `COIN, MSTR, MARA, RIOT, CLSK, HOOD` |
| `large_pharma` | 大药厂 | `LLY, NVO, MRK, PFE, ABBV, JNJ, AMGN` |
| `biotech` | 生物科技 | `MRNA, REGN, GILD, BIIB, VRTX, CRSP` |
| `consumer_retail` | 消费 / 零售 | `WMT, COST, TGT, HD, LOW, MCD, SBUX, NKE` |
| `china_internet` | 中国互联网 | `BABA, JD, PDD, BIDU, TCEHY, NTES, BILI` |
| `industrials_infrastructure` | 工业 / 基建 | `CAT, DE, GE, ETN, HON, MMM` |
| `logistics_rail` | 物流 / 铁路 | `UPS, FDX, UNP, CSX, NSC` |

存储股特殊说明：

| 项目 | 状态 |
|---|---|
| `SKHY` | planned ticker，等待 SK hynix Nasdaq ADR 真正有行情后再 active |
| `PSTG` | watchlist，当前行情源不可用或待确认 |
| 海外后缀 | active tickers 里不放 `.KS`、`.T` 等非美股交易所代码 |

SpaceX 特殊说明：

| 项目 | 状态 |
|---|---|
| `SPCX` | 当前放在 `space` active tickers |
| `SpaceX` | 保留为 watchlist/news context 名称 |

## 13. 常用中文指令例子

单票：

```text
跑 NVDA，下周走势，短线，最近一个已收盘交易日。
```

```text
跑 TSLA，未来5个交易日，重点短线交易，不要给3-6个月配置建议。
```

```text
跑 AAPL，长期走势和投资意见，偏3-6个月配置视角。
```

主题/板块：

```text
跑存储股，下周走势，短线排序。
```

```text
跑芯片股，未来两周走势，给强弱排序和主要风险。
```

```text
跑航天股，长期投资意见，重点看 SPCX、RKLB、ASTS。
```

```text
跑大科技，比较未来5个交易日谁最强，给组合权重建议。
```

数据/配置检查：

```text
看一下现在默认模型和数据源。
```

```text
看一下 Alpha Vantage/FRED/OpenAI key 有没有接上，不要显示 key。
```

```text
列一下当前主题股票池。
```

报告导出：

```text
把上一次 NVDA 报告导出 PDF。
```

```text
打开最近一次完整报告路径。
```

## 14. 当前不做的事情

| 项目 | 状态 |
|---|---|
| 自动交易 / Futu 下单 | 不做 |
| options 原生分析 | 暂不做；当前没有 option chain / Greeks 工具 |
| 改 TradingAgents upstream 业务逻辑 | 默认不改 |
| 长期 `.env` 文件 | 默认不创建 |
| 非美股主题 active ticker | 默认不放，除非明确要求 |

## 15. 推荐下一步

建议下一步做两个轻量增强：

1. 给单票 wrapper 继续增强自然语言目标参数：

```powershell
-Horizon 2w
-Style short_trade
-Question "你的具体分析目标"
```

当前 `-Horizon` / `-Style` 已用于 action plan 后处理；`-Question` 还没有实现。

2. 新增主题批量 wrapper：

```powershell
.\work\scripts\run_group_analysis.ps1 -Theme memory_storage -Horizon 2w -Style short_trade
```

它负责读取 `work/config/universes.json`，逐个 ticker 跑 TradingAgents，然后生成板块 summary。

## 附录：Polymarket / StockTwits 接入状态

当前两个公开数据出口都已经接入本地 TradingAgents wrapper，不需要额外 API key：

| 数据出口 | 本地用途 | 当前 endpoint | 是否需要 key | 是否收费 |
|---|---|---|---|---|
| Polymarket Gamma API | 给 News Analyst 提供预测市场隐含概率，用于宏观、政治、地缘、crypto、部分公司/行业事件的前瞻参考 | `https://gamma-api.polymarket.com/public-search` | 不需要 | 只读 market data 不收费 |
| StockTwits public symbol stream | 给 Sentiment Analyst 提供个股散户情绪、Bullish/Bearish 标注和最近消息 | `https://api.stocktwits.com/api/2/streams/symbol/{ticker}.json` | 不需要 | 当前 public stream 不收费 |

重要区别：

- Polymarket 现在只读 `Gamma API`，不是 CLOB 下单接口。
- CLOB 的公开价格/orderbook 数据也可以无 key 读取，但下单、撤单、查个人交易等需要钱包签名和 API credentials；当前本地配置不做这件事。
- StockTwits 现在只读最近 symbol stream，不接企业级历史数据包。
- 这两个出口的失败都应该被视为辅助数据缺失，不应该让核心股价、新闻、基本面分析硬崩。

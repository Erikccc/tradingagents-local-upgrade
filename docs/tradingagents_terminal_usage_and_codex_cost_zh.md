# TradingAgents Terminal 运行说明与 Codex 用量估算

更新时间：2026-06-29

这份文档记录当前本地 TradingAgents 的 terminal 跑法、路径、默认参数、输出位置，以及让 Codex 代跑时大概会消耗多少 Codex 用量。这里的“用量”分成两类：

1. TradingAgents 自己调用 OpenAI API 的 token 用量。
2. Codex 帮你启动、观察、读日志、总结时产生的 Codex 对话/工具上下文用量。

这两类不是同一笔账。你自己在 PowerShell 里直接跑 TradingAgents 时，Codex 用量基本为 0，但 OpenAI API 仍然会被 TradingAgents 使用。

## 1. 当前固定路径

请先打开 PowerShell，然后进入 sandbox 根目录：

```powershell
cd "C:\Users\ericz\Documents\Codex\2026-06-22\https-chatgpt-com-share-6a39822a-fea0"
```

进入后按 `Enter`。

当前主要路径如下：

| 用途 | 路径 |
|---|---|
| sandbox 根目录 | `C:\Users\ericz\Documents\Codex\2026-06-22\https-chatgpt-com-share-6a39822a-fea0` |
| TradingAgents repo | `C:\Users\ericz\Documents\Codex\2026-06-22\https-chatgpt-com-share-6a39822a-fea0\work\TradingAgents` |
| Python venv | `C:\Users\ericz\Documents\Codex\2026-06-22\https-chatgpt-com-share-6a39822a-fea0\work\.venvs\tradingagents` |
| full agents 脚本 | `C:\Users\ericz\Documents\Codex\2026-06-22\https-chatgpt-com-share-6a39822a-fea0\work\scripts\run_tradingagents_full_agents.ps1` |
| minimal 脚本 | `C:\Users\ericz\Documents\Codex\2026-06-22\https-chatgpt-com-share-6a39822a-fea0\work\scripts\run_tradingagents_minimal.ps1` |
| Ollama minimal 脚本 | `C:\Users\ericz\Documents\Codex\2026-06-22\https-chatgpt-com-share-6a39822a-fea0\work\scripts\run_tradingagents_ollama_minimal.ps1` |
| 日志和报告 | `C:\Users\ericz\Documents\Codex\2026-06-22\https-chatgpt-com-share-6a39822a-fea0\work\logs\YYYY-MM-DD` |
| cache | `C:\Users\ericz\Documents\Codex\2026-06-22\https-chatgpt-com-share-6a39822a-fea0\work\cache` |
| memory | `C:\Users\ericz\Documents\Codex\2026-06-22\https-chatgpt-com-share-6a39822a-fea0\work\memory` |
| 主题股票池 | `C:\Users\ericz\Documents\Codex\2026-06-22\https-chatgpt-com-share-6a39822a-fea0\work\config\universes.json` |
| action plan 规则 | `C:\Users\ericz\Documents\Codex\2026-06-22\https-chatgpt-com-share-6a39822a-fea0\work\config\action_plan_profiles.json` |
| 特殊市场结构日 | `C:\Users\ericz\Documents\Codex\2026-06-22\https-chatgpt-com-share-6a39822a-fea0\work\config\market_calendar_events.json` |
| trade cycle 说明 | `C:\Users\ericz\Documents\Codex\2026-06-22\https-chatgpt-com-share-6a39822a-fea0\work\notes\trade_cycle_usage_zh.md` |

## 2. 运行前检查

这些检查不打印 API key，只确认有没有配置。

检查 Python venv：

```powershell
.\work\.venvs\tradingagents\Scripts\python.exe --version
```

输入后按 `Enter`。正常会显示 Python 版本，例如 `Python 3.12.x`。

检查 OpenAI API key 是否存在：

```powershell
[bool][Environment]::GetEnvironmentVariable("OPENAI_API_KEY", "User")
```

输入后按 `Enter`。如果返回 `True`，说明 User 环境变量里有 key。

检查 FRED API key 是否存在：

```powershell
[bool][Environment]::GetEnvironmentVariable("FRED_API_KEY", "User")
```

输入后按 `Enter`。

检查 Alpha Vantage API key 是否存在：

```powershell
[bool][Environment]::GetEnvironmentVariable("ALPHA_VANTAGE_API_KEY", "User")
```

输入后按 `Enter`。

如果其中某个返回 `False`，不代表一定跑不了。`OPENAI_API_KEY` 是 GPT 版必须项，`FRED_API_KEY` 和 `ALPHA_VANTAGE_API_KEY` 是增强宏观、新闻、价格和基本面数据的辅助数据源。

## 3. 推荐跑法：full agents

full agents 是当前推荐的单股票正式分析入口。它会跑：

| 模块 | 当前状态 |
|---|---|
| Market Analyst | 开启 |
| News Analyst | 开启 |
| Sentiment Analyst | 开启 |
| Fundamentals Analyst | 开启 |
| Bull Researcher | 开启 |
| Bear Researcher | 开启 |
| Research Manager | 开启 |
| Trader | 开启 |
| Risk Analysts | 开启 |
| Portfolio Manager | 开启 |

full agents wrapper 还会自动拉取市场环境快照，并注入 Market Analyst 的输入：

| 数据 | 作用 |
|---|---|
| `SPY` | 大盘基准 |
| `QQQ` | 科技/成长相对强弱 |
| `IWM` | 小盘风险偏好 |
| `TLT` | 长债/利率压力背景 |
| `^VIX` | 波动率和避险情绪 |

这些数据来自 Yahoo Finance via yfinance，只使用 `AnalysisDate` 当天或之前的数据。数据会注入给 agent 使用，并保存为审计文件。默认不再把完整表格插入 `complete_report.md`，避免报告前几页被数据表占满；如果确实需要把证据表插回报告，可加 `-IncludeEvidenceInReport`。

默认模型：

| 项目 | 默认值 |
|---|---|
| provider | `openai` |
| quick model | `gpt-5.4-mini` |
| deep model | `gpt-5.5` |
| reasoning effort | `medium` |
| research depth | `1` |
| output language | `Chinese` |
| temperature | 不显式设置，wrapper 会清掉 `TRADINGAGENTS_TEMPERATURE` |
| action plan horizon | `2w` |
| action plan style | `short_trade` |
| decision mode | `trade_entry`，默认按空仓新资金是否入场来判断 |
| position status | `none`，默认假设当前无仓位；已有持仓请改 `existing` |
| risk profile | `balanced`，默认平衡档 |

说明：`temperature` 不建议用来调“更容易买入”。它只会增加/减少随机性；真正控制执行偏好的参数是 `-DecisionMode`、`-PositionStatus`、`-RiskProfile` 和 action plan 的硬执行标签规则。

运行 NVDA 示例：

```powershell
.\work\scripts\run_tradingagents_full_agents.ps1 -Ticker NVDA -AnalysisDate 2026-06-26
```

输入完整这一行后按 `Enter`。

运行 TSLA 示例：

```powershell
.\work\scripts\run_tradingagents_full_agents.ps1 -Ticker TSLA -AnalysisDate 2026-06-26
```

输入完整这一行后按 `Enter`。

指定模型和 reasoning 示例：

```powershell
.\work\scripts\run_tradingagents_full_agents.ps1 -Ticker NVDA -AnalysisDate 2026-06-26 -QuickModel gpt-5.4-mini -DeepModel gpt-5.5 -ReasoningEffort medium
```

输入完整这一行后按 `Enter`。

指定未来两周短线 action plan 示例：

```powershell
.\work\scripts\run_tradingagents_full_agents.ps1 -Ticker MU -AnalysisDate 2026-06-26 -Horizon 2w -Style short_trade
```

输入完整这一行后按 `Enter`。

指定“空仓新资金是否现在入场”的短线交易视角：

```powershell
.\work\scripts\run_tradingagents_full_agents.ps1 -Ticker MU -AnalysisDate 2026-06-29 -Horizon 2w -Style short_trade -DecisionMode trade_entry -PositionStatus none -RiskProfile balanced
```

输入完整这一行后按 `Enter`。

如果你已经有持仓，改成已有仓位管理：

```powershell
.\work\scripts\run_tradingagents_full_agents.ps1 -Ticker RKLB -AnalysisDate 2026-06-29 -Horizon 2w -Style short_trade -DecisionMode position_management -PositionStatus existing -RiskProfile balanced
```

输入完整这一行后按 `Enter`。

指定波段 2-8 周 action plan 示例：

```powershell
.\work\scripts\run_tradingagents_full_agents.ps1 -Ticker MU -AnalysisDate 2026-06-26 -Horizon swing_2_8w -Style swing_hold
```

输入完整这一行后按 `Enter`。

指定更深一点的 debate/risk rounds：

```powershell
.\work\scripts\run_tradingagents_full_agents.ps1 -Ticker NVDA -AnalysisDate 2026-06-26 -ResearchDepth 2
```

输入完整这一行后按 `Enter`。

注意：`ResearchDepth 2` 会明显增加 LLM 调用、耗时和 OpenAI API token 用量。当前默认保持 `1`。

## 4. 更快跑法：minimal

minimal 只开 Market Analyst 和 News Analyst，适合 smoke test 或快速确认模型、数据源、路径没有坏。

运行示例：

```powershell
.\work\scripts\run_tradingagents_minimal.ps1 -Ticker NVDA -AnalysisDate 2026-06-26
```

输入完整这一行后按 `Enter`。

minimal 的输出不能代表 full agents 的完整判断，因为它少了情绪、基本面、研究辩论、风险团队等模块的完整上下文。它主要用于快测。

## 4.1 持仓周期更新：trade cycle

如果你已经根据 TradingAgents 的初始 complete report/action plan 开始了一笔交易，不需要每天重新跑完整 full agents。推荐用 trade cycle：

开始周期：

```powershell
.\work\scripts\start_trade_cycle.ps1 -Ticker NVDA -EntryDate 2026-06-29 -EntryPrice 123.45 -Side long -PositionSize "25%" -InitialReport ".\work\logs\<日期>\<run目录>\saved_report\NVDA_2026-06-26_complete_report.md" -ActionPlan ".\work\logs\<日期>\<run目录>\saved_report\NVDA_2026-06-26_2w_short_trade_action_plan.md"
```

每日盘后更新：

```powershell
.\work\scripts\update_trade_cycle.ps1 -Ticker NVDA -AnalysisDate 2026-06-30 -Note "今天已建仓，检查原计划是否仍成立。"
```

离场复盘并写入 memory：

```powershell
.\work\scripts\close_trade_cycle.ps1 -Ticker NVDA -CloseDate 2026-07-12 -ClosePrice 135.20 -Reason "达到两周目标并接近上方阻力，按计划止盈。"
```

trade cycle 的输出在：

```text
work\memory\trade_cycles\
work\memory\trade_cycle_memory.md
work\memory\trade_cycles_index.json
```

以后同 ticker 再跑 full agents 时，wrapper 会自动把已关闭的 trade cycle memory 注入给 agent 作为历史经验。

## 5. 运行时什么时候按 Enter

当前本地 wrapper 是非交互式运行。你只需要：

1. 打开 PowerShell。
2. `cd` 到 sandbox 根目录，按 `Enter`。
3. 输入一整条运行命令，按 `Enter`。
4. 等待脚本跑完。
5. 去 `work\logs\YYYY-MM-DD` 里看最新生成的目录。

运行过程中不要再手动输入 ticker、date、provider、model，也不用回答 `Save report?`。wrapper 会自动处理这些 CLI 提示：

| TradingAgents 原生提示 | wrapper 自动回答 |
|---|---|
| `Save report?` | `Y` |
| `Save path (press Enter for default)` | 当前 run dir 下的 `saved_report` |
| `Display full report on screen?` | `N` |

所以你看到 terminal 里有进度输出时，不需要额外按键。等它返回 PowerShell 提示符就说明结束了。

## 6. 什么时候输入“prompt”

当前 TradingAgents 原生 CLI 主要接受结构化选项，不是自由聊天式 prompt。也就是说，TradingAgents 原本更像这样接收输入：

```text
ticker = NVDA
analysis_date = 2026-06-26
provider = openai
quick_model = gpt-5.4-mini
deep_model = gpt-5.5
analysts = market, social, news, fundamentals
research_depth = 1
language = Chinese
```

它不是直接让你输入：

```text
预测未来5个交易日，重点看短线交易，不做3-6个月配置建议
```

目前这类自然语言 prompt 更适合你对 Codex 说，由 Codex 帮你翻译成参数、记录运行意图，并在报告出来后做二次整理。例如：

```text
跑 NVDA，最近一个已收盘交易日，预测未来5个交易日，重点看短线交易，不做3-6个月配置建议。
```

Codex 会理解成：

| 项目 | 解释 |
|---|---|
| ticker | `NVDA` |
| date | 最近一个已收盘交易日 |
| horizon | 短线，未来 5 个交易日 |
| run mode | full agents |
| output | 中文报告，最后再整理成短线结论 |

当前 `run_tradingagents_full_agents.ps1` 已经有 `-Horizon`、`-Style`、`-ReportSections` 参数。它们用于完整报告之后的本地 action plan 后处理，不会改 TradingAgents 原始 agent 流程。`-Question` 还没有实现，所以非常具体的自然语言目标仍然需要 Codex 或后处理器来解释。

当前可以这样指定未来 5-10 个交易日的短线 action plan：

```powershell
.\work\scripts\run_tradingagents_full_agents.ps1 -Ticker NVDA -AnalysisDate 2026-06-26 -Horizon 2w -Style short_trade
```

action plan 的最终结论现在使用硬执行标签：

| 标签 | 动作含义 |
|---|---|
| `BUY_NOW` | 当前条件已满足，可以按计划买入或加仓 |
| `BUY_PULLBACK` | 等回踩到指定支撑/均线区并企稳再买 |
| `BUY_BREAKOUT_CONFIRM` | 等突破关键位并确认后再买 |
| `HOLD_EXISTING` | 已有仓位可以持有/管理，但不建议当前新开 |
| `REDUCE_OR_EXIT` | 减仓或退出 |
| `WATCH_ONLY` | 只观察，不交易 |
| `NO_TRADE` | 不交易 |

`BUY_NOW` 是最严格的标签。若分析日期是特殊市场结构日，或报告要求后续正常交易日确认，通常不会给 `BUY_NOW`，而会给 `BUY_PULLBACK`、`BUY_BREAKOUT_CONFIRM` 或 `WATCH_ONLY`。

如果后面要把完整自然语言目标直接注入 TradingAgents 原始 prompt，再考虑新增 `-Question` 参数。

## 7. 官方交互 CLI 的大概流程

如果不用本地 wrapper，而是直接走 TradingAgents 官方交互 CLI，一般是先进入 repo：

```powershell
cd "C:\Users\ericz\Documents\Codex\2026-06-22\https-chatgpt-com-share-6a39822a-fea0\work\TradingAgents"
```

按 `Enter`。

然后使用 venv 运行 CLI：

```powershell
..\.venvs\tradingagents\Scripts\tradingagents.exe
```

按 `Enter`。

官方 CLI 会逐步问你选项，常见步骤包括：

| 步骤 | 你需要做什么 |
|---|---|
| ticker | 输入 `NVDA`，按 `Enter` |
| analysis date | 输入日期，例如 `2026-06-26`，按 `Enter` |
| provider | 选择 `openai` |
| model | 选择或输入对应模型 |
| output language | 选择 `Chinese`，如果该选项出现 |
| analysts | 用方向键移动，用空格选中/取消，选好后按 `Enter` |
| research depth | 选最浅或输入 `1` |
| save report | 输入 `Y`，按 `Enter` |
| save path | 可以直接按 `Enter` 用默认，也可以输入自定义目录 |
| display report | 建议输入 `N`，按 `Enter`，避免 terminal 输出过长 |

我们当前更推荐本地 wrapper，因为它已经固定了路径、模型、cache、logs、memory、数据源和报告命名规则，减少手动选错的机会。

## 8. 输出目录和文件

每次 wrapper 运行都会在 `work\logs\YYYY-MM-DD` 下生成一个新目录。

full agents 目录格式：

```text
work\logs\YYYY-MM-DD\tradingagents_<ticker>_<date>_full_agents_<timestamp>
```

minimal 目录格式：

```text
work\logs\YYYY-MM-DD\tradingagents_<ticker>_<date>_minimal_<timestamp>
```

例如：

```text
work\logs\2026-06-27\tradingagents_nvda_2026-06-26_full_agents_20260627_153000
```

常用文件：

| 文件 | 用途 |
|---|---|
| `actual_command.txt` | 实际外层 PowerShell 命令和内层 Python 命令 |
| `console_transcript.txt` | terminal 输出记录 |
| `run_command.json` | ticker、date、model、analysts、provider 等运行参数 |
| `summary.json` | 成功/失败、耗时、LLM calls、tool calls、token 统计、报告路径 |
| `openai_probe.json` | OpenAI API probe 结果 |
| `execution_context.json` | 本次执行意图：DecisionMode / PositionStatus / RiskProfile / Horizon / Style |
| `portfolio_manager_execution_policy.json` | 确认 Portfolio Manager 已收到本地执行意图注入 |
| `market_analysis_evidence.json/md` | 固定窗口个股证据和核心指标矩阵；默认只作 agent 输入和审计 |
| `market_regime_snapshot.json/md` | 自动市场环境快照，包含 SPY/QQQ/IWM/TLT/^VIX；默认只作 agent 输入和审计 |
| `python_runner.log` | Python runner 日志 |
| `saved_report\<TICKER>_<DATE>_complete_report.md` | 最重要的完整 Markdown 报告 |
| `saved_report\<TICKER>_<DATE>_complete_report.pdf` | 同名 PDF 报告，wrapper 自动生成 |
| `pdf_export.json` | PDF 导出命令、返回码、stdout/stderr、输出路径 |
| `saved_report\<TICKER>_<DATE>_<HORIZON>_<STYLE>_action_plan.md` | 标准化 action plan，含短线交易计划、波段持有计划、风险止损方案 |
| `saved_report\<TICKER>_<DATE>_<HORIZON>_<STYLE>_action_plan.pdf` | action plan 同名 PDF |
| `action_plan_generation.json` | action plan 生成命令、返回码、stdout/stderr、输出路径 |
| `action_plan_pdf_export.json` | action plan PDF 导出命令、返回码、stdout/stderr、输出路径 |
| `tradingagents_results` | TradingAgents 原生结果目录 |

PDF 导出依赖本机 Chrome/Edge headless print-to-PDF。当前这台机器检测到 Chrome，可以自动导出。如果以后换机器后 PDF 失败，先安装 Chrome/Edge，或者设置 `CHROME_PATH` 指向浏览器可执行文件。

查看最新日志目录：

```powershell
Get-ChildItem .\work\logs -Directory -Recurse | Where-Object { Test-Path (Join-Path $_.FullName "summary.json") } | Sort-Object LastWriteTime -Descending | Select-Object -First 5 Name,FullName,LastWriteTime
```

输入后按 `Enter`。

查看某次运行的摘要：

```powershell
Get-Content ".\work\logs\<日期>\<替换成具体目录名>\summary.json" -Raw
```

输入后按 `Enter`。

打开最终 Markdown 报告：

```powershell
code ".\work\logs\<日期>\<替换成具体目录名>\saved_report\NVDA_2026-06-26_complete_report.md"
```

输入后按 `Enter`。如果 `code` 命令不可用，可以直接在 VS Code 里从文件树打开。

打开同名 PDF 报告：

```powershell
Invoke-Item ".\work\logs\<日期>\<替换成具体目录名>\saved_report\NVDA_2026-06-26_complete_report.pdf"
```

输入后按 `Enter`。

打开 action plan：

```powershell
code ".\work\logs\<日期>\<替换成具体目录名>\saved_report\NVDA_2026-06-26_2w_short_trade_action_plan.md"
```

输入后按 `Enter`。

打开 action plan PDF：

```powershell
Invoke-Item ".\work\logs\<日期>\<替换成具体目录名>\saved_report\NVDA_2026-06-26_2w_short_trade_action_plan.pdf"
```

输入后按 `Enter`。

## 9. TradingAgents OpenAI API 用量参考

以下是之前已有 NVDA 跑法的实际日志统计。它们是 TradingAgents 调 OpenAI API 的用量，不是 Codex 用量。

| 类型 | LLM calls | Tool calls | Input tokens | Output tokens | 耗时 |
|---|---:|---:|---:|---:|---:|
| NVDA minimal 旧测试 | 14 | 20 | 97,553 | 17,739 | 148.08 秒 |
| NVDA full agents 旧测试 | 17 | 23 | 140,263 | 24,359 | 208.84 秒 |

这些旧测试当时的模型配置与现在不完全一样。旧 full agents 记录里是 `gpt-5.4-mini` 加 `reasoning_effort=low`；现在默认已经调成：

```text
quick = gpt-5.4-mini
deep = gpt-5.5
reasoning = medium
```

所以后续正式 full agents 单股票运行，token 量级大概率仍在十几万 input tokens、两三万 output tokens附近，但成本和耗时会因为 `gpt-5.5` 与 `reasoning=medium` 变高。最终以每次 run dir 里的 `summary.json` 为准。

影响 OpenAI API 用量的主要因素：

| 因素 | 影响 |
|---|---|
| analysts 数量 | 开得越多，报告和上下文越长 |
| research depth | 从 1 增加到 2 会显著增加辩论和风险轮次 |
| 新闻数量 | `news_article_limit=20` 会比轻量测试更耗 token |
| global news 数量 | 当前 `global_news_article_limit=10` |
| 模型 | deep model 越强，单价和延迟通常越高 |
| reasoning effort | `medium` 比 `low` 更偏质量，但可能更慢、更贵 |
| 报告语言 | 中文报告本身也会贡献输出 token |

## 10. Codex 用量估算

结论先放前面：

| 运行方式 | Codex 用量 |
|---|---|
| 你自己在 PowerShell 直接跑 wrapper | 接近 0 |
| 你让 Codex 启动命令，但不让 Codex读完整报告 | 低到中等 |
| 你让 Codex 跑、实时观察、读日志、读完整报告、再总结 | 中等到偏高 |
| 出错后让 Codex 反复 debug、查代码、改 wrapper、重跑 | 高，取决于循环次数 |

更具体的估算：

| 场景 | Codex token 级别粗估 | 说明 |
|---|---:|---|
| 直接 terminal 自己跑 | 0 | 不经过 Codex 对话和工具 |
| Codex 只给你命令，不执行 | 1k 到 5k | 主要是说明和命令文本 |
| Codex 执行一次 wrapper，只读 `summary.json` 和最终路径 | 5k 到 20k | 最省 Codex 的代跑方式 |
| Codex 执行一次 wrapper，并读完整报告后做中文摘要 | 20k 到 80k | 报告本身可能 2 万到 4 万字符 |
| Codex 读取完整 console transcript、完整报告、多个中间文件 | 50k 到 150k 以上 | terminal 输出越长越耗 |
| 运行失败后排查 1 轮 | 10k 到 50k | 取决于错误日志和涉及代码量 |

这里的 Codex 用量不是 TradingAgents 的 OpenAI API token。TradingAgents 即使是 Codex 启动的，真正的分析调用仍然走你配置的 `OPENAI_API_KEY`。

最省 Codex 的工作方式：

1. 你自己在 PowerShell 里跑命令。
2. 跑完后只把 `summary.json` 里的关键内容或最终报告路径告诉 Codex。
3. 需要总结时，让 Codex 只读最终 `complete_report.md` 或同名 PDF，不要读完整 `console_transcript.txt`。
4. 除非报错，不要让 Codex 全量读取所有日志。

如果你想让 Codex 代跑，推荐这样说：

```text
帮我跑 NVDA full agents，只读 summary.json 和最终报告，不要展开完整 console transcript，最后给我结论和报告路径。
```

如果你想极省 Codex 用量，可以这样说：

```text
我自己在 terminal 跑 TradingAgents。你只给我命令和跑完后该看哪个文件。
```

## 11. 单股票常用命令模板

最近一个已收盘交易日需要按当天情况确认。当前文档日期是 2026-06-27，最近一个已收盘美股交易日是：

```text
2026-06-26
```

NVDA full agents：

```powershell
.\work\scripts\run_tradingagents_full_agents.ps1 -Ticker NVDA -AnalysisDate 2026-06-26
```

AAPL full agents：

```powershell
.\work\scripts\run_tradingagents_full_agents.ps1 -Ticker AAPL -AnalysisDate 2026-06-26
```

TSLA full agents：

```powershell
.\work\scripts\run_tradingagents_full_agents.ps1 -Ticker TSLA -AnalysisDate 2026-06-26
```

快速测试 NVDA：

```powershell
.\work\scripts\run_tradingagents_minimal.ps1 -Ticker NVDA -AnalysisDate 2026-06-26
```

## 12. 主题股票池怎么跑

主题股票池配置在：

```text
work\config\universes.json
```

当前还没有 `run_group_analysis.ps1` 自动批量脚本。现在如果你说：

```text
跑存储股，下周走势，短线排序。
```

合理流程应该是：

1. 从 `universes.json` 找到 `memory_storage`。
2. 读取 active tickers，例如 `MU, SNDK, WDC, STX, NTAP, SIMO`。
3. 对每个 ticker 单独跑一次 full agents。
4. 每只股票生成自己的 run dir 和完整报告。
5. 最后再汇总成一个主题 summary，比较强弱、共性风险、候选排序。

也就是说，主题分析不是把一堆 ticker 一次性塞进一个 TradingAgents 原生 CLI。更稳的方式是每只股票完整跑一遍，再做横向总结。

未来可以新增一个脚本：

```powershell
.\work\scripts\run_group_analysis.ps1 -Theme memory_storage -AnalysisDate 2026-06-26 -Horizon 2w -Style short_trade
```

这个脚本目前还没有实现。

## 13. 报错时先看哪里

如果 PowerShell 报 execution policy 问题，可以换这个形式运行：

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File ".\work\scripts\run_tradingagents_full_agents.ps1" -Ticker NVDA -AnalysisDate 2026-06-26
```

输入完整这一行后按 `Enter`。

如果报 OpenAI key 缺失，先检查：

```powershell
[bool][Environment]::GetEnvironmentVariable("OPENAI_API_KEY", "User")
```

如果 report 没有生成，先看最新目录：

```powershell
Get-ChildItem .\work\logs -Directory -Recurse | Where-Object { Test-Path (Join-Path $_.FullName "summary.json") } | Sort-Object LastWriteTime -Descending | Select-Object -First 1 FullName
```

然后看：

```powershell
Get-Content ".\work\logs\<日期>\<最新目录名>\summary.json" -Raw
```

再看：

```powershell
Get-Content ".\work\logs\<日期>\<最新目录名>\console_transcript.txt" -Tail 120
```

不要一开始就把整个 `console_transcript.txt` 展开给 Codex。先看最后 120 行，通常足够定位错误。

## 14. 推荐日常工作流

最省 Codex 用量的流程：

1. 你打开 PowerShell。
2. `cd` 到 sandbox 根目录。
3. 跑 full agents 命令。
4. 等 run 结束。
5. 打开最新 `summary.json`，确认 `success=true`。
6. 打开 `saved_report\<TICKER>_<DATE>_complete_report.md`，需要阅读/分享时也可以打开同名 `.pdf`。
7. 只在需要二次解读、汇总、排错时再叫 Codex。

让 Codex 代跑的流程：

1. 你告诉 Codex：ticker、日期、短线/长期、full 还是 minimal。
2. Codex 启动脚本。
3. Codex 只读取 `summary.json`、最终 report 路径、必要的错误尾部日志。
4. Codex 给你最终结论、报告路径和下一步建议。

推荐对 Codex 的一句话：

```text
帮我跑 NVDA full agents，日期用最近一个已收盘交易日。为省 Codex 用量，只读 summary.json、最终 complete report 和必要的错误尾部日志。
```

## 15. 当前默认配置备忘

| 项目 | 当前默认 |
|---|---|
| repo | `work\TradingAgents` |
| venv | `work\.venvs\tradingagents` |
| scripts | `work\scripts` |
| logs | `work\logs\YYYY-MM-DD` |
| cache | `work\cache` |
| memory | `work\memory` |
| full script | `run_tradingagents_full_agents.ps1` |
| minimal script | `run_tradingagents_minimal.ps1` |
| provider | `openai` |
| quick model | `gpt-5.4-mini` |
| deep model | `gpt-5.5` |
| reasoning effort | `medium` |
| output language | `Chinese` |
| action plan horizon | `2w` |
| action plan style | `short_trade` |
| decision mode | `trade_entry` |
| position status | `none` |
| risk profile | `balanced` |
| action plan config | `work\config\action_plan_profiles.json` |
| market event config | `work\config\market_calendar_events.json` |
| Market Analyst OHLCV lookback | 本地 full wrapper 固定为 `365` 个自然日，截止到 `AnalysisDate` |
| Market Analyst indicator lookback | 本地 full wrapper 固定为 `90` 天，截止到 `AnalysisDate` |
| deterministic market evidence | 自动生成 `market_analysis_evidence.md/json`，含 5/10/20/60/120/252 日收益、核心技术指标矩阵、波动率、成交量和简单形态前向收益检查；默认不插入 complete report 正文 |
| market regime lookback | `140` 个自然日，覆盖 `SPY/QQQ/IWM/TLT/^VIX` |
| company news limit | `20` |
| company news fetch policy | Yahoo/yfinance 多抓取后按分析窗口过滤，最多保留 20 条；Yahoo 窗口内为空时 fallback 到 Alpha Vantage `NEWS_SENTIMENT` |
| Reddit fetch policy | RSS 结果缓存；subreddit 触发 429 后 cooldown，跳过一段时间避免重复限流 |
| global news limit | `10` |
| global news lookback | `7` days |
| FRED | enabled when `FRED_API_KEY` exists |
| Alpha Vantage | enabled when `ALPHA_VANTAGE_API_KEY` exists |
| memory log target | `work\memory\trading_memory.md` |

### 数据源权重速记

TradingAgents 没有固定数学权重。数据先进入不同 analyst，再经过 Bull/Bear、Research Manager、Trader、Risk Team 和 Portfolio Manager 逐层融合。下面是读报告时的本地解释权重：

注意：upstream 原始 Market Analyst 里，`get_stock_data` 的 start/end 原本由 LLM 自己传，`get_indicators` 默认 `look_back_days=30`，并且 prompt 里有“最多 8 个指标”的工具调用建议。当前 full wrapper 已在本地运行层固定窗口，并 patch Market Analyst 运行时 prompt，把“最多 8 个指标”改成额外工具调用建议，不再限制核心指标证据；不会改 `work\TradingAgents` upstream 代码。每次运行可检查 `market_tool_window_policy.json`、`market_analyst_prompt_policy.json`、`runtime_patch_audit_pre_run.json`、`initial_state_injection_audit.json` 和 `market_tool_window_calls.jsonl`。

| 数据源 | 主要 agent | 怎么贡献到最终结果 | 读报告时的权重 |
|---|---|---|---|
| verified market snapshot / OHLCV | Market Analyst | 精确价格、成交量、指标值、趋势和波动 | 最高，尤其短线 |
| 技术指标 | Market Analyst | EMA/SMA、MACD、RSI、ATR、Bollinger 等交易结构 | 高；特殊市场结构日降权 |
| 基本面 | Fundamentals Analyst | 公司质量、财务、长期风险 | 中到高；长期更高 |
| 公司新闻 | News Analyst / Sentiment Analyst | 个股催化、事件解释 | 中到高 |
| FRED 宏观数据 | News Analyst | 利率、通胀、就业、收益率曲线等宏观事实 | 中等；宏观敏感股更高 |
| Polymarket | News Analyst | 事件隐含概率，不是股价预测 | 低到中，只在事件相关时提高 |
| StockTwits | Sentiment Analyst | 快速散户情绪、Bullish/Bearish 标签 | 低到中，看样本量 |
| Reddit | Sentiment Analyst | 社区叙事、关注度、拥挤交易风险 | 低到中，看互动量和 subreddit |

短线交易优先看：价格/成交量/技术结构 -> 新闻和宏观事件 -> 情绪和 Polymarket -> 基本面。  
中长期配置优先看：基本面 -> 宏观/FRED -> 价格趋势 -> 情绪。

完整说明见：

```text
work\notes\tradingagents_local_usage_zh.md
```

## 16. 当前限制

1. 现在的 wrapper 还没有 `-Question`、`-Theme` 参数；`-Horizon` 已经用于 action plan 后处理。
2. 现在的 wrapper 是单 ticker 运行，不是批量主题运行。
3. `-Horizon`、`-Style`、`-ReportSections` 主要用于 complete report 之后的本地标准化 action plan；`-DecisionMode`、`-PositionStatus`、`-RiskProfile` 会通过本地 wrapper 注入给 Portfolio Manager 和 action plan，但不会修改 upstream TradingAgents 文件。
4. 当前 CLI 路径主要用于生成报告，长期 decision memory 最好等后续 `propagate()` 路线稳定后再启用。
5. 每次 full agents 都可能消耗十几万 input tokens 和两三万 output tokens 级别的 OpenAI API 用量；action plan 后处理会额外调用一次 deep model。
6. 让 Codex 读取完整日志和完整报告会增加 Codex 用量，所以平时优先读 `summary.json`、最终报告和 action plan。

## 17. Polymarket / StockTwits 连接状态

当前本地 TradingAgents 已经接入两个不需要 key 的公开数据出口：

| 数据出口 | 本地用途 | endpoint | key 状态 |
|---|---|---|---|
| Polymarket Gamma API | 预测市场隐含概率，辅助 News Analyst 判断前瞻事件概率 | `https://gamma-api.polymarket.com/public-search` | 不需要 key |
| StockTwits public symbol stream | 最近个股消息、Bullish/Bearish 标注，辅助 Sentiment Analyst | `https://api.stocktwits.com/api/2/streams/symbol/{ticker}.json` | 不需要 key |

Polymarket 截图里的三个 API 可以这样理解：

| API | 用途 | 当前是否使用 |
|---|---|---|
| Gamma API | 搜市场、事件、标签、系列，是发现和浏览预测市场的主要 API | 当前使用 |
| Data API | 用户持仓、交易、活动、holders、open interest 等 | 当前不使用 |
| CLOB API | 价格、orderbook、历史价格、下单、撤单 | 当前不用于 TradingAgents 分析；下单相关不接 |

只读 Polymarket market data 不需要 API key、钱包或注册。只有进入 CLOB 下单、撤单、查询个人交易等交易流程时，才会涉及钱包签名、API credentials、USDC 和交易费用。当前项目路线是不接自动交易。

StockTwits 当前只读公开 symbol stream，不使用企业级历史数据或付费数据包。

本地 smoke test 可以用这个思路验证：

1. 用当前 venv 导入 `tradingagents.dataflows.polymarket.get_prediction_markets`。
2. 查询一个常见主题，例如 `Fed rate cut`，确认返回 Polymarket markets。
3. 用当前 venv 导入 `tradingagents.dataflows.stocktwits.fetch_stocktwits_messages`。
4. 查询 `NVDA`，确认返回最近消息或明确的 unavailable/no messages 占位符。

这些 smoke test 不会调用 OpenAI API，也不会跑完整 TradingAgents。

最近一次本地连接测试：

| 项目 | 结果 |
|---|---|
| 测试时间 | `2026-06-27 15:24:30 America/New_York` |
| Polymarket Gamma API | 成功，`Fed rate cut` 返回公开预测市场数据 |
| StockTwits public symbol stream | 成功，`NVDA` 返回最近 StockTwits 消息和 Bullish/Bearish 统计 |
| 日志目录 | `work\logs\2026-06-27\public_data_sources_smoke_20260627_152429` |
| 结果文件 | `work\logs\2026-06-27\public_data_sources_smoke_20260627_152429\smoke_output.json` |

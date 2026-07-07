# TradingAgents Trade Cycle 使用说明

更新时间：2026-06-28

这个工作流用于把一次交易当成一个完整周期管理，而不是每天从零生成完整 `complete_report`。

## 核心概念

一个 trade cycle 包含：

```text
start：根据 TradingAgents 初始报告/行动计划登记交易周期
update：持仓期间生成每日更新报告，不跑完整 complete report
close：离场后生成整笔交易复盘，并写入 trade cycle memory
```

保存位置：

```text
work/memory/trade_cycles/
work/memory/trade_cycles_index.json
work/memory/trade_cycle_memory.md
```

`trade_cycle_memory.md` 会被后续 `run_tradingagents_full_agents.ps1` 自动读取，并注入给 agent 作为“已关闭交易周期经验”。它不是当前行情数据，只是历史经验。

## 1. 开始一个交易周期

通常先跑一次 full agents：

```powershell
.\work\scripts\run_tradingagents_full_agents.ps1 -Ticker NVDA -AnalysisDate 2026-06-26 -Horizon 2w -Style short_trade
```

然后用完整报告和 action plan 开始周期：

```powershell
.\work\scripts\start_trade_cycle.ps1 `
  -Ticker NVDA `
  -EntryDate 2026-06-29 `
  -EntryPrice 123.45 `
  -Side long `
  -PositionSize "25%" `
  -Horizon 2w `
  -Style short_trade `
  -InitialReport ".\work\logs\<日期>\<run目录>\saved_report\NVDA_2026-06-26_complete_report.md" `
  -ActionPlan ".\work\logs\<日期>\<run目录>\saved_report\NVDA_2026-06-26_2w_short_trade_action_plan.md" `
  -Thesis "按 TradingAgents 初始报告开两周短线周期，观察突破/回踩确认。"
```

输出会告诉你：

```text
cycle_id
cycle_path
```

如果同一个 ticker 只有一个 open cycle，后续 update/close 不需要传 `-CycleId`。

## 2. 每日盘后更新

持仓期间每天盘后运行：

```powershell
.\work\scripts\update_trade_cycle.ps1 `
  -Ticker NVDA `
  -AnalysisDate 2026-06-30 `
  -Note "今天已按计划建仓，观察明天是否站稳关键位。"
```

这个命令不会跑完整 TradingAgents，也不会生成 `complete_report`。它会：

- 读取当前 open cycle
- 读取初始 complete report / action plan
- 读取最近几次 daily update
- 拉取当前 ticker、SPY、QQQ、IWM、TLT、VIX 的盘后数据
- 生成一份 `updates/YYYY-MM-DD_daily_update.md`

daily update 固定回答：

```text
继续持有 / 加仓 / 减仓 / 止损 / 止盈 / 暂不执行
原始 thesis 是否仍成立
入场、止损、止盈、失效条件是否触发
市场环境变化
明日操作计划
风险提示
结构化字段
```

## 3. 离场并写入 memory

离场后运行：

```powershell
.\work\scripts\close_trade_cycle.ps1 `
  -Ticker NVDA `
  -CloseDate 2026-07-12 `
  -ClosePrice 135.20 `
  -Reason "达到两周目标并接近上方阻力，按计划止盈。" `
  -ResultNote "期间最大回撤可接受，第二次 update 提醒减仓有效。"
```

这个命令会：

- 把 cycle 状态改成 `closed`
- 生成 `cycle_close_summary.md`
- 把整笔交易压缩写入 `work/memory/trade_cycle_memory.md`
- 更新 `trade_cycles_index.json`

## 4. 后续 full agents 会怎么用 memory

之后再跑：

```powershell
.\work\scripts\run_tradingagents_full_agents.ps1 -Ticker NVDA -AnalysisDate 2026-07-15
```

wrapper 会自动读取 `trade_cycle_memory.md` 里最近的 NVDA 已关闭周期，并把它作为历史经验注入给 agent。它不会替代当前行情，也不会被当作新的事实数据。

## 5. 推荐日常节奏

两周短线：

```text
第 0 天盘后：full agents + start_trade_cycle
第 1 天到离场前：每天盘后 update_trade_cycle
重大波动/新闻：额外 update_trade_cycle
离场后：close_trade_cycle
下次再跑同 ticker：自动读取已关闭 cycle memory
```

这个流程更像真实交易日志：从初始 thesis 到持仓跟踪，再到离场复盘，最后沉淀进 memory。

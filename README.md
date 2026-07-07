# TradingAgents Local Upgrade

本仓库是一个本地 overlay/upgrade，用来增强
[TauricResearch/TradingAgents](https://github.com/TauricResearch/TradingAgents)
的本地运行体验。

它不是官方 TradingAgents 发布版，也不直接修改 upstream 业务代码。当前设计是：

```text
TradingAgents upstream repo
  + local scripts/config/docs from this upgrade
  + local runtime dirs: logs/cache/memory
```

## 功能

- Full agents 非交互式 PowerShell runner
- OpenAI / Ollama minimal runner
- 固定 Market Analyst 行情窗口，减少日期和指标 drift
- 核心技术指标矩阵和市场环境快照注入
- Action plan 后处理和硬执行标签
- Markdown + PDF 报告导出
- 主题股票池 universe 和 daily scanner
- 持仓周期 trade cycle：start / update / close
- 中文使用说明和 terminal 跑法说明

## 不包含

本仓库刻意不包含：

- `.venvs/`
- `cache/`
- `logs/`
- `memory/`
- `.env` 或任何 API key
- 个人持仓记录
- 生成的完整报告和 PDF
- Ollama 模型文件
- micromamba / conda 缓存

这些内容都应该留在本机，不要上传 GitHub。

## 目录

```text
scripts/   本地 runner、scanner、trade-cycle、PDF export
config/    universe、action-plan profile、市场事件配置
docs/      中文使用说明
LICENSE    Apache-2.0
NOTICE     upstream attribution
```

## 安装到现有 work 目录

假设你的工作目录长这样：

```text
work/
  TradingAgents/
  .venvs/tradingagents/
```

从本仓库目录运行：

```powershell
.\install_upgrade.ps1 -TargetWorkRoot "C:\path\to\work"
```

它会复制：

```text
scripts -> work/scripts
config  -> work/config
docs    -> work/notes
```

并确保存在：

```text
work/logs
work/cache
work/memory
```

先 dry run：

```powershell
.\install_upgrade.ps1 -TargetWorkRoot "C:\path\to\work" -WhatIfOnly
```

## 常用命令

扫描存储股：

```powershell
.\scripts\run_daily_scanner.ps1 -Theme memory_storage -AnalysisDate 2026-07-01 -TopN 6
```

跑完整单票分析：

```powershell
.\scripts\run_tradingagents_full_agents.ps1 `
  -Ticker MU `
  -AnalysisDate 2026-07-01 `
  -Horizon 2w `
  -Style short_trade `
  -DecisionMode trade_entry `
  -PositionStatus none `
  -RiskProfile balanced
```

更新已有持仓周期：

```powershell
.\scripts\update_trade_cycle.ps1 -Ticker RKLB -AnalysisDate 2026-07-02
```

## API keys

脚本从本机环境变量读取 key，不需要 `.env`：

```text
OPENAI_API_KEY
FRED_API_KEY
ALPHA_VANTAGE_API_KEY
```

`OPENAI_API_KEY` 是 GPT 版 full agents 必需。`FRED_API_KEY` 和
`ALPHA_VANTAGE_API_KEY` 是增强数据源。

## License

本仓库使用 Apache License 2.0。Upstream TradingAgents 也是 Apache-2.0。

请保留 `LICENSE` 和 `NOTICE`，并在 README 中注明本项目基于
TauricResearch/TradingAgents 的本地扩展。

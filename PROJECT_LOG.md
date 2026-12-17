# GOLD QUANT AI — Project Log

> Durable record of confirmed decisions, source changes, compiler issues, backtests, and next steps. Update this file whenever a meaningful change or test result is confirmed.

## Project rules
- Platform: MetaTrader 5 / MQL5.
- Broker/test environment: XMGlobal-MT5 2 (Build 6411).
- Gold symbol must be exactly `GOLD.c#`; `GOLD#` is close-only.
- Strategy timeframe: M5.
- Workflow: backtest first, then demo forward test. No live trading until validated.
- Preserve V0.5 EMA/RSI/ATR entry logic unless the user approves a strategy change.
- Never force the broker minimum lot when calculated risk requires less; skip the entry instead.
- Prefer direct GitHub source updates over asking the user to edit code manually.

## Version history

### V0.5 — GOLD ONLY
- Source: `GOLD_QUANT_AI_V2_TRADER_v0.5_GOLD_ONLY.mq5`.
- Gold symbol lock: `GOLD.c#`; M5 EMA/RSI/ATR strategy.
- Risk-based lot sizing; skip entries if calculated lot is below broker minimum.
- Previously reported backtest (raw report should be checked before treating as independently verified): initial deposit $100, 612 trades, net profit +$882.44, PF 1.15, max equity DD 36.89%, max balance DD 57.13%, win rate 35.95%.

### V0.6 — GOLD ONLY
- Source: `GOLD_QUANT_AI_V2_TRADER_v0.6_GOLD_ONLY.mq5`.
- Intended to preserve V0.5 entry logic and add:
  - Pause new entries after 3 consecutive losing exit deals for the day.
  - 20% equity drawdown circuit breaker.
  - Retain daily loss limit, max 1 open position, and risk-based lot sizing.
- Initial compile issue: missing definition of `GetTodayConsecutiveLosses()`.
- Helper function was inserted and the GitHub file updated.
- Latest known commit: `6d6a26334df3b87e127668bfffc22d2109cd6bb6`.
- Status: awaiting user confirmation of MetaEditor compile result. Compilation is not yet confirmed.
- Caveats: consecutive-loss logic counts losing exit deals, so partial closes may affect the count. Equity peak is tracked only during EA runtime and resets on EA reinitialization.

## Backtest notes
- Earlier lower-risk settings ($2 and $8 risk per trade) caused entries to be skipped because calculated lot sizes were below broker minimum 0.01.
- For a fair V0.5/V0.6 comparison, keep symbol (`GOLD.c#`), M5 timeframe, date range, deposit, spread/model, and input values identical. Confirm `InpEnableTrading=true` in Strategy Tester.

## Next action
1. User compiles the latest V0.6 file in MetaEditor (F7).
2. Record exact Errors/Warnings.
3. If compile succeeds, run a like-for-like V0.5 vs V0.6 Strategy Tester comparison and record the full report metrics.

# GOLD QUANT AI — Session Log
Date: 2026-12-18
Status: Design/specification only; no MQ5 implementation or backtest validation has been completed.

## Project objective
- Build GOLD QUANT AI as a side-income project.
- Long-term target: HK$10,000 monthly net profit.
- Prioritize robust positive expectancy, drawdown control, realistic execution costs, and out-of-sample validation over aggressive returns.
- Do not force trades or increase risk merely to meet the income target.

## Existing baseline — protect
- Current strongest existing BUY baseline:
  `GOLD_1000usdbackup_EMA200_BUY_TEST_v2_CSV_RR17_SL15.mq5`
- Matching backup:
  `GOLD_1000usdbackup_EMA200_BUY_TEST_v2_CSV_RR17_SL15_BACKUP.mq5`
- Do not overwrite or modify this baseline while developing the separate scalper branch.

## New branch: GOLD SCALPER V1.1
### User's discretionary trading pattern
- Trades gold short-term using the M1 chart.
- Looks for W-bottom / double-bottom-like structures.
- Prefers anticipating the second-bottom rebound rather than waiting for bullish candle confirmation or neckline breakout.
- At/near the neckline, closes the BUY and immediately reverses into a SELL to trade the neckline rejection.
- Personal discretionary SELL stop buffer is about US$1.5, but the EA should test less/tighter alternatives rather than hard-code the personal habit.
- Typical intended scalp duration is around five minutes, with trailing stop management.

### Proposed BUY setup
- Instrument: broker's XAUUSD symbol; M1.
- BUY only near the second test of a confirmed first swing low.
- Search window: latest 30 M1 bars.
- Two-bottom separation: 3–20 M1 bars.
- Second-bottom tolerance: fixed ±US$2 from first bottom.
- A meaningful middle rebound must exist and define the neckline.
- Do not require bullish candle confirmation.
- Do not require neckline breakout before the anticipatory BUY.
- One attempt per detected structure; no duplicate entries on same structure.

### Neckline reversal
- When price reaches the neckline area, close the BUY first.
- Only after the BUY close is confirmed, immediately submit the SELL.
- If BUY close fails, do not open SELL.
- If SELL submission fails, log the execution error; do not assume reversal succeeded.
- Model Bid/Ask, spread, slippage, commissions, and execution constraints.
- Neckline may become support after a genuine breakout; evaluate this risk rather than blindly shorting every touch.

### SELL stop/exit experiments
- Test stop buffer above neckline: US$0.5, US$1.0, US$1.5.
- Compare fixed take-profit and trailing-stop approaches.
- Compare time exits at 2, 3, and 5 minutes.
- Keep BUY and SELL performance separately measurable.

### Risk and execution requirements
- One position at a time; no martingale, no averaging down, no loss-recovery sizing.
- Every trade must have a hard stop.
- Configurable daily loss limit and daily trade limit.
- Spread filter.
- Prevent repeated trades on the same W-bottom structure, including after EA restart.
- Handle MT5 netting and hedging account behavior safely.
- Close-before-reverse sequencing must be confirmed by trade result.
- Never let a failed close or failed order masquerade as a successful reversal.

### CSV / analytics
Record at minimum: structure ID, first bottom, second bottom, bottom difference, middle rebound, neckline, entry time/price, side, SL, exit time/price, holding time, gross/net P&L, spread/commission where available, exit reason, MFE, MAE, and execution errors.
Report BUY, SELL, and combined results separately:
- trade count, win rate, profit factor, expectancy, average win/loss,
- max drawdown, max consecutive losses,
- performance by time-in-trade and bottom-difference bucket.

## Validation plan
1. Freeze the existing BUY V2 baseline and work on a separate scalper file.
2. Implement the structural detector and log signals before enabling live orders if needed.
3. Backtest with realistic tick/spread/commission/slippage assumptions.
4. Compare exit and stop-buffer variants without changing multiple variables at once.
5. Use chronological development, validation, and untouched out-of-sample periods; avoid optimizing to one crash/rally regime.
6. Demo forward-test for at least 8–12 weeks before considering small live deployment; require several months of live evidence before scaling.
7. Do not treat any target return or backtest result as guaranteed.

## Next session checklist
- Re-open this log and confirm current repo/file state.
- Clarify exact neckline-touch trigger and whether SELL is allowed on first touch or needs a configurable proximity rule.
- Finalize still-unset parameters: middle-rebound minimum, BUY structural stop buffer, BUY/SELL trailing activation and distance, daily loss/trade caps, spread ceiling, lot/risk sizing.
- Then write a separate `GOLD_SCALPER_V1_1.mq5` and backup; compile, inspect errors, and test.
- Preserve the original BUY V2 file and backup unchanged.


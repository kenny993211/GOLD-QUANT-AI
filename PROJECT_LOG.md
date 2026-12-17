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

### V0.6 — first reported backtest anomaly (2026-12-18)
- User reported a very short run with only 1 trade on `GOLD.c#` M5 over 2026-08-01 to 2026-12-16, initial deposit $100, and final balance about $98.95 (net result about -$1.05).
- The displayed report was described in-chat as showing maximum equity drawdown around 20.01%. The exact raw report/export and Strategy Tester Journal have not yet been independently inspected; treat these figures as user-visible report readings, not a verified diagnosis.
- Source inspection confirms the 20% protection is calculated from the highest account equity observed since EA initialization, including floating/unrealized profit: `(peakEquity-currentEquity)/peakEquity*100`. It is account-wide, while the close routine targets this EA's own symbol/magic positions.
- Important implication: a 20.01% peak-to-current equity drawdown can coexist with a small final realized loss if the open position previously accumulated substantial floating profit and then retraced. This is a plausible explanation, not yet confirmed.
- When the threshold is reached, the EA sets `equityProtectionTriggered=true`, attempts to close its own positions, and blocks further entries until EA restart. This can explain why the test appears to stop after one trade.
- Do not change the V0.5 entry logic or loosen the 20% limit yet. Next diagnostic: inspect Strategy Tester Journal for `EQUITY DRAWDOWN LIMIT reached` and `DAILY LOSS LIMIT reached`, plus the full report's equity graph / trade history. Also verify that the one displayed trade is the only closed trade and check whether an open position remained.
- Current source review does not prove the circuit breaker is defective. The report/Journal evidence is needed before changing the code.

### V0.7 — GOLD-only diagnostic build (2026-12-18)
- New source: `GOLD_QUANT_AI_V2_TRADER_v0.7_GOLD_ONLY_DEBUG.mq5`.
- Based on V0.6; preserves GOLD.c# lock, M5 EMA/RSI/ATR entry conditions, risk sizing, 20% peak-equity circuit breaker, daily loss limit, consecutive-loss limit, and position/trade caps.
- Adds tick count to the final diagnostic summary.
- Adds once-per-server-day blocker logs for environment restrictions, equity lock, daily loss limit, daily close-time window, trading disabled, consecutive-loss cap, daily entry cap, open-position cap, and spread cap.
- Expands equity circuit-breaker output to include drawdown %, peak/current equity, balance, EA floating P/L, and today's EA closed P/L.
- GitHub commit: `b11fe41177bcd5492e9c59ebbeb6e49499afd635`.
- Status: source uploaded; NOT compiled by MetaEditor in this environment. User must compile with F7 and report exact errors/warnings before backtesting.
- Test protocol: use the same GOLD.c# M5 date range/deposit/model/spread as V0.6; set `InpEnableTrading=true`. After the test, inspect Journal for `DAILY BLOCK DIAG`, `EQUITY DRAWDOWN LIMIT reached`, `DAILY LOSS LIMIT reached`, and final `DIAGNOSTIC SUMMARY`. Do not change strategy parameters until the blocker is identified.



### V0.8 — fixed initial-equity drawdown baseline (2026-12-18)
- New source: `GOLD_QUANT_AI_V2_TRADER_v0.8_GOLD_ONLY_FIXED_DD.mq5`.
- Based on V0.7 diagnostics; preserves GOLD.c# lock, M5 EMA/RSI/ATR entry logic, risk-based sizing, daily loss limit, consecutive-loss limit, daily close-time, and trade/position caps.
- Changes equity drawdown reference from the highest floating account equity observed during the run to the account equity captured at EA initialization.
- With a $100 starting equity and a 20% setting, the circuit breaker now triggers when current account equity falls to $80 or below; a temporary floating-profit peak will no longer raise the drawdown reference and cause a profit retracement to lock entries.
- Protection still closes this EA's own GOLD.c# positions and latches entries for the remainder of the EA run once the fixed-baseline threshold is reached.
- User's V0.7 Journal confirms a 20.01% peak-equity drawdown trigger followed by repeated `code=1` equity-protection lock messages; post-close balance was about $98.95.
- Status: uploaded to GitHub; NOT compiled by MetaEditor here. User must compile with F7 before testing.
- Test protocol: same GOLD.c# M5 date range, $100 deposit, modeling mode, spread, and inputs as V0.7. Compare the new equity-protection trigger line and final report. Do not alter other risk inputs for this comparison.


### V0.9 — daily equity drawdown pause/resume (2026-12-18)
- New source: `GOLD_QUANT_AI_V2_TRADER_v0.9_GOLD_ONLY_DAILY_DD.mq5`.
- Based on V0.8; preserves the EMA/RSI/ATR entry rules, GOLD.c# lock, $20 risk input, daily closed+floating loss limit, consecutive-loss limit, max positions, spread guard, and no-forced-minimum-lot rule.
- Equity protection now uses the equity captured at the start of the current XM server day. If intraday equity falls by the configured 20%, the EA closes its own positions and pauses new entries for the remainder of that server day.
- At the next server-day rollover, it records the then-current equity as the new daily baseline, clears the daily equity pause, and re-arms the 20% daily protection. It does not reset on each tick or immediately after a loss.
- Important risk note: this is a DAILY loss circuit breaker, not a lifetime drawdown cap. Repeated losses across multiple days can still reduce the account materially; demo testing is required before any live use.
- The user previously tested $2 risk and confirmed it did not work because the calculated volume fell below the broker minimum lot. Therefore V0.9 keeps the existing $20 risk input rather than changing it to an unusable $2 setting.
- GitHub commit: 11c8dbc2039472111c66260e209a03692662161e.
- Status: uploaded, NOT compiled in MetaEditor. Must compile with F7 before backtesting.
- Test: same GOLD.c# M5 dates/model/spread/deposit and inputs as V0.8. Confirm that the Journal shows the equity pause on a loss day and `EQUITY DAILY RESET` on the next server day, after which fresh signals may open trades.


### V1.0 — $20 planned per-trade risk, 2-loss daily pause, 3 entries/day (2026-12-18)
- New source: `GOLD_QUANT_AI_V1.0_GOLD_ONLY_2LOSS_3TRADES.mq5`.
- Based on V0.9; retains GOLD.c# symbol lock, EMA/RSI/ATR entry logic, $20 risk sizing with hard estimated-SL-risk check, max 1 open position, spread guard, demo-only guard, and 23:45 server-time close window.
- Daily entry cap reduced from 20 to 3.
- Consecutive losing exit-deal limit reduced from 3 to 2; when two losing exit deals occur on the same server day, new entries are blocked until the next server day. Daily history window resets the counter on the next server day.
- Removed the prior 20% daily equity drawdown circuit breaker and the separate $40 daily loss guard, because the requested primary stop is two consecutive losses. This means the EA no longer has an aggregate daily-dollar loss stop; the two-loss rule is the daily pause mechanism.
- The $20 risk is the estimated loss at the SL when calculating volume. Actual realized loss can exceed $20 because of slippage, gaps, commissions, or execution conditions; this cannot be guaranteed as an absolute cap.
- GitHub commit: 64b7222cd5fd272e4e768430b1300c54d9d767df.
- Status: source uploaded; NOT compiled in MetaEditor. Must compile with F7 and backtest on GOLD.c# M5 before further conclusions.
- Test: confirm no more than 3 entries per server day; after 2 losing exits on a day, no further entries until next server day; on next day it resumes if other guards permit.


## V1.0 backtest investigation — V7.html (2026-12-18)
- Report file: `v7.html`; report SHA `33dcc69c092ae5e395e1b9e943f2e76bc5070ab2`.
- Test: XMGlobal-MT5 2 Build 6411; GOLD.c#; M5; 2026-08-01 to 2026-12-16; initial deposit USD 100; leverage 1:200; V1.0 inputs include risk USD 20, max 3 entries/day, max 1 open position, pause after 2 consecutive losing exits within the current server day.
- Report results: net -USD 92.18; final balance USD 7.82 (not literally zero); gross profit USD 119.02; gross loss -USD 211.20; profit factor 0.56; expected payoff -USD 5.42/trade; 17 round-trip trades; 4 winners (23.53%), 13 losers (76.47%); max single win USD 34.96; max single loss -USD 20.04; average win USD 29.75; average loss -USD 16.25; max losing streak 6 (aggregate -USD 89.94); max equity DD USD 129.71 (94.31%).
- Trade ledger shows balance progression: 2026-08-10 second loss leaves USD 38.61; 2026-08-11 trade loses USD 11.25, leaving USD 27.36; 2026-08-12 final trade loses USD 19.54, leaving USD 7.82. Thus account did not hit zero on Aug 11; near-wipeout completed on Aug 12.
- Guard behavior in source: `GetTodayConsecutiveLosses()` uses `HistorySelect(TodayStart(), TimeCurrent())`, so it only counts consecutive losing exit deals since the current server-day midnight. It correctly blocks after two same-day losses, but intentionally resets at the next server day. Ledger confirms 2 losses Aug 3 then no further Aug 3 entry; 2 losses Aug 5 then no further Aug 5 entry; 2 losses Aug 6 and Aug 7; 2 losses Aug 10 then resumes Aug 11. Daily max 3 entries was not exceeded (observed max 3 on Aug 4, Aug 6, Aug 7).
- Main cause is negative strategy expectancy, not a demonstrated failure of the daily entry cap: 13 losses vs 4 wins, PF 0.56, expectancy -USD 5.42/trade. The fixed USD 20 risk is 20% of the initial USD 100 balance; repeated losses rapidly erode equity. The report's largest realized loss USD 20.04 slightly exceeds the nominal USD 20 estimate because actual stop execution can differ from the calculated entry-to-SL risk (fill/slippage/price movement).
- Source `GOLD_QUANT_AI_V1.0_GOLD_ONLY_2LOSS_3TRADES.mq5` SHA `4534cdff6018207f63977cfa33713c663c46ccbc`. Risk sizing uses `OrderCalcProfit` at the planned entry and SL and rounds volume down; it does not guarantee a hard realized-loss cap. Consecutive-loss logic counts losing exit deals, not grouped position outcomes; partial exits may distort the count.
- Next work: do not tune entry indicators blindly. First decide whether two losses should carry across server-day boundaries (current code resets daily), then test a conservative account-level daily stop / equity survival rule and inspect strategy expectancy before another version. Do not use this V1.0 for live trading.


### V0.6.1 — trend EMA + ADX filter experiment (2026-12-18)
- New independent source: `GOLD_QUANT_AI_V2_TRADER_v0.6.1_GOLD_ONLY_TREND_ADX.mq5`; original V0.6 file is unchanged.
- Preserves V0.6 EMA9/EMA21 crossover, RSI14 entry bands, ATR14 stop distance (1.5x), reward/risk 2.0, risk sizing, daily loss limit, max positions, consecutive-loss pause, peak-equity protection, spread guard, and GOLD.c# symbol lock.
- Adds optional closed-bar trend confirmation: BUY only when the last completed candle closes above EMA200; SELL only when it closes below EMA200. Default enabled.
- Adds optional ADX(14) strength filter: only accept signals when ADX main line on the last completed candle is at least 18.0. Default enabled.
- Both filters are separately switchable in Inputs to support controlled ablation tests. Defaults: trend filter ON, EMA period 200, ADX filter ON, ADX period 14, minimum ADX 18.
- Diagnostic bar output now includes EMA200, ADX, and filter pass/fail values. Entry comments identify V0.6.1.
- This is an experiment, not a proven improvement. The new build has NOT been compiled in MetaEditor and has NOT been backtested. Compile with F7 first, then compare with V0.6 using identical symbol, date range, deposit, modeling mode, spread, and unchanged risk settings. Record trade count as well as PF/net profit/drawdown to detect over-filtering.


### V0.6.1 hotfix — prevent premature first-loss lock (2026-12-18)
- User reported V0.6.1 stopped opening new trades after the first losing trade, matching the earlier V0.6 equity-lock symptom.
- Inspection: V0.6.1 inherited the peak-equity circuit breaker, default 20%. On a USD 100 account with USD 20 planned risk, a normal stop-out or intratrade equity retracement can reach the threshold and latch the EA until restart. This can prevent subsequent entries even though the daily loss guard and 3-loss pause have not been reached.
- Hotfix: set `InpMaxEquityDrawdownPct=0.0` by default, which disables only the peak-equity latch. Keep the existing daily closed+floating loss limit (USD 40 default), consecutive-loss pause (3), max 1 position, and all entry filters intact. User can re-enable the equity circuit breaker manually if desired, but it is not suitable at a 20% threshold with USD 20 risk on USD 100 starting equity.
- Trend EMA200 and ADX14 filters remain enabled by default; this hotfix does not remove them.
- GitHub update commit: 5dc5ef8295ee4983e16aed26a66e41acb8836c21.
- Status: source uploaded, NOT compiled or backtested. Compile with F7, then inspect Journal for absence of `EQUITY DRAWDOWN LIMIT reached`; confirm subsequent qualifying signals can enter. Daily loss limit and 3 consecutive losses remain active.


### Baseline locked from user uploads (2026-12-18)
- User identified `GOLD_1000usdbackup.mq5` as the most profitable EA source and requested it be the new optimization baseline. Treat this file as the source of truth; do not base future strategy changes on V0.6/V0.6.1 unless explicitly requested.
- Source: `GOLD_1000usdbackup.mq5`, blob SHA `ec2f648f355b71a61e8ad76b57fb5bb7f02a5b8c`. Header identifies it as v0.50 / GOLD-only M5 EMA9/EMA21 + RSI14 + ATR14. Inputs include risk USD 20, daily loss limit USD 40, max 1 open position, max 20 new trades/day, spread cap 33 points, SL ATR x1.5, RR 2.0. Symbol hard lock GOLD.c#.
- Latest user test report: `stocklog.html`, blob SHA `7eb0ac444903583bee75653e80d82f46d7e4234d`. Strategy Tester XMGlobal-MT5 2 Build 6411; GOLD.c#; M5; 2026-08-01 to 2026-12-16; initial deposit USD 100; 100% history quality.
- Report metrics: net profit +USD 882.44; gross profit 6,647.12; gross loss -5,764.68; profit factor 1.15; expected payoff +1.44; total trades 612; win rate 35.95% (220 wins / 392 losses); max balance DD USD 275.82 (57.13%); max equity DD USD 286.09 (36.89%); largest win +40.38; largest loss -21.66; average win +30.21; average loss -14.71; max consecutive losses 17 (-221.69).
- Important: despite the filename `GOLD_1000usdbackup`, the attached Stocklog report states initial deposit USD 100, not USD 1,000. Confirm test capital before interpreting risk sizing.
- This is the selected performance baseline, not evidence of low risk: profit factor is modest and drawdown / losing streak are high. Future versions should preserve the entry logic initially and make risk/safety changes separately so performance impact can be measured.


## 2026-12-18 — Risk test v1
- Created `GOLD_1000usdbackup_RISK_TEST_v1.mq5` as a separate test copy; the baseline file was not overwritten.
- Risk settings: maximum planned loss per trade USD 20 (existing risk-sizing control), daily realized + floating loss stop USD 20 (close EA positions and block further entries), maximum 3 entries per day, and pause new entries for the rest of the day after 2 consecutive losing closing deals.
- Entry logic and indicators were intentionally left unchanged to isolate risk-control effects.
- This is a source-level change only. Compile in MetaEditor and backtest on the same symbol, period, deposit, spread, and modelling settings before comparing performance. Not yet validated by MT5.


### RISK TEST v2 — $20 per trade / $40 daily / 90-minute cooldown (2026-12-18)
- New independent source: `GOLD_1000usdbackup_RISK_TEST_v2.mq5`.
- Based on RISK TEST v1; baseline `GOLD_1000usdbackup.mq5` and v1 are unchanged.
- Risk controls:
  - Planned stop-loss risk per new trade remains capped at USD 20 by the existing risk-based lot sizing and hard estimated-SL-risk check. Actual realized loss can exceed USD 20 due to slippage, gaps, commissions, or execution.
  - Daily closed + EA floating P/L stop is USD 40. At or below -USD 40, EA closes its own positions and blocks further entries for the remainder of the server day.
  - After the latest completed losing trade, new entries are paused for 90 minutes. A later non-losing completed trade clears the cooldown; a loss just before midnight continues to apply across midnight while its 90-minute period remains.
  - Maximum 3 new entries per server day.
  - Removed the two-consecutive-loss pause completely.
- EMA/RSI/ATR entry logic, GOLD.c# symbol lock, one-open-position limit, spread guard, demo-only guard, and no-forced-minimum-lot behavior are unchanged.
- GitHub create commit: a03f80f1103f96be6d4df1155d92ab837f171479.
- Status: source uploaded; NOT compiled or backtested in MetaEditor. User must compile with F7 and then run a like-for-like Strategy Tester comparison.

## 2026-12-18 — RISK TEST v2 adjustment: daily loss cap disabled
- Updated `GOLD_1000usdbackup_RISK_TEST_v2.mq5`.
- Removed the daily maximum loss limit entirely; no daily loss-based forced close or entry lock.
- Retained USD 20 planned stop-loss risk per trade, 90-minute cooldown after a losing close, and maximum 3 new entries per broker day.
- Removed the obsolete daily-loss input and its initialization validation.
- Entry strategy unchanged. Compile and backtest in MT5 still required; no compile/backtest has been run here.


## 2026-12-18 — Diagnostic CSV build for September BUY investigation
- New independent source: `GOLD_1000usdbackup_DIAG_v1.mq5`, copied from RISK TEST v2. Existing v2 and the selected baseline are unchanged.
- Adds a CSV export to MT5 shared `Common\\Files` named `GQAI_BUY_DIAGNOSTIC.csv`.
- Writes one row for every completed-bar EMA9/EMA21 crossover reached by the existing evaluation path, including cross direction, whether the existing RSI band accepts the BUY/SELL signal, previous two closes, EMA values on bars 2 and 1, RSI14, ATR14, and spread.
- Captures EMA crossovers even when RSI rejects the signal, which helps distinguish weak BUY crosses from RSI-filtered crosses.
- No entry conditions, risk settings, trade limits, or order execution logic intentionally changed.
- GitHub create commit: `1a7c98574b7ac34b9490b84b4c3e86225ec9a762`.
- Status: source uploaded; NOT compiled or backtested here. User must compile with F7 and run the same Strategy Tester date range/settings. After the test, retrieve `GQAI_BUY_DIAGNOSTIC.csv` from the MT5 shared Common Files folder and upload it in chat. The CSV should be much smaller than the full Journal.


## 2026-12-18 — RISK TEST v3 BUY filter experiment
- New independent source: `GOLD_1000usdbackup_RISK_TEST_v3_BUY_FILTER.mq5`, created from RISK TEST v2. The baseline, v2, and diagnostic source are unchanged.
- BUY-only changes: minimum BUY RSI raised from 50 to 55 (upper bound remains 70); require completed-bar EMA9 minus EMA21 to be at least 0.30 price units after the EMA bullish crossover.
- SELL conditions remain unchanged (EMA9/EMA21 bearish cross and RSI 30–50).
- All v2 risk/execution controls remain unchanged: planned risk USD 20, 90-minute cooldown after a losing close, max 3 entries per day, max 1 open position, GOLD.c# symbol lock, spread guard, demo-only guard, and no daily loss cap.
- Motivation: September matched trade/indicator analysis showed BUY winners had a higher average EMA gap (0.362) than BUY losers (0.253). A retrospective September-only filter (EMA gap >0.30 and RSI >=55) retained 12 of 38 BUY trades and yielded +USD 99.09 versus the unfiltered BUY result of -USD 150.91. This is in-sample exploratory evidence only; it is not proof of out-of-sample profitability and may overfit September.
- The 0.30 threshold is expressed in GOLD price units, not points or pips. The filter is applied only to the current completed candle's EMA gap.
- Status: source uploaded, NOT compiled or backtested here. User must compile with F7, then compare v2 and v3 using identical Strategy Tester settings and dates. Record trade count, net profit, PF, expected payoff, and drawdown; inspect all months, not September alone.


## EMA200 BUY-only test v1 — 2026-12-18
- Created `GOLD_1000usdbackup_EMA200_BUY_TEST_v1.mq5` from the original `GOLD_1000usdbackup.mq5` (base blob SHA: `ec2f648f355b71a61e8ad76b57fb5bb7f02a5b8c`).
- Single strategy change: BUY entries additionally require the completed signal candle close to be above EMA200.
- SELL entry logic is unchanged.
- Original risk, daily loss limit, lot sizing, spread guard, daily entry count, SL/TP and close-time logic are unchanged.
- Original baseline file was not modified.
- This is an isolated hypothesis test only; not compiled or backtested by the assistant. Compare on identical MT5 tester settings before accepting or discarding it.


## EMA200 BUY-only test v2 — CSV + USD 15 risk + RR 1:1.7 (2026-12-18)
- New independent source: `GOLD_1000usdbackup_EMA200_BUY_TEST_v2_CSV_RR17_SL15.mq5`, copied from EMA200 BUY-only test v1. V1 and the original baseline remain unchanged.
- Keeps the v1 strategy filter: BUY requires the completed signal candle close above EMA200; SELL logic is unchanged.
- Planned maximum stop-loss risk per trade reduced from USD 20 to USD 15 through the existing risk-based lot sizing and hard estimated-SL-risk check. Actual realized loss can still exceed USD 15 due to slippage, gaps, commissions, or execution.
- Reward/risk changed from 1:2.0 to 1:1.7. ATR14 x 1.5 stop-distance logic remains unchanged.
- Daily loss limit remains USD 40; other trade-count, spread, symbol, position, and close-time settings remain as in v1.
- Adds automatic CSV export for each closing deal to the MT5 shared folder: `Common\\Files\\GQAI_EMA200_BUY_TEST_V2.csv`. The CSV includes entry/exit timestamps, symbol, magic number, position ID, side, volume, entry/exit prices, profit, swap, commission, fee, net result, and close reason.
- CSV is written when a closing deal is received. Partial closes are recorded as separate closing-deal rows.
- GitHub create commit: `3aa717753e83a2b5901b845df2a8a9bf46c1a8c9`.
- Status: source uploaded; NOT compiled or backtested by the assistant. User must compile with F7 first, then run a like-for-like Strategy Tester test. After the test, retrieve the CSV from the MT5 shared Common Files folder and upload it for trade-level analysis.


## 2026-12-18 — V2 protected backup + V3 BUY EMA200 slope experiment
- User identified the current V2 file as the strongest version so far and requested a backup before further changes.
- Exact backup created: `GOLD_1000usdbackup_EMA200_BUY_TEST_v2_CSV_RR17_SL15_BACKUP.mq5`. It is a byte-for-byte copy of `GOLD_1000usdbackup_EMA200_BUY_TEST_v2_CSV_RR17_SL15.mq5`; the working V2 source was not modified.
- New independent experiment: `GOLD_1000usdbackup_EMA200_BUY_TEST_v3_BUY_SLOPE.mq5`, derived from V2.
- V3's only strategy change is BUY-only: in addition to the existing completed-candle close above EMA200 condition, require EMA200 on completed bar 1 to be greater than EMA200 on completed bar 6 (`trend[1] > trend[6]`), i.e. EMA200 rising over the five-bar interval. SELL signal conditions are unchanged.
- V3 retains USD 15 planned risk, RR 1:1.7, ATR14 x 1.5 stop distance, USD 40 daily loss limit, GOLD.c# symbol lock, max 1 open position, max 20 entries/day, spread guard, and other V2 execution controls.
- CSV output is separated from V2: V3 writes to `Common\\Files\\GQAI_EMA200_BUY_TEST_V3.csv`; V2 continues to use `GQAI_EMA200_BUY_TEST_V2.csv`.
- GitHub backup commit: `46ed2e6c06e2a4957d128865c17f0880e1c18ebd`; V3 commit: `e9b2735cc8f9496d0f8b3d3c8411354fc67613f3`.
- Status: files uploaded and source-level replacement checks passed. Neither V2 nor V3 has been compiled or backtested by the assistant. Compile V3 with F7 first; if clean, run the exact same Strategy Tester settings/date range/deposit/model/spread as V2. Compare V2 vs V3 trade count, net profit, PF, expected payoff, max equity DD, and BUY-only results. Keep V2 backup as the rollback version; do not overwrite it.


## 2026-12-18 — V3 CSV received; HTML report mismatch identified
- User uploaded `GQAI_EMA200_BUY_TEST_V3.csv` and `stockv3.html` to the repository.
- CSV parsed as 584 closing-deal rows (no header row present in the uploaded file). Date range runs from 2026-08-03 through 2026-12-15.
- CSV aggregate: net +USD 1,064.58; gross profit USD 4,831.30; gross loss -USD 3,766.72; PF 1.283; 249 positive / 334 negative / 1 zero-net rows; win rate 42.64% when excluding zero-net rows from numerator but using all rows as denominator; average net +USD 1.82 per row.
- BUY: 149 rows, net -USD 70.58, gross profit USD 1,010.64, gross loss -USD 1,081.22, PF 0.935, 51 wins / 98 losses, win rate 34.23%.
- SELL: 435 rows, net +USD 1,135.16, PF 1.423, 198 wins / 236 losses, win rate 45.52%.
- Monthly BUY net: Aug +USD 180.64 (48 rows); Sep -USD 177.40 (25); Oct -USD 35.57 (32); Nov -USD 71.13 (28); Dec +USD 32.88 (16).
- Compared with the earlier V2 CSV analysis (619 rows, net +USD 1,188.12, PF 1.299; BUY 191 rows, net -USD 38.36), V3 CSV has 42 fewer BUY rows but BUY net is worse by USD 32.22; total net is lower by USD 123.54 and PF lower by 0.016. This does not support the hypothesis that the EMA200 slope filter improved BUY performance.
- Important report mismatch: uploaded `stockv3.html` identifies the tested EA as `GOLD_1000usdbackup_RISK_TEST_v2`, inputs risk USD 20 and RR 2.0, and reports 291 trades with net +USD 418.95 and PF 1.14. It is not a matching report for the V3 EA (USD 15 risk, RR 1.7, EMA200 BUY slope filter), so its drawdown and other summary metrics must NOT be attributed to V3.
- CSV file contains no column header; verify whether it was appended from an existing Common Files file or exported from a clean V3 run. Before accepting the result, confirm the Strategy Tester report is for `GOLD_1000usdbackup_EMA200_BUY_TEST_v3_BUY_SLOPE`, risk USD 15, RR 1.7, same dates/model/spread/deposit as V2, and that the V3 CSV was cleared before rerun.
- Current conclusion: V3 is not better than V2 on the available CSV figures. Keep the exact V2 backup as the best validated candidate; do not promote V3. V3 has not been independently compiled or rerun by the assistant.


## 2026-12-18 — V4 BUY diagnostic-only build
- Created `GOLD_1000usdbackup_EMA200_BUY_TEST_v4_DIAGNOSTIC.mq5` as an independent file derived from V3; V2, V3, and the V2 backup were not modified.
- V4 does not change the BUY entry conditions, SELL entry conditions, risk sizing, SL/TP, daily loss limit, spread guard, max positions, or trade limits. It only adds a separate diagnostic CSV for every bullish EMA9/EMA21 cross candidate, including candidates rejected by BUY filters.
- Diagnostic output: `Common\\Files\\GQAI_BUY_SIGNAL_DIAGNOSTIC_V4.csv`. Fields include signal candle OHLC/time, EMA9/EMA21, RSI14, ATR14, EMA200, EMA200 five bars earlier, EMA200 slope, close-to-EMA200 distance, and pass/fail flags for RSI, price above EMA200, rising EMA200, and final BUY acceptance.
- V4's closed-trade CSV is separately named `Common\\Files\\GQAI_EMA200_BUY_TEST_V4.csv`, so it does not append to the V3 trade CSV.
- SELL logic remains unchanged from V3. The only purpose is to collect evidence about BUY signal candidates before deciding what to change.
- GitHub file SHA: `1d9d060885d696c7efea54cb5d2bca2ac3aa8684`; creation commit: `075bada69acb93c4221f4b6c1838d21d4d959ffb`.
- Source uploaded and re-fetched for verification. Not compiled or backtested by assistant; user must compile with MetaEditor and run Strategy Tester.

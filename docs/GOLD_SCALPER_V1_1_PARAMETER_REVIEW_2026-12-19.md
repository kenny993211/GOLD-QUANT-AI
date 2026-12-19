# GOLD SCALPER V1.1 — Parameter Review
Date: 2026-12-19
Status: Repository audit complete; parameter review only. No MQ5 implementation, compilation, or backtest has been performed.

## Repository integrity check
- Session specification reviewed: `docs/GOLD_SCALPER_SESSION_2026-12-18.md`.
- Protected BUY baseline: `GOLD_1000usdbackup_EMA200_BUY_TEST_v2_CSV_RR17_SL15.mq5`.
- Matching backup: `GOLD_1000usdbackup_EMA200_BUY_TEST_v2_CSV_RR17_SL15_BACKUP.mq5`.
- Both files currently resolve to blob SHA `da3ebd276ac1a895f4e6a68d1f3553a12f727adc`; they are byte-identical at this audit.
- Neither protected file was modified.

## Confirmed strategy decisions
- Separate XAUUSD M1 strategy branch; do not merge into or overwrite BUY V2.
- Anticipatory BUY near second test of first swing low; no bullish candle confirmation and no neckline-breakout requirement.
- First-to-second low separation: 3–20 completed M1 bars.
- Second-low tolerance: fixed ±US$2 from first low.
- Require an intermediate rebound defining a neckline.
- At neckline trigger: close BUY first; submit SELL only after close is confirmed.
- One position at a time; no martingale or averaging down; every trade has a hard stop.
- Measure BUY and SELL legs independently and include realistic execution costs in results.

## Parameter review — candidates, not approved settings
These are controlled test grids, not claims about optimal values.

| Parameter | Candidate values / rule | Still needs |
|---|---|---|
| Minimum middle rebound | Test US$1 / US$2 / US$3 from the lower bottom to the intermediate high | Decide whether to express as absolute dollars or ATR-normalized threshold after reviewing observed examples |
| BUY structural SL buffer | Test US$0.5 / US$1.0 / US$1.5 below the second-bottom support zone | Confirm whether stop anchors to second wick low, lower of both lows, or a defined support-zone edge |
| SELL SL buffer | US$0.5 / US$1.0 / US$1.5 above neckline/reversal level | Already specified as experiment; define exact price reference |
| BUY trailing | Test activation and distance as separate variables; candidate activation US$1 / 1.5 / 2 and trail gap US$0.5 / 0.75 / 1 | User's actual manual trailing behavior and whether initial SL remains fixed until activation |
| SELL trailing | Same independent grid, not assumed identical to BUY | Confirm if SELL is managed differently |
| Time exit | Compare 2 / 3 / 5 minutes with no forced time exit as a control | Determine whether time exit closes all positions or only if trade has not progressed |
| Daily loss cap | Do not copy BUY V2's US$40 automatically | User-approved risk budget for this separate strategy |
| Daily trade cap | Test 3 / 5 / 10 only after risk budget is defined | User-approved maximum and whether BUY+SELL reversal legs count as one setup or two entries |
| Spread ceiling | Hard block above a configured ceiling; log observed spread distribution first | Broker symbol digits, point size, typical and tail spread from tester data |
| Position sizing | Fixed USD risk per initial BUY setup; size by OrderCalcProfit and round volume down | Approved risk per setup and whether reversal SELL shares the same total risk budget |

## Critical design questions before implementation
1. The user's rationale for the original manual pattern has not yet been captured. In the ongoing conversation, the assistant explicitly asked why the user originally chose anticipatory second-bottom BUY and neckline SELL; the answer is necessary to distinguish a deliberate market hypothesis from a habit that merely looked good in selected examples.
2. Define what “price reaches neckline” means in executable terms: first Bid/Ask touch, a configurable distance/proximity band, or a close/cross. A first touch can be a breakout rather than rejection.
3. Define neckline source: highest high between the two lows, a confirmed swing high, or a zone with tolerance.
4. Define whether a reversal SELL is attempted on every neckline touch or only once per structure, and what happens if the BUY was stopped before neckline.
5. Define BUY/SELL risk accounting across the reversal: separate per-leg risk or a cap on total structure loss.

## Next steps
- Capture the user's original reasoning and examples before freezing the signal model.
- Resolve the neckline trigger and stop anchors.
- Agree the risk budget, daily limits, spread ceiling, and lot-sizing policy.
- Only then write a new `GOLD_SCALPER_V1_1.mq5` and a separate backup.
- Compile and inspect actual compiler output; then run controlled backtests and report measured results only.

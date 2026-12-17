//+------------------------------------------------------------------+
//| GOLD_QUANT_AI_V3_EMA200_BUY_SLOPE_GOLD_ONLY.mq5                      |
//| XM GOLD# - risk-first rule-based EA                               |
//| Rebuilt from the project handover; review/compile in MetaEditor.   |
//+------------------------------------------------------------------+
#property strict
#property version   "0.56"
#property description "Test v6: SELL-only with falling EMA200 filter; BUY entries disabled"

#include <Trade/Trade.mqh>
CTrade trade;

//--- Hard-coded symbol lock: not user-editable in Inputs
const string ALLOWED_SYMBOL = "GOLD.c#";

//--- Trading controls
input bool   InpEnableTrading       = false;   // Must be enabled manually
input bool   InpDemoOnly            = true;
input long   InpMagicNumber          = 20261217;
input double InpRiskPerTradeUSD      = 15.0;
input double InpDailyLossLimitUSD    = 40.0;
input double InpMinLots              = 0.01;   // Broker minimum; risk cap takes priority
input double InpMaxLots              = 0.04;
input int    InpMaxSpreadPoints      = 33;
input int    InpMaxNewTradesPerDay   = 20;
input int    InpMaxOpenPositions     = 1;
input int    InpCloseHour            = 23;
input int    InpCloseMinute          = 45;
input int    InpDeviationPoints      = 30;

//--- Signal settings
input ENUM_TIMEFRAMES InpTimeframe   = PERIOD_M5;
input int    InpFastEMA              = 9;
input int    InpSlowEMA              = 21;
input int    InpRSIPeriod            = 14;
input double InpBuyRSIMin            = 50.0;
input double InpBuyRSIMax            = 70.0;
input double InpSellRSIMin           = 30.0;
input double InpSellRSIMax           = 50.0;
input int    InpATRPeriod            = 14;
input double InpSL_ATR_Multiplier    = 1.5;
input double InpRewardRisk           = 1.7;
input double InpMinimumRewardRisk    = 1.5;

//--- Indicator handles
int hFastEMA = INVALID_HANDLE;
int hSlowEMA = INVALID_HANDLE;
int hRSI     = INVALID_HANDLE;
int hATR     = INVALID_HANDLE;
int hTrendEMA = INVALID_HANDLE;
datetime lastBarTime = 0;
int diagnosticBars = 0;
int diagnosticCrossUp = 0;
int diagnosticCrossDown = 0;
int diagnosticBuySignals = 0;
int diagnosticSellSignals = 0;
bool warnedTradingDisabled = false;

string TradeSymbol;
const string CSV_FILE_NAME = "GQAI_SELL_EMA200_FALLING_V6.csv";
const string BUY_DIAG_CSV_FILE = "GQAI_BUY_DIAGNOSTIC_SELL_EMA200_FALLING_V6.csv";

//+------------------------------------------------------------------+
int OnInit()
{
   // Hard symbol lock: never inherit an arbitrary chart/tester symbol.
   TradeSymbol = ALLOWED_SYMBOL;
   if(StringLen(TradeSymbol) == 0)
   {
      Print("INIT FAILED: ALLOWED_SYMBOL is empty.");
      return INIT_FAILED;
   }
   if(_Symbol != ALLOWED_SYMBOL)
   {
      Print("INIT FAILED: WRONG SYMBOL. This EA is locked to ", ALLOWED_SYMBOL,
            " but chart/tester symbol is ", _Symbol,
            ". No trades will be placed on BTC or any other symbol.");
      return INIT_FAILED;
   }
   if(!SymbolSelect(TradeSymbol, true))
   {
      Print("INIT FAILED: cannot select allowed symbol ", TradeSymbol,
            ". Error=", GetLastError());
      return INIT_FAILED;
   }

   if(InpRiskPerTradeUSD <= 0 || InpDailyLossLimitUSD <= 0 ||
      InpMaxSpreadPoints <= 0 || InpMinLots <= 0 ||
      InpMaxLots < InpMinLots || InpRewardRisk < InpMinimumRewardRisk)
   {
      Print("INIT FAILED: invalid risk or execution inputs.");
      return INIT_PARAMETERS_INCORRECT;
   }

   hFastEMA = iMA(TradeSymbol, InpTimeframe, InpFastEMA, 0, MODE_EMA, PRICE_CLOSE);
   hSlowEMA = iMA(TradeSymbol, InpTimeframe, InpSlowEMA, 0, MODE_EMA, PRICE_CLOSE);
   hRSI     = iRSI(TradeSymbol, InpTimeframe, InpRSIPeriod, PRICE_CLOSE);
   hATR     = iATR(TradeSymbol, InpTimeframe, InpATRPeriod);
   hTrendEMA = iMA(TradeSymbol, InpTimeframe, 200, 0, MODE_EMA, PRICE_CLOSE);

   if(hFastEMA == INVALID_HANDLE || hSlowEMA == INVALID_HANDLE ||
      hRSI == INVALID_HANDLE || hATR == INVALID_HANDLE || hTrendEMA == INVALID_HANDLE)
   {
      Print("INIT FAILED: indicator handle creation failed. Error=", GetLastError());
      return INIT_FAILED;
   }

   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(InpDeviationPoints);
   trade.SetTypeFillingBySymbol(TradeSymbol);
   InitializeTradeCsv();
   InitializeBuyDiagnosticCsv();
   Print("V6 MODE: SELL ONLY + EMA200 FALLING FILTER. BUY orders disabled; SELL requires EMA200[1] < EMA200[6].");

   Print("GOLD TRADER v0.55 SELL-ONLY initialized. AllowedSymbol=", ALLOWED_SYMBOL, " ChartSymbol=", _Symbol,
         " Tester=", (bool)MQLInfoInteger(MQL_TESTER),
         " EnableTrading=", InpEnableTrading,
         " Timeframe=", EnumToString(InpTimeframe),
         " SymbolTradeMode=", (int)SymbolInfoInteger(TradeSymbol, SYMBOL_TRADE_MODE),
         " SpreadLimitPoints=", InpMaxSpreadPoints,
         " RiskUSD=", DoubleToString(InpRiskPerTradeUSD, 2));
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   Print("DIAGNOSTIC SUMMARY: bars=", diagnosticBars,
         " EMAcrossUp=", diagnosticCrossUp,
         " EMAcrossDown=", diagnosticCrossDown,
         " BUYsignals=", diagnosticBuySignals,
         " SELLsignals=", diagnosticSellSignals,
         " reason=", reason);
   if(hFastEMA != INVALID_HANDLE) IndicatorRelease(hFastEMA);
   if(hSlowEMA != INVALID_HANDLE) IndicatorRelease(hSlowEMA);
   if(hRSI     != INVALID_HANDLE) IndicatorRelease(hRSI);
   if(hATR     != INVALID_HANDLE) IndicatorRelease(hATR);
   if(hTrendEMA != INVALID_HANDLE) IndicatorRelease(hTrendEMA);
}

//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
//| CSV export: one row for each closing deal in shared Common\Files |
//+------------------------------------------------------------------+
void InitializeTradeCsv()
{
   int handle = FileOpen(CSV_FILE_NAME, FILE_READ|FILE_WRITE|FILE_CSV|FILE_COMMON, ',');
   if(handle == INVALID_HANDLE)
   {
      Print("CSV INIT FAILED: ", CSV_FILE_NAME, " error=", GetLastError());
      return;
   }
   if(FileSize(handle) == 0)
      FileWrite(handle, "entry_time", "exit_time", "symbol", "magic", "position_id",
                "side", "volume", "entry_price", "exit_price", "profit_usd",
                "swap_usd", "commission_usd", "fee_usd", "net_usd", "close_reason");
   FileFlush(handle);
   FileClose(handle);
   Print("CSV EXPORT READY: Common\\Files\\", CSV_FILE_NAME);
}

//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD || trans.deal == 0)
      return;
   if(!HistoryDealSelect(trans.deal))
      return;

   ulong deal = trans.deal;
   if(HistoryDealGetString(deal, DEAL_SYMBOL) != TradeSymbol ||
      (long)HistoryDealGetInteger(deal, DEAL_MAGIC) != InpMagicNumber)
      return;

   ENUM_DEAL_ENTRY entryType = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(deal, DEAL_ENTRY);
   if(entryType != DEAL_ENTRY_OUT && entryType != DEAL_ENTRY_OUT_BY &&
      entryType != DEAL_ENTRY_INOUT)
      return;

   ulong positionId = (ulong)HistoryDealGetInteger(deal, DEAL_POSITION_ID);
   datetime exitTime = (datetime)HistoryDealGetInteger(deal, DEAL_TIME);
   double exitPrice = HistoryDealGetDouble(deal, DEAL_PRICE);
   double volume = HistoryDealGetDouble(deal, DEAL_VOLUME);
   double profit = HistoryDealGetDouble(deal, DEAL_PROFIT);
   double swap = HistoryDealGetDouble(deal, DEAL_SWAP);
   double commission = HistoryDealGetDouble(deal, DEAL_COMMISSION);
   double fee = HistoryDealGetDouble(deal, DEAL_FEE);
   ENUM_DEAL_REASON reason = (ENUM_DEAL_REASON)HistoryDealGetInteger(deal, DEAL_REASON);

   datetime entryTime = 0;
   double entryPrice = 0.0;
   ENUM_DEAL_TYPE entryDealType = DEAL_TYPE_BUY;
   if(HistorySelectByPosition(positionId))
   {
      for(int i = 0; i < HistoryDealsTotal(); i++)
      {
         ulong d = HistoryDealGetTicket(i);
         if(d == 0) continue;
         if((ENUM_DEAL_ENTRY)HistoryDealGetInteger(d, DEAL_ENTRY) == DEAL_ENTRY_IN)
         {
            entryTime = (datetime)HistoryDealGetInteger(d, DEAL_TIME);
            entryPrice = HistoryDealGetDouble(d, DEAL_PRICE);
            entryDealType = (ENUM_DEAL_TYPE)HistoryDealGetInteger(d, DEAL_TYPE);
            break;
         }
      }
   }

   int handle = FileOpen(CSV_FILE_NAME, FILE_READ|FILE_WRITE|FILE_CSV|FILE_COMMON, ',');
   if(handle == INVALID_HANDLE)
   {
      Print("CSV WRITE FAILED: error=", GetLastError());
      return;
   }
   FileSeek(handle, 0, SEEK_END);
   FileWrite(handle,
             TimeToString(entryTime, TIME_DATE|TIME_SECONDS),
             TimeToString(exitTime, TIME_DATE|TIME_SECONDS),
             TradeSymbol, InpMagicNumber, positionId,
             (entryDealType == DEAL_TYPE_BUY ? "BUY" : "SELL"),
             DoubleToString(volume, 3),
             DoubleToString(entryPrice, (int)SymbolInfoInteger(TradeSymbol, SYMBOL_DIGITS)),
             DoubleToString(exitPrice, (int)SymbolInfoInteger(TradeSymbol, SYMBOL_DIGITS)),
             DoubleToString(profit, 2), DoubleToString(swap, 2),
             DoubleToString(commission, 2), DoubleToString(fee, 2),
             DoubleToString(profit + swap + commission + fee, 2),
             EnumToString(reason));
   FileFlush(handle);
   FileClose(handle);
   Print("CSV TRADE EXPORTED: position=", positionId,
         " net=", DoubleToString(profit + swap + commission + fee, 2));
}

//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//| BUY diagnostic CSV: logs every bullish EMA9/21 cross candidate   |
//| regardless of whether RSI / EMA200 filters allow an entry.       |
//+------------------------------------------------------------------+
void InitializeBuyDiagnosticCsv()
{
   int handle = FileOpen(BUY_DIAG_CSV_FILE, FILE_READ|FILE_WRITE|FILE_CSV|FILE_COMMON, ',');
   if(handle == INVALID_HANDLE)
   {
      Print("BUY DIAG CSV INIT FAILED: ", BUY_DIAG_CSV_FILE, " error=", GetLastError());
      return;
   }
   if(FileSize(handle) == 0)
      FileWrite(handle, "signal_time", "symbol", "signal_open", "signal_high",
                "signal_low", "signal_close", "ema9", "ema21", "rsi14",
                "atr14", "ema200", "ema200_5bars_ago", "ema200_slope",
                "close_minus_ema200", "rsi_pass", "close_above_ema200",
                "ema200_rising", "buy_signal_accepted");
   FileFlush(handle);
   FileClose(handle);
   Print("BUY DIAGNOSTIC CSV READY: Common\\Files\\", BUY_DIAG_CSV_FILE);
}

//+------------------------------------------------------------------+
void WriteBuySignalDiagnostic(double fastValue, double slowValue,
                              double rsiValue, double atrValue,
                              double ema200Now, double ema200Past,
                              double signalClose, bool rsiPass,
                              bool aboveEma200, bool emaRising,
                              bool accepted)
{
   int handle = FileOpen(BUY_DIAG_CSV_FILE, FILE_READ|FILE_WRITE|FILE_CSV|FILE_COMMON, ',');
   if(handle == INVALID_HANDLE)
   {
      Print("BUY DIAG CSV WRITE FAILED: error=", GetLastError());
      return;
   }

   FileSeek(handle, 0, SEEK_END);
   int digits = (int)SymbolInfoInteger(TradeSymbol, SYMBOL_DIGITS);
   FileWrite(handle,
             TimeToString(iTime(TradeSymbol, InpTimeframe, 1), TIME_DATE|TIME_SECONDS),
             TradeSymbol,
             DoubleToString(iOpen(TradeSymbol, InpTimeframe, 1), digits),
             DoubleToString(iHigh(TradeSymbol, InpTimeframe, 1), digits),
             DoubleToString(iLow(TradeSymbol, InpTimeframe, 1), digits),
             DoubleToString(signalClose, digits),
             DoubleToString(fastValue, digits),
             DoubleToString(slowValue, digits),
             DoubleToString(rsiValue, 2),
             DoubleToString(atrValue, digits),
             DoubleToString(ema200Now, digits),
             DoubleToString(ema200Past, digits),
             DoubleToString(ema200Now - ema200Past, digits),
             DoubleToString(signalClose - ema200Now, digits),
             (rsiPass ? 1 : 0),
             (aboveEma200 ? 1 : 0),
             (emaRising ? 1 : 0),
             (accepted ? 1 : 0));
   FileFlush(handle);
   FileClose(handle);
}

//+------------------------------------------------------------------+
void OnTick()
{
   // Runtime guard in addition to the OnInit lock.
   if(_Symbol != ALLOWED_SYMBOL || TradeSymbol != ALLOWED_SYMBOL)
      return;

   if(!TradingEnvironmentAllowed())
      return;

   // Daily loss protection is checked on every tick, not only on new bars.
   double dailyPL = GetTodayClosedPL() + GetOwnFloatingPL();
   if(dailyPL <= -InpDailyLossLimitUSD)
   {
      Print("DAILY LOSS LIMIT reached: ", DoubleToString(dailyPL, 2),
            " USD. Closing EA positions and blocking entries.");
      CloseOwnPositions();
      return;
   }

   if(IsDailyCloseTime())
   {
      CloseOwnPositions();
      return;
   }

   if(!InpEnableTrading)
   {
      if(!warnedTradingDisabled)
      {
         Print("DIAGNOSTIC BLOCK: InpEnableTrading=false. No entries can be sent. Turn it ON in Strategy Tester Inputs.");
         warnedTradingDisabled = true;
      }
      return;
   }

   if(GetTodayEntryCount() >= InpMaxNewTradesPerDay)
      return;

   if(CountOwnPositions() >= InpMaxOpenPositions)
      return;

   if(!IsNewBar())
      return;

   int spread = CurrentSpreadPoints();
   if(spread < 0 || spread > InpMaxSpreadPoints)
   {
      Print("ENTRY BLOCKED: spread=", spread,
            " points; maximum=", InpMaxSpreadPoints);
      return;
   }

   EvaluateAndTrade();
}

//+------------------------------------------------------------------+
bool TradingEnvironmentAllowed()
{
   if(InpDemoOnly && !MQLInfoInteger(MQL_TESTER))
   {
      ENUM_ACCOUNT_TRADE_MODE mode =
         (ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);
      if(mode != ACCOUNT_TRADE_MODE_DEMO)
      {
         static bool warned = false;
         if(!warned)
         {
            Print("TRADING BLOCKED: InpDemoOnly=true but account is not DEMO.");
            warned = true;
         }
         return false;
      }
   }
   return true;
}

//+------------------------------------------------------------------+
bool IsNewBar()
{
   datetime t[1];
   if(CopyTime(TradeSymbol, InpTimeframe, 0, 1, t) != 1)
      return false;
   if(t[0] == lastBarTime)
      return false;
   lastBarTime = t[0];
   return true;
}

//+------------------------------------------------------------------+
int CurrentSpreadPoints()
{
   MqlTick tick;
   if(!SymbolInfoTick(TradeSymbol, tick) || tick.ask <= 0 || tick.bid <= 0)
      return -1;
   double point = SymbolInfoDouble(TradeSymbol, SYMBOL_POINT);
   if(point <= 0) return -1;
   return (int)MathRound((tick.ask - tick.bid) / point);
}

//+------------------------------------------------------------------+
void EvaluateAndTrade()
{
   ENUM_SYMBOL_TRADE_MODE tradeMode =
      (ENUM_SYMBOL_TRADE_MODE)SymbolInfoInteger(TradeSymbol, SYMBOL_TRADE_MODE);
   if(tradeMode == SYMBOL_TRADE_MODE_CLOSEONLY)
   {
      Print("ENTRY BLOCKED: symbol is CLOSE ONLY (trade retcode 10044). ",
            "This is a broker/tester symbol restriction, not an EMA/RSI signal issue.");
      return;
   }
   if(tradeMode == SYMBOL_TRADE_MODE_DISABLED)
   {
      Print("ENTRY BLOCKED: trading is disabled for this symbol.");
      return;
   }

   // Dynamic arrays are required for ArraySetAsSeries in MQL5.
   double fast[], slow[], rsi[], atr[], trend[];
   ArrayResize(fast, 3);
   ArrayResize(slow, 3);
   ArrayResize(rsi, 3);
   ArrayResize(atr, 3);
   ArrayResize(trend, 7);
   ArraySetAsSeries(fast, true);
   ArraySetAsSeries(slow, true);
   ArraySetAsSeries(rsi, true);
   ArraySetAsSeries(atr, true);
   ArraySetAsSeries(trend, true);

   if(CopyBuffer(hFastEMA, 0, 0, 3, fast) < 3 ||
      CopyBuffer(hSlowEMA, 0, 0, 3, slow) < 3 ||
      CopyBuffer(hRSI, 0, 0, 3, rsi) < 3 ||
      CopyBuffer(hATR, 0, 0, 3, atr) < 3 ||
      CopyBuffer(hTrendEMA, 0, 0, 7, trend) < 7)
   {
      Print("SIGNAL SKIPPED: indicator data not ready. Error=", GetLastError());
      return;
   }

   // Use completed candles only: index 1 and 2.
   diagnosticBars++;
   bool crossUp = (fast[2] <= slow[2] && fast[1] > slow[1]);
   bool crossDown = (fast[2] >= slow[2] && fast[1] < slow[1]);
   if(crossUp) diagnosticCrossUp++;
   if(crossDown) diagnosticCrossDown++;
   double signalClose = iClose(TradeSymbol, InpTimeframe, 1);
   // BUY-only trend-strength check: EMA200 on the last completed bar
   // must be higher than EMA200 five completed bars earlier (shift 6).
   bool buyTrendRising = (trend[1] > trend[6]);
   bool buyRsiPass = (rsi[1] >= InpBuyRSIMin && rsi[1] <= InpBuyRSIMax);
   bool buyAboveEma200 = (signalClose > trend[1]);
   // V5 experiment: BUY entries are deliberately disabled.
   // Keep calculating/logging BUY candidates for diagnostics only.
   bool buySignal  = false;

   // Log every bullish EMA9/21 cross, including rejected candidates.
   // Diagnostic only: no entry rule is changed.
   if(crossUp)
      WriteBuySignalDiagnostic(fast[1], slow[1], rsi[1], atr[1],
                               trend[1], trend[6], signalClose,
                               buyRsiPass, buyAboveEma200,
                               buyTrendRising, buySignal);
   // V6 experiment: allow SELL only when EMA200 is falling across the\n   // last five completed M5 bars. All original SELL conditions remain.\n   bool sellTrendFalling = (trend[1] < trend[6]);\n   bool sellSignal = (fast[2] >= slow[2] && fast[1] < slow[1] &&\n                      rsi[1] >= InpSellRSIMin && rsi[1] <= InpSellRSIMax &&\n                      sellTrendFalling);

   if(buySignal) diagnosticBuySignals++;
   if(sellSignal) diagnosticSellSignals++;
   if(diagnosticBars <= 5 || diagnosticBars % 100 == 0 || buySignal || sellSignal)
      Print("DIAG BAR #", diagnosticBars, " EMAfast[2,1]=", DoubleToString(fast[2], 3), "/", DoubleToString(fast[1], 3),
            " EMAslow[2,1]=", DoubleToString(slow[2], 3), "/", DoubleToString(slow[1], 3),
            " RSI=", DoubleToString(rsi[1], 2), " ATR=", DoubleToString(atr[1], 3),
            " crossUp=", crossUp, " crossDown=", crossDown,
            " EMA200[1]=", DoubleToString(trend[1], 3),
            " EMA200[6]=", DoubleToString(trend[6], 3),
            " buyTrendRising=", buyTrendRising,
            " buy=", buySignal, " sell=", sellSignal);

   if(!buySignal && !sellSignal)
      return;

   if(atr[1] <= 0)
   {
      Print("SIGNAL SKIPPED: ATR is invalid.");
      return;
   }

   MqlTick tick;
   if(!SymbolInfoTick(TradeSymbol, tick))
      return;

   ENUM_ORDER_TYPE orderType = buySignal ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   double entry = buySignal ? tick.ask : tick.bid;
   double point = SymbolInfoDouble(TradeSymbol, SYMBOL_POINT);
   int digits = (int)SymbolInfoInteger(TradeSymbol, SYMBOL_DIGITS);
   double stopDistance = atr[1] * InpSL_ATR_Multiplier;

   // Respect broker's minimum stop distance.
   long stopsLevel = SymbolInfoInteger(TradeSymbol, SYMBOL_TRADE_STOPS_LEVEL);
   double minStop = (double)stopsLevel * point;
   if(stopDistance < minStop)
      stopDistance = minStop + 2.0 * point;

   double sl = buySignal ? entry - stopDistance : entry + stopDistance;
   double tp = buySignal ? entry + stopDistance * InpRewardRisk
                         : entry - stopDistance * InpRewardRisk;
   sl = NormalizeDouble(sl, digits);
   tp = NormalizeDouble(tp, digits);

   double lots = CalculateRiskBasedLots(orderType, entry, sl);
   if(lots <= 0)
      return;

   double estimatedLoss = 0.0;
   double calcProfit = 0.0;
   if(!OrderCalcProfit(orderType, TradeSymbol, lots, entry, sl, calcProfit))
   {
      Print("ENTRY BLOCKED: OrderCalcProfit failed. Error=", GetLastError());
      return;
   }
   estimatedLoss = MathAbs(calcProfit);
   if(estimatedLoss > InpRiskPerTradeUSD + 0.01)
   {
      Print("ENTRY BLOCKED: calculated risk ", DoubleToString(estimatedLoss, 2),
            " USD exceeds hard limit ", DoubleToString(InpRiskPerTradeUSD, 2));
      return;
   }

   double margin = 0.0;
   if(!OrderCalcMargin(orderType, TradeSymbol, lots, entry, margin))
   {
      Print("ENTRY BLOCKED: OrderCalcMargin failed. Error=", GetLastError());
      return;
   }
   if(margin > AccountInfoDouble(ACCOUNT_MARGIN_FREE))
   {
      Print("ENTRY BLOCKED: insufficient free margin. Required=",
            DoubleToString(margin, 2), " Free=",
            DoubleToString(AccountInfoDouble(ACCOUNT_MARGIN_FREE), 2));
      return;
   }

   bool sent = false;
   if(buySignal)
      sent = trade.Buy(lots, TradeSymbol, 0.0, sl, tp, "GQAI v5 BUY DISABLED");
   else
      sent = trade.Sell(lots, TradeSymbol, 0.0, sl, tp, "GQAI v6 SELL EMA200 FALLING");

   uint retcode = trade.ResultRetcode();
   if(!sent || (retcode != TRADE_RETCODE_DONE &&
                retcode != TRADE_RETCODE_PLACED &&
                retcode != TRADE_RETCODE_DONE_PARTIAL))
   {
      Print("ORDER FAILED: retcode=", retcode,
            " description=", trade.ResultRetcodeDescription(),
            " comment=", trade.ResultComment(),
            " symbolTradeMode=", (int)SymbolInfoInteger(TradeSymbol, SYMBOL_TRADE_MODE));
      return;
   }

   Print("ORDER ACCEPTED: ", (buySignal ? "BUY" : "SELL"),
         " lots=", DoubleToString(lots, 3),
         " estimatedRiskUSD=", DoubleToString(estimatedLoss, 2),
         " SL=", DoubleToString(sl, digits),
         " TP=", DoubleToString(tp, digits),
         " retcode=", retcode);
}

//+------------------------------------------------------------------+
double CalculateRiskBasedLots(ENUM_ORDER_TYPE type, double entry, double sl)
{
   double oneLotProfit = 0.0;
   if(!OrderCalcProfit(type, TradeSymbol, 1.0, entry, sl, oneLotProfit))
   {
      Print("LOT CALC FAILED: OrderCalcProfit error=", GetLastError());
      return 0.0;
   }

   double oneLotRisk = MathAbs(oneLotProfit);
   if(oneLotRisk <= 0)
   {
      Print("LOT CALC FAILED: one-lot stop risk is zero.");
      return 0.0;
   }

   double rawLots = InpRiskPerTradeUSD / oneLotRisk;
   double brokerMin = SymbolInfoDouble(TradeSymbol, SYMBOL_VOLUME_MIN);
   double brokerMax = SymbolInfoDouble(TradeSymbol, SYMBOL_VOLUME_MAX);
   double step = SymbolInfoDouble(TradeSymbol, SYMBOL_VOLUME_STEP);

   double minLots = MathMax(InpMinLots, brokerMin);
   double maxLots = MathMin(InpMaxLots, brokerMax);
   if(step <= 0 || maxLots < minLots)
   {
      Print("LOT CALC FAILED: invalid broker volume specification.");
      return 0.0;
   }

   double lots = MathMin(rawLots, maxLots);
   // Round DOWN to volume step so risk is never increased by rounding.
   lots = MathFloor((lots + 1e-10) / step) * step;
   lots = NormalizeDouble(lots, 3);

   if(lots < minLots - 1e-9)
   {
      Print("ENTRY SKIPPED: risk cap requires ", DoubleToString(rawLots, 4),
            " lots, below minimum permitted ", DoubleToString(minLots, 3),
            ". No forced 0.03-lot trade will be placed.");
      return 0.0;
   }
   return lots;
}

//+------------------------------------------------------------------+
datetime TodayStart()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   dt.hour = 0; dt.min = 0; dt.sec = 0;
   return StructToTime(dt);
}

//+------------------------------------------------------------------+
double GetTodayClosedPL()
{
   if(!HistorySelect(TodayStart(), TimeCurrent()))
      return 0.0;

   double total = 0.0;
   int deals = HistoryDealsTotal();
   for(int i = 0; i < deals; i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0) continue;
      if(HistoryDealGetString(ticket, DEAL_SYMBOL) != TradeSymbol) continue;
      if((long)HistoryDealGetInteger(ticket, DEAL_MAGIC) != InpMagicNumber) continue;

      total += HistoryDealGetDouble(ticket, DEAL_PROFIT);
      total += HistoryDealGetDouble(ticket, DEAL_SWAP);
      total += HistoryDealGetDouble(ticket, DEAL_COMMISSION);
      total += HistoryDealGetDouble(ticket, DEAL_FEE);
   }
   return total;
}

//+------------------------------------------------------------------+
double GetOwnFloatingPL()
{
   double total = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != TradeSymbol) continue;
      if((long)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
      total += PositionGetDouble(POSITION_PROFIT);
      total += PositionGetDouble(POSITION_SWAP);
   }
   return total;
}

//+------------------------------------------------------------------+
int GetTodayEntryCount()
{
   if(!HistorySelect(TodayStart(), TimeCurrent()))
      return 0;

   int count = 0;
   for(int i = 0; i < HistoryDealsTotal(); i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0) continue;
      if(HistoryDealGetString(ticket, DEAL_SYMBOL) != TradeSymbol) continue;
      if((long)HistoryDealGetInteger(ticket, DEAL_MAGIC) != InpMagicNumber) continue;
      ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY);
      if(entry == DEAL_ENTRY_IN || entry == DEAL_ENTRY_INOUT)
         count++;
   }
   return count;
}

//+------------------------------------------------------------------+
int CountOwnPositions()
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) == TradeSymbol &&
         (long)PositionGetInteger(POSITION_MAGIC) == InpMagicNumber)
         count++;
   }
   return count;
}

//+------------------------------------------------------------------+
void CloseOwnPositions()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != TradeSymbol) continue;
      if((long)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      if(!trade.PositionClose(ticket))
      {
         Print("POSITION CLOSE FAILED: ticket=", ticket,
               " retcode=", trade.ResultRetcode(),
               " description=", trade.ResultRetcodeDescription());
      }
      else
      {
         Print("EA POSITION CLOSED: ticket=", ticket);
      }
   }
}

//+------------------------------------------------------------------+
bool IsDailyCloseTime()
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   if(dt.hour > InpCloseHour) return true;
   if(dt.hour == InpCloseHour && dt.min >= InpCloseMinute) return true;
   return false;
}
//+------------------------------------------------------------------+

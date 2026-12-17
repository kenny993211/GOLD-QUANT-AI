//+------------------------------------------------------------------+
//| GOLD_1000usdbackup_RISK_TEST_v2.mq5                      |
//| XM GOLD# - risk-first rule-based EA                               |
//| Rebuilt from the project handover; review/compile in MetaEditor.   |
//+------------------------------------------------------------------+
#property strict
#property version   "1.11"
#property description "Diagnostic copy of risk test v2: exports EMA crossover context to CSV; trading logic unchanged"

#include <Trade/Trade.mqh>
CTrade trade;

//--- Hard-coded symbol lock: not user-editable in Inputs
const string ALLOWED_SYMBOL = "GOLD.c#";

//--- Trading controls
input bool   InpEnableTrading       = false;   // Must be enabled manually
input bool   InpDemoOnly            = true;
input long   InpMagicNumber          = 20261217;
input double InpRiskPerTradeUSD      = 20.0;
// Daily loss limit intentionally disabled; no daily USD loss cap.
input double InpMinLots              = 0.01;   // Broker minimum; risk cap takes priority
input double InpMaxLots              = 0.04;
input int    InpMaxSpreadPoints      = 33;
input int    InpLossCooldownMinutes  = 90;
input int    InpMaxNewTradesPerDay   = 3;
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
input double InpRewardRisk           = 2.0;
input double InpMinimumRewardRisk    = 1.5;

//--- Indicator handles
int hFastEMA = INVALID_HANDLE;
int hSlowEMA = INVALID_HANDLE;
int hRSI     = INVALID_HANDLE;
int hATR     = INVALID_HANDLE;
datetime lastBarTime = 0;
int diagnosticBars = 0;
int diagnosticCrossUp = 0;
int diagnosticCrossDown = 0;
int diagnosticBuySignals = 0;
int diagnosticSellSignals = 0;
bool warnedTradingDisabled = false;
int diagnosticFileHandle = INVALID_HANDLE;
string diagnosticFileName = "GQAI_BUY_DIAGNOSTIC.csv";

string TradeSymbol;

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

   if(InpRiskPerTradeUSD <= 0 ||
      InpLossCooldownMinutes < 0 || InpMaxNewTradesPerDay <= 0 ||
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

   if(hFastEMA == INVALID_HANDLE || hSlowEMA == INVALID_HANDLE ||
      hRSI == INVALID_HANDLE || hATR == INVALID_HANDLE)
   {
      Print("INIT FAILED: indicator handle creation failed. Error=", GetLastError());
      return INIT_FAILED;
   }

   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(InpDeviationPoints);
   trade.SetTypeFillingBySymbol(TradeSymbol);

   OpenDiagnosticCsv();

   Print("GOLD TRADER DIAGNOSTIC v1 initialized. CSV=", diagnosticFileName,
         " (Common\\Files). Trading logic copied unchanged from v2.");
   Print("GOLD TRADER RISK TEST v2 initialized. AllowedSymbol=", ALLOWED_SYMBOL, " ChartSymbol=", _Symbol,
         " Tester=", (bool)MQLInfoInteger(MQL_TESTER),
         " EnableTrading=", InpEnableTrading,
         " Timeframe=", EnumToString(InpTimeframe),
         " SymbolTradeMode=", (int)SymbolInfoInteger(TradeSymbol, SYMBOL_TRADE_MODE),
         " SpreadLimitPoints=", InpMaxSpreadPoints,
         " RiskUSD=", DoubleToString(InpRiskPerTradeUSD, 2),
         " DailyLossLimit=DISABLED",
         " LossCooldownMinutes=", InpLossCooldownMinutes,
         " MaxEntriesPerDay=", InpMaxNewTradesPerDay);
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(diagnosticFileHandle != INVALID_HANDLE)
   {
      FileFlush(diagnosticFileHandle);
      FileClose(diagnosticFileHandle);
      diagnosticFileHandle = INVALID_HANDLE;
   }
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
}

//+------------------------------------------------------------------+
void OnTick()
{
   // Runtime guard in addition to the OnInit lock.
   if(_Symbol != ALLOWED_SYMBOL || TradeSymbol != ALLOWED_SYMBOL)
      return;

   if(!TradingEnvironmentAllowed())
      return;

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

   int cooldownRemaining = GetLossCooldownRemainingSeconds();
   if(cooldownRemaining > 0)
   {
      static datetime lastCooldownLog = 0;
      datetime now = TimeCurrent();
      if(now - lastCooldownLog >= 300)
      {
         Print("RISK GUARD: previous losing trade; entry cooldown active for ",
               cooldownRemaining, " more seconds.");
         lastCooldownLog = now;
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
   double fast[], slow[], rsi[], atr[];
   ArrayResize(fast, 3);
   ArrayResize(slow, 3);
   ArrayResize(rsi, 3);
   ArrayResize(atr, 3);
   ArraySetAsSeries(fast, true);
   ArraySetAsSeries(slow, true);
   ArraySetAsSeries(rsi, true);
   ArraySetAsSeries(atr, true);

   if(CopyBuffer(hFastEMA, 0, 0, 3, fast) < 3 ||
      CopyBuffer(hSlowEMA, 0, 0, 3, slow) < 3 ||
      CopyBuffer(hRSI, 0, 0, 3, rsi) < 3 ||
      CopyBuffer(hATR, 0, 0, 3, atr) < 3)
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
   bool buySignal  = (fast[2] <= slow[2] && fast[1] > slow[1] &&
                      rsi[1] >= InpBuyRSIMin && rsi[1] <= InpBuyRSIMax);
   bool sellSignal = (fast[2] >= slow[2] && fast[1] < slow[1] &&
                      rsi[1] >= InpSellRSIMin && rsi[1] <= InpSellRSIMax);

   if(buySignal) diagnosticBuySignals++;
   if(sellSignal) diagnosticSellSignals++;
   if(crossUp || crossDown)
      WriteDiagnosticCsvRow(crossUp, crossDown, buySignal, sellSignal,
                            fast[2], fast[1], slow[2], slow[1], rsi[1], atr[1]);
   if(diagnosticBars <= 5 || diagnosticBars % 100 == 0 || buySignal || sellSignal)
      Print("DIAG BAR #", diagnosticBars, " EMAfast[2,1]=", DoubleToString(fast[2], 3), "/", DoubleToString(fast[1], 3),
            " EMAslow[2,1]=", DoubleToString(slow[2], 3), "/", DoubleToString(slow[1], 3),
            " RSI=", DoubleToString(rsi[1], 2), " ATR=", DoubleToString(atr[1], 3),
            " crossUp=", crossUp, " crossDown=", crossDown,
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
      sent = trade.Buy(lots, TradeSymbol, 0.0, sl, tp, "GQAI v0.5 GOLD BUY");
   else
      sent = trade.Sell(lots, TradeSymbol, 0.0, sl, tp, "GQAI v0.5 GOLD SELL");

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
// Legacy diagnostic helper; not used by entry controls.
int GetTodayConsecutiveLosses()
{
   if(!HistorySelect(TodayStart(), TimeCurrent()))
      return 0;

   int losses = 0;
   for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0) continue;
      if(HistoryDealGetString(ticket, DEAL_SYMBOL) != TradeSymbol) continue;
      if((long)HistoryDealGetInteger(ticket, DEAL_MAGIC) != InpMagicNumber) continue;

      ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY && entry != DEAL_ENTRY_INOUT)
         continue;

      double net = HistoryDealGetDouble(ticket, DEAL_PROFIT)
                 + HistoryDealGetDouble(ticket, DEAL_SWAP)
                 + HistoryDealGetDouble(ticket, DEAL_COMMISSION)
                 + HistoryDealGetDouble(ticket, DEAL_FEE);
      if(net < -0.000001)
         losses++;
      else if(net > 0.000001)
         break;
      else
         continue;
   }
   return losses;
}

//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
// Returns remaining cooldown after the most recent completed trade.
// A losing exit starts the cooldown; a later non-losing exit clears it.
int GetLossCooldownRemainingSeconds()
{
   if(InpLossCooldownMinutes <= 0)
      return 0;

   // Search recent history so a loss just before midnight still applies.
   datetime fromTime = TimeCurrent() - 30 * 86400;
   if(!HistorySelect(fromTime, TimeCurrent()))
      return 0;

   datetime latestExitTime = 0;
   double latestExitNet = 0.0;

   for(int i = 0; i < HistoryDealsTotal(); i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0) continue;
      if(HistoryDealGetString(ticket, DEAL_SYMBOL) != TradeSymbol) continue;
      if((long)HistoryDealGetInteger(ticket, DEAL_MAGIC) != InpMagicNumber) continue;

      ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY && entry != DEAL_ENTRY_INOUT)
         continue;

      datetime dealTime = (datetime)HistoryDealGetInteger(ticket, DEAL_TIME);
      if(dealTime < latestExitTime) continue;

      latestExitTime = dealTime;
      latestExitNet = HistoryDealGetDouble(ticket, DEAL_PROFIT)
                    + HistoryDealGetDouble(ticket, DEAL_SWAP)
                    + HistoryDealGetDouble(ticket, DEAL_COMMISSION)
                    + HistoryDealGetDouble(ticket, DEAL_FEE);
   }

   if(latestExitTime <= 0 || latestExitNet >= -0.000001)
      return 0;

   int cooldownSeconds = InpLossCooldownMinutes * 60;
   int elapsed = (int)(TimeCurrent() - latestExitTime);
   int remaining = cooldownSeconds - elapsed;
   return (remaining > 0 ? remaining : 0);
}


//+------------------------------------------------------------------+
//| CSV diagnostics: one row per EMA crossover, even if RSI rejects. |
//| File is written to the MT5 shared Common\\Files directory.       |
//+------------------------------------------------------------------+
void OpenDiagnosticCsv()
{
   int h = FileOpen(diagnosticFileName, FILE_WRITE|FILE_CSV|FILE_COMMON, ',');
   if(h == INVALID_HANDLE)
   {
      Print("CSV ERROR: cannot create ", diagnosticFileName,
            ". Error=", GetLastError());
      return;
   }
   FileWrite(h, "SignalBarTime", "Direction", "BuyAccepted", "SellAccepted",
             "Close1", "Close2", "FastEMA2", "FastEMA1",
             "SlowEMA2", "SlowEMA1", "RSI14", "ATR14", "SpreadPoints");
   FileClose(h);

   diagnosticFileHandle = FileOpen(diagnosticFileName,
                                   FILE_READ|FILE_WRITE|FILE_CSV|FILE_COMMON|FILE_SHARE_READ,
                                   ',');
   if(diagnosticFileHandle == INVALID_HANDLE)
   {
      Print("CSV ERROR: cannot reopen ", diagnosticFileName,
            ". Error=", GetLastError());
      return;
   }
   FileSeek(diagnosticFileHandle, 0, SEEK_END);
}

void WriteDiagnosticCsvRow(bool crossUp, bool crossDown,
                            bool buyAccepted, bool sellAccepted,
                            double fast2, double fast1,
                            double slow2, double slow1,
                            double rsiValue, double atrValue)
{
   if(diagnosticFileHandle == INVALID_HANDLE)
      return;

   datetime signalTime = iTime(TradeSymbol, InpTimeframe, 1);
   double close1 = iClose(TradeSymbol, InpTimeframe, 1);
   double close2 = iClose(TradeSymbol, InpTimeframe, 2);
   string direction = crossUp ? "BUY_CROSS" : "SELL_CROSS";
   int spread = CurrentSpreadPoints();

   FileWrite(diagnosticFileHandle,
             TimeToString(signalTime, TIME_DATE|TIME_MINUTES),
             direction,
             (buyAccepted ? 1 : 0),
             (sellAccepted ? 1 : 0),
             DoubleToString(close1, (int)SymbolInfoInteger(TradeSymbol, SYMBOL_DIGITS)),
             DoubleToString(close2, (int)SymbolInfoInteger(TradeSymbol, SYMBOL_DIGITS)),
             DoubleToString(fast2, 5),
             DoubleToString(fast1, 5),
             DoubleToString(slow2, 5),
             DoubleToString(slow1, 5),
             DoubleToString(rsiValue, 2),
             DoubleToString(atrValue, 5),
             spread);
   FileFlush(diagnosticFileHandle);
}

//+------------------------------------------------------------------+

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
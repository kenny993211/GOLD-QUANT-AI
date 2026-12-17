//+------------------------------------------------------------------+
//| GOLD_QUANT_AI_V2_TRADER_v0.9_GOLD_ONLY_DAILY_DD.mq5                      |
//| XM GOLD# - risk-first rule-based EA                               |
//| Rebuilt from the project handover; review/compile in MetaEditor.   |
//+------------------------------------------------------------------+
#property strict
#property version   "0.90"
#property description "GOLD QUANT AI V2.0 - V0.9 daily equity drawdown pause/resume; GOLD.c# only"

#include <Trade/Trade.mqh>
CTrade trade;

//--- Hard-coded symbol lock: not user-editable in Inputs
const string ALLOWED_SYMBOL = "GOLD.c#";

//--- Trading controls
input bool   InpEnableTrading       = false;   // Must be enabled manually
input bool   InpDemoOnly            = true;
input long   InpMagicNumber          = 20261217;
input double InpRiskPerTradeUSD      = 20.0;
input double InpDailyLossLimitUSD    = 40.0;
input double InpMinLots              = 0.01;   // Broker minimum; risk cap takes priority
input double InpMaxLots              = 0.04;
input int    InpMaxSpreadPoints      = 33;
input int    InpMaxNewTradesPerDay   = 20;
input int    InpMaxOpenPositions     = 1;
input int    InpMaxConsecutiveLosses  = 3;     // Pause entries after this many losing exit deals today
input double InpMaxEquityDrawdownPct  = 20.0;  // Drawdown from initial equity at EA start (%)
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
long diagnosticTicks = 0;
int diagnosticBlockMask = 0;
int diagnosticBlockDay = -1;
bool warnedTradingDisabled = false;
double initialEquity = 0.0; // Current server-day opening equity baseline
int equityProtectionDayKey = -1;
bool equityProtectionTriggered = false;
bool warnedConsecutiveLosses = false;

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

   if(hFastEMA == INVALID_HANDLE || hSlowEMA == INVALID_HANDLE ||
      hRSI == INVALID_HANDLE || hATR == INVALID_HANDLE)
   {
      Print("INIT FAILED: indicator handle creation failed. Error=", GetLastError());
      return INIT_FAILED;
   }

   initialEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   MqlDateTime initDay;
   TimeToStruct(TimeCurrent(), initDay);
   equityProtectionDayKey = initDay.year * 1000 + initDay.day_of_year;
   equityProtectionTriggered = false;
   warnedConsecutiveLosses = false;

   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(InpDeviationPoints);
   trade.SetTypeFillingBySymbol(TradeSymbol);

   Print("GOLD TRADER v0.9 GOLD-ONLY initialized. AllowedSymbol=", ALLOWED_SYMBOL, " ChartSymbol=", _Symbol,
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
   Print("DIAGNOSTIC SUMMARY: ticks=", diagnosticTicks,
          " bars=", diagnosticBars,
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

   diagnosticTicks++;
   if(!TradingEnvironmentAllowed())
   {
      LogDailyBlockOnce(0, "Trading environment not allowed.");
      return;
   }

   // Daily circuit breaker: pause for the rest of the server day, then start a fresh
   // daily baseline at the next server-day rollover. This allows the EA to resume
   // without resetting the baseline on every tick or while still on the same day.
   double currentEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   MqlDateTime equityDay;
   TimeToStruct(TimeCurrent(), equityDay);
   int currentDayKey = equityDay.year * 1000 + equityDay.day_of_year;
   if(currentDayKey != equityProtectionDayKey)
   {
      equityProtectionDayKey = currentDayKey;
      initialEquity = currentEquity;
      equityProtectionTriggered = false;
      Print("EQUITY DAILY RESET: new server day; new daily equity baseline=",
            DoubleToString(initialEquity, 2),
            ". Equity protection is re-armed for this day.");
   }
   // Intraday floating profits do not raise the daily reference point, so profit retracements alone cannot trigger protection.
   if(!equityProtectionTriggered && InpMaxEquityDrawdownPct > 0.0 && initialEquity > 0.0)
   {
      double equityDD = (initialEquity - currentEquity) / initialEquity * 100.0;
      if(equityDD >= InpMaxEquityDrawdownPct)
      {
         equityProtectionTriggered = true;
         Print("EQUITY DRAWDOWN LIMIT reached: dd=", DoubleToString(equityDD, 2),
               "% initialEquity=", DoubleToString(initialEquity, 2),
               " currentEquity=", DoubleToString(currentEquity, 2),
               " balance=", DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2),
               " floatingEA=", DoubleToString(GetOwnFloatingPL(), 2),
               " dailyClosedEA=", DoubleToString(GetTodayClosedPL(), 2),
               ". Closing EA positions and pausing entries until the next server day.");
      }
   }
   if(equityProtectionTriggered)
   {
      LogDailyBlockOnce(1, "Daily equity protection is active; entries paused until next server day.");
      CloseOwnPositions();
      return;
   }

   // Daily loss protection is checked on every tick, not only on new bars.
   double dailyPL = GetTodayClosedPL() + GetOwnFloatingPL();
   if(dailyPL <= -InpDailyLossLimitUSD)
   {
      Print("DAILY LOSS LIMIT reached: dailyPL=", DoubleToString(dailyPL, 2),
            " closedEA=", DoubleToString(GetTodayClosedPL(), 2),
            " floatingEA=", DoubleToString(GetOwnFloatingPL(), 2),
            " limit=-", DoubleToString(InpDailyLossLimitUSD, 2),
            ". Closing EA positions and blocking entries.");
      LogDailyBlockOnce(2, "Daily loss limit blocks new entries.");
      CloseOwnPositions();
      return;
   }

   if(IsDailyCloseTime())
   {
      LogDailyBlockOnce(3, "Daily close-time window is active.");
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
      LogDailyBlockOnce(4, "InpEnableTrading=false.");
      return;
   }

   if(InpMaxConsecutiveLosses > 0 && GetTodayConsecutiveLosses() >= InpMaxConsecutiveLosses)
   {
      LogDailyBlockOnce(5, "Consecutive-loss limit reached: " + IntegerToString(GetTodayConsecutiveLosses()));
      if(!warnedConsecutiveLosses)
      {
         Print("CONSECUTIVE LOSS LIMIT reached: ", GetTodayConsecutiveLosses(),
               " losing exit deals today. New entries paused until next server day.");
         warnedConsecutiveLosses = true;
      }
      return;
   }

   if(GetTodayEntryCount() >= InpMaxNewTradesPerDay)
   {
      LogDailyBlockOnce(6, "Maximum new trades per day reached: " + IntegerToString(GetTodayEntryCount()));
      return;
   }

   if(CountOwnPositions() >= InpMaxOpenPositions)
   {
      LogDailyBlockOnce(7, "Maximum open positions reached: " + IntegerToString(CountOwnPositions()));
      return;
   }

   if(!IsNewBar())
      return;

   int spread = CurrentSpreadPoints();
   if(spread < 0 || spread > InpMaxSpreadPoints)
   {
      LogDailyBlockOnce(8, "Spread blocked: " + IntegerToString(spread) + " points; max=" + IntegerToString(InpMaxSpreadPoints));
      return;
   }

   EvaluateAndTrade();
}

//+------------------------------------------------------------------+
// Print each blocker only once per server day and blocker code.
void LogDailyBlockOnce(const int code, const string message)
{
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   int dayKey = dt.year * 1000 + dt.day_of_year;
   if(dayKey != diagnosticBlockDay)
   {
      diagnosticBlockDay = dayKey;
      diagnosticBlockMask = 0;
   }
   int bit = 1 << code;
   if((diagnosticBlockMask & bit) != 0)
      return;
   diagnosticBlockMask |= bit;
   Print("DAILY BLOCK DIAG [", dt.year, "-", dt.mon, "-", dt.day,
         "] code=", code, " ", message,
         " | balance=", DoubleToString(AccountInfoDouble(ACCOUNT_BALANCE), 2),
         " equity=", DoubleToString(AccountInfoDouble(ACCOUNT_EQUITY), 2),
         " EAfloat=", DoubleToString(GetOwnFloatingPL(), 2),
         " closedToday=", DoubleToString(GetTodayClosedPL(), 2));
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
      sent = trade.Buy(lots, TradeSymbol, 0.0, sl, tp, "GQAI v0.9 GOLD BUY");
   else
      sent = trade.Sell(lots, TradeSymbol, 0.0, sl, tp, "GQAI v0.9 GOLD SELL");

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
int GetTodayConsecutiveLosses()
{
   if(!HistorySelect(TodayStart(), TimeCurrent()))
      return 0;

   int consecutive = 0;
   for(int i = HistoryDealsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0) continue;
      if(HistoryDealGetString(ticket, DEAL_SYMBOL) != TradeSymbol) continue;
      if((long)HistoryDealGetInteger(ticket, DEAL_MAGIC) != InpMagicNumber) continue;

      ENUM_DEAL_ENTRY entry = (ENUM_DEAL_ENTRY)HistoryDealGetInteger(ticket, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY && entry != DEAL_ENTRY_INOUT)
         continue;

      double result = HistoryDealGetDouble(ticket, DEAL_PROFIT)
                    + HistoryDealGetDouble(ticket, DEAL_SWAP)
                    + HistoryDealGetDouble(ticket, DEAL_COMMISSION)
                    + HistoryDealGetDouble(ticket, DEAL_FEE);
      if(result < -0.000001)
         consecutive++;
      else
         break;
   }
   return consecutive;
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
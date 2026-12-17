//+------------------------------------------------------------------+
//| GOLD_SCALPER_V1_1.mq5                                            |
//| Multi-timeframe support reaction / breakdown-retest prototype    |
//| Separate experimental EA. Does NOT modify the BUY baseline.      |
//+------------------------------------------------------------------+
#property strict
#property version   "1.10"
#property description "D1 support hold BUY + support breakdown/retest SELL; M1 execution; USD risk controls"

#include <Trade/Trade.mqh>
CTrade trade;

//--- Symbol lock follows the existing project baseline
const string ALLOWED_SYMBOL = "GOLD.c#";

//--- Safety / execution
input bool   InpEnableTrading       = false;   // OFF by default
input bool   InpDemoOnly            = true;
input long   InpMagicNumber         = 20261218;
input double InpRiskPerTradeUSD     = 15.0;
input double InpDailyLossLimitUSD   = 40.0;
input double InpMinLots             = 0.01;
input double InpMaxLots             = 0.04;
input int    InpMaxSpreadPoints     = 33;
input int    InpMaxTradesPerDay     = 10;
input int    InpMaxOpenPositions    = 1;
input int    InpDeviationPoints     = 30;

//--- D1 support discovery
input int    InpLookbackDays        = 90;
input double InpSupportBandUSD      = 3.50;  // fixed +/- USD around D1 level
input int    InpPivotSideBars       = 2;
input int    InpMinRetests           = 2;
input int    InpRetestSeparationBars = 3;

//--- M1 reaction / stop
input int    InpATRPeriod           = 14;
input double InpStopATRBuffer       = 0.25;
input double InpMaxStopATR          = 3.0;
input int    InpSellFailureCount    = 2;     // test 2 or 3
input double InpRetestNearUSD       = 3.50;

//--- Profit protection ladder (USD floating profit)
input double InpTrailStartUSD       = 20.0;
input double InpTrailKeepBackUSD    = 10.0;
input double InpTrailStepUSD        = 10.0;

//--- Runtime state
int hATR = INVALID_HANDLE;
datetime lastM1Bar = 0;
double activeSupport = 0.0;
double brokenSupport = 0.0;
bool supportBroken = false;
int sellFailureBars = 0;
datetime lastSellFailureBar = 0;
string CSV_FILE = "GOLD_SCALPER_V1_1.csv";

//+------------------------------------------------------------------+
int OnInit()
{
   if(_Symbol != ALLOWED_SYMBOL)
   {
      Print("INIT FAILED: this EA is locked to ", ALLOWED_SYMBOL,
            "; chart/tester symbol is ", _Symbol);
      return INIT_FAILED;
   }
   if(InpLookbackDays < 20 || InpSupportBandUSD <= 0 ||
      InpRiskPerTradeUSD <= 0 || InpDailyLossLimitUSD <= 0 ||
      InpMinLots <= 0 || InpMaxLots < InpMinLots ||
      InpMinRetests < 2 || InpSellFailureCount < 2 ||
      InpSellFailureCount > 3)
      return INIT_PARAMETERS_INCORRECT;

   if(!SymbolSelect(ALLOWED_SYMBOL, true))
      return INIT_FAILED;

   hATR = iATR(ALLOWED_SYMBOL, PERIOD_M1, InpATRPeriod);
   if(hATR == INVALID_HANDLE)
      return INIT_FAILED;

   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(InpDeviationPoints);
   trade.SetTypeFillingBySymbol(ALLOWED_SYMBOL);
   InitCsv();

   Print("GOLD_SCALPER_V1_1 initialized. Trading=", InpEnableTrading,
         " DemoOnly=", InpDemoOnly, " Symbol=", ALLOWED_SYMBOL,
         " D1 lookback=", InpLookbackDays,
         " support band=+/-", DoubleToString(InpSupportBandUSD,2));
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   if(hATR != INVALID_HANDLE) IndicatorRelease(hATR);
   Print("GOLD_SCALPER_V1_1 stopped. reason=", reason);
}

//+------------------------------------------------------------------+
void OnTick()
{
   if(_Symbol != ALLOWED_SYMBOL) return;
   ManageOpenPosition();

   if(!EnvironmentAllowed()) return;
   double dayPL = TodayClosedPL() + OwnFloatingPL();
   if(dayPL <= -InpDailyLossLimitUSD)
   {
      CloseOwnPositions();
      return;
   }
   if(!InpEnableTrading) return;
   if(TodayEntryCount() >= InpMaxTradesPerDay) return;
   if(CountOwnPositions() >= InpMaxOpenPositions) return;

   int spread = SpreadPoints();
   if(spread < 0 || spread > InpMaxSpreadPoints) return;

   // Update the D1 level using completed daily bars only.
   double level = FindConfirmedD1Support();
   if(level > 0.0) activeSupport = level;
   if(activeSupport <= 0.0) return;

   MqlTick tick;
   if(!SymbolInfoTick(ALLOWED_SYMBOL, tick)) return;

   double lower = activeSupport - InpSupportBandUSD;
   double upper = activeSupport + InpSupportBandUSD;

   // Once price decisively breaks the lower edge, switch to breakdown mode.
   if(!supportBroken && tick.bid < lower)
   {
      supportBroken = true;
      brokenSupport = activeSupport;
      sellFailureBars = 0;
      lastSellFailureBar = 0;
      Print("SUPPORT BREAK: level=", DoubleToString(brokenSupport,2),
            " bid=", DoubleToString(tick.bid,2));
   }

   if(supportBroken)
   {
      // If price reclaims the whole support zone, invalidate this breakdown setup.
      if(tick.bid > upper)
      {
         Print("BREAKDOWN INVALIDATED: price reclaimed support zone.");
         supportBroken = false;
         brokenSupport = 0.0;
         sellFailureBars = 0;
         return;
      }
      TrySellRetest(tick);
      return;
   }

   TryBuySupportReaction(tick, lower, upper);
}

//+------------------------------------------------------------------+
// Find a confirmed D1 swing low with at least two later, separated
// retests that traded near the level and closed back above it.
// All inspected bars are completed D1 bars (shift >= 1).
double FindConfirmedD1Support()
{
   int bars = Bars(ALLOWED_SYMBOL, PERIOD_D1);
   int maxShift = MathMin(InpLookbackDays, bars - InpPivotSideBars - 2);
   if(maxShift <= InpPivotSideBars + 3) return 0.0;

   double best = 0.0;
   double current = SymbolInfoDouble(ALLOWED_SYMBOL, SYMBOL_BID);
   double bestDistance = DBL_MAX;

   for(int s = InpPivotSideBars + 2; s <= maxShift; s++)
   {
      double candidate = iLow(ALLOWED_SYMBOL, PERIOD_D1, s);
      if(candidate <= 0) continue;

      bool pivot = true;
      for(int k = 1; k <= InpPivotSideBars; k++)
      {
         if(iLow(ALLOWED_SYMBOL, PERIOD_D1, s-k) < candidate) pivot = false;
         if(iLow(ALLOWED_SYMBOL, PERIOD_D1, s+k) <= candidate) pivot = false;
      }
      if(!pivot) continue;

      int retests = 0;
      int lastTouchShift = 100000;
      for(int r = s-1; r >= 1; r--)
      {
         double lo = iLow(ALLOWED_SYMBOL, PERIOD_D1, r);
         double cl = iClose(ALLOWED_SYMBOL, PERIOD_D1, r);
         if(MathAbs(lo - candidate) <= InpSupportBandUSD &&
            cl >= candidate + InpSupportBandUSD &&
            (lastTouchShift == 100000 || lastTouchShift-r >= InpRetestSeparationBars))
         {
            retests++;
            lastTouchShift = r;
         }
      }
      if(retests < InpMinRetests) continue;

      double distance = MathAbs(current - candidate);
      if(distance < bestDistance)
      {
         bestDistance = distance;
         best = candidate;
      }
   }
   return best;
}

//+------------------------------------------------------------------+
// BUY early at a live M1 support reaction. This uses the forming bar
// intentionally; backtest with real ticks to evaluate intrabar logic.
void TryBuySupportReaction(const MqlTick &tick, double lower, double upper)
{
   if(tick.bid < lower || tick.bid > upper) return;

   double atr = CurrentATR();
   if(atr <= 0) return;

   double barLow = iLow(ALLOWED_SYMBOL, PERIOD_M1, 0);
   double barOpen = iOpen(ALLOWED_SYMBOL, PERIOD_M1, 0);
   if(barLow <= 0 || barOpen <= 0) return;

   // A: fast sweep / lower-wick reaction. B: slower test with price
   // holding above the current bar low and not extending lower.
   double lowerWick = MathMin(barOpen, tick.bid) - barLow;
   bool wickReaction = (lowerWick >= atr * 0.25 &&
                        tick.bid > barLow + atr * 0.10);
   bool slowHold = (tick.bid >= barLow + atr * 0.15 &&
                    tick.bid >= activeSupport - InpSupportBandUSD);

   if(!wickReaction && !slowHold) return;

   double sl = barLow - atr * InpStopATRBuffer;
   double stopDistance = tick.ask - sl;
   if(stopDistance <= 0 || stopDistance > atr * InpMaxStopATR) return;

   SendEntry(ORDER_TYPE_BUY, tick.ask, sl, "SCALPER_V1.1_SUPPORT_BUY");
}

//+------------------------------------------------------------------+
// SELL after support breakdown: wait for a retest of the old support,
// then require 2-3 completed M1 bars failing to make a higher high
// than the immediately preceding M1 bar before shorting.
void TrySellRetest(const MqlTick &tick)
{
   if(brokenSupport <= 0) return;
   if(tick.bid < brokenSupport - InpRetestNearUSD ||
      tick.bid > brokenSupport + InpRetestNearUSD) return;

   datetime barTime = iTime(ALLOWED_SYMBOL, PERIOD_M1, 0);
   if(barTime == 0 || barTime == lastSellFailureBar) return;

   double thisHigh = iHigh(ALLOWED_SYMBOL, PERIOD_M1, 1);
   double previousHigh = iHigh(ALLOWED_SYMBOL, PERIOD_M1, 2);
   double thisClose = iClose(ALLOWED_SYMBOL, PERIOD_M1, 1);
   if(thisHigh <= 0 || previousHigh <= 0) return;

   // A completed candle that fails to exceed the previous candle high
   // and closes weakly is counted as one failed push.
   if(thisHigh <= previousHigh && thisClose < previousHigh)
      sellFailureBars++;
   else
      sellFailureBars = 0;

   lastSellFailureBar = barTime;
   if(sellFailureBars < InpSellFailureCount) return;

   double atr = CurrentATR();
   if(atr <= 0) return;
   double recentHigh = MathMax(iHigh(ALLOWED_SYMBOL, PERIOD_M1, 1),
                               iHigh(ALLOWED_SYMBOL, PERIOD_M1, 2));
   double sl = recentHigh + atr * InpStopATRBuffer;
   double stopDistance = sl - tick.bid;
   if(stopDistance <= 0 || stopDistance > atr * InpMaxStopATR) return;

   SendEntry(ORDER_TYPE_SELL, tick.bid, sl, "SCALPER_V1.1_BREAK_RETEST_SELL");
}

//+------------------------------------------------------------------+
double CurrentATR()
{
   double a[1];
   if(CopyBuffer(hATR, 0, 0, 1, a) != 1) return 0.0;
   return a[0];
}

//+------------------------------------------------------------------+
void SendEntry(ENUM_ORDER_TYPE type, double entry, double sl, string comment)
{
   int digits = (int)SymbolInfoInteger(ALLOWED_SYMBOL, SYMBOL_DIGITS);
   double point = SymbolInfoDouble(ALLOWED_SYMBOL, SYMBOL_POINT);
   long stops = SymbolInfoInteger(ALLOWED_SYMBOL, SYMBOL_TRADE_STOPS_LEVEL);
   double minStop = stops * point;
   if(MathAbs(entry-sl) < minStop + 2*point)
      sl = (type == ORDER_TYPE_BUY ? entry-minStop-2*point : entry+minStop+2*point);
   sl = NormalizeDouble(sl, digits);

   double lots = LotsForRisk(type, entry, sl);
   if(lots <= 0) return;

   double risk = 0.0;
   if(!OrderCalcProfit(type, ALLOWED_SYMBOL, lots, entry, sl, risk)) return;
   if(MathAbs(risk) > InpRiskPerTradeUSD + 0.01) return;

   bool ok = (type == ORDER_TYPE_BUY)
      ? trade.Buy(lots, ALLOWED_SYMBOL, 0.0, sl, 0.0, comment)
      : trade.Sell(lots, ALLOWED_SYMBOL, 0.0, sl, 0.0, comment);

   if(ok && (trade.ResultRetcode() == TRADE_RETCODE_DONE ||
             trade.ResultRetcode() == TRADE_RETCODE_PLACED ||
             trade.ResultRetcode() == TRADE_RETCODE_DONE_PARTIAL))
   {
      Print("ENTRY ", EnumToString(type), " lots=", lots,
            " SL=", DoubleToString(sl,digits),
            " riskUSD=", DoubleToString(MathAbs(risk),2),
            " comment=", comment);
      ResetSignalStateAfterEntry();
   }
   else
      Print("ENTRY FAILED retcode=", trade.ResultRetcode(),
            " ", trade.ResultRetcodeDescription());
}

//+------------------------------------------------------------------+
double LotsForRisk(ENUM_ORDER_TYPE type, double entry, double sl)
{
   double oneLot = 0.0;
   if(!OrderCalcProfit(type, ALLOWED_SYMBOL, 1.0, entry, sl, oneLot)) return 0.0;
   double oneLotRisk = MathAbs(oneLot);
   if(oneLotRisk <= 0) return 0.0;

   double raw = InpRiskPerTradeUSD / oneLotRisk;
   double brokerMin = SymbolInfoDouble(ALLOWED_SYMBOL, SYMBOL_VOLUME_MIN);
   double brokerMax = SymbolInfoDouble(ALLOWED_SYMBOL, SYMBOL_VOLUME_MAX);
   double step = SymbolInfoDouble(ALLOWED_SYMBOL, SYMBOL_VOLUME_STEP);
   double minLots = MathMax(InpMinLots, brokerMin);
   double maxLots = MathMin(InpMaxLots, brokerMax);
   if(step <= 0 || maxLots < minLots) return 0.0;

   double lots = MathMin(raw, maxLots);
   lots = MathFloor((lots+1e-10)/step)*step;
   lots = NormalizeDouble(lots, 3);
   if(lots < minLots-1e-9) return 0.0;
   return lots;
}

//+------------------------------------------------------------------+
// User's USD profit ladder: +20 locks +10; +30 locks +20;
// every additional +10 raises the locked amount by another +10.
void ManageOpenPosition()
{
   for(int i=PositionsTotal()-1; i>=0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != ALLOWED_SYMBOL ||
         (long)PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;

      double profit = PositionGetDouble(POSITION_PROFIT) +
                      PositionGetDouble(POSITION_SWAP);
      if(profit < InpTrailStartUSD) continue;

      double lockedUSD = profit - InpTrailKeepBackUSD;
      lockedUSD = MathFloor(lockedUSD/InpTrailStepUSD)*InpTrailStepUSD;
      if(lockedUSD < InpTrailStartUSD-InpTrailKeepBackUSD) continue;

      ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      double volume = PositionGetDouble(POSITION_VOLUME);
      double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      double oldSL = PositionGetDouble(POSITION_SL);
      double tp = PositionGetDouble(POSITION_TP);

      // Convert desired locked USD into a price via OrderCalcProfit
      // binary search, respecting this symbol's contract specification.
      double lo, hi;
      if(ptype == POSITION_TYPE_BUY)
      {
         lo = openPrice;
         hi = SymbolInfoDouble(ALLOWED_SYMBOL, SYMBOL_BID);
      }
      else
      {
         lo = SymbolInfoDouble(ALLOWED_SYMBOL, SYMBOL_ASK);
         hi = openPrice;
      }
      if(hi <= lo) continue;

      double targetSL = openPrice;
      for(int n=0; n<40; n++)
      {
         double mid = (lo+hi)/2.0;
         double p=0.0;
         ENUM_ORDER_TYPE ot = (ptype == POSITION_TYPE_BUY ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);
         if(!OrderCalcProfit(ot, ALLOWED_SYMBOL, volume, openPrice, mid, p)) break;
         if(ptype == POSITION_TYPE_BUY)
         {
            if(p < lockedUSD) lo=mid; else hi=mid;
         }
         else
         {
            if(p < lockedUSD) hi=mid; else lo=mid;
         }
         targetSL = (lo+hi)/2.0;
      }

      int digits=(int)SymbolInfoInteger(ALLOWED_SYMBOL,SYMBOL_DIGITS);
      targetSL=NormalizeDouble(targetSL,digits);
      bool improves = (ptype == POSITION_TYPE_BUY)
         ? (oldSL == 0.0 || targetSL > oldSL)
         : (oldSL == 0.0 || targetSL < oldSL);
      if(improves && trade.PositionModify(ticket,targetSL,tp))
         Print("USD TRAIL updated ticket=",ticket,
               " floating=",DoubleToString(profit,2),
               " locked target=",DoubleToString(lockedUSD,2),
               " SL=",DoubleToString(targetSL,digits));
   }
}

//+------------------------------------------------------------------+
void ResetSignalStateAfterEntry()
{
   // Prevent repeated entries at the same broken support / touch.
   if(supportBroken)
   {
      supportBroken=false;
      brokenSupport=0.0;
      sellFailureBars=0;
   }
}

//+------------------------------------------------------------------+
bool EnvironmentAllowed()
{
   if(InpDemoOnly && !MQLInfoInteger(MQL_TESTER))
   {
      ENUM_ACCOUNT_TRADE_MODE mode=(ENUM_ACCOUNT_TRADE_MODE)AccountInfoInteger(ACCOUNT_TRADE_MODE);
      if(mode != ACCOUNT_TRADE_MODE_DEMO) return false;
   }
   return true;
}

//+------------------------------------------------------------------+
int SpreadPoints()
{
   MqlTick t;
   if(!SymbolInfoTick(ALLOWED_SYMBOL,t)) return -1;
   double p=SymbolInfoDouble(ALLOWED_SYMBOL,SYMBOL_POINT);
   if(p<=0) return -1;
   return (int)MathRound((t.ask-t.bid)/p);
}

//+------------------------------------------------------------------+
datetime DayStart()
{
   MqlDateTime d; TimeToStruct(TimeCurrent(),d);
   d.hour=0; d.min=0; d.sec=0;
   return StructToTime(d);
}

//+------------------------------------------------------------------+
double TodayClosedPL()
{
   if(!HistorySelect(DayStart(),TimeCurrent())) return 0.0;
   double total=0.0;
   for(int i=0;i<HistoryDealsTotal();i++)
   {
      ulong d=HistoryDealGetTicket(i);
      if(d==0 || HistoryDealGetString(d,DEAL_SYMBOL)!=ALLOWED_SYMBOL ||
         (long)HistoryDealGetInteger(d,DEAL_MAGIC)!=InpMagicNumber) continue;
      total += HistoryDealGetDouble(d,DEAL_PROFIT)+HistoryDealGetDouble(d,DEAL_SWAP)+
               HistoryDealGetDouble(d,DEAL_COMMISSION)+HistoryDealGetDouble(d,DEAL_FEE);
   }
   return total;
}

//+------------------------------------------------------------------+
double OwnFloatingPL()
{
   double total=0.0;
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      ulong t=PositionGetTicket(i);
      if(t==0 || PositionGetString(POSITION_SYMBOL)!=ALLOWED_SYMBOL ||
         (long)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;
      total += PositionGetDouble(POSITION_PROFIT)+PositionGetDouble(POSITION_SWAP);
   }
   return total;
}

//+------------------------------------------------------------------+
int TodayEntryCount()
{
   if(!HistorySelect(DayStart(),TimeCurrent())) return 0;
   int count=0;
   for(int i=0;i<HistoryDealsTotal();i++)
   {
      ulong d=HistoryDealGetTicket(i);
      if(d==0 || HistoryDealGetString(d,DEAL_SYMBOL)!=ALLOWED_SYMBOL ||
         (long)HistoryDealGetInteger(d,DEAL_MAGIC)!=InpMagicNumber) continue;
      ENUM_DEAL_ENTRY e=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(d,DEAL_ENTRY);
      if(e==DEAL_ENTRY_IN || e==DEAL_ENTRY_INOUT) count++;
   }
   return count;
}

//+------------------------------------------------------------------+
int CountOwnPositions()
{
   int count=0;
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      ulong t=PositionGetTicket(i);
      if(t==0) continue;
      if(PositionGetString(POSITION_SYMBOL)==ALLOWED_SYMBOL &&
         (long)PositionGetInteger(POSITION_MAGIC)==InpMagicNumber) count++;
   }
   return count;
}

//+------------------------------------------------------------------+
void CloseOwnPositions()
{
   for(int i=PositionsTotal()-1;i>=0;i--)
   {
      ulong t=PositionGetTicket(i);
      if(t==0) continue;
      if(PositionGetString(POSITION_SYMBOL)!=ALLOWED_SYMBOL ||
         (long)PositionGetInteger(POSITION_MAGIC)!=InpMagicNumber) continue;
      trade.PositionClose(t);
   }
}

//+------------------------------------------------------------------+
void InitCsv()
{
   int h=FileOpen(CSV_FILE,FILE_READ|FILE_WRITE|FILE_CSV|FILE_COMMON,',');
   if(h==INVALID_HANDLE) { Print("CSV INIT ERROR ",GetLastError()); return; }
   if(FileSize(h)==0)
      FileWrite(h,"time","symbol","event","support","price","details");
   FileClose(h);
}

//+------------------------------------------------------------------+
void LogCsv(string eventName,double support,double price,string details)
{
   int h=FileOpen(CSV_FILE,FILE_READ|FILE_WRITE|FILE_CSV|FILE_COMMON,',');
   if(h==INVALID_HANDLE) return;
   FileSeek(h,0,SEEK_END);
   FileWrite(h,TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS),
             ALLOWED_SYMBOL,eventName,DoubleToString(support,2),
             DoubleToString(price,2),details);
   FileClose(h);
}
//+------------------------------------------------------------------+


//+------------------------------------------------------------------+
// Export each closing deal to the EA's Common\Files CSV.
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD || trans.deal == 0) return;
   if(!HistoryDealSelect(trans.deal)) return;
   ulong d=trans.deal;
   if(HistoryDealGetString(d,DEAL_SYMBOL)!=ALLOWED_SYMBOL ||
      (long)HistoryDealGetInteger(d,DEAL_MAGIC)!=InpMagicNumber) return;
   ENUM_DEAL_ENTRY e=(ENUM_DEAL_ENTRY)HistoryDealGetInteger(d,DEAL_ENTRY);
   if(e!=DEAL_ENTRY_OUT && e!=DEAL_ENTRY_OUT_BY && e!=DEAL_ENTRY_INOUT) return;

   double net=HistoryDealGetDouble(d,DEAL_PROFIT)+
              HistoryDealGetDouble(d,DEAL_SWAP)+
              HistoryDealGetDouble(d,DEAL_COMMISSION)+
              HistoryDealGetDouble(d,DEAL_FEE);
   LogCsv("CLOSE",0.0,HistoryDealGetDouble(d,DEAL_PRICE),
          "position="+(string)HistoryDealGetInteger(d,DEAL_POSITION_ID)+
          ";netUSD="+DoubleToString(net,2)+
          ";reason="+EnumToString((ENUM_DEAL_REASON)HistoryDealGetInteger(d,DEAL_REASON)));
   Print("SCALPER CSV exported closing deal. NetUSD=",DoubleToString(net,2));
}

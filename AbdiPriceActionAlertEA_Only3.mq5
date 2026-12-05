//+------------------------------------------------------------------+
//|                                       AbdiPriceActionAlertEA.mq5 |
//|     Price Action Alert-Only Expert Advisor (ONLY 3 Core Setups)  |
//|     1) Pullback (Tight Channel)                                  |
//|     2) V-Pattern Reversal                                        |
//|     3) Wide Channel (Deep Correction / Hunt)                     |
//|     Alert-Only Engine | 30-Day Chart Scanner | Bale Messenger    |
//|     Generated for Symbol: XAUUSD     | Default TF: M5            |
//+------------------------------------------------------------------+
#property copyright "Price Action Workshop Alert EA"
#property version   "2.00"
#property description "Alert-Only MT5 Expert Advisor implementing ONLY the 3 core Price Action setups:"
#property description "1) Pullback (Tight Channel)  2) V-Pattern  3) Wide Channel"
#property description "Features: 30-Day Historical Chart Marking, On-Chart TF Switcher, Independent Bale Alert TF Selector."
#property description "Removed in v2.00: Round Number, Range Breakout, Spike/Gap, Inside Range."
#property description "Fix in v2.00: the 10 'undeclared identifier high/low' errors came from the removed"
#property description "Range Breakout / Inside Range functions, which used rng.high / rng.low instead of"
#property description "rng.highPrice / rng.lowPrice (fields of struct RangeInfo)."
#property strict

// IMPORTANT SETUP FOR BALE MESSENGER:
// In MetaTrader 5 -> Tools -> Options -> Expert Advisors:
// Check "Allow WebRequest for listed URL" and add: https://tapi.bale.ai

//+------------------------------------------------------------------+
//| INPUT PARAMETERS                                                 |
//+------------------------------------------------------------------+
input group "=== 1. Bale Messenger Notification Settings ==="
input bool     InpEnableBale         = true;       // Enable Bale Messenger Alerts
input string   InpBaleBotToken       = "YOUR_BALE_BOT_TOKEN_HERE"; // Bale Bot Token (from @BotFather in Bale)
input string   InpBaleChatId         = "YOUR_BALE_CHAT_ID_HERE"; // Bale Chat ID or Channel ID
input bool     InpBaleTF_M1          = false;      // Monitor M1 for Bale Alerts
input bool     InpBaleTF_M5          = true;       // Monitor M5 for Bale Alerts
input bool     InpBaleTF_M15         = true;       // Monitor M15 for Bale Alerts
input bool     InpBaleTF_M30         = false;      // Monitor M30 for Bale Alerts
input bool     InpBaleTF_H1          = false;      // Monitor H1 for Bale Alerts
input bool     InpBaleTF_H4          = false;      // Monitor H4 for Bale Alerts

input group "=== 2. General Alert & 30-Day Scan Settings ==="
input int      InpLookbackDays       = 30;         // Historical Scan Window (Days)
input bool     InpEnablePopupAlert   = true;       // Show MT5 Popup Alert
input bool     InpEnableSoundAlert   = true;       // Play Alert Sound
input string   InpAlertSoundFile     = "alert2.wav"; // Alert Sound File
input bool     InpEnableM1Filters    = true;       // Apply Strict M1 Filters (Chapter 10)

input group "=== 3. Enabled Price Action Setups (ONLY 3 CORE) ==="
input bool     InpUsePullback        = true;       // [Core 1] Pullback (Tight Channel)
input bool     InpUseVPattern        = true;       // [Core 2] V-Pattern Reversal
input bool     InpUseWideChannel     = true;       // [Core 3] Wide Channel (Deep Corr / Hunt)

input group "=== 4. Instrument & Filter Calibration ==="
input int      InpRangeMinTouches    = 3;          // Min Touches for Clean Trading Range Level (range filter only)
input double   InpPullbackMaxRetrace = 0.30;       // Max Multi-Candle Pullback Depth (30%)
input double   InpWideMinRetrace     = 0.28;       // Min Deep Correction in Wide Channel
input double   InpWideMaxRetrace     = 0.55;       // Max Correction in Wide Channel (50-60% Filter)

input group "=== 5. Visual & Panel Styling ==="
input int      InpPanelX             = 16;         // Panel X Offset (Top-Left)
input int      InpPanelY             = 28;         // Panel Y Offset (Top-Left)
input color    InpBuyColor           = clrLimeGreen;
input color    InpSellColor          = clrTomato;
input color    InpRangeColor         = C'37,99,235';

//+------------------------------------------------------------------+
//| CONSTANTS & GLOBAL STRUCTURES                                    |
//+------------------------------------------------------------------+
#define PREFIX_MARK   "PA_MARK_"
#define PREFIX_PANEL  "PA_PNL_"
#define TF_COUNT      6

ENUM_TIMEFRAMES g_TFList[TF_COUNT] = {
   PERIOD_M1, PERIOD_M5, PERIOD_M15, PERIOD_M30, PERIOD_H1, PERIOD_H4
};
string g_TFNames[TF_COUNT] = { "M1", "M5", "M15", "M30", "H1", "H4" };

bool     g_BaleTFActive[TF_COUNT];
datetime g_LastCheckedBar[TF_COUNT];
bool     g_BaleMasterOn = true;
int      g_TotalChartSetups = 0;

// NOTE: RangeInfo is kept ONLY as a filter/context analyzer.
// All 3 core setups refuse to trigger inside a valid trading range.
// Its price fields are highPrice / lowPrice -- there is NO .high / .low field.
struct RangeInfo
{
   bool     valid;
   bool     isCleanHigh;
   bool     isCleanLow;
   bool     isWideRange;
   double   highPrice;
   double   lowPrice;
   int      touchesHigh;
   int      touchesLow;
   int      startShift;
   int      endShift;
   datetime startTime;
   datetime endTime;
};

struct SetupSignal
{
   bool     found;
   string   strategyKey;
   string   nameFa;
   string   shortTag;
   int      direction;     // +1 = BUY, -1 = SELL
   string   orderType;     // BUY STOP, SELL STOP, BUY MARKET, etc.
   double   entryPrice;
   double   stopLoss;
   double   takeProfit1;
   double   takeProfit2;
   int      rrTarget;
   string   cycleNote;
   string   filterSummary;
   datetime barTime;
   double   markerPrice;
   color    markerColor;
};

//+------------------------------------------------------------------+
//| PERSISTENT STATE KEYS (Survive Chart Timeframe Switches)         |
//+------------------------------------------------------------------+
string GVKeyBaleTF(int idx)
{
   return "PA_EA_" + _Symbol + "_BALE_TF_" + g_TFNames[idx];
}

string GVKeyBaleMaster()
{
   return "PA_EA_" + _Symbol + "_BALE_MASTER";
}

void LoadPersistentPanelState()
{
   bool defaults[TF_COUNT] = {
      InpBaleTF_M1, InpBaleTF_M5, InpBaleTF_M15,
      InpBaleTF_M30, InpBaleTF_H1, InpBaleTF_H4
   };

   if(GlobalVariableCheck(GVKeyBaleMaster()))
      g_BaleMasterOn = (GlobalVariableGet(GVKeyBaleMaster()) > 0.5);
   else
   {
      g_BaleMasterOn = InpEnableBale;
      GlobalVariableSet(GVKeyBaleMaster(), g_BaleMasterOn ? 1.0 : 0.0);
   }

   for(int i = 0; i < TF_COUNT; i++)
   {
      string key = GVKeyBaleTF(i);
      if(GlobalVariableCheck(key))
         g_BaleTFActive[i] = (GlobalVariableGet(key) > 0.5);
      else
      {
         g_BaleTFActive[i] = defaults[i];
         GlobalVariableSet(key, g_BaleTFActive[i] ? 1.0 : 0.0);
      }
      g_LastCheckedBar[i] = iTime(_Symbol, g_TFList[i], 1);
   }
}

//+------------------------------------------------------------------+
//| EXPERT INITIALIZATION                                            |
//+------------------------------------------------------------------+
int OnInit()
{
   LoadPersistentPanelState();
   ClearChartMarkers();
   CreateControlPanel();
   ScanLast30Days(Period());
   UpdatePanelVisualState();
   EventSetTimer(2);
   ChartRedraw(0);
   Print("AbdiPriceActionAlertEA v2.00 initialized [Alert-Only, ONLY 3 setups: Pullback / V-Pattern / Wide]. Active Chart TF: ",
         TimeframeToString(Period()), " | 30-Day Setups Marked: ", g_TotalChartSetups);
   return(INIT_SUCCEEDED);
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   ClearChartMarkers();
   DeleteControlPanel();
   if(reason == REASON_REMOVE)
   {
      GlobalVariableDel(GVKeyBaleMaster());
      for(int i = 0; i < TF_COUNT; i++)
         GlobalVariableDel(GVKeyBaleTF(i));
   }
}

//+------------------------------------------------------------------+
//| ON TICK & ON TIMER (MULTI-TIMEFRAME BALE MONITOR)                |
//+------------------------------------------------------------------+
void OnTick()  { MonitorSelectedBaleTimeframes(); }
void OnTimer() { MonitorSelectedBaleTimeframes(); }

void MonitorSelectedBaleTimeframes()
{
   for(int t = 0; t < TF_COUNT; t++)
   {
      ENUM_TIMEFRAMES tf = g_TFList[t];
      datetime closedBarTime = iTime(_Symbol, tf, 1);
      if(closedBarTime <= 0 || closedBarTime == g_LastCheckedBar[t])
         continue;
      g_LastCheckedBar[t] = closedBarTime;

      bool isChartTF = (tf == Period());
      bool shouldNotifyBale = (g_BaleMasterOn && g_BaleTFActive[t]);
      if(!isChartTF && !shouldNotifyBale)
         continue;

      SetupSignal sig;
      if(EvaluateBarSetups(tf, 1, sig, false))
      {
         if(isChartTF)
         {
            DrawSetupOnChart(sig, 1);
            g_TotalChartSetups++;
            UpdatePanelVisualState();
            ChartRedraw(0);
         }
         if(InpEnablePopupAlert && (isChartTF || shouldNotifyBale))
         {
            Alert(StringFormat("[%s | %s] %s | %s | Entry: %s | SL: %s | TP1: %s",
                  _Symbol, TimeframeToString(tf), sig.nameFa, sig.orderType,
                  DoubleToString(sig.entryPrice, _Digits),
                  DoubleToString(sig.stopLoss, _Digits),
                  DoubleToString(sig.takeProfit1, _Digits)));
         }
         if(InpEnableSoundAlert && (isChartTF || shouldNotifyBale))
            PlaySound(InpAlertSoundFile);
         if(shouldNotifyBale)
            SendBaleNotification(BuildBaleAlertText(tf, sig));
      }
   }
}

//+------------------------------------------------------------------+
//| HELPERS: SYMBOL METRICS, CANDLE ANATOMY, EMA, ATR                |
//+------------------------------------------------------------------+
double GetPipSize()
{
   string sym = _Symbol;
   StringToUpper(sym);
   if(StringFind(sym, "XAU") >= 0 || StringFind(sym, "GOLD") >= 0)
      return 0.10;
   if(StringFind(sym, "US30") >= 0 || StringFind(sym, "DJ30") >= 0 || StringFind(sym, "WS30") >= 0)
      return 1.0;
   if(_Digits == 3 || _Digits == 5)
      return _Point * 10.0;
   return _Point;
}

string TimeframeToString(ENUM_TIMEFRAMES tf)
{
   switch(tf)
   {
      case PERIOD_M1:  return "M1";
      case PERIOD_M5:  return "M5";
      case PERIOD_M15: return "M15";
      case PERIOD_M30: return "M30";
      case PERIOD_H1:  return "H1";
      case PERIOD_H4:  return "H4";
      default:         return EnumToString(tf);
   }
}

double GetSimpleATR(const MqlRates &rates[], int shift, int period = 14)
{
   int total = ArraySize(rates);
   if(shift + period + 1 >= total) return GetPipSize() * 10.0;
   double sum = 0.0;
   for(int i = shift; i < shift + period; i++)
   {
      double tr1 = rates[i].high - rates[i].low;
      double tr2 = MathAbs(rates[i].high - rates[i + 1].close);
      double tr3 = MathAbs(rates[i].low - rates[i + 1].close);
      sum += MathMax(tr1, MathMax(tr2, tr3));
   }
   return MathMax(GetPipSize(), sum / period);
}

double GetSimpleEMA(const MqlRates &rates[], int shift, int period = 20)
{
   int total = ArraySize(rates);
   int start = MathMin(total - 1, shift + period * 2);
   double k = 2.0 / (period + 1.0);
   double ema = rates[start].close;
   for(int i = start - 1; i >= shift; i--)
      ema = rates[i].close * k + ema * (1.0 - k);
   return ema;
}

double BarRange(const MqlRates &r)    { return MathMax(_Point, r.high - r.low); }
double BarBody(const MqlRates &r)     { return MathAbs(r.close - r.open); }
double BarUpperWick(const MqlRates &r){ return r.high - MathMax(r.open, r.close); }
double BarLowerWick(const MqlRates &r){ return MathMin(r.open, r.close) - r.low; }
bool   IsBullBar(const MqlRates &r)   { return r.close > r.open; }
bool   IsBearBar(const MqlRates &r)   { return r.close < r.open; }

bool IsStrongBull(const MqlRates &r, bool strict)
{
   double rng = BarRange(r);
   return IsBullBar(r) &&
          (BarBody(r) / rng >= (strict ? 0.58 : 0.48)) &&
          (BarUpperWick(r) / rng <= (strict ? 0.22 : 0.30));
}

bool IsStrongBear(const MqlRates &r, bool strict)
{
   double rng = BarRange(r);
   return IsBearBar(r) &&
          (BarBody(r) / rng >= (strict ? 0.58 : 0.48)) &&
          (BarLowerWick(r) / rng <= (strict ? 0.22 : 0.30));
}

bool IsBullPin(const MqlRates &r, bool strict)
{
   double rng = BarRange(r);
   return (BarLowerWick(r) / rng >= (strict ? 0.52 : 0.44)) &&
          (BarUpperWick(r) / rng <= (strict ? 0.25 : 0.34));
}

bool IsBearPin(const MqlRates &r, bool strict)
{
   double rng = BarRange(r);
   return (BarUpperWick(r) / rng >= (strict ? 0.52 : 0.44)) &&
          (BarLowerWick(r) / rng <= (strict ? 0.25 : 0.34));
}

//+------------------------------------------------------------------+
//| TRADING RANGE ANALYZER -- FILTER ONLY (not a strategy anymore)   |
//| Used by all 3 core setups: "never trade inside / at range edge"  |
//+------------------------------------------------------------------+
RangeInfo AnalyzeLocalRange(const MqlRates &rates[], int shift, int lookback = 24)
{
   RangeInfo info;
   info.valid = false;
   info.isCleanHigh = false;
   info.isCleanLow = false;
   info.isWideRange = false;
   info.touchesHigh = 0;
   info.touchesLow = 0;

   int total = ArraySize(rates);
   if(shift + lookback + 2 >= total) return info;

   double atr = GetSimpleATR(rates, shift, 14);
   double hi = -DBL_MAX;
   double lo = DBL_MAX;
   int overlapBars = 0;

   for(int i = shift; i < shift + lookback; i++)
   {
      if(rates[i].high > hi) hi = rates[i].high;
      if(rates[i].low < lo)  lo = rates[i].low;
      double ov = MathMin(rates[i].high, rates[i + 1].high) - MathMax(rates[i].low, rates[i + 1].low);
      double minRng = MathMin(BarRange(rates[i]), BarRange(rates[i + 1]));
      if(ov > minRng * 0.25) overlapBars++;
   }

   double overlapRatio = (double)overlapBars / (double)lookback;
   double span = hi - lo;
   double tol = atr * 0.65;

   int lastHiIdx = -10, lastLoIdx = -10;
   for(int i = shift; i < shift + lookback; i++)
   {
      if(hi - rates[i].high <= tol && (i - lastHiIdx) >= 2)
      {
         info.touchesHigh++;
         lastHiIdx = i;
      }
      if(rates[i].low - lo <= tol && (i - lastLoIdx) >= 2)
      {
         info.touchesLow++;
         lastLoIdx = i;
      }
   }

   info.highPrice = hi;
   info.lowPrice = lo;
   info.isCleanHigh = (info.touchesHigh >= InpRangeMinTouches);
   info.isCleanLow  = (info.touchesLow >= InpRangeMinTouches);
   info.isWideRange = (span >= atr * 6.2);
   info.startShift  = shift + lookback - 1;
   info.endShift    = shift;
   info.startTime   = rates[info.startShift].time;
   info.endTime     = rates[info.endShift].time;

   if(overlapRatio >= 0.42 && (info.isCleanHigh || info.isCleanLow) && span <= atr * 11.5)
      info.valid = true;

   return info;
}

//+------------------------------------------------------------------+
//| STRATEGY 1: PULLBACK (TIGHT CHANNEL) - Pages 10-12 & 31          |
//+------------------------------------------------------------------+
bool DetectPullbackSetup(const MqlRates &rates[], ENUM_TIMEFRAMES tf, int shift,
                         const RangeInfo &rng, int &trendPbCount, int &lastPbDir, SetupSignal &sig)
{
   if(!InpUsePullback) return false;
   if(rng.valid) return false; // Filter #1 & #2: Never inside Range / Wide Range / Range Edge

   double atr = GetSimpleATR(rates, shift, 14);
   double emaNow = GetSimpleEMA(rates, shift, 20);
   double emaPrev8 = GetSimpleEMA(rates, shift + 8, 20);
   double slope = (emaNow - emaPrev8) / atr;
   double pip = GetPipSize();
   double buf = pip * 2.0;
   bool isM1 = (tf == PERIOD_M1 && InpEnableM1Filters);

   MqlRates c = rates[shift];
   if(BarRange(c) > atr * 1.45) return false; // Filter #3: Reject wide pullback candle

   // Tight Bullish Channel -> single/small bearish pullback candle
   if(slope > 1.15 && c.close > emaNow && IsBearBar(c))
   {
      if(lastPbDir == -1) trendPbCount = 0;
      if(isM1 && trendPbCount >= 3) return false; // M1 Filter: Max 3 entries per trend

      double legHi = -DBL_MAX, legLo = DBL_MAX;
      for(int k = shift + 1; k <= shift + 10; k++)
      {
         if(rates[k].high > legHi) legHi = rates[k].high;
         if(rates[k].low < legLo)  legLo = rates[k].low;
      }
      double retrace = (legHi - c.low) / MathMax(atr, legHi - legLo);
      if(retrace > InpPullbackMaxRetrace) return false; // Filter #4: <= 25-30% retrace

      double entry = c.high + buf;
      double sl = isM1 ? MathMin(c.low, MathMin(rates[shift + 1].low, rates[shift + 2].low)) - buf
                       : c.low - buf;
      double risk = MathMax(pip * 3.0, entry - sl);

      sig.found = true;
      sig.strategyKey = "PULLBACK";
      sig.nameFa = "استراتژی پولبک (کانال تایت)";
      sig.shortTag = "PB BUY";
      sig.direction = 1;
      sig.orderType = "BUY STOP";
      sig.entryPrice = entry;
      sig.stopLoss = sl;
      sig.rrTarget = isM1 ? 2 : 1;
      sig.takeProfit1 = entry + risk;
      sig.takeProfit2 = isM1 ? entry + risk * 2.0 : 0.0;
      sig.cycleNote = "کانال تایت صعودی";
      sig.filterSummary = StringFormat("اصلاح %.0f%% | خارج از لبه رنج", retrace * 100.0);
      sig.barTime = c.time;
      sig.markerPrice = c.low - atr * 0.35;
      sig.markerColor = InpBuyColor;
      lastPbDir = 1;
      trendPbCount++;
      return true;
   }

   // Tight Bearish Channel -> single/small bullish pullback candle
   if(slope < -1.15 && c.close < emaNow && IsBullBar(c))
   {
      if(lastPbDir == 1) trendPbCount = 0;
      if(isM1 && trendPbCount >= 3) return false;

      double legHi = -DBL_MAX, legLo = DBL_MAX;
      for(int k = shift + 1; k <= shift + 10; k++)
      {
         if(rates[k].high > legHi) legHi = rates[k].high;
         if(rates[k].low < legLo)  legLo = rates[k].low;
      }
      double retrace = (c.high - legLo) / MathMax(atr, legHi - legLo);
      if(retrace > InpPullbackMaxRetrace) return false;

      double entry = c.low - buf;
      double sl = isM1 ? MathMax(c.high, MathMax(rates[shift + 1].high, rates[shift + 2].high)) + buf
                       : c.high + buf;
      double risk = MathMax(pip * 3.0, sl - entry);

      sig.found = true;
      sig.strategyKey = "PULLBACK";
      sig.nameFa = "استراتژی پولبک (کانال تایت)";
      sig.shortTag = "PB SELL";
      sig.direction = -1;
      sig.orderType = "SELL STOP";
      sig.entryPrice = entry;
      sig.stopLoss = sl;
      sig.rrTarget = isM1 ? 2 : 1;
      sig.takeProfit1 = entry - risk;
      sig.takeProfit2 = isM1 ? entry - risk * 2.0 : 0.0;
      sig.cycleNote = "کانال تایت نزولی";
      sig.filterSummary = StringFormat("اصلاح %.0f%% | خارج از لبه رنج", retrace * 100.0);
      sig.barTime = c.time;
      sig.markerPrice = c.high + atr * 0.35;
      sig.markerColor = InpSellColor;
      lastPbDir = -1;
      trendPbCount++;
      return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| STRATEGY 2: V-PATTERN REVERSAL - Pages 13-15                     |
//+------------------------------------------------------------------+
bool DetectVPatternSetup(const MqlRates &rates[], int shift,
                         const RangeInfo &rng, int &lastVDay, SetupSignal &sig)
{
   if(!InpUseVPattern) return false;
   if(rng.valid) return false; // Filter #4: Not V-Pattern if Trading Range formed after trend

   MqlRates c = rates[shift];
   MqlRates prev1 = rates[shift + 1];
   MqlDateTime dt;
   TimeToStruct(c.time, dt);
   int curDayCode = dt.year * 1000 + dt.day_of_year;
   if(curDayCode == lastVDay) return false; // Filter #3: Max 1 V-Pattern per day

   double atr = GetSimpleATR(rates, shift, 14);
   double buf = GetPipSize() * 2.0;
   double startClose = rates[shift + 20].close;
   double endClose   = rates[shift + 6].close;

   // Bullish V-Pattern reversing prior Bearish Trend
   if(endClose < startClose - atr * 2.5)
   {
      int pullbacks = 0;
      double lastSwingHigh = -DBL_MAX;
      for(int k = shift + 6; k <= shift + 19; k++)
      {
         if(IsBullBar(rates[k])) pullbacks++;
         if(k <= shift + 13 && rates[k].high > lastSwingHigh) lastSwingHigh = rates[k].high;
      }
      double sigBodyLow = MathMin(prev1.open, prev1.close);
      double keyBodyLow = MathMin(c.open, c.close);

      if(pullbacks >= 2 && IsBullPin(prev1, false) && IsStrongBull(c, false) &&
         sigBodyLow >= lastSwingHigh - atr * 0.2 && keyBodyLow >= lastSwingHigh - atr * 0.1)
      {
         double entry = c.close;
         double sl = MathMin(prev1.low, c.low) - buf;
         double risk = MathMax(GetPipSize() * 3.0, entry - sl);
         sig.found = true;
         sig.strategyKey = "VPATTERN";
         sig.nameFa = "استراتژی الگوی V";
         sig.shortTag = "V-PAT BUY";
         sig.direction = 1;
         sig.orderType = "BUY MARKET";
         sig.entryPrice = entry;
         sig.stopLoss = sl;
         sig.rrTarget = 1;
         sig.takeProfit1 = entry + risk;
         sig.takeProfit2 = 0.0;
         sig.cycleNote = "ریورس ترند نزولی با الگوی V";
         sig.filterSummary = "تثبیت بدنه بالای آخرین سقف | حداکثر ۱ وی در روز";
         sig.barTime = c.time;
         sig.markerPrice = c.low - atr * 0.4;
         sig.markerColor = InpBuyColor;
         lastVDay = curDayCode;
         return true;
      }
   }

   // Bearish V-Pattern reversing prior Bullish Trend
   if(endClose > startClose + atr * 2.5)
   {
      int pullbacks = 0;
      double lastSwingLow = DBL_MAX;
      for(int k = shift + 6; k <= shift + 19; k++)
      {
         if(IsBearBar(rates[k])) pullbacks++;
         if(k <= shift + 13 && rates[k].low < lastSwingLow) lastSwingLow = rates[k].low;
      }
      double sigBodyHigh = MathMax(prev1.open, prev1.close);
      double keyBodyHigh = MathMax(c.open, c.close);

      if(pullbacks >= 2 && IsBearPin(prev1, false) && IsStrongBear(c, false) &&
         sigBodyHigh <= lastSwingLow + atr * 0.2 && keyBodyHigh <= lastSwingLow + atr * 0.1)
      {
         double entry = c.close;
         double sl = MathMax(prev1.high, c.high) + buf;
         double risk = MathMax(GetPipSize() * 3.0, sl - entry);
         sig.found = true;
         sig.strategyKey = "VPATTERN";
         sig.nameFa = "استراتژی الگوی V";
         sig.shortTag = "V-PAT SELL";
         sig.direction = -1;
         sig.orderType = "SELL MARKET";
         sig.entryPrice = entry;
         sig.stopLoss = sl;
         sig.rrTarget = 1;
         sig.takeProfit1 = entry - risk;
         sig.takeProfit2 = 0.0;
         sig.cycleNote = "ریورس ترند صعودی با الگوی V";
         sig.filterSummary = "تثبیت بدنه زیر آخرین کف | حداکثر ۱ وی در روز";
         sig.barTime = c.time;
         sig.markerPrice = c.high + atr * 0.4;
         sig.markerColor = InpSellColor;
         lastVDay = curDayCode;
         return true;
      }
   }
   return false;
}

//+------------------------------------------------------------------+
//| STRATEGY 3: WIDE CHANNEL (DEEP CORR / HUNT) - Pages 16-18 & 31   |
//+------------------------------------------------------------------+
bool DetectWideChannelSetup(const MqlRates &rates[], ENUM_TIMEFRAMES tf, int shift,
                            const RangeInfo &rng, SetupSignal &sig)
{
   if(!InpUseWideChannel) return false;
   if(rng.valid) return false;

   bool strictM1 = (tf == PERIOD_M1 && InpEnableM1Filters);
   double atr = GetSimpleATR(rates, shift, 14);
   double emaNow = GetSimpleEMA(rates, shift, 20);
   double emaPrev8 = GetSimpleEMA(rates, shift + 8, 20);
   double slope = (emaNow - emaPrev8) / atr;
   double buf = GetPipSize() * 2.0;

   MqlRates c = rates[shift];
   MqlRates prev1 = rates[shift + 1];

   double hi18 = -DBL_MAX, lo18 = DBL_MAX;
   for(int k = shift + 1; k <= shift + 18; k++)
   {
      if(rates[k].high > hi18) hi18 = rates[k].high;
      if(rates[k].low < lo18)  lo18 = rates[k].low;
   }
   double span = MathMax(atr * 2.0, hi18 - lo18);

   // Bullish Wide Channel
   if(slope > 0.35 && slope <= 1.25 && IsBullPin(prev1, strictM1) && IsStrongBull(c, strictM1))
   {
      double depth = (hi18 - prev1.low) / span;
      if(depth >= InpWideMinRetrace && depth <= InpWideMaxRetrace)
      {
         double entry = c.close;
         double sl = prev1.low - buf;
         double risk = MathMax(GetPipSize() * 3.0, entry - sl);
         sig.found = true;
         sig.strategyKey = "WIDE_CH";
         sig.nameFa = "استراتژی کانال Wide";
         sig.shortTag = "WIDE BUY";
         sig.direction = 1;
         sig.orderType = "BUY MARKET";
         sig.entryPrice = entry;
         sig.stopLoss = sl;
         sig.rrTarget = 1;
         sig.takeProfit1 = entry + risk;
         sig.takeProfit2 = 0.0;
         sig.cycleNote = "کانال واید صعودی (اصلاح عمیق / هانت)";
         sig.filterSummary = StringFormat("عمق اصلاح %.0f%% | پین‌بار + کی‌بار", depth * 100.0);
         sig.barTime = c.time;
         sig.markerPrice = c.low - atr * 0.35;
         sig.markerColor = InpBuyColor;
         return true;
      }
   }

   // Bearish Wide Channel
   if(slope < -0.35 && slope >= -1.25 && IsBearPin(prev1, strictM1) && IsStrongBear(c, strictM1))
   {
      double depth = (prev1.high - lo18) / span;
      if(depth >= InpWideMinRetrace && depth <= InpWideMaxRetrace)
      {
         double entry = c.close;
         double sl = prev1.high + buf;
         double risk = MathMax(GetPipSize() * 3.0, sl - entry);
         sig.found = true;
         sig.strategyKey = "WIDE_CH";
         sig.nameFa = "استراتژی کانال Wide";
         sig.shortTag = "WIDE SELL";
         sig.direction = -1;
         sig.orderType = "SELL MARKET";
         sig.entryPrice = entry;
         sig.stopLoss = sl;
         sig.rrTarget = 1;
         sig.takeProfit1 = entry - risk;
         sig.takeProfit2 = 0.0;
         sig.cycleNote = "کانال واید نزولی (اصلاح عمیق / هانت)";
         sig.filterSummary = StringFormat("عمق اصلاح %.0f%% | پین‌بار + کی‌بار", depth * 100.0);
         sig.barTime = c.time;
         sig.markerPrice = c.high + atr * 0.35;
         sig.markerColor = InpSellColor;
         return true;
      }
   }
   return false;
}

//+------------------------------------------------------------------+
//| SINGLE-BAR REALTIME EVALUATOR (FOR MULTI-TF MONITOR)             |
//| ONLY the 3 core setups are evaluated here.                       |
//+------------------------------------------------------------------+
bool EvaluateBarSetups(ENUM_TIMEFRAMES tf, int shift, SetupSignal &sig, bool drawRanges)
{
   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   int copied = CopyRates(_Symbol, tf, 0, shift + 80, rates);
   if(copied < shift + 45) return false;

   RangeInfo rng = AnalyzeLocalRange(rates, shift, 24);
   if(drawRanges && rng.valid)
      DrawRangeBoxOnChart(rng);

   int pbCount = 0, lastPbDir = 0, lastVDay = -1;
   sig.found = false;

   if(DetectVPatternSetup(rates, shift, rng, lastVDay, sig)) return true;
   if(DetectWideChannelSetup(rates, tf, shift, rng, sig)) return true;
   if(DetectPullbackSetup(rates, tf, shift, rng, pbCount, lastPbDir, sig)) return true;
   return false;
}

//+------------------------------------------------------------------+
//| 30-DAY HISTORICAL CHART SCANNER (ONLY 3 SETUPS)                  |
//+------------------------------------------------------------------+
void ScanLast30Days(ENUM_TIMEFRAMES tf)
{
   ClearChartMarkers();
   g_TotalChartSetups = 0;

   datetime nowTime = TimeCurrent();
   datetime fromTime = nowTime - (InpLookbackDays * 86400);

   int tfSec = PeriodSeconds(tf);
   if(tfSec <= 0) tfSec = 300;
   int barsNeeded = (int)((InpLookbackDays * 86400) / tfSec) + 120;
   if(barsNeeded > 12000) barsNeeded = 12000;

   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   int copied = CopyRates(_Symbol, tf, 0, barsNeeded, rates);
   if(copied < 50)
   {
      Print("Not enough historical bars available for ", TimeframeToString(tf));
      return;
   }

   int pbCount = 0, lastPbDir = 0, lastVDay = -1;
   int cooldownPullback = 0, cooldownV = 0, cooldownWide = 0;
   datetime lastDrawnRangeStart = 0;

   for(int s = copied - 40; s >= 1; s--)
   {
      if(rates[s].time < fromTime) continue;
      if(cooldownPullback > 0) cooldownPullback--;
      if(cooldownV > 0)        cooldownV--;
      if(cooldownWide > 0)     cooldownWide--;

      RangeInfo rng = AnalyzeLocalRange(rates, s, 24);
      if(rng.valid && (lastDrawnRangeStart == 0 || MathAbs((int)(rng.startTime - lastDrawnRangeStart)) > tfSec * 20))
      {
         DrawRangeBoxOnChart(rng);
         lastDrawnRangeStart = rng.startTime;
      }

      SetupSignal sig;
      sig.found = false;

      if(cooldownV == 0 && DetectVPatternSetup(rates, s, rng, lastVDay, sig))
      {
         DrawSetupOnChart(sig, s);
         g_TotalChartSetups++;
         cooldownV = 24;
         continue;
      }
      if(cooldownWide == 0 && DetectWideChannelSetup(rates, tf, s, rng, sig))
      {
         DrawSetupOnChart(sig, s);
         g_TotalChartSetups++;
         cooldownWide = 16;
         continue;
      }
      if(cooldownPullback == 0 && DetectPullbackSetup(rates, tf, s, rng, pbCount, lastPbDir, sig))
      {
         DrawSetupOnChart(sig, s);
         g_TotalChartSetups++;
         cooldownPullback = 10;
         continue;
      }
   }
}

//+------------------------------------------------------------------+
//| CHART MARKING (ARROWS, SETUP NAME LABELS, RANGE FILTER BOXES)    |
//+------------------------------------------------------------------+
void ClearChartMarkers()
{
   ObjectsDeleteAll(0, PREFIX_MARK);
}

void DrawSetupOnChart(const SetupSignal &sig, int shift)
{
   string uid = PREFIX_MARK + sig.strategyKey + "_" + IntegerToString((int)sig.barTime) + "_" + IntegerToString(shift);

   string arrowObj = uid + "_ARR";
   ObjectCreate(0, arrowObj, OBJ_ARROW, 0, sig.barTime, sig.markerPrice);
   ObjectSetInteger(0, arrowObj, OBJPROP_ARROWCODE, sig.direction > 0 ? 233 : 234);
   ObjectSetInteger(0, arrowObj, OBJPROP_COLOR, sig.markerColor);
   ObjectSetInteger(0, arrowObj, OBJPROP_WIDTH, 2);
   ObjectSetString(0, arrowObj, OBJPROP_TOOLTIP,
      sig.nameFa + "\n" + sig.orderType +
      " | Entry: " + DoubleToString(sig.entryPrice, _Digits) +
      " | SL: " + DoubleToString(sig.stopLoss, _Digits) +
      " | TP1: " + DoubleToString(sig.takeProfit1, _Digits));

   string lblObj = uid + "_TXT";
   double textPrice = sig.direction > 0
      ? sig.markerPrice - (MathAbs(sig.entryPrice - sig.stopLoss) * 0.35)
      : sig.markerPrice + (MathAbs(sig.entryPrice - sig.stopLoss) * 0.35);

   ObjectCreate(0, lblObj, OBJ_TEXT, 0, sig.barTime, textPrice);
   ObjectSetString(0, lblObj, OBJPROP_TEXT, sig.shortTag);
   ObjectSetString(0, lblObj, OBJPROP_FONT, "Tahoma");
   ObjectSetInteger(0, lblObj, OBJPROP_FONTSIZE, 8);
   ObjectSetInteger(0, lblObj, OBJPROP_COLOR, sig.markerColor);
   ObjectSetInteger(0, lblObj, OBJPROP_ANCHOR, sig.direction > 0 ? ANCHOR_TOP : ANCHOR_BOTTOM);
}

void DrawRangeBoxOnChart(const RangeInfo &rng)
{
   string base = PREFIX_MARK + "RNG_" + IntegerToString((int)rng.startTime);
   if(ObjectFind(0, base + "_HI") >= 0) return;

   double band = (rng.highPrice - rng.lowPrice) * 0.06;
   if(rng.isCleanHigh)
   {
      ObjectCreate(0, base + "_HI", OBJ_RECTANGLE, 0, rng.startTime, rng.highPrice, rng.endTime, rng.highPrice - band);
      ObjectSetInteger(0, base + "_HI", OBJPROP_COLOR, InpRangeColor);
      ObjectSetInteger(0, base + "_HI", OBJPROP_FILL, true);
      ObjectSetInteger(0, base + "_HI", OBJPROP_BACK, true);
   }
   if(rng.isCleanLow)
   {
      ObjectCreate(0, base + "_LO", OBJ_RECTANGLE, 0, rng.startTime, rng.lowPrice + band, rng.endTime, rng.lowPrice);
      ObjectSetInteger(0, base + "_LO", OBJPROP_COLOR, InpRangeColor);
      ObjectSetInteger(0, base + "_LO", OBJPROP_FILL, true);
      ObjectSetInteger(0, base + "_LO", OBJPROP_BACK, true);
   }
}

//+------------------------------------------------------------------+
//| ON-CHART CONTROL PANEL (TF SWITCHER + BALE ALERT TF SELECTOR)    |
//+------------------------------------------------------------------+
void CreateRectLabel(string name, int x, int y, int w, int h, color bg, color border)
{
   ObjectCreate(0, name, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, border);
   ObjectSetInteger(0, name, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
}

void CreateTextLabel(string name, int x, int y, string text, color clr, int fontSize = 8)
{
   ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetString(0, name, OBJPROP_FONT, "Tahoma");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, fontSize);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
}

void CreateButton(string name, int x, int y, int w, int h, string text, color bg, color txtClr)
{
   ObjectCreate(0, name, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetString(0, name, OBJPROP_FONT, "Tahoma");
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 8);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, name, OBJPROP_COLOR, txtClr);
   ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, C'51,65,85');
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
}

void CreateControlPanel()
{
   DeleteControlPanel();
   int x = InpPanelX;
   int y = InpPanelY;
   int panelW = 316;
   int panelH = 196;

   CreateRectLabel(PREFIX_PANEL + "BG", x, y, panelW, panelH, C'15,23,42', C'51,65,85');
   CreateTextLabel(PREFIX_PANEL + "TITLE", x + 12, y + 10,
      "Price Action Alert EA - ONLY 3 | " + _Symbol, clrWhite, 9);
   CreateTextLabel(PREFIX_PANEL + "STATS", x + 12, y + 28,
      "Chart TF: " + TimeframeToString(Period()) + " | Setups (30D): 0", C'148,163,184', 8);

   CreateTextLabel(PREFIX_PANEL + "LBL_CTF", x + 12, y + 50,
      "1. Switch Chart Timeframe (Rescans 30D):", C'203,213,225', 8);
   int btnW = 46;
   int gap  = 4;
   for(int i = 0; i < TF_COUNT; i++)
   {
      CreateButton(PREFIX_PANEL + "CTF_" + IntegerToString(i),
         x + 12 + i * (btnW + gap), y + 68, btnW, 24, g_TFNames[i], C'30,41,59', clrWhite);
   }

   CreateTextLabel(PREFIX_PANEL + "LBL_BTF", x + 12, y + 102,
      "2. Bale Alert Timeframes (Background Monitor):", C'251,191,36', 8);
   for(int i = 0; i < TF_COUNT; i++)
   {
      CreateButton(PREFIX_PANEL + "BTF_" + IntegerToString(i),
         x + 12 + i * (btnW + gap), y + 120, btnW, 24, g_TFNames[i], C'30,41,59', clrWhite);
   }

   CreateButton(PREFIX_PANEL + "BTN_BALE_ON", x + 12,  y + 156, 94, 26, "Bale: ON", C'16,185,129', clrWhite);
   CreateButton(PREFIX_PANEL + "BTN_RESCAN",  x + 112, y + 156, 94, 26, "Rescan 30D", C'37,99,235', clrWhite);
   CreateButton(PREFIX_PANEL + "BTN_TEST",    x + 212, y + 156, 92, 26, "Test Bale", C'51,65,85', clrWhite);
}

void UpdatePanelVisualState()
{
   ObjectSetString(0, PREFIX_PANEL + "STATS", OBJPROP_TEXT,
      "Chart TF: " + TimeframeToString(Period()) +
      " | Setups (" + IntegerToString(InpLookbackDays) + "D): " + IntegerToString(g_TotalChartSetups));

   for(int i = 0; i < TF_COUNT; i++)
   {
      bool isActiveChart = (g_TFList[i] == Period());
      ObjectSetInteger(0, PREFIX_PANEL + "CTF_" + IntegerToString(i), OBJPROP_BGCOLOR,
         isActiveChart ? C'37,99,235' : C'30,41,59');
      ObjectSetInteger(0, PREFIX_PANEL + "CTF_" + IntegerToString(i), OBJPROP_STATE, false);

      bool isBaleOn = g_BaleTFActive[i];
      ObjectSetInteger(0, PREFIX_PANEL + "BTF_" + IntegerToString(i), OBJPROP_BGCOLOR,
         isBaleOn ? C'217,119,6' : C'30,41,59');
      ObjectSetInteger(0, PREFIX_PANEL + "BTF_" + IntegerToString(i), OBJPROP_STATE, false);
   }

   ObjectSetString(0, PREFIX_PANEL + "BTN_BALE_ON", OBJPROP_TEXT, g_BaleMasterOn ? "Bale: ON" : "Bale: OFF");
   ObjectSetInteger(0, PREFIX_PANEL + "BTN_BALE_ON", OBJPROP_BGCOLOR, g_BaleMasterOn ? C'16,185,129' : C'127,29,29');
   ObjectSetInteger(0, PREFIX_PANEL + "BTN_BALE_ON", OBJPROP_STATE, false);
   ObjectSetInteger(0, PREFIX_PANEL + "BTN_RESCAN",  OBJPROP_STATE, false);
   ObjectSetInteger(0, PREFIX_PANEL + "BTN_TEST",    OBJPROP_STATE, false);
}

void DeleteControlPanel()
{
   ObjectsDeleteAll(0, PREFIX_PANEL);
}

//+------------------------------------------------------------------+
//| ON CHART EVENT (PANEL BUTTON INTERACTIONS)                       |
//+------------------------------------------------------------------+
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   if(id != CHARTEVENT_OBJECT_CLICK) return;

   for(int i = 0; i < TF_COUNT; i++)
   {
      if(sparam == PREFIX_PANEL + "CTF_" + IntegerToString(i))
      {
         ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
         if(Period() != g_TFList[i])
            ChartSetSymbolPeriod(0, _Symbol, g_TFList[i]);
         return;
      }
      if(sparam == PREFIX_PANEL + "BTF_" + IntegerToString(i))
      {
         g_BaleTFActive[i] = !g_BaleTFActive[i];
         GlobalVariableSet(GVKeyBaleTF(i), g_BaleTFActive[i] ? 1.0 : 0.0);
         UpdatePanelVisualState();
         ChartRedraw(0);
         Print("Bale Notification TF ", g_TFNames[i], " -> ", g_BaleTFActive[i] ? "ENABLED" : "DISABLED");
         return;
      }
   }

   if(sparam == PREFIX_PANEL + "BTN_BALE_ON")
   {
      g_BaleMasterOn = !g_BaleMasterOn;
      GlobalVariableSet(GVKeyBaleMaster(), g_BaleMasterOn ? 1.0 : 0.0);
      UpdatePanelVisualState();
      ChartRedraw(0);
      return;
   }

   if(sparam == PREFIX_PANEL + "BTN_RESCAN")
   {
      ScanLast30Days(Period());
      UpdatePanelVisualState();
      ChartRedraw(0);
      return;
   }

   if(sparam == PREFIX_PANEL + "BTN_TEST")
   {
      string activeList = "";
      for(int i = 0; i < TF_COUNT; i++)
         if(g_BaleTFActive[i]) activeList += g_TFNames[i] + " ";
      if(activeList == "") activeList = "None";

      string testMsg = "تست اتصال اکسپرت پرایس اکشن MT5 (فقط ۳ استراتژی: پولبک / الگوی V / واید)\n" +
                       "نماد: " + _Symbol + "\n" +
                       "تایم‌فریم چارت: " + TimeframeToString(Period()) + "\n" +
                       "تایم‌فریم‌های فعال هشدار بله: " + activeList;
      bool ok = SendBaleNotification(testMsg);
      Alert(ok ? "Bale test notification sent successfully!" : "Bale WebRequest failed. Check URL whitelist & Token.");
      UpdatePanelVisualState();
      ChartRedraw(0);
      return;
   }
}

//+------------------------------------------------------------------+
//| BALE MESSENGER BOT API (HTTP POST via WebRequest)                |
//+------------------------------------------------------------------+
string EscapeJsonText(string src)
{
   StringReplace(src, "\\", "\\\\");
   StringReplace(src, "\"", "\\\"");
   StringReplace(src, "\r", "");
   StringReplace(src, "\n", "\\n");
   return src;
}

string BuildBaleAlertText(ENUM_TIMEFRAMES tf, const SetupSignal &sig)
{
   string dirFa = (sig.direction > 0) ? "خرید (BUY)" : "فروش (SELL)";
   string text = "هشدار ستاپ پرایس اکشن MT5\n";
   text += "نماد: " + _Symbol + " | تایم‌فریم هشدار: " + TimeframeToString(tf) + "\n";
   text += "نام ستاپ: " + sig.nameFa + "\n";
   text += "جهت و ورود: " + dirFa + " — " + sig.orderType + "\n";
   text += "سایکل بازار: " + sig.cycleNote + "\n";
   text += "ورود: " + DoubleToString(sig.entryPrice, _Digits) + "\n";
   text += "حد ضرر (SL): " + DoubleToString(sig.stopLoss, _Digits) + "\n";
   text += "حد سود ۱ (TP1): " + DoubleToString(sig.takeProfit1, _Digits) + "\n";
   if(sig.takeProfit2 > 0.0)
      text += "حد سود ۲ (TP2): " + DoubleToString(sig.takeProfit2, _Digits) + "\n";
   text += "فیلترها: " + sig.filterSummary + "\n";
   text += "زمان کندل: " + TimeToString(sig.barTime, TIME_DATE | TIME_MINUTES) + "\n";
   text += "حالت اکسپرت: فقط هشداردهنده (بدون اجرای معامله)";
   return text;
}

bool SendBaleNotification(const string messageText)
{
   if(!g_BaleMasterOn) return false;
   if(StringLen(InpBaleBotToken) < 10 || StringFind(InpBaleBotToken, "YOUR_BALE") >= 0)
   {
      Print("Bale Bot Token is not configured in EA Inputs.");
      return false;
   }
   if(StringLen(InpBaleChatId) < 1 || StringFind(InpBaleChatId, "YOUR_BALE") >= 0)
   {
      Print("Bale Chat ID is not configured in EA Inputs.");
      return false;
   }

   string url = "https://tapi.bale.ai/bot" + InpBaleBotToken + "/sendMessage";
   string headers = "Content-Type: application/json; charset=utf-8\r\n";
   string jsonBody = "{\"chat_id\":\"" + EscapeJsonText(InpBaleChatId) +
                     "\",\"text\":\"" + EscapeJsonText(messageText) + "\"}";

   uchar postData[];
   int bodyLen = StringToCharArray(jsonBody, postData, 0, WHOLE_ARRAY, CP_UTF8);
   if(bodyLen > 0) ArrayResize(postData, bodyLen - 1);

   uchar result[];
   string resultHeaders = "";

   ResetLastError();
   int httpCode = WebRequest("POST", url, headers, 5000, postData, result, resultHeaders);
   if(httpCode == -1)
   {
      int err = GetLastError();
      Print("Bale WebRequest error ", err,
            " -> Add https://tapi.bale.ai to Tools -> Options -> Expert Advisors -> Allow WebRequest");
      return false;
   }
   if(httpCode >= 200 && httpCode < 300)
   {
      Print("Bale alert delivered successfully (HTTP ", httpCode, ").");
      return true;
   }
   Print("Bale API returned HTTP ", httpCode, ": ", CharArrayToString(result, 0, WHOLE_ARRAY, CP_UTF8));
   return false;
}
//+------------------------------------------------------------------+
// Default Chart Period Reference: PERIOD_M5
//+------------------------------------------------------------------+

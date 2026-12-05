//+------------------------------------------------------------------+
//| ICT_TurtleSoup_Alert_Pro_Bale_v2_3.mq5                             |
//| Turtle Soup ALERT-ONLY Expert Advisor for MetaTrader 5           |
//| v2.3: v2.2 ENTRY-ONLY logic UNCHANGED. Only change: the colored   |
//| highlight box is REMOVED. Each setup is now marked with a short  |
//| DASHED segment on the swept LEVEL price (+/- InpSegExtendBars,    |
//| default 6 TF bars each side of the entry bar) + bold arrow +      |
//| compact label "TF TS LONG/SHORT grade | level", shown/hidden     |
//| per timeframe by the panel switcher. History scan window is the   |
//| LAST 30 DAYS per timeframe (not 3000 bars).                       |
//|                                                                  |
//| Levels are taken EXACTLY from ICT_LVL_PRO_-_BALE.mq5 (Rez file): |
//|   PDH / PDL / PDO / PDC  (previous completed trading day)        |
//|   Previous closed H4 High / Low                                  |
//|   Previous closed H1 High / Low                                  |
//|   A1 = Previous Week High, A2 = Previous Week Low,               |
//|   A3 = Previous Week Midpoint                                    |
//|                                                                  |
//| This EA NEVER opens, modifies or closes any order/position.      |
//| It only detects Turtle Soup setups on the levels above, grades   |
//| them (A / A+ / A++), marks them on the chart and sends ONE       |
//| coherent alert message per setup to Bale / Popup / Sound / Push. |
//+------------------------------------------------------------------+
#property strict
#property version   "2.30"
#property description "Turtle Soup alert-only EA. Levels: PD OHLC, prev H4, prev H1, weekly A1/A2/A3. No trading."

//==================================================================
//  SECTION 1: INPUTS
//==================================================================

//--- General
input group "=== General (Alert-Only, No Trading) ==="
input string          InpSymbolOverride   = "";              // Symbol override (empty = chart symbol)
input string          InpSymbolAlias      = "";              // Display alias in alert titles (e.g. Gold; empty = real symbol)
input bool            InpUseTF_M5         = true;            // Detect Turtle Soup on M5
input bool            InpUseTF_M15        = true;            // Detect Turtle Soup on M15
input bool            InpUseTF_H1         = true;            // Detect Turtle Soup on H1
input bool            InpUseTF_H4         = true;            // Detect Turtle Soup on H4
input bool            InpEnableTS         = true;            // Enable Turtle Soup detection (initial panel state)
input int             InpMinGrade         = 0;               // Min grade to alert: 0=A, 1=A+, 2=A++
input bool            InpAlertOnClosedBarOnly = true;        // Locked concept: detection uses CLOSED candles only

//--- Bale
input group "=== Bale Notifications ==="
input bool            InpBaleAlerts       = true;            // Send alerts to Bale (initial panel state)
input string          InpBaleBotToken     = "";              // Bale bot token (keep private)
input string          InpBaleChatID       = "";              // Bale chat ID
input int             InpBaleTimeoutMs    = 8000;            // HTTP request timeout (ms)

//--- Other channels
input group "=== Other Notifications ==="
input bool            InpPopupAlerts      = true;            // Desktop popup alert (initial panel state)
input bool            InpSoundAlerts      = true;            // Play sound (initial panel state)
input string          InpAlertSound       = "alert.wav";     // Sound file from terminal\Sounds
input bool            InpPushNotifications= false;           // MT5 mobile push (needs MetaQuotes ID)
input bool            InpLogAlerts        = true;            // Write alerts to the Experts log

//--- Turtle Soup HARD rules (see Assumptions in the delivery notes)
input group "=== Turtle Soup: Sweep ==="
input double          InpMinSweepATR      = 0.05;            // Min sweep depth beyond level (x ATR of detect TF)
input double          InpMinSweepPoints   = 10.0;            // Min sweep depth beyond level (points, the LARGER of ATR/points wins)
input double          InpMaxSweepATR      = 1.00;            // Max sweep depth (x ATR). Deeper = runaway breakout, setup cancelled
input double          InpMaxCloseBeyondATR= 0.25;            // Max accepted CLOSE beyond level (x ATR). More = breakout acceptance, no TS
input int             InpConfirmBars      = 2;               // Bars allowed for price to close back inside after the sweep bar (Raschke 2-bar rule)
input int             InpMSSWindowBars    = 6;               // Bars after close-back to wait for MSS before sending the (single) alert
input int             InpSwingLookback    = 5;               // Bars before sweep used for the MSS reference swing
input int             InpSetupCooldownMin = 60;              // Cooldown per level+direction (minutes) - anti duplicate alerts

//--- Turtle Soup scoring (grade A / A+ / A++)
input group "=== Turtle Soup: Scoring ==="
input double          InpDispBodyRatio    = 0.60;            // Displacement: min body / range ratio
input double          InpDispATRMult      = 0.80;            // Displacement: min body size (x ATR)
input double          InpWickRatioMin     = 0.50;            // Rejection wick: min wick-beyond-level / sweep candle range for +1 point
input double          InpConfluenceATR    = 0.25;            // Confluence: another level within this distance (x ATR) = +1 point
input bool            InpKillzoneOnly     = false;           // HARD filter: alert only inside a killzone (initial panel state)
input bool            InpRequireAgainstBias = false;         // HARD filter: sweep must be AGAINST daily bias logic (ICT manipulation rule)

//--- Killzones (New York time, DST aware)
input group "=== Killzones (New York time) ==="
input bool            InpUseLondonKZ      = true;            // London Killzone 02:00-05:00 NY
input bool            InpUseNewYorkKZ     = true;            // New York Killzone 07:00-10:00 NY
input bool            InpUseSilverBullet  = true;            // Silver Bullet 10:00-11:00 NY
input bool            InpUseLondonCloseKZ = false;           // London Close Killzone 10:00-12:00 NY

//--- ATR
input group "=== ATR (detect timeframe) ==="
input int             InpATRPeriod        = 14;              // ATR period

//--- History scanner (marks only, NO Bale by default)
input group "=== History Scanner ==="
input bool            InpScanOnStart      = true;            // Scan history on start
input int             InpHistoryDays      = 30;              // History window: setups of the last N days (per timeframe)
input int             InpHistoryMaxBars   = 20000;           // Safety cap on scanned bars per timeframe
input bool            InpBaleForHistory   = false;           // Send Bale for historical setups (keep OFF)
input bool            InpMarkHistory      = true;            // Draw arrows for historical setups

//--- Levels drawing (same defaults as the source file)
input group "=== Level Lines ==="
input color           InpDayLineColor     = clrDodgerBlue;   // PDH / PDL / PDO / PDC color
input ENUM_LINE_STYLE InpDayLineStyle     = STYLE_SOLID;     // Daily line style
input int             InpDayLineWidth     = 2;               // Daily line thickness (1..5)
input color           InpH4LineColor      = clrTomato;       // H4 high / low color
input ENUM_LINE_STYLE InpH4LineStyle      = STYLE_DASH;      // H4 line style
input int             InpH4LineWidth      = 2;               // H4 line thickness (1..5)
input color           InpH1LineColor      = clrOrange;       // H1 high / low color
input ENUM_LINE_STYLE InpH1LineStyle      = STYLE_DASHDOT;   // H1 line style
input int             InpH1LineWidth      = 2;               // H1 line thickness (1..5)
input color           InpWeeklyLineColor  = clrMediumPurple; // A1 / A2 color
input ENUM_LINE_STYLE InpWeeklyLineStyle  = STYLE_SOLID;     // A1 / A2 line style
input int             InpWeeklyLineWidth  = 2;               // A1 / A2 line thickness (1..5)
input color           InpA3LineColor      = clrViolet;       // A3 midpoint color
input ENUM_LINE_STYLE InpA3LineStyle      = STYLE_DOT;       // A3 line style
input int             InpA3LineWidth      = 2;               // A3 line thickness (1..5)

//--- Setup markers
input group "=== Setup Markers ==="
input color           InpColorGradeA      = clrSilver;       // Arrow color: grade A
input color           InpColorGradeAPlus  = clrGold;         // Arrow color: grade A+
input color           InpColorGradeAPlusPlus = clrLime;      // Arrow color: grade A++
input int             InpSegExtendBars    = 6;               // Swept-level dashed segment: bars extended to EACH side of the entry bar
input int             InpMaxHistoryMarkersPerTF = 150;       // Anti-clutter cap: max history markers kept per timeframe (oldest removed first)

//--- Panel
input group "=== Panel ==="
input bool            InpShowPanel        = true;            // Show the on-chart panel
input int             InpPanelX           = 14;              // Panel left position
input int             InpPanelY           = 18;              // Panel top position
input int             InpPanelWidth       = 400;             // Panel width (min 360)
input int             InpTimerSeconds     = 1;               // Panel refresh interval (seconds)

//==================================================================
//  SECTION 2: TYPES AND GLOBALS
//==================================================================

enum LEVEL_GROUP
  {
   GROUP_DAY = 0,
   GROUP_H4,
   GROUP_H1,
   GROUP_WEEK,
   GROUP_A3
  };

struct ReferenceLevel
  {
   string   id;          // PDH, PDL, PDO, PDC, H4H, H4L, H1H, H1L, A1, A2, A3
   string   label;       // human label
   string   tfTag;       // D1 / H4 / H1 / W1  (used in the alert title, e.g. H4-TS-...)
   double   price;
   int      group;       // LEVEL_GROUP
   bool     isHigh;      // true = buy-side liquidity (sweep above -> SHORT), false = sell-side (sweep below -> LONG)
   bool     sweepTarget; // true = Turtle Soup is searched on this level
   datetime levelTime;   // time of the candle that created the level
  };

struct PendingSetup
  {
   bool     active;
   int      slotIdx;          // detection timeframe slot (0=M5,1=M15,2=H1,3=H4)
   ENUM_TIMEFRAMES tf;        // detection timeframe of THIS setup
   double   entryPrice;       // close of the bar that completed the ENTRY conditions
   datetime entryTime;
   string   levelId;
   string   levelLabel;
   string   levelTfTag;
   int      levelGroup;
   double   levelPrice;
   int      direction;        // +1 = LONG (low swept), -1 = SHORT (high swept)
   double   sweepExtreme;     // highest high (short) / lowest low (long) of the sweep
   datetime sweepTime;        // time of the sweep bar
   double   refSwing;         // MSS reference swing price (pre-sweep minor swing)
   bool     closeBackDone;
   datetime closeBackTime;
   double   closeBackPrice;
   int      closeBackDelay;   // bars between sweep bar and close-back bar
   int      barsSinceSweep;
   int      barsSinceCloseBack;
   bool     mssDone;
   int      mssBarsAfter;     // bars between close-back and MSS (0 = not yet)
   bool     dispDone;
   bool     fvgDone;
   double   wickRatio;        // rejection wick ratio of the sweep candle
   double   sweepDepthPts;    // sweep depth beyond the level, in points
   bool     confluence;
   bool     inKillzone;
   string   killzoneName;
   bool     againstBias;
  };

struct SetupStats
  {
   int      totalToday;
   int      countA;
   int      countAPlus;
   int      countAPlusPlus;
   // v2.1: expired setups = close-back happened, window ended, but the
   // full ENTRY (MSS + Displacement) never completed -> NO alert, silent
   // cancel. expiredNoMSS / expiredNoDisp count WHICH condition was
   // missing; a setup missing both counts in BOTH breakdowns.
   int      expiredTotal;
   int      expiredNoMSS;
   int      expiredNoDisp;
   string   lastSetupText;
   datetime lastSetupTime;
  };

struct TFSlot
  {
   bool            enabled;
   ENUM_TIMEFRAMES tf;
   int             atrHandle;
   datetime        lastBar;
   SetupStats      stats;      // live setups of this timeframe
   SetupStats      histStats;  // historical setups of this timeframe
  };

struct SetupRecord
  {
   datetime        time;
   int             slotIdx;
   string          levelId;
   int             direction;
   int             grade;
   double          price;
   bool            hist;
  };

//--- Panel colors (same family as the source file)
const color C_BG     = C'15,19,26';
const color C_HDR    = C'27,38,56';
const color C_BORDER = C'62,76,96';
const color C_SEP    = C'42,52,68';
const color C_SEC    = C'110,160,215';
const color C_TXT    = C'205,215,228';
const color C_DIM    = C'130,145,165';
const color C_BTN    = C'40,75,120';
const color C_ON     = C'28,110,78';
const color C_OFF    = C'120,48,56';
const color C_TEST   = C'104,82,145';
const color C_WARN   = C'150,110,30';

string         gPrefix = "TS_";
string         gSymbol = "";
ReferenceLevel gLevels[11];
PendingSetup   gPending[];            // dynamic array of pending setups
SetupStats     gStats;
SetupStats     gHistStats;

TFSlot         gSlots[4];              // 0=M5, 1=M15, 2=H1, 3=H4
SetupRecord    gRecords[];             // newest setups of all TFs (for the panel list)
int            gViewSlot = -1;         // panel/marker view filter: -1 = ALL, else slot index
datetime       gLastM1Bar = 0;

bool           gTSOn;
bool           gBaleOn, gPopupOn, gSoundOn;
bool           gDayVisible = true;
bool           gH4Visible = true;
bool           gH1Visible = true;
bool           gWeekVisible = true;
bool           gKillzoneOnly;
bool           gRequireBias;
int            gMinGradeState;        // panel-cyclable copy of InpMinGrade
bool           gPanelHidden = false;
bool           gDetailsDrawn = true;

// Explicit initializers (ZeroMemory is NOT used on structs containing
// strings: MQL5 only allows it on simple POD structures).
void InitPending(PendingSetup &p)
  {
   p.active = false;
   p.slotIdx = -1;
   p.tf = PERIOD_M5;
   p.entryPrice = 0.0;
   p.entryTime = 0;
   p.levelId = "";
   p.levelLabel = "";
   p.levelTfTag = "";
   p.levelGroup = 0;
   p.levelPrice = 0.0;
   p.direction = 0;
   p.sweepExtreme = 0.0;
   p.sweepTime = 0;
   p.refSwing = 0.0;
   p.closeBackDone = false;
   p.closeBackTime = 0;
   p.closeBackPrice = 0.0;
   p.closeBackDelay = 0;
   p.barsSinceSweep = 0;
   p.barsSinceCloseBack = 0;
   p.mssDone = false;
   p.mssBarsAfter = 0;
   p.dispDone = false;
   p.fvgDone = false;
   p.wickRatio = 0.0;
   p.sweepDepthPts = 0.0;
   p.confluence = false;
   p.inKillzone = false;
   p.killzoneName = "";
   p.againstBias = false;
  }

void InitStats(SetupStats &s)
  {
   s.totalToday = 0;
   s.countA = 0;
   s.countAPlus = 0;
   s.countAPlusPlus = 0;
   s.expiredTotal = 0;
   s.expiredNoMSS = 0;
   s.expiredNoDisp = 0;
   s.lastSetupText = "none";
   s.lastSetupTime = 0;
  }

string         gStatus = "Initializing";
string         gLastAlertText = "none";
datetime       gCooldownUntil[4][11][2]; // per TF slot, per level index, per direction (0=long,1=short)

//+------------------------------------------------------------------+
//| SECTION 3: SMALL UTILITIES                                        |
//+------------------------------------------------------------------+
int SafeLineWidth(const int width)
  {
   return (int)MathMax(1, MathMin(5, width));
  }

string TFName(const ENUM_TIMEFRAMES tf)
  {
   string s = EnumToString(tf);
   if(StringFind(s, "PERIOD_") == 0) s = StringSubstr(s, 7);
   return s;
  }

int GetDigits()
  {
   return (int)SymbolInfoInteger(gSymbol, SYMBOL_DIGITS);
  }

double GetPoint()
  {
   double p = SymbolInfoDouble(gSymbol, SYMBOL_POINT);
   return (p > 0.0 ? p : _Point);
  }

// Tehran is UTC+03:30 (no daylight saving time since 2022).
datetime TehranTime()
  {
   return (datetime)(TimeGMT() + 12600);
  }

string TehranClock()
  {
   return TimeToString(TehranTime(), TIME_SECONDS);
  }

//--- New York time with US DST rule:
//--- EDT (UTC-4) from 02:00 local on the 2nd Sunday of March
//--- to 02:00 local on the 1st Sunday of November; EST (UTC-5) otherwise.
//--- Approximation is done on the GMT date, which is exact enough for
//--- killzone windows (they never start/end within the DST switch hour).
datetime NewYorkTime(const datetime gmt_time)
  {
   MqlDateTime dt;
   TimeToStruct(gmt_time, dt);
   int year = dt.year;

   // 2nd Sunday of March
   MqlDateTime m; ZeroMemory(m);
   m.year = year; m.mon = 3; m.day = 1; m.hour = 7;
   datetime mar1 = StructToTime(m);
   MqlDateTime mar1dt; TimeToStruct(mar1, mar1dt);
   int toFirstSundayMar = (7 - mar1dt.day_of_week) % 7;
   datetime dstStart = mar1 + (toFirstSundayMar + 7) * 86400; // 2nd Sunday, ~07:00 GMT

   // 1st Sunday of November
   MqlDateTime n; ZeroMemory(n);
   n.year = year; n.mon = 11; n.day = 1; n.hour = 6;
   datetime nov1 = StructToTime(n);
   MqlDateTime nov1dt; TimeToStruct(nov1, nov1dt);
   int toFirstSundayNov = (7 - nov1dt.day_of_week) % 7;
   datetime dstEnd = nov1 + toFirstSundayNov * 86400;         // 1st Sunday, ~06:00 GMT

   bool isDST = (gmt_time >= dstStart && gmt_time < dstEnd);
   int offset = isDST ? -4 * 3600 : -5 * 3600;
   return (datetime)(gmt_time + offset);
  }

string NewYorkClock()
  {
   return TimeToString(NewYorkTime(TimeGMT()), TIME_SECONDS);
  }

// Returns true if server time 'when' is inside an enabled killzone.
// Killzones are defined in New York time.
bool IsKillzone(const datetime when, string &kzName)
  {
   kzName = "";
   if(when <= 0) return false;
   // Convert server time to GMT: server GMT offset is not directly exposed,
   // so we derive it from TimeGMT vs TimeCurrent difference at runtime is
   // unreliable across ticks; instead we convert 'when' (server) to an
   // approximate GMT by using the current server-GMT difference.
   static int srvToGmt = 0;
   static bool srvInit = false;
   if(!srvInit)
     {
      srvToGmt = (int)(TimeGMT() - TimeCurrent());
      srvInit = true;
     }
   datetime gmt = (datetime)(when + srvToGmt);
   datetime ny = NewYorkTime(gmt);
   MqlDateTime dt; TimeToStruct(ny, dt);
   int mins = dt.hour * 60 + dt.min;

   if(InpUseLondonKZ     && mins >= 2 * 60  && mins < 5 * 60)  { kzName = "London KZ";    return true; }
   if(InpUseNewYorkKZ    && mins >= 7 * 60  && mins < 10 * 60) { kzName = "New York KZ";  return true; }
   if(InpUseSilverBullet && mins >= 10 * 60 && mins < 11 * 60) { kzName = "Silver Bullet"; return true; }
   if(InpUseLondonCloseKZ && mins >= 10 * 60 && mins < 12 * 60) { kzName = "London Close KZ"; return true; }
   return false;
  }

string GradeText(const int grade)
  {
   if(grade >= 2) return "A++";
   if(grade == 1) return "A+";
   return "A";
  }

color GradeColor(const int grade)
  {
   if(grade >= 2) return InpColorGradeAPlusPlus;
   if(grade == 1) return InpColorGradeAPlus;
   return InpColorGradeA;
  }

string DirectionText(const int direction)
  {
   return (direction > 0 ? "LONG" : "SHORT");
  }

string SymbolShort()
  {
   if(StringLen(InpSymbolAlias) > 0) return InpSymbolAlias;
   return gSymbol;
  }

void DeleteObjectsByPrefix(const string prefix)
  {
   int total = ObjectsTotal(0, 0, -1);
   for(int i = total - 1; i >= 0; i--)
     {
      string name = ObjectName(0, i, 0, -1);
      if(StringFind(name, prefix) == 0) ObjectDelete(0, name);
     }
  }

//==================================================================
//  SECTION 4: REFERENCE LEVELS (logic ported from the source file)
//==================================================================
void SetLevel(const int index, const string id, const string label, const string tfTag,
              const double price, const int group, const bool isHigh,
              const bool sweepTarget, const datetime levelTime)
  {
   if(index < 0 || index >= ArraySize(gLevels)) return;
   gLevels[index].id          = id;
   gLevels[index].label       = label;
   gLevels[index].tfTag       = tfTag;
   gLevels[index].price       = (price > 0.0 ? price : 0.0);
   gLevels[index].group       = group;
   gLevels[index].isHigh      = isHigh;
   gLevels[index].sweepTarget = sweepTarget;
   gLevels[index].levelTime   = levelTime;
  }

bool GetPreviousTradingDayOHLC(double &day_open, double &day_high, double &day_low, double &day_close, datetime &day_time)
  {
   day_open = 0.0; day_high = 0.0; day_low = 0.0; day_close = 0.0; day_time = 0;
   MqlRates daily[];
   ArraySetAsSeries(daily, true);
   int copied = CopyRates(gSymbol, PERIOD_D1, 0, 20, daily);
   if(copied < 2) return false;

   // Skip Saturday/Sunday daily bars; on Monday this selects Friday's completed candle.
   for(int shift = 1; shift < copied; shift++)
     {
      if(daily[shift].time <= 0) continue;
      MqlDateTime dt;
      TimeToStruct(daily[shift].time, dt);
      if(dt.day_of_week == 0 || dt.day_of_week == 6) continue;
      if(daily[shift].open <= 0.0 || daily[shift].high <= 0.0 || daily[shift].low <= 0.0 || daily[shift].close <= 0.0) continue;
      if(daily[shift].high < daily[shift].low) continue;
      day_open  = daily[shift].open;
      day_high  = daily[shift].high;
      day_low   = daily[shift].low;
      day_close = daily[shift].close;
      day_time  = daily[shift].time;
      return true;
     }
   return false;
  }

void UpdateReferenceLevels()
  {
   double o = 0.0, h = 0.0, l = 0.0, c = 0.0;
   datetime day_time = 0;
   bool day_ok = GetPreviousTradingDayOHLC(o, h, l, c, day_time);
   SetLevel(0, "PDH", "PDH - Previous Day High",  "D1", (day_ok ? h : 0.0), GROUP_DAY, true,  true, day_time);
   SetLevel(1, "PDL", "PDL - Previous Day Low",   "D1", (day_ok ? l : 0.0), GROUP_DAY, false, true, day_time);
   SetLevel(2, "PDO", "PDO - Previous Day Open",  "D1", (day_ok ? o : 0.0), GROUP_DAY, false, false, day_time);
   SetLevel(3, "PDC", "PDC - Previous Day Close", "D1", (day_ok ? c : 0.0), GROUP_DAY, true,  false, day_time);

   MqlRates h4[]; ArraySetAsSeries(h4, true);
   double h4h = 0.0, h4l = 0.0; datetime h4t = 0;
   if(CopyRates(gSymbol, PERIOD_H4, 1, 1, h4) == 1) { h4h = h4[0].high; h4l = h4[0].low; h4t = h4[0].time; }
   SetLevel(4, "H4H", "Previous closed H4 High", "H4", h4h, GROUP_H4, true,  true, h4t);
   SetLevel(5, "H4L", "Previous closed H4 Low",  "H4", h4l, GROUP_H4, false, true, h4t);

   MqlRates h1[]; ArraySetAsSeries(h1, true);
   double h1h = 0.0, h1l = 0.0; datetime h1t = 0;
   if(CopyRates(gSymbol, PERIOD_H1, 1, 1, h1) == 1) { h1h = h1[0].high; h1l = h1[0].low; h1t = h1[0].time; }
   SetLevel(6, "H1H", "Previous closed H1 High", "H1", h1h, GROUP_H1, true,  true, h1t);
   SetLevel(7, "H1L", "Previous closed H1 Low",  "H1", h1l, GROUP_H1, false, true, h1t);

   MqlRates w1[]; ArraySetAsSeries(w1, true);
   double a1 = 0.0, a2 = 0.0; datetime w1t = 0;
   if(CopyRates(gSymbol, PERIOD_W1, 1, 1, w1) == 1) { a1 = w1[0].high; a2 = w1[0].low; w1t = w1[0].time; }
   double a3 = (a1 > 0.0 && a2 > 0.0 ? (a1 + a2) * 0.5 : 0.0);
   SetLevel(8,  "A1", "A1 - Previous Week High",     "W1", a1, GROUP_WEEK, true,  true, w1t);
   SetLevel(9,  "A2", "A2 - Previous Week Low",      "W1", a2, GROUP_WEEK, false, true, w1t);
   SetLevel(10, "A3", "A3 - Previous Week Midpoint", "W1", a3, GROUP_A3,   false, false, w1t);
  }

// Levels as they were at a historical detection-TF bar time.
// The governing HTF candle is the last COMPLETED HTF candle at that moment:
// shift_of_bar + 1 on each HTF. Used only by the history scanner.
bool GetLevelsAtTime(const datetime barTime, ReferenceLevel &lv[])
  {
   ArrayResize(lv, 11);
   for(int i = 0; i < 11; i++) { lv[i].price = 0.0; lv[i].id = ""; }

   // Daily: previous completed trading day relative to barTime
   int dShift = iBarShift(gSymbol, PERIOD_D1, barTime, false);
   if(dShift < 0) return false;
   MqlRates daily[]; ArraySetAsSeries(daily, true);
   int dCopied = CopyRates(gSymbol, PERIOD_D1, dShift + 1, 10, daily);
   bool day_ok = false; double do_ = 0, dh = 0, dl = 0, dc = 0; datetime dtm = 0;
   if(dCopied >= 1)
     {
      for(int k = 0; k < dCopied; k++)
        {
         MqlDateTime sdt; TimeToStruct(daily[k].time, sdt);
         if(sdt.day_of_week == 0 || sdt.day_of_week == 6) continue;
         if(daily[k].high <= 0.0 || daily[k].low <= 0.0) continue;
         do_ = daily[k].open; dh = daily[k].high; dl = daily[k].low; dc = daily[k].close; dtm = daily[k].time;
         day_ok = true; break;
        }
     }

   int h4Shift = iBarShift(gSymbol, PERIOD_H4, barTime, false);
   int h1Shift = iBarShift(gSymbol, PERIOD_H1, barTime, false);
   int w1Shift = iBarShift(gSymbol, PERIOD_W1, barTime, false);
   if(h4Shift < 0 || h1Shift < 0 || w1Shift < 0) return false;

   MqlRates one[]; ArraySetAsSeries(one, true);
   double h4h = 0, h4l = 0, h1h = 0, h1l = 0, a1 = 0, a2 = 0;
   datetime h4t = 0, h1t = 0, w1t = 0;
   if(CopyRates(gSymbol, PERIOD_H4, h4Shift + 1, 1, one) == 1) { h4h = one[0].high; h4l = one[0].low; h4t = one[0].time; }
   if(CopyRates(gSymbol, PERIOD_H1, h1Shift + 1, 1, one) == 1) { h1h = one[0].high; h1l = one[0].low; h1t = one[0].time; }
   if(CopyRates(gSymbol, PERIOD_W1, w1Shift + 1, 1, one) == 1) { a1 = one[0].high; a2 = one[0].low; w1t = one[0].time; }
   double a3 = (a1 > 0.0 && a2 > 0.0 ? (a1 + a2) * 0.5 : 0.0);

   lv[0].id="PDH"; lv[0].label="PDH - Previous Day High";  lv[0].tfTag="D1"; lv[0].price=(day_ok?dh:0.0); lv[0].group=GROUP_DAY; lv[0].isHigh=true;  lv[0].sweepTarget=true; lv[0].levelTime=dtm;
   lv[1].id="PDL"; lv[1].label="PDL - Previous Day Low";   lv[1].tfTag="D1"; lv[1].price=(day_ok?dl:0.0); lv[1].group=GROUP_DAY; lv[1].isHigh=false; lv[1].sweepTarget=true; lv[1].levelTime=dtm;
   lv[2].id="PDO"; lv[2].label="PDO - Previous Day Open";  lv[2].tfTag="D1"; lv[2].price=(day_ok?do_:0.0); lv[2].group=GROUP_DAY; lv[2].isHigh=false; lv[2].sweepTarget=false; lv[2].levelTime=dtm;
   lv[3].id="PDC"; lv[3].label="PDC - Previous Day Close"; lv[3].tfTag="D1"; lv[3].price=(day_ok?dc:0.0); lv[3].group=GROUP_DAY; lv[3].isHigh=true;  lv[3].sweepTarget=false; lv[3].levelTime=dtm;
   lv[4].id="H4H"; lv[4].label="Previous closed H4 High";  lv[4].tfTag="H4"; lv[4].price=h4h; lv[4].group=GROUP_H4; lv[4].isHigh=true;  lv[4].sweepTarget=true; lv[4].levelTime=h4t;
   lv[5].id="H4L"; lv[5].label="Previous closed H4 Low";   lv[5].tfTag="H4"; lv[5].price=h4l; lv[5].group=GROUP_H4; lv[5].isHigh=false; lv[5].sweepTarget=true; lv[5].levelTime=h4t;
   lv[6].id="H1H"; lv[6].label="Previous closed H1 High";  lv[6].tfTag="H1"; lv[6].price=h1h; lv[6].group=GROUP_H1; lv[6].isHigh=true;  lv[6].sweepTarget=true; lv[6].levelTime=h1t;
   lv[7].id="H1L"; lv[7].label="Previous closed H1 Low";   lv[7].tfTag="H1"; lv[7].price=h1l; lv[7].group=GROUP_H1; lv[7].isHigh=false; lv[7].sweepTarget=true; lv[7].levelTime=h1t;
   lv[8].id="A1";  lv[8].label="A1 - Previous Week High";     lv[8].tfTag="W1"; lv[8].price=a1; lv[8].group=GROUP_WEEK; lv[8].isHigh=true;  lv[8].sweepTarget=true; lv[8].levelTime=w1t;
   lv[9].id="A2";  lv[9].label="A2 - Previous Week Low";      lv[9].tfTag="W1"; lv[9].price=a2; lv[9].group=GROUP_WEEK; lv[9].isHigh=false; lv[9].sweepTarget=true; lv[9].levelTime=w1t;
   lv[10].id="A3"; lv[10].label="A3 - Previous Week Midpoint"; lv[10].tfTag="W1"; lv[10].price=a3; lv[10].group=GROUP_A3; lv[10].isHigh=false; lv[10].sweepTarget=false; lv[10].levelTime=w1t;
   return true;
  }

color LevelColor(const int group)
  {
   switch(group)
     {
      case GROUP_DAY:  return InpDayLineColor;
      case GROUP_H4:   return InpH4LineColor;
      case GROUP_H1:   return InpH1LineColor;
      case GROUP_WEEK: return InpWeeklyLineColor;
      case GROUP_A3:   return InpA3LineColor;
     }
   return clrWhite;
  }

ENUM_LINE_STYLE LevelStyle(const int group)
  {
   switch(group)
     {
      case GROUP_DAY:  return InpDayLineStyle;
      case GROUP_H4:   return InpH4LineStyle;
      case GROUP_H1:   return InpH1LineStyle;
      case GROUP_WEEK: return InpWeeklyLineStyle;
      case GROUP_A3:   return InpA3LineStyle;
     }
   return STYLE_SOLID;
  }

int LevelWidth(const int group)
  {
   switch(group)
     {
      case GROUP_DAY:  return SafeLineWidth(InpDayLineWidth);
      case GROUP_H4:   return SafeLineWidth(InpH4LineWidth);
      case GROUP_H1:   return SafeLineWidth(InpH1LineWidth);
      case GROUP_WEEK: return SafeLineWidth(InpWeeklyLineWidth);
      case GROUP_A3:   return SafeLineWidth(InpA3LineWidth);
     }
   return 1;
  }

bool IsLevelGroupVisible(const int group)
  {
   switch(group)
     {
      case GROUP_DAY:  return gDayVisible;
      case GROUP_H4:   return gH4Visible;
      case GROUP_H1:   return gH1Visible;
      case GROUP_WEEK:
      case GROUP_A3:   return gWeekVisible;
     }
   return true;
  }

string LevelEmoji(const int group)
  {
   // Plain-text tags are used (not emoji) so the Bale message stays
   // identical on every terminal font / encoding.
   switch(group)
     {
      case GROUP_DAY:  return "[D1]";
      case GROUP_H4:   return "[H4]";
      case GROUP_H1:   return "[H1]";
      case GROUP_WEEK:
      case GROUP_A3:   return "[W1]";
     }
   return "[LVL]";
  }

void DrawOneLevel(const ReferenceLevel &level)
  {
   string line_name = gPrefix + "LVL_" + level.id;
   string text_name = gPrefix + "LVL_" + level.id + "_TEXT";
   if(!IsLevelGroupVisible(level.group) || level.price <= 0.0)
     {
      ObjectDelete(0, line_name);
      ObjectDelete(0, text_name);
      return;
     }

   if(ObjectFind(0, line_name) < 0) ObjectCreate(0, line_name, OBJ_HLINE, 0, 0, level.price);
   ObjectSetDouble(0, line_name, OBJPROP_PRICE, level.price);
   ObjectSetInteger(0, line_name, OBJPROP_COLOR, LevelColor(level.group));
   ObjectSetInteger(0, line_name, OBJPROP_STYLE, LevelStyle(level.group));
   ObjectSetInteger(0, line_name, OBJPROP_WIDTH, LevelWidth(level.group));
   ObjectSetString(0, line_name, OBJPROP_TEXT, level.label);
   ObjectSetInteger(0, line_name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, line_name, OBJPROP_HIDDEN, true);

   datetime label_time = iTime(gSymbol, (ENUM_TIMEFRAMES)_Period, 0);
   if(label_time <= 0) label_time = TimeCurrent();
   if(ObjectFind(0, text_name) < 0) ObjectCreate(0, text_name, OBJ_TEXT, 0, label_time, level.price);
   else ObjectMove(0, text_name, 0, label_time, level.price);
   string tag = level.id + (level.sweepTarget ? "  " : " (ref)  ") + DoubleToString(level.price, GetDigits());
   ObjectSetString(0, text_name, OBJPROP_TEXT, tag);
   ObjectSetString(0, text_name, OBJPROP_FONT, "Arial Bold");
   ObjectSetInteger(0, text_name, OBJPROP_FONTSIZE, 8);
   ObjectSetInteger(0, text_name, OBJPROP_COLOR, LevelColor(level.group));
   ObjectSetInteger(0, text_name, OBJPROP_ANCHOR, ANCHOR_LEFT);
   ObjectSetInteger(0, text_name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, text_name, OBJPROP_HIDDEN, true);
  }

void DrawReferenceLevels()
  {
   for(int i = 0; i < ArraySize(gLevels); i++) DrawOneLevel(gLevels[i]);
  }

//==================================================================
//  SECTION 5: INDICATOR (ATR) AND RATE HELPERS
//==================================================================
bool GetATRValue(const int slotIdx, const int shift, double &value)
  {
   value = 0.0;
   if(slotIdx < 0 || slotIdx >= 4) return false;
   if(gSlots[slotIdx].atrHandle == INVALID_HANDLE) return false;
   int gAtrHandle = gSlots[slotIdx].atrHandle;
   double buf[];
   ArraySetAsSeries(buf, true);
   if(CopyBuffer(gAtrHandle, 0, shift, 1, buf) < 1) return false;
   if(buf[0] <= 0.0 || buf[0] == EMPTY_VALUE) return false;
   value = buf[0];
   return true;
  }

// Copies detection-TF rates as series (shift 0 = current forming bar).
// Returns number of bars copied.
int LoadDetectRates(const ENUM_TIMEFRAMES tf, MqlRates &rates[], const int count)
  {
   ArraySetAsSeries(rates, true);
   int copied = CopyRates(gSymbol, tf, 0, count, rates);
   return copied;
  }

void AddRecord(const datetime when, const int slotIdx, const string levelId,
               const int direction, const int grade, const double price, const bool hist)
  {
   int n = ArraySize(gRecords);
   ArrayResize(gRecords, n + 1);
   gRecords[n].time = when;
   gRecords[n].slotIdx = slotIdx;
   gRecords[n].levelId = levelId;
   gRecords[n].direction = direction;
   gRecords[n].grade = grade;
   gRecords[n].price = price;
   gRecords[n].hist = hist;
   if(n + 1 > 200)
     {
      for(int i = 1; i < n + 1; i++) gRecords[i - 1] = gRecords[i];
      ArrayResize(gRecords, 200);
     }
  }

// Shows/hides setup markers by the panel timeframe view filter.
void ApplyMarkerVisibility()
  {
   string viewTag = "";
   if(gViewSlot >= 0) viewTag = "_" + TFName(gSlots[gViewSlot].tf) + "_";
   int total = ObjectsTotal(0, 0, -1);
   for(int i = 0; i < total; i++)
     {
      string nm = ObjectName(0, i, 0, -1);
      if(StringFind(nm, gPrefix + "SETUP_") != 0) continue;
      long vis = (long)OBJ_ALL_PERIODS;
      if(viewTag != "" && StringFind(nm, viewTag) < 0) vis = (long)OBJ_NO_PERIODS;
      ObjectSetInteger(0, nm, OBJPROP_TIMEFRAMES, vis);
     }
  }

// Daily bias, mechanical definition (documented assumption):
// previous completed trading day close vs open.
// +1 bullish, -1 bearish, 0 unknown.
int GetDailyBias()
  {
   double o = 0, h = 0, l = 0, c = 0; datetime t = 0;
   if(!GetPreviousTradingDayOHLC(o, h, l, c, t)) return 0;
   if(c > o) return 1;
   if(c < o) return -1;
   return 0;
  }

// For a SHORT setup (high swept) the ICT manipulation rule wants a BEARISH
// daily bias (sweep up = manipulation before distribution down).
// For a LONG setup (low swept) it wants a BULLISH daily bias.
// 'direction' here is the SETUP direction (+1 long, -1 short).
bool IsAgainstBiasLogic(const int direction)
  {
   int bias = GetDailyBias();
   if(bias == 0) return false;
   if(direction < 0 && bias < 0) return true;
   if(direction > 0 && bias > 0) return true;
   return false;
  }

//==================================================================
//  SECTION 6: BALE / NOTIFICATIONS (ported from the source file)
//==================================================================
string UrlEncode(const string text)
  {
   uchar src[];
   StringToCharArray(text, src, 0, WHOLE_ARRAY, CP_UTF8);
   string out = "";
   for(int i = 0; i < ArraySize(src); i++)
     {
      int c = src[i];
      if(c == 0) break;
      bool safe = ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') ||
                   c == '-' || c == '_' || c == '.' || c == '~');
      if(safe) out += CharToString((uchar)c);
      else out += StringFormat("%%%02X", c);
     }
   return out;
  }

bool SendBale(const string msg)
  {
   if(StringLen(InpBaleBotToken) < 20 || StringLen(InpBaleChatID) < 3)
     {
      Print("TurtleSoup: Bale token/chat id not configured.");
      gStatus = "Bale credentials missing";
      return false;
     }

   string url  = "https://tapi.bale.ai/bot" + InpBaleBotToken + "/sendMessage";
   string body = "chat_id=" + UrlEncode(InpBaleChatID) + "&text=" + UrlEncode(msg);
   char post[], result[];
   string hdr = "Content-Type: application/x-www-form-urlencoded\r\n", rh = "";
   int len = StringToCharArray(body, post, 0, WHOLE_ARRAY, CP_UTF8);
   if(len > 0) ArrayResize(post, len - 1);

   ResetLastError();
   int code = WebRequest("POST", url, hdr, (int)MathMax(1000, InpBaleTimeoutMs), post, result, rh);
   int err = GetLastError();

   if(code == -1)
     {
      Print("TurtleSoup: WebRequest error ", err,
            " | Add https://tapi.bale.ai in Tools -> Options -> Expert Advisors -> Allow WebRequest.");
      gStatus = "WebRequest not allowed";
      return false;
     }
   if(code != 200)
     {
      PrintFormat("TurtleSoup: Bale HTTP=%d resp=%s", code, CharArrayToString(result));
      gStatus = "Bale HTTP " + IntegerToString(code);
      return false;
     }
   return true;
  }

void SendNotice(const string message, const bool isTest = false)
  {
   string full = message + "\nTehran: " + TehranClock() + " | NY: " + NewYorkClock();
   bool any = false;

   if(InpLogAlerts) Print("[TurtleSoup] ", full);

   if(gBaleOn)
     {
      any = true;
      if(!SendBale(full)) Print("TurtleSoup: Bale alert FAILED.");
     }
   if(gPopupOn)
     {
      any = true;
      Alert(full);
     }
   if(gSoundOn && StringLen(InpAlertSound) > 0)
     {
      any = true;
      ResetLastError();
      if(!PlaySound(InpAlertSound))
         Print("TurtleSoup: Could not play sound file: ", InpAlertSound, " | Error: ", GetLastError());
     }
   if(InpPushNotifications)
     {
      any = true;
      ResetLastError();
      if(!SendNotification(StringSubstr(full, 0, 250)))
         Print("TurtleSoup: SendNotification failed. Error=", GetLastError());
     }
   if(!any && !isTest)
     {
      gStatus = "All alert channels are OFF";
      Print("TurtleSoup: all alert channels are OFF.");
     }
  }

//==================================================================
//  SECTION 7: TURTLE SOUP SCORING
//==================================================================
// Score points (documented, mechanical):
//   base close-back inside                      = grade A baseline
//   +1 displacement candle in the window
//   +1 MSS confirmed in the window
//   +1 inside a killzone
//   +1 rejection-wick ratio >= InpWickRatioMin on the sweep candle
//   +1 confluence (another sweep level within InpConfluenceATR x ATR)
//   +1 FVG created in the window
//   +1 sweep direction matches the ICT manipulation-vs-bias logic
// Grade: points<=1 -> A | 2..3 -> A+ | >=4 -> A++
int ComputeScore(const PendingSetup &p, int &points)
  {
   points = 0;
   if(p.dispDone)     points++;
   if(p.mssDone)      points++;
   if(p.inKillzone)   points++;
   if(p.wickRatio >= InpWickRatioMin) points++;
   if(p.confluence)   points++;
   if(p.fvgDone)      points++;
   if(p.againstBias)  points++;
   if(points >= 4) return 2;
   if(points >= 2) return 1;
   return 0;
  }

bool CheckConfluence(const ReferenceLevel &lv[], const int selfIdx, const double levelPrice, const double atr)
  {
   if(atr <= 0.0) return false;
   double dist = InpConfluenceATR * atr;
   for(int i = 0; i < ArraySize(lv); i++)
     {
      if(i == selfIdx) continue;
      if(!lv[i].sweepTarget) continue;
      if(lv[i].price <= 0.0) continue;
      if(MathAbs(lv[i].price - levelPrice) <= dist && MathAbs(lv[i].price - levelPrice) > GetPoint() * 0.5)
         return true;
     }
   return false;
  }

// Opposite-side reference target for the alert text (informational only):
// for SHORT: nearest level BELOW the entry reference; for LONG: nearest ABOVE.
bool FindOppositeTarget(const int direction, const double fromPrice, string &tgtId, double &tgtPrice)
  {
   tgtId = ""; tgtPrice = 0.0;
   double bestDist = DBL_MAX;
   for(int i = 0; i < ArraySize(gLevels); i++)
     {
      if(gLevels[i].price <= 0.0) continue;
      double d = (direction < 0) ? (fromPrice - gLevels[i].price) : (gLevels[i].price - fromPrice);
      if(d > 0.0 && d < bestDist) { bestDist = d; tgtId = gLevels[i].id; tgtPrice = gLevels[i].price; }
     }
   return (tgtId != "");
  }

//==================================================================
//  SECTION 8: PENDING SETUP STATE MACHINE (live, closed candles)
//==================================================================
int FindPending(const string levelId, const int slotIdx)
  {
   for(int i = 0; i < ArraySize(gPending); i++)
      if(gPending[i].active && gPending[i].levelId == levelId && gPending[i].slotIdx == slotIdx) return i;
   return -1;
  }

int FindPendingAny(const string levelId)
  {
   for(int i = 0; i < ArraySize(gPending); i++)
      if(gPending[i].active && gPending[i].levelId == levelId) return i;
   return -1;
  }

void RemovePending(const int idx)
  {
   int n = ArraySize(gPending);
   if(idx < 0 || idx >= n) return;
   for(int i = idx + 1; i < n; i++) gPending[i - 1] = gPending[i];
   ArrayResize(gPending, n - 1);
  }

int LevelIndexById(const string id)
  {
   for(int i = 0; i < ArraySize(gLevels); i++)
      if(gLevels[i].id == id) return i;
   return -1;
  }

bool InCooldown(const int slotIdx, const int levelIdx, const int direction)
  {
   if(slotIdx < 0 || slotIdx >= 4) return false;
   if(levelIdx < 0 || levelIdx >= 11) return false;
   int slot = (direction > 0 ? 0 : 1);
   return (gCooldownUntil[slotIdx][levelIdx][slot] > TimeCurrent());
  }

void SetCooldown(const int slotIdx, const int levelIdx, const int direction)
  {
   if(slotIdx < 0 || slotIdx >= 4) return;
   if(levelIdx < 0 || levelIdx >= 11) return;
   int slot = (direction > 0 ? 0 : 1);
   gCooldownUntil[slotIdx][levelIdx][slot] = TimeCurrent() + InpSetupCooldownMin * 60;
  }

// Draws the setup marker at the entry bar (v2.3, Rez's visual choice):
// NO colored boxes. Instead, the SWEPT LEVEL itself is redrawn as a short
// DASHED segment at the level price, extended a few bars to each side of
// the entry bar - so it is visible that "a level was here and it got
// Turtle-Souped". Plus a bold arrow and a compact label with the grade.
// All objects share the SETUP_<TF>_ name so the panel timeframe switch
// shows/hides them together. Returns the base object name ("" on failure)
// so the history scanner can enforce the anti-clutter cap.
string MarkSetupOnChart(const datetime when, const double price, const int direction,
                        const int grade, const string levelId, const bool historical, const int slotIdx,
                        const double atrVal, const double levelPrice, const int levelGroup)
  {
   string suffix = (historical ? "_H" : "_L");
   string tfTag = (slotIdx >= 0 && slotIdx < 4) ? TFName(gSlots[slotIdx].tf) : "NA";
   string name = gPrefix + "SETUP_" + tfTag + "_" + levelId + "_" + IntegerToString((long)when) + suffix;
   if(ObjectFind(0, name) >= 0) return "";
   double pt = GetPoint();
   color gcol = GradeColor(grade);
   bool hideIt = (gViewSlot >= 0 && slotIdx != gViewSlot);
   int tfSec = (slotIdx >= 0 && slotIdx < 4) ? PeriodSeconds(gSlots[slotIdx].tf) : PeriodSeconds(PERIOD_M5);
   if(tfSec <= 0) tfSec = 300;
   double offset = MathMax(0.30 * atrVal, 25.0 * pt) + 30.0 * pt;
   double y = (direction > 0) ? (price - offset) : (price + offset);
   int digits = GetDigits();

   string tooltip = StringFormat("%s-TS-%s-%s Setup\nLevel: %s @ %s\nEntry (signal close): %s @ %s\nDirection: %s",
                                 tfTag, SymbolShort(), GradeText(grade), levelId,
                                 DoubleToString(levelPrice, digits),
                                 DoubleToString(price, digits), TimeToString(when, TIME_DATE | TIME_MINUTES),
                                 (direction > 0 ? "LONG" : "SHORT"));

   //--- the swept level as a short dashed segment (pattern: segment, not box)
   if(levelPrice > 0.0)
     {
      string sname = name + "_SEG";
      int ext = (int)MathMax(1, InpSegExtendBars);
      datetime t1 = when - (datetime)(ext * tfSec);
      datetime t2 = when + (datetime)(ext * tfSec);
      if(ObjectCreate(0, sname, OBJ_TREND, 0, t1, levelPrice, t2, levelPrice))
        {
         ObjectSetInteger(0, sname, OBJPROP_COLOR, LevelColor(levelGroup));
         ObjectSetInteger(0, sname, OBJPROP_STYLE, STYLE_DASH);
         ObjectSetInteger(0, sname, OBJPROP_WIDTH, (grade >= 2 ? 2 : 1));
         ObjectSetInteger(0, sname, OBJPROP_RAY_LEFT, false);
         ObjectSetInteger(0, sname, OBJPROP_RAY_RIGHT, false);
         ObjectSetInteger(0, sname, OBJPROP_BACK, false);
         ObjectSetString(0, sname, OBJPROP_TOOLTIP, tooltip);
         ObjectSetInteger(0, sname, OBJPROP_SELECTABLE, false);
         ObjectSetInteger(0, sname, OBJPROP_HIDDEN, true);
         if(hideIt) ObjectSetInteger(0, sname, OBJPROP_TIMEFRAMES, (long)OBJ_NO_PERIODS);
        }
     }

   //--- arrow at the entry
   if(!ObjectCreate(0, name, OBJ_ARROW, 0, when, y)) return "";
   ObjectSetInteger(0, name, OBJPROP_ARROWCODE, (direction > 0 ? 233 : 234));
   ObjectSetInteger(0, name, OBJPROP_COLOR, gcol);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, (grade >= 2 ? 4 : 3));
   ObjectSetString(0, name, OBJPROP_TOOLTIP, tooltip);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
   if(hideIt) ObjectSetInteger(0, name, OBJPROP_TIMEFRAMES, (long)OBJ_NO_PERIODS);

   //--- compact label: setup name + direction + grade + level
   string tname = name + "_T";
   double ly = y + (direction > 0 ? -offset * 0.7 : offset * 0.7);
   if(ObjectCreate(0, tname, OBJ_TEXT, 0, when, ly))
     {
      string label = tfTag + " TS " + (direction > 0 ? "LONG" : "SHORT") +
                     "  " + GradeText(grade) + "  | " + levelId + (historical ? "  [30d]" : "");
      ObjectSetString(0, tname, OBJPROP_TEXT, label);
      ObjectSetString(0, tname, OBJPROP_FONT, "Arial Bold");
      ObjectSetInteger(0, tname, OBJPROP_FONTSIZE, (grade >= 2 ? 10 : 9));
      ObjectSetInteger(0, tname, OBJPROP_COLOR, gcol);
      ObjectSetInteger(0, tname, OBJPROP_ANCHOR, (direction > 0 ? ANCHOR_UPPER : ANCHOR_LOWER));
      ObjectSetString(0, tname, OBJPROP_TOOLTIP, tooltip);
      ObjectSetInteger(0, tname, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, tname, OBJPROP_HIDDEN, true);
      if(hideIt) ObjectSetInteger(0, tname, OBJPROP_TIMEFRAMES, (long)OBJ_NO_PERIODS);
     }
   return name;
  }

void RegisterSetupStats(SetupStats &stats, const int grade, const string shortText, const datetime when)
  {
   MqlDateTime nowDt, whenDt;
   TimeToStruct(TimeCurrent(), nowDt);
   TimeToStruct(when, whenDt);
   if(nowDt.day == whenDt.day && nowDt.mon == whenDt.mon && nowDt.year == whenDt.year)
      stats.totalToday++;
   if(grade >= 2)      stats.countAPlusPlus++;
   else if(grade == 1) stats.countAPlus++;
   else                stats.countA++;
   stats.lastSetupText = shortText;
   stats.lastSetupTime = when;
  }

// Builds and sends the ONE coherent alert message for a confirmed setup.
void FireSetupAlert(PendingSetup &p, const double atr)
  {
   int points = 0;
   int grade = ComputeScore(p, points);
   int digits = GetDigits();
   double pt = GetPoint();

   //--- Hard filters evaluated at fire time
   if(grade < gMinGradeState)
     {
      gStatus = "TS " + p.levelId + " skipped: grade " + GradeText(grade) + " below filter";
      return;
     }
   if(gKillzoneOnly && !p.inKillzone)
     {
      gStatus = "TS " + p.levelId + " skipped: outside killzone (KZ-only ON)";
      return;
     }
   if(gRequireBias && !p.againstBias)
     {
      gStatus = "TS " + p.levelId + " skipped: bias filter";
      return;
     }

   int levelIdx = LevelIndexById(p.levelId);
   if(InCooldown(p.slotIdx, levelIdx, p.direction))
     {
      gStatus = "TS " + p.levelId + " skipped: cooldown";
      return;
     }
   SetCooldown(p.slotIdx, levelIdx, p.direction);

   string title = TFName(p.tf) + "-TS-" + SymbolShort() + "-" + GradeText(grade) + " Setup";
   string dirLine = (p.direction < 0)
      ? "Direction: SHORT  (Buy-Side Liquidity sweep)"
      : "Direction: LONG  (Sell-Side Liquidity sweep)";

   string tgtId = ""; double tgtPrice = 0.0;
   bool hasTgt = FindOppositeTarget(p.direction, p.closeBackPrice, tgtId, tgtPrice);

   string msg = "";
   msg += "TURTLE SOUP  " + title + "\n";
   msg += "--------------------------------\n";
   msg += dirLine + "\n";
   msg += "Symbol: " + gSymbol + " | Entry TF: " + TFName(p.tf) + " | Level TF: " + p.levelTfTag + "\n";
   msg += StringFormat("ENTRY (signal close): %s @ %s\n",
                       DoubleToString(p.entryPrice, digits), TimeToString(p.entryTime, TIME_DATE | TIME_MINUTES));
   msg += LevelEmoji(p.levelGroup) + " Level: " + p.levelLabel + " @ " + DoubleToString(p.levelPrice, digits) + "\n";
   msg += StringFormat("Sweep extreme: %s | Depth: %.0f pts | Wick ratio: %.0f%%\n",
                       DoubleToString(p.sweepExtreme, digits), p.sweepDepthPts, p.wickRatio * 100.0);
   msg += StringFormat("Close-back: %s (%d bar%s after sweep)\n",
                       DoubleToString(p.closeBackPrice, digits),
                       p.closeBackDelay, (p.closeBackDelay == 1 ? "" : "s"));
   msg += StringFormat("MSS: %s | Displacement: %s | FVG: %s\n",
                       (p.mssDone ? "YES (" + IntegerToString(p.mssBarsAfter) + " bars after close-back)" : "NO"),
                       (p.dispDone ? "YES" : "NO"), (p.fvgDone ? "YES" : "NO"));
   msg += StringFormat("Killzone: %s | Confluence: %s | Bias logic: %s\n",
                       (p.inKillzone ? p.killzoneName : "outside"),
                       (p.confluence ? "YES" : "NO"),
                       (p.againstBias ? "MATCH" : "no match"));
   msg += StringFormat("Score: %d pts -> Grade %s\n", points, GradeText(grade));
   msg += StringFormat("Invalidation (info only): %s %s\n",
                       (p.direction < 0 ? "above" : "below"), DoubleToString(p.sweepExtreme, digits));
   if(hasTgt)
      msg += "Nearest opposite level (info only): " + tgtId + " @ " + DoubleToString(tgtPrice, digits) + "\n";
   msg += "Sweep time: " + TimeToString(p.sweepTime, TIME_DATE | TIME_MINUTES);

   string shortText = title + " | " + p.levelId + " @ " + DoubleToString(p.levelPrice, digits);
   gLastAlertText = TimeToString(TimeCurrent(), TIME_SECONDS) + "  " + shortText;
   RegisterSetupStats(gStats, grade, shortText, TimeCurrent());
   if(p.slotIdx >= 0 && p.slotIdx < 4)
      RegisterSetupStats(gSlots[p.slotIdx].stats, grade, shortText, TimeCurrent());
   AddRecord(TimeCurrent(), p.slotIdx, p.levelId, p.direction, grade, p.levelPrice, false);
   MarkSetupOnChart(p.entryTime, p.entryPrice, p.direction, grade, p.levelId, false, p.slotIdx, atr, p.levelPrice, p.levelGroup);
   SendNotice(msg);
   gStatus = "Alert sent: " + shortText;
  }

// Evaluates ONE newly closed detection-TF bar (shift 1) plus the window
// bars behind it. All decisions use closed candles only (no lookahead).
void ProcessNewDetectBar(const int slotIdx)
  {
   if(!gTSOn) return;
   if(slotIdx < 0 || slotIdx >= 4 || !gSlots[slotIdx].enabled) return;
   ENUM_TIMEFRAMES tf = gSlots[slotIdx].tf;
   int need = InpSwingLookback + InpMSSWindowBars + InpConfirmBars + 12;
   MqlRates rates[];
   int copied = LoadDetectRates(tf, rates, need + 2);
   if(copied < need) return;

   double atr = 0.0;
   if(!GetATRValue(slotIdx, 1, atr) || atr <= 0.0) return;
   double pt = GetPoint();
   double minSweep = MathMax(InpMinSweepATR * atr, InpMinSweepPoints * pt);
   double maxSweep = InpMaxSweepATR * atr;
   double maxCloseBeyond = InpMaxCloseBeyondATR * atr;

   // The bar we evaluate as "new" is shift 1 (last closed).
   MqlRates bar = rates[1];

   //---------------------------------------------------------------
   // STEP A: advance / resolve existing pending setups with this bar
   //---------------------------------------------------------------
   for(int pi = ArraySize(gPending) - 1; pi >= 0; pi--)
     {
      PendingSetup p = gPending[pi];
      if(p.slotIdx != slotIdx) continue; // each timeframe has its OWN state machine
      if(bar.time <= p.sweepTime && !p.closeBackDone) continue; // same bar as sweep, already handled at creation

      p.barsSinceSweep++;

      // Deeper sweep updates the extreme (still the same raid event).
      if(p.direction < 0 && bar.high > p.sweepExtreme) p.sweepExtreme = bar.high;
      if(p.direction > 0 && bar.low  < p.sweepExtreme) p.sweepExtreme = bar.low;

      // Breakout acceptance cancels the setup BEFORE close-back:
      // a close far beyond the level means the breakout is being accepted.
      if(!p.closeBackDone)
        {
         bool accepted = false;
         if(p.direction < 0 && bar.close > p.levelPrice + maxCloseBeyond) accepted = true;
         if(p.direction > 0 && bar.close < p.levelPrice - maxCloseBeyond) accepted = true;
         if(accepted)
           {
            RemovePending(pi);
            continue;
           }
        }

      // Close-back detection
      if(!p.closeBackDone)
        {
         bool back = false;
         if(p.direction < 0 && bar.close < p.levelPrice) back = true;
         if(p.direction > 0 && bar.close > p.levelPrice) back = true;
         if(back)
           {
            p.closeBackDone   = true;
            p.closeBackTime   = bar.time;
            p.closeBackPrice  = bar.close;
            p.closeBackDelay  = p.barsSinceSweep;
            p.barsSinceCloseBack = 0;
           }
         else if(p.barsSinceSweep > InpConfirmBars)
           {
            // 2-bar rule window expired without a close-back: no Turtle Soup.
            RemovePending(pi);
            continue;
           }
        }
      else
        {
         p.barsSinceCloseBack++;
        }

      if(p.closeBackDone)
        {
         // Displacement check on this bar (reversal direction)
         double body  = MathAbs(bar.close - bar.open);
         double range = bar.high - bar.low;
         if(range > 0.0 && body / range >= InpDispBodyRatio && body >= InpDispATRMult * atr)
           {
            if(p.direction < 0 && bar.close < bar.open) p.dispDone = true;
            if(p.direction > 0 && bar.close > bar.open) p.dispDone = true;
           }

         // FVG check (3-candle gap) ending on this bar:
         // bearish FVG: bar.low of (shift+2 in window terms) ... we use the
         // two bars before 'bar' from the rates array: rates[2], rates[3]
         // relative to the moment 'bar' was shift 1. For bars after the
         // first evaluation we approximate with the same 3-bar pattern on
         // the current bar and rates[2]/rates[3] only on its first pass;
         // later passes reuse rates[1..3] which are the newest 3 bars.
         if(!p.fvgDone)
           {
            // ICT FVG orientation (3 newest closed bars):
            // Bearish FVG: high of newest bar < low of bar 2 bars older (gap DOWN).
            // Bullish FVG: low  of newest bar > high of bar 2 bars older (gap UP).
            MqlRates b0 = rates[1], b2 = rates[3];
            if(p.direction < 0 && b0.high < b2.low)  p.fvgDone = true;
            if(p.direction > 0 && b0.low  > b2.high) p.fvgDone = true;
           }

         // MSS check: close beyond the pre-sweep reference swing
         if(!p.mssDone)
           {
            if(p.direction < 0 && bar.close < p.refSwing) { p.mssDone = true; p.mssBarsAfter = p.barsSinceCloseBack; }
            if(p.direction > 0 && bar.close > p.refSwing) { p.mssDone = true; p.mssBarsAfter = p.barsSinceCloseBack; }
           }

         // ENTRY-ONLY RULE (Rez, v2): an alert is sent ONLY at the entry
         // moment = close-back DONE + MSS DONE + Displacement DONE.
         // Anything less is NOT an entry and produces NO alert.
         if(p.mssDone && p.dispDone)
           {
            p.entryPrice = bar.close;
            p.entryTime  = bar.time;
            gPending[pi] = p; // persist flags before firing
            FireSetupAlert(p, atr);
            RemovePending(pi);
            continue;
           }
         if(p.barsSinceCloseBack >= InpMSSWindowBars)
           {
            // Window expired without the full entry conditions: no alert.
            // v2.1: count it per timeframe (and globally) so the miss is
            // visible on the panel instead of only in the status line.
            gSlots[slotIdx].stats.expiredTotal++;
            gStats.expiredTotal++;
            if(!p.mssDone)  { gSlots[slotIdx].stats.expiredNoMSS++;  gStats.expiredNoMSS++;  }
            if(!p.dispDone) { gSlots[slotIdx].stats.expiredNoDisp++; gStats.expiredNoDisp++; }
            gStatus = "TS " + p.levelId + " (" + TFName(tf) + ") expired - no entry (MSS/Disp missing)";
            RemovePending(pi);
            continue;
           }
        }

      gPending[pi] = p; // persist mutations
     }

   //---------------------------------------------------------------
   // STEP B: is THIS bar a new sweep bar on any level?
   //---------------------------------------------------------------
   for(int li = 0; li < ArraySize(gLevels); li++)
     {
      ReferenceLevel lv = gLevels[li];
      if(!lv.sweepTarget || lv.price <= 0.0) continue;
      if(!IsLevelGroupVisible(lv.group)) continue;
      if(FindPending(lv.id, slotIdx) >= 0) continue;

      int direction = 0;
      double depth = 0.0;
      if(lv.isHigh && bar.high > lv.price)  { direction = -1; depth = bar.high - lv.price; }
      if(!lv.isHigh && bar.low < lv.price)  { direction = 1;  depth = lv.price - bar.low; }
      if(direction == 0) continue;
      if(depth < minSweep) continue;   // poke too small: not a raid
      if(depth > maxSweep) continue;   // poke too deep: runaway, not a raid

      // If this bar CLOSED far beyond the level, the breakout is accepted
      // on bar 1 already: no pending is created.
      if(direction < 0 && bar.close > lv.price + maxCloseBeyond) continue;
      if(direction > 0 && bar.close < lv.price - maxCloseBeyond) continue;

      if(InCooldown(slotIdx, li, direction)) continue;

      // Build the pending setup
      PendingSetup np;
      InitPending(np);
      np.active       = true;
      np.slotIdx      = slotIdx;
      np.tf           = tf;
      np.levelId      = lv.id;
      np.levelLabel   = lv.label;
      np.levelTfTag   = lv.tfTag;
      np.levelGroup   = lv.group;
      np.levelPrice   = lv.price;
      np.direction    = direction;
      np.sweepExtreme = (direction < 0 ? bar.high : bar.low);
      np.sweepTime    = bar.time;
      np.sweepDepthPts = depth / pt;
      np.barsSinceSweep = 0;
      np.barsSinceCloseBack = 0;

      // Rejection wick ratio of the sweep candle
      double rng = bar.high - bar.low;
      np.wickRatio = (rng > 0.0 ? depth / rng : 0.0);

      // MSS reference swing: minor swing in the InpSwingLookback bars
      // BEFORE the sweep bar (rates shifts 2 .. 2+lookback-1).
      double ref = 0.0;
      if(direction < 0)
        {
         ref = DBL_MAX;
         for(int s = 2; s < 2 + InpSwingLookback && s < copied; s++)
            if(rates[s].low < ref) ref = rates[s].low;
         if(ref == DBL_MAX) ref = 0.0;
        }
      else
        {
         ref = 0.0;
         for(int s = 2; s < 2 + InpSwingLookback && s < copied; s++)
            if(rates[s].high > ref) ref = rates[s].high;
        }
      np.refSwing = ref;
      if(np.refSwing <= 0.0) continue; // no valid reference swing: skip (hard rule)

      // Killzone at sweep time
      string kz = "";
      np.inKillzone  = IsKillzone(bar.time, kz);
      np.killzoneName = kz;
      np.confluence  = CheckConfluence(gLevels, li, lv.price, atr);
      np.againstBias = IsAgainstBiasLogic(direction);

      // Same-bar close-back (the classic Turtle Soup candle)
      if(direction < 0 && bar.close < lv.price) { np.closeBackDone = true; np.closeBackTime = bar.time; np.closeBackPrice = bar.close; np.closeBackDelay = 0; }
      if(direction > 0 && bar.close > lv.price) { np.closeBackDone = true; np.closeBackTime = bar.time; np.closeBackPrice = bar.close; np.closeBackDelay = 0; }

      // Same-bar displacement
      double body = MathAbs(bar.close - bar.open);
      if(rng > 0.0 && body / rng >= InpDispBodyRatio && body >= InpDispATRMult * atr)
        {
         if(direction < 0 && bar.close < bar.open) np.dispDone = true;
         if(direction > 0 && bar.close > bar.open) np.dispDone = true;
        }

      // Same-bar MSS: the sweep candle itself already closed beyond the
      // pre-sweep reference swing.
      if(np.closeBackDone && np.refSwing > 0.0)
        {
         if(direction < 0 && bar.close < np.refSwing) { np.mssDone = true; np.mssBarsAfter = 0; }
         if(direction > 0 && bar.close > np.refSwing) { np.mssDone = true; np.mssBarsAfter = 0; }
        }

      // ENTRY completed on the sweep candle itself: fire immediately.
      if(np.closeBackDone && np.mssDone && np.dispDone)
        {
         np.entryPrice = bar.close;
         np.entryTime  = bar.time;
         FireSetupAlert(np, atr);
         continue;
        }

      int n = ArraySize(gPending);
      ArrayResize(gPending, n + 1);
      gPending[n] = np;
      gStatus = "Sweep on " + lv.id + " (" + TFName(tf) + ") @ " + DoubleToString(lv.price, GetDigits()) + " - waiting ENTRY conditions";
     }
  }

//==================================================================
//  SECTION 9: HISTORY SCANNER
//  Simplified, documented: historical setups require a SAME-BAR or
//  within-InpConfirmBars close-back, displacement/MSS are scored on
//  the same window, levels are reconstructed as of each bar's time.
//  Historical setups are MARKED and counted, never sent to Bale
//  unless InpBaleForHistory is explicitly enabled.
//==================================================================
void ScanHistory(const int slotIdx)
  {
   if(slotIdx < 0 || slotIdx >= 4 || !gSlots[slotIdx].enabled) return;
   ENUM_TIMEFRAMES tf = gSlots[slotIdx].tf;
   if(!InpScanOnStart && !InpMarkHistory) return;
   int totalBars = Bars(gSymbol, tf);
   if(totalBars < 50) return;
   int scanBars = (int)MathMin(InpHistoryMaxBars, totalBars - (InpSwingLookback + 10));
   if(scanBars < 20) return;

   MqlRates rates[];
   ArraySetAsSeries(rates, true);
   int copied = CopyRates(gSymbol, tf, 0, scanBars + InpSwingLookback + 5, rates);
   if(copied < 20) return;

   double atrBuf[];
   ArraySetAsSeries(atrBuf, true);
   ArrayResize(atrBuf, copied);
   bool atrOk = false;
   if(gSlots[slotIdx].atrHandle != INVALID_HANDLE)
      atrOk = (CopyBuffer(gSlots[slotIdx].atrHandle, 0, 0, copied, atrBuf) == copied);
   if(!atrOk)
     {
      // Fallback: manual ATR(14) computed from the rates themselves, so the
      // scan also works on the very first ticks before the iATR handle has
      // finished calculating. atrBuf[s] = mean True Range of bars s..s+13.
      for(int s = 0; s < copied; s++)
        {
         double sum = 0.0; int cnt = 0;
         for(int k = s; k < s + InpATRPeriod && k + 1 < copied; k++)
           {
            double tr = MathMax(rates[k].high - rates[k].low,
                                MathMax(MathAbs(rates[k].high - rates[k + 1].close),
                                        MathAbs(rates[k].low  - rates[k + 1].close)));
            sum += tr; cnt++;
           }
         atrBuf[s] = (cnt > 0 ? sum / cnt : 0.0);
        }
      atrOk = true;
     }

   datetime lastAlertForLevel[11][2];
   for(int a = 0; a < 11; a++) for(int b = 0; b < 2; b++) lastAlertForLevel[a][b] = 0;

   // 30-day window (Rez): bars older than the cutoff are not evaluated.
   datetime cutoff = TimeCurrent() - (datetime)(InpHistoryDays * 86400);

   // Level-reconstruction cache: the governing HTF candles (and therefore
   // all 11 levels) only change when one of these shifts changes.
   ReferenceLevel lv[];
   bool lvFirst = true;
   int cD = -1, cH4 = -1, cH1 = -1, cW = -1;

   int found = 0;
   string drawnNames[]; // base names of markers drawn in THIS scan (for the anti-clutter cap)
   // Iterate from OLDEST to NEWEST so cooldown logic runs forward in time.
   for(int shift = copied - InpSwingLookback - 2; shift >= 1; shift--)
     {
      MqlRates bar = rates[shift];
      if(bar.time < cutoff) continue; // outside the last-N-days window
      double atr = (atrOk && atrBuf[shift] > 0.0) ? atrBuf[shift] : 0.0;
      if(atr <= 0.0) continue;
      double pt = GetPoint();
      double minSweep = MathMax(InpMinSweepATR * atr, InpMinSweepPoints * pt);
      double maxSweep = InpMaxSweepATR * atr;
      double maxCloseBeyond = InpMaxCloseBeyondATR * atr;

      int shD = iBarShift(gSymbol, PERIOD_D1, bar.time, false);
      int sh4 = iBarShift(gSymbol, PERIOD_H4, bar.time, false);
      int sh1 = iBarShift(gSymbol, PERIOD_H1, bar.time, false);
      int shW = iBarShift(gSymbol, PERIOD_W1, bar.time, false);
      if(lvFirst || shD != cD || sh4 != cH4 || sh1 != cH1 || shW != cW)
        {
         if(!GetLevelsAtTime(bar.time, lv)) continue;
         cD = shD; cH4 = sh4; cH1 = sh1; cW = shW; lvFirst = false;
        }
      // 'lv' holds the levels for this bar (refreshed only when a governing HTF shift changes)

      for(int li = 0; li < 11; li++)
        {
         if(!lv[li].sweepTarget || lv[li].price <= 0.0) continue;
         int direction = 0; double depth = 0.0;
         if(lv[li].isHigh && bar.high > lv[li].price) { direction = -1; depth = bar.high - lv[li].price; }
         if(!lv[li].isHigh && bar.low < lv[li].price) { direction = 1;  depth = lv[li].price - bar.low; }
         if(direction == 0 || depth < minSweep || depth > maxSweep) continue;
         if(direction < 0 && bar.close > lv[li].price + maxCloseBeyond) continue;
         if(direction > 0 && bar.close < lv[li].price - maxCloseBeyond) continue;

         int slot = (direction > 0 ? 0 : 1);
         if(lastAlertForLevel[li][slot] > 0 &&
            bar.time - lastAlertForLevel[li][slot] < InpSetupCooldownMin * 60) continue;

         // Close-back: same bar or within InpConfirmBars newer bars
         bool back = false; int backShift = -1;
         for(int k = 0; k <= InpConfirmBars; k++)
           {
            int s = shift - k;
            if(s < 1) break;
            if(direction < 0 && rates[s].close < lv[li].price) { back = true; backShift = s; break; }
            if(direction > 0 && rates[s].close > lv[li].price) { back = true; backShift = s; break; }
            // accepted breakout inside the window cancels
            if(direction < 0 && rates[s].close > lv[li].price + maxCloseBeyond) break;
            if(direction > 0 && rates[s].close < lv[li].price - maxCloseBeyond) break;
           }
         if(!back || backShift < 1) continue;

         // Reference swing before the sweep
         double ref = (direction < 0 ? DBL_MAX : 0.0);
         for(int s = shift + 1; s <= shift + InpSwingLookback && s < copied; s++)
           {
            if(direction < 0 && rates[s].low < ref) ref = rates[s].low;
            if(direction > 0 && rates[s].high > ref) ref = rates[s].high;
           }
         if(ref <= 0.0 || ref == DBL_MAX) continue;

         // Window scoring: from sweep bar down to backShift-InpMSSWindowBars
         bool disp = false, mss = false, fvg = false; int mssAfter = 0; int mssShift = -1;
         int endShift = (int)MathMax(1, backShift - InpMSSWindowBars);
         for(int s = shift; s >= endShift; s--)
           {
            double body = MathAbs(rates[s].close - rates[s].open);
            double range = rates[s].high - rates[s].low;
            if(range > 0.0 && body / range >= InpDispBodyRatio && body >= InpDispATRMult * atr)
              {
               if(direction < 0 && rates[s].close < rates[s].open) disp = true;
               if(direction > 0 && rates[s].close > rates[s].open) disp = true;
              }
            if(s + 2 < copied)
              {
               if(direction < 0 && rates[s].high < rates[s + 2].low) fvg = true;
               if(direction > 0 && rates[s].low  > rates[s + 2].high) fvg = true;
              }
            if(!mss && s <= backShift)
              {
               if(direction < 0 && rates[s].close < ref) { mss = true; mssAfter = backShift - s; mssShift = s; }
               if(direction > 0 && rates[s].close > ref) { mss = true; mssAfter = backShift - s; mssShift = s; }
              }
           }

         PendingSetup hp;
         InitPending(hp);
         hp.active = true;
         hp.slotIdx = slotIdx;
         hp.tf = tf;
         hp.entryPrice = rates[(mssShift >= 1 ? mssShift : backShift)].close;
         hp.entryTime = rates[(mssShift >= 1 ? mssShift : backShift)].time;
         hp.levelId = lv[li].id; hp.levelLabel = lv[li].label; hp.levelTfTag = lv[li].tfTag;
         hp.levelGroup = lv[li].group; hp.levelPrice = lv[li].price; hp.direction = direction;
         hp.sweepExtreme = (direction < 0 ? bar.high : bar.low);
         hp.sweepTime = bar.time;
         hp.sweepDepthPts = depth / pt;
         double rng = bar.high - bar.low;
         hp.wickRatio = (rng > 0.0 ? depth / rng : 0.0);
         hp.closeBackDone = true;
         hp.closeBackTime = rates[backShift].time;
         hp.closeBackPrice = rates[backShift].close;
         hp.closeBackDelay = shift - backShift;
         hp.barsSinceSweep = shift - backShift;
         hp.dispDone = disp; hp.mssDone = mss; hp.fvgDone = fvg; hp.mssBarsAfter = mssAfter;
         string kz = ""; hp.inKillzone = IsKillzone(bar.time, kz); hp.killzoneName = kz;
         hp.confluence = CheckConfluence(lv, li, lv[li].price, atr);
         hp.againstBias = false; // historical daily-bias reconstruction is intentionally not scored

         // v2.1: count close-back candidates that fail ENTRY-ONLY, same
         // rule as live, so the history scan shows the miss rate per TF
         // instead of silently dropping them. (histStats are reset on
         // every rescan, so these counts belong to the last scan only.)
         if(!mss || !disp)
           {
            gSlots[slotIdx].histStats.expiredTotal++;
            gHistStats.expiredTotal++;
            if(!mss)  { gSlots[slotIdx].histStats.expiredNoMSS++;  gHistStats.expiredNoMSS++;  }
            if(!disp) { gSlots[slotIdx].histStats.expiredNoDisp++; gHistStats.expiredNoDisp++; }
            continue; // ENTRY-ONLY, same as live: no MSS+Displacement = no setup
           }
         int pts = 0;
         int grade = ComputeScore(hp, pts);
         if(grade < InpMinGrade) continue;
         if(InpKillzoneOnly && !hp.inKillzone) continue;

         lastAlertForLevel[li][slot] = bar.time;
         found++;
         string shortText = TFName(tf) + "-TS-" + SymbolShort() + "-" + GradeText(grade) +
                            " Setup | " + hp.levelId + " @ " + DoubleToString(hp.levelPrice, GetDigits()) + " (history)";
         RegisterSetupStats(gHistStats, grade, shortText, bar.time);
         RegisterSetupStats(gSlots[slotIdx].histStats, grade, shortText, bar.time);
         AddRecord(bar.time, slotIdx, hp.levelId, direction, grade, hp.levelPrice, true);
         if(InpMarkHistory)
           {
            string drawn = MarkSetupOnChart(hp.entryTime, hp.entryPrice, direction, grade, hp.levelId, true, slotIdx, atr, hp.levelPrice, hp.levelGroup);
            if(drawn != "")
              {
               int dn = ArraySize(drawnNames);
               ArrayResize(drawnNames, dn + 1);
               drawnNames[dn] = drawn;
               // Anti-clutter cap (per timeframe): remove the OLDEST markers first.
               while(ArraySize(drawnNames) > (int)MathMax(10, InpMaxHistoryMarkersPerTF))
                 {
                  ObjectDelete(0, drawnNames[0]);
                  ObjectDelete(0, drawnNames[0] + "_SEG");
                  ObjectDelete(0, drawnNames[0] + "_T");
                  for(int di = 1; di < ArraySize(drawnNames); di++) drawnNames[di - 1] = drawnNames[di];
                  ArrayResize(drawnNames, ArraySize(drawnNames) - 1);
                 }
              }
           }
         if(InpBaleForHistory)
            SendNotice("TURTLE SOUP (HISTORY)  " + shortText + "\nSweep time: " +
                       TimeToString(hp.sweepTime, TIME_DATE | TIME_MINUTES));
        }
     }
   PrintFormat("TurtleSoup: history scan [%s] finished. Bars=%d, entry setups found=%d",
               TFName(tf), copied, found);
   gStatus = StringFormat("History scan [%s]: %d entry setups in %d bars", TFName(tf), found, copied);
  }

//==================================================================
//  SECTION 10: PANEL (professional, same visual family as source)
//==================================================================
void SetRect(const string short_name, const int x, const int y, const int w, const int h,
             const color bg_color, const color border_color)
  {
   string obj = gPrefix + "R_" + short_name;
   if(ObjectFind(0, obj) < 0) ObjectCreate(0, obj, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, obj, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, obj, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, obj, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, obj, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, obj, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, obj, OBJPROP_BGCOLOR, bg_color);
   ObjectSetInteger(0, obj, OBJPROP_COLOR, border_color);
   ObjectSetInteger(0, obj, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, obj, OBJPROP_BACK, false);
   ObjectSetInteger(0, obj, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, obj, OBJPROP_HIDDEN, true);
  }

void SetPanelLabel(const string short_name, const string text, const int x, const int y, const color clr,
                   const int size = 9, const string font = "Arial")
  {
   string obj = gPrefix + "P_" + short_name;
   if(ObjectFind(0, obj) < 0) ObjectCreate(0, obj, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, obj, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, obj, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, obj, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, obj, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, obj, OBJPROP_FONTSIZE, size);
   ObjectSetString(0, obj, OBJPROP_FONT, font);
   ObjectSetString(0, obj, OBJPROP_TEXT, text);
   ObjectSetInteger(0, obj, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, obj, OBJPROP_HIDDEN, true);
  }

void SetPanelButton(const string short_name, const string caption, const int x, const int y, const int w, const int h,
                    const color bg_color)
  {
   string obj = gPrefix + "BTN_" + short_name;
   if(ObjectFind(0, obj) < 0) ObjectCreate(0, obj, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, obj, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, obj, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, obj, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, obj, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, obj, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, obj, OBJPROP_BGCOLOR, bg_color);
   ObjectSetInteger(0, obj, OBJPROP_COLOR, clrWhite);
   ObjectSetInteger(0, obj, OBJPROP_BORDER_COLOR, C_BORDER);
   ObjectSetInteger(0, obj, OBJPROP_FONTSIZE, 8);
   ObjectSetString(0, obj, OBJPROP_FONT, "Arial Bold");
   ObjectSetString(0, obj, OBJPROP_TEXT, caption);
   ObjectSetInteger(0, obj, OBJPROP_BACK, false);
   ObjectSetInteger(0, obj, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, obj, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, obj, OBJPROP_STATE, false);
  }

void ClearPanelDetails()
  {
   string keep1 = gPrefix + "P_TITLE", keep2 = gPrefix + "P_CLOCK_CAP", keep3 = gPrefix + "P_CLOCK";
   string keep4 = gPrefix + "BTN_PANEL_VISIBILITY", keep5 = gPrefix + "R_BG", keep6 = gPrefix + "R_HDR";
   int total = ObjectsTotal(0, 0, -1);
   for(int i = total - 1; i >= 0; i--)
     {
      string name = ObjectName(0, i, 0, -1);
      bool panel_obj = (StringFind(name, gPrefix + "P_") == 0 || StringFind(name, gPrefix + "BTN_") == 0 ||
                        StringFind(name, gPrefix + "R_") == 0);
      if(!panel_obj) continue;
      if(name == keep1 || name == keep2 || name == keep3 || name == keep4 || name == keep5 || name == keep6) continue;
      ObjectDelete(0, name);
     }
  }

color OnOffColor(const bool v) { return (v ? C_ON : C_OFF); }
string OnOff(const bool v)     { return (v ? "ON" : "OFF"); }

string LevelStateText(const int idx, const double bid)
  {
   ReferenceLevel lv = gLevels[idx];
   if(lv.price <= 0.0) return "--";
   if(FindPendingAny(lv.id) >= 0) return "SWEPT";
   if(!lv.sweepTarget) return "REF";
   return "ARMED";
  }

void DrawPanel()
  {
   if(!InpShowPanel)
     {
      DeleteObjectsByPrefix(gPrefix + "P_");
      DeleteObjectsByPrefix(gPrefix + "BTN_");
      DeleteObjectsByPrefix(gPrefix + "R_");
      return;
     }

   int W = (int)MathMax(360, InpPanelWidth);
   int x = InpPanelX, y = InpPanelY;
   int pad = 12;
   int inner = W - 2 * pad;
   int H = (gPanelHidden ? 74 : 784);

   SetRect("BG", x, y, W, H, C_BG, C_BORDER);
   SetRect("HDR", x, y, W, 30, C_HDR, C_BORDER);
   SetPanelLabel("TITLE", "ICT TURTLE SOUP PRO v2  |  " + gSymbol + "  |  ENTRY ONLY", x + pad, y + 8, clrWhite, 10, "Arial Bold");
   SetPanelButton("PANEL_VISIBILITY", (gPanelHidden ? "SHOW" : "HIDE"), x + W - 72, y + 4, 60, 22, C_BTN);
   SetPanelLabel("CLOCK_CAP", "TEHRAN TIME  (UTC+03:30)", x + pad, y + 36, C_DIM, 7, "Arial");
   SetPanelLabel("CLOCK", TehranClock(), x + pad, y + 48, clrWhite, 16, "Arial Bold");

   if(gPanelHidden)
     {
      if(gDetailsDrawn) { ClearPanelDetails(); gDetailsDrawn = false; }
      return;
     }
   gDetailsDrawn = true;

   SetPanelLabel("NY", "NEW YORK  " + NewYorkClock(), x + W - 190, y + 40, C_TXT, 8, "Arial");
   string kzNow = ""; bool inKZ = IsKillzone(TimeCurrent(), kzNow);
   SetPanelLabel("KZNOW", (inKZ ? "KILLZONE: " + kzNow : "KILLZONE: outside"), x + W - 190, y + 56, (inKZ ? clrLime : C_DIM), 8, "Arial Bold");
   SetPanelLabel("STATUS", "Status: " + gStatus, x + pad, y + 78, C_TXT, 8, "Arial");

   double bid = SymbolInfoDouble(gSymbol, SYMBOL_BID);
   double ask = SymbolInfoDouble(gSymbol, SYMBOL_ASK);
   int digits = GetDigits();
   double pt = GetPoint();
   double spread = ((bid > 0.0 && ask > 0.0) ? (ask - bid) / pt : 0.0);
   int atrSlot = (gViewSlot >= 0 ? gViewSlot : 0);
   if(!gSlots[atrSlot].enabled) { for(int q = 0; q < 4; q++) if(gSlots[q].enabled) { atrSlot = q; break; } }
   double atr = 0.0; bool atr_ok = GetATRValue(atrSlot, 1, atr);
   int bias = GetDailyBias();
   string biasTxt = (bias > 0 ? "BULLISH" : (bias < 0 ? "BEARISH" : "--"));

   //--- Market strip
   SetRect("SEP1", x + pad, y + 96, inner, 1, C_SEP, C_SEP);
   SetPanelLabel("SEC_MKT", "MARKET", x + pad, y + 100, C_SEC, 7, "Arial Bold");
   SetPanelLabel("BID", StringFormat("Bid %s   Spread %.0f pts   ATR(%s) %s   Daily bias %s",
                                     DoubleToString(bid, digits), spread, TFName(gSlots[atrSlot].tf),
                                     (atr_ok ? DoubleToString(atr / pt, 0) + " pts" : "--"), biasTxt),
                 x + pad, y + 114, clrWhite, 8, "Arial Bold");

   //--- Levels table
   SetRect("SEP2", x + pad, y + 132, inner, 1, C_SEP, C_SEP);
   SetPanelLabel("SEC_LVL", "LEVELS  (price / distance / state)", x + pad, y + 136, C_SEC, 7, "Arial Bold");
   int rowY = y + 150;
   for(int i = 0; i < ArraySize(gLevels); i++)
     {
      ReferenceLevel lv = gLevels[i];
      string dist = "--";
      if(lv.price > 0.0 && bid > 0.0)
        {
         double dpts = (lv.price - bid) / pt;
         dist = (dpts >= 0.0 ? "+" : "") + DoubleToString(dpts, 0);
        }
      string priceTxt = (lv.price > 0.0 ? DoubleToString(lv.price, digits) : "--");
      string line = lv.id + "  [" + lv.tfTag + "]  " + priceTxt +
                    "   dist " + dist + " pts   " + LevelStateText(i, bid) +
                    (IsLevelGroupVisible(lv.group) ? "" : "  [hidden]");
      color rowColor = LevelColor(lv.group);
      if(!IsLevelGroupVisible(lv.group)) rowColor = C_DIM;
      if(FindPendingAny(lv.id) >= 0) rowColor = clrYellow;
      SetPanelLabel("LVL" + IntegerToString(i), line, x + pad, rowY, rowColor, 8, "Consolas");
      rowY += 13;
     }

   //--- TS controls
   int ctrlY = rowY + 6;
   SetRect("SEP3", x + pad, ctrlY, inner, 1, C_SEP, C_SEP);
   SetPanelLabel("SEC_TS", "TURTLE SOUP CONTROLS", x + pad, ctrlY + 4, C_SEC, 7, "Arial Bold");
   int bw3 = (inner - 12) / 3;
   int bw2 = (inner - 6) / 2;
   SetPanelButton("TS_TOGGLE", "TS DETECT: " + OnOff(gTSOn), x + pad, ctrlY + 18, bw3, 24, OnOffColor(gTSOn));
   SetPanelButton("KZ_ONLY", "KZ ONLY: " + OnOff(gKillzoneOnly), x + pad + bw3 + 6, ctrlY + 18, bw3, 24, (gKillzoneOnly ? C_WARN : C_OFF));
   SetPanelButton("BIAS_FILTER", "BIAS FILTER: " + OnOff(gRequireBias), x + pad + 2 * (bw3 + 6), ctrlY + 18, bw3, 24, (gRequireBias ? C_WARN : C_OFF));
   SetPanelButton("GRADE_FILTER", "MIN GRADE: " + GradeText(gMinGradeState), x + pad, ctrlY + 48, bw2, 24, C_BTN);
   SetPanelButton("SCAN", "RESCAN HISTORY", x + pad + bw2 + 6, ctrlY + 48, bw2, 24, C_BTN);

   //--- Timeframe switcher: view filter for markers + stats + list
   int tfY = ctrlY + 80;
   SetRect("SEP_TF", x + pad, tfY, inner, 1, C_SEP, C_SEP);
   SetPanelLabel("SEC_TF", "TIMEFRAME VIEW  (markers + list below follow this switch)", x + pad, tfY + 4, C_SEC, 7, "Arial Bold");
   int bw5 = (inner - 24) / 5;
   SetPanelButton("TF_ALL", "ALL", x + pad, tfY + 18, bw5, 24, (gViewSlot < 0 ? C_ON : C_BTN));
   for(int q = 0; q < 4; q++)
     {
      string cap = TFName(gSlots[q].tf) + (gSlots[q].enabled ? "" : " off");
      SetPanelButton("TF_" + IntegerToString(q), cap, x + pad + (q + 1) * (bw5 + 6), tfY + 18, bw5, 24,
                     (gViewSlot == q ? C_ON : C_BTN));
     }
   int tfRowY = tfY + 48;
   for(int q = 0; q < 4; q++)
     {
      int pendQ = 0;
      for(int pi = 0; pi < ArraySize(gPending); pi++) if(gPending[pi].slotIdx == q) pendQ++;
      int histQ = gSlots[q].histStats.countA + gSlots[q].histStats.countAPlus + gSlots[q].histStats.countAPlusPlus;
      string row = StringFormat("%s  live A:%d A+:%d A++:%d | hist:%d | pend:%d | exp:%d (noMSS:%d noDisp:%d) | histExp:%d%s",
                                TFName(gSlots[q].tf), gSlots[q].stats.countA, gSlots[q].stats.countAPlus,
                                gSlots[q].stats.countAPlusPlus, histQ, pendQ,
                                gSlots[q].stats.expiredTotal, gSlots[q].stats.expiredNoMSS, gSlots[q].stats.expiredNoDisp,
                                gSlots[q].histStats.expiredTotal,
                                (gSlots[q].enabled ? "" : "  [disabled]"));
      color rc = (gViewSlot == q || gViewSlot < 0) ? C_TXT : C_DIM;
      if(!gSlots[q].enabled) rc = C_DIM;
      SetPanelLabel("TFROW" + IntegerToString(q), row, x + pad, tfRowY, rc, 8, "Consolas");
      tfRowY += 13;
     }
   SetPanelLabel("SEC_REC", "LAST ENTRY SETUPS  [" + (gViewSlot < 0 ? "ALL TF" : TFName(gSlots[gViewSlot].tf)) + "]", x + pad, tfRowY + 2, C_SEC, 7, "Arial Bold");
   int recY = tfRowY + 16;
   for(int dk = 0; dk < 6; dk++) ObjectDelete(0, gPrefix + "P_REC" + IntegerToString(dk));
   int shown = 0;
   for(int ri = ArraySize(gRecords) - 1; ri >= 0 && shown < 6; ri--)
     {
      if(gViewSlot >= 0 && gRecords[ri].slotIdx != gViewSlot) continue;
      string rl = TimeToString(gRecords[ri].time, TIME_DATE | TIME_MINUTES) + "  " +
                  TFName(gSlots[gRecords[ri].slotIdx].tf) + "  " + gRecords[ri].levelId + "  " +
                  (gRecords[ri].direction > 0 ? "LONG " : "SHORT") + "  " + GradeText(gRecords[ri].grade) +
                  (gRecords[ri].hist ? "  [hist]" : "  [LIVE]");
      SetPanelLabel("REC" + IntegerToString(shown), rl, x + pad, recY, GradeColor(gRecords[ri].grade), 8, "Consolas");
      recY += 13;
      shown++;
     }
   if(shown == 0)
      SetPanelLabel("REC0", "(no entry setups yet)", x + pad, recY, C_DIM, 8, "Arial");

   //--- Channels + level visibility
   int chY = ctrlY + 286;
   SetRect("SEP4", x + pad, chY, inner, 1, C_SEP, C_SEP);
   SetPanelLabel("SEC_CH", "ALERT CHANNELS / LEVEL GROUPS", x + pad, chY + 4, C_SEC, 7, "Arial Bold");
   SetPanelButton("BALE", "BALE: " + OnOff(gBaleOn), x + pad, chY + 18, bw3, 24, OnOffColor(gBaleOn));
   SetPanelButton("POPUP", "POPUP: " + OnOff(gPopupOn), x + pad + bw3 + 6, chY + 18, bw3, 24, OnOffColor(gPopupOn));
   SetPanelButton("SOUND", "SOUND: " + OnOff(gSoundOn), x + pad + 2 * (bw3 + 6), chY + 18, bw3, 24, OnOffColor(gSoundOn));
   SetPanelButton("DAY_SHOW", "D1: " + OnOff(gDayVisible), x + pad, chY + 48, bw3, 24, OnOffColor(gDayVisible));
   SetPanelButton("H4_SHOW", "H4: " + OnOff(gH4Visible), x + pad + bw3 + 6, chY + 48, bw3, 24, OnOffColor(gH4Visible));
   SetPanelButton("H1_SHOW", "H1: " + OnOff(gH1Visible), x + pad + 2 * (bw3 + 6), chY + 48, bw3, 24, OnOffColor(gH1Visible));
   SetPanelButton("WEEK_SHOW", "W1 A1/A2/A3: " + OnOff(gWeekVisible), x + pad, chY + 78, bw2, 24, OnOffColor(gWeekVisible));
   SetPanelButton("TEST_ALERT", "TEST ALERT", x + pad + bw2 + 6, chY + 78, bw2, 24, C_TEST);

   //--- Stats footer
   int ftY = chY + 110;
   SetRect("SEP5", x + pad, ftY, inner, 1, C_SEP, C_SEP);
   SetPanelLabel("STATS1", StringFormat("LIVE today: %d   A: %d   A+: %d   A++: %d   Pending: %d   Expired: %d (noMSS:%d noDisp:%d)",
                                        gStats.totalToday, gStats.countA, gStats.countAPlus,
                                        gStats.countAPlusPlus, ArraySize(gPending),
                                        gStats.expiredTotal, gStats.expiredNoMSS, gStats.expiredNoDisp),
                 x + pad, ftY + 6, C_TXT, 8, "Arial");
   int histTotal = gHistStats.countA + gHistStats.countAPlus + gHistStats.countAPlusPlus;
   SetPanelLabel("STATS2", StringFormat("HISTORY (last %d days): %d setups   A: %d   A+: %d   A++: %d   Expired: %d (noMSS:%d noDisp:%d)",
                                        InpHistoryDays, histTotal, gHistStats.countA,
                                        gHistStats.countAPlus, gHistStats.countAPlusPlus,
                                        gHistStats.expiredTotal, gHistStats.expiredNoMSS, gHistStats.expiredNoDisp),
                 x + pad, ftY + 22, C_DIM, 8, "Arial");
   SetPanelLabel("LAST", "Last: " + StringSubstr(gLastAlertText, 0, 72), x + pad, ftY + 38, C_TXT, 8, "Arial");
   SetPanelLabel("LASTH", "Last hist: " + StringSubstr(gHistStats.lastSetupText, 0, 66), x + pad, ftY + 54, C_DIM, 8, "Arial");
  }

//==================================================================
//  SECTION 11: MAIN CYCLE
//==================================================================
void RunCycle()
  {
   double old_prices[11];
   for(int i = 0; i < ArraySize(gLevels); i++) old_prices[i] = gLevels[i].price;
   UpdateReferenceLevels();
   bool changed = false;
   for(int i = 0; i < ArraySize(gLevels); i++)
      if(MathAbs(old_prices[i] - gLevels[i].price) > GetPoint() * 0.1) { changed = true; break; }

   datetime m1 = iTime(gSymbol, PERIOD_M1, 0);
   bool new_m1 = (m1 > 0 && m1 != gLastM1Bar);
   if(new_m1) gLastM1Bar = m1;
   if(changed || new_m1) DrawReferenceLevels();

   DrawPanel();
   ChartRedraw(0);
  }

//==================================================================
//  SECTION 12: LIFECYCLE
//==================================================================
int OnInit()
  {
   gSymbol = (StringLen(InpSymbolOverride) > 0 ? InpSymbolOverride : _Symbol);
   if(!SymbolSelect(gSymbol, true))
     {
      Print("TurtleSoup: SymbolSelect failed for ", gSymbol, " Error=", GetLastError());
      return INIT_FAILED;
     }

   gTSOn           = InpEnableTS;
   gBaleOn         = InpBaleAlerts;
   gPopupOn        = InpPopupAlerts;
   gSoundOn        = InpSoundAlerts;
   gKillzoneOnly   = InpKillzoneOnly;
   gRequireBias    = InpRequireAgainstBias;
   gMinGradeState  = (int)MathMax(0, MathMin(2, InpMinGrade));
   gDetailsDrawn   = true;
   for(int q = 0; q < 4; q++) for(int a = 0; a < 11; a++) for(int b = 0; b < 2; b++) gCooldownUntil[q][a][b] = 0;
   InitStats(gStats);
   InitStats(gHistStats);

   //--- Detection timeframe slots: each TF runs its OWN state machine
   ENUM_TIMEFRAMES slotTFs[4];
   slotTFs[0] = PERIOD_M5; slotTFs[1] = PERIOD_M15; slotTFs[2] = PERIOD_H1; slotTFs[3] = PERIOD_H4;
   bool slotOn[4];
   slotOn[0] = InpUseTF_M5; slotOn[1] = InpUseTF_M15; slotOn[2] = InpUseTF_H1; slotOn[3] = InpUseTF_H4;
   int needBars = InpATRPeriod + InpSwingLookback + InpMSSWindowBars + 20;
   for(int q = 0; q < 4; q++)
     {
      gSlots[q].tf = slotTFs[q];
      gSlots[q].enabled = slotOn[q];
      gSlots[q].atrHandle = INVALID_HANDLE;
      InitStats(gSlots[q].stats);
      InitStats(gSlots[q].histStats);
      if(!slotOn[q]) continue;
      gSlots[q].atrHandle = iATR(gSymbol, slotTFs[q], (int)MathMax(1, InpATRPeriod));
      if(gSlots[q].atrHandle == INVALID_HANDLE)
         Print("TurtleSoup: could not create ATR handle for ", TFName(slotTFs[q]), ". Error=", GetLastError());
      int avail = Bars(gSymbol, slotTFs[q]);
      if(avail < needBars)
         PrintFormat("TurtleSoup: WARNING only %d %s bars available (wanted %d). Detection starts when data is ready.",
                     avail, TFName(slotTFs[q]), needBars);
      gSlots[q].lastBar = iTime(gSymbol, slotTFs[q], 0);
     }
   gViewSlot = -1;
   gLastM1Bar = iTime(gSymbol, PERIOD_M1, 0);

   UpdateReferenceLevels();
   DrawReferenceLevels();
   gStatus = "Running";
   DrawPanel();

   if(InpScanOnStart)
      for(int q = 0; q < 4; q++) if(gSlots[q].enabled) ScanHistory(q);
   ApplyMarkerVisibility();
   DrawPanel();

   if(!EventSetTimer((int)MathMax(1, InpTimerSeconds)))
      Print("TurtleSoup: EventSetTimer failed; OnTick will continue checking.");
   Print("TurtleSoup Alert Pro v2 started on ", gSymbol,
         " | TFs: M5=", InpUseTF_M5, " M15=", InpUseTF_M15, " H1=", InpUseTF_H1, " H4=", InpUseTF_H4,
         " | ENTRY-ONLY mode | Tehran: ", TimeToString(TehranTime(), TIME_DATE | TIME_SECONDS));
   ChartRedraw(0);
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   for(int q = 0; q < 4; q++)
      if(gSlots[q].atrHandle != INVALID_HANDLE) IndicatorRelease(gSlots[q].atrHandle);

   if(reason != REASON_CHARTCHANGE)
     {
      // Setup markers survive a recompile/restart; everything with the
      // TS_ prefix except SETUP markers is removed. On REASON_REMOVE the
      // level lines and panel are removed as well, markers stay so the
      // user keeps the visual history (delete manually if unwanted).
      int total = ObjectsTotal(0, 0, -1);
      for(int i = total - 1; i >= 0; i--)
        {
         string nm = ObjectName(0, i, 0, -1);
         if(StringFind(nm, gPrefix) != 0) continue;
         if(StringFind(nm, gPrefix + "SETUP") == 0) continue;
         ObjectDelete(0, nm);
        }
     }
   ChartRedraw(0);
  }

void CheckAllTimeframes()
  {
   for(int q = 0; q < 4; q++)
     {
      if(!gSlots[q].enabled) continue;
      datetime cur = iTime(gSymbol, gSlots[q].tf, 0);
      if(cur > 0 && cur != gSlots[q].lastBar)
        {
         gSlots[q].lastBar = cur;
         UpdateReferenceLevels();
         ProcessNewDetectBar(q);
        }
     }
  }

void OnTick()
  {
   CheckAllTimeframes();
  }

void OnTimer()
  {
   RunCycle();
   // Safety net: if ticks are sparse (weekend / illiquid symbol), still
   // process new bars of every timeframe from the timer path.
   CheckAllTimeframes();
  }

void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
  {
   if(id != CHARTEVENT_OBJECT_CLICK) return;
   if(StringFind(sparam, gPrefix + "BTN_") != 0) return;

   if(sparam == gPrefix + "BTN_PANEL_VISIBILITY")
     {
      gPanelHidden = !gPanelHidden;
     }
   else if(sparam == gPrefix + "BTN_TS_TOGGLE")
     {
      gTSOn = !gTSOn;
      if(!gTSOn) ArrayResize(gPending, 0);
      gStatus = "Turtle Soup detection " + OnOff(gTSOn);
     }
   else if(sparam == gPrefix + "BTN_KZ_ONLY")
     {
      gKillzoneOnly = !gKillzoneOnly;
      gStatus = "Killzone-only filter " + OnOff(gKillzoneOnly);
     }
   else if(sparam == gPrefix + "BTN_BIAS_FILTER")
     {
      gRequireBias = !gRequireBias;
      gStatus = "Bias hard filter " + OnOff(gRequireBias);
     }
   else if(sparam == gPrefix + "BTN_GRADE_FILTER")
     {
      gMinGradeState = (gMinGradeState + 1) % 3;
      gStatus = "Min grade filter: " + GradeText(gMinGradeState);
     }
   else if(sparam == gPrefix + "BTN_SCAN")
     {
      InitStats(gHistStats);
      for(int q = 0; q < 4; q++) InitStats(gSlots[q].histStats);
      // remove old history markers (arrow ends _H, label _H_T, segment _H_SEG) and history records
      int tot = ObjectsTotal(0, 0, -1);
      for(int oi = tot - 1; oi >= 0; oi--)
        {
         string onm = ObjectName(0, oi, 0, -1);
         if(StringFind(onm, gPrefix + "SETUP_") == 0 &&
            (StringFind(onm, "_H") == StringLen(onm) - 2 ||
             StringFind(onm, "_H_T") == StringLen(onm) - 4 ||
             StringFind(onm, "_H_SEG") == StringLen(onm) - 6))
            ObjectDelete(0, onm);
        }
      for(int ri = ArraySize(gRecords) - 1; ri >= 0; ri--)
         if(gRecords[ri].hist)
           {
            for(int rj = ri + 1; rj < ArraySize(gRecords); rj++) gRecords[rj - 1] = gRecords[rj];
            ArrayResize(gRecords, ArraySize(gRecords) - 1);
           }
      for(int q = 0; q < 4; q++) if(gSlots[q].enabled) ScanHistory(q);
      ApplyMarkerVisibility();
      gStatus = "History rescan done (all TFs)";
     }
   else if(sparam == gPrefix + "BTN_TF_ALL")
     {
      gViewSlot = -1;
      ApplyMarkerVisibility();
      gStatus = "View: ALL timeframes";
     }
   else if(StringFind(sparam, gPrefix + "BTN_TF_") == 0)
     {
      int q = (int)StringToInteger(StringSubstr(sparam, StringLen(gPrefix + "BTN_TF_")));
      if(q >= 0 && q < 4)
        {
         gViewSlot = q;
         ApplyMarkerVisibility();
         gStatus = "View: " + TFName(gSlots[q].tf) + " setups only";
        }
     }
   else if(sparam == gPrefix + "BTN_BALE")
     {
      gBaleOn = !gBaleOn;
      gStatus = "Bale alert " + OnOff(gBaleOn);
     }
   else if(sparam == gPrefix + "BTN_POPUP")
     {
      gPopupOn = !gPopupOn;
      gStatus = "Popup alert " + OnOff(gPopupOn);
     }
   else if(sparam == gPrefix + "BTN_SOUND")
     {
      gSoundOn = !gSoundOn;
      gStatus = "Sound alert " + OnOff(gSoundOn);
     }
   else if(sparam == gPrefix + "BTN_DAY_SHOW")
     {
      gDayVisible = !gDayVisible;
      DrawReferenceLevels();
      gStatus = "D1 OHLC lines/alerts " + OnOff(gDayVisible);
     }
   else if(sparam == gPrefix + "BTN_H4_SHOW")
     {
      gH4Visible = !gH4Visible;
      DrawReferenceLevels();
      gStatus = "H4 level lines/alerts " + OnOff(gH4Visible);
     }
   else if(sparam == gPrefix + "BTN_H1_SHOW")
     {
      gH1Visible = !gH1Visible;
      DrawReferenceLevels();
      gStatus = "H1 level lines/alerts " + OnOff(gH1Visible);
     }
   else if(sparam == gPrefix + "BTN_WEEK_SHOW")
     {
      gWeekVisible = !gWeekVisible;
      DrawReferenceLevels();
      gStatus = "Weekly A1/A2/A3 lines/alerts " + OnOff(gWeekVisible);
     }
   else if(sparam == gPrefix + "BTN_TEST_ALERT")
     {
      SendNotice("TEST ALERT | Turtle Soup Pro | " + gSymbol + " | Bid " +
                 DoubleToString(SymbolInfoDouble(gSymbol, SYMBOL_BID), GetDigits()), true);
      gLastAlertText = TimeToString(TimeCurrent(), TIME_SECONDS) + "  TEST";
      gStatus = "Test alert sent";
     }
   else return;

   ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
   DrawPanel();
   ChartRedraw(0);
  }
//+------------------------------------------------------------------+

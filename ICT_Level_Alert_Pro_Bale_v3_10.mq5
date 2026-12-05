//+------------------------------------------------------------------+
//| ICT_Level_Alert_Pro_Bale.mq5                                     |
//| Reference levels (PD OHLC, H4, H1, weekly A1/A2/A3) + EMA20 M5   |
//| + user "Draw Line" tool. Touch alerts -> Bale / Popup / Sound.   |
//| Expert Advisor: alerts and chart tools only; no orders are sent. |
//+------------------------------------------------------------------+
#property strict
#property version   "3.10"
#property description "Level touch alerts to Bale. Draws PD OHLC, prior H4/H1 levels, weekly A1/A2/A3, EMA20 (M5) and user lines with separate timeframe visibility controls. No orders are placed."

//--- Bale
input group "Bale Notifications"
input bool            InpBaleAlerts       = true;             // Send alerts to Bale
input string          InpBaleBotToken     = "";               // Bale bot token (keep private)
input string          InpBaleChatID       = "";               // Bale chat ID
input int             InpBaleTimeoutMs    = 8000;             // HTTP request timeout (ms)

//--- Other channels
input group "Other Notifications"
input bool            InpPopupAlerts      = true;             // Desktop popup alert
input bool            InpSoundAlerts      = true;             // Play sound
input string          InpAlertSound       = "alert.wav";      // Sound file from terminal\Sounds
input bool            InpPushNotifications= false;            // MT5 mobile push (needs MetaQuotes ID)
input bool            InpLogAlerts        = true;             // Write alerts to the Experts log
input int             InpLogClockEveryMin = 5;                // Print Tehran time to Experts log every N minutes (0 = off)

//--- Touch detection
input group "Touch Detection (levels and user lines)"
input bool            InpAlertOnLevelTouch= true;             // Initial state: alert when a level is touched
input double          InpTouchTolerancePts= 10.0;             // Touch tolerance in points
input int             InpTouchCooldownSec = 120;               // Min seconds between alerts of the same line
input bool            InpAlertOnUserLines = true;             // Initial state: alert on user-drawn lines
input bool            InpUserLinesDrawOnChart = true;          // Initial state: show user-drawn lines on chart

//--- EMA
input group "EMA (touch alert + chart line)"
input ENUM_TIMEFRAMES InpEMATimeframe     = PERIOD_M5;        // EMA timeframe
input int             InpEMAPeriod        = 20;               // EMA period
input bool            InpEMADrawOnChart   = true;             // Initial state: draw EMA on chart
input bool            InpEMAAlertOnTouch  = true;             // Initial state: alert when price touches EMA
input color           InpEMAColor         = clrGold;          // EMA color
input int             InpEMAWidth         = 2;                // EMA thickness (1..5)
input int             InpEMADrawBars      = 300;              // Number of EMA-timeframe bars to draw
input double          InpEMATolerancePts  = 10.0;             // EMA touch tolerance in points
input int             InpEMACooldownSec   = 120;              // Min seconds between EMA alerts (configurable)

//--- User lines
input group "Draw Line tool"
input color           InpUserLineColor    = clrAqua;          // User line color
input ENUM_LINE_STYLE InpUserLineStyle    = STYLE_DASH;       // User line style
input int             InpUserLineWidth    = 2;                // User line thickness (1..5)

//--- Panel
input group "Panel"
input bool            InpShowPanel        = true;             // Show the on-chart panel
input int             InpPanelX           = 14;               // Panel left position
input int             InpPanelY           = 18;               // Panel top position
input int             InpPanelWidth       = 380;              // Panel width (min 340)
input int             InpTimerSeconds     = 1;                // Refresh interval (seconds)

//--- Previous completed daily candle: blue by default
input group "Previous trading day: OHLC"
input color           InpDayLineColor = clrDodgerBlue;    // PDH / PDL / PDO / PDC color
input ENUM_LINE_STYLE InpDayLineStyle = STYLE_SOLID;      // Daily line style
input int             InpDayLineWidth = 2;                // Daily line thickness (1..5)

//--- Previous completed H4 candle: red by default
input group "Previous closed H4 candle"
input color           InpH4LineColor = clrTomato;         // H4 high / low color
input ENUM_LINE_STYLE InpH4LineStyle = STYLE_DASH;        // H4 line style
input int             InpH4LineWidth = 2;                 // H4 line thickness (1..5)

//--- Previous completed H1 candle: orange by default
input group "Previous closed H1 candle"
input color           InpH1LineColor = clrOrange;         // H1 high / low color
input ENUM_LINE_STYLE InpH1LineStyle = STYLE_DASHDOT;     // H1 line style
input int             InpH1LineWidth = 2;                 // H1 line thickness (1..5)

//--- Previous completed weekly candle: A1 high, A2 low, A3 midpoint
input group "Previous closed weekly candle: A1 / A2"
input color           InpWeeklyLineColor = clrMediumPurple; // A1 / A2 color
input ENUM_LINE_STYLE InpWeeklyLineStyle = STYLE_SOLID;     // A1 / A2 line style
input int             InpWeeklyLineWidth = 2;                // A1 / A2 line thickness (1..5)
input group "Weekly midpoint: A3"
input color           InpA3LineColor = clrViolet;          // A3 midpoint color
input ENUM_LINE_STYLE InpA3LineStyle = STYLE_DOT;           // A3 line style
input int             InpA3LineWidth = 2;                   // A3 line thickness (1..5)

//--- Types
struct ReferenceLevel
  {
   string id;
   string label;
   double price;
   int    group;
  };

enum LINE_GROUP
  {
   GROUP_DAY = 0,
   GROUP_H4,
   GROUP_H1,
   GROUP_WEEK,
   GROUP_A3
  };

struct TouchTracker
  {
   string   id;
   double   level;
   int      last_side;   // last non-zero side of price vs level: +1 above, -1 below, 0 unknown
   bool     in_zone;     // price currently inside the tolerance zone
   datetime last_alert;
  };

//--- Panel colors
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

//--- Globals
string         gPrefix = "ICTTS_";
ReferenceLevel gLevels[11];
TouchTracker   gTrackers[];
string         gUserLines[];
int            gUserSeq = 0;

int            gEmaHandle = INVALID_HANDLE;
datetime       gLastEmaBar = 0;
datetime       gLastM1Bar = 0;
bool           gEmaNeedFull = true;

bool           gBaleOn, gPopupOn, gSoundOn;
bool           gDayVisible = true;
bool           gH4Visible = true;
bool           gH1Visible = true;
bool           gWeekVisible = true;
bool           gLevelAlertOn, gEmaDrawOn, gEmaAlertOn, gUserAlertOn;
bool           gUserLinesVisible = true;
bool           gPanelHidden = false;
bool           gDetailsDrawn = true;

string         gStatus = "Initializing";
string         gLastAlertText = "none";
datetime       gLastClockLog = 0;

//+------------------------------------------------------------------+
//| Small utility functions                                           |
//+------------------------------------------------------------------+
int SafeLineWidth(const int width)
  {
   return (int)MathMax(1,MathMin(5,width));
  }

string TFName(const ENUM_TIMEFRAMES tf)
  {
   string s=EnumToString(tf);
   if(StringFind(s,"PERIOD_")==0) s=StringSubstr(s,7);
   return s;
  }

int GetDigits()
  {
   return (int)SymbolInfoInteger(_Symbol,SYMBOL_DIGITS);
  }

// Tehran is UTC+03:30 (no daylight saving time since 2022).
datetime TehranTime()
  {
   return (datetime)(TimeGMT()+12600);
  }

string TehranClock()
  {
   return TimeToString(TehranTime(),TIME_SECONDS);
  }

//+------------------------------------------------------------------+
//| Reference levels (drawing logic unchanged)                        |
//+------------------------------------------------------------------+
void SetLevel(const int index,const string id,const string label,const double price,const int group)
  {
   if(index<0 || index>=ArraySize(gLevels)) return;
   gLevels[index].id=id;
   gLevels[index].label=label;
   gLevels[index].price=(price>0.0 ? price : 0.0);
   gLevels[index].group=group;
  }

bool GetPreviousTradingDayOHLC(double &day_open,double &day_high,double &day_low,double &day_close,datetime &day_time)
  {
   day_open=0.0; day_high=0.0; day_low=0.0; day_close=0.0; day_time=0;
   MqlRates daily[];
   ArraySetAsSeries(daily,true);
   int copied=CopyRates(_Symbol,PERIOD_D1,0,20,daily);
   if(copied<2) return false;

   // Skip Saturday/Sunday daily bars; on Monday this selects Friday's completed candle.
   for(int shift=1;shift<copied;shift++)
     {
      if(daily[shift].time<=0) continue;
      MqlDateTime dt;
      TimeToStruct(daily[shift].time,dt);
      if(dt.day_of_week==0 || dt.day_of_week==6) continue;
      if(daily[shift].open<=0.0 || daily[shift].high<=0.0 || daily[shift].low<=0.0 || daily[shift].close<=0.0) continue;
      if(daily[shift].high<daily[shift].low) continue;
      day_open=daily[shift].open;
      day_high=daily[shift].high;
      day_low=daily[shift].low;
      day_close=daily[shift].close;
      day_time=daily[shift].time;
      return true;
     }
   return false;
  }

void UpdateReferenceLevels()
  {
   double o=0.0,h=0.0,l=0.0,c=0.0;
   datetime day_time=0;
   bool day_ok=GetPreviousTradingDayOHLC(o,h,l,c,day_time);
   SetLevel(0,"PDH","PDH - Previous Day High",(day_ok?h:0.0),GROUP_DAY);
   SetLevel(1,"PDL","PDL - Previous Day Low",(day_ok?l:0.0),GROUP_DAY);
   SetLevel(2,"PDO","PDO - Previous Day Open",(day_ok?o:0.0),GROUP_DAY);
   SetLevel(3,"PDC","PDC - Previous Day Close",(day_ok?c:0.0),GROUP_DAY);

   double h4h=iHigh(_Symbol,PERIOD_H4,1);
   double h4l=iLow(_Symbol,PERIOD_H4,1);
   SetLevel(4,"H4H","Previous closed H4 High",h4h,GROUP_H4);
   SetLevel(5,"H4L","Previous closed H4 Low",h4l,GROUP_H4);

   double h1h=iHigh(_Symbol,PERIOD_H1,1);
   double h1l=iLow(_Symbol,PERIOD_H1,1);
   SetLevel(6,"H1H","Previous closed H1 High",h1h,GROUP_H1);
   SetLevel(7,"H1L","Previous closed H1 Low",h1l,GROUP_H1);

   double a1=iHigh(_Symbol,PERIOD_W1,1);
   double a2=iLow(_Symbol,PERIOD_W1,1);
   double a3=(a1>0.0 && a2>0.0 ? (a1+a2)*0.5 : 0.0);
   SetLevel(8,"A1","A1 - Previous Week High",a1,GROUP_WEEK);
   SetLevel(9,"A2","A2 - Previous Week Low",a2,GROUP_WEEK);
   SetLevel(10,"A3","A3 - Previous Week Midpoint",a3,GROUP_A3);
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

// Each timeframe group has its own visibility switch. A3 belongs to the weekly group.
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
   switch(group)
     {
      case GROUP_DAY:  return "🔵";
      case GROUP_H4:   return "🔴";
      case GROUP_H1:   return "🟠";
      case GROUP_WEEK:
      case GROUP_A3:   return "🟣";
     }
   return "🔔";
  }

void DeleteObjectsByPrefix(const string prefix)
  {
   int total=ObjectsTotal(0,0,-1);
   for(int i=total-1;i>=0;i--)
     {
      string name=ObjectName(0,i,0,-1);
      if(StringFind(name,prefix)==0) ObjectDelete(0,name);
     }
  }

void DrawOneLevel(const ReferenceLevel &level)
  {
   string line_name=gPrefix+"LVL_"+level.id;
   string text_name=gPrefix+"LVL_"+level.id+"_TEXT";
   if(!IsLevelGroupVisible(level.group) || level.price<=0.0)
     {
      ObjectDelete(0,line_name);
      ObjectDelete(0,text_name);
      return;
     }

   if(ObjectFind(0,line_name)<0) ObjectCreate(0,line_name,OBJ_HLINE,0,0,level.price);
   ObjectSetDouble(0,line_name,OBJPROP_PRICE,level.price);
   ObjectSetInteger(0,line_name,OBJPROP_COLOR,LevelColor(level.group));
   ObjectSetInteger(0,line_name,OBJPROP_STYLE,LevelStyle(level.group));
   ObjectSetInteger(0,line_name,OBJPROP_WIDTH,LevelWidth(level.group));
   ObjectSetString(0,line_name,OBJPROP_TEXT,level.label);
   ObjectSetInteger(0,line_name,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,line_name,OBJPROP_HIDDEN,true);

   datetime label_time=iTime(_Symbol,(ENUM_TIMEFRAMES)_Period,0);
   if(label_time<=0) label_time=TimeCurrent();
   if(ObjectFind(0,text_name)<0) ObjectCreate(0,text_name,OBJ_TEXT,0,label_time,level.price);
   else ObjectMove(0,text_name,0,label_time,level.price);
   ObjectSetString(0,text_name,OBJPROP_TEXT,level.id+"  "+DoubleToString(level.price,GetDigits()));
   ObjectSetString(0,text_name,OBJPROP_FONT,"Arial Bold");
   ObjectSetInteger(0,text_name,OBJPROP_FONTSIZE,8);
   ObjectSetInteger(0,text_name,OBJPROP_COLOR,LevelColor(level.group));
   ObjectSetInteger(0,text_name,OBJPROP_ANCHOR,ANCHOR_LEFT);
   ObjectSetInteger(0,text_name,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,text_name,OBJPROP_HIDDEN,true);
  }

void DrawReferenceLevels()
  {
   for(int i=0;i<ArraySize(gLevels);i++) DrawOneLevel(gLevels[i]);
  }

//+------------------------------------------------------------------+
//| EMA (M5, period 20 by default)                                    |
//+------------------------------------------------------------------+
bool GetEMAValue(const int shift,double &value)
  {
   value=0.0;
   if(gEmaHandle==INVALID_HANDLE) return false;
   double buf[];
   ArraySetAsSeries(buf,true);
   if(CopyBuffer(gEmaHandle,0,shift,1,buf)<1) return false;
   if(buf[0]<=0.0 || buf[0]==EMPTY_VALUE) return false;
   value=buf[0];
   return true;
  }

void DrawEMASegment(const datetime t1,const double p1,const datetime t2,const double p2)
  {
   string name=gPrefix+"EMA_"+IntegerToString((long)t1);
   if(ObjectFind(0,name)<0) ObjectCreate(0,name,OBJ_TREND,0,t1,p1,t2,p2);
   ObjectSetInteger(0,name,OBJPROP_TIME,0,t1);
   ObjectSetDouble(0,name,OBJPROP_PRICE,0,p1);
   ObjectSetInteger(0,name,OBJPROP_TIME,1,t2);
   ObjectSetDouble(0,name,OBJPROP_PRICE,1,p2);
   ObjectSetInteger(0,name,OBJPROP_COLOR,InpEMAColor);
   ObjectSetInteger(0,name,OBJPROP_STYLE,STYLE_SOLID);
   ObjectSetInteger(0,name,OBJPROP_WIDTH,SafeLineWidth(InpEMAWidth));
   ObjectSetInteger(0,name,OBJPROP_RAY_LEFT,false);
   ObjectSetInteger(0,name,OBJPROP_RAY_RIGHT,false);
   ObjectSetInteger(0,name,OBJPROP_BACK,false);
   ObjectSetInteger(0,name,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,name,OBJPROP_HIDDEN,true);
  }

void PruneEMASegments(const datetime cutoff)
  {
   string pre=gPrefix+"EMA_";
   int total=ObjectsTotal(0,0,OBJ_TREND);
   for(int i=total-1;i>=0;i--)
     {
      string nm=ObjectName(0,i,0,OBJ_TREND);
      if(StringFind(nm,pre)!=0) continue;
      datetime t=(datetime)StringToInteger(StringSubstr(nm,StringLen(pre)));
      if(t<cutoff) ObjectDelete(0,nm);
     }
  }

void DrawEMA(const bool full)
  {
   if(!gEmaDrawOn)
     {
      DeleteObjectsByPrefix(gPrefix+"EMA_");
      gEmaNeedFull=true;
      return;
     }
   if(gEmaHandle==INVALID_HANDLE) return;
   int avail=Bars(_Symbol,InpEMATimeframe);
   if(avail<30) return;
   int bars=(int)MathMin(MathMax(20,InpEMADrawBars),avail-2);
   int need=bars+1;

   double buf[];
   datetime tm[];
   ArraySetAsSeries(buf,true);
   ArraySetAsSeries(tm,true);
   if(CopyBuffer(gEmaHandle,0,0,need,buf)<need) return;
   if(CopyTime(_Symbol,InpEMATimeframe,0,need,tm)<need) return;

   bool do_full=(full || gEmaNeedFull);
   int newest_first=(do_full ? bars-1 : 1);
   for(int s=newest_first;s>=0;s--)
     {
      if(buf[s]<=0.0 || buf[s+1]<=0.0 || buf[s]==EMPTY_VALUE || buf[s+1]==EMPTY_VALUE) continue;
      if(tm[s]<=0 || tm[s+1]<=0) continue;
      DrawEMASegment(tm[s+1],buf[s+1],tm[s],buf[s]);
     }
   if(do_full)
     {
      PruneEMASegments(tm[bars]);
      gEmaNeedFull=false;
     }
  }

//+------------------------------------------------------------------+
//| Bale / notifications                                              |
//+------------------------------------------------------------------+
string UrlEncode(const string text)
  {
   uchar src[];
   StringToCharArray(text,src,0,WHOLE_ARRAY,CP_UTF8);
   string out="";
   for(int i=0;i<ArraySize(src);i++)
     {
      int c=src[i];
      if(c==0) break;
      bool safe=((c>='A'&&c<='Z')||(c>='a'&&c<='z')||(c>='0'&&c<='9')||c=='-'||c=='_'||c=='.'||c=='~');
      if(safe) out+=CharToString((uchar)c);
      else out+=StringFormat("%%%02X",c);
     }
   return out;
  }

bool SendBale(const string msg)
  {
   if(StringLen(InpBaleBotToken)<20 || StringLen(InpBaleChatID)<3)
     {
      Print("ICT Level Alert: Bale token/chat id not configured.");
      gStatus="Bale credentials missing";
      return false;
     }

   string url="https://tapi.bale.ai/bot"+InpBaleBotToken+"/sendMessage";
   string body="chat_id="+UrlEncode(InpBaleChatID)+"&text="+UrlEncode(msg);
   char post[],result[];
   string hdr="Content-Type: application/x-www-form-urlencoded\r\n",rh="";
   int len=StringToCharArray(body,post,0,WHOLE_ARRAY,CP_UTF8);
   if(len>0) ArrayResize(post,len-1);

   ResetLastError();
   int code=WebRequest("POST",url,hdr,(int)MathMax(1000,InpBaleTimeoutMs),post,result,rh);
   int err=GetLastError();

   if(code==-1)
     {
      Print("ICT Level Alert: WebRequest error ",err," | Add https://tapi.bale.ai in Tools -> Options -> Expert Advisors -> Allow WebRequest.");
      gStatus="WebRequest not allowed";
      return false;
     }
   if(code!=200)
     {
      PrintFormat("ICT Level Alert: Bale HTTP=%d resp=%s",code,CharArrayToString(result));
      gStatus="Bale HTTP "+IntegerToString(code);
      return false;
     }
   return true;
  }

void SendNotice(const string message)
  {
   string full=message+" | Tehran "+TehranClock();
   bool any=false;

   if(InpLogAlerts) Print("[ICT Level Alert] ",full);

   if(gBaleOn)
     {
      any=true;
      if(!SendBale(full)) Print("ICT Level Alert: Bale alert FAILED.");
     }
   if(gPopupOn)
     {
      any=true;
      Alert(full);
     }
   if(gSoundOn && StringLen(InpAlertSound)>0)
     {
      any=true;
      ResetLastError();
      if(!PlaySound(InpAlertSound))
         Print("ICT Level Alert: Could not play sound file: ",InpAlertSound," | Error: ",GetLastError());
     }
   if(InpPushNotifications)
     {
      any=true;
      ResetLastError();
      if(!SendNotification(StringSubstr(full,0,250)))
         Print("ICT Level Alert: SendNotification failed. Error=",GetLastError());
     }
   if(!any)
     {
      gStatus="All alert channels are OFF";
      Print("ICT Level Alert: all alert channels are OFF.");
     }
  }

void RaiseAlert(const string short_text,const string message)
  {
   gLastAlertText=TehranClock()+"  "+short_text;
   SendNotice(message);
  }

//+------------------------------------------------------------------+
//| Touch detection                                                   |
//+------------------------------------------------------------------+
int FindTracker(const string id)
  {
   for(int i=0;i<ArraySize(gTrackers);i++)
      if(gTrackers[i].id==id) return i;
   int n=ArraySize(gTrackers);
   ArrayResize(gTrackers,n+1);
   gTrackers[n].id=id;
   gTrackers[n].level=0.0;
   gTrackers[n].last_side=0;
   gTrackers[n].in_zone=false;
   gTrackers[n].last_alert=0;
   return n;
  }

// Returns true once per touch: price enters the tolerance zone around the level,
// or jumps from one side of the level to the other between two samples.
// from_side: +1 price came from above, -1 price came from below.
bool DetectTouch(const string id,const double level,const double price,const double tol,
                 const int cooldown,const bool reset_on_change,const bool alert_allowed,int &from_side)
  {
   from_side=0;
   if(level<=0.0 || price<=0.0) return false;
   int t=FindTracker(id);

   if(reset_on_change && gTrackers[t].level>0.0 && MathAbs(gTrackers[t].level-level)>_Point*0.5)
     {
      gTrackers[t].last_side=0;
      gTrackers[t].in_zone=false;
     }
   gTrackers[t].level=level;

   int side=0;
   if(price>level+tol) side=1;
   else if(price<level-tol) side=-1;

   bool was_in_zone=gTrackers[t].in_zone;
   bool touched=false;
   if(side==0)
     {
      if(!was_in_zone && gTrackers[t].last_side!=0)
        { touched=true; from_side=gTrackers[t].last_side; }
      gTrackers[t].in_zone=true;
     }
   else
     {
      if(!was_in_zone && gTrackers[t].last_side!=0 && side!=gTrackers[t].last_side)
        { touched=true; from_side=gTrackers[t].last_side; }
      gTrackers[t].last_side=side;
      gTrackers[t].in_zone=false;
     }

   if(!touched || !alert_allowed) return false;
   datetime now=TimeCurrent();
   if(gTrackers[t].last_alert>0 && now-gTrackers[t].last_alert<cooldown) return false;
   gTrackers[t].last_alert=now;
   return true;
  }

//+------------------------------------------------------------------+
//| User lines (Draw Line tool)                                       |
//+------------------------------------------------------------------+
void RemoveUserLineAt(const int k)
  {
   int n=ArraySize(gUserLines);
   if(k<0 || k>=n) return;
   for(int i=k+1;i<n;i++) gUserLines[i-1]=gUserLines[i];
   ArrayResize(gUserLines,n-1);
  }

void LoadUserLines()
  {
   ArrayResize(gUserLines,0);
   gUserSeq=0;
   string pre=gPrefix+"USR_";
   int total=ObjectsTotal(0,0,OBJ_HLINE);
   for(int i=0;i<total;i++)
     {
      string nm=ObjectName(0,i,0,OBJ_HLINE);
      if(StringFind(nm,pre)!=0) continue;
      int n=ArraySize(gUserLines);
      ArrayResize(gUserLines,n+1);
      gUserLines[n]=nm;
      int seq=(int)StringToInteger(StringSubstr(nm,StringLen(pre)));
      if(seq>gUserSeq) gUserSeq=seq;
     }
  }

string UserLineTitle(const string name)
  {
   return "USER LINE #"+StringSubstr(name,StringLen(gPrefix+"USR_"));
  }

bool AddUserLine(const double price)
  {
   if(ArraySize(gUserLines)>=50) { gStatus="Max 50 user lines reached"; return false; }
   double p=NormalizeDouble(price,GetDigits());
   if(p<=0.0) return false;
   gUserSeq++;
   string name=gPrefix+"USR_"+IntegerToString(gUserSeq);
   if(!ObjectCreate(0,name,OBJ_HLINE,0,0,p))
     {
      gStatus="Could not create line (error "+IntegerToString(GetLastError())+")";
      return false;
     }
   ObjectSetInteger(0,name,OBJPROP_COLOR,InpUserLineColor);
   ObjectSetInteger(0,name,OBJPROP_STYLE,InpUserLineStyle);
   ObjectSetInteger(0,name,OBJPROP_WIDTH,SafeLineWidth(InpUserLineWidth));
   ObjectSetInteger(0,name,OBJPROP_BACK,false);
   ObjectSetInteger(0,name,OBJPROP_SELECTABLE,true);
   ObjectSetInteger(0,name,OBJPROP_SELECTED,false);
   ObjectSetInteger(0,name,OBJPROP_HIDDEN,false);
   ObjectSetInteger(0,name,OBJPROP_TIMEFRAMES,(long)(gUserLinesVisible ? OBJ_ALL_PERIODS : OBJ_NO_PERIODS));
   ObjectSetString(0,name,OBJPROP_TOOLTIP,UserLineTitle(name)+" @ "+DoubleToString(p,GetDigits()));

   int n=ArraySize(gUserLines);
   ArrayResize(gUserLines,n+1);
   gUserLines[n]=name;
   UpdateUserLabels();
   return true;
  }

void ClearUserLines()
  {
   for(int k=ArraySize(gUserLines)-1;k>=0;k--)
     {
      ObjectDelete(0,gUserLines[k]+"_TEXT");
      ObjectDelete(0,gUserLines[k]);
     }
   ArrayResize(gUserLines,0);
  }

void UpdateUserLabels()
  {
   datetime t=iTime(_Symbol,(ENUM_TIMEFRAMES)_Period,0);
   if(t<=0) t=TimeCurrent();
   for(int k=ArraySize(gUserLines)-1;k>=0;k--)
     {
      string nm=gUserLines[k];
      string tx=nm+"_TEXT";
      if(ObjectFind(0,nm)<0)
        {
         ObjectDelete(0,tx);
         RemoveUserLineAt(k);
         continue;
        }
      double p=ObjectGetDouble(0,nm,OBJPROP_PRICE);
      ObjectSetInteger(0,nm,OBJPROP_TIMEFRAMES,(long)(gUserLinesVisible ? OBJ_ALL_PERIODS : OBJ_NO_PERIODS));
      if(ObjectFind(0,tx)<0) ObjectCreate(0,tx,OBJ_TEXT,0,t,p);
      else ObjectMove(0,tx,0,t,p);
      ObjectSetInteger(0,tx,OBJPROP_TIMEFRAMES,(long)(gUserLinesVisible ? OBJ_ALL_PERIODS : OBJ_NO_PERIODS));
      ObjectSetString(0,tx,OBJPROP_TEXT,UserLineTitle(nm)+"  "+DoubleToString(p,GetDigits()));
      ObjectSetString(0,tx,OBJPROP_FONT,"Arial Bold");
      ObjectSetInteger(0,tx,OBJPROP_FONTSIZE,8);
      ObjectSetInteger(0,tx,OBJPROP_COLOR,InpUserLineColor);
      ObjectSetInteger(0,tx,OBJPROP_ANCHOR,ANCHOR_LEFT_LOWER);
      ObjectSetInteger(0,tx,OBJPROP_SELECTABLE,false);
      ObjectSetInteger(0,tx,OBJPROP_HIDDEN,true);
     }
  }

// Accepts English, Persian and Arabic digits; "," or Persian decimal separators.
string NormalizePriceText(const string raw)
  {
   string t="";
   int n=StringLen(raw);
   for(int i=0;i<n;i++)
     {
      ushort c=StringGetCharacter(raw,i);
      if(c>=0x06F0 && c<=0x06F9)      c=(ushort)(0x30+(c-0x06F0));
      else if(c>=0x0660 && c<=0x0669) c=(ushort)(0x30+(c-0x0660));
      else if(c==0x066B)              c=0x2E;
      else if(c==0x066C)              c=0x2C;
      if(c==0x20 || c==0x09) continue;
      t+=ShortToString(c);
     }
   if(StringFind(t,".")>=0) StringReplace(t,",","");
   else StringReplace(t,",",".");
   return t;
  }

void ActionDrawLine()
  {
   string edit=gPrefix+"EDIT_PRICE";
   if(ObjectFind(0,edit)<0) return;
   string txt=NormalizePriceText(ObjectGetString(0,edit,OBJPROP_TEXT));
   double price=StringToDouble(txt);
   double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   if(price<=0.0)
     {
      gStatus="Invalid price - type a number";
      return;
     }
   if(bid>0.0 && MathAbs(price-bid)/bid>0.5)
     {
      gStatus="Price too far from market - check the number";
      return;
     }
   if(AddUserLine(price))
      gStatus="Line drawn @ "+DoubleToString(price,GetDigits())+" (alert "+(gUserAlertOn?"ON":"OFF")+")";
  }

//+------------------------------------------------------------------+
//| Touch checks (levels, EMA, user lines)                            |
//+------------------------------------------------------------------+
void CheckTouches()
  {
   double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   if(bid<=0.0) return;
   int digits=GetDigits();
   double tol=MathMax(InpTouchTolerancePts,0.0)*_Point;
   int from_side=0;

   // Reference levels: each timeframe group independently controls drawing and alerts.
   for(int i=0;i<ArraySize(gLevels);i++)
     {
      if(gLevels[i].price<=0.0) continue;
      bool group_visible=IsLevelGroupVisible(gLevels[i].group);
      bool hit=DetectTouch("LVL_"+gLevels[i].id,gLevels[i].price,bid,tol,InpTouchCooldownSec,true,
                           (group_visible && gLevelAlertOn),from_side);
      if(hit && group_visible && gLevelAlertOn)
        {
         string emoji=LevelEmoji(gLevels[i].group);
         string msg=StringFormat("%s %s | %s | LEVEL TOUCH | %s | Level %s | Bid %s | %s",
                                 emoji,gLevels[i].id,_Symbol,gLevels[i].label,
                                 DoubleToString(gLevels[i].price,digits),DoubleToString(bid,digits),
                                 (from_side>0?"from above":"from below"));
         RaiseAlert(emoji+" "+gLevels[i].id+" | "+_Symbol+" | touched @ "+
                    DoubleToString(gLevels[i].price,digits),msg);
        }
     }

   // EMA
   double ema=0.0;
   if(GetEMAValue(0,ema))
     {
      double ema_tol=MathMax(InpEMATolerancePts,0.0)*_Point;
      bool hit=DetectTouch("EMA",ema,bid,ema_tol,InpEMACooldownSec,false,(gEmaDrawOn && gEmaAlertOn),from_side);
      if(hit && gEmaDrawOn && gEmaAlertOn)
        {
         string label=TFName(InpEMATimeframe)+" EMA"+IntegerToString(InpEMAPeriod);
         string emoji="🟡";
         string msg=StringFormat("%s %s | %s | EMA TOUCH | Price %s | Bid %s | %s",
                                 emoji,label,_Symbol,DoubleToString(ema,digits),
                                 DoubleToString(bid,digits),(from_side>0?"from above":"from below"));
         RaiseAlert(emoji+" "+label+" | "+_Symbol+" | touched @ "+DoubleToString(ema,digits),msg);
        }
     }

   // User lines
   for(int k=ArraySize(gUserLines)-1;k>=0;k--)
     {
      string nm=gUserLines[k];
      if(ObjectFind(0,nm)<0)
        {
         ObjectDelete(0,nm+"_TEXT");
         RemoveUserLineAt(k);
         continue;
        }
      double lp=ObjectGetDouble(0,nm,OBJPROP_PRICE);
      if(lp<=0.0) continue;
      bool hit=DetectTouch(nm,lp,bid,tol,InpTouchCooldownSec,true,(gUserLinesVisible && gUserAlertOn),from_side);
      if(hit && gUserLinesVisible && gUserAlertOn)
        {
         string title=UserLineTitle(nm);
         string emoji="🟢";
         string msg=StringFormat("%s %s | %s | LINE TOUCH | Level %s | Bid %s | %s",
                                 emoji,title,_Symbol,DoubleToString(lp,digits),
                                 DoubleToString(bid,digits),(from_side>0?"from above":"from below"));
         RaiseAlert(emoji+" "+title+" | "+_Symbol+" | touched @ "+DoubleToString(lp,digits),msg);
        }
     }
  }

//+------------------------------------------------------------------+
//| Panel                                                             |
//+------------------------------------------------------------------+
void SetRect(const string short_name,const int x,const int y,const int w,const int h,
             const color bg_color,const color border_color)
  {
   string obj=gPrefix+"R_"+short_name;
   if(ObjectFind(0,obj)<0) ObjectCreate(0,obj,OBJ_RECTANGLE_LABEL,0,0,0);
   ObjectSetInteger(0,obj,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,obj,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,obj,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,obj,OBJPROP_XSIZE,w);
   ObjectSetInteger(0,obj,OBJPROP_YSIZE,h);
   ObjectSetInteger(0,obj,OBJPROP_BGCOLOR,bg_color);
   ObjectSetInteger(0,obj,OBJPROP_COLOR,border_color);
   ObjectSetInteger(0,obj,OBJPROP_BORDER_TYPE,BORDER_FLAT);
   ObjectSetInteger(0,obj,OBJPROP_BACK,false);
   ObjectSetInteger(0,obj,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,obj,OBJPROP_HIDDEN,true);
  }

void SetPanelLabel(const string short_name,const string text,const int x,const int y,const color clr,
                   const int size=9,const string font="Arial")
  {
   string obj=gPrefix+"P_"+short_name;
   if(ObjectFind(0,obj)<0) ObjectCreate(0,obj,OBJ_LABEL,0,0,0);
   ObjectSetInteger(0,obj,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,obj,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,obj,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,obj,OBJPROP_COLOR,clr);
   ObjectSetInteger(0,obj,OBJPROP_FONTSIZE,size);
   ObjectSetString(0,obj,OBJPROP_FONT,font);
   ObjectSetString(0,obj,OBJPROP_TEXT,text);
   ObjectSetInteger(0,obj,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,obj,OBJPROP_HIDDEN,true);
  }

void SetPanelButton(const string short_name,const string caption,const int x,const int y,const int w,const int h,
                    const color bg_color)
  {
   string obj=gPrefix+"BTN_"+short_name;
   if(ObjectFind(0,obj)<0) ObjectCreate(0,obj,OBJ_BUTTON,0,0,0);
   ObjectSetInteger(0,obj,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,obj,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,obj,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,obj,OBJPROP_XSIZE,w);
   ObjectSetInteger(0,obj,OBJPROP_YSIZE,h);
   ObjectSetInteger(0,obj,OBJPROP_BGCOLOR,bg_color);
   ObjectSetInteger(0,obj,OBJPROP_COLOR,clrWhite);
   ObjectSetInteger(0,obj,OBJPROP_BORDER_COLOR,C_BORDER);
   ObjectSetInteger(0,obj,OBJPROP_FONTSIZE,8);
   ObjectSetString(0,obj,OBJPROP_FONT,"Arial Bold");
   ObjectSetString(0,obj,OBJPROP_TEXT,caption);
   ObjectSetInteger(0,obj,OBJPROP_BACK,false);
   ObjectSetInteger(0,obj,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,obj,OBJPROP_HIDDEN,true);
   ObjectSetInteger(0,obj,OBJPROP_STATE,false);
  }

// The edit field is created once so that typing is never interrupted by a redraw.
void EnsurePriceEdit(const int x,const int y,const int w,const int h)
  {
   string obj=gPrefix+"EDIT_PRICE";
   if(ObjectFind(0,obj)>=0) return;
   ObjectCreate(0,obj,OBJ_EDIT,0,0,0);
   ObjectSetInteger(0,obj,OBJPROP_CORNER,CORNER_LEFT_UPPER);
   ObjectSetInteger(0,obj,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,obj,OBJPROP_YDISTANCE,y);
   ObjectSetInteger(0,obj,OBJPROP_XSIZE,w);
   ObjectSetInteger(0,obj,OBJPROP_YSIZE,h);
   double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   ObjectSetString(0,obj,OBJPROP_TEXT,(bid>0.0?DoubleToString(bid,GetDigits()):""));
   ObjectSetString(0,obj,OBJPROP_FONT,"Arial");
   ObjectSetInteger(0,obj,OBJPROP_FONTSIZE,9);
   ObjectSetInteger(0,obj,OBJPROP_COLOR,clrWhite);
   ObjectSetInteger(0,obj,OBJPROP_BGCOLOR,C'30,38,50');
   ObjectSetInteger(0,obj,OBJPROP_BORDER_COLOR,C_BORDER);
   ObjectSetInteger(0,obj,OBJPROP_ALIGN,ALIGN_CENTER);
   ObjectSetInteger(0,obj,OBJPROP_READONLY,false);
   ObjectSetInteger(0,obj,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,obj,OBJPROP_HIDDEN,true);
  }

void ClearPanelDetails()
  {
   string keep1=gPrefix+"P_TITLE",keep2=gPrefix+"P_CLOCK_CAP",keep3=gPrefix+"P_CLOCK";
   string keep4=gPrefix+"BTN_PANEL_VISIBILITY",keep5=gPrefix+"R_BG",keep6=gPrefix+"R_HDR";
   int total=ObjectsTotal(0,0,-1);
   for(int i=total-1;i>=0;i--)
     {
      string name=ObjectName(0,i,0,-1);
      bool panel_obj=(StringFind(name,gPrefix+"P_")==0 || StringFind(name,gPrefix+"BTN_")==0 ||
                      StringFind(name,gPrefix+"R_")==0 || StringFind(name,gPrefix+"EDIT_")==0);
      if(!panel_obj) continue;
      if(name==keep1 || name==keep2 || name==keep3 || name==keep4 || name==keep5 || name==keep6) continue;
      ObjectDelete(0,name);
     }
  }

color OnOffColor(const bool v)
  {
   return (v ? C_ON : C_OFF);
  }

string OnOff(const bool v)
  {
   return (v ? "ON" : "OFF");
  }

string NearestInfo(const double bid)
  {
   if(bid<=0.0) return "Nearest line: --";
   double best=DBL_MAX,best_price=0.0;
   string best_name="";
   for(int i=0;i<ArraySize(gLevels);i++)
     {
      if(!IsLevelGroupVisible(gLevels[i].group) || gLevels[i].price<=0.0) continue;
      double d=MathAbs(bid-gLevels[i].price);
      if(d<best) { best=d; best_price=gLevels[i].price; best_name=gLevels[i].id; }
     }
   for(int k=0;k<ArraySize(gUserLines);k++)
     {
      if(ObjectFind(0,gUserLines[k])<0) continue;
      double p=ObjectGetDouble(0,gUserLines[k],OBJPROP_PRICE);
      if(p<=0.0) continue;
      double d=MathAbs(bid-p);
      if(d<best) { best=d; best_price=p; best_name=StringSubstr(gUserLines[k],StringLen(gPrefix)+4); best_name="USR"+best_name; }
     }
   if(best_name=="") return "Nearest line: --";
   return StringFormat("Nearest line: %s  %s   (%.0f pts)",best_name,DoubleToString(best_price,GetDigits()),best/_Point);
  }

void DrawPanel()
  {
   if(!InpShowPanel)
     {
      DeleteObjectsByPrefix(gPrefix+"P_");
      DeleteObjectsByPrefix(gPrefix+"BTN_");
      DeleteObjectsByPrefix(gPrefix+"R_");
      DeleteObjectsByPrefix(gPrefix+"EDIT_");
      return;
     }

   int W=(int)MathMax(340,InpPanelWidth);
   int x=InpPanelX,y=InpPanelY;
   int pad=12;
   int inner=W-2*pad;
   int H=(gPanelHidden ? 74 : 500);

   SetRect("BG",x,y,W,H,C_BG,C_BORDER);
   SetRect("HDR",x,y,W,30,C_HDR,C_BORDER);
   SetPanelLabel("TITLE","ICT LEVEL ALERT PRO  |  "+_Symbol,x+pad,y+8,clrWhite,10,"Arial Bold");
   SetPanelButton("PANEL_VISIBILITY",(gPanelHidden?"SHOW":"HIDE"),x+W-72,y+4,60,22,C_BTN);
   SetPanelLabel("CLOCK_CAP","TEHRAN TIME  (UTC+03:30)",x+pad,y+36,C_DIM,7,"Arial");
   SetPanelLabel("CLOCK",TehranClock(),x+pad,y+48,clrWhite,16,"Arial Bold");

   if(gPanelHidden)
     {
      if(gDetailsDrawn) { ClearPanelDetails(); gDetailsDrawn=false; }
      return;
     }
   gDetailsDrawn=true;

   SetPanelLabel("SRV","SERVER  "+TimeToString(TimeCurrent(),TIME_SECONDS),x+W-170,y+40,C_TXT,8,"Arial");
   SetPanelLabel("DATE","DATE      "+TimeToString(TehranTime(),TIME_DATE),x+W-170,y+56,C_DIM,8,"Arial");
   SetPanelLabel("STATUS","Status: "+gStatus,x+pad,y+78,C_TXT,8,"Arial");

   double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   int digits=GetDigits();
   double spread=((bid>0.0 && ask>0.0) ? (ask-bid)/_Point : 0.0);
   double ema=0.0;
   bool ema_ok=GetEMAValue(0,ema);

   int active=0;
   for(int i=0;i<ArraySize(gLevels);i++) if(gLevels[i].price>0.0) active++;

   //--- Market
   SetRect("SEP1",x+pad,y+96,inner,1,C_SEP,C_SEP);
   SetPanelLabel("SEC_MKT","MARKET",x+pad,y+100,C_SEC,7,"Arial Bold");
   SetPanelLabel("BID",StringFormat("Bid %s    Spread %.0f pts",DoubleToString(bid,digits),spread),x+pad,y+114,clrWhite,9,"Arial Bold");
   SetPanelLabel("NEAR",NearestInfo(bid),x+pad,y+130,C_TXT,8,"Arial");
   string ema_txt=TFName(InpEMATimeframe)+" EMA"+IntegerToString(InpEMAPeriod)+": "+
                  (ema_ok ? DoubleToString(ema,digits)+StringFormat("   (%.0f pts)",(bid>0.0?MathAbs(bid-ema)/_Point:0.0)) : "--");
   SetPanelLabel("EMAINFO",ema_txt,x+pad,y+146,InpEMAColor,8,"Arial");

   //--- Alert channels
   int bw3=(inner-12)/3;
   SetRect("SEP2",x+pad,y+166,inner,1,C_SEP,C_SEP);
   SetPanelLabel("SEC_CH","ALERT CHANNELS",x+pad,y+170,C_SEC,7,"Arial Bold");
   SetPanelButton("BALE","BALE: "+OnOff(gBaleOn),x+pad,y+184,bw3,24,OnOffColor(gBaleOn));
   SetPanelButton("POPUP","POPUP: "+OnOff(gPopupOn),x+pad+bw3+6,y+184,bw3,24,OnOffColor(gPopupOn));
   SetPanelButton("SOUND","SOUND: "+OnOff(gSoundOn),x+pad+2*(bw3+6),y+184,bw3,24,OnOffColor(gSoundOn));

   //--- Independent timeframe visibility controls (each also gates that group's alerts)
   int bw2=(inner-6)/2;
   SetRect("SEP3",x+pad,y+216,inner,1,C_SEP,C_SEP);
   SetPanelLabel("SEC_TOUCH","LEVEL GROUP VISIBILITY  (OFF = HIDE + NO ALERT)",x+pad,y+220,C_SEC,7,"Arial Bold");
   SetPanelButton("DAY_SHOW","D1 OHLC: "+OnOff(gDayVisible),x+pad,y+234,bw2,24,OnOffColor(gDayVisible));
   SetPanelButton("H4_SHOW","H4 LEVELS: "+OnOff(gH4Visible),x+pad+bw2+6,y+234,bw2,24,OnOffColor(gH4Visible));
   SetPanelButton("H1_SHOW","H1 LEVELS: "+OnOff(gH1Visible),x+pad,y+262,bw2,24,OnOffColor(gH1Visible));
   SetPanelButton("WEEK_SHOW","W1 A1/A2/A3: "+OnOff(gWeekVisible),x+pad+bw2+6,y+262,bw2,24,OnOffColor(gWeekVisible));
   SetPanelButton("LEVEL_ALERT","ALL LEVEL ALERTS: "+OnOff(gLevelAlertOn),x+pad,y+290,inner,24,OnOffColor(gLevelAlertOn));
   SetPanelButton("EMA_DRAW",TFName(InpEMATimeframe)+" EMA"+IntegerToString(InpEMAPeriod)+" LINE: "+OnOff(gEmaDrawOn),
                  x+pad,y+318,bw2,24,OnOffColor(gEmaDrawOn));
   SetPanelButton("EMA_ALERT","EMA TOUCH ALERT: "+OnOff(gEmaAlertOn),x+pad+bw2+6,y+318,bw2,24,OnOffColor(gEmaAlertOn));

   //--- Draw line
   SetRect("SEP4",x+pad,y+350,inner,1,C_SEP,C_SEP);
   SetPanelLabel("SEC_DRAW","DRAW LINE  (touch alert goes to Bale)",x+pad,y+354,C_SEC,7,"Arial Bold");
   SetPanelLabel("PRICE_CAP","Price",x+pad,y+374,C_TXT,8,"Arial");
   EnsurePriceEdit(x+pad+38,y+368,120,24);
   SetPanelButton("DRAW_LINE","DRAW LINE",x+pad+164,y+368,90,24,C_BTN);
   SetPanelButton("CLEAR_LINES","CLEAR LINES",x+pad+260,y+368,inner-260,24,C_OFF);
   SetPanelButton("USER_LINES_SHOW","USER LINES: "+OnOff(gUserLinesVisible),x+pad,y+398,bw3,24,OnOffColor(gUserLinesVisible));
   SetPanelButton("USER_ALERT","LINE ALERT: "+OnOff(gUserAlertOn),x+pad+bw3+6,y+398,bw3,24,OnOffColor(gUserAlertOn));
   SetPanelButton("TEST_ALERT","TEST ALERT",x+pad+2*(bw3+6),y+398,bw3,24,C_TEST);

   //--- Footer
   SetRect("SEP5",x+pad,y+428,inner,1,C_SEP,C_SEP);
   SetPanelLabel("INFO",StringFormat("Levels %d active  |  User lines %d  |  Tolerance %.0f pts",
                                     active,ArraySize(gUserLines),InpTouchTolerancePts),x+pad,y+434,C_DIM,8,"Arial");
   SetPanelLabel("LAST","Last alert: "+StringSubstr(gLastAlertText,0,70),x+pad,y+450,C_TXT,8,"Arial");
  }

//+------------------------------------------------------------------+
//| Main cycle                                                        |
//+------------------------------------------------------------------+
void RunCycle()
  {
   // Levels: refresh values every cycle; redraw when changed or on a new M1 bar (moves the labels).
   double old_prices[11];
   for(int i=0;i<ArraySize(gLevels);i++) old_prices[i]=gLevels[i].price;
   UpdateReferenceLevels();
   bool changed=false;
   for(int i=0;i<ArraySize(gLevels);i++)
      if(MathAbs(old_prices[i]-gLevels[i].price)>_Point*0.1) { changed=true; break; }

   datetime m1=iTime(_Symbol,PERIOD_M1,0);
   bool new_m1=(m1>0 && m1!=gLastM1Bar);
   if(new_m1) gLastM1Bar=m1;
   if(changed || new_m1) DrawReferenceLevels();
   UpdateUserLabels();

   // EMA
   datetime eb=iTime(_Symbol,InpEMATimeframe,0);
   bool new_ema_bar=(eb>0 && eb!=gLastEmaBar);
   if(new_ema_bar) gLastEmaBar=eb;
   DrawEMA(new_ema_bar);

   CheckTouches();
   DrawPanel();

   // Tehran clock in the Experts log
   if(InpLogClockEveryMin>0)
     {
      datetime now=TimeLocal();
      if(gLastClockLog==0 || now-gLastClockLog>=InpLogClockEveryMin*60)
        {
         gLastClockLog=now;
         Print("Tehran time: ",TimeToString(TehranTime(),TIME_DATE|TIME_SECONDS),
               " | Server time: ",TimeToString(TimeCurrent(),TIME_DATE|TIME_SECONDS));
        }
     }
   ChartRedraw(0);
  }

//+------------------------------------------------------------------+
//| Expert Advisor lifecycle                                          |
//+------------------------------------------------------------------+
int OnInit()
  {
   gBaleOn=InpBaleAlerts;
   gPopupOn=InpPopupAlerts;
   gSoundOn=InpSoundAlerts;
   gLevelAlertOn=InpAlertOnLevelTouch;
   gEmaDrawOn=InpEMADrawOnChart;
   gEmaAlertOn=InpEMAAlertOnTouch;
   gUserAlertOn=InpAlertOnUserLines;
   gUserLinesVisible=InpUserLinesDrawOnChart;
   gEmaNeedFull=true;
   gLastClockLog=0;

   gEmaHandle=iMA(_Symbol,InpEMATimeframe,(int)MathMax(1,InpEMAPeriod),0,MODE_EMA,PRICE_CLOSE);
   if(gEmaHandle==INVALID_HANDLE)
      Print("ICT Level Alert: could not create EMA handle. Error=",GetLastError());

   LoadUserLines();
   gLastEmaBar=iTime(_Symbol,InpEMATimeframe,0);
   gLastM1Bar=iTime(_Symbol,PERIOD_M1,0);

   UpdateReferenceLevels();
   DrawReferenceLevels();
   UpdateUserLabels();
   DrawEMA(true);
   gStatus="Running";
   DrawPanel();

   if(!EventSetTimer((int)MathMax(1,InpTimerSeconds)))
      Print("ICT Level Alert: EventSetTimer failed; OnTick will continue checking.");
   Print("ICT Level Alert started. Tehran time: ",TimeToString(TehranTime(),TIME_DATE|TIME_SECONDS));
   ChartRedraw(0);
   return INIT_SUCCEEDED;
  }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   if(gEmaHandle!=INVALID_HANDLE) IndicatorRelease(gEmaHandle);

   if(reason!=REASON_CHARTCHANGE)
     {
      // User lines survive restarts / recompiles; they are removed only when the EA is removed.
      string keep=gPrefix+"USR_";
      int total=ObjectsTotal(0,0,-1);
      for(int i=total-1;i>=0;i--)
        {
         string nm=ObjectName(0,i,0,-1);
         if(StringFind(nm,gPrefix)!=0) continue;
         if(reason!=REASON_REMOVE && StringFind(nm,keep)==0) continue;
         ObjectDelete(0,nm);
        }
     }
   ChartRedraw(0);
  }

void OnTick()
  {
   CheckTouches();
  }

void OnTimer()
  {
   RunCycle();
  }

void OnChartEvent(const int id,const long &lparam,const double &dparam,const string &sparam)
  {
   if(id==CHARTEVENT_OBJECT_DRAG)
     {
      if(StringFind(sparam,gPrefix+"USR_")==0)
        {
         UpdateUserLabels();
         ChartRedraw(0);
        }
      return;
     }
   if(id!=CHARTEVENT_OBJECT_CLICK) return;
   if(StringFind(sparam,gPrefix+"BTN_")!=0) return;

   if(sparam==gPrefix+"BTN_PANEL_VISIBILITY")
     {
      gPanelHidden=!gPanelHidden;
     }
   else if(sparam==gPrefix+"BTN_BALE")
     {
      gBaleOn=!gBaleOn;
      gStatus="Bale alert "+OnOff(gBaleOn);
     }
   else if(sparam==gPrefix+"BTN_POPUP")
     {
      gPopupOn=!gPopupOn;
      gStatus="Popup alert "+OnOff(gPopupOn);
     }
   else if(sparam==gPrefix+"BTN_SOUND")
     {
      gSoundOn=!gSoundOn;
      gStatus="Sound alert "+OnOff(gSoundOn);
     }
   else if(sparam==gPrefix+"BTN_DAY_SHOW")
     {
      gDayVisible=!gDayVisible;
      DrawReferenceLevels();
      gStatus="D1 OHLC lines and alerts "+OnOff(gDayVisible);
     }
   else if(sparam==gPrefix+"BTN_H4_SHOW")
     {
      gH4Visible=!gH4Visible;
      DrawReferenceLevels();
      gStatus="H4 level lines and alerts "+OnOff(gH4Visible);
     }
   else if(sparam==gPrefix+"BTN_H1_SHOW")
     {
      gH1Visible=!gH1Visible;
      DrawReferenceLevels();
      gStatus="H1 level lines and alerts "+OnOff(gH1Visible);
     }
   else if(sparam==gPrefix+"BTN_WEEK_SHOW")
     {
      gWeekVisible=!gWeekVisible;
      DrawReferenceLevels();
      gStatus="Weekly A1/A2/A3 lines and alerts "+OnOff(gWeekVisible);
     }
   else if(sparam==gPrefix+"BTN_LEVEL_ALERT")
     {
      gLevelAlertOn=!gLevelAlertOn;
      gStatus="Level touch alert "+OnOff(gLevelAlertOn);
     }
   else if(sparam==gPrefix+"BTN_EMA_DRAW")
     {
      gEmaDrawOn=!gEmaDrawOn;
      gEmaNeedFull=true;
      DrawEMA(true);
      gStatus="EMA line and its touch alerts "+OnOff(gEmaDrawOn);
     }
   else if(sparam==gPrefix+"BTN_EMA_ALERT")
     {
      gEmaAlertOn=!gEmaAlertOn;
      gStatus="EMA touch alert "+OnOff(gEmaAlertOn);
     }
   else if(sparam==gPrefix+"BTN_USER_LINES_SHOW")
     {
      gUserLinesVisible=!gUserLinesVisible;
      UpdateUserLabels();
      gStatus="User lines and their touch alerts "+OnOff(gUserLinesVisible);
     }
   else if(sparam==gPrefix+"BTN_USER_ALERT")
     {
      gUserAlertOn=!gUserAlertOn;
      gStatus="User line alert "+OnOff(gUserAlertOn);
     }
   else if(sparam==gPrefix+"BTN_DRAW_LINE")
     {
      ActionDrawLine();
     }
   else if(sparam==gPrefix+"BTN_CLEAR_LINES")
     {
      ClearUserLines();
      gStatus="All user lines removed";
     }
   else if(sparam==gPrefix+"BTN_TEST_ALERT")
     {
      SendNotice("🧪 TEST ALERT | "+_Symbol+" | ICT Level Alert Pro | Bid "+
                 DoubleToString(SymbolInfoDouble(_Symbol,SYMBOL_BID),GetDigits()));
      gStatus="Test alert sent";
     }
   else return;

   ObjectSetInteger(0,sparam,OBJPROP_STATE,false);
   DrawPanel();
   ChartRedraw(0);
  }
//+------------------------------------------------------------------+

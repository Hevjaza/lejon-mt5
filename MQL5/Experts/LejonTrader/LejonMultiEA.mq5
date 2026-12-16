//+------------------------------------------------------------------+
//|                                               LejonMultiEA.mq5   |
//|  EN robot på EN graf som handlar en hel korg av symboler:        |
//|  metaller, index, valutor och krypto (t.ex. XAUUSD, NAS100,      |
//|  EURGBP, BTCUSD ...). Små positioner, fast liten risk.           |
//|                                                                  |
//|  Strategi (öppen och enkel, ingen "AI"), per symbol på M15:      |
//|   1. Trend: EMA 50 över EMA 200, priset över EMA 200 och EMA 50  |
//|      lutar uppåt => upptrend (spegelvänt för nedtrend).          |
//|   2. Utbrott: ett stängt ljus stänger över det högsta av de      |
//|      senaste 20 ljusen (Donchian) i upptrend => KÖP.             |
//|      Stänger under det lägsta i nedtrend => SÄLJ.                |
//|   3. Filter: inte för vild marknad (ATR), utbrottsljuset inte    |
//|      för stort, priset inte för långt från EMA 50, låg spread.   |
//|   4. Skydd: SL = 2 × ATR, TP = 3 × ATR, break-even och trailing. |
//|                                                                  |
//|  Säkerhet: 0,25 % risk per affär, max 1 affär per symbol,        |
//|  max 6 öppna totalt, daglig förlustgräns 3 % som stoppar allt,   |
//|  spreadfilter, marknadstider, rollover-paus, fredagsstopp,       |
//|  demolås. Ingen martingale, inget grid.                          |
//|                                                                  |
//|  Syns överallt: färgpanel på grafen, pilar på symbolernas grafer,|
//|  push-notiser till iPhone och ordrar märkta "Lejon Multi".       |
//|                                                                  |
//|  Eget magiskt nummer (2801xx) => krockar inte med LejonTrader    |
//|  (2601xx) eller LejonScalper (2701xx).                           |
//|                                                                  |
//|  Inte finansiell rådgivning. Ingen vinstgaranti.                 |
//|  Testa alltid på demokonto först. CFD och hävstång innebär       |
//|  hög risk att förlora pengar.                                    |
//+------------------------------------------------------------------+
#property copyright   "Lejon / Hevar (Hevjaza)"
#property link        "https://github.com/Hevjaza/lejon-mt5"
#property version     "1.01"
#property description "LejonMulti 1.01: en robot, en graf, en hel korg av symboler (M15 trend + utbrott). SL på varje affär, 0,25 % risk, daglig förlustgräns. Ingen vinstgaranti. Testa på demokonto först."

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\AccountInfo.mqh>

//--- ===================== ALLMÄNT =====================
input group "=== Allmänt ==="
input string InpSymbols            = "XAUUSD,XPTUSD,GER40,NAS100,EURGBP,NZDUSD,USDSGD,BTCUSD,DOGEUSD,ADAUSD"; // Symboler, kommaseparerade
input string InpSymbolSuffix       = "";     // Ändelse på symbolnamn hos mäklaren (t.ex. ".a"), tomt = ingen
input long   InpMagicNumber        = 280101; // Magiskt nummer (2801xx = LejonMulti)
input bool   InpDemoOnly           = true;   // Handla bara på demokonto (rekommenderas)
input int    InpSlippagePoints     = 50;     // Max avvikelse i punkter vid order
input bool   InpAllowLongs         = true;   // Tillåt köp
input bool   InpAllowShorts        = true;   // Tillåt sälj
input bool   InpSingleInstance     = true;   // Dubbelskydd: bara EN Lejon Multi per magiskt nummer i terminalen (fler grafer stängs av)
input bool   InpBlockOtherLejon    = true;   // Dubbelskydd: ingen ny affär om en annan Lejon-robot redan har en affär på symbolen
input int    InpMinSecBetweenOpens = 60;     // Dubbelskydd: minst så många sekunder mellan två öppningar på samma symbol (alla Lejon-robotar)

//--- ===================== SYNS PÅ IPHONE OCH GRAF =====================
input group "=== Notiser, panel och pilar ==="
input bool   PushNotify            = true;   // Push-notiser till iPhone (kräver MetaQuotes ID i Verktyg → Alternativ → Meddelanden)
input bool   InpShowPanel          = true;   // Visa färgpanelen på grafen
input bool   InpDrawArrows         = true;   // Rita köp/sälj-pilar på symbolernas grafer (om de är öppna)
input int    InpPanelFontSize      = 9;      // Textstorlek i panelen

//--- ===================== RISK =====================
input group "=== Risk och affärshantering ==="
input double InpRiskPercent        = 0.25;   // Risk per affär (% av kontot)
input bool   InpUseRiskLots        = false;  // Lot från risk-% (av = fast lot nedan; rekommenderas AV)
input double InpFixedLots          = 0.01;   // Fast lotstorlek (standard 0,01)
input double InpMaxLots            = 0.02;   // Max lot (normalt 0,02). Spärr: aldrig över 0,03 oavsett inställning
input double InpDailyMaxLossPct    = 3.0;    // Daglig förlustgräns (% av morgonens kapital) – stoppar all handel
input bool   InpCloseOnDailyLimit  = true;   // Stäng robotens affärer när dagsgränsen nås
input int    InpMaxOpenTotal       = 6;      // Max öppna affärer totalt (1 per symbol)
input int    InpMaxTradesPerDay    = 20;     // Max nya affärer per dag totalt (0 = obegränsat)
input double InpSlAtrMult          = 2.0;    // Stop-loss = X × ATR
input double InpTpAtrMult          = 3.0;    // Take-profit = X × ATR
input bool   InpUseBreakEven       = true;   // Flytta stopp till ingång när affären gått plus
input double InpBreakEvenR         = 1.0;    // Break-even vid så många R (1 R = stoppavståndet)
input double InpBreakEvenLockR     = 0.1;    // Lås in så många R vid break-even (täcker kostnader)
input bool   InpUseTrailing        = true;   // Släpande stopp (trailing)
input double InpTrailStartR        = 1.5;    // Starta trailing vid så många R
input double InpTrailAtrMult       = 2.0;    // Trailing-avstånd = X × ATR
input int    InpCooldownBars       = 4;      // Vila (antal ljus) på samma symbol efter stängd affär
input double InpCommissionPerLot   = 2.25;   // Kommission per sida per lot för valutor/metaller (kontovaluta, 0 = ingen)

//--- ===================== STRATEGI =====================
input group "=== Strategi (trend + utbrott) ==="
input ENUM_TIMEFRAMES InpSignalTF  = PERIOD_M15; // Tidsram för signaler (oberoende av grafen)
input int    InpFastEma            = 50;     // Snabb EMA (trend)
input int    InpSlowEma            = 200;    // Långsam EMA (trend)
input int    InpSlopeBars          = 3;      // EMA 50 ska luta över så många ljus
input int    InpDonchianBars       = 20;     // Utbrott över högsta/lägsta av så många ljus
input double InpBreakoutAtrBuffer  = 0.0;    // Stängning måste vara X × ATR bortom kanalen (0 = precis över)
input int    InpAtrPeriod          = 14;     // ATR-period
input int    InpAtrAvgPeriod       = 100;    // Antal ljus för snitt-ATR
input double InpMaxAtrRatio        = 3.0;    // Handla inte om ATR > X × snitt-ATR (0 = av)
input double InpMaxSignalBarAtr    = 2.5;    // Hoppa över om utbrottsljuset är större än X × ATR (0 = av)
input double InpMaxDistEmaAtr      = 3.0;    // Hoppa över om priset är mer än X × ATR från EMA 50 (0 = av)
input int    InpEntryWindowMin     = 5;      // Hur många minuter in i nya ljuset en signal får användas

//--- ===================== KOSTNADER OCH TIDER =====================
input group "=== Spread och handelstider (serverns klocka) ==="
input double InpMaxSpreadAtrPct    = 10.0;   // Max spread i % av ATR (10 = spreaden högst 10 % av en normal rörelse)
input int    InpMaxSpreadPoints    = 0;      // Extra hård spreadgräns i punkter (0 = av)
input bool   InpUseMarketHours     = true;   // Handla bara när mäklarens handelstid för symbolen är öppen
input int    InpMaxTickAgeSec      = 600;    // Hoppa över om senaste kursen är äldre än så många sekunder
input bool   InpAvoidRollover      = true;   // Ingen ny affär runt dygnsskiftet (bred spread)
input int    InpRolloverStartHour  = 23;     // Rollover-paus start, timme
input int    InpRolloverStartMin   = 45;     // Rollover-paus start, minut
input int    InpRolloverEndHour    = 1;      // Rollover-paus slut, timme
input int    InpRolloverEndMin     = 15;     // Rollover-paus slut, minut
input int    InpFridayStopHour     = 21;     // Inga nya affärer fredag från denna timme, ej krypto (-1 = av)
input bool   InpCryptoWeekend      = true;   // Krypto: handla även på helgen

//--- objekt från standardbiblioteket
CTrade        m_trade;
CPositionInfo m_position;
CAccountInfo  m_account;

//--- en rad per symbol i korgen
struct SymState
{
   string   name;        // fullständigt namn hos mäklaren
   bool     ok;          // går att handla
   bool     isCrypto;
   bool     useComm;     // kommission räknas (valutor/metaller)
   int      hFast;
   int      hSlow;
   int      hAtr;
   datetime lastBar;     // senast behandlade ljus
   int      pendingDir;  // +1 köp, -1 sälj, 0 ingen
   datetime pendingBar;
   double   pendingAtr;
   string   info;        // kort svensk förklaring till panelen
   double   realized;    // dagens stängda resultat (netto)
   int      trades;      // dagens nya affärer
   datetime lastExit;    // senaste stängning idag
};

SymState g_s[];
int      g_n = 0;
int      g_okCount = 0;

//--- tillstånd
int      g_dayKey          = 0;
double   g_dayStartEquity  = 0.0;
bool     g_dailyLimitHit   = false;
bool     g_demoBlocked     = false;
bool     g_isHedging       = true;
bool     g_isTester        = false;
bool     g_drawAllowed     = true;
double   g_scale           = 1.0;    // skärmskala (DPI) för panelen
double   g_riskPercent     = 0.25;
double   g_dailyMaxLossPct = 3.0;
int      g_maxOpenTotal    = 6;

//--- dagens statistik (läses från historiken, bara denna robots affärer)
double   g_realizedToday   = 0.0;
int      g_tradesToday     = 0;
int      g_winsToday       = 0;
int      g_lossesToday     = 0;
bool     g_statsDirty      = true;
ulong    g_lastStatsMs     = 0;
ulong    g_lastPanelMs     = 0;
datetime g_lastModifyFail  = 0;

//--- push-kö (MT5 tillåter högst ca 10 notiser per minut)
string   g_pushQ[];
ulong    g_lastPushMs      = 0;

const string EA_NAME      = "LejonMulti";
const string ORDER_TAG    = "Lejon Multi";
const string PANEL_PREFIX = "LejonMultiPanel_";
const string MARK_PREFIX  = "LejonMulti_";
const int    MAX_SYMBOLS  = 30;
const int    PANEL_COLS   = 6;

//+------------------------------------------------------------------+
//| Små hjälpfunktioner                                               |
//+------------------------------------------------------------------+
string SvNum(const double value, const int digits)
{
   string s = DoubleToString(value, digits);
   StringReplace(s, ".", ",");
   return s;
}

string Signed(const double value, const int digits)
{
   return (value >= 0.0 ? "+" : "") + SvNum(value, digits);
}

string TrimStr(string s)
{
   StringTrimLeft(s);
   StringTrimRight(s);
   return s;
}

string Cut(const string s, const int maxLen)
{
   if(StringLen(s) <= maxLen)
      return s;
   return StringSubstr(s, 0, maxLen - 1) + "…";
}

int IntMax(const int a, const int b)
{
   return (a > b ? a : b);
}

double ClampD(const double value, const double lo, const double hi)
{
   if(value < lo)
      return lo;
   if(value > hi)
      return hi;
   return value;
}

int VolumeDigits(const double step)
{
   if(step <= 0.0)
      return 2;
   int digits = 0;
   double s = step;
   while(digits < 8 && MathAbs(s - MathRound(s)) > 1.0e-8)
   {
      s *= 10.0;
      digits++;
   }
   return digits;
}

string LotText(const string sym, const double lots)
{
   return DoubleToString(lots, VolumeDigits(SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP)));
}

string PriceText(const string sym, const double price)
{
   return DoubleToString(price, (int)SymbolInfoInteger(sym, SYMBOL_DIGITS));
}

double NormPrice(const string sym, const double price)
{
   const double ts = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
   const int    dg = (int)SymbolInfoInteger(sym, SYMBOL_DIGITS);
   double p = price;
   if(ts > 0.0)
      p = MathRound(p / ts) * ts;
   return NormalizeDouble(p, dg);
}

string TfText(const ENUM_TIMEFRAMES tf)
{
   string s = EnumToString(tf);
   StringReplace(s, "PERIOD_", "");
   return s;
}

int MinutesOfDay(const int hour, const int minute)
{
   return hour * 60 + minute;
}

int FindSymbol(const string sym)
{
   for(int i = 0; i < g_n; i++)
      if(g_s[i].name == sym)
         return i;
   return -1;
}

bool IsDemoAllowed()
{
   if(!InpDemoOnly)
      return true;
   if(g_isTester)
      return true;
   return (m_account.TradeMode() == ACCOUNT_TRADE_MODE_DEMO);
}

bool DetectCrypto(const string sym)
{
   string u = sym;
   StringToUpper(u);
   string path = SymbolInfoString(sym, SYMBOL_PATH);
   StringToUpper(path);
   if(StringFind(path, "CRYPTO") >= 0)
      return true;
   const string keys[] = {"BTC", "ETH", "XBT", "LTC", "SOL", "XRP", "DOGE", "ADA", "BNB", "DOT", "LINK", "AVAX", "MATIC", "TRX", "SHIB"};
   for(int i = 0; i < ArraySize(keys); i++)
      if(StringFind(u, keys[i]) >= 0)
         return true;
   return false;
}

bool DetectCommission(const string sym)
{
   const long mode = SymbolInfoInteger(sym, SYMBOL_TRADE_CALC_MODE);
   if(mode == SYMBOL_CALC_MODE_FOREX || mode == SYMBOL_CALC_MODE_FOREX_NO_LEVERAGE)
      return true;
   string u = sym;
   StringToUpper(u);
   return (StringFind(u, "XAU") == 0 || StringFind(u, "XAG") == 0 ||
           StringFind(u, "XPT") == 0 || StringFind(u, "XPD") == 0);
}

//+------------------------------------------------------------------+
//| Push-notiser (kö, högst en var 6:e sekund)                        |
//+------------------------------------------------------------------+
void Notify(const string message)
{
   Print(message);                       // syns alltid i fliken Experter
   if(!PushNotify || g_isTester)
      return;
   string text = message;
   if(StringLen(text) > 255)
      text = StringSubstr(text, 0, 255);
   int n = ArraySize(g_pushQ);
   if(n >= 20)                           // skydd: släng den äldsta
   {
      ArrayRemove(g_pushQ, 0, 1);
      n = ArraySize(g_pushQ);
   }
   ArrayResize(g_pushQ, n + 1, 8);
   g_pushQ[n] = text;
}

void FlushPush()
{
   if(ArraySize(g_pushQ) == 0)
      return;
   const ulong now = GetTickCount64();
   if(g_lastPushMs > 0 && now - g_lastPushMs < 6500)
      return;
   g_lastPushMs = now;
   const string text = g_pushQ[0];
   ArrayRemove(g_pushQ, 0, 1);
   if(!SendNotification(text))
      Print(EA_NAME, ": Push misslyckades (fel ", GetLastError(),
            "). Kolla MetaQuotes ID under Verktyg → Alternativ → Meddelanden.");
}

//+------------------------------------------------------------------+
//| Pilar och etiketter på alla öppna grafer för symbolen             |
//+------------------------------------------------------------------+
void DrawOnChart(const long chartId, const string name, const ENUM_OBJECT type,
                 const datetime t, const double price, const color clr, const string text)
{
   if(ObjectFind(chartId, name) >= 0)
      return;
   if(!ObjectCreate(chartId, name, type, 0, t, price))
      return;
   ObjectSetInteger(chartId, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(chartId, name, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(chartId, name, OBJPROP_HIDDEN, true);
   if(type == OBJ_TEXT)
   {
      ObjectSetString(chartId, name, OBJPROP_TEXT, Cut(text, 60));
      ObjectSetString(chartId, name, OBJPROP_FONT, "Arial Bold");
      ObjectSetInteger(chartId, name, OBJPROP_FONTSIZE, 8);
      ObjectSetInteger(chartId, name, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER);
   }
   else
   {
      ObjectSetInteger(chartId, name, OBJPROP_WIDTH, 3);
   }
}

void DrawTradeMark(const string sym, const string key, const ENUM_OBJECT arrowType,
                   const datetime t, const double price, const color clr, const string text)
{
   if(!InpDrawArrows || !g_drawAllowed)
      return;
   long id = ChartFirst();
   int guard = 0;
   while(id >= 0 && guard < 100)
   {
      if(ChartSymbol(id) == sym)
      {
         DrawOnChart(id, MARK_PREFIX + key + "_a", arrowType, t, price, clr, "");
         DrawOnChart(id, MARK_PREFIX + key + "_t", OBJ_TEXT, t, price, clr, text);
         ChartRedraw(id);
      }
      id = ChartNext(id);
      guard++;
   }
}

//+------------------------------------------------------------------+
//| Positioner                                                        |
//+------------------------------------------------------------------+
bool IsOurs()
{
   return (m_position.Magic() == InpMagicNumber);
}

//+------------------------------------------------------------------+
//| Dubbelskydd (1.01): ett exemplar per magic + lås per symbol       |
//+------------------------------------------------------------------+
double g_token      = 0.0;
bool   g_ownLock    = false;
bool   g_dupBlocked = false;
string LockName() { return "LejonMulti_lock_" + IntegerToString(InpMagicNumber); }
string HbName()   { return "LejonMulti_hb_"   + IntegerToString(InpMagicNumber); }

double MakeToken()
{
   MathSrand((int)(GetTickCount() ^ (uint)(ChartID() & 0x7FFFFFFF)));
   return 1.0 + (double)(GetMicrosecondCount() % 1000000) * 1000000.0 + (double)MathRand() * 30.0 + (double)(MathRand() % 30);
}

bool AcquireInstanceLock()
{
   if(g_token <= 0.0)
      g_token = MakeToken();
   const string lk = LockName();
   const string hb = HbName();
   if(!GlobalVariableCheck(lk))
      GlobalVariableTemp(lk);                 // försvinner när terminalen stängs
   if(GlobalVariableSetOnCondition(lk, g_token, 0.0))
      g_ownLock = true;
   else
   {
      // Lås finns. Ta över bara om ägaren inte har levt på 30 sekunder (t.ex. krasch).
      const double last = (GlobalVariableCheck(hb) ? GlobalVariableGet(hb) : 0.0);
      if((double)TimeLocal() - last > 30.0)
      {
         const double cur = GlobalVariableGet(lk);
         g_ownLock = GlobalVariableSetOnCondition(lk, g_token, cur);
      }
   }
   if(g_ownLock)
      GlobalVariableSet(hb, (double)TimeLocal());
   return g_ownLock;
}

void RefreshInstanceLock()
{
   if(!g_ownLock)
      return;
   if(GlobalVariableGet(LockName()) != g_token)
   {
      g_ownLock    = false;
      g_dupBlocked = true;
      Notify(EA_NAME + ": en annan Lejon Multi med samma magiska nummer tog över. Den här slutar handla – ta bort den från grafen.");
      return;
   }
   GlobalVariableSet(HbName(), (double)TimeLocal());
}

void ReleaseInstanceLock()
{
   if(g_ownLock)
      GlobalVariableSetOnCondition(LockName(), 0.0, g_token);
   g_ownLock = false;
}

bool IsLejonMagic(const long m)
{
   const long fam = m / 100;
   return (fam == 2601 || fam == 2701 || fam == 2801);
}

// Har en ANNAN Lejon-robot (annat magiskt nummer) en affär på symbolen?
bool OtherLejonPositionOn(const string sym)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i))
         continue;
      if(m_position.Symbol() != sym)
         continue;
      const long mg = m_position.Magic();
      if(mg != InpMagicNumber && IsLejonMagic(mg))
         return true;
   }
   return false;
}

// Lås per symbol som delas av alla Lejon-robotar i terminalen (hindrar två order samma sekund)
bool LockSymbol(const string sym)
{
   if(g_isTester)
      return true;
   const string lk = "Lejon_sym_" + sym;
   const string ts = "Lejon_symt_" + sym;
   if(!GlobalVariableCheck(lk))
      GlobalVariableTemp(lk);
   if(GlobalVariableSetOnCondition(lk, g_token, 0.0))
   {
      GlobalVariableSet(ts, (double)TimeLocal());
      return true;
   }
   const double since = (GlobalVariableCheck(ts) ? GlobalVariableGet(ts) : 0.0);
   if((double)TimeLocal() - since > 15.0)     // hängande lås
   {
      if(GlobalVariableSetOnCondition(lk, g_token, GlobalVariableGet(lk)))
      {
         GlobalVariableSet(ts, (double)TimeLocal());
         return true;
      }
   }
   return false;
}

void UnlockSymbol(const string sym)
{
   if(g_isTester)
      return;
   GlobalVariableSetOnCondition("Lejon_sym_" + sym, 0.0, g_token);
}

bool OpenedRecently(const string sym)
{
   if(g_isTester || InpMinSecBetweenOpens <= 0)
      return false;
   const string nm = "Lejon_last_" + sym;
   if(!GlobalVariableCheck(nm))
      return false;
   return ((double)TimeLocal() - GlobalVariableGet(nm) < (double)InpMinSecBetweenOpens);
}

void MarkOpened(const string sym)
{
   if(!g_isTester)
      GlobalVariableSet("Lejon_last_" + sym, (double)TimeLocal());
}

int CountOurPositions()
{
   int cnt = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i))
         continue;
      if(IsOurs())
         cnt++;
   }
   return cnt;
}

// Vår position på symbolen: riktning (+1/-1/0), lot och flytande resultat
int OurPositionOn(const string sym, double &lots, double &pl)
{
   int dir = 0;
   lots = 0.0;
   pl   = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i))
         continue;
      if(!IsOurs() || m_position.Symbol() != sym)
         continue;
      dir   = (m_position.PositionType() == POSITION_TYPE_BUY ? 1 : -1);
      lots += m_position.Volume();
      pl   += m_position.Profit() + m_position.Swap();
   }
   return dir;
}

// Finns någon annan position på symbolen (spelar roll på nettokonto)?
bool AnyPositionOn(const string sym)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i))
         continue;
      if(m_position.Symbol() == sym)
         return true;
   }
   return false;
}

double OurFloating()
{
   double sum = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i))
         continue;
      if(IsOurs())
         sum += m_position.Profit() + m_position.Swap();
   }
   return sum;
}

void CloseAllOurPositions(const string why)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i))
         continue;
      if(!IsOurs())
         continue;
      const ulong  ticket = m_position.Ticket();
      const string sym    = m_position.Symbol();
      m_trade.SetTypeFillingBySymbol(sym);
      if(m_trade.PositionClose(ticket))
         PrintFormat("%s: stängde %s ticket %I64u (%s)", EA_NAME, sym, ticket, why);
      else
         PrintFormat("%s: kunde inte stänga %s ticket %I64u. Kod %u (%s)",
                     EA_NAME, sym, ticket, m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
   }
}

//+------------------------------------------------------------------+
//| Dagens statistik från historiken                                  |
//+------------------------------------------------------------------+
datetime DayStart()
{
   MqlDateTime t;
   TimeToStruct(TimeCurrent(), t);
   t.hour = 0;
   t.min  = 0;
   t.sec  = 0;
   return StructToTime(t);
}

void RefreshStats()
{
   g_statsDirty  = false;
   g_lastStatsMs = GetTickCount64();

   for(int k = 0; k < g_n; k++)
   {
      g_s[k].realized = 0.0;
      g_s[k].trades   = 0;
      g_s[k].lastExit = 0;
   }
   g_realizedToday = 0.0;
   g_tradesToday   = 0;
   g_winsToday     = 0;
   g_lossesToday   = 0;

   if(!HistorySelect(DayStart(), TimeCurrent() + 60))
      return;

   const int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
   {
      const ulong tk = HistoryDealGetTicket(i);
      if(tk == 0)
         continue;
      if(HistoryDealGetInteger(tk, DEAL_MAGIC) != InpMagicNumber)
         continue;
      const double net = HistoryDealGetDouble(tk, DEAL_PROFIT)
                       + HistoryDealGetDouble(tk, DEAL_SWAP)
                       + HistoryDealGetDouble(tk, DEAL_COMMISSION)
                       + HistoryDealGetDouble(tk, DEAL_FEE);
      const long   entry = HistoryDealGetInteger(tk, DEAL_ENTRY);
      const int    idx   = FindSymbol(HistoryDealGetString(tk, DEAL_SYMBOL));

      g_realizedToday += net;
      if(idx >= 0)
         g_s[idx].realized += net;

      if(entry == DEAL_ENTRY_IN)
      {
         g_tradesToday++;
         if(idx >= 0)
            g_s[idx].trades++;
      }
      else if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY || entry == DEAL_ENTRY_INOUT)
      {
         const double gross = HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_SWAP);
         if(gross >= 0.0)
            g_winsToday++;
         else
            g_lossesToday++;
         if(idx >= 0)
         {
            const datetime dt = (datetime)HistoryDealGetInteger(tk, DEAL_TIME);
            if(dt > g_s[idx].lastExit)
               g_s[idx].lastExit = dt;
         }
      }
   }
}

void MaybeRefreshStats()
{
   if(g_statsDirty || g_lastStatsMs == 0 || GetTickCount64() - g_lastStatsMs > 5000)
      RefreshStats();
}

//+------------------------------------------------------------------+
//| Ny serverdag: dagssummering + spara morgonens kapital             |
//+------------------------------------------------------------------+
void UpdateDayState()
{
   MqlDateTime t;
   TimeToStruct(TimeCurrent(), t);
   const int key = t.year * 10000 + t.mon * 100 + t.day;
   if(key == g_dayKey)
      return;

   // Dagssummering för dagen som just tog slut (inte vid första start).
   // Siffrorna är de senast inlästa (högst några sekunder gamla) för gårdagen.
   if(g_dayKey != 0)
   {
      const string cur = m_account.Currency();
      Notify("Lejon Multi dagssummering: " + IntegerToString(g_tradesToday) + " affärer, "
             + IntegerToString(g_winsToday) + " vinst / " + IntegerToString(g_lossesToday) + " förlust, resultat "
             + Signed(g_realizedToday, 2) + " " + cur + ". Öppna nu: " + IntegerToString(CountOurPositions())
             + ". Kapital " + SvNum(m_account.Equity(), 2) + " " + cur + ".");
   }

   g_dayKey        = key;
   g_dailyLimitHit = false;
   g_statsDirty    = true;

   const string gvEq  = "LM_" + IntegerToString(InpMagicNumber) + "_DayStartEq";
   const string gvDay = "LM_" + IntegerToString(InpMagicNumber) + "_DayKey";

   if(!g_isTester && GlobalVariableCheck(gvDay) && (int)GlobalVariableGet(gvDay) == key && GlobalVariableCheck(gvEq))
   {
      g_dayStartEquity = GlobalVariableGet(gvEq);
   }
   else
   {
      g_dayStartEquity = m_account.Equity();
      if(!g_isTester)
      {
         GlobalVariableSet(gvEq, g_dayStartEquity);
         GlobalVariableSet(gvDay, (double)key);
      }
   }
}

double DailyLimitMoney()
{
   if(g_dayStartEquity <= 0.0)
      return 0.0;
   return g_dayStartEquity * g_dailyMaxLossPct / 100.0;
}

double PnlToday()
{
   return g_realizedToday + OurFloating();
}

bool DailyLossLimitReached()
{
   if(g_dailyLimitHit)
      return true;
   const double limit = DailyLimitMoney();
   if(limit <= 0.0)
      return false;
   const double pnl = PnlToday();
   if(pnl <= -limit)
   {
      g_dailyLimitHit = true;
      if(InpCloseOnDailyLimit)
         CloseAllOurPositions("daglig förlustgräns");
      Notify("Lejon Multi STOPP: daglig förlustgräns nådd (" + Signed(pnl, 2) + " " + m_account.Currency()
             + "). Ingen ny handel förrän i morgon.");
      return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| Tider                                                             |
//+------------------------------------------------------------------+
bool InRollover()
{
   if(!InpAvoidRollover)
      return false;
   MqlDateTime t;
   TimeToStruct(TimeCurrent(), t);
   const int now   = MinutesOfDay(t.hour, t.min);
   const int start = MinutesOfDay(InpRolloverStartHour, InpRolloverStartMin);
   const int endt  = MinutesOfDay(InpRolloverEndHour, InpRolloverEndMin);
   if(start == endt)
      return false;
   if(start < endt)
      return (now >= start && now < endt);
   return (now >= start || now < endt);
}

bool FridayCutoff(const bool isCrypto)
{
   if(isCrypto && InpCryptoWeekend)
      return false;
   if(InpFridayStopHour < 0)
      return false;
   MqlDateTime t;
   TimeToStruct(TimeCurrent(), t);
   return (t.day_of_week == 5 && t.hour >= InpFridayStopHour);
}

bool WeekendBlocked(const bool isCrypto)
{
   if(isCrypto && InpCryptoWeekend)
      return false;
   MqlDateTime t;
   TimeToStruct(TimeCurrent(), t);
   return (t.day_of_week == 0 || t.day_of_week == 6);
}

// Är mäklarens handelstid för symbolen öppen just nu?
bool MarketOpen(const string sym)
{
   if(!InpUseMarketHours)
      return true;
   MqlDateTime t;
   TimeToStruct(TimeCurrent(), t);
   const int nowSec = t.hour * 3600 + t.min * 60 + t.sec;
   datetime from = 0, to = 0;
   for(uint s = 0; s < 10; s++)
   {
      if(!SymbolInfoSessionTrade(sym, (ENUM_DAY_OF_WEEK)t.day_of_week, s, from, to))
         break;
      const int f = (int)((long)from % 86400);
      int       e = (int)((long)to);
      if(e > 86400)
         e = e % 86400;
      if(e == 0 && (long)to > 0)
         e = 86400;
      if(f < e)
      {
         if(nowSec >= f && nowSec < e)
            return true;
      }
      else if(f > e)
      {
         if(nowSec >= f || nowSec < e)
            return true;
      }
   }
   return false;
}

bool TickFresh(const string sym)
{
   if(InpMaxTickAgeSec <= 0)
      return true;
   MqlTick tick;
   if(!SymbolInfoTick(sym, tick))
      return false;
   if(tick.time <= 0)
      return false;
   return ((long)(TimeCurrent() - tick.time) <= (long)InpMaxTickAgeSec);
}

//+------------------------------------------------------------------+
//| Indikatorer och signal (bara stängda ljus)                        |
//| Returnerar false om data inte är klar (försök igen senare)        |
//+------------------------------------------------------------------+
bool ReadSignal(const int i, int &dir, double &atr, string &why)
{
   dir = 0;
   atr = 0.0;
   why = "";
   const string sym = g_s[i].name;
   const int slope = IntMax(1, InpSlopeBars);
   const int need  = IntMax(InpSlowEma, InpAtrAvgPeriod) + InpDonchianBars + slope + 10;

   if(Bars(sym, InpSignalTF) < need)
   {
      why = "laddar historik";
      return false;
   }
   if(SeriesInfoInteger(sym, InpSignalTF, SERIES_SYNCHRONIZED) == 0)
   {
      why = "synkar historik";
      return false;
   }
   if(BarsCalculated(g_s[i].hFast) < need || BarsCalculated(g_s[i].hSlow) < need ||
      BarsCalculated(g_s[i].hAtr) < need)
   {
      why = "räknar indikatorer";
      return false;
   }

   double fast[], slow[], ab[];
   MqlRates r[];
   ArraySetAsSeries(fast, true);
   ArraySetAsSeries(slow, true);
   ArraySetAsSeries(ab, true);
   ArraySetAsSeries(r, true);

   const int avgN = IntMax(InpAtrAvgPeriod, 2);
   if(CopyBuffer(g_s[i].hFast, 0, 1, slope + 1, fast) < slope + 1 ||
      CopyBuffer(g_s[i].hSlow, 0, 1, 1, slow) < 1 ||
      CopyBuffer(g_s[i].hAtr, 0, 1, avgN, ab) < avgN ||
      CopyRates(sym, InpSignalTF, 1, InpDonchianBars + 1, r) < InpDonchianBars + 1)
   {
      why = "väntar på data";
      return false;
   }

   atr = ab[0];
   if(atr <= 0.0)
   {
      why = "ATR saknas";
      return false;
   }
   double atrSum = 0.0;
   for(int k = 0; k < avgN; k++)
      atrSum += ab[k];
   const double atrAvg = atrSum / avgN;

   // Donchian-kanal av ljusen före signalljuset
   double hi = r[1].high;
   double lo = r[1].low;
   for(int k = 2; k <= InpDonchianBars; k++)
   {
      if(r[k].high > hi)
         hi = r[k].high;
      if(r[k].low < lo)
         lo = r[k].low;
   }

   const double close1 = r[0].close;
   const double range1 = r[0].high - r[0].low;
   const bool   up     = (fast[0] > slow[0] && close1 > slow[0] && fast[0] > fast[slope]);
   const bool   down   = (fast[0] < slow[0] && close1 < slow[0] && fast[0] < fast[slope]);
   const double buf    = MathMax(0.0, InpBreakoutAtrBuffer) * atr;

   if(!up && !down)
   {
      why = "ingen tydlig trend";
      return true;
   }
   if(InpMaxAtrRatio > 0.0 && atr > InpMaxAtrRatio * atrAvg)
   {
      why = "för vild marknad (ATR)";
      return true;
   }

   if(up)
   {
      if(close1 <= hi + buf)
      {
         why = "upptrend, väntar utbrott";
         return true;
      }
      if(!InpAllowLongs)
      {
         why = "köp avstängt";
         return true;
      }
   }
   else
   {
      if(close1 >= lo - buf)
      {
         why = "nedtrend, väntar utbrott";
         return true;
      }
      if(!InpAllowShorts)
      {
         why = "sälj avstängt";
         return true;
      }
   }

   if(InpMaxSignalBarAtr > 0.0 && range1 > InpMaxSignalBarAtr * atr)
   {
      why = "utbrottsljuset för stort";
      return true;
   }
   if(InpMaxDistEmaAtr > 0.0 && MathAbs(close1 - fast[0]) > InpMaxDistEmaAtr * atr)
   {
      why = "priset för långt från EMA";
      return true;
   }

   dir = (up ? 1 : -1);
   why = (up ? "SIGNAL köp (utbrott upp)" : "SIGNAL sälj (utbrott ned)");
   return true;
}

bool ReadAtrNow(const int i, double &atr)
{
   atr = 0.0;
   if(g_s[i].hAtr == INVALID_HANDLE || BarsCalculated(g_s[i].hAtr) < InpAtrPeriod + 3)
      return false;
   double buf[];
   ArraySetAsSeries(buf, true);
   if(CopyBuffer(g_s[i].hAtr, 0, 1, 1, buf) < 1)
      return false;
   atr = buf[0];
   return (atr > 0.0);
}

//+------------------------------------------------------------------+
//| Får roboten öppna något alls just nu? (gäller hela korgen)        |
//+------------------------------------------------------------------+
bool GlobalGateOK(string &reason)
{
   if(g_demoBlocked)
   {
      reason = "bara demokonto är tillåtet";
      return false;
   }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
   {
      reason = "slå på Algo Trading (knappen ska vara grön)";
      return false;
   }
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))
   {
      reason = "tillåt algo-handel i robotens inställningar";
      return false;
   }
   if(!m_account.TradeAllowed() || !m_account.TradeExpert())
   {
      reason = "mäklaren tillåter inte automatisk handel";
      return false;
   }
   if(DailyLossLimitReached())
   {
      reason = "dagens förlustgräns nådd – fortsätter i morgon";
      return false;
   }
   if(InpMaxTradesPerDay > 0 && g_tradesToday >= InpMaxTradesPerDay)
   {
      reason = "max affärer för dagen (" + IntegerToString(InpMaxTradesPerDay) + ")";
      return false;
   }
   reason = "";
   return true;
}

// Kontroller för just den här symbolen och riktningen
bool SymbolGateOK(const int i, const int dir, const double atr, string &reason)
{
   const string sym = g_s[i].name;
   const long tm = SymbolInfoInteger(sym, SYMBOL_TRADE_MODE);
   if(tm == SYMBOL_TRADE_MODE_DISABLED || tm == SYMBOL_TRADE_MODE_CLOSEONLY)
   {
      reason = "handel stängd på symbolen";
      return false;
   }
   if((dir > 0 && tm == SYMBOL_TRADE_MODE_SHORTONLY) || (dir < 0 && tm == SYMBOL_TRADE_MODE_LONGONLY))
   {
      reason = "mäklaren tillåter inte den riktningen";
      return false;
   }
   if(WeekendBlocked(g_s[i].isCrypto))
   {
      reason = "helg";
      return false;
   }
   if(FridayCutoff(g_s[i].isCrypto))
   {
      reason = "fredag kväll – ingen ny affär";
      return false;
   }
   if(InRollover())
   {
      reason = "rollover-paus (dygnsskifte)";
      return false;
   }
   if(!MarketOpen(sym))
   {
      reason = "marknaden stängd";
      return false;
   }
   if(!TickFresh(sym))
   {
      reason = "ingen färsk kurs";
      return false;
   }
   const double ask = SymbolInfoDouble(sym, SYMBOL_ASK);
   const double bid = SymbolInfoDouble(sym, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0 || ask < bid)
   {
      reason = "ingen giltig kurs";
      return false;
   }
   const double spread = ask - bid;
   if(InpMaxSpreadAtrPct > 0.0 && spread > atr * InpMaxSpreadAtrPct / 100.0)
   {
      reason = "spread för stor (" + SvNum(spread / atr * 100.0, 0) + " % av ATR)";
      return false;
   }
   const double point = SymbolInfoDouble(sym, SYMBOL_POINT);
   if(InpMaxSpreadPoints > 0 && point > 0.0 && spread / point > (double)InpMaxSpreadPoints)
   {
      reason = "spread för stor (" + IntegerToString((int)MathRound(spread / point)) + " p)";
      return false;
   }
   double lots = 0.0, pl = 0.0;
   if(OurPositionOn(sym, lots, pl) != 0)
   {
      reason = "har redan en affär";
      return false;
   }
   if(InpBlockOtherLejon && OtherLejonPositionOn(sym))
   {
      reason = "en annan Lejon-robot har redan en affär här";
      return false;
   }
   if(!g_isHedging && AnyPositionOn(sym))
   {
      reason = "nettokonto: annan affär på symbolen";
      return false;
   }
   if(CountOurPositions() >= g_maxOpenTotal)
   {
      reason = "max öppna totalt (" + IntegerToString(g_maxOpenTotal) + ")";
      return false;
   }
   if(InpCooldownBars > 0 && g_s[i].lastExit > 0 &&
      (long)(TimeCurrent() - g_s[i].lastExit) < (long)InpCooldownBars * PeriodSeconds(InpSignalTF))
   {
      reason = "vilar efter förra affären";
      return false;
   }
   reason = "";
   return true;
}

//+------------------------------------------------------------------+
//| Lotspärr: standard 0,01, max 0,02, HÅRT TAK 0,03 (kan inte ändras)|
//+------------------------------------------------------------------+
#define LEJON_HARD_MAX_LOTS 0.03
double LejonCapLots(double lots, const double minLot, const double stepLot)
{
   if(stepLot <= 0.0 || lots <= 0.0)
      return 0.0;
   if(minLot > LEJON_HARD_MAX_LOTS + 1.0e-9)
      return 0.0;                                   // symbolens minsta lot är över taket => ingen affär
   double cap = MathMin(MathMax(InpMaxLots, 0.0), LEJON_HARD_MAX_LOTS);
   if(lots > cap)
      lots = cap;
   lots = MathFloor(lots / stepLot + 1.0e-9) * stepLot;   // avrunda NEDÅT till lotsteget
   if(lots > LEJON_HARD_MAX_LOTS + 1.0e-9 || lots < minLot - 1.0e-12)
      return 0.0;
   return lots;
}

//+------------------------------------------------------------------+
//| Lotstorlek från risk (inkl. kommission) och SL-avstånd            |
//+------------------------------------------------------------------+
double CalcLots(const int i, const ENUM_ORDER_TYPE type, const double entry, const double sl, string &why)
{
   why = "";
   const string sym       = g_s[i].name;
   const double equity    = MathMin(m_account.Balance(), m_account.Equity());
   const double riskMoney = equity * g_riskPercent / 100.0;
   const double slDist    = MathAbs(entry - sl);
   if(slDist <= 0.0 || riskMoney <= 0.0 || equity <= 0.0)
   {
      why = "kan inte räkna risk";
      return 0.0;
   }

   double lossPerLot = 0.0;
   double profit     = 0.0;
   if(OrderCalcProfit(type, sym, 1.0, entry, sl, profit) && profit < 0.0)
      lossPerLot = -profit;
   else
   {
      const double tickValue = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_VALUE);
      const double tickSize  = SymbolInfoDouble(sym, SYMBOL_TRADE_TICK_SIZE);
      if(tickValue <= 0.0 || tickSize <= 0.0)
      {
         why = "saknar tick-värde";
         return 0.0;
      }
      lossPerLot = slDist / tickSize * tickValue;
   }
   if(g_s[i].useComm)
      lossPerLot += 2.0 * MathMax(0.0, InpCommissionPerLot);
   if(lossPerLot <= 0.0)
      return 0.0;

   double lots    = (InpUseRiskLots ? riskMoney / lossPerLot : InpFixedLots);
   const double minLot  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MIN);
   const double maxLot  = SymbolInfoDouble(sym, SYMBOL_VOLUME_MAX);
   double       stepLot = SymbolInfoDouble(sym, SYMBOL_VOLUME_STEP);
   if(stepLot <= 0.0)
      stepLot = minLot;
   if(stepLot <= 0.0)
      return 0.0;

   lots = MathFloor(lots / stepLot + 1.0e-9) * stepLot;
   if(maxLot > 0.0 && lots > maxLot)
      lots = maxLot;
   lots = LejonCapLots(lots, minLot, stepLot);   // spärr 0,01/0,02/0,03
   if(lots <= 0.0)
   {
      PrintFormat("%s: hoppar över – lotspärren (max %.2f, tak 0,03) eller minsta lot %.2f", EA_NAME, MathMin(InpMaxLots, LEJON_HARD_MAX_LOTS), minLot);
      return 0.0;
   }
   if(lots < minLot - 1.0e-12)
   {
      why = "minsta lot riskerar mer än " + SvNum(g_riskPercent, 2) + " %";
      return 0.0;
   }

   double margin = 0.0;
   if(OrderCalcMargin(type, sym, lots, entry, margin))
   {
      if(margin > m_account.FreeMargin() * 0.5)
      {
         why = "för lite fri marginal";
         return 0.0;
      }
   }
   const double outLots = NormalizeDouble(lots, VolumeDigits(stepLot));
   return (outLots > LEJON_HARD_MAX_LOTS + 1.0e-9 ? 0.0 : outLots);   // sista spärr
}

//+------------------------------------------------------------------+
//| Öppna en affär (returnerar true när signalen är förbrukad)        |
//+------------------------------------------------------------------+
bool TryOpen(const int i, const int dir, const double atr)
{
   const string sym = g_s[i].name;
   string reason = "";
   if(!GlobalGateOK(reason) || !SymbolGateOK(i, dir, atr, reason))
   {
      g_s[i].info = "signal, men " + reason;
      return false;   // försök igen inom ingångsfönstret
   }

   MqlTick tick;
   if(!SymbolInfoTick(sym, tick))
      return false;

   const double point  = SymbolInfoDouble(sym, SYMBOL_POINT);
   const int    stops  = (int)SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
   const int    freeze = (int)SymbolInfoInteger(sym, SYMBOL_TRADE_FREEZE_LEVEL);
   const double minDist = (double)(IntMax(stops, freeze) + 1) * point + (tick.ask - tick.bid);

   double slDist = InpSlAtrMult * atr;
   double tpDist = InpTpAtrMult * atr;
   if(slDist < minDist)
      slDist = minDist;
   if(tpDist < minDist)
      tpDist = minDist;

   const ENUM_ORDER_TYPE type = (dir > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);
   const double entry = (dir > 0 ? tick.ask : tick.bid);
   const double sl    = NormPrice(sym, dir > 0 ? entry - slDist : entry + slDist);
   const double tp    = NormPrice(sym, dir > 0 ? entry + tpDist : entry - tpDist);

   string why = "";
   const double lots = CalcLots(i, type, entry, sl, why);
   if(lots <= 0.0)
   {
      g_s[i].info = "hoppar över: " + why;
      PrintFormat("%s: %s hoppas över – %s", EA_NAME, sym, why);
      return true;
   }

   // Dubbelskydd precis före ordern: lås symbolen och kontrollera igen
   if(g_dupBlocked)
   {
      g_s[i].info = "avstängd: dubbel robot";
      return true;
   }
   if(!LockSymbol(sym))
   {
      g_s[i].info = "väntar: annan robot lägger order på " + sym;
      return false;
   }
   double chkLots = 0.0, chkPl = 0.0;
   if(OurPositionOn(sym, chkLots, chkPl) != 0 || (InpBlockOtherLejon && OtherLejonPositionOn(sym)) || OpenedRecently(sym))
   {
      UnlockSymbol(sym);
      g_s[i].info = "hoppar över: dubbelskydd (affär finns redan eller nyss öppnad)";
      PrintFormat("%s: %s dubbelskydd stoppade en extra order", EA_NAME, sym);
      return true;
   }

   const string comment = ORDER_TAG + (dir > 0 ? " utbrott upp" : " utbrott ned");
   m_trade.SetTypeFillingBySymbol(sym);
   bool sent = false;
   if(dir > 0)
      sent = m_trade.Buy(lots, sym, 0.0, sl, tp, comment);
   else
      sent = m_trade.Sell(lots, sym, 0.0, sl, tp, comment);
   if(sent)
      MarkOpened(sym);
   UnlockSymbol(sym);

   const uint rc = m_trade.ResultRetcode();
   if(!sent || (rc != TRADE_RETCODE_DONE && rc != TRADE_RETCODE_PLACED && rc != TRADE_RETCODE_DONE_PARTIAL))
   {
      g_s[i].info = "ordern nekades: " + m_trade.ResultRetcodeDescription();
      PrintFormat("%s: %s order nekades. Kod %u (%s)", EA_NAME, sym, rc, m_trade.ResultRetcodeDescription());
      return true;
   }

   double price = m_trade.ResultPrice();
   if(price <= 0.0)
      price = entry;
   double vol = m_trade.ResultVolume();
   if(vol <= 0.0)
      vol = lots;

   g_statsDirty = true;
   g_s[i].info  = (dir > 0 ? "köpte " : "sålde ") + TimeToString(TimeCurrent(), TIME_MINUTES);

   Notify("Lejon " + (dir > 0 ? "köpte " : "sålde ") + sym + " " + LotText(sym, vol) + " @ " + PriceText(sym, price)
          + " (SL " + PriceText(sym, sl) + ", TP " + PriceText(sym, tp) + ")");

   string key = IntegerToString((long)m_trade.ResultDeal());
   if(m_trade.ResultDeal() == 0)
      key = IntegerToString((long)TimeCurrent()) + "_" + IntegerToString(i);
   DrawTradeMark(sym, "in_" + key, (dir > 0 ? OBJ_ARROW_BUY : OBJ_ARROW_SELL), TimeCurrent(), price,
                 (dir > 0 ? clrDodgerBlue : clrOrangeRed),
                 (dir > 0 ? "Lejon KÖP " : "Lejon SÄLJ ") + LotText(sym, vol));
   return true;
}

//+------------------------------------------------------------------+
//| Break-even och trailing för alla robotens affärer                 |
//+------------------------------------------------------------------+
void ManagePositions()
{
   if(!InpUseBreakEven && !InpUseTrailing)
      return;
   if(g_lastModifyFail > 0 && (long)(TimeCurrent() - g_lastModifyFail) < 10)
      return;
   const double ratio = (InpSlAtrMult > 0.0 ? InpTpAtrMult / InpSlAtrMult : 0.0);
   if(ratio <= 0.0)
      return;

   for(int p = PositionsTotal() - 1; p >= 0; p--)
   {
      if(!m_position.SelectByIndex(p))
         continue;
      if(!IsOurs())
         continue;

      const string sym = m_position.Symbol();
      const int    i   = FindSymbol(sym);
      if(i < 0)
         continue;

      const ulong  ticket = m_position.Ticket();
      const bool   isBuy  = (m_position.PositionType() == POSITION_TYPE_BUY);
      const double openPx = m_position.PriceOpen();
      const double sl     = m_position.StopLoss();
      const double tp     = m_position.TakeProfit();
      const double cur    = m_position.PriceCurrent();
      if(openPx <= 0.0 || cur <= 0.0 || tp <= 0.0)
         continue;

      const double initialR = MathAbs(tp - openPx) / ratio;   // TP flyttas aldrig => ursprungligt R
      if(initialR <= 0.0)
         continue;
      const double gain = (isBuy ? cur - openPx : openPx - cur);

      const double point  = SymbolInfoDouble(sym, SYMBOL_POINT);
      const int    stops  = (int)SymbolInfoInteger(sym, SYMBOL_TRADE_STOPS_LEVEL);
      const int    freeze = (int)SymbolInfoInteger(sym, SYMBOL_TRADE_FREEZE_LEVEL);
      const double minDist = (double)(IntMax(stops, freeze) + 1) * point;
      if(freeze > 0 && sl > 0.0 && MathAbs(cur - sl) < (double)freeze * point)
         continue;

      double newSl = sl;
      if(InpUseBreakEven && gain >= InpBreakEvenR * initialR)
      {
         const double be = (isBuy ? openPx + InpBreakEvenLockR * initialR : openPx - InpBreakEvenLockR * initialR);
         if(isBuy ? (newSl <= 0.0 || be > newSl) : (newSl <= 0.0 || be < newSl))
            newSl = be;
      }
      if(InpUseTrailing && gain >= InpTrailStartR * initialR)
      {
         double atr = 0.0;
         if(ReadAtrNow(i, atr))
         {
            const double tr = (isBuy ? cur - InpTrailAtrMult * atr : cur + InpTrailAtrMult * atr);
            if(isBuy ? (newSl <= 0.0 || tr > newSl) : (newSl <= 0.0 || tr < newSl))
               newSl = tr;
         }
      }
      newSl = NormPrice(sym, newSl);
      if(newSl <= 0.0 || MathAbs(newSl - sl) < 0.05 * initialR || MathAbs(newSl - sl) < point)
         continue;
      if(isBuy ? (sl > 0.0 && newSl <= sl) : (sl > 0.0 && newSl >= sl))
         continue;
      if(isBuy ? (cur - newSl < minDist) : (newSl - cur < minDist))
         continue;

      if(m_trade.PositionModify(ticket, newSl, tp))
         PrintFormat("%s: %s ny SL %s (ticket %I64u)", EA_NAME, sym, PriceText(sym, newSl), ticket);
      else
      {
         g_lastModifyFail = TimeCurrent();
         PrintFormat("%s: %s kunde inte flytta SL. Kod %u (%s)", EA_NAME, sym,
                     m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
      }
   }
}

//+------------------------------------------------------------------+
//| Gå igenom korgen: nya ljus => signal => ev. affär                 |
//+------------------------------------------------------------------+
void ProcessSymbols()
{
   for(int i = 0; i < g_n; i++)
   {
      if(!g_s[i].ok)
         continue;
      const string sym = g_s[i].name;
      const datetime bt = iTime(sym, InpSignalTF, 0);
      if(bt == 0)
      {
         g_s[i].info = "väntar på kursdata";
         continue;
      }
      if(g_s[i].lastBar == 0)
      {
         // Första gången: vänta på nästa stängda ljus (handlar inte på gamla signaler)
         g_s[i].lastBar = bt;
         g_s[i].info    = "startad, väntar på nästa ljus";
         continue;
      }

      if(bt != g_s[i].lastBar)
      {
         int    dir = 0;
         double atr = 0.0;
         string why = "";
         if(!ReadSignal(i, dir, atr, why))
         {
            g_s[i].info = why;
            continue;            // data inte klar => försök igen nästa gång
         }
         g_s[i].lastBar    = bt;
         g_s[i].info       = why;
         g_s[i].pendingDir = dir;
         g_s[i].pendingBar = bt;
         g_s[i].pendingAtr = atr;
      }

      if(g_s[i].pendingDir != 0)
      {
         if((long)(TimeCurrent() - g_s[i].pendingBar) > (long)IntMax(1, InpEntryWindowMin) * 60)
         {
            g_s[i].pendingDir = 0;
            if(StringFind(g_s[i].info, "signal, men") == 0)
               g_s[i].info = "missade signal: " + StringSubstr(g_s[i].info, 12);
            continue;
         }
         if(TryOpen(i, g_s[i].pendingDir, g_s[i].pendingAtr))
            g_s[i].pendingDir = 0;
      }
   }
}

//+------------------------------------------------------------------+
//| Färgpanel på grafen                                               |
//+------------------------------------------------------------------+
string PanelName(const int row, const int col)
{
   return PANEL_PREFIX + "r" + IntegerToString(row) + "c" + IntegerToString(col);
}

int RowHeight()
{
   return (int)MathRound(InpPanelFontSize * 1.9 * g_scale);
}

void SetCell(const int row, const int col, const int x, const string text, const color clr)
{
   const string name = PanelName(row, col);
   if(ObjectFind(0, name) < 0)
   {
      if(!ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0))
         return;
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, name, OBJPROP_BACK, false);
      ObjectSetString(0, name, OBJPROP_FONT, "Consolas");
      ObjectSetInteger(0, name, OBJPROP_FONTSIZE, InpPanelFontSize);
   }
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, 18 + x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, 30 + row * RowHeight());
   // Tom text visar "Label" i MT5 – använd ett mellanslag i stället
   ObjectSetString(0, name, OBJPROP_TEXT, (StringLen(text) > 0 ? Cut(text, 62) : " "));
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
}

void PanelBackground(const int rows)
{
   const string name = PANEL_PREFIX + "bg";
   if(ObjectFind(0, name) < 0)
   {
      if(!ObjectCreate(0, name, OBJ_RECTANGLE_LABEL, 0, 0, 0))
         return;
      ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, name, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, name, OBJPROP_BGCOLOR, C'18,22,34');
      ObjectSetInteger(0, name, OBJPROP_COLOR, clrGoldenrod);
      ObjectSetInteger(0, name, OBJPROP_WIDTH, 2);
      ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);
      ObjectSetInteger(0, name, OBJPROP_HIDDEN, true);
      ObjectSetInteger(0, name, OBJPROP_BACK, false);
      ObjectSetInteger(0, name, OBJPROP_XDISTANCE, 8);
      ObjectSetInteger(0, name, OBJPROP_YDISTANCE, 22);
   }
   const int w = (int)MathRound(InpPanelFontSize * 90.0 * g_scale);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, (int)MathRound(16 * g_scale) + rows * RowHeight());
}

color PlColor(const double v)
{
   if(v > 0.005)
      return clrLime;
   if(v < -0.005)
      return clrTomato;
   return clrSilver;
}

void UpdatePanel(const bool force)
{
   if(!InpShowPanel || !g_drawAllowed)
      return;
   const ulong nowMs = GetTickCount64();
   if(!force && g_lastPanelMs > 0 && nowMs - g_lastPanelMs < 1000)
      return;
   g_lastPanelMs = nowMs;

   const int cw = (int)MathRound(InpPanelFontSize * 7.6 * g_scale);   // ungefär 10 tecken brett
   const int x0 = 0;
   const int x1 = (int)MathRound(cw * 1.35);
   const int x2 = (int)MathRound(cw * 2.45);
   const int x3 = (int)MathRound(cw * 3.35);
   const int x4 = (int)MathRound(cw * 4.55);
   const int x5 = (int)MathRound(cw * 5.75);

   const string cur = m_account.Currency();
   string gate = "";
   const bool active = GlobalGateOK(gate);
   const double pnl   = PnlToday();
   const double limit = DailyLimitMoney();
   const int    openCnt = CountOurPositions();

   // Bakgrunden skapas först så att texten hamnar ovanpå
   PanelBackground(4 + g_n + 2);

   int row = 0;
   SetCell(row, 0, x0, "LEJON MULTI 1.00  " + (g_isTester ? "(TESTARE)" : (m_account.TradeMode() == ACCOUNT_TRADE_MODE_DEMO ? "(DEMO)" : "(RIKTIGT KONTO)")), clrGold);
   SetCell(row, 1, x4, "Servertid " + TimeToString(TimeCurrent(), TIME_DATE | TIME_MINUTES), clrSilver);
   for(int c = 2; c < PANEL_COLS; c++)
      SetCell(row, c, x0, "", clrSilver);
   row++;
   SetCell(row, 0, x0, (active ? "● AKTIV – letar affärer" : "● PAUS: " + gate), (active ? clrLime : clrOrange));
   for(int c = 1; c < PANEL_COLS; c++)
      SetCell(row, c, x0, "", clrSilver);
   row++;
   SetCell(row, 0, x0, "Idag: " + Signed(pnl, 2) + " " + cur, PlColor(pnl));
   SetCell(row, 1, x2, "Gräns -" + SvNum(limit, 2) + " " + cur, clrSilver);
   SetCell(row, 2, x4, "Öppna " + IntegerToString(openCnt) + "/" + IntegerToString(g_maxOpenTotal), clrWhite);
   SetCell(row, 3, x5, "Affärer " + IntegerToString(g_tradesToday) + " (V " + IntegerToString(g_winsToday)
           + " / F " + IntegerToString(g_lossesToday) + ")", clrWhite);
   for(int c = 4; c < PANEL_COLS; c++)
      SetCell(row, c, x0, "", clrSilver);
   row++;
   SetCell(row, 0, x0, "Symbol",   clrGoldenrod);
   SetCell(row, 1, x1, "Status",   clrGoldenrod);
   SetCell(row, 2, x2, "Lot",      clrGoldenrod);
   SetCell(row, 3, x3, "Öppen",    clrGoldenrod);
   SetCell(row, 4, x4, "Idag",     clrGoldenrod);
   SetCell(row, 5, x5, "Vad händer", clrGoldenrod);
   row++;

   for(int i = 0; i < g_n; i++)
   {
      const string sym = g_s[i].name;
      double lots = 0.0, pl = 0.0;
      int dir = 0;
      if(g_s[i].ok)
         dir = OurPositionOn(sym, lots, pl);

      string status = "";
      color  sc     = clrWhite;
      if(!g_s[i].ok)                  { status = "SAKNAS"; sc = clrDimGray; }
      else if(dir > 0)                { status = "KÖPT";   sc = clrDodgerBlue; }
      else if(dir < 0)                { status = "SÅLD";   sc = clrOrangeRed; }
      else if(!active)                { status = "PAUS";   sc = clrOrange; }
      else if(g_s[i].pendingDir != 0) { status = "SIGNAL"; sc = clrYellow; }
      else                            { status = "Söker";  sc = clrWhite; }

      const double day = g_s[i].realized + pl;
      SetCell(row, 0, x0, sym, (g_s[i].ok ? clrWhite : clrDimGray));
      SetCell(row, 1, x1, status, sc);
      SetCell(row, 2, x2, (dir != 0 ? LotText(sym, lots) : "-"), clrSilver);
      SetCell(row, 3, x3, (dir != 0 ? Signed(pl, 2) : "-"), (dir != 0 ? PlColor(pl) : clrDimGray));
      SetCell(row, 4, x4, (g_s[i].ok ? Signed(day, 2) : "-"), (g_s[i].ok ? PlColor(day) : clrDimGray));
      SetCell(row, 5, x5, Cut(g_s[i].info, 40), (g_s[i].ok ? clrLightSteelBlue : clrDimGray));
      row++;
   }

   const string pushTxt = (!PushNotify ? "iPhone-notiser: av"
                          : (TerminalInfoInteger(TERMINAL_NOTIFICATIONS_ENABLED) ? "iPhone-notiser: PÅ"
                          : "iPhone-notiser: lägg in MetaQuotes ID!"));
   SetCell(row, 0, x0, "Risk " + SvNum(g_riskPercent, 2) + " %/affär | SL " + SvNum(InpSlAtrMult, 1) + "×ATR, TP "
           + SvNum(InpTpAtrMult, 1) + "×ATR | " + TfText(InpSignalTF), clrSilver);
   for(int c = 1; c < PANEL_COLS; c++)
      SetCell(row, c, x0, "", clrSilver);
   SetCell(row, 5, x5 + cw, pushTxt,
           (PushNotify && !TerminalInfoInteger(TERMINAL_NOTIFICATIONS_ENABLED) ? clrOrange : clrSilver));
   row++;
   SetCell(row, 0, x0, (g_isHedging ? "Ingen vinstgaranti. Testa på demokonto först."
                                    : "OBS nettokonto: kör inte andra robotar på samma symboler!"),
           (g_isHedging ? clrGray : clrOrange));
   for(int c = 1; c < PANEL_COLS; c++)
      SetCell(row, c, x0, "", clrSilver);
   row++;

   ChartRedraw(0);
}

//+------------------------------------------------------------------+
//| Läs korgen och förbered varje symbol                              |
//+------------------------------------------------------------------+
void AddSymbol(const string base)
{
   if(g_n >= MAX_SYMBOLS)
   {
      PrintFormat("%s: max %d symboler – hoppar över %s", EA_NAME, MAX_SYMBOLS, base);
      return;
   }
   string name = base + InpSymbolSuffix;
   bool custom = false;
   if(!SymbolExist(name, custom) && StringLen(InpSymbolSuffix) > 0 && SymbolExist(base, custom))
      name = base;
   if(FindSymbol(name) >= 0)
      return;   // dubblett

   const int i = g_n;
   g_n++;
   ArrayResize(g_s, g_n, 8);
   g_s[i].name       = name;
   g_s[i].ok         = false;
   g_s[i].isCrypto   = false;
   g_s[i].useComm    = false;
   g_s[i].hFast      = INVALID_HANDLE;
   g_s[i].hSlow      = INVALID_HANDLE;
   g_s[i].hAtr       = INVALID_HANDLE;
   g_s[i].lastBar    = 0;
   g_s[i].pendingDir = 0;
   g_s[i].pendingBar = 0;
   g_s[i].pendingAtr = 0.0;
   g_s[i].info       = "";
   g_s[i].realized   = 0.0;
   g_s[i].trades     = 0;
   g_s[i].lastExit   = 0;

   if(!SymbolExist(name, custom))
   {
      g_s[i].info = "finns inte hos mäklaren";
      PrintFormat("%s: symbolen %s finns inte hos mäklaren – hoppas över (kolla namnet i Marknadsöversikt)", EA_NAME, name);
      return;
   }
   if(!SymbolSelect(name, true))
   {
      g_s[i].info = "kunde inte väljas";
      PrintFormat("%s: kunde inte lägga %s i Marknadsöversikt (fel %d) – hoppas över", EA_NAME, name, GetLastError());
      return;
   }
   if(SymbolInfoInteger(name, SYMBOL_TRADE_MODE) == SYMBOL_TRADE_MODE_DISABLED)
   {
      g_s[i].info = "handel avstängd hos mäklaren";
      PrintFormat("%s: handel är avstängd på %s – hoppas över", EA_NAME, name);
      return;
   }

   g_s[i].hFast = iMA(name, InpSignalTF, InpFastEma, 0, MODE_EMA, PRICE_CLOSE);
   g_s[i].hSlow = iMA(name, InpSignalTF, InpSlowEma, 0, MODE_EMA, PRICE_CLOSE);
   g_s[i].hAtr  = iATR(name, InpSignalTF, InpAtrPeriod);
   if(g_s[i].hFast == INVALID_HANDLE || g_s[i].hSlow == INVALID_HANDLE || g_s[i].hAtr == INVALID_HANDLE)
   {
      g_s[i].info = "indikatorer kunde inte skapas";
      PrintFormat("%s: indikatorer för %s kunde inte skapas (fel %d) – hoppas över", EA_NAME, name, GetLastError());
      return;
   }

   g_s[i].ok       = true;
   g_s[i].isCrypto = DetectCrypto(name);
   g_s[i].useComm  = DetectCommission(name);
   g_s[i].info     = "laddar historik";
   g_okCount++;
   Bars(name, InpSignalTF);   // ber terminalen ladda historiken
   PrintFormat("%s: %s klar (%s%s)", EA_NAME, name, (g_s[i].isCrypto ? "krypto" : "övrigt"),
               (g_s[i].useComm ? ", kommission räknas" : ""));
}

//+------------------------------------------------------------------+
//| Expert initialization                                             |
//+------------------------------------------------------------------+
int OnInit()
{
   g_isTester    = ((bool)MQLInfoInteger(MQL_TESTER) || (bool)MQLInfoInteger(MQL_OPTIMIZATION));
   g_drawAllowed = (!g_isTester || (bool)MQLInfoInteger(MQL_VISUAL_MODE));
   const int dpi = TerminalInfoInteger(TERMINAL_SCREEN_DPI);
   g_scale       = ClampD((dpi > 0 ? dpi / 96.0 : 1.0), 1.0, 3.0);

   if(InpMagicNumber <= 100)
   {
      Print(EA_NAME, ": Magiskt nummer måste vara större än 100 (t.ex. 280101).");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpMagicNumber / 100 == 2601 || InpMagicNumber / 100 == 2701)
   {
      Print(EA_NAME, ": 2601xx tillhör LejonTrader och 2701xx LejonScalper. Använd 2801xx för LejonMulti.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(!g_isTester && InpSingleInstance && !AcquireInstanceLock())
   {
      const string dm = EA_NAME + ": Lejon Multi med magic " + IntegerToString(InpMagicNumber)
                        + " körs redan på en annan graf. Den ska bara ligga på EN graf – den här startas inte.";
      Print(dm);
      Alert(dm);
      return(INIT_FAILED);
   }
   if(InpSlAtrMult <= 0.0 || InpTpAtrMult <= 0.0)
   {
      Print(EA_NAME, ": SL- och TP-multipel måste vara större än 0.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpFastEma < 2 || InpSlowEma <= InpFastEma || InpDonchianBars < 2 || InpAtrPeriod < 1 ||
      InpAtrAvgPeriod < 10 || InpSlopeBars < 1)
   {
      Print(EA_NAME, ": Kontrollera EMA (snabb >= 2, långsam > snabb), Donchian (>= 2), ATR och snitt-ATR (>= 10).");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpMaxOpenTotal < 1)
   {
      Print(EA_NAME, ": Max öppna totalt måste vara minst 1.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpRolloverStartHour < 0 || InpRolloverStartHour > 23 || InpRolloverEndHour < 0 || InpRolloverEndHour > 23 ||
      InpRolloverStartMin < 0 || InpRolloverStartMin > 59 || InpRolloverEndMin < 0 || InpRolloverEndMin > 59 ||
      InpFridayStopHour < -1 || InpFridayStopHour > 23)
   {
      Print(EA_NAME, ": Fel klockslag i rollover- eller fredagsinställningarna.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpPanelFontSize < 6 || InpPanelFontSize > 20)
   {
      Print(EA_NAME, ": Textstorlek i panelen ska vara 6-20.");
      return(INIT_PARAMETERS_INCORRECT);
   }

   g_riskPercent     = ClampD(InpRiskPercent, 0.01, 1.0);
   g_dailyMaxLossPct = ClampD(InpDailyMaxLossPct, 0.5, 10.0);
   g_maxOpenTotal    = (InpMaxOpenTotal > MAX_SYMBOLS ? MAX_SYMBOLS : InpMaxOpenTotal);
   if(MathAbs(g_riskPercent - InpRiskPercent) > 1.0e-8)
      Print(EA_NAME, ": Risk per affär klampad till ", DoubleToString(g_riskPercent, 2), " % (max 1 %).");
   if(InpTpAtrMult < InpSlAtrMult)
      Print(EA_NAME, ": Varning – vinstmålet är mindre än stoppet.");

   g_isHedging = (AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
   if(!g_isHedging)
      Print(EA_NAME, ": OBS – kontot är inte ett hedge-konto. Kör inga andra robotar på samma symboler.");

   if(!IsDemoAllowed())
   {
      g_demoBlocked = true;
      const string msg = EA_NAME + ": DETTA ÄR INTE ETT DEMOKONTO. Roboten vägrar handla så länge 'Handla bara på demokonto' är på.";
      Print(msg);
      Alert(msg);
   }

   // Bygg korgen
   ArrayResize(g_s, 0);
   g_n       = 0;
   g_okCount = 0;
   string parts[];
   const int cnt = StringSplit(InpSymbols, ',', parts);
   for(int k = 0; k < cnt; k++)
   {
      const string base = TrimStr(parts[k]);
      if(StringLen(base) > 0)
         AddSymbol(base);
   }
   if(g_okCount == 0)
   {
      Print(EA_NAME, ": Ingen av symbolerna gick att använda. Kolla namnen i Marknadsöversikt och fältet 'Symboler'.");
      return(INIT_PARAMETERS_INCORRECT);
   }

   m_trade.SetExpertMagicNumber((ulong)InpMagicNumber);
   m_trade.SetDeviationInPoints((ulong)IntMax(0, InpSlippagePoints));
   m_trade.SetAsyncMode(false);
   m_trade.LogLevel(LOG_LEVEL_ERRORS);

   if(PushNotify && !g_isTester && !TerminalInfoInteger(TERMINAL_NOTIFICATIONS_ENABLED))
      Print(EA_NAME, ": iPhone-notiser är inte påslagna. Verktyg → Alternativ → Meddelanden: kryssa i och klistra in ditt MetaQuotes ID.");

   UpdateDayState();
   RefreshStats();
   EventSetTimer(1);

   Notify("Lejon Multi startad: " + IntegerToString(g_okCount) + " av " + IntegerToString(g_n)
          + " symboler, risk " + SvNum(g_riskPercent, 2) + " % per affär, dagsgräns " + SvNum(g_dailyMaxLossPct, 1) + " %.");
   PrintFormat("%s 1.01 startad | %d av %d symboler | %s | EMA %d/%d Donchian %d ATR %d | SL %.1f×ATR TP %.1f×ATR | risk %.2f %% | dagsgräns %.2f %% | max öppna %d | magic %I64d",
               EA_NAME, g_okCount, g_n, TfText(InpSignalTF), InpFastEma, InpSlowEma, InpDonchianBars, InpAtrPeriod,
               InpSlAtrMult, InpTpAtrMult, g_riskPercent, g_dailyMaxLossPct, g_maxOpenTotal, InpMagicNumber);
   UpdatePanel(true);
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization                                           |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   ReleaseInstanceLock();
   for(int i = 0; i < g_n; i++)
   {
      if(g_s[i].hFast != INVALID_HANDLE) IndicatorRelease(g_s[i].hFast);
      if(g_s[i].hSlow != INVALID_HANDLE) IndicatorRelease(g_s[i].hSlow);
      if(g_s[i].hAtr  != INVALID_HANDLE) IndicatorRelease(g_s[i].hAtr);
      g_s[i].hFast = INVALID_HANDLE;
      g_s[i].hSlow = INVALID_HANDLE;
      g_s[i].hAtr  = INVALID_HANDLE;
   }
   ObjectsDeleteAll(0, PANEL_PREFIX);   // panelen bort, pilarna får ligga kvar som historik
   ChartRedraw(0);
   Print(EA_NAME, " avslutad. Orsakkod: ", reason);
}

//+------------------------------------------------------------------+
//| Huvudloop: körs både på tick och timer (alla symboler)            |
//+------------------------------------------------------------------+
void RunAll()
{
   RefreshInstanceLock();
   UpdateDayState();
   MaybeRefreshStats();
   DailyLossLimitReached();
   ManagePositions();
   ProcessSymbols();
   UpdatePanel(false);
   FlushPush();
}

void OnTick()
{
   RunAll();
}

void OnTimer()
{
   RunAll();
}

//+------------------------------------------------------------------+
//| Affär stängd => notis till iPhone + markering på grafen           |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD || trans.deal == 0)
      return;
   if(!HistoryDealSelect(trans.deal))
      return;
   if(HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != InpMagicNumber)
      return;
   g_statsDirty = true;

   const long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY && entry != DEAL_ENTRY_INOUT)
      return;

   const string sym    = HistoryDealGetString(trans.deal, DEAL_SYMBOL);
   const double price  = HistoryDealGetDouble(trans.deal, DEAL_PRICE);
   const double vol    = HistoryDealGetDouble(trans.deal, DEAL_VOLUME);
   const double profit = HistoryDealGetDouble(trans.deal, DEAL_PROFIT)
                       + HistoryDealGetDouble(trans.deal, DEAL_SWAP)
                       + HistoryDealGetDouble(trans.deal, DEAL_COMMISSION)
                       + HistoryDealGetDouble(trans.deal, DEAL_FEE);
   const long reason = HistoryDealGetInteger(trans.deal, DEAL_REASON);
   string why = "stängd";
   if(reason == DEAL_REASON_TP)
      why = "vinstmål (TP)";
   else if(reason == DEAL_REASON_SL)
      why = "stopp (SL)";
   else if(reason == DEAL_REASON_SO)
      why = "stop out";
   else if(reason == DEAL_REASON_EXPERT)
      why = "av roboten";
   else if(reason == DEAL_REASON_CLIENT || reason == DEAL_REASON_MOBILE || reason == DEAL_REASON_WEB)
      why = "manuellt";

   const string cur = m_account.Currency();
   Notify("Lejon stängde " + sym + " " + LotText(sym, vol) + " @ " + PriceText(sym, price) + ": "
          + Signed(profit, 2) + " " + cur + " (" + why + ")");

   const int i = FindSymbol(sym);
   if(i >= 0)
      g_s[i].info = "stängd " + Signed(profit, 2) + " " + cur + " (" + why + ")";

   const datetime t = (datetime)HistoryDealGetInteger(trans.deal, DEAL_TIME);
   DrawTradeMark(sym, "out_" + IntegerToString((long)trans.deal), (profit >= 0.0 ? OBJ_ARROW_CHECK : OBJ_ARROW_STOP),
                 (t > 0 ? t : TimeCurrent()), price, (profit >= 0.0 ? clrLime : clrTomato),
                 "Lejon " + Signed(profit, 2) + " " + cur);
}
//+------------------------------------------------------------------+

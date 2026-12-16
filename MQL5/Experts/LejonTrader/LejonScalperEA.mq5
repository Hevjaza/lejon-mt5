//+------------------------------------------------------------------+
//|                                             LejonScalperEA.mq5   |
//|  Snabb "scalper" för MetaTrader 5 (M1/M5): många små affärer.    |
//|  Fungerar på valfri symbol (_Symbol): BTCUSD, XAUUSD, ETHUSD ... |
//|                                                                  |
//|  Strategi (öppen och enkel, ingen "AI"):                         |
//|   1. Trend på ingångstidsramen (standard M5): EMA 20 mot EMA 50, |
//|      EMA 50 ska luta åt samma håll och priset ligga rätt sida.   |
//|   2. Trend-rekyl: i upptrend köper den när ett ljus har rört     |
//|      EMA 20 och stängt grönt ovanför den (spegelvänt för sälj).  |
//|   3. Sidledes marknad: Bollinger-återgång. Ljuset sticker utanför|
//|      bandet och stänger tillbaka innanför => affär mot mitten.   |
//|   4. Kostnadsfilter: vinstmålet (ATR-baserat) måste vara minst   |
//|      X gånger spread + kommission. Annars står den över.         |
//|                                                                  |
//|  Säkerhet: fast liten %-risk, hård SL och TP på varje order,     |
//|  break-even, tidsstopp, max öppna per symbol, daglig             |
//|  förlustgräns (alla Scalper-grafer tillsammans), spreadfilter,   |
//|  nyhetsfilter, demolås. Ingen martingale, inget grid.            |
//|                                                                  |
//|  Version 1.10: mer aktiv än 1.00 (lösare rekyl/band, kortare     |
//|  paus, max 3 öppna per symbol, bredare guld-session). Samma SL,  |
//|  riskprocent, daglig förlustgräns och demolås.                   |
//|                                                                  |
//|  Egna magiska nummer (2701xx) => krockar inte med LejonTrader    |
//|  (2601xx). Varje robot sköter bara sina egna affärer.            |
//|                                                                  |
//|  Inte finansiell rådgivning. Ingen vinstgaranti.                 |
//|  Testa alltid på demokonto först. CFD och hävstång innebär       |
//|  hög risk att förlora pengar.                                    |
//+------------------------------------------------------------------+
#property copyright   "Lejon / Hevar (Hevjaza)"
#property link        "https://github.com/Hevjaza/lejon-mt5"
#property version     "1.11"
#property description "LejonScalper 1.10: mer aktiv M1/M5-scalper med kostnadsfilter och SL på varje affär. Ingen vinstgaranti. Testa på demokonto först."

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\AccountInfo.mqh>
#include <Trade\SymbolInfo.mqh>

enum ENUM_ASSET_MODE
{
   ASSET_AUTO   = 0,   // Automatiskt från symbolnamnet
   ASSET_GOLD   = 1,   // Guld / metall
   ASSET_CRYPTO = 2    // Krypto (dygnet runt)
};

enum ENUM_SCALP_MODE
{
   SCALP_BOTH    = 0,  // Båda: trend-rekyl + Bollinger-återgång
   SCALP_TREND   = 1,  // Bara trend-rekyl (EMA)
   SCALP_MEANREV = 2   // Bara Bollinger-återgång (sidledes marknad)
};

//--- ===================== ALLMÄNT =====================
input group "=== Allmänt ==="
input ENUM_ASSET_MODE InpAssetMode = ASSET_AUTO; // Tillgångstyp (auto känner igen BTC/ETH/XAU)
input long   InpMagicNumber        = 270101; // Magiskt nummer (2701xx = Scalper, unikt per graf)
input bool   InpDemoOnly           = true;   // Handla bara på demokonto (rekommenderas)
input bool   InpSendPush           = false;  // Skicka push-notiser till iPhone (många affärer = många notiser)
input int    InpSlippagePoints     = 30;     // Max avvikelse i punkter vid order
input int    InpMaxOpenPositions   = 3;      // Max öppna affärer på denna symbol (hård gräns 3)
input bool   InpAllowLongs         = true;   // Tillåt köp
input bool   InpAllowShorts        = true;   // Tillåt sälj

//--- ===================== RISK =====================
input group "=== Risk och affärshantering ==="
input double InpRiskPercent        = 0.25;   // Risk per affär (% av kontot)
input bool   InpUseRiskLots        = false;  // Lot från risk-% (av = fast lot nedan; rekommenderas AV)
input double InpFixedLots          = 0.01;   // Fast lotstorlek (standard 0,01)
input double InpMaxLots            = 0.02;   // Max lot (normalt 0,02). Spärr: aldrig över 0,03 oavsett inställning
input double InpDailyMaxLossPct    = 3.0;    // Daglig förlustgräns (% av morgonens kapital, alla Scalper-grafer)
input bool   InpCloseOnDailyLimit  = true;   // Stäng robotens affärer när dagsgränsen nås
input int    InpMaxTradesPerDay    = 100;    // Max nya affärer per dag på denna graf (0 = obegränsat)
input double InpSlAtrMult          = 1.0;    // Stop-loss = X × ATR
input double InpTpSlRatio          = 1.2;    // Take-profit = X × stop-loss (1.0-1.5)
input bool   InpUseBreakEven       = true;   // Flytta stopp till ingång (plus kommission) vid +R
input double InpBreakEvenR         = 0.6;    // Aktivera break-even vid så många R
input int    InpBreakEvenBufferPts = 0;      // Extra buffert i punkter vid break-even
input int    InpTimeStopMin        = 45;     // Tidsstopp: stäng affären efter så många minuter (0 = av)
input int    InpMaxLossesInRow     = 4;      // Förluster i rad innan kort paus (0 = av)
input int    InpPauseAfterLossesMin = 15;    // Pausens längd i minuter

//--- ===================== KOSTNADER =====================
input group "=== Kostnadsfilter (spread + kommission) ==="
input int    InpMaxSpreadPoints    = 50;     // Max spread i punkter (0 = av; används inte för krypto om %-gräns är satt)
input double InpCryptoMaxSpreadPct = 0.08;   // Krypto: max spread i % av priset (0 = av)
input double InpCommissionPerLot   = 2.25;   // Kommission per sida per lot (kontovaluta, 0 = ingen)
input double InpMinTargetToCost    = 2.5;    // Vinstmålet måste vara minst X × (spread + kommission)

//--- ===================== STRATEGI =====================
input group "=== Strategi ==="
input ENUM_TIMEFRAMES InpEntryTF   = PERIOD_M5;  // Tidsram för signaler (M1 eller M5, oberoende av grafen)
input ENUM_SCALP_MODE InpMode      = SCALP_BOTH; // Vilka lägen roboten handlar
input int    InpFastEma            = 20;     // Snabb EMA (rekylnivå)
input int    InpTrendEma           = 50;     // Trend-EMA
input int    InpTrendSlopeBars     = 2;      // Trend-EMA ska luta över så många ljus
input double InpPullbackAtrTol     = 0.30;   // Hur nära EMA räknas som rekyl (× ATR)
input int    InpBandsPeriod        = 20;     // Bollinger-period
input double InpBandsDeviation     = 1.8;    // Bollinger-avvikelse
input int    InpAtrPeriod          = 14;     // ATR-period
input double InpMaxAtrRatio        = 4.0;    // Handla inte om ATR > X × snitt-ATR (0 = av)
input int    InpAtrAvgPeriod       = 100;    // Antal ljus för snitt-ATR

//--- ===================== SESSION =====================
input group "=== Handelstider (serverns klocka) ==="
input bool   InpUseSessionFilter   = true;   // Använd tidsfilter (gäller guld; krypto styrs nedan)
input bool   InpCryptoAlwaysOn     = true;   // Krypto: handla dygnet runt inkl. helg
input int    InpSessionStartHour   = 1;      // Start timme (0-23)
input int    InpSessionStartMinute = 0;      // Start minut (0-59)
input int    InpSessionEndHour     = 23;     // Slut timme (0-23)
input int    InpSessionEndMinute   = 0;      // Slut minut (0-59)
input int    InpFridayStopHour     = 22;     // Inga nya affärer fredag från denna timme (-1 = av)

//--- ===================== NYHETER =====================
input group "=== Nyhetsfilter (MT5:s ekonomiska kalender) ==="
input bool   InpUseNewsFilter      = true;   // Pausa runt viktiga nyheter
input string InpNewsCurrencies     = "USD";  // Valutor att bevaka, kommaseparerat (t.ex. USD,EUR)
input int    InpNewsMinutesBefore  = 10;     // Minuter före nyheten utan nya affärer
input int    InpNewsMinutesAfter   = 10;     // Minuter efter nyheten utan nya affärer
input bool   InpNewsHighOnly       = true;   // Bara hög viktighet (av = även medel)
input bool   InpNewsBlockIfNoData  = true;   // Pausa om kalendern inte svarar (säkrast)

//--- ===================== AI-ANALYTIKER =====================
input group "=== AI-nyhetsanalytiker (gratis, valfri) ==="
input bool   InpUseAiAnalyst       = true;   // Använd AI-analytikern (RÖD = pausa, baisse = inga köp, hausse = inga sälj)
input string InpAnalystUrl         = "https://raw.githubusercontent.com/Hevjaza/lejon-mt5/analyst-data/signal.json";        // Signal för guld
input string InpAnalystUrlCrypto   = "https://raw.githubusercontent.com/Hevjaza/lejon-mt5/analyst-data/signal_crypto.json";  // Signal för krypto
input int    InpAnalystMaxAgeMin   = 60;     // Signalen är inaktuell efter så många minuter (då handlar boten som vanligt)
input int    InpAnalystPollMin     = 5;      // Hämta ny signal var X:e minut

//--- objekt från standardbiblioteket
CTrade        m_trade;
CPositionInfo m_position;
CAccountInfo  m_account;
CSymbolInfo   m_symbol;

//--- indikatorhandtag (skapas i OnInit, släpps i OnDeinit)
int      g_hEmaFast   = INVALID_HANDLE;
int      g_hEmaTrend  = INVALID_HANDLE;
int      g_hBands     = INVALID_HANDLE;
int      g_hAtr       = INVALID_HANDLE;

//--- tillstånd
datetime g_lastBarTime     = 0;
bool     g_waitNextBar     = true;
int      g_dayKey          = 0;
double   g_dayStartEquity  = 0.0;
bool     g_dailyLimitHit   = false;
bool     g_dailyAlertSent  = false;
bool     g_demoBlocked     = false;
bool     g_isHedging       = true;
bool     g_isCrypto        = false;
string   g_waitReason      = "Startar ...";
string   g_lotReason       = "";
bool     g_newsBlocked     = false;
bool     g_newsError       = false;
string   g_newsText        = "";
datetime g_newsNextCheck   = 0;
ulong    g_lastCommentMs   = 0;
datetime g_lastCloseFail   = 0;

//--- dagens statistik (läses från historiken)
int      g_tradesToday     = 0;
int      g_winsToday       = 0;
int      g_lossesToday     = 0;
int      g_lossStreak      = 0;
double   g_pnlToday        = 0.0;   // denna graf (symbol + magiskt nummer), netto
double   g_familyRealized  = 0.0;   // alla Scalper-grafer (samma 2701xx-familj), netto
datetime g_lastLossTime    = 0;
bool     g_statsDirty      = true;
ulong    g_lastStatsMs     = 0;

//--- riskgränser (klampas i OnInit)
double   g_riskPercent     = 0.25;
double   g_dailyMaxLossPct = 3.0;
int      g_maxOpenPositions = 3;

const string EA_NAME = "LejonScalper";


//+------------------------------------------------------------------+
//| MODUL: AI-signal (samma logik som LejonTrader)                    |
//|  - Fail-open: fel/inaktuell signal blockerar aldrig handeln       |
//+------------------------------------------------------------------+
enum ENUM_AI_STATE
{
   AI_OFF = 0,        // avstängd i inställningarna
   AI_PENDING,        // inte hämtad än
   AI_FRESH,          // giltig och färsk
   AI_STALE,          // för gammal => ignoreras
   AI_ERROR           // kunde inte hämtas/tolkas => ignoreras
};

bool JsonIsSpace(const ushort c)
{
   return (c == ' ' || c == '\t' || c == '\r' || c == '\n');
}

// Plockar ut värdet för "key" (text eller tal). Tom sträng om det saknas.
string JsonField(const string json, const string key)
{
   const string pat = "\"" + key + "\"";
   const int n = StringLen(json);
   int from = 0;
   while(true)
   {
      int p = StringFind(json, pat, from);
      if(p < 0)
         return "";
      from = p + StringLen(pat);
      if(p > 0 && StringGetCharacter(json, p - 1) == '\\')
         continue;
      int i = from;
      while(i < n && JsonIsSpace(StringGetCharacter(json, i)))
         i++;
      if(i >= n || StringGetCharacter(json, i) != ':')
         continue;
      i++;
      while(i < n && JsonIsSpace(StringGetCharacter(json, i)))
         i++;
      if(i >= n)
         return "";
      if(StringGetCharacter(json, i) == '"')
      {
         i++;
         string out = "";
         while(i < n)
         {
            ushort c = StringGetCharacter(json, i);
            if(c == '\\' && i + 1 < n)
            {
               ushort d = StringGetCharacter(json, i + 1);
               if(d == 'n')
                  out += " ";
               else
                  out += ShortToString(d);
               i += 2;
               continue;
            }
            if(c == '"')
               break;
            out += ShortToString(c);
            i++;
         }
         return out;
      }
      int j = i;
      while(j < n)
      {
         ushort c = StringGetCharacter(json, j);
         if(c == ',' || c == '}' || JsonIsSpace(c))
            break;
         j++;
      }
      return StringSubstr(json, i, j - i);
   }
   return "";
}

// "2026-12-03T08:25:11Z" -> datetime (UTC)
datetime ParseIsoUtc(const string iso)
{
   if(StringLen(iso) < 19)
      return 0;
   string t = StringSubstr(iso, 0, 4) + "." + StringSubstr(iso, 5, 2) + "." + StringSubstr(iso, 8, 2)
              + " " + StringSubstr(iso, 11, 8);
   return StringToTime(t);
}

class CAiSignal
{
private:
   string        m_url;
   int           m_maxAgeMin;
   int           m_pollMin;
   datetime      m_nextPoll;
   datetime      m_updatedUtc;
   ENUM_AI_STATE m_state;
   string        m_light;       // green|yellow|red
   string        m_bias;        // bullish|bearish|neutral
   string        m_reason;
   string        m_error;
   double        m_score;
   int           m_fails;

   void Fail(const string why)
   {
      m_fails++;
      m_state = AI_ERROR;
      m_error = why;
      Print(EA_NAME, ": AI-signal: ", why, " – handlar som vanligt.");
   }

public:
   CAiSignal()
   {
      m_url = "";
      m_maxAgeMin = 60;
      m_pollMin = 5;
      m_nextPoll = 0;
      m_updatedUtc = 0;
      m_state = AI_OFF;
      m_light = "";
      m_bias = "";
      m_reason = "";
      m_error = "";
      m_score = 0.0;
      m_fails = 0;
   }

   void Configure(const string url, const bool enabled, const int maxAgeMin, const int pollMin)
   {
      m_url       = url;
      m_maxAgeMin = (maxAgeMin < 5 ? 5 : maxAgeMin);
      m_pollMin   = (pollMin < 1 ? 1 : pollMin);
      m_nextPoll  = 0;
      m_state     = (enabled && StringLen(url) > 0) ? AI_PENDING : AI_OFF;
   }

   void Poll()
   {
      if(m_state == AI_OFF)
         return;
      const datetime nowLocal = TimeLocal();
      if(m_nextPoll > nowLocal)
         return;
      int wait = m_pollMin * 60;
      if(m_fails > 0)
         wait = MathMin(15 * 60, wait * (1 + MathMin(m_fails, 3)));
      m_nextPoll = nowLocal + wait;

      if((bool)MQLInfoInteger(MQL_TESTER))
      {
         m_state = AI_ERROR;
         m_error = "ej i Strategy Tester";
         return;
      }

      char   post[], result[];
      string respHeaders;
      ResetLastError();
      const string url = m_url + "?t=" + IntegerToString((long)TimeGMT());
      const int code = WebRequest("GET", url, "Cache-Control: no-cache\r\n", 8000, post, result, respHeaders);
      if(code == -1)
      {
         const int err = GetLastError();
         if(err == 4060)
            Fail("URL ej tillåten i MT5 (Verktyg > Alternativ > Expert Advisors)");
         else
            Fail("nätverksfel " + IntegerToString(err));
         return;
      }
      if(code != 200)
      {
         Fail("HTTP " + IntegerToString(code));
         return;
      }
      const string json = CharArrayToString(result, 0, WHOLE_ARRAY, CP_UTF8);
      const string light = JsonField(json, "light");
      const string bias  = JsonField(json, "bias");
      const datetime upd = ParseIsoUtc(JsonField(json, "updated_utc"));
      if((light != "green" && light != "yellow" && light != "red") ||
         (bias != "bullish" && bias != "bearish" && bias != "neutral") || upd == 0)
      {
         Fail("ogiltigt svar (saknar light/bias/updated_utc)");
         return;
      }
      const string oldKey = m_light + "/" + m_bias;
      m_light      = light;
      m_bias       = bias;
      m_reason     = JsonField(json, "reason_sv");
      m_score      = StringToDouble(JsonField(json, "score"));
      m_updatedUtc = upd;
      m_fails      = 0;
      m_error      = "";
      m_state      = AI_FRESH;
      if(oldKey != light + "/" + bias)
         PrintFormat("%s: AI-signal %s / %s (poäng %.2f): %s", EA_NAME, light, bias, m_score, m_reason);
   }

   int AgeMinutes() const
   {
      if(m_updatedUtc == 0)
         return -1;
      long d = (long)TimeGMT() - (long)m_updatedUtc;
      return (int)(d < 0 ? 0 : d / 60);
   }

   ENUM_AI_STATE State() const
   {
      if(m_state == AI_FRESH && AgeMinutes() > m_maxAgeMin)
         return AI_STALE;
      return m_state;
   }

   bool   Usable()      const { return State() == AI_FRESH; }
   bool   IsRed()       const { return Usable() && m_light == "red"; }
   bool   BlocksLong()  const { return Usable() && m_bias == "bearish"; }
   bool   BlocksShort() const { return Usable() && m_bias == "bullish"; }
   string Reason()      const { return m_reason; }

   string PanelText() const
   {
      switch(State())
      {
         case AI_OFF:     return "AI-analytiker: av";
         case AI_PENDING: return "AI-analytiker: hämtar ... (handlar som vanligt)";
         case AI_STALE:   return "AI-analytiker: inaktuell (" + IntegerToString(AgeMinutes()) + " min) – handlar som vanligt";
         case AI_ERROR:   return "AI-analytiker: ej tillgänglig – handlar som vanligt (" + m_error + ")";
         default: break;
      }
      string ljus = (m_light == "green" ? "GRÖN" : (m_light == "red" ? "RÖD" : "GUL"));
      string bias = (m_bias == "bullish" ? "hausse" : (m_bias == "bearish" ? "baisse" : "neutral"));
      return "AI-analytiker: " + ljus + " (" + bias + ") " + m_reason + " [" + IntegerToString(AgeMinutes()) + " min]";
   }
};

CAiSignal g_ai;

//--- framåtdeklaration
void CloseAllOurPositions(const string why);

//+------------------------------------------------------------------+
//| Små hjälpfunktioner                                               |
//+------------------------------------------------------------------+
string SvNum(const double value, const int digits)
{
   string s = DoubleToString(value, digits);
   StringReplace(s, ".", ",");
   return s;
}

string SanitizeSymbol(const string symbol)
{
   string s = symbol;
   StringReplace(s, ".", "_");
   StringReplace(s, "-", "_");
   StringReplace(s, "#", "_");
   StringReplace(s, " ", "_");
   StringReplace(s, "/", "_");
   return s;
}

string GvPrefix()
{
   return "LS_" + SanitizeSymbol(_Symbol) + "_" + IntegerToString(InpMagicNumber) + "_";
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

double ClampRisk(const double value, const double lo, const double hi)
{
   if(value < lo)
      return lo;
   if(value > hi)
      return hi;
   return value;
}

int IntMax(const int a, const int b)
{
   return (a > b ? a : b);
}

// Samma "familj" = samma magiska nummer utan de två sista siffrorna (2701xx)
bool IsFamilyMagic(const long magic)
{
   if(magic <= 0)
      return false;
   return (magic / 100 == InpMagicNumber / 100);
}

bool IsDemoAllowed()
{
   if(!InpDemoOnly)
      return true;
   if((bool)MQLInfoInteger(MQL_TESTER) || (bool)MQLInfoInteger(MQL_OPTIMIZATION))
      return true;
   return (m_account.TradeMode() == ACCOUNT_TRADE_MODE_DEMO);
}

void Notify(const string message)
{
   if(!InpSendPush)
      return;
   if((bool)MQLInfoInteger(MQL_TESTER) || (bool)MQLInfoInteger(MQL_OPTIMIZATION))
      return;
   string text = EA_NAME + " " + _Symbol + ": " + message;
   if(StringLen(text) > 255)
      text = StringSubstr(text, 0, 255);
   if(!SendNotification(text))
      Print(EA_NAME, ": Push misslyckades (fel ", GetLastError(),
            "). Kolla MetaQuotes ID under Verktyg → Alternativ → Meddelanden.");
}

double MinStopDistance()
{
   int stops  = m_symbol.StopsLevel();
   int freeze = m_symbol.FreezeLevel();
   int level  = IntMax(stops, freeze) + 1;
   if(level < 1)
      level = 1;
   return (double)level * m_symbol.Point();
}

bool LevelIsFrozen(const double level, const double refPrice)
{
   if(level <= 0.0)
      return false;
   int freeze = m_symbol.FreezeLevel();
   if(freeze <= 0)
      return false;
   return (MathAbs(refPrice - level) < (double)freeze * m_symbol.Point());
}

bool DetectCrypto()
{
   if(InpAssetMode == ASSET_CRYPTO)
      return true;
   if(InpAssetMode == ASSET_GOLD)
      return false;
   string u = _Symbol;
   StringToUpper(u);
   const string keys[] = {"BTC", "ETH", "XBT", "LTC", "SOL", "XRP", "DOGE", "ADA", "BNB", "DOT", "LINK", "AVAX"};
   for(int i = 0; i < ArraySize(keys); i++)
      if(StringFind(u, keys[i]) >= 0)
         return true;
   return false;
}

string TfText(const ENUM_TIMEFRAMES tf)
{
   string s = EnumToString(tf);
   StringReplace(s, "PERIOD_", "");
   return s;
}

//+------------------------------------------------------------------+
//| Spread och kostnader                                              |
//+------------------------------------------------------------------+
double SpreadPrice()
{
   const double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0 || ask < bid)
      return -1.0;
   return (ask - bid);
}

int SpreadPoints()
{
   const double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   const double sp = SpreadPrice();
   if(point <= 0.0 || sp < 0.0)
      return 100000;
   return (int)MathRound(sp / point);
}

double SpreadPct()
{
   const double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   const double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0 || ask < bid)
      return 100.0;
   return (ask - bid) / ((ask + bid) * 0.5) * 100.0;
}

bool SpreadOK()
{
   if(SpreadPrice() < 0.0)
      return false;
   if(g_isCrypto && InpCryptoMaxSpreadPct > 0.0)
      return (SpreadPct() <= InpCryptoMaxSpreadPct);
   if(InpMaxSpreadPoints <= 0)
      return true;
   return (SpreadPoints() <= InpMaxSpreadPoints);
}

// Kommission tur och retur (2 sidor) uttryckt som prisavstånd (oberoende av lotstorlek)
double CommissionDist()
{
   if(InpCommissionPerLot <= 0.0)
      return 0.0;
   const double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   const double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickValue <= 0.0 || tickSize <= 0.0)
      return 0.0;
   return (2.0 * InpCommissionPerLot) / (tickValue / tickSize);
}

// Total kostnad för en affär som prisavstånd: spread + kommission
double TradeCostDist()
{
   double sp = SpreadPrice();
   if(sp < 0.0)
      sp = 0.0;
   return sp + CommissionDist();
}

// Får ett vinstmål på tpDist betala kostnaden minst InpMinTargetToCost gånger?
bool CostOK(const double tpDist, double &cost, double &maxCost)
{
   cost    = TradeCostDist();
   maxCost = (InpMinTargetToCost > 0.0 ? tpDist / InpMinTargetToCost : tpDist);
   if(InpMinTargetToCost <= 0.0)
      return true;
   return (cost <= maxCost);
}

string Pts(const double priceDist)
{
   const double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
   if(point <= 0.0)
      return "?";
   return IntegerToString((long)MathRound(priceDist / point));
}

//+------------------------------------------------------------------+
//| Tidsfilter                                                        |
//+------------------------------------------------------------------+
int MinutesOfDay(const int hour, const int minute)
{
   return hour * 60 + minute;
}

bool InSession()
{
   if(g_isCrypto && InpCryptoAlwaysOn)
      return true;
   if(!InpUseSessionFilter)
      return true;
   MqlDateTime t;
   TimeToStruct(TimeCurrent(), t);
   int now   = MinutesOfDay(t.hour, t.min);
   int start = MinutesOfDay(InpSessionStartHour, InpSessionStartMinute);
   int endt  = MinutesOfDay(InpSessionEndHour,   InpSessionEndMinute);
   if(start == endt)
      return true;
   if(start < endt)
      return (now >= start && now < endt);
   return (now >= start || now < endt);
}

bool FridayCutoff()
{
   if(g_isCrypto && InpCryptoAlwaysOn)
      return false;
   if(InpFridayStopHour < 0)
      return false;
   MqlDateTime t;
   TimeToStruct(TimeCurrent(), t);
   return (t.day_of_week == 5 && t.hour >= InpFridayStopHour);
}

//+------------------------------------------------------------------+
//| Nyhetsfilter (samma som LejonTrader)                              |
//+------------------------------------------------------------------+
void RefreshNewsState()
{
   if(!InpUseNewsFilter)
   {
      g_newsBlocked = false;
      g_newsError   = false;
      g_newsText    = "Av";
      return;
   }
   if((bool)MQLInfoInteger(MQL_TESTER) || (bool)MQLInfoInteger(MQL_OPTIMIZATION))
   {
      g_newsBlocked = false;
      g_newsError   = false;
      g_newsText    = "Av i testläge";
      return;
   }

   const datetime now = TimeTradeServer();
   if(now < g_newsNextCheck)
      return;
   g_newsNextCheck = now + 60;

   g_newsBlocked = false;
   g_newsError   = false;
   g_newsText    = "Inga viktiga nyheter nu";

   const datetime tFrom = now - InpNewsMinutesAfter * 60;
   const datetime tTo   = now + InpNewsMinutesBefore * 60;

   string parts[];
   const int n = StringSplit(InpNewsCurrencies, ',', parts);
   for(int k = 0; k < n; k++)
   {
      string cur = parts[k];
      StringTrimLeft(cur);
      StringTrimRight(cur);
      StringToUpper(cur);
      if(StringLen(cur) == 0)
         continue;

      MqlCalendarValue values[];
      ResetLastError();
      const int cnt = CalendarValueHistory(values, tFrom, tTo, "", cur);
      const int err = GetLastError();
      if(cnt < 0 || (cnt == 0 && err == 5401))
      {
         g_newsError = true;
         continue;
      }

      for(int i = 0; i < cnt; i++)
      {
         MqlCalendarEvent ev;
         if(!CalendarEventById(values[i].event_id, ev))
            continue;
         bool important = (ev.importance == CALENDAR_IMPORTANCE_HIGH);
         if(!InpNewsHighOnly && ev.importance == CALENDAR_IMPORTANCE_MODERATE)
            important = true;
         if(!important)
            continue;

         g_newsBlocked = true;
         g_newsText    = cur + " " + ev.name + " kl " + TimeToString(values[i].time, TIME_MINUTES);
         return;
      }
   }

   if(g_newsError)
      g_newsText = "Kalendern svarar inte";
}

//+------------------------------------------------------------------+
//| Positioner                                                        |
//+------------------------------------------------------------------+
bool IsOurPosition()
{
   return (m_position.Symbol() == _Symbol && m_position.Magic() == InpMagicNumber);
}

void CloseAllOurPositions(const string why)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i))
         continue;
      if(!IsOurPosition())
         continue;
      const ulong ticket = m_position.Ticket();
      if(m_trade.PositionClose(ticket))
         PrintFormat("%s: stängde ticket %I64u (%s)", EA_NAME, ticket, why);
      else
         PrintFormat("%s: kunde inte stänga ticket %I64u. Kod %u (%s)",
                     EA_NAME, ticket, m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
   }
}

int CountOurPositions(int &buys, int &sells)
{
   buys = 0;
   sells = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i))
         continue;
      if(!IsOurPosition())
         continue;
      if(m_position.PositionType() == POSITION_TYPE_BUY)
         buys++;
      else
         sells++;
   }
   return buys + sells;
}

// Flytande resultat för alla Scalper-positioner (alla symboler, samma familj)
double FamilyFloating()
{
   double sum = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i))
         continue;
      if(!IsFamilyMagic(m_position.Magic()))
         continue;
      sum += m_position.Profit() + m_position.Swap();
   }
   return sum;
}

// Flytande resultat för den här grafens positioner
double OurFloating()
{
   double sum = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i))
         continue;
      if(!IsOurPosition())
         continue;
      sum += m_position.Profit() + m_position.Swap();
   }
   return sum;
}

//+------------------------------------------------------------------+
//| Dagens statistik från historiken (bara robotens egna affärer)     |
//+------------------------------------------------------------------+
void RefreshStats()
{
   g_statsDirty  = false;
   g_lastStatsMs = GetTickCount64();

   MqlDateTime t;
   TimeToStruct(TimeCurrent(), t);
   t.hour = 0;
   t.min  = 0;
   t.sec  = 0;
   const datetime dayStart = StructToTime(t);
   if(!HistorySelect(dayStart, TimeCurrent() + 60))
      return;

   int      trades = 0, wins = 0, losses = 0, streak = 0;
   double   pnl = 0.0, fam = 0.0;
   datetime lastLoss = 0;
   long     posIds[];
   double   posNet[];
   int      nPos = 0;

   const int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
   {
      const ulong tk = HistoryDealGetTicket(i);
      if(tk == 0)
         continue;
      const long magic = HistoryDealGetInteger(tk, DEAL_MAGIC);
      if(!IsFamilyMagic(magic))
         continue;
      const double net = HistoryDealGetDouble(tk, DEAL_PROFIT)
                       + HistoryDealGetDouble(tk, DEAL_SWAP)
                       + HistoryDealGetDouble(tk, DEAL_COMMISSION)
                       + HistoryDealGetDouble(tk, DEAL_FEE);
      fam += net;
      if(magic != InpMagicNumber || HistoryDealGetString(tk, DEAL_SYMBOL) != _Symbol)
         continue;
      pnl += net;

      const long posId = HistoryDealGetInteger(tk, DEAL_POSITION_ID);
      int idx = -1;
      for(int k = 0; k < nPos; k++)
      {
         if(posIds[k] == posId)
         {
            idx = k;
            break;
         }
      }
      if(idx < 0)
      {
         idx = nPos;
         nPos++;
         ArrayResize(posIds, nPos, 64);
         ArrayResize(posNet, nPos, 64);
         posIds[idx] = posId;
         posNet[idx] = 0.0;
      }
      posNet[idx] += net;

      const long entry = HistoryDealGetInteger(tk, DEAL_ENTRY);
      if(entry == DEAL_ENTRY_IN)
      {
         trades++;
         continue;
      }
      if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY || entry == DEAL_ENTRY_INOUT)
      {
         if(posNet[idx] >= 0.0)
         {
            wins++;
            streak = 0;
         }
         else
         {
            losses++;
            streak++;
            lastLoss = (datetime)HistoryDealGetInteger(tk, DEAL_TIME);
         }
      }
   }

   g_tradesToday    = trades;
   g_winsToday      = wins;
   g_lossesToday    = losses;
   g_lossStreak     = streak;
   g_pnlToday       = pnl;
   g_familyRealized = fam;
   g_lastLossTime   = lastLoss;
}

void MaybeRefreshStats()
{
   if(g_statsDirty || g_lastStatsMs == 0 || GetTickCount64() - g_lastStatsMs > 5000)
      RefreshStats();
}

//+------------------------------------------------------------------+
//| Ny serverdag? Spara morgonens kapital (persistent).               |
//+------------------------------------------------------------------+
void UpdateDayState()
{
   MqlDateTime t;
   TimeToStruct(TimeCurrent(), t);
   int key = t.year * 10000 + t.mon * 100 + t.day;
   if(key == g_dayKey)
      return;

   g_dayKey         = key;
   g_dailyLimitHit  = false;
   g_dailyAlertSent = false;
   g_statsDirty     = true;

   string gvEq  = GvPrefix() + "DayStartEq";
   string gvDay = GvPrefix() + "DayKey";
   bool isTester = (bool)MQLInfoInteger(MQL_TESTER);

   if(!isTester && GlobalVariableCheck(gvDay) && (int)GlobalVariableGet(gvDay) == key && GlobalVariableCheck(gvEq))
   {
      g_dayStartEquity = GlobalVariableGet(gvEq);
   }
   else
   {
      g_dayStartEquity = m_account.Equity();
      if(!isTester)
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

double FamilyPnlToday()
{
   return g_familyRealized + FamilyFloating();
}

bool DailyLossLimitReached()
{
   if(g_dailyLimitHit)
      return true;
   const double limit = DailyLimitMoney();
   if(limit <= 0.0)
      return false;
   const double pnl = FamilyPnlToday();
   if(pnl <= -limit)
   {
      g_dailyLimitHit = true;
      PrintFormat("%s: Daglig förlustgräns nådd (%.2f %s). Inga nya affärer förrän nästa serverdag.",
                  EA_NAME, pnl, m_account.Currency());
      if(InpCloseOnDailyLimit)
         CloseAllOurPositions("daglig förlustgräns");
      if(!g_dailyAlertSent)
      {
         Notify("Daglig förlustgräns nådd (" + SvNum(pnl, 2) + " " + m_account.Currency() + "). Inga nya affärer idag.");
         g_dailyAlertSent = true;
      }
      return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| Får vi öppna en ny affär just nu? (reason = svensk förklaring)    |
//+------------------------------------------------------------------+
bool CanOpenNewTrade(string &reason)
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
      reason = "tillåt algo-handel i robotens inställningar (fliken Allmänt)";
      return false;
   }
   if(!m_account.TradeAllowed() || !m_account.TradeExpert())
   {
      reason = "mäklaren tillåter inte automatisk handel";
      return false;
   }
   const long tradeMode = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   if(tradeMode == SYMBOL_TRADE_MODE_DISABLED)
   {
      reason = "handel är avstängd på symbolen (marknaden stängd?)";
      return false;
   }
   if(tradeMode == SYMBOL_TRADE_MODE_CLOSEONLY)
   {
      reason = "symbolen är bara stängning just nu";
      return false;
   }
   if(DailyLossLimitReached())
   {
      reason = "daglig förlustgräns nådd (" + SvNum(g_dailyMaxLossPct, 1) + " %) – fortsätter i morgon";
      return false;
   }
   if(!InSession())
   {
      reason = "utanför handelstid";
      return false;
   }
   if(FridayCutoff())
   {
      reason = "fredag kväll, ingen ny affär före helgen";
      return false;
   }
   RefreshNewsState();
   if(g_newsBlocked)
   {
      reason = "nyheter: " + g_newsText;
      return false;
   }
   if(InpUseNewsFilter && g_newsError && InpNewsBlockIfNoData)
   {
      reason = "nyhetskalendern svarar inte (säkerhetsläge)";
      return false;
   }
   if(g_ai.IsRed())
   {
      reason = "AI-analytiker RÖD: " + g_ai.Reason();
      return false;
   }
   if(!SpreadOK())
   {
      if(g_isCrypto && InpCryptoMaxSpreadPct > 0.0)
         reason = "spreaden är för stor (" + SvNum(SpreadPct(), 3) + " %, max " + SvNum(InpCryptoMaxSpreadPct, 3) + " %)";
      else
         reason = "spreaden är för stor (" + IntegerToString(SpreadPoints()) + " punkter, max " + IntegerToString(InpMaxSpreadPoints) + ")";
      return false;
   }
   int buys = 0, sells = 0;
   if(CountOurPositions(buys, sells) >= g_maxOpenPositions)
   {
      reason = "max antal affärer är redan öppna (" + IntegerToString(g_maxOpenPositions) + ")";
      return false;
   }
   if(InpMaxTradesPerDay > 0 && g_tradesToday >= InpMaxTradesPerDay)
   {
      reason = "max antal affärer för dagen är nått (" + IntegerToString(InpMaxTradesPerDay) + ")";
      return false;
   }
   if(InpMaxLossesInRow > 0 && g_lossStreak >= InpMaxLossesInRow && g_lastLossTime > 0)
   {
      const datetime until = g_lastLossTime + IntMax(0, InpPauseAfterLossesMin) * 60;
      if(TimeCurrent() < until)
      {
         reason = IntegerToString(g_lossStreak) + " förluster i rad – vilar till " + TimeToString(until, TIME_MINUTES);
         return false;
      }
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
double CalcLots(const ENUM_ORDER_TYPE type, const double entry, const double sl)
{
   g_lotReason = "";
   const double equity    = MathMin(m_account.Balance(), m_account.Equity());
   const double riskMoney = equity * g_riskPercent / 100.0;
   const double slDist    = MathAbs(entry - sl);
   if(slDist <= 0.0 || riskMoney <= 0.0 || equity <= 0.0)
      return 0.0;

   double lossPerLot = 0.0;
   double profit     = 0.0;
   if(OrderCalcProfit(type, _Symbol, 1.0, entry, sl, profit) && profit < 0.0)
      lossPerLot = -profit;
   else
   {
      const double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      const double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      if(tickValue <= 0.0 || tickSize <= 0.0)
      {
         g_lotReason = "saknar tick-värde från mäklaren – kan inte räkna lot";
         return 0.0;
      }
      lossPerLot = slDist / tickSize * tickValue;
   }
   lossPerLot += 2.0 * MathMax(0.0, InpCommissionPerLot);   // kommission tur och retur
   if(lossPerLot <= 0.0)
      return 0.0;

   double lots    = (InpUseRiskLots ? riskMoney / lossPerLot : InpFixedLots);
   double minLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double stepLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(stepLot <= 0.0)
      stepLot = minLot;
   if(stepLot <= 0.0)
      return 0.0;

   lots = MathFloor(lots / stepLot + 1.0e-12) * stepLot;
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
      g_lotReason = "minsta lot (" + DoubleToString(minLot, VolumeDigits(stepLot)) + ") skulle riskera mer än "
                    + SvNum(g_riskPercent, 2) + " %";
      return 0.0;
   }

   double margin = 0.0;
   if(OrderCalcMargin(type, _Symbol, lots, entry, margin))
   {
      if(margin > m_account.FreeMargin())
      {
         g_lotReason = "för lite fri marginal";
         return 0.0;
      }
   }
   const double outLots = NormalizeDouble(lots, VolumeDigits(stepLot));
   return (outLots > LEJON_HARD_MAX_LOTS + 1.0e-9 ? 0.0 : outLots);   // sista spärr
}

//+------------------------------------------------------------------+
//| ATR på senast stängda ljus                                        |
//+------------------------------------------------------------------+
bool ReadClosedAtr(double &atr)
{
   atr = 0.0;
   if(g_hAtr == INVALID_HANDLE || BarsCalculated(g_hAtr) < InpAtrPeriod + 3)
      return false;
   double buf[];
   ArraySetAsSeries(buf, true);
   if(CopyBuffer(g_hAtr, 0, 0, 3, buf) < 3)
      return false;
   atr = buf[1];
   return (atr > 0.0);
}

//+------------------------------------------------------------------+
//| Tidsstopp och break-even                                          |
//+------------------------------------------------------------------+
void ManageOpenPositions()
{
   if(!m_symbol.RefreshRates())
      return;

   const double point   = m_symbol.Point();
   const double minDist = MinStopDistance();
   const int    digits  = (int)m_symbol.Digits();
   const double commDist = CommissionDist();

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i))
         continue;
      if(!IsOurPosition())
         continue;

      const ulong  ticket    = m_position.Ticket();
      const ENUM_POSITION_TYPE ptype = m_position.PositionType();
      const double openPrice = m_position.PriceOpen();
      const double sl        = m_position.StopLoss();
      const double tp        = m_position.TakeProfit();
      const double current   = m_position.PriceCurrent();
      const datetime opened  = m_position.Time();
      if(ticket == 0 || openPrice <= 0.0 || current <= 0.0)
         continue;

      // 1) Tidsstopp
      if(InpTimeStopMin > 0 && opened > 0 &&
         (long)(TimeCurrent() - opened) >= (long)InpTimeStopMin * 60)
      {
         if(g_lastCloseFail > 0 && (long)(TimeCurrent() - g_lastCloseFail) < 30)
            continue;
         if(m_trade.PositionClose(ticket))
            PrintFormat("%s: tidsstopp – stängde ticket %I64u efter %d min", EA_NAME, ticket, InpTimeStopMin);
         else
         {
            g_lastCloseFail = TimeCurrent();
            PrintFormat("%s: tidsstopp misslyckades på ticket %I64u. Kod %u (%s)",
                        EA_NAME, ticket, m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
         }
         continue;
      }

      // 2) Break-even (ursprungligt R räknas från TP, som roboten aldrig flyttar)
      if(!InpUseBreakEven)
         continue;
      if(LevelIsFrozen(sl, current) || LevelIsFrozen(tp, current))
         continue;
      double initialR = 0.0;
      if(tp > 0.0 && InpTpSlRatio > 0.0)
         initialR = MathAbs(tp - openPrice) / InpTpSlRatio;
      if(initialR <= 0.0)
         continue;

      const double buffer = commDist + (double)IntMax(0, InpBreakEvenBufferPts) * point;
      double newSl = 0.0;
      if(ptype == POSITION_TYPE_BUY)
      {
         if(current - openPrice < InpBreakEvenR * initialR)
            continue;
         newSl = m_symbol.NormalizePrice(openPrice + buffer);
         if(sl > 0.0 && newSl <= sl + point * 0.5)
            continue;
         if(current - newSl < minDist)
            continue;
      }
      else
      {
         if(openPrice - current < InpBreakEvenR * initialR)
            continue;
         newSl = m_symbol.NormalizePrice(openPrice - buffer);
         if(sl > 0.0 && newSl >= sl - point * 0.5)
            continue;
         if(newSl - current < minDist)
            continue;
      }

      if(m_trade.PositionModify(ticket, newSl, tp))
         PrintFormat("%s: break-even på ticket %I64u, ny SL %s", EA_NAME, ticket, DoubleToString(newSl, digits));
      else
         PrintFormat("%s: kunde inte flytta SL på ticket %I64u. Kod %u (%s)",
                     EA_NAME, ticket, m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
   }
}

//+------------------------------------------------------------------+
//| Läs indikatorer från senast stängda ljus                          |
//+------------------------------------------------------------------+
bool ReadMarket(int &trendDir, double &atr, double &emaFast1,
                double &bbUp1, double &bbLo1, string &why)
{
   trendDir = 0;
   atr      = 0.0;
   emaFast1 = 0.0;
   bbUp1    = 0.0;
   bbLo1    = 0.0;
   why      = "";

   const int slopeN = IntMax(1, InpTrendSlopeBars);
   const int need   = IntMax(IntMax(InpTrendEma, InpBandsPeriod), InpAtrPeriod) + slopeN + 5;

   if(Bars(_Symbol, InpEntryTF) < need)
   {
      why = "väntar på tillräckligt med historik";
      return false;
   }
   if(BarsCalculated(g_hEmaFast) < need || BarsCalculated(g_hEmaTrend) < need ||
      BarsCalculated(g_hBands) < need || BarsCalculated(g_hAtr) < InpAtrPeriod + 3)
   {
      why = "väntar på att indikatorerna ska räknas klart";
      return false;
   }

   double ef[], et[], up[], lo[], ab[];
   ArraySetAsSeries(ef, true);
   ArraySetAsSeries(et, true);
   ArraySetAsSeries(up, true);
   ArraySetAsSeries(lo, true);
   ArraySetAsSeries(ab, true);

   if(CopyBuffer(g_hEmaFast, 0, 0, 3, ef) < 3 ||
      CopyBuffer(g_hEmaTrend, 0, 0, slopeN + 2, et) < slopeN + 2)
   {
      why = "kunde inte läsa EMA";
      return false;
   }
   if(CopyBuffer(g_hBands, 1, 0, 3, up) < 3 ||     // 1 = övre bandet
      CopyBuffer(g_hBands, 2, 0, 3, lo) < 3)       // 2 = nedre bandet
   {
      why = "kunde inte läsa Bollinger-banden";
      return false;
   }
   if(CopyBuffer(g_hAtr, 0, 0, 3, ab) < 3)
   {
      why = "kunde inte läsa ATR";
      return false;
   }

   atr = ab[1];
   if(atr <= 0.0)
   {
      why = "ATR saknas";
      return false;
   }
   emaFast1 = ef[1];
   bbUp1    = up[1];
   bbLo1    = lo[1];

   const double close1 = iClose(_Symbol, InpEntryTF, 1);
   if(close1 <= 0.0)
   {
      why = "kunde inte läsa stängningspris";
      return false;
   }

   if(ef[1] > et[1] && et[1] > et[1 + slopeN] && close1 > et[1])
      trendDir = 1;
   else if(ef[1] < et[1] && et[1] < et[1 + slopeN] && close1 < et[1])
      trendDir = -1;

   if(InpMaxAtrRatio > 0.0 && BarsCalculated(g_hAtr) >= InpAtrAvgPeriod + 3)
   {
      double atrHist[];
      ArraySetAsSeries(atrHist, true);
      const int n = InpAtrAvgPeriod + 2;
      if(CopyBuffer(g_hAtr, 0, 0, n, atrHist) == n)
      {
         double sum = 0.0;
         for(int j = 2; j < n; j++)
            sum += atrHist[j];
         const double avgAtr = sum / (double)(n - 2);
         if(avgAtr > 0.0 && atr > InpMaxAtrRatio * avgAtr)
         {
            why = "för vild marknad (ATR " + SvNum(atr / avgAtr, 1) + " × snittet)";
            return false;
         }
      }
   }
   return true;
}

//+------------------------------------------------------------------+
//| Signal på senast stängda ljus: +1 köp, -1 sälj, 0 inget           |
//+------------------------------------------------------------------+
int FindSignal(const int trendDir, const double atr, const double emaFast1,
               const double bbUp1, const double bbLo1, string &kind, string &wait)
{
   kind = "";
   wait = "";
   const double o1 = iOpen(_Symbol, InpEntryTF, 1);
   const double h1 = iHigh(_Symbol, InpEntryTF, 1);
   const double l1 = iLow(_Symbol, InpEntryTF, 1);
   const double c1 = iClose(_Symbol, InpEntryTF, 1);
   if(o1 <= 0.0 || h1 <= 0.0 || l1 <= 0.0 || c1 <= 0.0)
   {
      wait = "kunde inte läsa senaste ljuset";
      return 0;
   }

   const bool useTrend = (InpMode == SCALP_BOTH || InpMode == SCALP_TREND);
   const bool useMR    = (InpMode == SCALP_BOTH || InpMode == SCALP_MEANREV);
   const double tol    = InpPullbackAtrTol * atr;

   if(trendDir > 0)
   {
      if(!useTrend)
      {
         wait = "trend uppåt – Bollinger-läget väntar på sidledes marknad";
         return 0;
      }
      if(l1 <= emaFast1 + tol && c1 > emaFast1 && c1 > o1)
      {
         kind = "trend-rekyl";
         return 1;
      }
      wait = "trend uppåt – väntar på rekyl till EMA " + IntegerToString(InpFastEma);
      return 0;
   }
   if(trendDir < 0)
   {
      if(!useTrend)
      {
         wait = "trend nedåt – Bollinger-läget väntar på sidledes marknad";
         return 0;
      }
      if(h1 >= emaFast1 - tol && c1 < emaFast1 && c1 < o1)
      {
         kind = "trend-rekyl";
         return -1;
      }
      wait = "trend nedåt – väntar på rekyl till EMA " + IntegerToString(InpFastEma);
      return 0;
   }

   // Ingen trend => sidledes
   if(!useMR)
   {
      wait = "ingen tydlig trend just nu";
      return 0;
   }
   if(l1 < bbLo1 && c1 > bbLo1 && c1 > o1)
   {
      kind = "Bollinger-återgång";
      return 1;
   }
   if(h1 > bbUp1 && c1 < bbUp1 && c1 < o1)
   {
      kind = "Bollinger-återgång";
      return -1;
   }
   wait = "sidledes – väntar på studs mot Bollinger-bandet";
   return 0;
}

//+------------------------------------------------------------------+
//| SL och TP från ATR, justerat till mäklarens minimiavstånd         |
//+------------------------------------------------------------------+
bool BuildStops(const ENUM_ORDER_TYPE type, const double atr, double &entry, double &sl, double &tp)
{
   if(!m_symbol.RefreshRates())
      return false;

   const double minDist = MinStopDistance();
   double slDist = InpSlAtrMult * atr;
   if(slDist < minDist)
      slDist = minDist;
   double tpDist = slDist * InpTpSlRatio;
   if(tpDist < minDist)
      tpDist = minDist;

   if(type == ORDER_TYPE_BUY)
   {
      entry = m_symbol.Ask();
      sl    = m_symbol.NormalizePrice(entry - slDist);
      tp    = m_symbol.NormalizePrice(entry + tpDist);
      if(entry - sl < minDist || tp - entry < minDist)
         return false;
   }
   else if(type == ORDER_TYPE_SELL)
   {
      entry = m_symbol.Bid();
      sl    = m_symbol.NormalizePrice(entry + slDist);
      tp    = m_symbol.NormalizePrice(entry - tpDist);
      if(sl - entry < minDist || entry - tp < minDist)
         return false;
   }
   else
      return false;

   return (entry > 0.0 && sl > 0.0 && tp > 0.0);
}

//+------------------------------------------------------------------+
//| Försök öppna en affär på ett ny-stängt ljus                       |
//+------------------------------------------------------------------+
void TryEnter()
{
   int    trendDir = 0;
   double atr = 0.0, emaFast1 = 0.0, bbUp1 = 0.0, bbLo1 = 0.0;
   string why = "";
   if(!ReadMarket(trendDir, atr, emaFast1, bbUp1, bbLo1, why))
   {
      g_waitReason = why;
      return;
   }

   string gate = "";
   if(!CanOpenNewTrade(gate))
   {
      g_waitReason = gate;
      return;
   }

   string kind = "", wait = "";
   const int dir = FindSignal(trendDir, atr, emaFast1, bbUp1, bbLo1, kind, wait);
   if(dir == 0)
   {
      g_waitReason = wait;
      return;
   }
   if(dir > 0 && !InpAllowLongs)
   {
      g_waitReason = "köpsignal, men köp är avstängt i inställningarna";
      return;
   }
   if(dir < 0 && !InpAllowShorts)
   {
      g_waitReason = "säljsignal, men sälj är avstängt i inställningarna";
      return;
   }
   if(dir > 0 && g_ai.BlocksLong())
   {
      g_waitReason = "köpsignal blockerad av AI-analytiker (baisse)";
      return;
   }
   if(dir < 0 && g_ai.BlocksShort())
   {
      g_waitReason = "säljsignal blockerad av AI-analytiker (hausse)";
      return;
   }

   int buys = 0, sells = 0;
   CountOurPositions(buys, sells);
   if(dir > 0 && sells > 0)
   {
      g_waitReason = "köpsignal, men en säljaffär är redan öppen";
      return;
   }
   if(dir < 0 && buys > 0)
   {
      g_waitReason = "säljsignal, men en köpaffär är redan öppen";
      return;
   }

   const long tradeMode = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   if(dir > 0 && !(tradeMode == SYMBOL_TRADE_MODE_FULL || tradeMode == SYMBOL_TRADE_MODE_LONGONLY))
   {
      g_waitReason = "mäklaren tillåter inte köp just nu";
      return;
   }
   if(dir < 0 && !(tradeMode == SYMBOL_TRADE_MODE_FULL || tradeMode == SYMBOL_TRADE_MODE_SHORTONLY))
   {
      g_waitReason = "mäklaren tillåter inte sälj just nu";
      return;
   }

   const ENUM_ORDER_TYPE type = (dir > 0 ? ORDER_TYPE_BUY : ORDER_TYPE_SELL);
   double entry = 0.0, sl = 0.0, tp = 0.0;
   if(!BuildStops(type, atr, entry, sl, tp))
   {
      g_waitReason = "kunde inte sätta giltig SL/TP (mäklarens minsta avstånd)";
      return;
   }

   // Kostnadsfilter: målet måste vara minst X × (spread + kommission)
   double cost = 0.0, maxCost = 0.0;
   if(!CostOK(MathAbs(tp - entry), cost, maxCost))
   {
      g_waitReason = "för dyrt nu – kostnad " + Pts(cost) + " p, mål " + Pts(MathAbs(tp - entry))
                     + " p (behöver " + SvNum(InpMinTargetToCost, 1) + " × kostnaden)";
      return;
   }

   const double lots = CalcLots(type, entry, sl);
   if(lots <= 0.0)
   {
      g_waitReason = (StringLen(g_lotReason) > 0 ? g_lotReason : "kunde inte räkna lotstorlek");
      return;
   }

   const int digits = (int)m_symbol.Digits();
   bool ok = false;
   if(dir > 0)
      ok = m_trade.Buy(lots, _Symbol, 0.0, sl, tp, EA_NAME + " BUY");
   else
      ok = m_trade.Sell(lots, _Symbol, 0.0, sl, tp, EA_NAME + " SELL");

   const uint rc = m_trade.ResultRetcode();
   if(ok && (rc == TRADE_RETCODE_DONE || rc == TRADE_RETCODE_DONE_PARTIAL || rc == TRADE_RETCODE_PLACED))
   {
      const double fill = (m_trade.ResultPrice() > 0.0 ? m_trade.ResultPrice() : entry);
      g_tradesToday++;
      g_statsDirty = true;
      g_waitReason = (dir > 0 ? "köpte (" : "sålde (") + kind + ") – letar efter nästa läge";
      PrintFormat("%s: %s %s lot @ %s  SL %s  TP %s  (%s, kostnad %s p, mål %s p)",
                  EA_NAME, (dir > 0 ? "KÖP" : "SÄLJ"), DoubleToString(lots, 2),
                  DoubleToString(fill, digits), DoubleToString(sl, digits), DoubleToString(tp, digits),
                  kind, Pts(cost), Pts(MathAbs(tp - entry)));
      Notify((dir > 0 ? "Ny KÖP " : "Ny SÄLJ ") + SvNum(lots, 2) + " lot @ " + SvNum(fill, digits));
   }
   else
   {
      g_waitReason = "ordern nekades: " + m_trade.ResultRetcodeDescription();
      PrintFormat("%s: order misslyckades. Kod %u (%s)",
                  EA_NAME, m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
   }
}

//+------------------------------------------------------------------+
//| Statusrutan på grafen (svenska)                                   |
//+------------------------------------------------------------------+
void UpdateChartComment()
{
   const ulong nowMs = GetTickCount64();
   if(g_lastCommentMs > 0 && nowMs - g_lastCommentMs < 1000)
      return;
   g_lastCommentMs = nowMs;

   string gate = "";
   const bool canTrade = CanOpenNewTrade(gate);
   const string status = (canTrade ? "AKTIV – letar efter affärer" : "PAUSAD");
   const string waiting = (canTrade ? g_waitReason : gate);

   const string cur = m_account.Currency();
   const double chartPnl = g_pnlToday + OurFloating();
   const double famPnl   = FamilyPnlToday();
   const double limit    = DailyLimitMoney();

   // Spread mot kostnadsgräns
   string costLine = "Kostnad: väntar på ATR";
   double atr = 0.0;
   if(ReadClosedAtr(atr))
   {
      double slDist = InpSlAtrMult * atr;
      const double minDist = MinStopDistance();
      if(slDist < minDist)
         slDist = minDist;
      const double tpDist = slDist * InpTpSlRatio;
      double cost = 0.0, maxCost = 0.0;
      const bool ok = CostOK(tpDist, cost, maxCost);
      costLine = "Kostnad (spread + kommission): " + Pts(cost) + " p, gräns " + Pts(maxCost) + " p"
                 + " (mål " + Pts(tpDist) + " p / " + SvNum(InpMinTargetToCost, 1) + ") – "
                 + (ok ? "OK" : "FÖR DYRT");
   }

   string spreadLine = "Spread: " + IntegerToString(SpreadPoints()) + " punkter (" + SvNum(SpreadPct(), 3) + " %)";
   if(g_isCrypto && InpCryptoMaxSpreadPct > 0.0)
      spreadLine += ", max " + SvNum(InpCryptoMaxSpreadPct, 3) + " %";
   else if(InpMaxSpreadPoints > 0)
      spreadLine += ", max " + IntegerToString(InpMaxSpreadPoints) + " p";

   int buys = 0, sells = 0;
   const int openPos = CountOurPositions(buys, sells);

   string text =
      "────── " + EA_NAME + " ──────\n"
      + "Symbol: " + _Symbol + " (" + (g_isCrypto ? "krypto, " + (InpCryptoAlwaysOn ? "dygnet runt" : "tidsfilter") : "guld/övrigt")
      + ") | signaler på " + TfText(InpEntryTF) + "\n"
      + "Status: " + status + "\n"
      + "Väntar på: " + waiting + "\n"
      + "Affärer idag: " + IntegerToString(g_tradesToday)
      + (InpMaxTradesPerDay > 0 ? " (max " + IntegerToString(InpMaxTradesPerDay) + ")" : " (ingen gräns)") + "\n"
      + "Vinster / förluster idag: " + IntegerToString(g_winsToday) + " / " + IntegerToString(g_lossesToday) + "\n"
      + "Dagens resultat (denna graf): " + (chartPnl >= 0.0 ? "+" : "") + SvNum(chartPnl, 2) + " " + cur + "\n"
      + "Alla Scalper-grafer idag: " + (famPnl >= 0.0 ? "+" : "") + SvNum(famPnl, 2) + " " + cur
      + " (förlustgräns -" + SvNum(limit, 2) + " " + cur + ")\n"
      + spreadLine + "\n"
      + costLine + "\n"
      + "Risk per affär: " + SvNum(g_riskPercent, 2) + " % | SL " + SvNum(InpSlAtrMult, 1) + " × ATR, TP "
      + SvNum(InpTpSlRatio, 1) + " × SL"
      + (InpTimeStopMin > 0 ? " | tidsstopp " + IntegerToString(InpTimeStopMin) + " min" : "") + "\n"
      + "Öppna affärer: " + IntegerToString(openPos) + " / " + IntegerToString(g_maxOpenPositions) + "\n"
      + "Nyhetsfilter: " + g_newsText + "\n"
      + g_ai.PanelText() + "\n"
      + (g_isHedging ? "" : "OBS: nettokonto – kör inte två robotar på samma symbol!\n")
      + "Servertid: " + TimeToString(TimeCurrent(), TIME_DATE | TIME_MINUTES) + "\n"
      + "Ingen vinstgaranti. Testa på demokonto först.";

   Comment(text);
}

//+------------------------------------------------------------------+
//| Expert initialization                                             |
//+------------------------------------------------------------------+
int OnInit()
{
   if(!m_symbol.Name(_Symbol))
   {
      Print(EA_NAME, ": kunde inte välja symbolen ", _Symbol);
      return(INIT_FAILED);
   }
   m_symbol.Refresh();
   if(!m_symbol.RefreshRates())
      Print(EA_NAME, ": väntar på kurser för ", _Symbol);
   SymbolSelect(_Symbol, true);

   if(InpMagicNumber <= 100)
   {
      Print(EA_NAME, ": Magiskt nummer måste vara större än 100 (t.ex. 270101).");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpMagicNumber / 100 == 2601)
   {
      Print(EA_NAME, ": Magiskt nummer 2601xx tillhör LejonTrader. Använd 2701xx för Scalper.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpSlAtrMult <= 0.0 || InpTpSlRatio <= 0.0)
   {
      Print(EA_NAME, ": SL-multipel och TP/SL-kvot måste vara större än 0.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpMaxOpenPositions < 1)
   {
      Print(EA_NAME, ": Max öppna affärer måste vara minst 1.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   g_maxOpenPositions = InpMaxOpenPositions;
   if(g_maxOpenPositions > 3)
   {
      g_maxOpenPositions = 3;
      Print(EA_NAME, ": Max öppna affärer klampad till 3 (säkerhetsgräns).");
   }
   if(InpFastEma < 2 || InpTrendEma <= InpFastEma || InpBandsPeriod < 2 || InpBandsDeviation <= 0.0 ||
      InpAtrPeriod < 1 || InpTrendSlopeBars < 1)
   {
      Print(EA_NAME, ": Kontrollera EMA (snabb >= 2, trend > snabb), Bollinger och ATR-inställningarna.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpMaxAtrRatio < 0.0 || InpAtrAvgPeriod < 10)
   {
      Print(EA_NAME, ": Max ATR-kvot måste vara >= 0 och snitt-ATR minst 10 ljus.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpSessionStartHour < 0 || InpSessionStartHour > 23 ||
      InpSessionEndHour   < 0 || InpSessionEndHour   > 23 ||
      InpSessionStartMinute < 0 || InpSessionStartMinute > 59 ||
      InpSessionEndMinute   < 0 || InpSessionEndMinute   > 59)
   {
      Print(EA_NAME, ": Fel klockslag i tidsfiltret.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpFridayStopHour < -1 || InpFridayStopHour > 23)
   {
      Print(EA_NAME, ": Fredagsstopp måste vara -1 (av) eller 0-23.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpNewsMinutesBefore < 0 || InpNewsMinutesAfter < 0)
   {
      Print(EA_NAME, ": Nyhetsminuter får inte vara negativa.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpTpSlRatio < 1.0)
      Print(EA_NAME, ": Varning – vinstmålet är mindre än stoppet (TP/SL under 1,0).");
   if(PeriodSeconds(InpEntryTF) > 15 * 60)
      Print(EA_NAME, ": Varning – scalpern är gjord för M1/M5. Större tidsram ger färre affärer.");

   g_riskPercent     = ClampRisk(InpRiskPercent, 0.01, 2.0);
   g_dailyMaxLossPct = ClampRisk(InpDailyMaxLossPct, 0.5, 10.0);
   if(MathAbs(g_riskPercent - InpRiskPercent) > 1.0e-8)
      Print(EA_NAME, ": RiskPercent klampad till ", DoubleToString(g_riskPercent, 2), " %.");

   g_isCrypto  = DetectCrypto();
   g_isHedging = (AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING);
   if(!g_isHedging)
      Print(EA_NAME, ": OBS – kontot är inte ett hedge-konto. Kör inte LejonTrader och LejonScalper på samma symbol.");

   if(!IsDemoAllowed())
   {
      g_demoBlocked = true;
      string msg = EA_NAME + ": DETTA ÄR INTE ETT DEMOKONTO. Roboten vägrar handla så länge 'Handla bara på demokonto' är på.";
      Print(msg);
      Alert(msg);
   }

   g_hEmaFast  = iMA(_Symbol, InpEntryTF, InpFastEma, 0, MODE_EMA, PRICE_CLOSE);
   g_hEmaTrend = iMA(_Symbol, InpEntryTF, InpTrendEma, 0, MODE_EMA, PRICE_CLOSE);
   g_hBands    = iBands(_Symbol, InpEntryTF, InpBandsPeriod, 0, InpBandsDeviation, PRICE_CLOSE);
   g_hAtr      = iATR(_Symbol, InpEntryTF, InpAtrPeriod);
   if(g_hEmaFast == INVALID_HANDLE || g_hEmaTrend == INVALID_HANDLE ||
      g_hBands == INVALID_HANDLE || g_hAtr == INVALID_HANDLE)
   {
      Print(EA_NAME, ": kunde inte skapa indikatorer. Fel: ", GetLastError());
      return(INIT_FAILED);
   }

   m_trade.SetExpertMagicNumber((ulong)InpMagicNumber);
   m_trade.SetDeviationInPoints((ulong)IntMax(0, InpSlippagePoints));
   m_trade.SetTypeFillingBySymbol(_Symbol);
   m_trade.SetAsyncMode(false);

   g_ai.Configure(g_isCrypto ? InpAnalystUrlCrypto : InpAnalystUrl, InpUseAiAnalyst,
                  InpAnalystMaxAgeMin, InpAnalystPollMin);
   EventSetTimer(5);
   g_ai.Poll();

   UpdateDayState();
   RefreshStats();
   g_newsNextCheck = 0;
   RefreshNewsState();
   g_waitNextBar = true;
   g_lastBarTime = iTime(_Symbol, InpEntryTF, 0);
   g_waitReason  = "startad – väntar på nästa stängda ljus";

   PrintFormat("%s 1.11 startad på %s | %s | signaler %s | EMA %d/%d BB %d/%.1f ATR %d | risk %.2f %% | daglig gräns %.2f %% | magic %I64d",
               EA_NAME, _Symbol, g_isCrypto ? "KRYPTO" : "GULD/ÖVRIGT", TfText(InpEntryTF),
               InpFastEma, InpTrendEma, InpBandsPeriod, InpBandsDeviation, InpAtrPeriod,
               g_riskPercent, g_dailyMaxLossPct, InpMagicNumber);
   UpdateChartComment();
   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization                                           |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   if(g_hEmaFast  != INVALID_HANDLE) { IndicatorRelease(g_hEmaFast);  g_hEmaFast  = INVALID_HANDLE; }
   if(g_hEmaTrend != INVALID_HANDLE) { IndicatorRelease(g_hEmaTrend); g_hEmaTrend = INVALID_HANDLE; }
   if(g_hBands    != INVALID_HANDLE) { IndicatorRelease(g_hBands);    g_hBands    = INVALID_HANDLE; }
   if(g_hAtr      != INVALID_HANDLE) { IndicatorRelease(g_hAtr);      g_hAtr      = INVALID_HANDLE; }
   Comment("");
   Print(EA_NAME, " avslutad. Orsakkod: ", reason);
}

//+------------------------------------------------------------------+
//| Tick                                                              |
//+------------------------------------------------------------------+
void OnTick()
{
   UpdateDayState();
   MaybeRefreshStats();
   DailyLossLimitReached();
   g_ai.Poll();

   if(!m_symbol.RefreshRates())
   {
      g_waitReason = "väntar på kursdata";
      UpdateChartComment();
      return;
   }

   ManageOpenPositions();

   const datetime barTime = iTime(_Symbol, InpEntryTF, 0);
   if(barTime == 0)
   {
      g_waitReason = "väntar på ljusdata";
      UpdateChartComment();
      return;
   }

   if(g_waitNextBar)
   {
      if(g_lastBarTime == 0)
         g_lastBarTime = barTime;
      if(barTime != g_lastBarTime)
      {
         g_waitNextBar = false;
         g_lastBarTime = barTime;
         MaybeRefreshStats();
         TryEnter();
      }
   }
   else if(barTime != g_lastBarTime)
   {
      g_lastBarTime = barTime;
      MaybeRefreshStats();
      TryEnter();
   }

   UpdateChartComment();
}

//+------------------------------------------------------------------+
//| Timer: AI-signal, statistik och panel även utan ticks             |
//+------------------------------------------------------------------+
void OnTimer()
{
   g_ai.Poll();
   UpdateDayState();
   MaybeRefreshStats();
   UpdateChartComment();
}

//+------------------------------------------------------------------+
//| Affär tillagd/stängd => uppdatera statistiken                     |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD || trans.deal == 0)
      return;
   if(!HistoryDealSelect(trans.deal))
      return;
   const long magic = HistoryDealGetInteger(trans.deal, DEAL_MAGIC);
   if(!IsFamilyMagic(magic))
      return;
   g_statsDirty = true;

   if(magic != InpMagicNumber || HistoryDealGetString(trans.deal, DEAL_SYMBOL) != _Symbol)
      return;
   const long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY && entry != DEAL_ENTRY_INOUT)
      return;

   const double profit = HistoryDealGetDouble(trans.deal, DEAL_PROFIT)
                       + HistoryDealGetDouble(trans.deal, DEAL_SWAP)
                       + HistoryDealGetDouble(trans.deal, DEAL_COMMISSION)
                       + HistoryDealGetDouble(trans.deal, DEAL_FEE);
   const string sign = (profit >= 0.0 ? "+" : "");
   Notify("Affär stängd " + sign + SvNum(profit, 2) + " " + m_account.Currency());
   PrintFormat("%s: affär stängd, resultat %s%.2f %s (deal %I64u)",
               EA_NAME, sign, profit, m_account.Currency(), trans.deal);
}
//+------------------------------------------------------------------+

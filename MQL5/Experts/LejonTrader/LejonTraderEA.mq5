//+------------------------------------------------------------------+
//|                                              LejonTraderEA.mq5   |
//|  Trend + pullback + ATR-filter för MetaTrader 5                  |
//|  Fungerar på valfri mäklarens symbolnamn (_Symbol):              |
//|  XAUUSD, GOLD, XAUUSDm, BTCUSD, ETHUSD, m.fl.                    |
//|                                                                  |
//|  Strategi (öppen och enkel, ingen "AI"):                         |
//|   1. Högre tidsram (standard H1): EMA 50 mot EMA 200 ger         |
//|      trendriktningen.                                            |
//|   2. Inmatning (standard M15): EMA 20 ska peka samma väg som     |
//|      EMA 50, RSI(14) ska ha dippat och återhämtat sig, och       |
//|      ATR(14) måste visa tillräcklig rörelse.                     |
//|   3. Signalen bedöms bara på ett stängt ljus, inte mitt i.       |
//|                                                                  |
//|  Säkerhet: %-risk, obligatorisk SL/TP, break-even, trailing,     |
//|  daglig förlustgräns, spread-filter, sessionsfilter, max en      |
//|  position per symbol. Ingen martingale, inget grid.              |
//|                                                                  |
//|  Nytt i 1.20:                                                    |
//|   - Gratis AI-nyhetsanalytiker (GitHub-signal, ingen nyckel):    |
//|     RÖD = inga nya affärer, baisse = inga köp, hausse = inga sälj|
//|     Inaktuell/onåbar signal => handlar som vanligt (blockerar ej)|
//|   - Kryptostöd (BTCUSD, ETHUSD m.fl.): dygnet runt inkl. helg,   |
//|     spreadfilter i % av priset, egen signal (signal_crypto.json) |
//|   - Aktivare standard: längre tidsfönster, lösare RSI/ATR-filter |
//|                                                                  |
//|  Nytt i 1.10 (noggrannare):                                      |
//|   - Nyhetsfilter via MT5:s inbyggda ekonomiska kalender          |
//|   - Trendens lutning + pris på rätt sida om EMA 200 (H1)         |
//|   - Stoppar vid för vild marknad (ATR mot sitt snitt)            |
//|   - Max förluster i rad per dag, paus efter stängd affär         |
//|   - Risk räknas på det lägsta av saldo och kapital               |
//|   - Stänger robotens affärer om dagsgränsen nås (valfritt)       |
//|   - Ingen ny affär fredag kväll (före helgen)                    |
//|                                                                  |
//|  Inte finansiell rådgivning. Ingen vinstgaranti.                 |
//|  Testa alltid på demokonto först. CFD och hävstång innebär       |
//|  hög risk att förlora pengar.                                    |
//+------------------------------------------------------------------+
#property copyright   "Lejon / Hevar (Hevjaza)"
#property link        "https://github.com/Hevjaza/lejon-mt5"
#property version     "1.21"
#property description "LejonTrader: trend + pullback + ATR. Ingen vinstgaranti. Testa på demokonto först."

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

//--- ===================== ALLMÄNT =====================
input group "=== Allmänt ==="
input ENUM_ASSET_MODE InpAssetMode = ASSET_AUTO; // Tillgångstyp (auto känner igen BTC/ETH/XAU)
input long   InpMagicNumber        = 260101; // Magiskt nummer (unikt per inställning)
input bool   InpDemoOnly           = true;   // Handla bara på demokonto (rekommenderas)
input bool   InpSendPush           = true;   // Skicka push-notiser till iPhone
input int    InpSlippagePoints     = 30;     // Max avvikelse i punkter vid order
input int    InpMaxOpenPositions   = 1;      // Max öppna affärer på denna symbol
input bool   InpAllowLongs         = true;   // Tillåt köp
input bool   InpAllowShorts        = true;   // Tillåt sälj

//--- ===================== RISK =====================
input group "=== Risk och affärshantering ==="
input double InpRiskPercent        = 0.5;    // Risk per affär (% av kontot)
input bool   InpUseRiskLots        = false;  // Lot från risk-% (av = fast lot nedan; rekommenderas AV)
input double InpFixedLots          = 0.01;   // Fast lotstorlek (standard 0,01)
input double InpMaxLots            = 0.02;   // Max lot (normalt 0,02). Spärr: aldrig över 0,03 oavsett inställning
input double InpDailyMaxLossPct    = 2.0;    // Daglig förlustgräns (% av morgonens kapital)
input int    InpMaxSpreadPoints    = 45;     // Max spread i punkter (0 = av)
input int    InpMaxTradesPerDay    = 8;      // Max nya affärer per dag (0 = obegränsat)
input double InpSlAtrMult          = 1.5;    // Stop-loss = X × ATR
input double InpTpAtrMult          = 3.0;    // Take-profit = X × ATR (1:2 mot SL 1.5)
input bool   InpUseBreakEven       = true;   // Flytta stopp till ingång vid +R
input double InpBreakEvenR         = 1.0;    // Aktivera break-even vid så många R
input int    InpBreakEvenBufferPts = 10;     // Liten buffert i punkter ovanför/under ingång
input bool   InpUseTrailing        = true;   // Använd ATR-trailingstopp
input double InpTrailAtrMult       = 1.5;    // Trailingstopp = X × ATR bakom priset
input double InpTrailStartR        = 1.0;    // Börja traila efter så många R
input bool   InpCloseOnDailyLimit  = true;   // Stäng robotens affärer när dagsgränsen nås
input int    InpMaxLossesInRow     = 3;      // Max förluster i rad per dag, sedan paus (0 = av)
input int    InpCooldownBars       = 1;      // Vänta så många ljus efter en stängd affär (0 = av)

//--- ===================== STRATEGI =====================
input group "=== Strategi ==="
input ENUM_TIMEFRAMES InpTrendTF   = PERIOD_H1;  // Högre tidsram för trend
input int    InpTrendFastPeriod    = 50;         // Trend EMA snabb (H1)
input int    InpTrendSlowPeriod    = 200;        // Trend EMA långsam (H1)
input ENUM_TIMEFRAMES InpEntryTF   = PERIOD_M15; // Tidsram för ingång
input int    InpEntryFastPeriod    = 20;         // Ingångs-EMA snabb (M15)
input int    InpEntrySlowPeriod    = 50;         // Ingångs-EMA långsam (M15)
input int    InpRsiPeriod          = 14;         // RSI-period
input double InpRsiLongLevel       = 45.0;       // RSI-nivå för köp-återhämtning
input double InpRsiShortLevel      = 55.0;       // RSI-nivå för sälj-återhämtning
input int    InpRsiLookback        = 8;          // Hur många ljus bakåt RSI får ha dippat
input int    InpAtrPeriod          = 14;         // ATR-period
input double InpMinAtrPricePct     = 0.04;       // Minsta ATR i % av priset (0 = av)
input int    InpMinAtrPoints       = 0;          // Minsta ATR i punkter (0 = av)
input bool   InpRequireTrendSlope  = true;       // Trend-EMA snabb måste luta åt affärens håll
input bool   InpRequirePriceSide   = true;       // Priset måste ligga på rätt sida om trend-EMA långsam
input double InpMaxAtrRatio        = 3.0;        // Handla inte om ATR > X × snitt-ATR (0 = av)
input int    InpAtrAvgPeriod       = 100;        // Antal ljus för snitt-ATR

//--- ===================== SESSION =====================
input group "=== Handelstider (serverns klocka) ==="
input bool   InpUseSessionFilter   = true;   // Använd tidsfilter (gäller guld; krypto styrs nedan)
input bool   InpCryptoAlwaysOn     = true;   // Krypto: handla dygnet runt inkl. helg (ignorerar tidsfilter och fredagsstopp)
input double InpCryptoMaxSpreadPct = 0.10;   // Krypto: max spread i % av priset (0 = av; ersätter punktgränsen)
input int    InpSessionStartHour   = 3;      // Start timme (0-23)
input int    InpSessionStartMinute = 0;      // Start minut (0-59)
input int    InpSessionEndHour     = 22;     // Slut timme (0-23)
input int    InpSessionEndMinute   = 0;      // Slut minut (0-59)
input int    InpFridayStopHour     = 21;     // Inga nya affärer fredag från denna timme (-1 = av)

//--- ===================== NYHETER =====================
input group "=== Nyhetsfilter (MT5:s ekonomiska kalender) ==="
input bool   InpUseNewsFilter      = true;   // Pausa runt viktiga nyheter
input string InpNewsCurrencies     = "USD";  // Valutor att bevaka, kommaseparerat (t.ex. USD,EUR)
input int    InpNewsMinutesBefore  = 30;     // Minuter före nyheten utan nya affärer
input int    InpNewsMinutesAfter   = 30;     // Minuter efter nyheten utan nya affärer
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
int      g_hTrendFast  = INVALID_HANDLE;
int      g_hTrendSlow  = INVALID_HANDLE;
int      g_hEntryFast  = INVALID_HANDLE;
int      g_hEntrySlow  = INVALID_HANDLE;
int      g_hRsi        = INVALID_HANDLE;
int      g_hAtr        = INVALID_HANDLE;

//--- tillstånd
datetime g_lastBarTime     = 0;
int      g_dayKey          = 0;
double   g_dayStartEquity  = 0.0;
bool     g_dailyLimitHit   = false;
bool     g_dailyAlertSent  = false;
bool     g_demoBlocked     = false;
bool     g_waitNextBar     = true;   // vänta på nästa stängda ljus efter start
string   g_statusReason    = "";
datetime g_lastCloseTime   = 0;      // senaste stängda affär (för paus efter affär)
bool     g_newsBlocked     = false;
bool     g_newsError       = false;
string   g_newsText        = "";
datetime g_newsNextCheck   = 0;
ulong    g_lastCommentMs   = 0;

// Ursprungligt R per position (fungerar även i Strategy Tester)
ulong    g_riskTickets[];
double   g_riskValues[];

//--- riskgränser (klampas i OnInit)
double   g_riskPercent     = 0.5;
double   g_dailyMaxLossPct = 2.0;

const string EA_NAME = "LejonTrader";


//+------------------------------------------------------------------+
//| MODUL: AI-signal (hämtar och tolkar signal-JSON via WebRequest)   |
//|  - Minimal JSON-tolk (bara fälten vi behöver)                     |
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
         continue;                            // citattecken inne i en text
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
      int j = i;                               // tal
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
      Print("LejonTrader: AI-signal: ", why, " – handlar som vanligt.");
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

   // Anropas från OnTimer. Hämtar högst var m_pollMin:e minut.
   void Poll()
   {
      if(m_state == AI_OFF)
         return;
      const datetime nowLocal = TimeLocal();
      if(m_nextPoll > nowLocal)
         return;
      // vid upprepade fel: vänta längre (max 15 min) så vi inte spammar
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
         PrintFormat("LejonTrader: AI-signal %s / %s (poäng %.2f): %s", light, bias, m_score, m_reason);
   }

   int AgeMinutes() const
   {
      if(m_updatedUtc == 0)
         return -1;
      long d = (long)TimeGMT() - (long)m_updatedUtc;
      return (int)(d < 0 ? 0 : d / 60);
   }

   // Aktuellt tillstånd inklusive åldersbedömning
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

   // Rad till panelen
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
bool      g_isCrypto = false;   // sätts i OnInit (per-symbol-inställning)

//--- framåtdeklaration (används innan funktionen är skriven)
void CloseAllOurPositions(const string why);

//+------------------------------------------------------------------+
//| Hjälp: svensk siffra med kommatecken                              |
//+------------------------------------------------------------------+
string SvNum(const double value, const int digits)
{
   string s = DoubleToString(value, digits);
   StringReplace(s, ".", ",");
   return s;
}

//+------------------------------------------------------------------+
//| Hjälp: gör symbolnamn säkert för globala variabler                |
//+------------------------------------------------------------------+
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

//+------------------------------------------------------------------+
//| Prefix för globala variabler (överlever omstart av MT5)           |
//+------------------------------------------------------------------+
string GvPrefix()
{
   return "LT_" + SanitizeSymbol(_Symbol) + "_" + IntegerToString(InpMagicNumber) + "_";
}

//+------------------------------------------------------------------+
//| Antal decimaler i volymsteget                                     |
//+------------------------------------------------------------------+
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

//+------------------------------------------------------------------+
//| Klämd risk (aldrig under 0,05 % eller över 5 %)                   |
//+------------------------------------------------------------------+
double ClampRisk(const double value, const double lo, const double hi)
{
   if(value < lo)
      return lo;
   if(value > hi)
      return hi;
   return value;
}

//+------------------------------------------------------------------+
//| Max av två heltal (utan implicit double-konvertering)             |
//+------------------------------------------------------------------+
int IntMax(const int a, const int b)
{
   return (a > b ? a : b);
}


//+------------------------------------------------------------------+
//| Får roboten handla på det här kontot?                             |
//+------------------------------------------------------------------+
bool IsDemoAllowed()
{
   if(!InpDemoOnly)
      return true;
   if((bool)MQLInfoInteger(MQL_TESTER) || (bool)MQLInfoInteger(MQL_OPTIMIZATION))
      return true;
   return (m_account.TradeMode() == ACCOUNT_TRADE_MODE_DEMO);
}

//+------------------------------------------------------------------+
//| Push-notis till iPhone (hoppas över i Strategy Tester)            |
//+------------------------------------------------------------------+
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

//+------------------------------------------------------------------+
//| Minsta tillåtna avstånd för SL/TP (stops + freeze + 1 punkt)      |
//+------------------------------------------------------------------+
double MinStopDistance()
{
   int stops  = m_symbol.StopsLevel();
   int freeze = m_symbol.FreezeLevel();
   int level  = IntMax(stops, freeze) + 1;
   if(level < 1)
      level = 1;
   return (double)level * m_symbol.Point();
}

//+------------------------------------------------------------------+
//| Är en nivå fryst (för nära aktuellt pris för att ändras)?         |
//+------------------------------------------------------------------+
bool LevelIsFrozen(const double level, const double refPrice)
{
   if(level <= 0.0)
      return false;
   int freeze = m_symbol.FreezeLevel();
   if(freeze <= 0)
      return false;
   return (MathAbs(refPrice - level) < (double)freeze * m_symbol.Point());
}

//+------------------------------------------------------------------+
//| Är symbolen krypto? (auto: BTC/ETH/XBT/LTC/SOL/XRP/DOGE ...)      |
//+------------------------------------------------------------------+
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

   g_isCrypto = DetectCrypto();
   g_ai.Configure(g_isCrypto ? InpAnalystUrlCrypto : InpAnalystUrl, InpUseAiAnalyst,
                  InpAnalystMaxAgeMin, InpAnalystPollMin);
   EventSetTimer(15);
   g_ai.Poll();
   PrintFormat("%s: tillgång %s | AI-analytiker %s | tidsfilter %s", EA_NAME,
               g_isCrypto ? "KRYPTO" : "GULD/ÖVRIGT", InpUseAiAnalyst ? "på" : "av",
               (g_isCrypto && InpCryptoAlwaysOn) ? "av (dygnet runt)" : (InpUseSessionFilter ? "på" : "av"));

   g_riskPercent     = ClampRisk(InpRiskPercent, 0.05, 5.0);
   g_dailyMaxLossPct = ClampRisk(InpDailyMaxLossPct, 0.5, 10.0);
   if(MathAbs(g_riskPercent - InpRiskPercent) > 1.0e-8)
      Print(EA_NAME, ": RiskPercent klampad till ", DoubleToString(g_riskPercent, 2), " %.");
   if(InpRiskPercent > 2.0)
      Print(EA_NAME, ": Varning – risk över 2 % per affär är hög.");

   if(InpTrendFastPeriod < 2 || InpTrendSlowPeriod <= InpTrendFastPeriod)
   {
      Print(EA_NAME, ": Trend-EMA måste vara >= 2 och långsam > snabb.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpEntryFastPeriod < 2 || InpEntrySlowPeriod <= InpEntryFastPeriod)
   {
      Print(EA_NAME, ": Ingångs-EMA måste vara >= 2 och långsam > snabb.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpRsiPeriod < 2 || InpAtrPeriod < 1 || InpRsiLookback < 1)
   {
      Print(EA_NAME, ": RSI-period >= 2, ATR-period >= 1, RSI-lookback >= 1.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpSlAtrMult <= 0.0 || InpTpAtrMult <= 0.0)
   {
      Print(EA_NAME, ": SL- och TP-multiplar måste vara större än 0.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpMaxOpenPositions < 1)
   {
      Print(EA_NAME, ": Max öppna affärer måste vara minst 1.");
      return(INIT_PARAMETERS_INCORRECT);
   }
   if(InpMagicNumber <= 0)
   {
      Print(EA_NAME, ": Magiskt nummer måste vara större än 0.");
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
   if(InpMaxAtrRatio < 0.0 || InpAtrAvgPeriod < 10)
   {
      Print(EA_NAME, ": Max ATR-kvot måste vara >= 0 och snitt-ATR minst 10 ljus.");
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
   if(InpTpAtrMult < InpSlAtrMult)
      Print(EA_NAME, ": Varning – vinstmålet är mindre än stoppet (sämre än 1:1).");
   if(InpRsiLongLevel <= 0.0 || InpRsiLongLevel >= 100.0 ||
      InpRsiShortLevel <= 0.0 || InpRsiShortLevel >= 100.0)
   {
      Print(EA_NAME, ": RSI-nivåer måste ligga mellan 0 och 100.");
      return(INIT_PARAMETERS_INCORRECT);
   }

   if(!IsDemoAllowed())
   {
      g_demoBlocked = true;
      string msg = EA_NAME + ": DETTA ÄR INTE ETT DEMOKONTO. Roboten vägrar handla så länge 'Handla bara på demokonto' är på. Byt till demokonto.";
      Print(msg);
      Alert(msg);
   }

   g_hTrendFast = iMA(_Symbol, InpTrendTF, InpTrendFastPeriod, 0, MODE_EMA, PRICE_CLOSE);
   g_hTrendSlow = iMA(_Symbol, InpTrendTF, InpTrendSlowPeriod, 0, MODE_EMA, PRICE_CLOSE);
   g_hEntryFast = iMA(_Symbol, InpEntryTF, InpEntryFastPeriod, 0, MODE_EMA, PRICE_CLOSE);
   g_hEntrySlow = iMA(_Symbol, InpEntryTF, InpEntrySlowPeriod, 0, MODE_EMA, PRICE_CLOSE);
   g_hRsi       = iRSI(_Symbol, InpEntryTF, InpRsiPeriod, PRICE_CLOSE);
   g_hAtr       = iATR(_Symbol, InpEntryTF, InpAtrPeriod);

   if(g_hTrendFast == INVALID_HANDLE || g_hTrendSlow == INVALID_HANDLE ||
      g_hEntryFast == INVALID_HANDLE || g_hEntrySlow == INVALID_HANDLE ||
      g_hRsi == INVALID_HANDLE || g_hAtr == INVALID_HANDLE)
   {
      Print(EA_NAME, ": kunde inte skapa indikatorer. Fel: ", GetLastError());
      return(INIT_FAILED);
   }

   m_trade.SetExpertMagicNumber((ulong)InpMagicNumber);
   m_trade.SetDeviationInPoints((uint)IntMax(0, InpSlippagePoints));
   m_trade.SetTypeFillingBySymbol(_Symbol);
   m_trade.SetAsyncMode(false);

   UpdateDayState();
   g_newsNextCheck = 0;
   RefreshNewsState();
   g_waitNextBar = true;
   g_lastBarTime = iTime(_Symbol, InpEntryTF, 0);

   PrintFormat("%s startad på %s | trend %s EMA %d/%d | ingång %s EMA %d/%d RSI %d ATR %d | risk %.2f %% | daglig gräns %.2f %% | magic %d",
               EA_NAME, _Symbol,
               EnumToString(InpTrendTF), InpTrendFastPeriod, InpTrendSlowPeriod,
               EnumToString(InpEntryTF), InpEntryFastPeriod, InpEntrySlowPeriod,
               InpRsiPeriod, InpAtrPeriod,
               g_riskPercent, g_dailyMaxLossPct, (int)InpMagicNumber);

   return(INIT_SUCCEEDED);
}

//+------------------------------------------------------------------+
//| Expert deinitialization                                           |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   EventKillTimer();
   if(g_hTrendFast != INVALID_HANDLE) { IndicatorRelease(g_hTrendFast); g_hTrendFast = INVALID_HANDLE; }
   if(g_hTrendSlow != INVALID_HANDLE) { IndicatorRelease(g_hTrendSlow); g_hTrendSlow = INVALID_HANDLE; }
   if(g_hEntryFast != INVALID_HANDLE) { IndicatorRelease(g_hEntryFast); g_hEntryFast = INVALID_HANDLE; }
   if(g_hEntrySlow != INVALID_HANDLE) { IndicatorRelease(g_hEntrySlow); g_hEntrySlow = INVALID_HANDLE; }
   if(g_hRsi       != INVALID_HANDLE) { IndicatorRelease(g_hRsi);       g_hRsi       = INVALID_HANDLE; }
   if(g_hAtr       != INVALID_HANDLE) { IndicatorRelease(g_hAtr);       g_hAtr       = INVALID_HANDLE; }
   Comment("");
   Print(EA_NAME, " avslutad. Orsakkod: ", reason);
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

//+------------------------------------------------------------------+
//| Dagens resultat i pengar                                          |
//+------------------------------------------------------------------+
double DailyPnlMoney()
{
   if(g_dayStartEquity <= 0.0)
      return 0.0;
   return (m_account.Equity() - g_dayStartEquity);
}

//+------------------------------------------------------------------+
//| Dagens resultat i procent                                         |
//+------------------------------------------------------------------+
double DailyPnlPercent()
{
   if(g_dayStartEquity <= 0.0)
      return 0.0;
   return (DailyPnlMoney() / g_dayStartEquity) * 100.0;
}

//+------------------------------------------------------------------+
//| Har den dagliga förlustgränsen nåtts?                             |
//+------------------------------------------------------------------+
bool DailyLossLimitReached()
{
   if(g_dailyLimitHit)
      return true;
   if(g_dayStartEquity <= 0.0)
      return false;

   double lossPct = -DailyPnlPercent();
   if(lossPct >= g_dailyMaxLossPct)
   {
      g_dailyLimitHit = true;
      PrintFormat("%s: Daglig förlustgräns nådd (%.2f %%). Inga nya affärer förrän nästa serverdag.",
                  EA_NAME, lossPct);
      if(InpCloseOnDailyLimit)
         CloseAllOurPositions("daglig förlustgräns");
      if(!g_dailyAlertSent)
      {
         Notify("Daglig förlustgräns nådd (" + SvNum(lossPct, 2) + " %). Inga nya affärer idag.");
         g_dailyAlertSent = true;
      }
      return true;
   }
   return false;
}

//+------------------------------------------------------------------+
//| Spread i punkter                                                  |
//+------------------------------------------------------------------+
int SpreadPoints()
{
   if(!m_symbol.RefreshRates())
      return 100000;
   double point = m_symbol.Point();
   if(point <= 0.0)
      return 100000;
   double ask = m_symbol.Ask();
   double bid = m_symbol.Bid();
   if(ask <= 0.0 || bid <= 0.0 || ask < bid)
      return 100000;
   return (int)MathRound((ask - bid) / point);
}

//+------------------------------------------------------------------+
//| Är spreaden godkänd?                                              |
//+------------------------------------------------------------------+
bool SpreadOK()
{
   if(g_isCrypto && InpCryptoMaxSpreadPct > 0.0)
   {
      if(!m_symbol.RefreshRates())
         return false;
      const double ask = m_symbol.Ask(), bid = m_symbol.Bid();
      if(ask <= 0.0 || bid <= 0.0 || ask < bid)
         return false;
      return ((ask - bid) / ((ask + bid) * 0.5) * 100.0 <= InpCryptoMaxSpreadPct);
   }
   if(InpMaxSpreadPoints <= 0)
      return true;
   return (SpreadPoints() <= InpMaxSpreadPoints);
}

//+------------------------------------------------------------------+
//| Minuter sedan midnatt                                             |
//+------------------------------------------------------------------+
int MinutesOfDay(const int hour, const int minute)
{
   return hour * 60 + minute;
}

//+------------------------------------------------------------------+
//| Inom tillåten handelstid (serverns klocka)?                       |
//+------------------------------------------------------------------+
bool InSession()
{
   if(g_isCrypto && InpCryptoAlwaysOn)
      return true;                 // krypto handlas dygnet runt, även helger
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
   // passerar midnatt, t.ex. 22:00–06:00
   return (now >= start || now < endt);
}

//+------------------------------------------------------------------+
//| Fredag kväll? Inga nya affärer strax före helgen                  |
//+------------------------------------------------------------------+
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
//| Nyhetsfilter: kolla MT5-kalendern högst en gång per minut         |
//| (kalendern använder serverns tid, TimeTradeServer)                |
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
      // Kalendern finns inte i Strategy Tester (fel 4014)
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
      if(cnt < 0 || (cnt == 0 && err == 5401))   // 5401 = kalendern svarar inte i tid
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
//| Stäng alla affärer som den här roboten äger på symbolen           |
//+------------------------------------------------------------------+
void CloseAllOurPositions(const string why)
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i))
         continue;
      if(m_position.Symbol() != _Symbol || m_position.Magic() != InpMagicNumber)
         continue;
      const ulong ticket = m_position.Ticket();
      if(m_trade.PositionClose(ticket))
         PrintFormat("%s: stängde ticket %I64u (%s)", EA_NAME, ticket, why);
      else
         PrintFormat("%s: kunde inte stänga ticket %I64u. Kod %u (%s)",
                     EA_NAME, ticket, m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
   }
}

//+------------------------------------------------------------------+
//| Antal förluster i rad idag (robotens egna stängda affärer)        |
//+------------------------------------------------------------------+
int CountLossesInRowToday()
{
   MqlDateTime t;
   TimeToStruct(TimeCurrent(), t);
   t.hour = 0;
   t.min  = 0;
   t.sec  = 0;
   datetime dayStart = StructToTime(t);
   if(!HistorySelect(dayStart, TimeCurrent() + 60))
      return 0;

   int streak = 0;
   const int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0)
         continue;
      if(HistoryDealGetString(ticket, DEAL_SYMBOL) != _Symbol)
         continue;
      if(HistoryDealGetInteger(ticket, DEAL_MAGIC) != InpMagicNumber)
         continue;
      const long entry = HistoryDealGetInteger(ticket, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY && entry != DEAL_ENTRY_INOUT)
         continue;
      const double result = HistoryDealGetDouble(ticket, DEAL_PROFIT)
                          + HistoryDealGetDouble(ticket, DEAL_SWAP)
                          + HistoryDealGetDouble(ticket, DEAL_COMMISSION)
                          + HistoryDealGetDouble(ticket, DEAL_FEE);
      if(result < 0.0)
         streak++;
      else
         streak = 0;
   }
   return streak;
}

//+------------------------------------------------------------------+
//| Antal öppna affärer som den här roboten äger på symbolen          |
//+------------------------------------------------------------------+
int CountOurPositions()
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i))
         continue;
      if(m_position.Symbol() == _Symbol && m_position.Magic() == InpMagicNumber)
         count++;
   }
   return count;
}

//+------------------------------------------------------------------+
//| Antal nya affärer (in-deals) idag för den här roboten             |
//+------------------------------------------------------------------+
int CountTodayEntries()
{
   MqlDateTime t;
   TimeToStruct(TimeCurrent(), t);
   t.hour = 0;
   t.min  = 0;
   t.sec  = 0;
   datetime dayStart = StructToTime(t);
   if(!HistorySelect(dayStart, TimeCurrent() + 60))
      return 100000;

   int entries = 0;
   const int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0)
         continue;
      if(HistoryDealGetString(ticket, DEAL_SYMBOL) != _Symbol)
         continue;
      if(HistoryDealGetInteger(ticket, DEAL_MAGIC) != InpMagicNumber)
         continue;
      if(HistoryDealGetInteger(ticket, DEAL_ENTRY) == DEAL_ENTRY_IN)
         entries++;
   }
   return entries;
}

//+------------------------------------------------------------------+
//| Får vi öppna en ny affär just nu?                                 |
//+------------------------------------------------------------------+
bool CanOpenNewTrade(string &reason)
{
   if(g_demoBlocked)
   {
      reason = "Pausad – bara demokonto är tillåtet";
      return false;
   }
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
   {
      reason = "Pausad – slå på Algo Trading (knappen ska vara grön)";
      return false;
   }
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))
   {
      reason = "Pausad – tillåt algo-handel i robotens inställningar";
      return false;
   }
   if(!m_account.TradeAllowed() || !m_account.TradeExpert())
   {
      reason = "Pausad – mäklaren tillåter inte automatisk handel";
      return false;
   }

   long tradeMode = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   if(tradeMode == SYMBOL_TRADE_MODE_DISABLED)
   {
      reason = "Pausad – handel är avstängd på symbolen";
      return false;
   }
   if(tradeMode == SYMBOL_TRADE_MODE_CLOSEONLY)
   {
      reason = "Pausad – symbolen är bara stängning just nu";
      return false;
   }

   if(DailyLossLimitReached())
   {
      reason = "Pausad – daglig förlustgräns nådd";
      return false;
   }
   if(!InSession())
   {
      reason = "Pausad – utanför handelstid";
      return false;
   }
   if(FridayCutoff())
   {
      reason = "Pausad – fredag kväll, ingen ny affär före helgen";
      return false;
   }
   RefreshNewsState();
   if(g_newsBlocked)
   {
      reason = "Pausad – nyheter: " + g_newsText;
      return false;
   }
   if(InpUseNewsFilter && g_newsError && InpNewsBlockIfNoData)
   {
      reason = "Pausad – nyhetskalendern svarar inte (säkerhetsläge)";
      return false;
   }
   if(g_ai.IsRed())
   {
      reason = "Pausad – AI-analytiker RÖD: " + g_ai.Reason();
      return false;
   }
   if(!SpreadOK())
   {
      reason = "Pausad – spreaden är för stor (" + IntegerToString(SpreadPoints()) + " punkter)";
      return false;
   }
   if(InpCooldownBars > 0 && g_lastCloseTime > 0 &&
      (long)(TimeCurrent() - g_lastCloseTime) < (long)InpCooldownBars * PeriodSeconds(InpEntryTF))
   {
      reason = "Pausad – kort vila efter senaste affären";
      return false;
   }
   if(CountOurPositions() >= InpMaxOpenPositions)
   {
      reason = "Aktiv – max antal affärer är redan öppna";
      return false;
   }
   if(InpMaxTradesPerDay > 0 && CountTodayEntries() >= InpMaxTradesPerDay)
   {
      reason = "Pausad – max antal affärer för dagen är nått";
      return false;
   }

   if(InpMaxLossesInRow > 0 && CountLossesInRowToday() >= InpMaxLossesInRow)
   {
      reason = "Pausad – " + IntegerToString(InpMaxLossesInRow) + " förluster i rad idag";
      return false;
   }

   reason = "Aktiv – väntar på läge";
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
//| Lotstorlek från risk i pengar och faktiskt SL-avstånd             |
//+------------------------------------------------------------------+
double CalcLots(const ENUM_ORDER_TYPE type, const double entry, const double sl)
{
   // Risk på det lägsta av saldo och kapital (försiktigast)
   double equity    = MathMin(m_account.Balance(), m_account.Equity());
   double riskMoney = equity * g_riskPercent / 100.0;
   double slDist    = MathAbs(entry - sl);
   if(slDist <= 0.0 || riskMoney <= 0.0 || equity <= 0.0)
      return 0.0;

   double lossPerLot = 0.0;
   double profit     = 0.0;
   if(OrderCalcProfit(type, _Symbol, 1.0, entry, sl, profit) && profit < 0.0)
      lossPerLot = -profit;
   else
   {
      double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE_LOSS);
      if(tickValue <= 0.0)
         tickValue = m_symbol.TickValue();
      double tickSize = m_symbol.TickSize();
      if(tickSize <= 0.0)
         tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      if(tickValue <= 0.0 || tickSize <= 0.0)
      {
         Print(EA_NAME, ": saknar tick-värde/tick-storlek – kan inte räkna lot.");
         return 0.0;
      }
      lossPerLot = slDist / tickSize * tickValue;
   }
   if(lossPerLot <= 0.0)
      return 0.0;

   double lots    = (InpUseRiskLots ? riskMoney / lossPerLot : InpFixedLots);
   double minLot  = m_symbol.LotsMin();
   double maxLot  = m_symbol.LotsMax();
   double stepLot = m_symbol.LotsStep();
   if(minLot <= 0.0)
      minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   if(maxLot <= 0.0)
      maxLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(stepLot <= 0.0)
      stepLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(stepLot <= 0.0)
      stepLot = minLot;
   if(stepLot <= 0.0)
      return 0.0;

   lots = MathFloor(lots / stepLot + 1.0e-12) * stepLot;
   if(lots > maxLot)
      lots = maxLot;
   lots = LejonCapLots(lots, minLot, stepLot);   // spärr 0,01/0,02/0,03
   if(lots <= 0.0)
   {
      PrintFormat("%s: hoppar över – lotspärren (max %.2f, tak 0,03) eller minsta lot %.2f", EA_NAME, MathMin(InpMaxLots, LEJON_HARD_MAX_LOTS), minLot);
      return 0.0;
   }

   // Hoppa över om minsta lot skulle ge mer risk än den tillåtna.
   if(lots < minLot - 1.0e-12)
   {
      PrintFormat("%s: hoppar över – minsta lot (%.4f) skulle riskera mer än %.2f %%.",
                  EA_NAME, minLot, g_riskPercent);
      return 0.0;
   }

   double margin = 0.0;
   if(OrderCalcMargin(type, _Symbol, lots, entry, margin))
   {
      if(margin > m_account.FreeMargin())
      {
         Print(EA_NAME, ": för lite fri marginal för ", DoubleToString(lots, VolumeDigits(stepLot)), " lot.");
         return 0.0;
      }
   }

   const double outLots = NormalizeDouble(lots, VolumeDigits(stepLot));
   return (outLots > LEJON_HARD_MAX_LOTS + 1.0e-9 ? 0.0 : outLots);   // sista spärr
}

//+------------------------------------------------------------------+
//| Spara ursprungligt R-avstånd för en affär                         |
//+------------------------------------------------------------------+
int FindRiskIndex(const ulong ticket)
{
   const int n = ArraySize(g_riskTickets);
   for(int i = 0; i < n; i++)
   {
      if(g_riskTickets[i] == ticket)
         return i;
   }
   return -1;
}

void StoreInitialRisk(const ulong ticket, const double riskDist)
{
   if(ticket == 0 || riskDist <= 0.0)
      return;

   int idx = FindRiskIndex(ticket);
   if(idx < 0)
   {
      idx = ArraySize(g_riskTickets);
      if(ArrayResize(g_riskTickets, idx + 1, 8) < 0 || ArrayResize(g_riskValues, idx + 1, 8) < 0)
         return;
      g_riskTickets[idx] = ticket;
      g_riskValues[idx]  = riskDist;
   }

   if((bool)MQLInfoInteger(MQL_TESTER))
      return;
   string key = GvPrefix() + "R_" + IntegerToString((long)ticket);
   if(GlobalVariableCheck(key))
      return;
   GlobalVariableSet(key, riskDist);
}

//+------------------------------------------------------------------+
//| Hämta ursprungligt R-avstånd (global variabel eller nuvarande SL)  |
//+------------------------------------------------------------------+
double GetInitialRisk(const ulong ticket, const double openPrice, const double sl, const ENUM_POSITION_TYPE type)
{
   int idx = FindRiskIndex(ticket);
   if(idx >= 0 && g_riskValues[idx] > 0.0)
      return g_riskValues[idx];

   if(!(bool)MQLInfoInteger(MQL_TESTER))
   {
      string key = GvPrefix() + "R_" + IntegerToString((long)ticket);
      if(GlobalVariableCheck(key))
      {
         double stored = GlobalVariableGet(key);
         if(stored > 0.0)
         {
            StoreInitialRisk(ticket, stored);
            return stored;
         }
      }
   }
   if(sl <= 0.0)
      return 0.0;
   if(type == POSITION_TYPE_BUY && sl < openPrice)
      return (openPrice - sl);
   if(type == POSITION_TYPE_SELL && sl > openPrice)
      return (sl - openPrice);
   return 0.0;
}

//+------------------------------------------------------------------+
//| Ta bort sparat R när affären är stängd                            |
//+------------------------------------------------------------------+
void ForgetInitialRisk(const ulong ticket)
{
   int idx = FindRiskIndex(ticket);
   if(idx >= 0)
   {
      const int last = ArraySize(g_riskTickets) - 1;
      if(idx != last && last >= 0)
      {
         g_riskTickets[idx] = g_riskTickets[last];
         g_riskValues[idx]  = g_riskValues[last];
      }
      if(last >= 0)
      {
         ArrayResize(g_riskTickets, last);
         ArrayResize(g_riskValues, last);
      }
   }

   if((bool)MQLInfoInteger(MQL_TESTER))
      return;
   string key = GvPrefix() + "R_" + IntegerToString((long)ticket);
   if(GlobalVariableCheck(key))
      GlobalVariableDel(key);
}

//+------------------------------------------------------------------+
//| Hämta ATR på senast stängda ingångsljus                           |
//+------------------------------------------------------------------+
bool ReadClosedAtr(double &atr)
{
   atr = 0.0;
   if(BarsCalculated(g_hAtr) < InpAtrPeriod + 3)
      return false;
   double buf[];
   ArraySetAsSeries(buf, true);
   if(CopyBuffer(g_hAtr, 0, 0, 3, buf) < 3)
      return false;
   atr = buf[1];
   return (atr > 0.0);
}

//+------------------------------------------------------------------+
//| Break-even och ATR-trailingstopp (en modifiering per affär)       |
//+------------------------------------------------------------------+
void ManageOpenPositions()
{
   if(!m_symbol.RefreshRates())
      return;

   double atr = 0.0;
   const bool haveAtr = ReadClosedAtr(atr);
   const double point   = m_symbol.Point();
   const double minDist = MinStopDistance();
   const int    digits  = (int)m_symbol.Digits();

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!m_position.SelectByIndex(i))
         continue;
      if(m_position.Symbol() != _Symbol || m_position.Magic() != InpMagicNumber)
         continue;

      const ulong ticket     = m_position.Ticket();
      const ENUM_POSITION_TYPE ptype = m_position.PositionType();
      const double openPrice = m_position.PriceOpen();
      const double sl        = m_position.StopLoss();
      const double tp        = m_position.TakeProfit();
      const double current   = m_position.PriceCurrent();
      if(ticket == 0 || openPrice <= 0.0 || current <= 0.0)
         continue;

      // Spara ursprungligt R på riktiga positionstickets (inte bara ordertickets)
      if(sl > 0.0)
      {
         if(ptype == POSITION_TYPE_BUY && sl < openPrice)
            StoreInitialRisk(ticket, openPrice - sl);
         else if(ptype == POSITION_TYPE_SELL && sl > openPrice)
            StoreInitialRisk(ticket, sl - openPrice);
      }

      // Frysnivå: rör inte SL/TP om de ligger för nära aktuellt pris
      if(LevelIsFrozen(sl, current) || LevelIsFrozen(tp, current))
         continue;

      const double initialR = GetInitialRisk(ticket, openPrice, sl, ptype);
      double desiredSl = sl;
      bool   movedBE   = false;
      bool   movedTrail = false;

      if(ptype == POSITION_TYPE_BUY)
      {
         const double profitDist = current - openPrice;

         if(InpUseBreakEven && initialR > 0.0 && profitDist >= InpBreakEvenR * initialR)
         {
            double beSl = m_symbol.NormalizePrice(openPrice + (double)IntMax(0, InpBreakEvenBufferPts) * point);
            if(beSl > desiredSl + point * 0.5 && (current - beSl) >= minDist)
            {
               desiredSl = beSl;
               movedBE   = (sl < openPrice || sl <= 0.0 || sl + point * 0.5 < beSl);
            }
         }

         if(InpUseTrailing && haveAtr && initialR > 0.0 && profitDist >= InpTrailStartR * initialR)
         {
            double trailSl = m_symbol.NormalizePrice(current - InpTrailAtrMult * atr);
            if((current - trailSl) < minDist)
               trailSl = m_symbol.NormalizePrice(current - minDist);
            if(trailSl > desiredSl + point * 0.5 && trailSl > openPrice && (current - trailSl) >= minDist)
            {
               desiredSl  = trailSl;
               movedTrail = true;
               movedBE    = false;
            }
         }
      }
      else if(ptype == POSITION_TYPE_SELL)
      {
         const double profitDist = openPrice - current;

         if(InpUseBreakEven && initialR > 0.0 && profitDist >= InpBreakEvenR * initialR)
         {
            double beSl = m_symbol.NormalizePrice(openPrice - (double)IntMax(0, InpBreakEvenBufferPts) * point);
            if((desiredSl <= 0.0 || beSl < desiredSl - point * 0.5) && (beSl - current) >= minDist)
            {
               desiredSl = beSl;
               movedBE   = (sl > openPrice || sl <= 0.0 || sl - point * 0.5 > beSl);
            }
         }

         if(InpUseTrailing && haveAtr && initialR > 0.0 && profitDist >= InpTrailStartR * initialR)
         {
            double trailSl = m_symbol.NormalizePrice(current + InpTrailAtrMult * atr);
            if((trailSl - current) < minDist)
               trailSl = m_symbol.NormalizePrice(current + minDist);
            if((desiredSl <= 0.0 || trailSl < desiredSl - point * 0.5) && trailSl < openPrice && (trailSl - current) >= minDist)
            {
               desiredSl  = trailSl;
               movedTrail = true;
               movedBE    = false;
            }
         }
      }

      desiredSl = m_symbol.NormalizePrice(desiredSl);
      if(desiredSl <= 0.0)
         continue;
      if(MathAbs(desiredSl - sl) < point * 0.5)
         continue;

      if(m_trade.PositionModify(ticket, desiredSl, tp))
      {
         if(movedBE)
         {
            PrintFormat("%s: break-even på ticket %I64u, ny SL %s", EA_NAME, ticket, DoubleToString(desiredSl, digits));
            Notify("Break-even: stoppet flyttat till ingång på " + _Symbol);
         }
         else if(movedTrail)
         {
            PrintFormat("%s: trailingstopp på ticket %I64u, ny SL %s", EA_NAME, ticket, DoubleToString(desiredSl, digits));
         }
      }
      else
      {
         PrintFormat("%s: kunde inte ändra SL på ticket %I64u. Kod %u (%s)",
                     EA_NAME, ticket, m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
      }
   }
}

//+------------------------------------------------------------------+
//| Läs indikatorvärden från senast stängda ljus                      |
//+------------------------------------------------------------------+
bool ReadSignals(int &trendDir, bool &entryLongAlign, bool &entryShortAlign,
                 bool &rsiLongOk, bool &rsiShortOk, double &atr, string &why)
{
   trendDir        = 0;
   entryLongAlign  = false;
   entryShortAlign = false;
   rsiLongOk       = false;
   rsiShortOk      = false;
   atr             = 0.0;
   why             = "";

   const int rsiNeed = InpRsiLookback + 2;
   const int needEntry = IntMax(InpEntrySlowPeriod + 5, rsiNeed);
   const int needTrend = InpTrendSlowPeriod + 5;

   if(Bars(_Symbol, InpTrendTF) < needTrend || Bars(_Symbol, InpEntryTF) < needEntry)
   {
      why = "Väntar på tillräckligt med historik";
      return false;
   }
   if(BarsCalculated(g_hTrendFast) < needTrend || BarsCalculated(g_hTrendSlow) < needTrend ||
      BarsCalculated(g_hEntryFast) < needEntry || BarsCalculated(g_hEntrySlow) < needEntry ||
      BarsCalculated(g_hRsi) < rsiNeed || BarsCalculated(g_hAtr) < InpAtrPeriod + 3)
   {
      why = "Väntar på att indikatorerna ska räknas klart";
      return false;
   }

   double trendFast[], trendSlow[], entryFast[], entrySlow[], rsi[], atrBuf[];
   ArraySetAsSeries(trendFast, true);
   ArraySetAsSeries(trendSlow, true);
   ArraySetAsSeries(entryFast, true);
   ArraySetAsSeries(entrySlow, true);
   ArraySetAsSeries(rsi, true);
   ArraySetAsSeries(atrBuf, true);

   if(CopyBuffer(g_hTrendFast, 0, 0, 3, trendFast) < 3 ||
      CopyBuffer(g_hTrendSlow, 0, 0, 3, trendSlow) < 3)
   {
      why = "Kunde inte läsa trend-EMA";
      return false;
   }
   if(CopyBuffer(g_hEntryFast, 0, 0, 3, entryFast) < 3 ||
      CopyBuffer(g_hEntrySlow, 0, 0, 3, entrySlow) < 3)
   {
      why = "Kunde inte läsa ingångs-EMA";
      return false;
   }
   if(CopyBuffer(g_hRsi, 0, 0, rsiNeed, rsi) < rsiNeed)
   {
      why = "Kunde inte läsa RSI";
      return false;
   }
   if(CopyBuffer(g_hAtr, 0, 0, 3, atrBuf) < 3)
   {
      why = "Kunde inte läsa ATR";
      return false;
   }

   // Index 1 = senast helt stängda ljus
   if(trendFast[1] > trendSlow[1])
      trendDir = 1;
   else if(trendFast[1] < trendSlow[1])
      trendDir = -1;

   // Noggrannare trend: snabba EMA ska luta åt samma håll ...
   if(InpRequireTrendSlope)
   {
      if(trendDir > 0 && !(trendFast[1] > trendFast[2]))
         trendDir = 0;
      if(trendDir < 0 && !(trendFast[1] < trendFast[2]))
         trendDir = 0;
   }

   entryLongAlign  = (entryFast[1] > entrySlow[1]);
   entryShortAlign = (entryFast[1] < entrySlow[1]);

   bool dippedLong  = false;
   bool dippedShort = false;
   for(int i = 2; i <= InpRsiLookback + 1; i++)
   {
      if(rsi[i] < InpRsiLongLevel)
         dippedLong = true;
      if(rsi[i] > InpRsiShortLevel)
         dippedShort = true;
   }
   rsiLongOk  = (dippedLong  && rsi[1] >= InpRsiLongLevel);
   rsiShortOk = (dippedShort && rsi[1] <= InpRsiShortLevel);

   atr = atrBuf[1];
   if(atr <= 0.0)
   {
      why = "ATR saknas";
      return false;
   }

   const double close1 = iClose(_Symbol, InpEntryTF, 1);
   if(close1 <= 0.0)
   {
      why = "Kunde inte läsa stängningspris";
      return false;
   }

   // ... och priset ska ligga på rätt sida om den långsamma trend-EMA:n
   if(InpRequirePriceSide)
   {
      if(trendDir > 0 && close1 <= trendSlow[1])
         trendDir = 0;
      if(trendDir < 0 && close1 >= trendSlow[1])
         trendDir = 0;
   }

   // För vild marknad? Jämför ATR med sitt eget snitt
   if(InpMaxAtrRatio > 0.0 && BarsCalculated(g_hAtr) >= InpAtrAvgPeriod + 3)
   {
      double atrHist[];
      ArraySetAsSeries(atrHist, true);
      const int need = InpAtrAvgPeriod + 2;
      if(CopyBuffer(g_hAtr, 0, 0, need, atrHist) == need)
      {
         double sum = 0.0;
         for(int j = 2; j < need; j++)
            sum += atrHist[j];
         const double avgAtr = sum / (double)(need - 2);
         if(avgAtr > 0.0 && atr > InpMaxAtrRatio * avgAtr)
         {
            why = "För vild marknad (ATR " + SvNum(atr / avgAtr, 1) + " × snittet)";
            return false;
         }
      }
   }

   if(InpMinAtrPricePct > 0.0)
   {
      double atrPct = atr / close1 * 100.0;
      if(atrPct < InpMinAtrPricePct)
      {
         why = "För låg volatilitet (ATR " + SvNum(atrPct, 3) + " % av priset)";
         return false;
      }
   }
   if(InpMinAtrPoints > 0)
   {
      double point = m_symbol.Point();
      if(point > 0.0 && (atr / point) < (double)InpMinAtrPoints)
      {
         why = "För låg volatilitet (ATR under minsta punkter)";
         return false;
      }
   }

   return true;
}

//+------------------------------------------------------------------+
//| Bygg SL och TP från ATR, justerat till mäklarens minimiavstånd    |
//+------------------------------------------------------------------+
bool BuildStops(const ENUM_ORDER_TYPE type, const double atr, double &entry, double &sl, double &tp)
{
   if(!m_symbol.RefreshRates())
      return false;

   const double minDist = MinStopDistance();
   double slDist = InpSlAtrMult * atr;
   double tpDist = InpTpAtrMult * atr;
   if(slDist < minDist)
      slDist = minDist;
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
   string why = "";
   int    trendDir = 0;
   bool   entryLongAlign = false, entryShortAlign = false;
   bool   rsiLongOk = false, rsiShortOk = false;
   double atr = 0.0;

   if(!ReadSignals(trendDir, entryLongAlign, entryShortAlign, rsiLongOk, rsiShortOk, atr, why))
   {
      if(StringLen(why) > 0)
         g_statusReason = why;
      return;
   }

   string gate = "";
   if(!CanOpenNewTrade(gate))
   {
      g_statusReason = gate;
      return;
   }

   bool longSignal  = InpAllowLongs  && trendDir > 0 && entryLongAlign  && rsiLongOk;
   bool shortSignal = InpAllowShorts && trendDir < 0 && entryShortAlign && rsiShortOk;
   if(longSignal && g_ai.BlocksLong())
   {
      longSignal = false;
      g_statusReason = "Aktiv – köpsignal blockerad av AI-analytiker (baisse)";
      PrintFormat("%s: köp hoppades över – AI-analytikern är baisse.", EA_NAME);
      return;
   }
   if(shortSignal && g_ai.BlocksShort())
   {
      shortSignal = false;
      g_statusReason = "Aktiv – säljsignal blockerad av AI-analytiker (hausse)";
      PrintFormat("%s: sälj hoppades över – AI-analytikern är hausse.", EA_NAME);
      return;
   }

   long tradeMode = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   bool canLong   = (tradeMode == SYMBOL_TRADE_MODE_FULL || tradeMode == SYMBOL_TRADE_MODE_LONGONLY);
   bool canShort  = (tradeMode == SYMBOL_TRADE_MODE_FULL || tradeMode == SYMBOL_TRADE_MODE_SHORTONLY);

   if(longSignal && canLong)
   {
      double entry = 0.0, sl = 0.0, tp = 0.0;
      if(!BuildStops(ORDER_TYPE_BUY, atr, entry, sl, tp))
      {
         Print(EA_NAME, ": kunde inte sätta giltig SL/TP för köp (stops level).");
         return;
      }
      double lots = CalcLots(ORDER_TYPE_BUY, entry, sl);
      if(lots <= 0.0)
         return;

      if(m_trade.Buy(lots, _Symbol, 0.0, sl, tp, EA_NAME + " BUY"))
      {
         const ulong deal   = m_trade.ResultDeal();
         const ulong ticket = m_trade.ResultOrder();
         const double fill  = m_trade.ResultPrice() > 0.0 ? m_trade.ResultPrice() : entry;
         StoreInitialRisk(ticket, MathAbs(fill - sl));
         PrintFormat("%s: KÖP %.4f lot @ %s  SL %s  TP %s",
                     EA_NAME, lots,
                     DoubleToString(fill, (int)m_symbol.Digits()),
                     DoubleToString(sl,   (int)m_symbol.Digits()),
                     DoubleToString(tp,   (int)m_symbol.Digits()));
         Notify("Ny KÖP " + SvNum(lots, 2) + " lot @ " + SvNum(fill, (int)m_symbol.Digits()));
         // ResultDeal/ticket can both be useful; keep deal referenced for audit
         if(deal == 0 && ticket == 0)
            Print(EA_NAME, ": order skickad, väntar på bekräftelse.");
      }
      else
      {
         PrintFormat("%s: köp misslyckades. Kod %u (%s)",
                     EA_NAME, m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
      }
      return;
   }

   if(shortSignal && canShort)
   {
      double entry = 0.0, sl = 0.0, tp = 0.0;
      if(!BuildStops(ORDER_TYPE_SELL, atr, entry, sl, tp))
      {
         Print(EA_NAME, ": kunde inte sätta giltig SL/TP för sälj (stops level).");
         return;
      }
      double lots = CalcLots(ORDER_TYPE_SELL, entry, sl);
      if(lots <= 0.0)
         return;

      if(m_trade.Sell(lots, _Symbol, 0.0, sl, tp, EA_NAME + " SELL"))
      {
         const ulong deal   = m_trade.ResultDeal();
         const ulong ticket = m_trade.ResultOrder();
         const double fill  = m_trade.ResultPrice() > 0.0 ? m_trade.ResultPrice() : entry;
         StoreInitialRisk(ticket, MathAbs(sl - fill));
         PrintFormat("%s: SÄLJ %.4f lot @ %s  SL %s  TP %s",
                     EA_NAME, lots,
                     DoubleToString(fill, (int)m_symbol.Digits()),
                     DoubleToString(sl,   (int)m_symbol.Digits()),
                     DoubleToString(tp,   (int)m_symbol.Digits()));
         Notify("Ny SÄLJ " + SvNum(lots, 2) + " lot @ " + SvNum(fill, (int)m_symbol.Digits()));
         if(deal == 0 && ticket == 0)
            Print(EA_NAME, ": order skickad, väntar på bekräftelse.");
      }
      else
      {
         PrintFormat("%s: sälj misslyckades. Kod %u (%s)",
                     EA_NAME, m_trade.ResultRetcode(), m_trade.ResultRetcodeDescription());
      }
      return;
   }

   if(trendDir > 0)
      g_statusReason = "Aktiv – trend uppåt, väntar på återhämtning";
   else if(trendDir < 0)
      g_statusReason = "Aktiv – trend nedåt, väntar på återhämtning";
   else
      g_statusReason = "Aktiv – ingen tydlig trend just nu";
}

//+------------------------------------------------------------------+
//| Text för trend på grafen                                          |
//+------------------------------------------------------------------+
string TrendText(const int trendDir)
{
   if(trendDir > 0)
      return "Uppåt";
   if(trendDir < 0)
      return "Nedåt";
   return "Sidledes / oklar";
}

//+------------------------------------------------------------------+
//| Uppdatera statusrutan på grafen (svenska)                         |
//+------------------------------------------------------------------+
void UpdateChartComment()
{
   // Rita om högst en gång per sekund (sparar kraft på VPS)
   const ulong nowMs = GetTickCount64();
   if(g_lastCommentMs > 0 && nowMs - g_lastCommentMs < 1000)
      return;
   g_lastCommentMs = nowMs;

   int    trendDir = 0;
   bool   entryLongAlign = false, entryShortAlign = false;
   bool   rsiLongOk = false, rsiShortOk = false;
   double atr = 0.0;
   string why = "";
   bool   haveSignals = ReadSignals(trendDir, entryLongAlign, entryShortAlign, rsiLongOk, rsiShortOk, atr, why);

   string gate = "";
   CanOpenNewTrade(gate);

   string status = g_statusReason;
   if(StringLen(status) == 0)
      status = (StringLen(gate) > 0 ? gate : (haveSignals ? "Aktiv" : why));
   // Om handelsgrinden blockerar, visa den i första hand
   if(StringFind(gate, "Pausad") == 0)
      status = gate;
   else if(g_demoBlocked)
      status = "Pausad – bara demokonto är tillåtet";
   else if(haveSignals && StringFind(status, "Aktiv") == 0)
   {
      if(trendDir > 0 && !entryLongAlign)
         status = "Aktiv – trend uppåt, M15 inte i linje än";
      else if(trendDir < 0 && !entryShortAlign)
         status = "Aktiv – trend nedåt, M15 inte i linje än";
      else if(trendDir > 0 && entryLongAlign && !rsiLongOk)
         status = "Aktiv – väntar på RSI-återhämtning (köp)";
      else if(trendDir < 0 && entryShortAlign && !rsiShortOk)
         status = "Aktiv – väntar på RSI-återhämtning (sälj)";
      else if(atr > 0.0 && StringLen(g_statusReason) == 0)
         status = gate;
   }

   string pushState = "Av";
   if(InpSendPush)
   {
      if((bool)MQLInfoInteger(MQL_TESTER))
         pushState = "Av (test)";
      else if(!TerminalInfoInteger(TERMINAL_NOTIFICATIONS_ENABLED))
         pushState = "Ej kopplad (lägg in MetaQuotes ID)";
      else
         pushState = "På";
   }

   double pnl    = DailyPnlMoney();
   double pnlPct = DailyPnlPercent();
   string pnlTxt = (pnl >= 0.0 ? "+" : "") + SvNum(pnl, 2) + " " + m_account.Currency()
                   + " (" + (pnlPct >= 0.0 ? "+" : "") + SvNum(pnlPct, 2) + " %)";

   int openPos = CountOurPositions();
   int spread  = SpreadPoints();

   string text =
      "────── " + EA_NAME + " ──────\n"
      + "Symbol: " + _Symbol + " (" + (g_isCrypto ? "krypto, " + (InpCryptoAlwaysOn ? "dygnet runt" : "tidsfilter") : "guld/övrigt") + ")\n"
      + "Trend (" + EnumToString(InpTrendTF) + "): " + (haveSignals ? TrendText(trendDir) : "väntar på data") + "\n"
      + "Spread: " + IntegerToString(spread) + " punkter"
      + (InpMaxSpreadPoints > 0 ? " (max " + IntegerToString(InpMaxSpreadPoints) + ")" : "") + "\n"
      + "Dagens resultat: " + pnlTxt + "\n"
      + "Risk per affär: " + SvNum(g_riskPercent, 2) + " %\n"
      + "Status: " + status + "\n"
      + "Nyhetsfilter: " + g_newsText + "\n"
      + g_ai.PanelText() + "\n"
      + "Öppna affärer: " + IntegerToString(openPos) + " / " + IntegerToString(InpMaxOpenPositions) + "\n"
      + "Push till iPhone: " + pushState + "\n"
      + "Servertid: " + TimeToString(TimeCurrent(), TIME_DATE | TIME_MINUTES) + "\n"
      + "Ingen vinstgaranti. Testa på demokonto först.";

   Comment(text);
}

//+------------------------------------------------------------------+
//| Tick: hantera öppna affärer alltid, nya affärer bara på nytt ljus |
//+------------------------------------------------------------------+
void OnTick()
{
   UpdateDayState();
   DailyLossLimitReached();

   g_ai.Poll();   // hämtar bara om det är dags (säkerhetsnät om timern uteblir)

   if(!m_symbol.RefreshRates())
   {
      g_statusReason = "Väntar på kursdata";
      UpdateChartComment();
      return;
   }

   ManageOpenPositions();

   const datetime barTime = iTime(_Symbol, InpEntryTF, 0);
   if(barTime == 0)
   {
      g_statusReason = "Väntar på ljusdata";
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
         TryEnter();
      }
      else
      {
         string gate = "";
         CanOpenNewTrade(gate);
         g_statusReason = gate;
      }
   }
   else if(barTime != g_lastBarTime)
   {
      g_lastBarTime = barTime;
      TryEnter();
   }

   UpdateChartComment();
}

//+------------------------------------------------------------------+
//| Timer: hämta AI-signalen (var InpAnalystPollMin:e minut)          |
//+------------------------------------------------------------------+
void OnTimer()
{
   g_ai.Poll();
}

//+------------------------------------------------------------------+
//| Notis när en av robotens affärer stängs                           |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD)
      return;
   if(trans.deal == 0)
      return;
   if(trans.symbol != _Symbol && StringLen(trans.symbol) > 0)
      return;
   if(!HistoryDealSelect(trans.deal))
      return;
   if(HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != InpMagicNumber)
      return;
   if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != _Symbol)
      return;

   const long entry = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_OUT_BY && entry != DEAL_ENTRY_INOUT)
      return;

   const double profit = HistoryDealGetDouble(trans.deal, DEAL_PROFIT)
                       + HistoryDealGetDouble(trans.deal, DEAL_SWAP)
                       + HistoryDealGetDouble(trans.deal, DEAL_COMMISSION)
                       + HistoryDealGetDouble(trans.deal, DEAL_FEE);

   const long posId = HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID);
   ForgetInitialRisk((ulong)posId);
   ForgetInitialRisk(trans.deal);
   g_lastCloseTime = TimeCurrent();

   string sign = (profit >= 0.0 ? "+" : "");
   Notify("Affär stängd " + sign + SvNum(profit, 2) + " " + m_account.Currency());
   PrintFormat("%s: affär stängd, resultat %s %.2f %s (deal %I64u, request magic %I64u, retcode %u)",
               EA_NAME, sign, profit, m_account.Currency(), trans.deal,
               request.magic, result.retcode);
}

//+------------------------------------------------------------------+

//+------------------------------------------------------------------+
//|                                                LejonJamfor.mq5   |
//|  Jämför LejonTrader (magiskt nummer 2601xx) mot LejonScalper     |
//|  (2701xx) på stängda affärer under en vald period.               |
//|                                                                  |
//|  Visar per robot: antal affärer, vinst-%, nettoresultat          |
//|  (inkl. kommission och swap), profit factor, snitt per affär och |
//|  största nedgång (ungefärlig, på stängda affärer).                |
//|  Resultatet syns på grafen, i fliken Experter och i en textfil   |
//|  (MQL5/Files/LejonJamfor.txt).                                   |
//|                                                                  |
//|  Så kör du: dra skriptet från Navigator > Skript till valfri     |
//|  graf, välj datum och tryck OK. Skriptet handlar aldrig.         |
//+------------------------------------------------------------------+
#property copyright   "Lejon / Hevar (Hevjaza)"
#property link        "https://github.com/Hevjaza/lejon-mt5"
#property version     "1.00"
#property description "Jämför LejonTrader mot LejonScalper. Läser bara historiken, handlar aldrig."
#property script_show_inputs

input datetime InpFrom             = D'2026.12.01 00:00'; // Från datum
input datetime InpTo               = D'2027.12.31 23:59'; // Till datum (framtida datum = till nu)
input long     InpTraderMagicFrom  = 260100;              // LejonTrader: magiskt nummer från
input long     InpTraderMagicTo    = 260199;              // LejonTrader: magiskt nummer till
input long     InpScalperMagicFrom = 270100;              // LejonScalper: magiskt nummer från
input long     InpScalperMagicTo   = 270199;              // LejonScalper: magiskt nummer till
input bool     InpPerSymbol        = true;                // Visa även resultat per symbol
input bool     InpSaveFile         = true;                // Spara även som textfil (MQL5/Files)

//--- en rad = en robot (totalt) eller robot + symbol
string g_key[];
int    g_trades[];
int    g_wins[];
int    g_losses[];
double g_net[];
double g_grossWin[];
double g_grossLoss[];
double g_comm[];
double g_swap[];
double g_cum[];
double g_peak[];
double g_maxDd[];
double g_volume[];

//--- positioner (för att räkna vinst/förlust per affär)
long   g_posId[];
double g_posNet[];
int    g_posRow[];
int    g_posRowSym[];

string SvNum(const double value, const int digits)
{
   string s = DoubleToString(value, digits);
   StringReplace(s, ".", ",");
   return s;
}

int RowIndex(const string key)
{
   const int n = ArraySize(g_key);
   for(int i = 0; i < n; i++)
      if(g_key[i] == key)
         return i;
   const int idx = n;
   ArrayResize(g_key, n + 1);
   ArrayResize(g_trades, n + 1);
   ArrayResize(g_wins, n + 1);
   ArrayResize(g_losses, n + 1);
   ArrayResize(g_net, n + 1);
   ArrayResize(g_grossWin, n + 1);
   ArrayResize(g_grossLoss, n + 1);
   ArrayResize(g_comm, n + 1);
   ArrayResize(g_swap, n + 1);
   ArrayResize(g_cum, n + 1);
   ArrayResize(g_peak, n + 1);
   ArrayResize(g_maxDd, n + 1);
   ArrayResize(g_volume, n + 1);
   g_key[idx]       = key;
   g_trades[idx]    = 0;
   g_wins[idx]      = 0;
   g_losses[idx]    = 0;
   g_net[idx]       = 0.0;
   g_grossWin[idx]  = 0.0;
   g_grossLoss[idx] = 0.0;
   g_comm[idx]      = 0.0;
   g_swap[idx]      = 0.0;
   g_cum[idx]       = 0.0;
   g_peak[idx]      = 0.0;
   g_maxDd[idx]     = 0.0;
   g_volume[idx]    = 0.0;
   return idx;
}

void AddMoney(const int row, const double net, const double comm, const double swap)
{
   g_net[row]  += net;
   g_comm[row] += comm;
   g_swap[row] += swap;
   g_cum[row]  += net;
   if(g_cum[row] > g_peak[row])
      g_peak[row] = g_cum[row];
   const double dd = g_peak[row] - g_cum[row];
   if(dd > g_maxDd[row])
      g_maxDd[row] = dd;
}

void AddClosed(const int row, const double posNet)
{
   g_trades[row]++;
   if(posNet >= 0.0)
   {
      g_wins[row]++;
      g_grossWin[row] += posNet;
   }
   else
   {
      g_losses[row]++;
      g_grossLoss[row] += -posNet;
   }
}

int PosIndex(const long posId, const int row, const int rowSym)
{
   const int n = ArraySize(g_posId);
   for(int i = n - 1; i >= 0; i--)
      if(g_posId[i] == posId)
         return i;
   ArrayResize(g_posId, n + 1, 256);
   ArrayResize(g_posNet, n + 1, 256);
   ArrayResize(g_posRow, n + 1, 256);
   ArrayResize(g_posRowSym, n + 1, 256);
   g_posId[n]     = posId;
   g_posNet[n]    = 0.0;
   g_posRow[n]    = row;
   g_posRowSym[n] = rowSym;
   return n;
}

string RowText(const int i, const string cur)
{
   const double winPct = (g_trades[i] > 0 ? 100.0 * g_wins[i] / g_trades[i] : 0.0);
   const double avg    = (g_trades[i] > 0 ? g_net[i] / g_trades[i] : 0.0);
   string pf = "–";
   if(g_grossLoss[i] > 0.0)
      pf = SvNum(g_grossWin[i] / g_grossLoss[i], 2);
   else if(g_grossWin[i] > 0.0)
      pf = "∞";
   return StringFormat("%s: %d affärer | vinst %s %% (%d/%d) | netto %s%s %s | snitt %s | PF %s | största nedgång -%s %s | kommission %s | swap %s",
                       g_key[i], g_trades[i], SvNum(winPct, 1), g_wins[i], g_losses[i],
                       (g_net[i] >= 0.0 ? "+" : ""), SvNum(g_net[i], 2), cur,
                       SvNum(avg, 2), pf, SvNum(g_maxDd[i], 2), cur,
                       SvNum(g_comm[i], 2), SvNum(g_swap[i], 2));
}

void OnStart()
{
   datetime to = InpTo;
   if(to > TimeCurrent() + 86400)
      to = TimeCurrent() + 86400;
   if(to <= InpFrom)
   {
      Alert("LejonJamfor: 'Till datum' måste vara efter 'Från datum'.");
      return;
   }
   if(!HistorySelect(InpFrom, to))
   {
      Alert("LejonJamfor: kunde inte läsa historiken.");
      return;
   }

   const string nameT = "LejonTrader";
   const string nameS = "LejonScalper";
   const int rowT = RowIndex(nameT);
   const int rowS = RowIndex(nameS);

   const int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
   {
      const ulong tk = HistoryDealGetTicket(i);
      if(tk == 0)
         continue;
      const long magic = HistoryDealGetInteger(tk, DEAL_MAGIC);
      int row = -1;
      string name = "";
      if(magic >= InpTraderMagicFrom && magic <= InpTraderMagicTo)
      {
         row = rowT;
         name = nameT;
      }
      else if(magic >= InpScalperMagicFrom && magic <= InpScalperMagicTo)
      {
         row = rowS;
         name = nameS;
      }
      else
         continue;

      const string sym = HistoryDealGetString(tk, DEAL_SYMBOL);
      const int rowSym = (InpPerSymbol ? RowIndex("  " + name + " " + sym) : -1);

      const double comm = HistoryDealGetDouble(tk, DEAL_COMMISSION) + HistoryDealGetDouble(tk, DEAL_FEE);
      const double swap = HistoryDealGetDouble(tk, DEAL_SWAP);
      const double net  = HistoryDealGetDouble(tk, DEAL_PROFIT) + comm + swap;

      AddMoney(row, net, comm, swap);
      if(rowSym >= 0)
         AddMoney(rowSym, net, comm, swap);

      const long posId = HistoryDealGetInteger(tk, DEAL_POSITION_ID);
      const int p = PosIndex(posId, row, rowSym);
      g_posNet[p] += net;

      const long entry = HistoryDealGetInteger(tk, DEAL_ENTRY);
      if(entry == DEAL_ENTRY_IN)
      {
         const double vol = HistoryDealGetDouble(tk, DEAL_VOLUME);
         g_volume[row] += vol;
         if(rowSym >= 0)
            g_volume[rowSym] += vol;
      }
      else if(entry == DEAL_ENTRY_OUT || entry == DEAL_ENTRY_OUT_BY || entry == DEAL_ENTRY_INOUT)
      {
         AddClosed(row, g_posNet[p]);
         if(rowSym >= 0)
            AddClosed(rowSym, g_posNet[p]);
      }
   }

   const string cur = AccountInfoString(ACCOUNT_CURRENCY);
   double days = (double)(to - InpFrom) / 86400.0;
   if(days < 1.0)
      days = 1.0;

   string lines[];
   int nl = 0;
   ArrayResize(lines, 0, 64);

   string head = "══════ Lejon jämförelse ══════  " + TimeToString(InpFrom, TIME_DATE) + " – " + TimeToString(to, TIME_DATE)
                 + " (" + SvNum(days, 0) + " dagar), konto " + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN))
                 + (AccountInfoInteger(ACCOUNT_TRADE_MODE) == ACCOUNT_TRADE_MODE_DEMO ? " (demo)" : " (RIKTIGT)");
   nl++; ArrayResize(lines, nl); lines[nl - 1] = head;

   // Totaler först, sedan per symbol
   nl++; ArrayResize(lines, nl); lines[nl - 1] = RowText(rowT, cur) + " | " + SvNum(g_trades[rowT] / days, 1) + " affärer/dag";
   nl++; ArrayResize(lines, nl); lines[nl - 1] = RowText(rowS, cur) + " | " + SvNum(g_trades[rowS] / days, 1) + " affärer/dag";

   // Enkel bedömning: nettoresultat delat med största nedgång (högre = jämnare)
   const double scoreT = (g_maxDd[rowT] > 0.0 ? g_net[rowT] / g_maxDd[rowT] : g_net[rowT]);
   const double scoreS = (g_maxDd[rowS] > 0.0 ? g_net[rowS] / g_maxDd[rowS] : g_net[rowS]);
   string verdict = "Bedömning: för lite data ännu (minst 30 affärer per robot behövs).";
   if(g_trades[rowT] >= 30 && g_trades[rowS] >= 30)
   {
      const string bestNet = (g_net[rowT] >= g_net[rowS] ? nameT : nameS);
      const string bestRisk = (scoreT >= scoreS ? nameT : nameS);
      verdict = "Bedömning: mest netto = " + bestNet + ", bäst netto/nedgång = " + bestRisk
                + " (" + nameT + " " + SvNum(scoreT, 2) + " mot " + nameS + " " + SvNum(scoreS, 2) + ")";
   }
   nl++; ArrayResize(lines, nl); lines[nl - 1] = verdict;

   const int totalLines = nl;   // allt hittills = sammanfattning
   if(InpPerSymbol)
   {
      nl++; ArrayResize(lines, nl); lines[nl - 1] = "Per symbol:";
      const int rows = ArraySize(g_key);
      for(int r = 0; r < rows; r++)
      {
         if(r == rowT || r == rowS)
            continue;
         nl++; ArrayResize(lines, nl); lines[nl - 1] = RowText(r, cur);
      }
   }
   nl++; ArrayResize(lines, nl);
   lines[nl - 1] = "Obs: nedgång räknas på stängda affärer (ungefärlig). Olika risk per affär påverkar jämförelsen. Ingen vinstgaranti.";

   // Skriv ut
   string text = "";
   for(int k = 0; k < nl; k++)
   {
      Print(lines[k]);
      text += lines[k] + "\n";
   }
   // Comment klarar inte hur lång text som helst – visa bara sammanfattningen om det blir för långt
   if(StringLen(text) > 1900)
   {
      text = "";
      for(int k = 0; k < totalLines; k++)
         text += lines[k] + "\n";
      text += "(Per symbol: se fliken Experter eller MQL5/Files/LejonJamfor.txt)\n";
   }
   Comment(text);

   if(InpSaveFile)
   {
      const int h = FileOpen("LejonJamfor.txt", FILE_WRITE | FILE_TXT | FILE_UNICODE);
      if(h != INVALID_HANDLE)
      {
         for(int k = 0; k < nl; k++)
            FileWrite(h, lines[k]);
         FileClose(h);
         Print("LejonJamfor: sparat i MQL5/Files/LejonJamfor.txt");
      }
      else
         Print("LejonJamfor: kunde inte spara filen, fel ", GetLastError());
   }
}
//+------------------------------------------------------------------+

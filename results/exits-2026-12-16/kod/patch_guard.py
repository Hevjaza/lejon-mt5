import re,sys
F="/workspace/lejon-mt5/MQL5/Experts/LejonTrader/LejonMultiEA.mq5"
s=open(F,encoding="utf-8").read()
def rep(old,new,count=1):
    global s
    assert s.count(old)>=1, old[:60]
    s=s.replace(old,new,count)
rep('#property version     "1.00"','#property version     "1.01"')
rep('LejonMulti 1.00: en robot','LejonMulti 1.01: en robot')
rep('input bool   InpAllowShorts        = true;   // Tillåt sälj\n',
 'input bool   InpAllowShorts        = true;   // Tillåt sälj\n'
 'input bool   InpSingleInstance     = true;   // Dubbelskydd: bara EN Lejon Multi per magiskt nummer i terminalen (fler grafer stängs av)\n'
 'input bool   InpBlockOtherLejon    = true;   // Dubbelskydd: ingen ny affär om en annan Lejon-robot redan har en affär på symbolen\n'
 'input int    InpMinSecBetweenOpens = 60;     // Dubbelskydd: minst så många sekunder mellan två öppningar på samma symbol (alla Lejon-robotar)\n')
# helpers before CountOurPositions
rep('int CountOurPositions()\n','''//+------------------------------------------------------------------+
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
''')
# gate: other Lejon on symbol
rep('''      reason = "har redan en affär";
      return false;
   }
''','''      reason = "har redan en affär";
      return false;
   }
   if(InpBlockOtherLejon && OtherLejonPositionOn(sym))
   {
      reason = "en annan Lejon-robot har redan en affär här";
      return false;
   }
''')
# TryOpen: guard around send
rep('''   const string comment = ORDER_TAG + (dir > 0 ? " utbrott upp" : " utbrott ned");
   m_trade.SetTypeFillingBySymbol(sym);
   bool sent = false;
   if(dir > 0)
      sent = m_trade.Buy(lots, sym, 0.0, sl, tp, comment);
   else
      sent = m_trade.Sell(lots, sym, 0.0, sl, tp, comment);
''','''   // Dubbelskydd precis före ordern: lås symbolen och kontrollera igen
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
''')
# OnInit lock after magic checks
rep('''   if(InpSlAtrMult <= 0.0 || InpTpAtrMult <= 0.0)
   {''','''   if(!g_isTester && InpSingleInstance && !AcquireInstanceLock())
   {
      const string dm = EA_NAME + ": Lejon Multi med magic " + IntegerToString(InpMagicNumber)
                        + " körs redan på en annan graf. Den ska bara ligga på EN graf – den här startas inte.";
      Print(dm);
      Alert(dm);
      return(INIT_FAILED);
   }
   if(InpSlAtrMult <= 0.0 || InpTpAtrMult <= 0.0)
   {''')
rep('''void OnDeinit(const int reason)
{
   EventKillTimer();''','''void OnDeinit(const int reason)
{
   EventKillTimer();
   ReleaseInstanceLock();''')
rep('''void RunAll()
{
   UpdateDayState();''','''void RunAll()
{
   RefreshInstanceLock();
   UpdateDayState();''')
rep('PrintFormat("%s 1.00 startad','PrintFormat("%s 1.01 startad')
open(F,"w",encoding="utf-8").write(s)
print("ok")

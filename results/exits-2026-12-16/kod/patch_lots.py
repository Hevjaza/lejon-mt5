import re
D="/workspace/lejon-mt5/MQL5/Experts/LejonTrader/"
INPUTS='''input bool   InpUseRiskLots        = false;  // Lot från risk-% (av = fast lot nedan; rekommenderas AV)
input double InpFixedLots          = 0.01;   // Fast lotstorlek (standard 0,01)
input double InpMaxLots            = 0.02;   // Max lot (normalt 0,02). Spärr: aldrig över 0,03 oavsett inställning
'''
HELPER='''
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
'''
for fn,calcsig in [("LejonMultiEA.mq5","double CalcLots(const int i,"),("LejonTraderEA.mq5","double CalcLots(const ENUM_ORDER_TYPE type"),("LejonScalperEA.mq5","double CalcLots(const ENUM_ORDER_TYPE type")]:
    s=open(D+fn,encoding="utf-8").read()
    m=re.search(r"^input double InpRiskPercent[^\n]*\n",s,re.M); assert m
    s=s[:m.end()]+INPUTS+s[m.end():]
    k=s.index(calcsig); k=s.rfind("//+---",0,s.rfind("//+---",0,k))  # before the comment header
    s=s[:k]+HELPER.lstrip("\n")+"\n"+s[k:]
    old="lots    = riskMoney / lossPerLot;"
    assert s.count(old)==1,(fn,s.count(old))
    s=s.replace(old,"lots    = (InpUseRiskLots ? riskMoney / lossPerLot : InpFixedLots);")
    # insert cap right after the maxLot clamp inside CalcLots
    a=s.index(calcsig); b=s.index("\n}\n",a)
    body=s[a:b]
    mm=re.search(r"\n   if\((maxLot > 0\.0 && )?lots > maxLot\)\n      lots = maxLot;\n",body); assert mm,fn
    ins="\n   lots = LejonCapLots(lots, minLot, stepLot);   // spärr 0,01/0,02/0,03\n   if(lots <= 0.0)\n   {\n      PrintFormat(\"%s: hoppar över – lotspärren (max %.2f, tak 0,03) eller minsta lot %.2f\", EA_NAME, MathMin(InpMaxLots, LEJON_HARD_MAX_LOTS), minLot);\n      return 0.0;\n   }\n"
    body=body[:mm.end()]+ins.lstrip("\n")+body[mm.end():]
    s=s[:a]+body+s[b:]
    open(D+fn,"w",encoding="utf-8").write(s); print("patched",fn)

import numpy as np, pandas as pd, sys, json
sys.path.insert(0,"/workspace/lejon-exits")
from sim import *
O,H,L,C,t=load("/workspace/lejon-robust/bars_m15.npz")
k=SYMS.index("GER40"); cut=np.searchsorted(t,pd.Timestamp("2023-12-04 01:00").value//60_000_000_000)
for A_ in (O,H,L,C): A_[k,:cut]*=3.7137
D=Data(O,H,L,C,t)
END=np.searchsorted(t,pd.Timestamp("2026-11-14").value//60_000_000_000); OOS=np.searchsorted(t,pd.Timestamp("2025-11-14").value//60_000_000_000)

def stats(r,a):
    eq,sym,d,tin,tout,pnl,rr,why=r
    ti=np.searchsorted(D.t,tin); ti=np.clip(ti-1,a,None)
    e=eq[ti]; e=np.where(np.isnan(e),10000.0,e)
    rn=pnl/(e*0.0025)           # net result in R (1R = planned risk)
    w=rn>0
    m=metrics(r)
    out=dict(trades=len(pnl),win=round(w.mean()*100,1),avgW_R=round(rn[w].mean(),3),avgL_R=round(rn[~w].mean(),3),
             avgW_usd25=round(rn[w].mean()*25,2),avgL_usd25=round(rn[~w].mean()*25,2),
             exp_R=round(rn.mean(),3),cost_R=round((rr-rn).mean(),3),pf=round(m["pf"],3),net=round(m["net_pct"],1),dd=round(m["maxdd_pct"],1))
    gw=rr[w]
    out["winsBE<=0.3R"]=round((gw<=0.3).mean()*100,1); out["winsTP"]=round((why[w]==2).mean()*100,1)
    return out

N=dict(NORMAL)
V={
 "0 nu (SL2 TP3 BE1R+0.1 trail1.5R)":N,
 "1 inga BE/trail, SL2 TP3":dict(N,be=False,trail=False),
 "2 SL2 TP4 (2:1) utan BE/trail":dict(N,be=False,trail=False,tp=4.0),
 "3 SL1.5 TP3 (2:1) utan BE/trail":dict(N,be=False,trail=False,sl=1.5),
 "4 SL2 TP6 (3:1) utan BE/trail":dict(N,be=False,trail=False,tp=6.0),
 "5 SL2 TP6, trail fr 2R (3ATR)":dict(N,be=False,trail=True,trailstart=2.0,trailatr=3.0,tp=6.0),
 "6 SL2 TP4, BE vid 2R +0.5R":dict(N,be=True,ber=2.0,belock=0.5,trail=False,tp=4.0),
 "7 SL3 TP6 (2:1) utan BE/trail":dict(N,be=False,trail=False,sl=3.0,tp=6.0),
 "8 SL2 TP10 trail fr 3R (ren trend)":dict(N,be=False,trail=True,trailstart=3.0,trailatr=3.0,tp=10.0),
}
rows=[]
for name,p in V.items():
    for lab,a,b in [("IS",0,OOS),("OOS",OOS,END)]:
        r,_=backtest(D,p,a,b); s=stats(r,a); s.update(variant=name,period=lab); rows.append(s)
        r0,_=backtest(D,p,a,b,cost_mult=0.0); rows[-1]["pf_nocost"]=round(metrics(r0)["pf"],3)
df=pd.DataFrame(rows); df.to_csv("/workspace/lejon-exits/exits_results.csv",index=False)
pd.set_option("display.width",250)
print(df[["variant","period","trades","win","avgW_R","avgL_R","avgW_usd25","avgL_usd25","exp_R","cost_R","pf","pf_nocost","net","dd","winsBE<=0.3R","winsTP"]].to_string(index=False))
# per symbol cost in R for baseline OOS
r,_=backtest(D,N,OOS,END); eq,sym,d,tin,tout,pnl,rr,why=r
ti=np.clip(np.searchsorted(D.t,tin)-1,OOS,None); rn=pnl/(eq[ti]*0.0025)
print("baseline OOS per symbol: n, cost_R, exp_R")
for s in range(9):
    m_=sym==s
    if m_.sum(): print(SYMS[s],int(m_.sum()),round((rr[m_]-rn[m_]).mean(),3),round(rn[m_].mean(),3))

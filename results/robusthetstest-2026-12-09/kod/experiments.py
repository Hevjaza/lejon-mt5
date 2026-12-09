import numpy as np, pandas as pd, itertools, json, time
from sim import *
O,H,L,C,t=load(); D=Data(O,H,L,C,t)
ts=lambda s: np.searchsorted(t, pd.Timestamp(s).value//60_000_000_000)
END=ts("2026-11-14"); OOS=ts("2025-11-14")
VERS=[("Normal",NORMAL),("Aktiv",AKTIV)]
def M(p,a,b,**kw):
    r,sig=backtest(D,p,a,b,**kw); return metrics(r),r,sig
out={}
rows=[]
# (a) IS/OOS + per year
for name,p in VERS:
    for lab,a,b in [("IS",0,OOS),("OOS",OOS,END),("ALL",0,END)]:
        m,r,_=M(p,a,b); rows.append(dict(version=name,period=lab,**m))
    for y in range(2021,2027):
        a=ts(f"{y}-01-01"); b=min(ts(f"{y+1}-01-01"),END)
        m,r,_=M(p,a,b); rows.append(dict(version=name,period=str(y),**m))
    # per symbol over ALL
    m,r,_=M(p,0,END)
    for s in range(9):
        k=r[1]==s; pn=r[5][k]; gw=pn[pn>0].sum(); gl=-pn[pn<0].sum()
        rows.append(dict(version=name,period="ALL sym "+SYMS[s],trades=int(k.sum()),pf=(gw/gl if gl>0 else np.nan),
                         avg_r=float(r[6][k].mean()) if k.any() else np.nan, net_pct=pn.sum()/100))
    # long vs short
    for dd,lab in [(1,"long"),(-1,"short")]:
        k=r[2]==dd; pn=r[5][k]; rows.append(dict(version=name,period="ALL "+lab,trades=int(k.sum()),pf=pn[pn>0].sum()/-pn[pn<0].sum(),avg_r=float(r[6][k].mean())))
    # cost sensitivity
    for cm in [0.0,0.5,1.5,2.0]:
        m,_,_=M(p,0,END,cost_mult=cm); rows.append(dict(version=name,period=f"ALL costx{cm}",**m))
    for cs in [0.0003,0.0005,0.003]:
        m,_,_=M(p,0,END,crypto_spread=cs); rows.append(dict(version=name,period=f"ALL cryptospread {cs*100:.2f}%",**m))
pd.DataFrame(rows).to_csv("results_basic.csv",index=False)
print(pd.DataFrame(rows).round(2).to_string())

# (b) parameter sweep
sweep=[]
grids={"Normal":dict(don=[10,15,20,25,30,40],maxsigbar=[1.5,2.0,2.5,3.0,4.0,0.0],maxdistema=[2.0,3.0,4.0,5.0,0.0],maxopen=[3,6,10]),
       "Aktiv": dict(don=[5,7,10,13,15,20],maxsigbar=[2.5,3.0,4.0,5.0,0.0],maxdistema=[3.0,4.0,5.0,7.0,0.0],maxopen=[6,10,9])}
for name,p in VERS:
    g=grids[name]
    for don,msb,mde,mo in itertools.product(g["don"],g["maxsigbar"],g["maxdistema"],g["maxopen"]):
        q=dict(p,don=don,maxsigbar=msb,maxdistema=mde,maxopen=mo)
        mi,_,_=M(q,0,OOS); mo_,_,_=M(q,OOS,END)
        sweep.append(dict(version=name,don=don,maxsigbar=msb,maxdistema=mde,maxopen=mo,
            is_net=mi["net_pct"],is_pf=mi["pf"],is_dd=mi["maxdd_pct"],is_tr=mi["trades"],
            oos_net=mo_["net_pct"],oos_pf=mo_["pf"],oos_dd=mo_["maxdd_pct"],oos_tr=mo_["trades"]))
    # one-at-a-time extras
    for k,vals in dict(window=[1,5,14],cooldown=[0,1,4,8],slope=[1,3,5],sl=[1.5,2.0,3.0],tp=[2.0,3.0,4.5,6.0],maxspreadpct=[5.0,10.0,15.0,25.0],
                       atrp=[10,14,20],fast=[20,50,100],trailstart=[1.0,1.5,99.0]).items():
        for v in vals:
            q=dict(p,**{k:v}); mi,_,_=M(q,0,OOS); mo_,_,_=M(q,OOS,END)
            sweep.append(dict(version=name,param=k,value=v,is_net=mi["net_pct"],is_pf=mi["pf"],is_dd=mi["maxdd_pct"],is_tr=mi["trades"],
                              oos_net=mo_["net_pct"],oos_pf=mo_["pf"],oos_dd=mo_["maxdd_pct"],oos_tr=mo_["trades"]))
sw=pd.DataFrame(sweep); sw.to_csv("results_sweep.csv",index=False)
for name in ["Normal","Aktiv"]:
    g=sw[(sw.version==name)&sw.param.isna()]
    print(name,"grid runs",len(g),"IS PF>1:",(g.is_pf>1).sum(),"OOS PF>1:",(g.oos_pf>1).sum(),"both>1:",((g.is_pf>1)&(g.oos_pf>1)).sum(),
          "IS PF median",round(g.is_pf.median(),3),"max",round(g.is_pf.max(),3),"OOS PF median",round(g.oos_pf.median(),3),"max",round(g.oos_pf.max(),3))
    print(g.sort_values("is_pf",ascending=False).head(5).round(2).to_string())
    o=sw[(sw.version==name)&sw.param.notna()]; print(o.round(2).to_string())

# (c) permutation / random-entry test: shuffle signal bars within each symbol (same count & direction mix)
rng=np.random.default_rng(42); perm=[]
for name,p in VERS:
    m0,_,sig=M(p,0,END)
    vals=[]
    for it in range(300):
        s2=np.zeros_like(sig)
        for s in range(9):
            k=D.n[s]; idx=np.where(sig[s,:k]!=0)[0]
            if len(idx)==0: continue
            new=rng.choice(np.arange(300,k-1),size=len(idx),replace=False)
            s2[s,new]=sig[s,idx]
        m,_,_=M(p,0,END,sig=s2); vals.append((m["pf"],m["net_pct"]))
    v=np.array(vals)
    perm.append(dict(version=name,actual_pf=m0["pf"],actual_net=m0["net_pct"],rand_pf_median=np.median(v[:,0]),
                     rand_pf_p5=np.percentile(v[:,0],5),rand_pf_p95=np.percentile(v[:,0],95),
                     p_value_pf=(v[:,0]>=m0["pf"]).mean(),iterations=len(v)))
pp=pd.DataFrame(perm); pp.to_csv("results_permutation.csv",index=False); print(pp.round(3).to_string())

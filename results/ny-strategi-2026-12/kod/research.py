import numpy as np, pandas as pd, itertools, json, sys, time
from engine2 import Book, metrics
import strategies as st

IS0,IS1,OOS1="2021-01-01","2025-11-14","2026-11-14"
FX=["EURGBP","NZDUSD","USDSGD","EURUSD","GBPUSD","AUDUSD","USDCAD","USDJPY"]
IDX=["NAS100","SPX500","GER40"]
ALL=["XAUUSD","XAGUSD","XPTUSD","GER40","NAS100","SPX500"]+FX+["BTCUSD","DOGEUSD","ADAUSD"]
IDEAS={
 "A_tsmom_D1":   dict(f=st.A_tsmom, syms=ALL, rule="1D", grid=dict(N=[20,40,55,80,100],trail=[2.0,3.0,4.0]), center=dict(N=55,trail=3.0),
                     edge="Tidsseriemomentum: marknader som gått upp/ned i veckor tenderar att fortsätta (dokumenterat över alla tillgångsslag)."),
 "B_ema_H4":     dict(f=st.B_ema, syms=[s for s in ALL if s!="XPTUSD"], rule="4h", grid=dict(fast=[10,20,30],slow=[50,100,200]), center=dict(fast=20,slow=100),
                     edge="Samma trendpremie på H4 med glidande medel – fångar trender på några dagar till veckor."),
 "C_overnight":  dict(f=st.C_overnight, syms=IDX, rule="15min", grid=dict(pre=[15,30,60],post=[15,30,60]), center=dict(pre=30,post=30),
                     edge="Aktieindex har historiskt tjänat mest över natten (riskpremie för att bära risk när börsen är stängd)."),
 "D_orb_idx":    dict(f=st.D_orb, syms=IDX, rule="15min", grid=dict(rng=[15,30,60],tpm=[1.5,2.0,3.0]), center=dict(rng=30,tpm=2.0),
                     edge="Utbrott ur första halvtimmens intervall på index fortsätter ofta under dagen (intradagsmomentum efter öppning)."),
 "E_london":     dict(f=st.E_london, syms=["XAUUSD","XAGUSD","EURUSD","GBPUSD"], rule="15min", grid=dict(r_end=[540,600,660],tpm=[1.0,1.5,2.0]), center=dict(r_end=600,tpm=1.5),
                     edge="Londons öppning bryter ofta ut ur det lugna asiatiska intervallet och fortsätter i den riktningen."),
 "F_fx_meanrev": dict(f=st.F_meanrev, syms=FX, rule="1h", grid=dict(n=[20,50,100],z=[1.5,2.0,2.5],er_max=[0.2,0.3,0.4]), center=dict(n=50,z=2.0,er_max=0.3),
                     edge="Valutapar utan trend (låg effektivitetskvot) tenderar att återgå till medelvärdet efter överdrivna rörelser."),
 "G_turn_of_month": dict(f=st.G_tom, syms=IDX, rule="1D", grid=dict(before=[1,2,3],after=[2,3,4]), center=dict(before=2,after=3),
                     edge="Pensions- och lönepengar flödar in i aktier kring månadsskiftet (månadsskifteseffekten)."),
 "H_rsi2_idx":   dict(f=st.H_rsi2, syms=IDX, rule="1D", grid=dict(thr=[5,10,15],exit_ma=[3,5,10]), center=dict(thr=10,exit_ma=5),
                     edge="Korta överreaktioner nedåt i index som är i upptrend studsar ofta tillbaka inom några dagar."),
 "J_tsmom_slow_D1": dict(f=st.J_tsmom_slow, syms=ALL, rule="1D", grid=dict(L=[63,126,252],stop=[4.0,5.0,6.0]), center=dict(L=126,stop=5.0),
                     edge="Långsam momentum (halvårsavkastningens tecken, kollas en gång i veckan): få affärer, låga kostnader, bred trendpremie."),
 "I_crypto_trend": dict(f=st.I_crypto, syms=["BTCUSD","DOGEUSD","ADAUSD"], rule="1D", grid=dict(N=[20,50,100],stop=[3.0,4.0,5.0]), center=dict(N=50,stop=4.0),
                     edge="Krypto har starka, långa trender; att bara äga när priset ligger över sitt medel undviker de stora fallen."),
}

def combos(grid):
    ks=list(grid); return [dict(zip(ks,v)) for v in itertools.product(*[grid[k] for k in ks])]

def neighbours(grid,center):
    out=[]
    for k,vals in grid.items():
        i=vals.index(center[k])
        for j in (i-1,i+1):
            if 0<=j<len(vals): out.append(dict(center,**{k:vals[j]}))
    return out

def random_entries(b,sig,t0,t1,rng):
    ent,sld,tpd,hold,exs,trl=[x.copy() for x in sig]
    S,T=ent.shape
    for s in range(S):
        idx=np.where(ent[s,t0:t1]!=0)[0]+t0
        if len(idx)==0: continue
        pool=np.where(~np.isnan(b.O[s,t0:t1]))[0]+t0
        new=rng.choice(pool,size=len(idx),replace=False)
        d=ent[s,idx]; r1=sld[s,idx]/b.O[s,idx]; r2=tpd[s,idx]/b.O[s,idx]; h=hold[s,idx]; tr=trl[s,idx]
        ent[s,t0:t1]=0; sld[s,t0:t1]=0; tpd[s,t0:t1]=0
        ent[s,new]=d; sld[s,new]=r1*b.O[s,new]; tpd[s,new]=r2*b.O[s,new]; hold[s,new]=h; trl[s,new]=tr
    return ent,sld,tpd,hold,exs,trl

def evaluate(name,spec,n_perm=500,log=print):
    t_=time.time()
    b=Book(spec["syms"],spec["rule"])
    i0,i1,i2=b.ti(IS0),b.ti(IS1),b.ti(OOS1)
    res=dict(idea=name,edge=spec["edge"],timeframe=spec["rule"],symbols=",".join(spec["syms"]),center=spec["center"])
    cache={}
    def sig_of(p):
        k=tuple(sorted(p.items()))
        if k not in cache: cache[k]=spec["f"](b,**p)
        return cache[k]
    # G1
    c=spec["center"]; m=metrics(b.run(sig_of(c),i0,i1)); res["IS"]=m
    log(f"[{name}] G1 IS center {c}: {m}")
    if not (m["pf"]>1.2 and m["trades"]>=100 and m["maxdd_pct"]<=20):
        res["died"]="G1"; return res
    # G2
    grid_res=[]
    for p in combos(spec["grid"]):
        mm=metrics(b.run(sig_of(p),i0,i1)); grid_res.append(dict(p,**mm))
    g=pd.DataFrame(grid_res); res["grid"]=grid_res
    share=(g.pf>1.0).mean(); nb=[metrics(b.run(sig_of(p),i0,i1))["pf"] for p in neighbours(spec["grid"],c)]
    res["G2"]=dict(share_pf_gt1=float(share),median_pf=float(g.pf.median()),neighbour_pf=nb)
    log(f"[{name}] G2 share PF>1 {share:.2f}, median {g.pf.median():.2f}, neighbours {np.round(nb,2)}")
    if not (share>=0.7 and min(nb)>1.0):
        res["died"]="G2"; return res
    # G3
    rng=np.random.default_rng(7); base=sig_of(c); pfs=[]
    for it in range(n_perm):
        pfs.append(metrics(b.run(random_entries(b,base,i0,i1,rng),i0,i1))["pf"])
    pfs=np.array(pfs); pval=float((pfs>=m["pf"]).mean())
    res["G3"]=dict(p_value=pval,rand_pf_median=float(np.nanmedian(pfs)),rand_pf_p95=float(np.nanpercentile(pfs,95)),runs=n_perm)
    log(f"[{name}] G3 p={pval:.3f} rand median {np.nanmedian(pfs):.2f} p95 {np.nanpercentile(pfs,95):.2f}")
    if pval>0.05:
        res["died"]="G3"; return res
    # G4 walk-forward 2y train / 3m test, 2023-01..2025-11-13
    starts=pd.date_range("2023-01-01","2025-10-01",freq="3MS")
    wf=[]; wf2=[]; trades=[]; trades2=[]
    for st_ in starts:
        tr0=b.ti(st_-pd.DateOffset(years=2)); te0=b.ti(st_); te1=min(b.ti(st_+pd.DateOffset(months=3)),i1)
        best=None
        for p in combos(spec["grid"]):
            mm=metrics(b.run(sig_of(p),tr0,te0))
            if mm["trades"]>=30 and (best is None or mm["pf"]>best[1]): best=(p,mm["pf"])
        p=best[0] if best else c
        r=b.run(sig_of(p),te0,te1); r2=b.run(sig_of(p),te0,te1,cost_mult=2.0)
        wf.append(dict(start=str(st_.date()),params=p,**metrics(r))); trades.append(r[5]); trades2.append(r2[5]); wf2.append(metrics(r2)["net_pct"])
    tp=np.concatenate(trades); tp2=np.concatenate(trades2)
    pf=lambda x: float(x[x>0].sum()/-x[x<0].sum()) if (x<0).any() else np.inf
    res["G4_walkforward"]=dict(windows=wf,net_sum_pct=float(sum(w["net_pct"] for w in wf)),pf=pf(tp),trades=int(len(tp)),
                               net_sum_pct_cost2=float(sum(wf2)),pf_cost2=pf(tp2))
    mo=metrics(b.run(sig_of(c),i1,i2)); mo2=metrics(b.run(sig_of(c),i1,i2,cost_mult=2.0)); mi2=metrics(b.run(sig_of(c),i0,i1,cost_mult=2.0))
    res["OOS"]=mo; res["OOS_cost2"]=mo2; res["IS_cost2"]=mi2
    log(f"[{name}] G4 WF {res['G4_walkforward']['net_sum_pct']:.1f}% PF {res['G4_walkforward']['pf']:.2f} (cost2 PF {res['G4_walkforward']['pf_cost2']:.2f}); OOS {mo}; OOS cost2 {mo2}")
    ok = (res["G4_walkforward"]["net_sum_pct"]>0 and res["G4_walkforward"]["pf"]>1 and mo["net_pct"]>0 and mo["pf"]>1
          and mo2["pf"]>=1 and res["G4_walkforward"]["pf_cost2"]>=1)
    res["died"]=None if ok else "G4"
    log(f"[{name}] done in {time.time()-t_:.0f}s -> {'SURVIVES' if ok else 'died G4'}")
    return res

if __name__=="__main__":
    names=sys.argv[1:] or list(IDEAS)
    out={}
    for n in names:
        out[n]=evaluate(n,IDEAS[n])
        json.dump(out[n],open(f"ideas/{n}.json","w"),indent=1,default=str)

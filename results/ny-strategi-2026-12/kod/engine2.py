"""Generic portfolio backtest engine for new strategy research (bar-based, any timeframe).
Signals are decided on the close of bar t-1 and executed at the open of bar t.
Risk: 0.25 % of min(balance, equity) per trade, sized on stop distance incl. commission.
Daily loss limit 3 % of day-start equity (server day), closes all and blocks new entries that day.
Costs (ESTIMATES, Fusion Zero account): spread, commission (forex+metals), overnight financing (per server day held)."""
import numpy as np, numba as nb, pandas as pd

# symbol: (spread, spread_is_pct, commission per side per unit in quote ccy, financing long %/yr, financing short %/yr, crypto)
COST = {
 "XAUUSD": (0.15,0, 2.25/100,      4.0,1.0,0), "XAGUSD": (0.02,0, 2.25/5000, 4.0,1.0,0),
 "XPTUSD": (1.5,0,  2.25/100,      4.0,1.0,0),
 "GER40":  (1.2,0, 0,              5.0,1.0,0), "NAS100": (1.2,0, 0, 5.0,1.0,0), "SPX500": (0.5,0,0,5.0,1.0,0),
 "EURGBP": (0.00004,0, 2.25e-5/1.27,1.0,1.0,0), "NZDUSD": (0.00004,0,2.25e-5,1.0,1.0,0),
 "USDSGD": (0.00015,0, 2.25e-5*1.33,1.0,1.0,0), "EURUSD": (0.00002,0,2.25e-5,1.0,1.0,0),
 "GBPUSD": (0.00004,0, 2.25e-5,1.0,1.0,0), "USDJPY": (0.004,0,2.25e-5*150,1.0,1.0,0),
 "AUDUSD": (0.00003,0, 2.25e-5,1.0,1.0,0), "USDCAD": (0.00004,0,2.25e-5*1.37,1.0,1.0,0),
 "BTCUSD": (0.0006,1,0,15.0,15.0,1), "DOGEUSD": (0.0015,1,0,15.0,15.0,1), "ADAUSD": (0.0015,1,0,15.0,15.0,1),
}
CRYPTOS={"BTCUSD","DOGEUSD","ADAUSD"}

def load_m15(sym):
    return pd.read_pickle(f"/workspace/lejon-robust/m15/{sym}.pkl")

def resample(d,rule):
    if rule=="15min": return d
    r=d.resample(rule,label="left",closed="left").agg({"o":"first","h":"max","l":"min","c":"last"}).dropna()
    return r

def load_tf(sym,rule):
    if sym=="XPTUSD":
        assert rule=="1D"; return pd.read_pickle("/workspace/lejon-robust/m15/XPTUSD_D1.pkl")
    return resample(load_m15(sym),rule)

@nb.njit(cache=True)
def _run(O,H,L,C,ATR,ent,sld,tpd,hold,exs,trail,day,tmin,spread,spct,comm,finl,fins,
         risk,dailyloss,maxopen,start_bal,t0,t1,cost_mult):
    # ent: +1/-1 enter at open of bar t. exs: exit at open of bar t: 1 exits longs, -1 exits shorts, 2 exits any.
    # sld/tpd: stop/target distance (price) for an entry at t (tpd 0 = none). hold: max bars (0 = none). trail: ATR multiple (0 = none), ATR of bar t.
    S,T=O.shape
    bal=start_bal
    op=np.zeros(S,np.int64); en=np.zeros(S); sl=np.zeros(S); tp=np.zeros(S); un=np.zeros(S)
    R0=np.zeros(S); nbar=np.zeros(S,np.int64); hb=np.zeros(S,np.int64); tin=np.zeros(S,np.int64)
    lastday=np.zeros(S,np.int64); lastc=np.full(S,np.nan); fin=np.zeros(S); trm=np.zeros(S)
    mx=300000
    ts=np.zeros(mx,np.int64); td=np.zeros(mx,np.int64); ti=np.zeros(mx,np.int64); to=np.zeros(mx,np.int64)
    tpn=np.zeros(mx); tr=np.zeros(mx); nt=0
    eq=np.full(T,np.nan); curday=-1; dstart=bal; realized=0.0; hit=False; flo=0.0
    for t in range(t0,t1):
        if day[t]!=curday:
            curday=day[t]; dstart=bal+flo; realized=0.0; hit=False
        # ---- exits
        for s in range(S):
            if op[s]==0 or np.isnan(O[s,t]): continue
            o=O[s,t]; h=H[s,t]; l=L[s,t]
            spr=(spread[s]*o if spct[s]==1 else spread[s])*cost_mult
            cm=comm[s]*cost_mult; d=op[s]
            if day[t]>lastday[s]:
                rate=finl[s] if d>0 else fins[s]
                f=un[s]*o*rate/100.0/365.0*(day[t]-lastday[s])*cost_mult
                bal-=f; realized-=f; fin[s]+=f; lastday[s]=day[t]
            ex=0.0; why=0
            if exs[s,t]==2 or exs[s,t]==d: why=4
            elif hb[s]>0 and nbar[s]>=hb[s]: why=5
            if why>0:
                ex=o if d>0 else o+spr
            elif d>0:
                if o<=sl[s]: ex=o; why=1
                elif tp[s]>0 and o>=tp[s]: ex=o; why=2
                elif l<=sl[s]: ex=sl[s]; why=1
                elif tp[s]>0 and h>=tp[s]: ex=tp[s]; why=2
            else:
                ao=o+spr; ah=h+spr; al=l+spr
                if ao>=sl[s]: ex=ao; why=1
                elif tp[s]>0 and ao<=tp[s]: ex=ao; why=2
                elif ah>=sl[s]: ex=sl[s]; why=1
                elif tp[s]>0 and al<=tp[s]: ex=tp[s]; why=2
            if why>0:
                pnl=un[s]*(ex-en[s])*d-un[s]*cm
                bal+=pnl; realized+=pnl
                if nt<mx:
                    ts[nt]=s; td[nt]=d; ti[nt]=tin[s]; to[nt]=tmin[t]; tpn[nt]=pnl-un[s]*cm-fin[s]; tr[nt]=(ex-en[s])*d/R0[s]; nt+=1
                op[s]=0
        # ---- entries
        for s in range(S):
            if hit or op[s]!=0 or np.isnan(O[s,t]): continue
            d=ent[s,t]
            if d==0: continue
            dist=sld[s,t]
            if not dist>0: continue
            n=0
            for q in range(S):
                if op[q]!=0: n+=1
            if n>=maxopen: continue
            o=O[s,t]; h=H[s,t]; l=L[s,t]
            spr=(spread[s]*o if spct[s]==1 else spread[s])*cost_mult
            cm=comm[s]*cost_mult
            e=o+spr if d>0 else o
            u=min(bal,bal+flo)*risk/100.0/(dist+2*cm)
            op[s]=d; en[s]=e; un[s]=u; R0[s]=dist; tin[s]=tmin[t]; nbar[s]=0; hb[s]=hold[s,t]
            lastday[s]=day[t]; fin[s]=0.0; trm[s]=trail[s,t]
            sl[s]=e-dist if d>0 else e+dist
            tp[s]=0.0
            if tpd[s,t]>0: tp[s]=e+tpd[s,t] if d>0 else e-tpd[s,t]
            bal-=u*cm; realized-=u*cm
            ex=0.0; why=0
            if d>0:
                if l<=sl[s]: ex=sl[s]; why=1
                elif tp[s]>0 and h>=tp[s]: ex=tp[s]; why=2
            else:
                if h+spr>=sl[s]: ex=sl[s]; why=1
                elif tp[s]>0 and l+spr<=tp[s]: ex=tp[s]; why=2
            if why>0:
                pnl=u*(ex-e)*d-u*cm
                bal+=pnl; realized+=pnl
                if nt<mx:
                    ts[nt]=s; td[nt]=d; ti[nt]=tin[s]; to[nt]=tmin[t]; tpn[nt]=pnl-u*cm; tr[nt]=(ex-e)*d/dist; nt+=1
                op[s]=0
        # ---- end of bar
        flo=0.0
        for s in range(S):
            if not np.isnan(C[s,t]): lastc[s]=C[s,t]
            if op[s]==0: continue
            if not np.isnan(C[s,t]):
                nbar[s]+=1
                if trm[s]>0 and ATR[s,t]>0:
                    if op[s]>0:
                        v=H[s,t]-trm[s]*ATR[s,t]
                        if v>sl[s] and v<C[s,t]: sl[s]=v
                    else:
                        v=L[s,t]+trm[s]*ATR[s,t]
                        if v<sl[s] and v>C[s,t]: sl[s]=v
            cc=lastc[s]
            spr=(spread[s]*cc if spct[s]==1 else spread[s])*cost_mult
            xp=cc if op[s]>0 else cc+spr
            flo+=un[s]*(xp-en[s])*op[s]
        if not hit and realized+flo<=-dstart*dailyloss/100.0:
            hit=True
            for s in range(S):
                if op[s]==0: continue
                cc=lastc[s]; spr=(spread[s]*cc if spct[s]==1 else spread[s])*cost_mult; cm=comm[s]*cost_mult
                ex=cc if op[s]>0 else cc+spr
                pnl=un[s]*(ex-en[s])*op[s]-un[s]*cm
                bal+=pnl; realized+=pnl
                if nt<mx:
                    ts[nt]=s; td[nt]=op[s]; ti[nt]=tin[s]; to[nt]=tmin[t]; tpn[nt]=pnl-un[s]*cm-fin[s]; tr[nt]=(ex-en[s])*op[s]/R0[s]; nt+=1
                op[s]=0
            flo=0.0
        eq[t]=bal+flo
    return eq,ts[:nt],td[:nt],ti[:nt],to[:nt],tpn[:nt],tr[:nt]

class Book:
    """Aligned arrays for a list of symbols on one timeframe."""
    def __init__(self,syms,rule,atr_n=14):
        self.syms=syms; self.rule=rule
        frames={s:load_tf(s,rule) for s in syms}
        idx=sorted(set().union(*[f.index for f in frames.values()]))
        self.idx=pd.DatetimeIndex(idx); T=len(idx); S=len(syms)
        self.frames=frames
        self.O=np.full((S,T),np.nan); self.H=self.O.copy(); self.L=self.O.copy(); self.C=self.O.copy(); self.ATR=self.O.copy()
        for k,s in enumerate(syms):
            f=frames[s].reindex(self.idx)
            self.O[k],self.H[k],self.L[k],self.C[k]=f.o.values,f.h.values,f.l.values,f.c.values
            g=frames[s]; pc=g.c.shift(1).fillna(g.c)
            trr=np.maximum(g.h,pc)-np.minimum(g.l,pc); atr=trr.rolling(atr_n).mean()
            self.ATR[k]=atr.reindex(self.idx).values
        tm=(self.idx.values.astype("datetime64[m]").astype(np.int64))
        self.tmin=tm; self.day=tm//1440
        self.spread=np.array([COST[s][0] for s in syms]); self.spct=np.array([COST[s][1] for s in syms],np.int64)
        self.comm=np.array([COST[s][2] for s in syms]); self.finl=np.array([COST[s][3] for s in syms]); self.fins=np.array([COST[s][4] for s in syms])
    def zeros(self,dt=np.float64): return np.zeros(self.O.shape,dt)
    def ti(self,ts): return int(np.searchsorted(self.idx.values,np.datetime64(pd.Timestamp(ts))))
    def run(self,sig,t0=None,t1=None,cost_mult=1.0,maxopen=99,risk=0.25,dailyloss=3.0,start=10000.0):
        ent,sld,tpd,hold,exs,trail=sig
        t0=0 if t0 is None else t0; t1=self.O.shape[1] if t1 is None else t1
        return _run(self.O,self.H,self.L,self.C,self.ATR,ent,sld,tpd,hold,exs,trail,self.day,self.tmin,
                    self.spread,self.spct,self.comm,self.finl,self.fins,risk,dailyloss,maxopen,start,t0,t1,cost_mult)

def metrics(r,start=10000.0):
    eq,s,d,ti,to,pn,rr=r
    e=eq[~np.isnan(eq)]
    if len(e)==0: return dict(net_pct=0.0,maxdd_pct=0.0,pf=np.nan,trades=0,winrate=np.nan,avg_r=np.nan)
    e=np.concatenate(([start],e)); pk=np.maximum.accumulate(e)
    gw=pn[pn>0].sum(); gl=-pn[pn<0].sum()
    return dict(net_pct=float((e[-1]/start-1)*100),maxdd_pct=float(((pk-e)/pk).max()*100),
                pf=float(gw/gl) if gl>0 else (np.inf if gw>0 else np.nan),trades=int(len(pn)),
                winrate=float((pn>0).mean()*100) if len(pn) else np.nan,avg_r=float(rr.mean()) if len(rr) else np.nan)

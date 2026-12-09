"""Strategy ideas -> signal arrays for engine2.Book. Every signal uses only information up to the close of bar t-1
(entries/exits are set on bar t = the bar AFTER the signal bar)."""
import numpy as np, pandas as pd
from engine2 import Book

def empty(b):
    S,T=b.O.shape
    return [np.zeros((S,T),np.int64), np.zeros((S,T)), np.zeros((S,T)), np.zeros((S,T),np.int64), np.zeros((S,T),np.int64), np.zeros((S,T))]

def put(b,arr,k,series):
    """series indexed by the symbol's own bar times; value applies to bar t (already shifted by caller)"""
    v=series.reindex(b.idx)
    m=~v.isna().values
    arr[k,m]=v.values[m]

def nxt(x):  # value decided at close of bar t-1 -> applies at bar t
    return x.shift(1)

def atr(f,n=14):
    pc=f.c.shift(1).fillna(f.c); tr=np.maximum(f.h,pc)-np.minimum(f.l,pc); return tr.rolling(n).mean()

def daily_atr_on(b,k,f,n=14):
    """previous completed server-day ATR(n), mapped to every intraday bar of that symbol"""
    d=f.resample("1D").agg({"o":"first","h":"max","l":"min","c":"last"}).dropna()
    a=atr(d,n).shift(1)  # known at start of day
    return a.reindex(f.index.normalize()).set_axis(f.index)

# ---------------- A: D1 time-series momentum (Donchian breakout + ATR chandelier)
def A_tsmom(b,N=55,trail=3.0):
    sig=empty(b); ent,sld,tpd,hold,exs,trl=sig
    for k,s in enumerate(b.syms):
        f=b.frames[s]; a=atr(f)
        hi=f.h.rolling(N).max().shift(1); lo=f.l.rolling(N).min().shift(1)
        d=pd.Series(0,index=f.index); d[f.c>hi]=1; d[f.c<lo]=-1
        put(b,ent,k,nxt(d)); put(b,sld,k,nxt(trail*a)); put(b,trl,k,nxt(a*0+trail))
    return sig

# ---------------- B: H4 EMA crossover trend, exit on opposite cross
def B_ema(b,fast=20,slow=100,stop=3.0):
    sig=empty(b); ent,sld,tpd,hold,exs,trl=sig
    for k,s in enumerate(b.syms):
        f=b.frames[s]; a=atr(f)
        ef=f.c.ewm(span=fast,adjust=False).mean(); es=f.c.ewm(span=slow,adjust=False).mean()
        up=(ef>es).astype(int); cross=up.diff().fillna(0)
        d=pd.Series(0,index=f.index); d[cross>0]=1; d[cross<0]=-1
        x=pd.Series(0,index=f.index); x[cross<0]=1; x[cross>0]=-1   # exit longs on down-cross, shorts on up-cross
        d.iloc[:slow*2]=0
        put(b,ent,k,nxt(d)); put(b,exs,k,nxt(x)); put(b,sld,k,nxt(stop*a))
    return sig

# ---------------- C: index overnight drift (M15 book). entry_min/exit_min = server minute-of-day
SESS={"NAS100":(16*60+30,23*60),"SPX500":(16*60+30,23*60),"GER40":(10*60,18*60+30)}
def C_overnight(b,pre=15,post=15,stop=1.0):
    sig=empty(b); ent,sld,tpd,hold,exs,trl=sig
    for k,s in enumerate(b.syms):
        f=b.frames[s]; op_,cl=SESS[s]; da=daily_atr_on(b,k,f)
        mod=f.index.hour*60+f.index.minute
        e=pd.Series(0,index=f.index); e[(mod==cl-pre)&(f.index.dayofweek<4)]=1   # Mon-Thu nights (no weekend hold)
        x=pd.Series(0,index=f.index); x[mod==op_+post]=1
        put(b,ent,k,e); put(b,exs,k,x); put(b,sld,k,stop*da)
    return sig

# ---------------- D: index opening-range breakout, exit at session end
def D_orb(b,rng=30,tpm=2.0,stopm=1.0):
    sig=empty(b); ent,sld,tpd,hold,exs,trl=sig
    for k,s in enumerate(b.syms):
        f=b.frames[s]; op_,cl=SESS[s]
        mod=pd.Series(f.index.hour*60+f.index.minute,index=f.index); day=f.index.normalize()
        inr=(mod>=op_)&(mod<op_+rng)
        rh=f.h.where(inr).groupby(day).transform("max"); rl=f.l.where(inr).groupby(day).transform("min")
        win=(mod>=op_+rng)&(mod<cl-60)
        up=win&(f.c>rh); dn=win&(f.c<rl)
        first=(up|dn)&~((up|dn).groupby(day).cumsum().gt(1))
        d=pd.Series(0,index=f.index); d[first&up]=1; d[first&dn]=-1
        R=(rh-rl)*stopm
        x=pd.Series(0,index=f.index); x[mod==cl-15]=2
        put(b,ent,k,nxt(d)); put(b,sld,k,nxt(R)); put(b,tpd,k,nxt(R*tpm/stopm if stopm>0 else R)); put(b,exs,k,x)
    return sig

# ---------------- E: London breakout of the Asian range (gold/silver/EURUSD/GBPUSD)
def E_london(b,r_end=10*60,tpm=1.5,exit_min=22*60):
    sig=empty(b); ent,sld,tpd,hold,exs,trl=sig
    r_start=r_end-8*60
    for k,s in enumerate(b.syms):
        f=b.frames[s]
        mod=pd.Series(f.index.hour*60+f.index.minute,index=f.index); day=f.index.normalize()
        inr=(mod>=r_start)&(mod<r_end)
        rh=f.h.where(inr).groupby(day).transform("max"); rl=f.l.where(inr).groupby(day).transform("min")
        win=(mod>=r_end)&(mod<r_end+6*60)
        up=win&(f.c>rh); dn=win&(f.c<rl)
        first=(up|dn)&~((up|dn).groupby(day).cumsum().gt(1))
        d=pd.Series(0,index=f.index); d[first&up]=1; d[first&dn]=-1
        R=(rh-rl)
        x=pd.Series(0,index=f.index); x[mod==exit_min]=2
        put(b,ent,k,nxt(d)); put(b,sld,k,nxt(R)); put(b,tpd,k,nxt(R*tpm)); put(b,exs,k,x)
    return sig

# ---------------- F: FX mean reversion (H1 z-score) only in a ranging regime (low D1 efficiency ratio)
def F_meanrev(b,n=50,z=2.0,er_max=0.3):
    sig=empty(b); ent,sld,tpd,hold,exs,trl=sig
    for k,s in enumerate(b.syms):
        f=b.frames[s]; a=atr(f)
        m=f.c.rolling(n).mean(); sd=f.c.rolling(n).std(); zz=(f.c-m)/sd
        d1=f.c.resample("1D").last().dropna()
        er=(d1-d1.shift(20)).abs()/(d1.diff().abs().rolling(20).sum())
        er=er.shift(1).reindex(f.index.normalize()).set_axis(f.index)
        ok=er<er_max
        d=pd.Series(0,index=f.index); d[(zz<-z)&ok]=1; d[(zz>z)&ok]=-1
        x=pd.Series(0,index=f.index); x[zz>=0]=1; x[zz<=0]=-1   # exit long when back to mean, short likewise
        put(b,ent,k,nxt(d)); put(b,exs,k,nxt(x)); put(b,sld,k,nxt(3*a)); put(b,hold,k,nxt(d*0+48))
    return sig

# ---------------- G: turn-of-month (indices, D1)
def G_tom(b,before=2,after=3,stop=3.0):
    sig=empty(b); ent,sld,tpd,hold,exs,trl=sig
    for k,s in enumerate(b.syms):
        f=b.frames[s]; a=atr(f)
        ym=f.index.to_period("M")
        pos=pd.Series(np.arange(len(f)),index=f.index)
        cnt=pos.groupby(ym).transform("count"); idx_in=pos.groupby(ym).cumcount()
        from_end=cnt-idx_in   # 1 = last trading day
        e=pd.Series(0,index=f.index); e[from_end==before]=1     # enter at open of the 'before'-th last day
        put(b,ent,k,e); put(b,sld,k,nxt(stop*a)); put(b,hold,k,e*0+(before+after))
    return sig

# ---------------- H: RSI(2) pullback in uptrend (indices, D1, long only)
def rsi(c,n):
    d=c.diff(); up=d.clip(lower=0).ewm(alpha=1/n,adjust=False).mean(); dn=(-d.clip(upper=0)).ewm(alpha=1/n,adjust=False).mean()
    return 100-100/(1+up/dn)
def H_rsi2(b,thr=10,exit_ma=5,stop=3.0):
    sig=empty(b); ent,sld,tpd,hold,exs,trl=sig
    for k,s in enumerate(b.syms):
        f=b.frames[s]; a=atr(f); r=rsi(f.c,2); ma=f.c.rolling(200).mean(); em=f.c.rolling(exit_ma).mean()
        d=pd.Series(0,index=f.index); d[(r<thr)&(f.c>ma)]=1
        x=pd.Series(0,index=f.index); x[f.c>em]=1
        put(b,ent,k,nxt(d)); put(b,exs,k,nxt(x)); put(b,sld,k,nxt(stop*a)); put(b,hold,k,nxt(d*0+10))
    return sig

# ---------------- I: crypto D1 trend, long only, exit below SMA
def I_crypto(b,N=50,stop=4.0):
    sig=empty(b); ent,sld,tpd,hold,exs,trl=sig
    for k,s in enumerate(b.syms):
        f=b.frames[s]; a=atr(f); m=f.c.rolling(N).mean()
        above=(f.c>m).astype(int); cr=above.diff().fillna(0)
        d=pd.Series(0,index=f.index); d[cr>0]=1
        x=pd.Series(0,index=f.index); x[cr<0]=1
        put(b,ent,k,nxt(d)); put(b,exs,k,nxt(x)); put(b,sld,k,nxt(stop*a))
    return sig

# ---------------- J: slow time-series momentum (sign of L-day return, checked weekly), long/short, wide stop
def J_tsmom_slow(b,L=126,stop=5.0):
    sig=empty(b); ent,sld,tpd,hold,exs,trl=sig
    for k,s in enumerate(b.syms):
        f=b.frames[s]; a=atr(f)
        sg=np.sign(f.c/f.c.shift(L)-1)
        wk=f.index.to_period("W")
        last_of_week=pd.Series(f.index,index=f.index).groupby(wk).transform("max")==f.index
        sw=sg.where(last_of_week).ffill()
        ch=sw.diff().fillna(0)!=0
        d=pd.Series(0,index=f.index); d[ch&(sw>0)]=1; d[ch&(sw<0)]=-1
        x=pd.Series(0,index=f.index); x[ch&(sw<0)]=1; x[ch&(sw>0)]=-1
        put(b,ent,k,nxt(d)); put(b,exs,k,nxt(x)); put(b,sld,k,nxt(stop*a))
    return sig

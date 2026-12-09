"""Python/numba port of LejonMultiEA.mq5 1.00 (entry/exit/risk logic) for bar-based backtesting.
Bars: M15 bid OHLC on a common server-time grid. See README for approximations."""
import numpy as np, numba as nb

SYMS = ["XAUUSD","GER40","NAS100","EURGBP","NZDUSD","USDSGD","BTCUSD","DOGEUSD","ADAUSD"]
CRYPTO = np.array([0,0,0,0,0,0,1,1,1],dtype=np.int64)
# Cost ESTIMATES (Fusion Markets, Zero account assumed because the EA defaults to 2.25 commission/side).
# spread: absolute price units, or fraction of price when SPREAD_PCT=1
SPREAD     = np.array([0.15, 1.2, 1.2, 0.00004, 0.00004, 0.00015, 0.0006, 0.0015, 0.0015])
SPREAD_PCT = np.array([0,0,0,0,0,0,1,1,1],dtype=np.int64)
# commission per side in price units per unit (2.25 USD/side per lot -> per unit), only forex+metals (DetectCommission)
COMM_SIDE  = np.array([2.25/100, 0, 0, 2.25/1.27/100000, 2.25/100000, 2.25*1.33/100000, 0,0,0])

NORMAL = dict(fast=50, slow=200, slope=3, don=20, buf=0.0, atrp=14, atravg=100, maxatrratio=3.0,
              maxsigbar=2.5, maxdistema=3.0, window=5, maxspreadpct=10.0, risk=0.25, dailyloss=3.0,
              maxopen=6, maxperday=20, sl=2.0, tp=3.0, be=True, ber=1.0, belock=0.1, trail=True,
              trailstart=1.5, trailatr=2.0, cooldown=4, fridaystop=21)
AKTIV = dict(NORMAL, slope=1, don=10, maxsigbar=4.0, maxdistema=5.0, window=14, maxspreadpct=15.0,
             maxopen=10, maxperday=50, cooldown=1, fridaystop=-1)

def load(path="bars_m15.npz"):
    z=np.load(path)
    O,H,L,C,t=z["O"],z["H"],z["L"],z["C"],z["t"]
    return O,H,L,C,t

def ema(x,n):
    a=2.0/(n+1); out=np.empty_like(x); out[0]=x[0]
    for i in range(1,len(x)): out[i]=a*x[i]+(1-a)*out[i-1]
    return out
ema=nb.njit(cache=True)(ema)

@nb.njit(cache=True)
def sma(x,n):
    out=np.full_like(x,np.nan); s=0.0
    for i in range(len(x)):
        s+=x[i]
        if i>=n: s-=x[i-n]
        if i>=n-1: out[i]=s/n
    return out

class Data:
    """compressed per-symbol series + mapping to global grid"""
    def __init__(self,O,H,L,C,t):
        S,T=O.shape; self.S,self.T=S,T; self.t=t
        valid=~np.isnan(O); self.pos=np.full((S,T),-1,np.int64)
        n=valid.sum(1); N=n.max(); self.n=n
        self.o=np.zeros((S,N)); self.h=self.o.copy(); self.l=self.o.copy(); self.c=self.o.copy()
        self.tt=np.zeros((S,N),np.int64)
        for s in range(S):
            idx=np.where(valid[s])[0]; k=len(idx)
            self.pos[s,idx]=np.arange(k)
            self.o[s,:k],self.h[s,:k],self.l[s,:k],self.c[s,:k]=O[s,idx],H[s,idx],L[s,idx],C[s,idx]
            self.tt[s,:k]=t[idx]
        tm=t  # minutes since epoch (server time)
        days=tm//1440; self.dayk=days.astype(np.int64)
        self.dow=((days+4)%7).astype(np.int64)  # 1970-01-01 was Thursday(4); 0=Sunday
        self.mod=(tm%1440).astype(np.int64)
        self._ind={}
    def indicators(self,fast,slow,atrp):
        key=(fast,slow,atrp)
        if key in self._ind: return self._ind[key]
        S,N=self.o.shape; F=np.zeros((S,N)); SL=F.copy(); A=F.copy()
        for s in range(S):
            k=self.n[s]; c=self.c[s,:k]; h=self.h[s,:k]; l=self.l[s,:k]
            F[s,:k]=ema(c,fast); SL[s,:k]=ema(c,slow)
            pc=np.concatenate(([c[0]],c[:-1])); tr=np.maximum(h,pc)-np.minimum(l,pc)
            A[s,:k]=sma(tr,atrp)
        self._ind[key]=(F,SL,A); return F,SL,A

@nb.njit(cache=True)
def signals(o,h,l,c,n,F,SLW,A,slope,don,buf,atravg,maxatrratio,maxsigbar,maxdistema,slow):
    S,N=o.shape; sig=np.zeros((S,N),np.int8)
    need=max(slow,atravg)+don+slope+10
    for s in range(S):
        acc=0.0
        for j in range(n[s]):
            if j<need: continue
            atr=A[s,j]
            if not atr>0: continue
            avg=0.0
            for k in range(atravg): avg+=A[s,j-k]
            avg/=atravg
            hi=h[s,j-1]; lo=l[s,j-1]
            for k in range(2,don+1):
                if h[s,j-k]>hi: hi=h[s,j-k]
                if l[s,j-k]<lo: lo=l[s,j-k]
            c1=c[s,j]; r1=h[s,j]-l[s,j]
            up=F[s,j]>SLW[s,j] and c1>SLW[s,j] and F[s,j]>F[s,j-slope]
            dn=F[s,j]<SLW[s,j] and c1<SLW[s,j] and F[s,j]<F[s,j-slope]
            if not up and not dn: continue
            if maxatrratio>0 and atr>maxatrratio*avg: continue
            b=max(0.0,buf)*atr
            if up:
                if c1<=hi+b: continue
            else:
                if c1>=lo-b: continue
            if maxsigbar>0 and r1>maxsigbar*atr: continue
            if maxdistema>0 and abs(c1-F[s,j])>maxdistema*atr: continue
            sig[s,j]=1 if up else -1
    return sig

@nb.njit(cache=True)
def run(pos,o,h,l,c,A,sig,dayk,dow,mod,tgrid,crypto,spread,spct,comm,
        risk,dailyloss,maxopen,maxperday,slm,tpm,be,ber,belock,trail,trailstart,trailatr,
        cooldown,window,fridaystop,maxspreadpct,start_bal,t_from,t_to,tpfirst=False):
    S,T=pos.shape
    bal=start_bal
    op=np.zeros(S,np.int8); ent=np.zeros(S); sl=np.zeros(S); tp=np.zeros(S); units=np.zeros(S)
    R0=np.zeros(S); tin=np.zeros(S,np.int64); lastexit=np.full(S,-10**12,np.int64)
    maxtr=400000
    tr_sym=np.zeros(maxtr,np.int64); tr_dir=np.zeros(maxtr,np.int64); tr_in=np.zeros(maxtr,np.int64)
    tr_out=np.zeros(maxtr,np.int64); tr_pnl=np.zeros(maxtr); tr_r=np.zeros(maxtr); tr_reason=np.zeros(maxtr,np.int64)
    ntr=0
    eq=np.full(T,np.nan)
    curday=-1; daystart=bal; realized=0.0; ntoday=0; hit=False; floating=0.0
    for t in range(t_from,t_to):
        T0=tgrid[t]
        if dayk[t]!=curday:
            curday=dayk[t]; daystart=bal+floating; realized=0.0; ntoday=0; hit=False
        # ---- entries at bar open
        for s in range(S):
            j=pos[s,t]
            if j<1: continue
            d=sig[s,j-1]
            if d==0: continue
            if hit: continue
            if maxperday>0 and ntoday>=maxperday: continue
            if crypto[s]==0 and (dow[t]==0 or dow[t]==6): continue
            if crypto[s]==0 and fridaystop>=0 and dow[t]==5 and mod[t]>=fridaystop*60: continue
            m=mod[t]
            if m>=23*60+45 or m<75: continue
            atr=A[s,j-1]
            px=o[s,j]
            spr=spread[s]*px if spct[s]==1 else spread[s]
            if maxspreadpct>0 and spr>atr*maxspreadpct/100.0: continue
            if op[s]!=0: continue
            nopen=0
            for q in range(S):
                if op[q]!=0: nopen+=1
            if nopen>=maxopen: continue
            if cooldown>0 and (T0+window-1)-lastexit[s] < cooldown*15: continue
            sld=slm*atr; tpd=tpm*atr
            if sld<spr+1e-12: sld=spr
            if tpd<spr+1e-12: tpd=spr
            entry=px+spr if d>0 else px
            eqnow=bal+floating
            riskm=min(bal,eqnow)*risk/100.0
            u=riskm/(sld+2*comm[s])
            op[s]=d; ent[s]=entry; units[s]=u; R0[s]=sld; tin[s]=T0
            sl[s]=entry-sld if d>0 else entry+sld
            tp[s]=entry+tpd if d>0 else entry-tpd
            cst=u*comm[s]; bal-=cst; realized-=cst
            ntoday+=1
        # ---- exits / management during bar
        floating=0.0
        for s in range(S):
            if op[s]==0: continue
            j=pos[s,t]
            if j<0:
                continue
            px_o=o[s,j]; px_h=h[s,j]; px_l=l[s,j]; px_c=c[s,j]
            spr=spread[s]*px_c if spct[s]==1 else spread[s]
            d=op[s]; ex=0.0; why=0
            if d>0:
                if px_o<=sl[s]: ex=px_o; why=1
                elif px_o>=tp[s]: ex=px_o; why=2
                elif tpfirst and px_h>=tp[s]: ex=tp[s]; why=2
                elif px_l<=sl[s]: ex=sl[s]; why=1
                elif px_h>=tp[s]: ex=tp[s]; why=2
            else:
                ao=px_o+spr; ah=px_h+spr; al=px_l+spr
                if ao>=sl[s]: ex=ao; why=1
                elif ao<=tp[s]: ex=ao; why=2
                elif tpfirst and al<=tp[s]: ex=tp[s]; why=2
                elif ah>=sl[s]: ex=sl[s]; why=1
                elif al<=tp[s]: ex=tp[s]; why=2
            if why>0:
                pnl=units[s]*(ex-ent[s])*d - units[s]*comm[s]
                bal+=pnl; realized+=pnl
                if ntr<maxtr:
                    tr_sym[ntr]=s; tr_dir[ntr]=d; tr_in[ntr]=tin[s]; tr_out[ntr]=T0+7
                    tr_pnl[ntr]=pnl - units[s]*comm[s]; tr_r[ntr]=(ex-ent[s])*d/R0[s]; tr_reason[ntr]=why; ntr+=1
                op[s]=0; lastexit[s]=T0+7
                continue
            # break-even / trailing on the bar's favourable extreme (effective from next bar)
            ir=R0[s]
            curx=px_h if d>0 else px_l+spr
            gain=(curx-ent[s])*d
            nsl=sl[s]
            if be and gain>=ber*ir:
                b=ent[s]+d*belock*ir
                if (d>0 and b>nsl) or (d<0 and b<nsl): nsl=b
            if trail and gain>=trailstart*ir and j>=1:
                tv=curx-d*trailatr*A[s,j-1]
                if (d>0 and tv>nsl) or (d<0 and tv<nsl): nsl=tv
            if abs(nsl-sl[s])>=0.05*ir and ((d>0 and nsl>sl[s] and px_c-nsl>spr) or (d<0 and nsl<sl[s] and nsl-(px_c+spr)>spr)):
                sl[s]=nsl
        # floating at close (uses last known close for symbols without a bar now)
        for s in range(S):
            if op[s]==0: continue
            j=pos[s,t]
            if j<0:
                # find last bar
                jj=-1
                for k in range(t,-1,-1):
                    if pos[s,k]>=0:
                        jj=pos[s,k]; break
                if jj<0: continue
                cc=c[s,jj]
            else:
                cc=c[s,j]
            spr=spread[s]*cc if spct[s]==1 else spread[s]
            xp=cc if op[s]>0 else cc+spr
            floating+=units[s]*(xp-ent[s])*op[s]
        # daily loss limit
        if not hit and realized+floating <= -daystart*dailyloss/100.0:
            hit=True
            for s in range(S):
                if op[s]==0: continue
                j=pos[s,t]
                jj=j
                if jj<0:
                    for k in range(t,-1,-1):
                        if pos[s,k]>=0:
                            jj=pos[s,k]; break
                cc=c[s,jj]
                spr=spread[s]*cc if spct[s]==1 else spread[s]
                ex=cc if op[s]>0 else cc+spr
                pnl=units[s]*(ex-ent[s])*op[s]-units[s]*comm[s]
                bal+=pnl; realized+=pnl
                if ntr<maxtr:
                    tr_sym[ntr]=s; tr_dir[ntr]=op[s]; tr_in[ntr]=tin[s]; tr_out[ntr]=T0+15
                    tr_pnl[ntr]=pnl-units[s]*comm[s]; tr_r[ntr]=(ex-ent[s])*op[s]/R0[s]; tr_reason[ntr]=3; ntr+=1
                op[s]=0; lastexit[s]=T0+15
            floating=0.0
        eq[t]=bal+floating
    return eq,tr_sym[:ntr],tr_dir[:ntr],tr_in[:ntr],tr_out[:ntr],tr_pnl[:ntr],tr_r[:ntr],tr_reason[:ntr]

def backtest(D,p,t_from=0,t_to=None,sig=None,cost_mult=1.0,start_bal=10000.0,crypto_spread=None,tpfirst=False):
    if t_to is None: t_to=D.T
    F,SLW,A=D.indicators(p["fast"],p["slow"],p["atrp"])
    if sig is None:
        sig=signals(D.o,D.h,D.l,D.c,D.n,F,SLW,A,p["slope"],p["don"],p["buf"],p["atravg"],p["maxatrratio"],
                    p["maxsigbar"],p["maxdistema"],p["slow"])
    spread=SPREAD*cost_mult; comm=COMM_SIDE*cost_mult
    if crypto_spread is not None:
        spread=spread.copy(); spread[6:]=crypto_spread
    r=run(D.pos,D.o,D.h,D.l,D.c,A,sig,D.dayk,D.dow,D.mod,D.t,CRYPTO,spread,SPREAD_PCT,comm,
          p["risk"],p["dailyloss"],p["maxopen"],p["maxperday"],p["sl"],p["tp"],p["be"],p["ber"],p["belock"],
          p["trail"],p["trailstart"],p["trailatr"],p["cooldown"],p["window"],p["fridaystop"],p["maxspreadpct"],
          start_bal,t_from,t_to,tpfirst)
    return r,sig

def metrics(r,start_bal=10000.0):
    eq,sym,d,tin,tout,pnl,rr,why=r
    e=eq[~np.isnan(eq)]
    if len(e)==0: return {}
    e=np.concatenate(([start_bal],e))
    peak=np.maximum.accumulate(e); dd=((peak-e)/peak).max()*100
    gw=pnl[pnl>0].sum(); gl=-pnl[pnl<0].sum()
    return dict(net_pct=(e[-1]/start_bal-1)*100, maxdd_pct=dd, pf=(gw/gl if gl>0 else np.inf),
                trades=len(pnl), winrate=(pnl>0).mean()*100 if len(pnl) else 0, avg_r=rr.mean() if len(rr) else 0)

import numpy as np, pandas as pd
from sim import *
O,H,L,C,t=load(); D=Data(O,H,L,C,t)
END=np.searchsorted(t, pd.Timestamp("2026-11-14").value//60_000_000_000)
for name,p in [("Normal",NORMAL),("Aktiv",AKTIV)]:
    for cm in [1.0,0.0]:
        r,_=backtest(D,p,0,END,cost_mult=cm,tpfirst=True); m=metrics(r)
        print(name,"TP-first (optimistic) costx",cm,{k:round(float(v),2) for k,v in m.items()})

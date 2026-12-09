import numpy as np, pandas as pd
from sim import *
O,H,L,C,t=load()
k=SYMS.index("GER40"); cut=np.searchsorted(t,pd.Timestamp("2023-12-04 01:00").value//60_000_000_000)
f=3.7137
for A in (O,H,L,C): A[k,:cut]*=f
D=Data(O,H,L,C,t)
END=np.searchsorted(t,pd.Timestamp("2026-11-14").value//60_000_000_000); OOS=np.searchsorted(t,pd.Timestamp("2025-11-14").value//60_000_000_000)
for n,p in [("Normal",NORMAL),("Aktiv",AKTIV)]:
    for lab,a,b in [("IS",0,OOS),("OOS",OOS,END)]:
        r,_=backtest(D,p,a,b); print(n,lab,{q:round(float(v),2) for q,v in metrics(r).items()})

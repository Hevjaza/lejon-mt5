import numpy as np, pandas as pd, time
from sim import *
O,H,L,C,t=load(); D=Data(O,H,L,C,t)
tg=pd.to_datetime(t,unit="m")
END=np.searchsorted(t, pd.Timestamp("2026-11-14").value//60_000_000_000)
OOS=np.searchsorted(t, pd.Timestamp("2025-11-14").value//60_000_000_000)
for name,p in [("Normal",NORMAL),("Aktiv",AKTIV)]:
    t0=time.time()
    for lab,a,b in [("IS 2021-01..2025-11",0,OOS),("OOS 2025-11..2026-11",OOS,END)]:
        r,sig=backtest(D,p,a,b); m=metrics(r)
        print(name,lab,{k:round(v,2) for k,v in m.items()}, f"{time.time()-t0:.1f}s")
    sy=r[1]; pn=r[5]
    print("  OOS per symbol:", {SYMS[s]:(int((sy==s).sum()), round(pn[sy==s].sum(),0)) for s in range(9)})

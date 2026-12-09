import numpy as np, pandas as pd
from sim import *
O,H,L,C,t=load(); D=Data(O,H,L,C,t)
END=np.searchsorted(t, pd.Timestamp("2026-11-14").value//60_000_000_000)
for name,p in [("Normal",NORMAL),("Aktiv",AKTIV)]:
  for cm in [0.0,1.0]:
    r,sig=backtest(D,p,0,END,cost_mult=cm); m=metrics(r)
    rr=r[6]; why=r[7]
    print(name,"costx",cm,{k:round(float(v),2) for k,v in m.items()}, "reasons", {w:(int((why==w).sum()),round(float(rr[why==w].mean()),2)) for w in [1,2,3]})
  # R distribution
  print("  R hist:", np.histogram(np.clip(rr,-1.5,3.5),bins=[-1.5,-0.9,-0.1,0.05,0.2,1,2,3,3.5])[0])
# sample trade
r,sig=backtest(D,NORMAL,0,END)
i=100; s=r[1][i]
print(SYMS[s], r[2][i], pd.to_datetime(r[3][i],unit="m"), pd.to_datetime(r[4][i],unit="m"), r[6][i], r[7][i])

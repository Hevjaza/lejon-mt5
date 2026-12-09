import numpy as np, pandas as pd
from research import *
spec=IDEAS["G_turn_of_month"]; b=Book(spec["syms"],spec["rule"]); i0,i1=b.ti(IS0),b.ti(IS1)
sig=spec["f"](b,**spec["center"])
r=b.run(sig,i0,i1); k=np.argmax(r[6]); s=r[1][k]; print(b.syms[s], pd.to_datetime(r[3][k],unit="m"), pd.to_datetime(r[4][k],unit="m"), r[6][k], r[5][k])
f=b.frames[b.syms[s]]; t=pd.to_datetime(r[3][k],unit="m"); print(f.loc[t-pd.Timedelta(days=6):t+pd.Timedelta(days=8)])
print("sld at entry", sig[1][s][b.idx.get_loc(t)])

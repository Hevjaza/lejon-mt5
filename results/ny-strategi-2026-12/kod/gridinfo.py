import pandas as pd, numpy as np
from research import *
rows=[]
for n,spec in IDEAS.items():
    b=Book(spec["syms"],spec["rule"]); i0,i1=b.ti(IS0),b.ti(IS1)
    for p in combos(spec["grid"]):
        m=metrics(b.run(spec["f"](b,**p),i0,i1)); rows.append(dict(idea=n,params=str(p),**m))
g=pd.DataFrame(rows); g.to_csv("ideas_grid_IS.csv",index=False)
s=g.groupby("idea").agg(kombinationer=("pf","size"),andel_PF_over_1=("pf",lambda x:(x>1).mean()),andel_klarar_G1=("pf",lambda x:0),median_PF=("pf","median"),max_PF=("pf","max"))
s["andel_klarar_G1"]=g.assign(ok=(g.pf>1.2)&(g.trades>=100)&(g.maxdd_pct<=20)).groupby("idea").ok.mean()
s.round(2).to_csv("ideas_grid_IS_summary.csv"); print(s.round(2).to_string())

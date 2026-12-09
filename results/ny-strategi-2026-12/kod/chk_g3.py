import numpy as np
from research import *
for name in ["G_turn_of_month","H_rsi2_idx"]:
    spec=IDEAS[name]; b=Book(spec["syms"],spec["rule"]); i0,i1=b.ti(IS0),b.ti(IS1)
    sig=spec["f"](b,**spec["center"]); rng=np.random.default_rng(1)
    m=metrics(b.run(sig,i0,i1)); print(name,"real",round(m["pf"],2),m["trades"])
    out=[]
    for k in range(200):
        mm=metrics(b.run(random_entries(b,sig,i0,i1,rng),i0,i1)); out.append((mm["pf"],mm["trades"]))
    o=np.array(out); print(" rand trades median",np.median(o[:,1]),"pf pct 50/90/95",np.percentile(o[:,0],[50,90,95]).round(2), "p",(o[:,0]>=m["pf"]).mean())

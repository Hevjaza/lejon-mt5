exec(open("/workspace/lejon-exits/exits.py").read().split("N=dict(NORMAL)")[0])
import pandas as pd
A=dict(AKTIV)
V={"A0 Aktiv nu":A,
 "A1 Aktiv SL2 TP4 utan BE/trail":dict(A,be=False,trail=False,tp=4.0),
 "A2 Aktiv SL2 TP6 trail fr 2R":dict(A,be=False,trail=True,trailstart=2.0,trailatr=3.0,tp=6.0),
 "A3 Aktiv SL1.5 TP3 BE1.5R+0.3":dict(A,sl=1.5,tp=3.0,ber=1.5,belock=0.3,trail=False),
 "A4 Aktiv SL3 TP6 utan BE/trail":dict(A,be=False,trail=False,sl=3.0,tp=6.0),
 "A5 Aktiv SL1 TP3 (3:1) utan BE":dict(A,be=False,trail=False,sl=1.0,tp=3.0),
 "N5 Normal SL2 TP6 trail fr 2R":dict(NORMAL,be=False,trail=True,trailstart=2.0,trailatr=3.0,tp=6.0),
 "N1.5 Normal BE1.5R+0.3 TP4":dict(NORMAL,ber=1.5,belock=0.3,trail=False,tp=4.0)}
rows=[]
for name,p in V.items():
    for lab,a,b in [("IS",0,OOS),("OOS",OOS,END)]:
        r,_=backtest(D,p,a,b); s=stats(r,a); s.update(variant=name,period=lab); rows.append(s)
df=pd.DataFrame(rows); df.to_csv("/workspace/lejon-exits/active_results.csv",index=False)
pd.set_option("display.width",250)
print(df[["variant","period","trades","win","avgW_R","avgL_R","exp_R","pf","net","dd","winsBE<=0.3R"]].to_string(index=False))

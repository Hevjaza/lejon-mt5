"""HistData GRXEUR before 2023-12-04 is at Euro Stoxx 50 level (~3.4k-4.4k), not DAX (~12-16k).
We keep it as a European-index proxy but rescale it by the splice ratio so that there is no price jump
and so that point-based spreads are comparable. Documented in README."""
import pandas as pd
d=pd.read_pickle("m15/GER40.pkl")
if d.c.max()/d.c.min()>3:
    cut=pd.Timestamp("2023-12-04 01:00")
    prev=d.loc[:cut-pd.Timedelta(minutes=15)].c.iloc[-1]; nxt=d.loc[cut:].o.iloc[0]
    k=nxt/prev; d.loc[:cut-pd.Timedelta(minutes=15),["o","h","l","c"]]*=k
    d.to_pickle("m15/GER40.pkl"); print("rescaled factor",round(k,4))

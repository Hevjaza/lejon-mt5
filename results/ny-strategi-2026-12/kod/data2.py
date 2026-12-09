"""Build per-symbol M15 frames (server time = New York + 7h) for the extended universe and save to parquet-like pickles."""
import numpy as np, pandas as pd, json, os, sys
sys.path.insert(0,".")
from prep import load_hd, load_bn, m15, to_server
HD = {"XAUUSD":"XAUUSD","XAGUSD":"XAGUSD","GER40":"GRXEUR","NAS100":"NSXUSD","SPX500":"SPXUSD",
      "EURGBP":"EURGBP","NZDUSD":"NZDUSD","USDSGD":"USDSGD","EURUSD":"EURUSD","GBPUSD":"GBPUSD",
      "USDJPY":"USDJPY","AUDUSD":"AUDUSD","USDCAD":"USDCAD"}
BN = {"BTCUSD":"BTCUSDT","DOGEUSD":"DOGEUSDT","ADAUSD":"ADAUSDT"}
os.makedirs("m15",exist_ok=True)
for s,p in list(HD.items())+list(BN.items()):
    f=f"m15/{s}.pkl"
    if os.path.exists(f): continue
    import glob
    if s in HD and len(glob.glob(f"raw/hd_{p}_*.zip"))<16: print("skip",s); continue
    d = m15(load_hd(p)) if s in HD else m15(load_bn(p))
    d=d[(d.index>="2021-01-01")&(d.index<"2026-12-01")]
    d.to_pickle(f); print(s,len(d),d.index[0],d.index[-1],flush=True)
# XPTUSD: Yahoo PL=F daily futures (proxy), D1 only
j=json.load(open("raw/yahoo_PLF_d1.json"))["chart"]["result"][0]
q=j["indicators"]["quote"][0]
d=pd.DataFrame({"o":q["open"],"h":q["high"],"l":q["low"],"c":q["close"]},
               index=pd.to_datetime(j["timestamp"],unit="s").normalize()).dropna()
d=d[~d.index.duplicated()]; d.to_pickle("m15/XPTUSD_D1.pkl"); print("XPTUSD D1",len(d))

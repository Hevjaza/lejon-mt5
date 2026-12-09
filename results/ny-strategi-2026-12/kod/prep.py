"""Build M15 bid bars in Fusion Markets server time (New York time + 7h, i.e. GMT+2/+3)
for the Lejon Multi basket from public data:
  HistData.com M1 (EST without DST) for XAUUSD, EURGBP, NZDUSD, USDSGD, GRXEUR(=GER40), NSXUSD(=NAS100)
  Binance spot 15m (UTC) for BTCUSDT, DOGEUSDT, ADAUSDT (as proxy for Fusion BTCUSD/DOGEUSD/ADAUSD CFDs)
XPTUSD: no free source reachable -> left out.
"""
import glob, zipfile, io, numpy as np, pandas as pd
START = pd.Timestamp("2021-01-01"); END = pd.Timestamp("2026-12-01")
HD = {"XAUUSD":"XAUUSD","GER40":"GRXEUR","NAS100":"NSXUSD","EURGBP":"EURGBP","NZDUSD":"NZDUSD","USDSGD":"USDSGD"}
BN = {"BTCUSD":"BTCUSDT","DOGEUSD":"DOGEUSDT","ADAUSD":"ADAUSDT"}
ORDER = ["XAUUSD","GER40","NAS100","EURGBP","NZDUSD","USDSGD","BTCUSD","DOGEUSD","ADAUSD"]  # InpSymbols order minus XPTUSD

def to_server(utc_index):
    ny = utc_index.tz_localize("UTC").tz_convert("America/New_York").tz_localize(None)
    return ny + pd.Timedelta(hours=7)

def load_hd(p):
    frames=[]
    for f in sorted(glob.glob(f"raw/hd_{p}_*.zip")):
        z=zipfile.ZipFile(f); n=[x for x in z.namelist() if x.endswith(".csv")][0]
        d=pd.read_csv(z.open(n),sep=";",header=None,names=["t","o","h","l","c","v"])
        frames.append(d)
    d=pd.concat(frames)
    t=pd.to_datetime(d.t,format="%Y%m%d %H%M%S")+pd.Timedelta(hours=5)  # EST(no DST) -> UTC
    d.index=to_server(pd.DatetimeIndex(t)); d=d[~d.index.duplicated()].sort_index()
    return d[["o","h","l","c"]]

def load_bn(s):
    frames=[]
    for f in sorted(glob.glob(f"raw/bn_{s}-15m-*.zip")):
        z=zipfile.ZipFile(f); d=pd.read_csv(z.open(z.namelist()[0]),header=None)
        frames.append(d.iloc[:,:5])
    d=pd.concat(frames); d.columns=["t","o","h","l","c"]
    ts=d.t.values.astype(np.int64); ts=np.where(ts>1e14, ts//1000, ts)
    d.index=to_server(pd.DatetimeIndex(pd.to_datetime(ts,unit="ms")))
    d=d[~d.index.duplicated()].sort_index()
    return d[["o","h","l","c"]]

def m15(d):
    r=d.resample("15min",label="left",closed="left").agg({"o":"first","h":"max","l":"min","c":"last"}).dropna()
    return r

if __name__=='__main__':
    grid=pd.date_range(START,END,freq="15min",inclusive="left")
    O=np.full((len(ORDER),len(grid)),np.nan); H=O.copy(); L=O.copy(); C=O.copy()
    for k,s in enumerate(ORDER):
        d = m15(load_hd(HD[s])) if s in HD else m15(load_bn(BN[s]))
        d=d.reindex(grid)
        O[k],H[k],L[k],C[k]=d.o.values,d.h.values,d.l.values,d.c.values
        v=~np.isnan(O[k]); print(s, v.sum(), grid[v][0] if v.any() else None, grid[v][-1] if v.any() else None)
    np.savez_compressed("bars_m15.npz",O=O,H=H,L=L,C=C,t=grid.values.astype("datetime64[m]").astype(np.int64),syms=np.array(ORDER))

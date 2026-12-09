# Lejon Multi – robusthetstest ("var det bara tur?") – 2026-12-09

**Kort svar:** Ingen av versionerna klarar testet. Båda förlorar pengar i alla år 2021–2026, både i
"gammal" data och de senaste 12 månaderna, med nästan alla inställningar vi provade, och de gör det
sämre än slumpmässiga köp/sälj med samma stopp och mål. **Rekommendation: inte live i januari.**
Låt dem gärna gå vidare på demo, men strategin behöver göras om innan riktiga pengar.

## Metod
MT5-datorn (LAPTOP-SESSSK3I) var offline, och demoterminalen fick inte störas. Därför portades EA:ns
logik (LejonMultiEA.mq5 1.00) till Python/numba (`kod/sim.py`) och kördes på offentlig historik:

* **Data:** HistData.com M1 (bud) för XAUUSD, EURGBP, NZDUSD, USDSGD, GER40 (GRXEUR) och NAS100 (NSXUSD),
  2021-01-04 – 2026-11-13. Binance spot 15m (BTCUSDT, DOGEUSDT, ADAUSDT) som ersättning för Fusions
  kryptokurser. Allt omräknat till M15 i Fusions servertid (New York + 7 h).
* **XPTUSD saknas** (ingen fri källa gick att hämta, Dukascopy svarade 503). Korgen har alltså 9 av 10 symboler.
* **Logik som följer EA:n:** EMA 50/200 + lutning, Donchian-utbrott på stängt ljus, ATR(14, SMA)-filter
  (ATR-kvot 3, signalljus, avstånd till EMA), spread i % av ATR, en affär per symbol, max öppna totalt,
  max affärer per dag, cooldown, rollover-paus 23:45–01:15, fredagsstopp (ej krypto), helgstopp (ej krypto),
  SL 2×ATR, TP 3×ATR, break-even vid 1R (+0,1R), trailing från 1,5R (2×ATR), risk 0,25 % av min(saldo, kapital)
  inkl. kommission, daglig förlustgräns 3 % (stänger allt). Normal = standardinställningar (magic 280101),
  Aktiv = preset LejonMulti_Aktiv.set (magic 280102).
* **Kostnader (UPPSKATTNINGAR, inte uppmätta från Fusion):** Zero-konto antaget. Spread XAUUSD 0,15; GER40 1,2 p;
  NAS100 1,2 p; EURGBP 0,4 pip; NZDUSD 0,4 pip; USDSGD 1,5 pip; BTC 0,06 %; DOGE/ADA 0,15 %. Kommission
  2,25 USD/sida/lot på valutor och guld. Swap/finansiering ingår inte. Känslighet testad med kostnad ×0, ×0,5, ×1,5, ×2.
* **Startkapital** 10 000 (bara för procent; resultaten anges i %).

### Begränsningar (ärligt)
* Bar-baserad simulering på M15 OHLC, inte tick. Om SL och TP nås i samma ljus antas SL först (försiktigt);
  testat även med TP först (optimistiskt) – fortfarande förlust (`results_optimistic.txt`).
* Break-even/trailing flyttas med ljusets topp/botten och gäller från nästa ljus.
* Fast spread, ingen spreadvidgning, ingen slippage, ingen swap, ingen lot-avrundning/minsta lot, ingen marginalkontroll.
* Ingångsfönstret (EntryWindow) kan bara modelleras grovt på M15-data (påverkar i praktiken bara cooldown).
* Kryptopriser från Binance spot, inte Fusions CFD-flöde. HistData-index kan ha andra handelstider än Fusion.
* (d) Jämförelse med de riktiga demoresultaten kunde **inte** göras: datorn var offline. Görs när den är online (bara läsning).

## Resultat – standardinställningar
| Version | Period | Netto | Max drawdown | Profit factor | Affärer |
|---|---|---|---|---|---|
| Normal | In-sample 2021-01 – 2025-11-13 | −60,2 % | 62,5 % | 0,84 | 4 897 |
| Normal | Out-of-sample 2025-11-14 – 2026-11-13 | −17,7 % | 20,9 % | 0,86 | 1 053 |
| Aktiv | In-sample 2021-01 – 2025-11-13 | −97,2 % | 97,4 % | 0,84 | 17 905 |
| Aktiv | Out-of-sample 2025-11-14 – 2026-11-13 | −39,1 % | 43,2 % | 0,89 | 3 481 |

Per år (Normal / Aktiv netto): 2021 −32,9 / −65,7 · 2022 −17,9 / −56,1 · 2023 −18,9 / −50,1 ·
2024 −12,0 / −47,8 · 2025 +0,2 / −33,1 · 2026 (t.o.m. 13 nov) −16,7 / −34,4 %.

Även **helt utan kostnader** är profit factor under 1 (Normal 0,92, Aktiv 0,97): signalen själv har ingen fördel i den här datan.

## Parametersvep (stabil platå eller tursam topp?)
* Normal: 540 kombinationer (Donchian 10–40 × signalljus-filter × EMA-avstånd × max öppna). **0** med PF > 1 in-sample,
  5 med PF > 1 out-of-sample (högst 1,02), **0** som är positiva i båda. Median-PF 0,85 / 0,92.
* Aktiv: 450 kombinationer (Donchian 5–20 …). **0** med PF > 1 i någon period. Median-PF 0,84 / 0,88.
* Enstaka ändringar (cooldown, lutning, SL, TP, spreadfilter, ATR-period, snabb EMA, trailing): alla negativa.
* Slutsats: det finns en stabil "platå", men den ligger på **förlust**, inte vinst.

## Slumptest (permutation)
Signalerna flyttades till slumpmässiga ljus (samma antal och riktning per symbol), 300 gånger per version.
Riktiga PF: Normal 0,84, Aktiv 0,84. Slumpens median-PF: 0,91 resp. 0,88 (5–95 %: 0,87–0,94 resp. 0,86–0,91).
p ≈ 0,99: de riktiga signalerna är **sämre** än slump.

## Bedömning
| Version | Bedömning |
|---|---|
| Normal (280101) | **Avvisa för live** i nuvarande form. Fortsätt gärna demo för att jämföra med testet. |
| Aktiv (280102) | **Avvisa för live.** Fler affärer = mer kostnader, förlorar snabbare. |

## Filer
* `kod/` – nedladdning (`dl_*.sh`), dataförberedelse (`prep.py`), simulator (`sim.py`), experiment (`experiments.py`, `optimistic.py`, `diag.py`, `base.py`).
* `results_basic.csv` – IS/OOS, per år, per symbol, lång/kort, kostnadskänslighet.
* `results_sweep.csv` – alla svep. `results_permutation.csv` – slumptestet. `experiments.log` – full utskrift.
* Rådata laddas ner igen med skripten (inte incheckad).

Inte finansiell rådgivning. Historiska tester garanterar inget.

## Tillägg (samma dag)
GER40-datan från HistData före 2023-12-01 visade sig ligga på Euro Stoxx 50-nivå. Omkörning med rättad (omskalad) data:
Normal IS −63,3 % (PF 0,84, 5 242 affärer), Aktiv IS −97,5 % (PF 0,84, 18 628 affärer); OOS oförändrat. Slutsatsen gäller fortfarande.
Se `../ny-strategi-2026-12/`.

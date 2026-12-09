# Ny strategi till Lejon – 10 idéer, 4 grindar – 2026-12-09

**Kort svar:** Ingen av de 10 idéerna klarade alla grindar. Därför finns **ingen ny EA** den här gången.
Vi sänkte inte kraven för att få fram en vinnare. Två idéer (RSI2-studs i index och krypto-trend) kom längst
men klarade inte slumptestet: deras resultat går inte att skilja från tur.

## Upplägg
* Samma motor och kostnadsmodell som robusthetstestet (Python/numba, M15-data i Fusions servertid = New York + 7 h),
  nu som en generell motor (`kod/engine2.py`) för valfri tidsram (M15, H1, H4, D1).
* Risk 0,25 % per affär (inkl. kommission), daglig förlustgräns 3 %, en position per symbol.
* **Kostnader (UPPSKATTNINGAR, Fusion Zero-konto):** spread + 2,25 USD/sida/lot på valutor och metaller, plus
  finansiering per natt: index 5 %/år lång, 1 %/år kort; metaller 4 %/1 %; valutor 1 %; krypto 15 %/år.
* **In-sample (IS):** 2021-01-01 – 2025-11-13. **Out-of-sample (OOS):** 2025-11-14 – 2026-11-13. OOS användes aldrig för att välja.
* **Symboler:** XAUUSD, XAGUSD, GER40, NAS100, SPX500, EURGBP, NZDUSD, USDSGD, EURUSD, GBPUSD, AUDUSD, USDCAD,
  USDJPY (HistData M1), BTC/DOGE/ADA (Binance spot som ersättning). **XPTUSD:** Dukascopy svarade fortfarande 503
  och stooq kräver webbläsarkontroll; därför användes Yahoo **PL=F (platinaterminer, dagsdata)** som ersättning, bara i D1-idéerna.

## Grindar (i ordning, bestämda innan testet)
1. **G1 (IS, mittparametrar som bestämts i förväg):** PF > 1,2 efter kostnader, minst 100 affärer, max drawdown ≤ 20 %.
2. **G2 platå:** minst 70 % av parameternätet har PF > 1 i IS och alla närmaste grannar till mittvärdet har PF > 1.
3. **G3 slumptest (IS):** samma antal ingångar flyttas till slumpmässiga ljus (samma riktning, stopp och utgångar), 500 gånger;
   den riktiga PF måste slå minst 95 % (p ≤ 0,05).
4. **G4:** walk-forward (2 års träning / 3 mån test, 2023-01 – 2025-11) och OOS-året med mittparametrarna: lönsam efter kostnad,
   och PF ≥ 1 med dubbla kostnader.

## Idéerna och var de dog
| # | Idé | Tidsram | Varför den borde fungera | IS PF | IS netto | IS max DD | Affärer | Dog vid |
|---|---|---|---|---|---|---|---|---|
| A | Donchian-utbrott 55 d + ATR-släpstopp, alla symboler | D1 | Tidsseriemomentum över tillgångsslag | 0,83 | −7,7 % | 13,6 % | 494 | G1 |
| B | EMA 20/100-korsning, alla symboler | H4 | Trendpremie på dagar–veckor | 1,10 | +32,7 % | 22,0 % | 1 626 | G1 (PF < 1,2 och DD > 20 %) |
| C | Index över natten (köp 30 min före stängning, sälj 30 min efter öppning) | M15 | Övernattspremie i aktier | 1,07 | +9,0 % | 6,4 % | 2 758 | G1 |
| D | Öppningsintervall-utbrott (30 min) i index | M15 | Intradagsmomentum efter öppning | 0,99 | −5,4 % | 18,8 % | 3 598 | G1 |
| E | London-utbrott ur asiatiska intervallet (guld, silver, EURUSD, GBPUSD) | M15 | Londons öppning startar dagens rörelse | 0,95 | −25,5 % | 33,7 % | 4 344 | G1 |
| F | Valuta-medelåtergång (z-score H1) bara i icke-trendande regim | H1 | Valutakryss återgår till medel utan trend | 0,81 | −68,3 % | 69,8 % | 5 064 | G1 |
| G | Månadsskifteseffekt i index | D1 | Pensions- och löneflöden kring månadsskiftet | 0,82 | −1,9 % | 3,3 % | 174 | G1 |
| H | RSI(2) < 10 i index över SMA200, ut över SMA5 | D1 | Korta överreaktioner i upptrend studsar | 1,64 | +2,8 % | 1,5 % | 125 | **G3** (p = 0,078; platå OK: 100 % av nätet PF > 1) |
| I | Krypto lång över SMA50, ut under | D1 | Kryptots långa trender | 2,69 | +12,1 % | 6,4 % | 159 | **G3** (p = 0,142; slumpens median-PF 1,85) |
| J | Halvårsmomentum (tecken på 126-dagars avkastning, veckovis), alla symboler | D1 | Långsam trendpremie, få affärer | 0,78 | +4,0 %* | 14,5 % | 336 | G1 |

\* J: nettot inkluderar öppna positioner vid periodens slut, medan PF bara räknar stängda affärer.

Som information (inte en grind): i hela parameternätet klarade bara H (67 % av kombinationerna) och I (100 %) G1-kraven;
ingen annan idé hade någon kombination som klarade dem (`ideas_grid_IS_summary.csv`).

**Varför H och I inte räcker:** H tjänar, men slumpmässiga köp i samma index under samma år (en stark uppgång) tjänar nästan lika
mycket, och med bara 125 affärer går skillnaden inte att skilja från tur. För I gäller samma sak: att bara äga krypto under 2021–2025
gav vinst även med slumpmässiga ingångsdagar.

## Viktig datafelsupptäckt
HistData-filen GRXEUR (GER40) ligger på **Euro Stoxx 50-nivå (~3 400–4 400) fram till 2023-12-01** och hoppar sedan till DAX-nivå (~16 400).
Det är alltså fel instrument före december 2023. Här skalades den äldre delen om med skarvkvoten 3,7137 (`kod/fix_ger40.py`), så GER40
är en europeisk indexproxy före dec 2023. Det upptäcktes när en affär visade 119R. Robusthetstestet av Lejon Multi kördes om med
rättad data (`lejon_recheck.txt`): Normal IS −63,3 % (PF 0,84), Aktiv IS −97,5 % (PF 0,84), OOS oförändrat. Slutsatsen står sig.

## Begränsningar
* Bar-baserad simulering; om stopp och mål nås i samma ljus räknas stoppet först. Ingen slippage, fast spread, ingen lot-avrundning.
* Kostnaderna är uppskattningar, inte uppmätta Fusion-värden. Finansieringen är en schablon (verkliga swappar varierar med räntan).
* Kryptopriser från Binance spot; XPTUSD är terminer (Yahoo PL=F) med rullningshopp. GER40 före dec 2023 är en proxy (se ovan).
* Bara ~5 år in-sample; idéer med få affärer (H, I) får låg statistisk styrka i slumptestet.
* MT5:s Strategy Tester användes inte: laptopen var offline och demoterminalen fick inte störas.

## Filer
* `kod/engine2.py` – motorn. `kod/strategies.py` – de 10 idéerna. `kod/research.py` – grindarna. `kod/data2.py`, `kod/fix_ger40.py`, `kod/dl_more.sh` – data.
* `ideas_summary.csv` – tabellen ovan. `ideer/*.json` – full logg per idé. `ideas_grid_IS*.csv` – hela parameternätet (IS).
* `research.log` – körlogg. `lejon_recheck.txt` – Lejon Multi omkörd med rättad GER40.

Inte finansiell rådgivning. Ingen EA skapades eftersom ingen idé klarade grindarna.

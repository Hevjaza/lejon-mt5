# Varför små vinster och stora förluster? – Lejon Multi, 2026-12-16

**Kort svar:** Vinsterna är små på grund av **break-even-regeln**, inte otur:
`InpUseBreakEven=true`, `InpBreakEvenR=1.0`, `InpBreakEvenLockR=0.1`. När en affär gått +1R flyttas stoppet till
ingång +0,1R. Vänder priset stängs affären på +0,1R. Med `InpRiskPercent=0.25` på 10 000 är 1R ≈ 25 USD,
så en sådan "vinst" blir ≈ +2,5 USD före kommission, alltså de ~+2 USD som syns på demot. Förlusterna är hela stoppet
(`InpSlAtrMult=2.0` → −1R ≈ −25 USD, i praktiken −13 till −22 USD efter lotavrundning). Dessutom är vinstmålet
bara 1,5R (`InpTpAtrMult=3.0` / `InpSlAtrMult=2.0`) och trailing startar vid 1,5R (`InpTrailStartR=1.5`, `InpTrailAtrMult=2.0` = 1R bakom).

**Men:** att ta bort break-even eller ha större vinstmål gör inte roboten lönsam. Vinsterna blir större men färre.
Signalen (EMA 50/200 + Donchian-utbrott) saknar fördel; se `../robusthetstest-2026-12-09/`.

## Metod
Samma Python-port (`kod/sim.py`, kopia av robusthetstestets) med rättad GER40-data. M15, 9 av 10 symboler (XPTUSD saknas),
kostnader enligt uppskattningar i robusthetstestet. IS 2021-01 – 2025-11-13, OOS 2025-11-14 – 2026-11-13.
R = planerad risk (stoppavstånd). Resultaten i R gäller lika för alla lotstorlekar (kommissionen är per lot och skalar med loten).

## Resultat (urval, OOS)
| Variant | Affärer | Vinst-% | Snittvinst R | Snittförlust R | Förväntan R/affär | PF |
|---|---|---|---|---|---|---|
| Nu (SL2 TP3, BE 1R+0,1, trail 1,5R) | 1 053 | 46,4 | +1,00 | −1,01 | −0,073 | 0,86 |
| Utan BE/trail, SL2 TP3 | 1 020 | 37,8 | +1,48 | −1,01 | −0,066 | 0,89 |
| SL2 TP4 (2:1), utan BE | 974 | 31,5 | +1,98 | −1,01 | −0,068 | 0,90 |
| SL2 TP6, trail från 2R (bäst) | 962 | 31,1 | +2,09 | −1,00 | −0,042 | 0,94 |
| SL3 TP6 (2:1) | 776 | 32,1 | +1,98 | −1,02 | −0,054 | 0,92 |
| Aktiv-preset nu | 3 481 | 47,6 | +1,00 | −1,01 | −0,055 | 0,89 |
| Aktiv SL2 TP4 utan BE | 2 810 | 32,5 | +1,95 | −1,01 | −0,050 | 0,92 |
| Aktiv SL1 TP3 (3:1) | 4 130 | 23,5 | +2,87 | −1,01 | −0,098 | 0,88 |

Alla 17 testade varianter är negativa både IS och OOS (fullständigt: `exits_results.csv`, `active_results.csv`).
I nuvarande inställning är ca 35 % av vinsterna break-even-utgångar på ≤ 0,3R.
Kommission/spread kostar bara ca 0,01R per affär i testet, så kostnaden är inte huvudorsaken; signalen är det.

## Ändringar på grenen fix/exits-2026-12-16
* **Dubbelskydd (Lejon Multi 1.01):** bara ett exemplar per magiskt nummer (lås i terminalens globala variabler,
  fler grafer startas inte), lås per symbol mellan alla Lejon-robotar, ingen ny affär om en annan Lejon-robot har en på
  symbolen, minst 60 s mellan öppningar på samma symbol.
* **Lotspärr (alla tre EA):** fast 0,01 lot som standard (`InpUseRiskLots=false`, `InpFixedLots=0.01`), max
  `InpMaxLots=0.02`, hårt tak 0,03 i koden (`LEJON_HARD_MAX_LOTS`) som ingen inställning kan gå över. Hoppar över
  symbolen om dess minsta lot är över 0,03.
* Utgångarna (SL/TP/BE/trailing) är **oförändrade**, eftersom inget test visade en förbättring som gör roboten lönsam.

Inte kompilerad på boxen (MetaEditor saknar standardbiblioteket där). Kompilera i MetaEditor på datorn innan körning.
Inte finansiell rådgivning.

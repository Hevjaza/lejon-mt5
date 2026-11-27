# LejonTrader 🦁

En handelsrobot för **MetaTrader 5** som kan handla **guld** och **krypto** (Bitcoin och Ethereum) åt dig – med inbyggda bromsar och ärliga regler.

Roboten är gjord för Hevar / Lejon. Den är öppen, enkel att förstå och **påstår inte att den är AI**. Den följer en tydlig regel: handla bara med trenden, vänta på en liten dipp, och stäng alltid med stopp och vinstmål.

> **Viktigt:** Det här är inte finansiell rådgivning. Ingen robot kan garantera vinst. CFD:er och hävstång innebär **hög risk att förlora pengar**, ibland snabbt. Testa alltid på ett **demokonto** (låtsaspengar) i minst 2–4 veckor först. Spela aldrig med pengar du inte har råd att förlora.

**Kör den från bara iPhone?** Läs den här guiden: [GUIDE_IPHONE.md](GUIDE_IPHONE.md).

**Ingen VPS och 0 kr?** Öppna den gratis iPhone-appen [Lejon Trader](https://hevjaza.github.io/lejon-mt5/) – den följer samma strategi live för guld, Bitcoin och Ethereum och ger insteg, Stop Loss och Take Profit som du själv lägger in i MetaTrader 5-appen. Guldpriset visas via PAXG/USD (en token som följer guld) och kan skilja sig något från din XAUUSD hos Fusion; kolla alltid kursen i MT5.


---

## Vad roboten gör (i korta ord)

Tänk att roboten gör tre saker, i tur och ordning:

1. **Kollar den stora riktningen.** På en 1-timmesgraf jämför den två medellinjer (EMA 50 och EMA 200). Den köper bara när trenden pekar upp, och säljer bara när trenden pekar ner.
2. **Väntar på ett bättre läge.** På en 15-minutersgraf vill den se att den kortare medellinjen pekar samma väg, att RSI har dippat och hämtat sig, och att marknaden faktiskt rör sig (ATR-filter). Den tittar bara på **stängda** 15-minutersljus, inte mitt i ett ljus.
3. **Sätter skydd på varje affär.** Varje affär får ett stopp (ungefär 1,5 gånger den senaste rörelsen) och ett vinstmål (ungefär 2,5 gånger). Roboten räknar lotstorleken så att du i standardläget riskerar **0,5 %** av kontot per affär.

Den använder **ingen martingale** (ingen dubbling efter förlust) och **inget grid** (inga staplade ordrar åt alla håll).

## Inbyggda bromsar

- **Demolås på som standard.** På ett riktigt konto vägrar roboten att öppna affärer så länge inställningen *Handla bara på demokonto* är på.
- **0,5 % risk per affär** (kan inte sättas hur högt som helst – den klampas säkert).
- **Obligatorisk stop-loss och take-profit** på varje affär.
- **Break-even:** när en affär gått plus med ungefär en “riskenhet” flyttas stoppet till ingången, plus en liten buffert.
- **Trailingstopp** (valfritt, på som standard): stoppet kan följa efter priset, med ATR som avstånd.
- **Daglig förlustgräns på 2 %.** Om kontot tappat 2 % sedan morgonen öppnas inga nya affärer förrän nästa serverdag. Du får en notis i iPhone.
- **Spread-filter.** Handlar inte när skillnaden mellan köp- och säljpris är för stor (t.ex. vid nyheter).
- **Max en öppen affär per symbol** (som standard).
- **Tidsfilter för guld:** handlar bara 08:00–20:00 servertid (ungefär London + New York). Krypto är avstängt tidsfilter och kan handlas dygnet runt när marknaden är öppen.
- **Push-notiser till iPhone** när en affär öppnas, när stoppet flyttas till break-even, när en affär stängs, och när dagsgränsen nås.

På grafen i MT5 syns en statusruta på svenska: trend, spread, dagens resultat, risk och om roboten är aktiv eller pausad.

## Färdiga inställningar

Lägg roboten på en **M15-graf** (15 minuter) och ladda rätt fil under fliken *Indata*:

| Fil | För | Magiskt nummer | Tidsfilter | Max spread |
|---|---|---|---|---|
| [Presets/LejonTrader_XAUUSD_M15.set](Presets/LejonTrader_XAUUSD_M15.set) | Guld | 260101 | 08:00–20:00 på | 45 punkter |
| [Presets/LejonTrader_BTCUSD_M15.set](Presets/LejonTrader_BTCUSD_M15.set) | Bitcoin | 260102 | av (dygnet runt) | 2000 punkter |
| [Presets/LejonTrader_ETHUSD_M15.set](Presets/LejonTrader_ETHUSD_M15.set) | Ethereum | 260103 | av (dygnet runt) | 800 punkter |

Din mäklare kan kalla symbolerna olika saker: `XAUUSD`, `GOLD`, `XAUUSDm`, `BTCUSD`, `BTCUSDm`, `ETHUSD` och liknande. Det går bra – roboten använder automatiskt den graf du släpper den på.

**Tips:** titta på raden *Spread* i statusrutan. Om roboten ofta säger att spreaden är för stor kan du höja maxvärdet lite. Sänk det inte bara för att få fler affärer.

## Filer i projektet

- [MQL5/Experts/LejonTrader/LejonTraderEA.mq5](MQL5/Experts/LejonTrader/LejonTraderEA.mq5) – själva roboten
- [Presets/](Presets/) – färdiga inställningar för guld, Bitcoin och Ethereum
- [GUIDE_IPHONE.md](GUIDE_IPHONE.md) – steg för steg, om du bara har iPhone
- [Lejon Trader (webbapp)](https://hevjaza.github.io/lejon-mt5/) – gratis live-signaler i mobilen, ingen VPS

## Kort start (om du har Windows framför dig)

1. Kopiera `LejonTraderEA.mq5` till MT5:s mapp `MQL5/Experts/LejonTrader/`.
2. Öppna **MetaEditor** (F4), öppna filen och tryck **F7**. Det ska stå **0 errors** och **0 warnings**.
3. I MT5: öppna en M15-graf för guld eller krypto, dra roboten till grafen, klicka **Ladda** och välj rätt `.set`-fil.
4. Bocka i **Allow Algo Trading**, tryck OK, och slå på den gröna knappen **Algo Trading**.
5. Testa först i **Strategy Tester** (Ctrl+R) och kör sedan minst 2–4 veckor på **demokonto**.

Hela iPhone-vägen (VPS + Windows App + push-notiser) finns i [GUIDE_IPHONE.md](GUIDE_IPHONE.md).

## Ärlig risktext

CFD:er är komplicerade. Med hävstång kan du förlora pengar snabbt, ibland mer än du tänkt dig. En stor andel av privatpersoner förlorar pengar när de handlar CFD:er. Tidigare resultat, backtester och demokonton är **ingen garanti** för framtida vinst. LejonTrader är ett verktyg, inte ett löfte.

18+. Bara pengar du har råd att förlora.

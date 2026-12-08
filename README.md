# LejonTrader 🦁

En handelsrobot för **MetaTrader 5** som kan handla **guld** och **krypto** (Bitcoin och Ethereum) åt dig – med inbyggda bromsar och ärliga regler.

Roboten är gjord för Hevar / Lejon. Den är öppen, enkel att förstå och **påstår inte att den är AI**. Den följer en tydlig regel: handla bara med trenden, vänta på en liten dipp, och stäng alltid med stopp och vinstmål.

> **Viktigt:** Det här är inte finansiell rådgivning. Ingen robot kan garantera vinst. CFD:er och hävstång innebär **hög risk att förlora pengar**, ibland snabbt. Testa alltid på ett **demokonto** (låtsaspengar) i minst 2–4 veckor först. Spela aldrig med pengar du inte har råd att förlora.

**Nytt: LejonMulti** – en robot på en graf som handlar en hel korg (guld, index, valutor, krypto). Guide: [docs/LejonMulti_SV.md](docs/LejonMulti_SV.md).

**Kör den från bara iPhone?** Läs den här guiden: [GUIDE_IPHONE.md](GUIDE_IPHONE.md).

**Ingen VPS och 0 kr?** Öppna den gratis iPhone-appen [Lejon Trader](https://hevjaza.github.io/lejon-mt5/) – den följer samma strategi live för guld, Bitcoin och Ethereum och ger insteg, Stop Loss och Take Profit som du själv lägger in i MetaTrader 5-appen. Guldpriset visas via PAXG/USD (en token som följer guld) och kan skilja sig något från din XAUUSD hos Fusion; kolla alltid kursen i MT5.


---

## Vad roboten gör (i korta ord)

Tänk att roboten gör fyra saker, i tur och ordning, på varje nytt 15-minutersljus:

1. **Kollar den stora riktningen.** På en 1-timmesgraf jämför den två medellinjer (EMA 50 och EMA 200). Den köper bara när trenden pekar upp, och säljer bara när den pekar ner. Nytt i 1.10: den snabba linjen måste också **luta** åt rätt håll, och priset måste ligga på rätt sida om EMA 200. Annars räknas trenden som oklar och roboten gör ingenting.
2. **Väntar på ett bättre läge.** På 15-minutersgrafen vill den se att den kortare medellinjen pekar samma väg, att RSI har dippat och hämtat sig (en liten rekyl), och att marknaden rör sig lagom (ATR). Rör den sig för lite, eller **för vilt** (mer än 2,5 gånger det vanliga), står den över.
3. **Kollar bromsarna.** Inga nya affärer runt viktiga USA-nyheter (30 min före och efter), vid för stor spread, utanför handelstid, fredag kväll, efter 3 förluster i rad samma dag, eller när dagens förlustgräns är nådd.
4. **Sätter skydd på varje affär.** Stopp på 1,5 × ATR och vinstmål på 2,5 × ATR. Lotstorleken räknas så att du riskerar **0,5 %** av kontot per affär (på det lägsta av saldo och kapital). När affären gått plus flyttas stoppet till ingången (break-even) och följer sedan efter priset (trailing).

Den använder **ingen martingale** (ingen dubbling efter förlust) och **inget grid** (inga staplade ordrar). Den gör få affärer med flit. Inga affärer på flera dagar kan vara helt normalt.

## Inbyggda bromsar

- **Demolås på som standard.** På ett riktigt konto vägrar roboten att öppna affärer så länge *Handla bara på demokonto* är på.
- **0,5 % risk per affär** (kan aldrig sättas över 5 %, och den varnar redan över 2 %).
- **Obligatorisk stop-loss och take-profit** på varje affär, räknade från ATR och mäklarens minimiavstånd.
- **Break-even och trailingstopp** med ATR som avstånd.
- **Daglig förlustgräns på 2 %.** Nås den stängs robotens affärer (kan stängas av) och inga nya öppnas förrän nästa serverdag. Du får en notis i iPhone.
- **Max 8 nya affärer per dag** och **max 3 förluster i rad** per dag, sedan paus.
- **Kort vila** (2 ljus = 30 minuter) efter varje stängd affär, så den inte hoppar in igen direkt.
- **Nyhetsfilter.** Använder MT5:s inbyggda ekonomiska kalender: inga nya affärer 30 minuter före och efter nyheter med hög viktighet för USD (t.ex. räntebesked, jobbsiffror, inflation). Om kalendern inte svarar pausar roboten hellre än att gissa. Filtret finns inte i Strategy Tester (MT5 tillåter det inte där).
- **Spread-filter.** Handlar inte när skillnaden mellan köp- och säljpris är för stor.
- **Max en öppen affär per symbol.**
- **Tidsfilter för guld:** bara 03:00–22:00 servertid, och inga nya affärer fredag efter 21:00. Krypto handlas dygnet runt.
- **Push-notiser till iPhone** när en affär öppnas, flyttas till break-even, stängs och när dagsgränsen nås.

På grafen i MT5 syns en statusruta på svenska: trend, spread, dagens resultat, nyhetsfiltret och om roboten är aktiv eller pausad (och varför).

## Färdiga inställningar

Lägg roboten på en **M15-graf** (15 minuter) och ladda rätt fil under fliken *Indata*:

| Fil | För | Magiskt nummer | Tidsfilter | Max spread |
|---|---|---|---|---|
| [Presets/LejonTrader_XAUUSD_M15.set](Presets/LejonTrader_XAUUSD_M15.set) | Guld | 260101 | 03:00–22:00 på | 45 punkter |
| [Presets/LejonTrader_BTCUSD_M15.set](Presets/LejonTrader_BTCUSD_M15.set) | Bitcoin | 260102 | av (dygnet runt) | 2000 punkter |
| [Presets/LejonTrader_ETHUSD_M15.set](Presets/LejonTrader_ETHUSD_M15.set) | Ethereum | 260103 | av (dygnet runt) | 800 punkter |

Din mäklare kan kalla symbolerna olika saker: `XAUUSD`, `GOLD`, `XAUUSDm`, `BTCUSD`, `BTCUSDm`, `ETHUSD` och liknande. Det går bra – roboten använder automatiskt den graf du släpper den på.

**Tips:** titta på raden *Spread* i statusrutan. Om roboten ofta säger att spreaden är för stor kan du höja maxvärdet lite. Sänk det inte bara för att få fler affärer.

## AI-nyhetsanalytiker och krypto (version 1.20)

En gratis "AI-analytiker" läser nyhetsrubriker var 15:e minut och ger roboten ett trafikljus. Ingen betaltjänst och ingen nyckel behövs.

**Så fungerar det**

- Ett skript ([analyst/news_analyst.py](analyst/news_analyst.py)) körs av GitHub Actions ([analyst.yml](.github/workflows/analyst.yml)) var 15:e minut.
- Det läser öppna RSS-flöden (Google News, FXStreet, CoinDesk, Cointelegraph, Decrypt, The Block), tar bort dubbletter, väger källorna, låter gamla rubriker tona ut och poängsätter med VADER plus egna termlistor (Fed, inflation, jobbsiffror, krig, dollarn, ETF, hack m.m.).
- Resultatet publiceras på grenen `analyst-data`:
  - Guld: `https://raw.githubusercontent.com/Hevjaza/lejon-mt5/analyst-data/signal.json` (samma som `signal_gold.json`)
  - Krypto: `https://raw.githubusercontent.com/Hevjaza/lejon-mt5/analyst-data/signal_crypto.json`
- Roboten hämtar rätt fil för grafens symbol var 5:e minut:
  - **RÖD** (stor händelse eller hög osäkerhet): inga nya affärer.
  - **GRÖN + baisse**: inga köp. **GRÖN + hausse**: inga sälj.
  - **GUL** (blandat): roboten handlar som vanligt.
  - Om signalen är äldre än 60 minuter eller inte går att hämta handlar roboten **som vanligt** och visar det i panelen. AI-analytikern kan alltså aldrig stoppa roboten av misstag.
- Panelen visar en rad: `AI-analytiker: GRÖN (hausse) ...`.

**Engångsinställning i MT5 (krävs, annars kan roboten inte hämta signalen)**

1. Klicka på **Verktyg > Alternativ > Expert Advisors**.
2. Bocka i **Tillåt WebRequest för listade URL**.
3. Lägg till `https://raw.githubusercontent.com` och klicka **OK**.

**Krypto (BTCUSD, ETHUSD m.fl.)**

- Roboten känner igen krypto på symbolnamnet (BTC, ETH, XBT m.fl.) och handlar då **dygnet runt, även på helgen**. Tidsfilter och fredagsstopp används inte för krypto.
- Spreadfilter räknas i procent av priset (standard 0,10 %), lotstorlek räknas från kontraktsstorlek och tick-värde, och mäklarens min-lot och lot-steg respekteras.
- Samma risk som för guld: 0,5 % per affär, stop-loss 1,5 × ATR, take-profit 3,0 × ATR, break-even och trailing.
- Kontrollera symbolnamnet i Marknadsbevakning hos din mäklare (t.ex. `BTCUSD`, `ETHUSD`). Heter det något annat funkar det ändå så länge namnet innehåller BTC eller ETH, annars sätt *Tillgångstyp* till Krypto i Indata.

**Aktivare standard i 1.20:** guld handlas 03:00-22:00 servertid (före 08:00-20:00), RSI-nivåerna är lite lösare (45/55), RSI-fönstret är längre och ATR-filtret mildare. Riskreglerna är oförändrade.

**Köra skriptet själv:** `pip install -r analyst/requirements.txt` och `python analyst/news_analyst.py ut`. Tester: `python -m unittest discover -s analyst`.

> AI-analytikern är ett nyhetsfilter, inte en kristallkula. Rubriker kan vara fel eller sena. Ingen vinstgaranti.

## LejonScalper 1.10 – många små affärer (robot nr 2, mer aktiv)

LejonScalper är en **andra robot** som handlar mycket oftare än LejonTrader: många små affärer per dag på 5-minutersgrafer (M5) i stället för få stora på 15 minuter. **Version 1.10** tar fler affärer än 1.00 (lösare rekyl och band, kortare paus, max 3 öppna per symbol, bredare guld-session) men behåller stop-loss, riskprocent, daglig förlustgräns och demolås. Tanken är att köra båda på **demokontot fram till slutet av januari 2027**, jämföra dem med skriptet *LejonJamfor* och sedan välja den bästa innan du går över till riktiga pengar.

**Så handlar den (kort):**

1. **Trend-rekyl:** när den snabba linjen (EMA 20) ligger över trendlinjen (EMA 50) och trendlinjen pekar uppåt, köper den när priset har nuddat EMA 20 och ljuset stänger grönt ovanför. Tvärtom för sälj.
2. **Sidledes marknad:** när det inte finns någon trend handlar den studsar mot Bollinger-banden: priset sticker utanför bandet och stänger tillbaka innanför, och då tar roboten en affär tillbaka mot mitten.
3. **Kostnadsfilter:** innan varje affär räknar den ut vinstmålet (från ATR) och jämför med kostnaden (spread + kommission). Målet måste vara minst **2,5 gånger kostnaden**. Annars står den över och skriver *"för dyrt nu"* i panelen.
4. **Skydd på varje affär:** stop-loss 1,0 × ATR, take-profit 1,2 × stop-loss, break-even vid +0,6 R (stoppet flyttas till ingång plus kommission), och **tidsstopp**: affären stängs efter 45 minuter om den inte har nått målet.

**Bromsar (standard):** 0,25 % risk per affär (cirka 25 € på 10 000 €), max 3 öppna affärer per symbol (hård gräns), **daglig förlustgräns 3 %** för alla Scalper-grafer tillsammans, max 100 affärer per dag och graf, 15 minuters paus efter 4 förluster i rad, spreadfilter (krypto max 0,08 % av priset, guld max 50 punkter), nyhetsfilter (10 min före/efter viktiga USA-nyheter), tidsfilter för guld (01–23 servertid, inga nya affärer fredag från 22) och demolås. Ingen martingale och inget grid. AI-analytikern fungerar precis som i LejonTrader (RÖD = paus).

**Krockar den med LejonTrader?** Nej. LejonScalper använder egna magiska nummer (**2701xx**) och LejonTrader använder **2601xx**. Varje robot rör bara sina egna affärer, även på samma symbol (ditt Fusion-konto är ett hedge-konto). Lägg Scalper på **nya grafer**, inte på de grafer där LejonTrader redan sitter (en graf kan bara ha en robot).

**Vilka symboler?**

| Fil | Symbol | Magiskt nummer | Rekommendation |
|---|---|---|---|
| [Presets/LejonScalper_BTCUSD_M5.set](Presets/LejonScalper_BTCUSD_M5.set) | Bitcoin | 270102 | **Rekommenderas.** Spread cirka 0,03 %, dygnet runt |
| [Presets/LejonScalper_XAUUSD_M5.set](Presets/LejonScalper_XAUUSD_M5.set) | Guld | 270101 | **Rekommenderas, bara vardagar** (01–23 servertid, guldet är stängt på helgen) |
| [Presets/LejonScalper_ETHUSD_M5.set](Presets/LejonScalper_ETHUSD_M5.set) | Ethereum | 270103 | Valfri. Spreaden (cirka 0,2 % på helgen) är ofta för dyr, då pausar den |
| – | SOLUSD, LTCUSD | – | **Rekommenderas inte.** Spreaden hos Fusion är cirka 1 % av priset, det äter upp alla små vinster |

**Panelen på grafen** visar på svenska: status (AKTIV eller PAUSAD), vad roboten väntar på, antal affärer idag, vinster/förluster idag, dagens resultat, spread och kostnad mot kostnadsgränsen.

### Installera LejonScalper (steg för steg)

1. Ladda ner filen [LejonScalperEA.mq5](https://raw.githubusercontent.com/Hevjaza/lejon-mt5/main/MQL5/Experts/LejonTrader/LejonScalperEA.mq5) (högerklicka → *Spara länk som*).
2. I MT5 på datorn: **Fil → Öppna datamapp**. Gå in i **MQL5 → Experts → LejonTrader** och lägg filen där (bredvid LejonTraderEA.mq5).
3. Tryck **F4** så öppnas MetaEditor. Dubbelklicka på **LejonScalperEA.mq5** till vänster (under Experts → LejonTrader).
4. Tryck **Kompilera** högst upp (eller **F7**; på en laptop ofta **Fn + F7**). Längst ner ska det stå **0 errors**. Stäng MetaEditor.
5. I MT5: högerklicka på **BTCUSD** i Marknadsbevakning → **Diagramfönster**. Klicka på **M5** i verktygsraden. Det ska vara en **NY** graf.
6. Dra **LejonScalperEA** från Navigator (Expert Advisors → LejonTrader; tryck *Uppdatera* om den inte syns) till den nya grafen.
7. Fliken **Allmänt**: bocka i **Tillåt Algo Trading**. Fliken **Indata**: tryck **Ladda** och välj `LejonScalper_BTCUSD_M5.set` (eller låt standardvärdena vara). Tryck **OK**.
8. Gör samma sak för **XAUUSD** på en ny M5-graf med `LejonScalper_XAUUSD_M5.set`.
9. Kolla att knappen **Algo Trading** högst upp är **grön** och att panelen *LejonScalper* syns uppe till vänster på graferna.

### Jämför robotarna i januari

1. Ladda ner [LejonJamfor.mq5](https://raw.githubusercontent.com/Hevjaza/lejon-mt5/main/MQL5/Scripts/LejonJamfor.mq5) och lägg den i **MQL5 → Scripts** (via **Fil → Öppna datamapp**). Öppna den i MetaEditor och tryck **Kompilera**.
2. Dra **LejonJamfor** från Navigator → Skript till valfri graf. Välj *Från datum* (t.ex. den dag Scalper startade) och tryck **OK**.
3. På grafen ser du för varje robot: antal affärer, vinst-%, nettoresultat (med kommission och swap), största nedgång och affärer per dag. Allt sparas även i `MQL5/Files/LejonJamfor.txt`. Skriptet handlar aldrig.

> Tänk på att robotarna har olika risk per affär (LejonTrader 0,5 %, Scalper 0,25 %). Titta därför inte bara på mest vinst, utan också på *netto delat med största nedgång*. Scalping betalar spread och kommission på varje affär, så den kan förlora pengar även om den vinner ofta. Ingen vinstgaranti.

## Filer i projektet

- [MQL5/Experts/LejonTrader/LejonTraderEA.mq5](MQL5/Experts/LejonTrader/LejonTraderEA.mq5) – själva roboten
- [MQL5/Experts/LejonTrader/LejonScalperEA.mq5](MQL5/Experts/LejonTrader/LejonScalperEA.mq5) – robot nr 2: snabba småaffärer (M5)
- [MQL5/Scripts/LejonJamfor.mq5](MQL5/Scripts/LejonJamfor.mq5) – jämför LejonTrader mot LejonScalper
- [Presets/](Presets/) – färdiga inställningar för guld, Bitcoin och Ethereum (båda robotarna)
- [GUIDE_IPHONE.md](GUIDE_IPHONE.md) – steg för steg med en vanlig Windows-VPS, om du inte har någon dator alls
- [Lejon Trader (webbapp)](https://hevjaza.github.io/lejon-mt5/) – gratis live-signaler i mobilen, ingen VPS

## Steg för steg: kör roboten dygnet runt med MetaQuotes VPS

Roboten kan **inte** köras i MT5-appen på iPhone. Den behöver ett MT5-program för dator som är igång hela tiden. Det enklaste är MetaQuotes egen VPS (en hyrd dator i molnet som är byggd för MT5).

**Pris (kollat på mql5.com/en/vps 2 december 2026):** 13 USD i månaden (*Optimal*), eller 10,83 USD i månaden om du betalar för en längre period (*Long*). Det finns 24 timmars gratis provtid, men **efter 24 timmar går den automatiskt över till betalt**. Fusion Markets egen VPS är bara gratis om du handlar över 20 lots på 30 dagar. Handla aldrig mer bara för att få den gratis.

**Du behöver en dator EN gång** (Windows-dator, eller Mac med MT5 för Mac). MetaQuotes tillåter bara att man hyr och flyttar till VPS:en från datorprogrammet, inte från iPhone. Om du inte har en dator: låna en väns dator i 30 minuter, använd en dator på biblioteket (om du får installera program), eller hyr en vanlig Windows-VPS i en månad och följ [GUIDE_IPHONE.md](GUIDE_IPHONE.md). Efteråt räcker iPhone.

### 1. Gör roboten redo på datorn (cirka 15 min)
1. Installera **MetaTrader 5** från Fusion Markets hemsida och logga in på ditt **demokonto**.
2. Ladda ner det här projektet: grön knapp **Code → Download ZIP**, packa upp.
3. I MT5: **Arkiv → Öppna datamapp → MQL5 → Experts**. Skapa mappen `LejonTrader` och kopiera in `LejonTraderEA.mq5`.
4. Tryck **F4** (MetaEditor), öppna filen och tryck **F7**. Det ska stå **0 errors**. Stäng MetaEditor.
5. **Verktyg → Alternativ → Expert Advisors:** bocka i *Tillåt algoritmisk handel*.
6. **Verktyg → Alternativ → Meddelanden:** klistra in ditt MetaQuotes ID från iPhone-appen (MT5-appen → Inställningar → Meddelanden) och tryck **Test**.

### 2. Lägg roboten på graferna
1. Öppna en **M15**-graf för guld (`XAUUSD`). Dra `LejonTraderEA` från Navigator till grafen.
2. Fliken **Indata → Ladda** → välj `Presets/LejonTrader_XAUUSD_M15.set`. Bocka i **Allow Algo Trading**, tryck OK.
3. Vill du ha krypto också: gör samma sak på en M15-graf för `BTCUSD` och `ETHUSD` med deras `.set`-filer.
4. Tryck på knappen **Algo Trading** högst upp så att den blir **grön**. Kolla att statusrutan på grafen syns.

### 3. Hyr VPS:en och flytta över
1. Logga in på ditt MQL5-konto i MT5 (**Verktyg → Alternativ → Community**). Skapa ett gratis konto på mql5.com om du inte har ett.
2. I **Navigator**: högerklicka på ditt demokonto → **Registrera en virtuell server** (*Register a Virtual Server*). MT5 väljer själv servern närmast Fusion Markets.
3. Välj plan. Börja med provtiden eller en månad. Betala på mql5.com.
4. Välj att flytta **Experter och indikatorer** (*Migrate experts and indicators*) och tryck **Migrera**.
5. Vänta tills det står att migreringen är klar. Kolla journalen: högerklicka på VPS:en i Navigator → **Journal**. Där ska det stå att LejonTrader är laddad på dina grafer.
6. Nu kan du **stänga av datorn**. Roboten fortsätter på VPS:en. Slå inte på samma robot på datorn samtidigt, annars kör två robotar på samma konto.

**Viktigt:** VPS:en uppdateras inte av sig själv. Om du ändrar inställningar eller lägger till en graf på datorn måste du migrera igen (steg 3.4). Därför behöver du datorn igen bara när du vill ändra något.

### 4. Följ allt från iPhone
- Öppna MT5-appen på iPhone och logga in på samma demokonto. Där ser du affärerna live.
- Push-notiserna kommer när roboten öppnar, flyttar stopp eller stänger en affär.

### 5. Demo först, minst 4 veckor
Låt roboten köra på **demokonto i minst 4 veckor** innan du ens funderar på riktiga pengar. Skriv upp resultatet varje vecka: antal affärer, vinst/förlust och största nedgången. Backtest och demo är **ingen garanti** för framtiden.

## Ärlig risktext

CFD:er är komplicerade. Med hävstång kan du förlora pengar snabbt, ibland mer än du tänkt dig. En stor andel av privatpersoner förlorar pengar när de handlar CFD:er. Tidigare resultat, backtester och demokonton är **ingen garanti** för framtida vinst. LejonTrader är ett verktyg, inte ett löfte.

18+. Bara pengar du har råd att förlora.

# LejonMulti 🦁 – en robot som handlar hela korgen

LejonMulti sitter på **en enda graf** men handlar en hel korg av symboler samtidigt: guld, platina, tyska och amerikanska index, några valutapar och krypto. Den tar små affärer och har en fast, liten risk på varje.

> **Viktigt:** Det här är inte finansiell rådgivning, och ingen robot kan garantera vinst. CFD:er och hävstång innebär **hög risk att förlora pengar**. Kör den bara på **demokontot** hos Fusion Markets i minst 4 veckor först.

---

## Så handlar den (kort)

För varje symbol, på 15-minutersljus (M15):

1. **Trend:** EMA 50 ska ligga över EMA 200, priset över EMA 200 och EMA 50 ska luta uppåt. Då är det upptrend. Spegelvänt gäller för nedtrend. Ingen tydlig trend betyder ingen affär.
2. **Utbrott:** I upptrend **köper** den när ett ljus stänger över det högsta av de senaste 20 ljusen. I nedtrend **säljer** den när ett ljus stänger under det lägsta.
3. **Filter:** Den står över om marknaden är för vild, om utbrottsljuset är jättestort, om priset redan har sprungit för långt eller om spreaden är för stor.
4. **Skydd på varje affär:** Stopp (SL) ligger på 2 × ATR och vinstmål (TP) på 3 × ATR. Vid +1 R flyttas stoppet till ingången plus lite (break-even), och från +1,5 R följer stoppet efter priset (trailing).

## Risk och bromsar

| Inställning | Standard |
|---|---|
| Risk per affär | **0,25 %** av kontot (max 1 % går att ställa in) |
| Daglig förlustgräns | **3 %**. Då stänger den sina affärer och handlar inte mer den dagen |
| Max affärer | 1 per symbol, **max 6 öppna totalt**, max 20 nya per dag |
| Spreadfilter | Spreaden får vara högst 10 % av en normal 15-minutersrörelse (ATR) |
| Tider | Bara när marknaden är öppen. Ingen ny affär runt dygnsskiftet (23:45–01:15 servertid) eller fredag efter 21:00. Krypto handlas även på helgen |
| Vila | 4 ljus (1 timme) på samma symbol efter en stängd affär |
| Demolås | På. Den vägrar handla på ett riktigt konto |
| Magiskt nummer | 280101 (krockar inte med LejonTrader 2601xx eller LejonScalper 2701xx) |

Den använder **ingen martingale** (ingen dubbling efter förlust) och **inget grid**.

---

## Steg 1 – Lägg filen på datorn

1. Ladda ner **LejonMultiEA.mq5** (länken får du från mig) och **LejonMulti_Basket.set**.
2. Öppna MetaTrader 5 på datorn.
3. Tryck **Arkiv → Öppna datamapp** (*File → Open Data Folder*). Då öppnas mappen
   `%APPDATA%\MetaQuotes\Terminal\D0E8209F77C8CF37AD8BF550E51FF075`
4. Gå in i **MQL5 → Experts**. Skapa gärna mappen **LejonTrader** om den inte redan finns, och lägg **LejonMultiEA.mq5** där.
   Hela sökvägen blir: `%APPDATA%\MetaQuotes\Terminal\D0E8209F77C8CF37AD8BF550E51FF075\MQL5\Experts\LejonTrader\LejonMultiEA.mq5`
5. Gå tillbaka till datamappen och in i **MQL5 → Presets**. Lägg **LejonMulti_Basket.set** där.

## Steg 2 – Kompilera i MetaEditor

1. I MT5: tryck **F4** (eller ikonen *IDE / MetaEditor*).
2. Till vänster i **Navigator**: öppna **Experts → LejonTrader → LejonMultiEA.mq5** (dubbelklicka).
3. Tryck **Kompilera** (*Compile*, F7).
4. Längst ner ska det stå **0 errors**. Varningar (*warnings*) gör inget.
   Står det fel: ta en skärmbild av nedre rutan och skicka till mig.
5. Stäng MetaEditor. I MT5:s **Navigator** (Ctrl+N), högerklicka **Expertrådgivare → Uppdatera**.

## Steg 3 – Kolla symbolnamnen hos Fusion

1. Tryck **Ctrl+U** (Symboler) och sök på varje namn: XAUUSD, XPTUSD, GER40, NAS100, EURGBP, NZDUSD, USDSGD, BTCUSD, DOGEUSD, ADAUSD.
2. Om ett namn är annorlunda hos Fusion (till exempel **DE40** i stället för GER40) ändrar du det i fältet **Symboler** när du fäster roboten (steg 4).
3. Har alla namn en ändelse, till exempel `XAUUSD.a`, skriver du `.a` i **Ändelse på symbolnamn**.
4. Saknas en symbol hoppar roboten bara över den. Den syns då som **SAKNAS** i panelen.

## Steg 4 – Fäst roboten på EN graf

1. Öppna en graf, till exempel **EURUSD**, och välj **M15** överst. Vilken graf spelar ingen roll, roboten handlar hela korgen själv. **Fäst den bara på en graf**, annars handlar den dubbelt.
2. Dra **LejonMultiEA** från Navigator till grafen.
3. Fliken **Allmänt** (*Common*): kryssa i **Tillåt algo-handel** (*Allow Algo Trading*).
4. Fliken **Indata** (*Inputs*): tryck **Ladda** (*Load*) och välj **LejonMulti_Basket.set**.
5. Tryck **OK**.
6. Slå på knappen **Algo Trading** i verktygsfältet. Den ska vara **grön**.
7. Nu syns den färgglada panelen uppe till vänster på grafen. Det tar någon minut innan alla symboler har laddat sin historik.

### Så läser du panelen

- **● AKTIV** (grönt) betyder att den letar affärer. **● PAUS** (orange) visar varför den väntar.
- En rad per symbol:
  - **Söker** (vit): letar efter ett läge
  - **SIGNAL** (gul): har hittat ett läge och försöker gå in
  - **KÖPT** (blå) eller **SÅLD** (orange): har en öppen affär
  - **PAUS**: hela roboten pausar, till exempel vid dagsgränsen
  - **SAKNAS** (grå): symbolen finns inte hos mäklaren
- **Öppen** är resultatet på den öppna affären och **Idag** dagens resultat för symbolen. Grönt betyder plus och rött minus.
- **Vad händer** förklarar med några ord, till exempel "upptrend, väntar utbrott".
- Öppnar du en graf för till exempel XAUUSD ritar roboten **pilar** där den köper (blå) och säljer (röd), och en bock (vinst) eller en stoppsymbol (förlust) när affären stängs.

## Steg 5 – Notiser till iPhone

Roboten skickar en kort notis när den **köper, säljer, stänger** (med vinst eller förlust), en **dagssummering** vid midnatt (servertid) och om **dagens förlustgräns** nås. Till exempel: *"Lejon köpte XAUUSD 0.01 @ 2650.10"*.

1. **iPhone:** öppna MetaTrader 5-appen → **Inställningar** → **Meddelanden** (kan heta *Chat och meddelanden*). Längst ner står ditt **MetaQuotes ID**, en kod på 8 tecken. Kopiera eller skriv av den.
2. **Datorn:** i MT5, gå till **Verktyg → Alternativ → Meddelanden** (*Tools → Options → Notifications*).
3. Kryssa i **Aktivera push-notiser** och klistra in ditt MetaQuotes ID.
4. Tryck **Testa**. En notis ska komma till iPhonen.
5. Tryck **OK**. I panelens nedersta rader står **iPhone-notiser: PÅ**.

I iPhone-appen ser du också alla robotens affärer under **Handel** och **Historik**. De är märkta **"Lejon Multi utbrott upp"** eller **"Lejon Multi utbrott ned"**.

> Roboten körs bara på datorn. iPhone-appen kan inte köra robotar men visar allt den gör. Datorn och MT5 måste vara igång, eller så flyttar du den till en VPS enligt README.

## Steg 6 – Testa i Strategitestaren (backtest)

1. I MT5: **Visa → Strategitestare** (*View → Strategy Tester*, **Ctrl+R**).
2. **Expert:** välj **LejonTrader\LejonMultiEA.ex5**.
3. **Symbol:** EURUSD. **Period:** M15.
4. **Datum:** till exempel de senaste 6 månaderna.
5. **Modellering:** **Varje tick baserat på riktiga ticks** (*Every tick based on real ticks*).
6. **Insättning:** samma som demokontot, till exempel 10 000 USD. **Hävstång:** samma som kontot.
7. Fliken **Indata**: högerklicka → **Ladda** och välj **LejonMulti_Basket.set**.
8. Kryssa i **Visualisering** om du vill se panelen och pilarna medan testet går.
9. Tryck **Start**.

Testaren laddar själv ner historik för **alla symbolerna i korgen**. Första gången kan det ta en stund.

Efter testet: titta på **Resultat** och **Graf**. Skicka gärna en skärmbild till mig, så går vi igenom siffrorna. Ett bra backtest är **ingen garanti** för framtiden.

## Vanliga frågor

- **Varför gör den inga affärer?** Läs kolumnen *Vad händer* i panelen. Utbrott med trend kommer inte varje timme, och flera timmar utan affär är helt normalt.
- **"minsta lot riskerar mer än 0,25 %"?** Den minsta tillåtna positionen på symbolen är för stor för kontot med den här risken. Då hoppar roboten över affären, med flit.
- **Kan jag köra den samtidigt som LejonTrader och LejonScalper?** Ja, de har olika magiska nummer. På ett nettokonto, alltså inte hedge, ska du inte köra flera robotar på samma symbol.
- **Ändra något?** Ändra bara **Symboler**, **Ändelse** och möjligen **Risk per affär**. Låt resten vara tills vi har sett demoresultat.

18+. Bara pengar du har råd att förlora.

# LejonTrader – guide för iPhone

Den här guiden är skriven för dig som **bara har iPhone** och vill köra LejonTrader tryggt, steg för steg. Inga krångliga ord utan förklaring.

> Testa alltid på ett **demokonto** (låtsaspengar) i minst 2–4 veckor först. Ingen robot kan garantera vinst. CFD och hävstång innebär hög risk att förlora pengar.

---

## 1. Varför funkar inte roboten direkt i MT5-appen på iPhone?

MetaTrader 5-appen på iPhone är bra för att **titta på affärer, grafer och saldo**. Men den kan **inte köra en handelsrobot**.

Det är inte ett fel på din telefon. MetaTrader är byggt så här:

- Roboten måste köras i **MT5 för Windows** (datorprogrammet).
- Programmet måste vara **igång**, och datorn måste vara **på**, för att roboten ska kunna öppna och flytta affärer.
- iPhone-appen visar sedan samma konto live. När roboten gör en affär ser du den i fickan, och du kan få en push-notis.

Lösningen är alltså inte “en annan iPhone-app”, utan en **Windows-dator som är på dygnet runt**, som du styr från iPhone.

---

## 2. Enklaste sättet med bara iPhone: en Windows-VPS + appen Windows App

En **VPS** är en liten Windows-dator som står i ett datorhall och är på hela tiden. Du hyr den per månad. Du sitter inte vid den fysiskt – du tittar på skärmen i din iPhone.

### Vad du behöver

1. Ett konto hos en **mäklare som har MetaTrader 5** (samma typ av konto som du redan tänkt använda). Öppna först ett **demokonto**.
2. En **Windows-VPS**. Många kostar ungefär 50–150 kr i månaden. Du kan fråga din mäklare om de erbjuder VPS, eller hyra en enkel Windows-VPS själv (t.ex. via en vanlig VPS-leverantör som har Windows).
3. Den gratis appen **Windows App** från Microsoft, i App Store. (Den hette tidigare *Microsoft Remote Desktop* eller *Fjärrskrivbord*.)

När VPS:en är igång får du oftast tre saker: en **adress** (IP), ett **användarnamn** och ett **lösenord**. Spara dem tryggt.

### Koppla iPhone till VPS:en

1. Installera **Windows App** från App Store.
2. Öppna appen och lägg till en ny dator (ofta en knapp som *Add* eller *Lägg till*).
3. Fyll i adressen, användarnamnet och lösenordet du fick till VPS:en.
4. Anslut. Nu ser du en vanlig Windows-skrivbordsskärm i telefonen. Du kan nypa för att zooma och använda tangentbordet i appen.

Tips: jobba gärna med iPhone i liggande läge, och zooma in när du ska klicka små knappar.

### Installera MetaTrader 5 på VPS:en

1. I Windows på VPS:en: öppna webbläsaren.
2. Gå till **din mäklares hemsida** och ladda ner **MetaTrader 5 för Windows** (inte iPhone-appen).
3. Installera programmet, öppna det och logga in på ditt **demokonto**.
4. Kontrollera att det står något i stil med **Demo** vid kontot. Inte “Real” eller “Live”.

När det här är klart kan du låta MT5 vara igång på VPS:en dygnet runt. Du behöver bara öppna Windows App när du vill ändra något. Till vardags räcker iPhone-appen + notiserna.

**Billigare alternativ:** MetaQuotes egen VPS inne i MT5 kostar 13 USD i månaden (10,83 USD vid längre period, kollat 2 dec 2026). Den kräver att du har en dator med MT5 **en gång** för att flytta över roboten. Steg för steg finns i [README.md](README.md#steg-för-steg-kör-roboten-dygnet-runt-med-metaquotes-vps). Den här guiden är för dig som inte har någon dator alls.

---

## 3. Lägg in roboten, kompilera den och starta den

Gör det här på VPS:en, via Windows App på iPhone.

### 3.1 Hämta filerna

1. Öppna webbläsaren på VPS:en.
2. Gå till GitHub-sidan: [https://github.com/Hevjaza/lejon-mt5](https://github.com/Hevjaza/lejon-mt5).
3. Klicka på den gröna knappen **Code** och sedan **Download ZIP**.
4. Packa upp zip-filen (högerklicka → *Extract All* / *Packa upp alla*).

Du ska bland annat se:

- `MQL5/Experts/LejonTrader/LejonTraderEA.mq5`
- `Presets/LejonTrader_XAUUSD_M15.set` (guld)
- `Presets/LejonTrader_BTCUSD_M15.set` (Bitcoin)
- `Presets/LejonTrader_ETHUSD_M15.set` (Ethereum)

### 3.2 Kopiera roboten till rätt mapp

1. Öppna **MetaTrader 5**.
2. Klicka på **Arkiv (File)** → **Öppna datamapp (Open Data Folder)**.
3. Öppna mappen **MQL5**, sedan **Experts**.
4. Skapa en ny mapp som heter **LejonTrader** om den inte redan finns.
5. Kopiera filen `LejonTraderEA.mq5` in i den mappen.

Tips: kopiera också hela mappen `Presets` till ett ställe du hittar lätt, till exempel Skrivbordet. Du behöver de filerna om en stund.

### 3.3 Kompilera (gör roboten redo)

1. I MT5, tryck **F4**. Då öppnas programmet **MetaEditor**.
2. Till vänster, under **Experts**, öppna mappen **LejonTrader** och dubbelklicka på `LejonTraderEA.mq5`.
3. Tryck **F7** (eller knappen *Compile*).
4. Längst ner i MetaEditor ska det stå **0 errors** och **0 warnings**.
5. Stäng MetaEditor.

Om du inte ser roboten i MT5: öppna **Navigator** (Ctrl+N), högerklicka på **Expert Advisors** och välj **Uppdatera (Refresh)**.

### 3.4 Testa i Strategy Tester (gör det här först)

Det här är en övning bakåt i tiden, med låtsaspengar. Den tar några minuter och säger mycket mer än att “bara slå på roboten”.

1. I MT5, tryck **Ctrl+R** (Strategy Tester).
2. **Expert:** välj **LejonTraderEA**.
3. **Symbol:** välj guld eller krypto. Namnet kan vara `XAUUSD`, `GOLD`, `XAUUSDm`, `BTCUSD`, `ETHUSD` eller liknande – det beror på mäklaren.
4. **Period:** **M15**.
5. Under inställningar / *Inputs*: klicka **Load** (Ladda) och välj rätt `.set`-fil.
6. Välj en period, till exempel de senaste 1–2 åren.
7. **Modelling:** välj om möjligt *Every tick based on real ticks* (mest ärligt). Annars *Every tick*.
8. Sätt till exempel 10 000 i startkapital och tryck **Start**.

Titta på resultatet med lugn. Ett plusresultat i testet är **ingen garanti** framåt. Titta särskilt på den största nedgången (*maximal drawdown*). Om den känns för stor: använd inte roboten med riktiga pengar.

### 3.5 Starta på demokonto, på riktiga kurser

Gör **en symbol i taget**. Börja gärna med guld.

1. Se till att du är inloggad på **demokonto**.
2. Öppna en graf för symbolen, och sätt tidsramen till **M15** (15 minuter). Det väljer du i verktygsfältet eller genom att högerklicka på grafen.
3. Dra **LejonTraderEA** från Navigator och släpp den på grafen.
4. I rutan som öppnas:
   - Gå till fliken **Indata / Inputs**.
   - Klicka **Ladda / Load**.
   - Välj rätt fil: guld, Bitcoin eller Ethereum.
   - Bocka i **Allow Algo Trading** (Tillåt algo-handel).
   - Tryck **OK**.
5. Högst upp i MT5: tryck på knappen **Algo Trading** så att den blir **grön**.
6. Uppe till höger på grafen ska en liten robot/hatt-ikon synas och inte vara röd eller ha ett kryss.

På grafen ska du nu se en statusruta på svenska. Där står trend, spread, dagens resultat och om roboten är **Aktiv** eller **Pausad**.

**Vill du köra flera marknader?** Öppna tre grafer (guld, Bitcoin, Ethereum), släpp roboten på varje, och ladda rätt `.set`-fil på varje. Varje fil har ett eget magiskt nummer, så de blandar inte ihop sina affärer.

Lämna MT5 igång på VPS:en. Stäng inte av Windows där, och logga inte ut om det stänger programmen. Du kan däremot stänga Windows App på iPhone – VPS:en fortsätter köra.

---

## 4. Koppla push-notiser till iPhone

Då får du ett meddelande i fickan när roboten öppnar en affär, flyttar stoppet till break-even, stänger en affär, eller når den dagliga förlustgränsen.

### Steg A – hämta ditt MetaQuotes ID i iPhone-appen

1. Installera **MetaTrader 5** från App Store (om du inte redan har den).
2. Logga in på **samma demokonto**.
3. Gå till **Inställningar** (kugghjulet).
4. Öppna **Meddelanden** / **Messages** / **Chat** (formuleringen kan skilja lite mellan versioner).
5. Där står ditt **MetaQuotes ID**. Det är en rad siffror. Kopiera det.

### Steg B – klistra in ID:t i MT5 på VPS:en

1. Öppna MT5 på VPS:en (via Windows App).
2. Gå till **Verktyg (Tools)** → **Alternativ (Options)**.
3. Öppna fliken **Meddelanden (Notifications)**.
4. Bocka i att **push-notiser** är på.
5. Klistra in ditt **MetaQuotes ID**.
6. Tryck på knappen **Test**. Ett testmeddelande ska dyka upp på iPhone.

Om testet inte kommer fram: kolla att iPhone-appen får skicka notiser (iPhone: Inställningar → Aviseringar → MetaTrader 5), och att ID:t är rätt kopierat utan extra mellanslag.

I robotens statusruta ska det efter en lyckad koppling stå **Push till iPhone: På**.

---

## 5. Checklista innan du ens tänker på riktiga pengar

Gå igenom den här listan i lugn och ro. Hoppa inte över den.

- [ ] Roboten körs på ett **demokonto**, inte ett riktigt konto.
- [ ] Du har testat i **Strategy Tester** och tittat på både vinst *och* största nedgång.
- [ ] Roboten har fått köra live på demo i **minst 2–4 veckor**, med samma inställningar som du tänkt använda.
- [ ] Knappen **Algo Trading** är grön, och statusrutan på grafen ser rimlig ut.
- [ ] Push-notiserna fungerar på iPhone (du har fått ett testmeddelande).
- [ ] VPS:en är på dygnet runt, och MT5 startar gärna automatiskt om Windows startas om.
- [ ] Du förstår att **tidigare resultat inte är en garanti**.
- [ ] Du skulle aldrig sätta in pengar du inte har råd att förlora.

**Demolåset** i roboten är på som standard. På ett riktigt konto vägrar den att öppna affärer så länge den inställningen är på. Det är meningen. Stäng inte av den bara för att “se vad som händer”.

Om du någon gång i framtiden, efter en lång och ärlig demoperiod, själv väljer att prova med små riktiga pengar: gör det med ögonen öppna, med samma bromsar, och med pengar som får gå till noll utan att det påverkar ditt liv.

---

## Om något inte fungerar

**“DETTA ÄR INTE ETT DEMOKONTO”**
Du är inloggad på ett riktigt konto. Byt till demokonto. Ändra inte demolåset.

**Inga affärer på flera dagar?**
Det kan vara helt normalt. Roboten väntar på rätt läge. För guld handlar den dessutom bara ungefär 08:00–20:00 servertid. Kolla statusrutan: den talar om om roboten är pausad (spread, klockan, dagsgräns, och så vidare).

**“Spreaden är för stor”**
Just då är skillnaden mellan köp- och säljpris högre än inställningen. Vanligt runt nyheter eller på natten. Vänta, eller justera maxvärdet försiktigt om din mäklare alltid har högre spread än filen räknar med. Titta först på den faktiska siffran i statusrutan.

**Push kommer inte fram**
Gör testknappen i MT5 på VPS:en igen. Kontrollera MetaQuotes ID och iPhone-aviseringar.

**Jag hittar inte symbolen XAUUSD / BTCUSD / ETHUSD**
Mäklaren har ett annat namn. Sök efter *Gold*, *XAU*, *BTC* eller *ETH* i Market Watch (Ctrl+M). Roboten fungerar på det namn som grafen har.

**Robotikonen är rött eller har ett kryss**
Algo Trading är av, eller roboten fick inte tillåtelse när du släppte den på grafen. Dra den till grafen igen, bocka i *Allow Algo Trading*, och gör knappen grön.

---

## Kom ihåg

LejonTrader är ett verktyg med bromsar, inte en pengamaskin. Den följer enkla, synliga regler. Den är inte “AI”, och den kan ha både plus- och minusperioder.

18+. Ingen vinstgaranti. Bara demokonto först. Bara pengar du har råd att förlora.

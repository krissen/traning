# tRäning — Changelog

## 2026-12-29 — Vilodag, inte inkomna pass och tunt underlag

- **Dagsformen kräver HRV, sömn eller vilopuls.** Handledstemperatur och träningsbalans räcker inte längre till färg och poäng. Alla ytor säger då att dagsformen inte kan bedömas än, och ingen uppdateringsnotis går iväg förrän något av måtten har kommit.
- **En dag med enbart lugn gång är en vilodag.** Lugn gång är högst 20 i träningsbelastning (TRIMP). Kvällssummeringen kan då ge rådet om kvalitetspass eller tävling, om telefonen har levererat på kvällen.
- **Kvällssummeringen säger aldrig "Vilodag." om dagen i dag.** Utan pass säger den att inga pass har kommit in ännu.

## 2026-12-29 — Notiserna ryms och håller språket

- **Ingen notis är längre än 255 tecken.** Telefonen visade inte mer. Meningarna har en prioritet, och det som inte ryms utelämnas helt i stället för att klippas. Vayu och dashboarden visar hela texten.
- **Nya lydelser i hela kedjan.** Texterna följer språkreglerna: inga tankstreck, mellanrum före procenttecken, tidsadverb i två ord och inga egna facktermer eller tekniska rester. Raden om annat än löpning börjar med sportens namn, och mellanzonsmeningen säger vilka löppass den gäller.
- **Felnotiserna från tjänsterna är korta och på svenska** och klipps inte mitt i ett ord.
- **Testsviten körs som en fast testperson,** så att utfallet inte beror på utvecklarens inställningar.

## 2026-12-29 — Hela natten, från rätt källa

- **Nattens källa är AutoSleep, därefter klockan och sist Sleep Cycle.** En källa hoppas över när den bara har tid i sängen, när den bara fångat en tupplur eller när den slutar mer än en timme före en annan. Sömnfaserna tas från klockan när den har faser för minst halva natten.
- **Hela natten räknas.** Sömn i flera block läggs ihop, och samma segment räknas en gång. Vid ny import blir omkring 950 äldre nätter mer än en timme längre och 24 mer än en timme kortare. Mätt sömn går före en längre tid i sängen.
- **Natten blir densamma oavsett hur den levererats,** i en fil eller flera, i en omgång eller flera och i vilken ordning som helst.
- **Enskilda nätter kan avgöras för hand** i `$TRANING_DATA/kristian/sleep_exceptions.csv`, med natt, källa och skäl.
- **Mottagaren sparar en sömnfil per natt** och behåller den fullständigaste leveransen av varje post. Pipeline-guiden beskriver en automation som skickar råa sömnsegment, så att AutoSleep kommer med.
- **Dagens sömn räknas som saknad före kl. 06,** eftersom natten då ofta pågår. Dashboarden byggs om 06:05.
- **Sömnpoängen räknar andelen djup och REM på fasernas egen summa.** En natt utan faser får inte längre avdrag, vilket ändrar poängen för äldre dagar.
- **Vid utrullning behövs ingen särskild tvångsimport.** Den första importen med ändrade filer läser alla sömnfiler, väljer om alla nätter och tar längre tid än vanligt. Därefter ligger underlaget i `cache/sleep_candidates.RData`. `traning import health --force` gör om allt på begäran.

## 2026-12-28 — Epokerna i bredd

- **Distans × tempo per epok behåller sin form.** Panelerna ställs i bredd så långt fönstret räcker, fyra på en bred skärm, två gånger två på en mellanbred, och under varandra på telefonen. Förut sträcktes varje panel över hela bredden.

## 2026-12-28 — "OK" och "Drar ner" följer poängen

- **Dagsformens orsaker och dom har samma källa.** En komponent med poäng under 50 står under "Drar ner:", och har en gul eller röd dag ingen sådan anges den lägsta som orsak. Förut gick uppdelningen på egna flaggor: en natt på 3 timmar kunde stå under "OK:" samma morgon som den drog domen från grön till gul, och 57 av årets 172 nedsatta domar saknade uppgiven orsak.
- **Gäller morgonnotisen, uppdateringsnotisen, Vayus `get_form` och dashboardens dagsformskort.** De röda sömnstaplarna i beredskapsgrafen följer samma regel.
- **Sju timmars sömn eller mer kallas aldrig "kort sömn".**

## 2026-12-28 — Shiny-appen är borttagen

- **Dashboarden är den enda webbsidan.** Shiny-appen `tRanat`, tjänsten `traning-shiny`, kommandot `traning shiny`, importfliken och de paket som bara appen använde är borta. `deploy.sh code` stänger tjänsten på servern. Import görs från kommandoraden som förut.
- **Adressen utan sökväg leder till `/app/`.** Caddy ska peka om till mottagarens port, se pipeline-guiden.

## 2026-12-28 — Notiserna säger inte mer än underlaget bär

- **Tunt underlag ger ingen dagsform.** När bara en komponent finns, oftast träningsbalansen innan telefonen har synkat, säger morgonnotisen, Vayu, dashboarden och kvällssummeringen samma sak: "Dagsformen kan inte bedömas än — HRV/sömn/vilopuls saknas." Ingen färg, ingen poäng och inga råd. Dagar med en enda komponent visas inte längre som bedömda i beredskapsgraferna.
- **"Vilodag." sägs bara när passen har haft chansen att komma in.** Har telefonen inte levererat pass efter kl. 18 säger kvällssummeringen "Inga pass har kommit in ännu." Under 90 kvällar sade den "Vilodag." 20 gånger, och alla 20 dagarna hade pass.
- **Rättad summering.** Kommer dagens pass in efter kvällssummeringen skickas en rättad summering, högst en per dag och inte efter midnatt.
- **Passnotisen tiger om dagsformen** när dagens hälsodata saknas.
- **Vayu ger `null` i stället för texten "NA"** för tal som saknas.

## 2026-12-28 — Periodens sista dag ingår

- **En period innehåller sin sista dag överallt**, i dashboarden, kommandoraden och Vayu. En period "till i dag" tar med dagens pass.
- **`--before 2025` och `--before 2026-03` går till årets och månadens sista dag.** `--span` räknar in startdagen, så `--after 2023-01 --span 3m` slutar 31 mars.
- **Förvalen i dashboarden har lika många dagar som de heter.** "7 dagar" är sju kalenderdagar, i dag inräknad, liksom datumperiodens knappar.

## 2026-12-28 — Dashboarden putsad

- **Sport-mix och Träning visar samma kroniska belastning.** Gång och Totalt räknar nu vardagsrörelsen på båda flikarna; förut skilde upp till 43 poäng. Vayus `get_sport_ctl_overlay` följer med.
- **Tomma urval töms på alla flikar.** En sportgrupp utan pass eller en period utan data visar att data saknas i stället för föregående urvals bild.
- **Tydligare grafer.** Röda sömnstaplar förklaras, noten om SDNN och RMSSD visas bara när båda måtten finns i perioden, korten i en rad är lika höga, och bara klockbyten namnges i Sömn och VO2max.
- **Bygget räknar belastning, recovery HR och beredskap en gång** i stället för flera, med samma resultat.

## 2026-12-28 — Ny dashboard, flikarna Sport-mix och Tävling

- **Sport-mix i den nya sidan.** Fördelning per period och mått, kronisk belastning per sport och aktivitetskalender. Fliken ritas på 0,4 s mot 2,0 s i Shiny.
- **Tävling i den nya sidan.** Veckoplan med nedtrappning och tävlingsberedskap för valt datum, distans och antal nedtrappningsveckor. Ogiltiga värden ger ett besked på svenska.
- **Alla flikar finns nu i den nya sidan.** Inga länkar går längre till Shiny-appen.
- **Dashboardens datafiler byggs snabbare.** Vilopulsen slås upp med binärsökning, med samma resultat som förut.
## 2026-12-28 — Samlade mindre rättningar

- **Dagsformstexten beskriver träningsbalansen med notisernas ord.** "Lättare period än vanligt" kunde stå bredvid "mer än vanligt"; nu används samma band som i notiserna ("i balans", "tyngre period").
- **Garmin-larmet upprepas inte var 15:e minut.** Ett inloggningsfel larmar genast, sedan högst var sjätte timme, och ett besked kommer när inloggningen fungerar igen.
- **Kommandoraden visar varningar när de uppstår** i stället för att bara räkna dem i slutet.
- **Rå sömndata utan tid i sängen eller utan sovsteg ger inte längre varningar** vid import.
- **`--repair-hr` räknar om pass som cacherna gett upp om** ("utan puls"), både för pulszoner och decoupling.
- **Belastningskvotens rad i notisen läser samma gränser och ord som dashboarden.**
- **Dashboardbygget läser allt från den utpekade datakatalogen,** även när miljövariabeln pekar på en annan.
- **Testerna skriver inte i den riktiga cachen** och klarar sig utan riktiga data: `garmin_json.RData` hamnade utanför sandlådan, och paneltesten och bryggtesten har fått egna fixturer.

## 2026-12-27 — Ny dashboard, flikarna Hälsa och Prestation

- **Hälsa i den nya sidan.** Dagsformen med samma text som notisen, beredskap i fyra paneler, vilopuls, HRV, sömn och VO2max, med klockbyten utmärkta. Fliken ritas på 0,4 s mot 3,6 s i Shiny.
- **HRV visas som två mått.** SDNN före 26 september och RMSSD efter ritas som skilda linjer, och nätter som inte kan bedömas är gråmarkerade med förklaring.
- **Prestation i den nya sidan.** Efficiency Factor, Heart Rate Efficiency, aerob decoupling, pulszoner och recovery HR per sport. Fliken ritas på 0,2 s mot 2,7 s i Shiny.
- **Översikten räknar om efter en uppdatering av koden.** Sparade nyckeltal från en äldre version används inte längre.

## 2026-12-27 — HRV-grafen ritas igen

- **HRV-grafen kraschade när perioden innehöll ett klockbyte.** Felet kom med omläggningen av HRV samma dag och gällde Shiny-appens hälsoflik.

## 2026-12-27 — Dagsformen räknar på rätt data

- **Vilopulsen jämförs med den egna.** På servern saknades filen med vilopulshistorik, så dagsformen jämförde mot fast 50 slag. Nu hämtas baslinjen ur hälsodatan (snitt 54,7). 87 av de senaste 365 dagarna byter färg, 78 av dem från gul till grön.
- **HRV mäts som i litteraturen.** Från 2026-09-26, när klockan började leverera RMSSD, används det måttet; dessförinnan SDNN, som en egen serie som aldrig blandas med den nya. Dygnsvärdet är nattens medel i stället för dygnets första mätning, och dagsformen bedömer veckans medel mot den egna normalzonen. De första 20 dygnen efter bytet saknar HRV i poängen. Det som tidigare kallades RMSSD i kod och svar var SDNN; namnen är rättade. Definitionen och vad som är belagt står i `docs/dev/hrv-definition.md`.
- **Raden "HRV sjunkande trend" är borta.** HRV-delen bedömer själv veckan, och trendraden larmade oftast när HRV inte var flaggad.
- **Sömnen tas från en källa per natt.** När flera appar rapporterat samma natt blev sömnen ett medelvärde av dem, klockslagen inräknade; en natt på 5,5 timmar och en tupplur kunde bli 3,2 timmars sömn. 52 nätter det senaste året ändras.
- **Passens sekunddata hör till rätt pass.** Inspelningarna låg förskjutna mot passlistan sedan i våras, så pulszoner och pulsdrift räknades på fel pass för nästan hela historiken. Uppgiften från augusti om att en förskjuten cache rättas vid nästa inläsning stämde inte. `scripts/myruns_pairing.R` parar om dem efter starttid, och `traning doctor run --check recordings` larmar om det händer igen.
- **Zoner och pulsdrift följer passet, inte radnumret**, så en ny import mitt i historiken flyttar dem inte.
- **Dygnssummor räknas en gång.** Minuter som två källor levererat, till exempel steg från klocka och telefon, summerades dubbelt. Nu räknas den största källan per minut. `scripts/health_day_totals.R` jämför cachen med dygnsfilerna.
- **Diagram utan data säger det.** 189 av 2 028 kombinationer av panel, period och sport gav ett fel i stället för ett diagram, och fem hälsopaneler en tom yta. Alla säger nu att data saknas.
- **Översikten är färsk efter varje import**, också efter en hälsopush; förut räknades den om först vid nästa besök.
- **En hälsopush utan nya data ger svar.** Den skrev text där mottagaren väntade JSON, så svaret kastades och ingen notis kunde skickas.
- **Testerna rör inte den riktiga datakatalogen.**
## 2026-12-27 — Ny dashboard, flikarna Utveckling och Löpprofil

- **Utveckling i den nya sidan.** Löpande månad och år mot tidigare år, hela år, månadens pass, tempo över åren och valfri datumperiod, med datatabeller. Fliken ritas på 0,2 s mot 1,3–1,7 s i Shiny.
- **Löpprofil i den nya sidan.** Tempofördelning per år, längsta pass, säsongsmönster, veckokilometer och distans mot tempo per epok. Fliken ritas på 0,2 s mot 1,7–2,0 s i Shiny.
- **Tal skrivs på svenska i alla grafer:** 2 500 och 4,5 på axlar, i etiketter och i tabeller.
- **"Km/dag" i månads- och årsrapporterna delar med rätt antal dagar.** Rättningen gäller även kommandoraden och Vayu.
- **"Längsta pass" i tempografen gäller alla pass,** inte bara dem med tempo mellan 2:30 och 10:00 min/km. För cykling visade grafen 25 km när staplarna visade 71 km.

## 2026-12-27 — Ny dashboard, andra fliken: Träning

- **Träning i den nya sidan.** Fitness, trötthet och form (PMC), belastningskvot (ACWR), monotoni och belastning samt förändring i mediantempo per vecka, med datatabeller. Fliken ritas på en tredjedels sekund mot 0,7–1,2 s i Shiny.
- **Korten och diagrammen visar samma tal.** Korten för fitness, form och belastningskvot gäller alla sporter och säger det, och de öppnar diagrammet för just alla sporter. Förut pekade de mot löpningens diagram, där talen var andra.
- **Belastningskvoten beskrivs som i notiserna.** Zonerna heter "mindre än vanligt", "som vanligt", "mer än vanligt" och "klart mer än vanligt" i stället för att tala om överbelastning; gränserna är tumregler och sidan säger det.
- **Ett tomt urval säger att data saknas** i stället för att visa ett tomt diagram.

## 2026-12-27 — Ny dashboard, första fliken: Översikt

- **Översikt visas direkt.** Den nya sidan under `/app` läser färdigräknade datafiler i stället för att låta R räkna vid varje besök. Översikt ritas på 0,2–0,3 s mot knappt 3 s i Shiny, och byte av period tar några hundradelar. Sidan är 317 kB vid första besöket mot 1,5 MB.
- **Diagrammen går att zooma och panorera.** Period och sport väljs som förut, och egna datumspann fungerar. Övriga flikar länkar till Shiny tills de är ombyggda; Import-fliken utgår.
- **Datafilerna byggs om av sig själva** efter varje import och vid midnatt (`cli.R --dashboard`).
- **Formkortet säger samma sak som notiserna.** Kortet för träningsbalans har samma indelning och ordval som tillståndsraden i notiserna, i både den nya sidan och Shiny.
- **Långa pass visar hela tiden.** Ett pass över en timme visades utan timmarna (2:19:21 som "19:21") i passlistan. Rättat i både Shiny och den nya sidan.
- **Dagsformen räknas även när ett hälsomått aldrig mätts**, i stället för att falla.
- **Mätverktyg.** `scripts/measure_app_perf.py` tar tid på varje vy i båda apparna, och `scripts/check_dashboard_parity.py` jämför det sidan visar med R för varje period och sport.

## 2026-12-27 — Notiserna ger ett besked, inte två

- **Tillståndsraden skrivs ur en enda hållning.** Dagsform, träningsbalans och dagstyp vägs ihop innan något sägs, så en gul dagsform står inte längre bredvid "bra läge för kvalitet eller tävling". Uppmaningen till kvalitet kräver grön dagsform på en vilodag. Gäller kvällssummeringen och passnotisen.
- **Interna beteckningar skrivs inte ut.** "(partial)" är borta; det som saknas namnges ("sömn saknas än"). CTL-talet står inte längre i raden.
- **Utvilad är inte samma sak som otränad.** Har träningsmängden minskat över fyra veckor säger notisen det i stället för att föreslå tävling. "Bygg-fas" bedöms vecka mot vecka, så en enstaka vilodag ändrar inte beskedet.
- **Morgonnotisen motsäger inte sin egen dom.** Belastningsraden säger hur senaste veckan förhåller sig till fyraveckorssnittet, utan utsaga om återhämtning och utan skadetröskel. Rådet "ta det lugnt idag" vid sjunkande HRV ges bara när dagsformen är gul eller röd, och alkoholradens jämförelse utelämnas då.
- **Träningstermer i ord.** "Träningsbalans" och "gårdagens belastning mot dagssnittet" ersätter TSB, TRIMP och ATL i morgonnotisen.

## 2026-12-27 — Mottagaren tappar inte data och döljer inte fel

- **Datafiler skrivs atomiskt.** Ett avbrott mitt i en skrivning lämnar inte längre en halv dygnsfil efter sig, och ett dygn som inte går att läsa fäller inte resten av leveransen.
- **Hälsofiler ligger kvar i kön tills importen lyckats.** Tidigare försvann de om importen föll eller mottagaren startades om under tiden.
- **En notis räknas som skickad först när den gått fram.** Morgonnotisen uteblir inte längre för dagen om Home Assistant var nere just då, och kvällssummeringen och mottagaren skriver inte över varandras tillstånd.
- **Ett halvhämtat Garmin-pass hämtas igen**, och pass som hunnit hämtas före en hastighetsgräns importeras ändå.
- **Fel syns som fel.** Garmin-timern, kvällssummeringen och nattens push larmar när de faller, och timern skickar inte längre en gammal passanalys efter en misslyckad hämtning. `traning sync all` avslutas med felkod när ett steg misslyckas.
- **`traning sync` importerar alltid**, även när datan kom via `git pull`.
- **Samma HRmax-modell överallt.** `BIRTH_YEAR` ligger i den gemensamma miljöfilen, så dashboard och notiser räknar som Vayu.
- **Indata som blir sökvägar kontrolleras**, och API-nyckeln jämförs i konstant tid.

## 2026-12-15 — Saknade passdagar påminner tills de är ifyllda

- **Påminnelser när en dags pass inte kommit fram.** Health Auto Export skickar bara pass från i går och i dag, så en dag går förlorad när telefonen är tyst hela dagen efter. Kl. 22 kommer en enda uppmaning att öppna appen, om dagen ännu går att rädda. Saknas dagen ändå kommer en notis varannan timme och mail morgon och kväll, tills den är ifylld.
- **`traning fetch missing-workouts` fyller i luckorna.** Kommandot jämför telefonen med det som är sparat, hämtar det som saknas i sekundupplösning och avslutar påminnelserna. Garmin Connects kopior hoppas över.

## 2026-10-30 — Morgonprosan säger inte längre två saker samtidigt

- **Belastningsflaggan beskrivs som akut volym, inte TSB.** Flaggan
  tänds av gårdagens TRIMP mot ATL, men etiketten sa "hög belastning
  (TSB +N)" — två oförenliga begrepp när TSB samtidigt var positiv.
  Den flaggade raden visar nu "hög akut volym (gårdagens TRIMP X mot
  ATL Y)"; den ostörda raden behåller TSB-läsningen.
- **HRV-trenden får en divergensnot.** Ligger dagens HRV över
  7d-snittet men veckolutvecklingen pekar nedåt skrivs båda ut, i
  stället för att trendraden motsäger en "OK"/"stark" HRV-komponent.
  HRV-komponenten visar också 7d-SD, så tröskeln bakom OK/svag går att
  förstå.

## 2026-10-30 — Summaries får kanoniska kolumntyper vid laddning

- **En normalisering i `my_dbs_load()` så konsumenterna kan lita på
  typerna.** Äldre cachar och handbyggda frames kan bära `sport` som
  factor eller måttkolumner som text; de kommer nu ut som character
  respektive numeric. `difftime`- och logiska kolumner behåller sina
  typer, och ett otolkbart värde blir `NA` med en varning per kolumn i
  stället för att göra hela cachen oläsbar. Den lokala skydden i
  prosakoden kan fasas ut efter hand.

## 2026-10-30 — Tidsstämplar och stuck-detaljer utan tidszonsglidning

- **`/v1/status` skickar UTC med explicit offset.** Alla tidsfält
  (`last_received`, `last_import`, `last_workouts_import`,
  `last_workouts_import_ok`) är nu offset-medvetna. R-kontrollen
  accepterar både det nya formatet och det gamla naiva under
  övergången, så en kontroll från en annan tidszon räknar rätt ålder.
- **Stuck-flödet visar senaste lyckade importen i detaljfälten.**
  `last_data` / `age_hours` / `source` beskrev tidigare den senaste
  ankomsten medan prosan sa att den inte kunde läsas in. De följer nu
  `last_workouts_import_ok`, samma bevis som verdictet bygger på.

## 2026-10-30 — Mottagaren tappar inte tysta metrics eller framgångsstämpeln

- **Skippade metrikgrupper räknas och loggas med råa nycklar.** Om
  Health Auto Export byter namn på ett fält inuti en metric accepterades
  pushen tidigare med 200 medan hela gruppen hoppades över tyst. Nu
  loggas antal sparade/hoppade grupper och deras nycklar, och
  `/v1/health` svarar med `metrics_received`, `metrics_saved` och
  `metrics_skipped`.
- **Senaste lyckade workout-import överlever omstart.** Tidsstämpeln
  ligger nu i `.pending_state.json` vid sidan av den väntande kön, så en
  import som fastnat över flera receiver-omstarter fortfarande kan
  upptäckas.

## 2026-10-11 — Hela gårdagen kommer fram

Hälsoexporten från telefonen gällde bara innevarande dygn, och iOS
pushar glest. Allt efter dygnets sista push gick förlorat: pulsen den
9 oktober slutar 02:06. Det gällde även drycker som loggas på kvällen
eller dagen efter.

- **Två nya automationer i Health Auto Export.** "Backsync" skickar
  gårdagens puls, HRV, vilopuls, steg, aktiv energi och basalenergi i
  sin helhet, och "Vätska" skickar alkohol och energi för de senaste sju
  dygnen. Uppsättningen står i `docs/user/pipeline-setup.md`.
- **Ett helt dygn ersätter det som redan fanns.** En push till
  `/v1/health?authoritative=day` ersätter de dygn den täcker i stället
  för att lägga till. En minut som dagens push fångade halvfärdig
  räknas då inte två gånger när gårdagens kompletta minut kommer.
  Används bara av Backsync, vars fönster är verifierat som ett helt
  kalenderdygn. Markeringen kan också skickas som headern
  `authoritative: day`, som är vad automationens nyckel/värde-fält i
  appen ger.

## 2026-10-11 — Alkoholsiffror som håller trots luckor i synken

En lucka i synken från telefonen visades som nyktra kvällar, och sedan
Health Auto Export 10.0.4 räknades varje kväll om från antal glas i
stället för från DrinkControls egen energisiffra.

- **En dag utan registrering är tom, inte noll.** DrinkControl skriver
  en uttrycklig nolla för varje dag som markerats som alkoholfri, så en
  dag helt utan prov är en lucka i datan. Den visas som tom och räknas
  aldrig som nykter kväll i baslinjen.
- **En vecka med en saknad kväll har ingen veckosumma.** Glas, gram,
  kcal och andel av energiförbrukningen lämnas tomma för en sådan vecka,
  och måndagsraden om förra veckan uteblir. Veckotabellen har en ny
  kolumn, `Saknade dagar`.
- **Gram räknas åter från appens egen energi.** Energiprov utan
  källangivelse (HAE 10.0.4) räknas som alkoholenergi när en registrerad
  dryck finns samma dag och minut, så nätterna flaggas inte längre som
  beräknade.

## 2026-09-25 — Vilken klocka satt på handleden

Firmware- och klockbyten kan ändra hur ett mått som puls eller kadens
räknas fram, utan att något i själva träningsdatan säger det. En
dryg puls-drift kan lika gärna bero på en ny watchOS-version som på
formen. Nu finns en daterad logg över vilken enhet och vilken
OS-/firmwareversion som satt på handleden när, så en sådan förändring
går att slå upp i stället för att gissas på.

- **`kristian/devices.csv` — en daterad enhetslogg.** En rad per
  förändring: datum, plattform (`apple_watch`/`garmin`), modell,
  OS-/firmwareversion, hur säkert datumet är (härlett ur data eller en
  manuell uppskattning), varifrån raden kommer, och en fri anteckning.
- **`traning device list` / `device add` / `device scan`.** `list`
  visar loggen, nyast först. `add` loggar en enhet för hand, som
  komplement när ingen av källorna nedan täcker ett byte. `scan
  [--source fit|tcx|healthkit|all] [--apply]` härleder byten ur de
  historiska arkiven; dry-run som standard.
- **Garmins enhetshistorik 2006–2024 är kartlagd.** Härledd ur både det
  gamla FIT-arkivet (som bara täcker fr610/fr620-eran) och hela
  TCX-arkivet, sammanslagna så att samma byte inte räknas två gånger.
- **Nya Garmin-byten loggas automatiskt.** Varje `traning fetch garmin`
  läser den nedladdade aktivitetens enhetsinformation och lägger till en
  rad om den skiljer sig från vad som redan står i loggen — inget
  manuellt steg krävs för Garmin.
- **Apple Watch-historiken 2016–2026 är kartlagd.** Health Auto
  Export — den löpande hälsoexporten `traning fetch health` bygger
  på — bär inte med sig modell eller OS-version, men Apples
  fullständiga hälsoexport gör det. Härledd därifrån: Series 2,
  Series 4, Ultra (gen 1), och watchOS-versionen för varje byte.
  Exporten ligger uppackad på kailash, en ny datumkatalog per export;
  `traning device scan --source healthkit` skannar den.
- **Bytena syns nu där nivåskiften tolkas.** Hälsoplottarna (vilopuls,
  HRV, sömn, VO2max) visar Apple Watch-byten, EF och decoupling visar
  Garmin-byten. Vid täta byten får bara klockbyten etikett; firmwarebyten
  blir tunna linjer. Vayus svar nämner byten inom den period svaret
  gäller, och räknar firmwareuppdateringar när de är många. Ingen logg:
  inget ändras.

## 2026-09-06 — Kvällarna kommer fram hela

Alkoholsiffrorna från den första veckan var för låga, och några dygn var
för höga. Båda felen låg i hur hälsodata sparas: samples som delade
sekund skrevs över varandra, och samma dygn kunde landa två gånger i två
olika former. Nu kommer varje glas fram en gång.

- **Flera glas i samma sekund överlever.** DrinkControl skriver ett
  energisample per glas och stämplar en hel inmatning med samma sekund.
  Lagringen behöll ett av dem, så en kväll med tre glas registrerad i ett
  svep blev ett glas. Kvällar med två identiska glas — samma öl två
  gånger — kommer också fram som två. Uppmätt på de sexton backfillade
  dygnen gav felet 1,7 till 10 gram per glas där de verkliga siffrorna
  ligger på 10,0.
- **Hälsofiler som hämtats vid sidan om kan läsas in med ett kommando.**
  `traning import canonical <fil eller katalog>` lägger in en export som
  inte kommit via den vanliga vägen — en manuell hämtning ur appen, ett
  återfunnet arkiv — och den dedupliceras precis som en automatisk push.
  Tidigare krävde det ett engångsskript.
- **En manuell hämtning kan uttryckligen ersätta ett dygns värden.** Den
  automatiska exporten skickar ett hopslaget värde per minut, en manuell
  hämtning skickar glasen var för sig, och båda hamnar i samma fil, så
  dygnet räknas två gånger: 2026-09-05 blev tolv glas i stället för sex.
  `traning import canonical --replace-source-days` låter den hämtade
  filen gälla för de dygn och den källa den täcker, medan andra källor
  lämnas orörda. `--dry-run` visar först exakt vad som skulle bytas ut.
  Inget sådant sker automatiskt: ett hopslaget värde och ett verkligt går
  inte att skilja på innehållet, så att gissa vore att riskera radera ett
  riktigt glas. Ligger ett misstänkt hopslaget värde bland detaljerade
  poster säger loggen till, med metrik, datum och minut, men rör
  ingenting.
- **Källan säger mer om drickandet än vad som antagits.** Varje
  energipost bär drycktyp, volym och alkoholhalt, till exempel "beer,
  660ml 5,0%", och tidsstämpeln är när glaset registrerades i appen — inte
  när exporten kördes, vilket designen tidigare utgick från. Ingenting av
  det visas ännu någonstans; det som ändras är vad som går att bygga
  härnäst, och det står i `docs/roadmap.md`.

## 2026-09-05 — Vad kvällen kostade

Alkohol loggas i DrinkControl och skrivs till Hälsa, och därifrån har den
gått rakt igenom tRäning utan att synas någonstans. Nu läses den in, och
morgonen efter en loggad kväll står det i dagsformen hur mycket energi
alkoholen stod för och hur natten ser ut jämfört med dina alkoholfria
nätter. Designen, inklusive vad som medvetet inte byggts, finns i
`docs/dev/alcohol-tracking-design.md`.

- **Gram etanol är det som sparas, inte antal glas.** Ett "glas" är
  definierat av en inställning inne i DrinkControl, som erbjuder 8, 10,
  13,45 och 14 gram beroende på land. Ändras den inställningen byter
  varje historiskt antal betydelse utan att något syns. Grammen räknas
  därför ur appens egen energisiffra vid 7 kcal per gram, vilket är
  oberoende av inställningen, och gram delat med antal återvinner
  inställningen som en gratis rimlighetskontroll. Avviker den mer än 15
  procent flaggas natten och importen säger till. Svenska standardglas
  visas som gram delat med 12, och båda måtten står i notisen: "6 glas
  (5 standardglas)".
- **Energin sätts i relation till din förbrukning.** Alkoholens kalorier
  jämförs med summan av aktiv och basal energi från klockan, dagsraden
  mot ett 28-dagarsmedel och veckoraden mot veckans egen summa. Andelen
  utelämnas hellre än gissas: för tunt underlag, orimliga värden och
  dygn där ett Garminpass finns men klockan inte burits ger ingen
  procentsats alls. `basal_energy_burned` importeras nu, eftersom
  nämnaren kräver den.
- **Återhämtningen jämförs mot dina alkoholfria nätter.** En egen
  baslinje, median över alkoholfria nätter i ett rullande
  42-dagarsfönster, minst 14 nätter, med sjukdomsdagar bortsorterade.
  Dagsformens egna baslinjer är orörda: de ska fortsätta beskriva ditt
  faktiska tillstånd, även när det är påverkat. Vilopuls, HRV och sömn
  nämns i den ordningen, efter hur stort avtryck de har i litteraturen.
- **Raden säger ärligt när ingenting hänt.** Återhämtningsjämförelsen
  skrivs bara ut när minst ett mått ligger tydligt sämre än vanligt.
  Annars står det att måtten inte ligger sämre än vanligt, och saknas ett
  mått utelämnas det helt i stället för att få en platshållare. Vid noll
  glas är raden tyst, och utanför en period där du faktiskt loggar är den
  också tyst, eftersom en utebliven registrering inte är samma sak som en
  alkoholfri kväll.
- **Måndagen får en veckorad.** Hur många kalorier alkoholen stod för,
  fördelat på hur många kvällar, hur stor andel av veckans förbrukning
  och hur många alkoholfria dagar veckan innehöll. Veckan räknas på
  kvällarna, så en söndagskväll hamnar i den vecka den inträffade.
- **Vayu svarar på frågor om alkohol.** `get_alcohol` ger en rad per natt
  eller per vecka, med glas, standardglas, gram, kalorier, andel av
  förbrukningen och morgonens avvikelser. Inga riskgränser, inga
  rekommendationer och inga serier att hålla igång: den enda
  jämförelsepunkten är dina egna alkoholfria nätter.
- **En trasig exportfil stoppar inte längre inläsningen.** En avhuggen
  JSON-fil under `canonical/` avbröt hela hälsoimporten och kostade alla
  andra filer i samma svep. Nu hoppas den över med en varning som namnger
  filen och felet, och resten läses in.

## 2026-08-11 — Vilopulsen kommer fram igen

Sedan början av augusti saknades vilopuls i dagsformen, och orsaken låg
utanför tRäning. Klockan skriver dagens vilopuls till Hälsa vid
lunchtid, men tidsstämplar samplet strax efter midnatt. Health Auto
Exports automatik exporterar "sedan senaste synkronisering" räknat på
samplets tidsstämpel och inte på när det skrevs, så ett backdaterat
värde hamnar permanent bakom fönstret och skickas aldrig. Felet är
anmält uppströms som
[Lybron/health-auto-export#61](https://github.com/Lybron/health-auto-export/issues/61).

- **Exportfönstret är omställt till "Idag" tills felet är rättat.**
  Telefonen skickar då hela dygnets metriker vid varje synk i stället
  för bara det nya, vilket fångar även backdaterade värden.
  Mottagarsidan är oförändrad: allt dedupliceras till en fil per metrik
  och dygn, så varken lagring eller historik växer av omställningen.

## 2026-08-06 — Ett pass, en rad

Apple Watch och Garmin spelar in samma pass var för sig, och båda
inspelningarna hamnade i statistiken. Ett lördagspass i augusti syntes
som två — 5,3 km enligt Garmin och 5,2 km enligt klockan — och samma sak
hade hänt systematiskt i tio år: månadssummor, veckodistanser och
träningsbelastning räknade dubbelt varje gång båda klockorna varit
igång. Nu avgörs det vid inläsningen vilken inspelning som är passet, och
historiken är rensad.

- **Samma pass känns igen även när klockorna inte startades samtidigt.**
  Tidigare krävdes att inspelningarna började inom nittio sekunder från
  varandra, vilket missade det vanligaste fallet: klockorna startas ett
  par minuter isär, eller den ena mitt under passet. Två inspelningar
  räknas nu som samma pass antingen när de börjar nära varandra och
  distans eller tid stämmer, eller när deras klockslag överlappar
  varandra — det senare fångar en handledsklocka som startats en och en
  halv timme in i en löprunda och stoppats i samma sekund som den andra.
  Överlappet gäller bara pass som faktiskt förflyttat dig; ett styrkepass
  som pågått parallellt med en löprunda är två pass, inte ett. En
  inspelning som påstår sig ha tagit fjorton timmar i gånghastighet tros
  inte alls, medan ett verkligt halvdygnslopp gör det.
- **Dubbletten löses oavsett vilken klocka som hinner först.** Apple
  Watch-data kommer via telefonen och Garmin via en hämtning var femtonde
  minut, i praktiken i slumpmässig ordning. Förut städades bara det ena
  fallet, så hälften av dubbletterna blev kvar. Nu avgörs det likadant
  åt båda hållen. Levererar Apple Health två filer för samma pass — den
  egna inspelningen och en spegling via Garmin Connect — behålls den
  fylligaste av dem, oavsett vilken som kom först.
- **En cykeltur och en löprunda är två pass, även när de tar i
  varandra.** Att cykla till spåret, springa och cykla hem ger tre
  inspelningar från samma klocka vars kanter överlappar: cykeln stoppas
  en minut efter att löpningen börjat. Sådana rader lästes som ett och
  samma pass och en av dem försvann — bland dem två hela löprundor.
  Mellan två inspelningar från klockan jämförs nu också vad de säger att
  de är, så tre olika aktiviteter förblir tre pass. Mellan klockan och
  Garmin är etiketterna fortfarande ingen ledtråd: samma joggtur kan
  komma tillbaka som promenad från den ena av dem.
- **Set i följd är inte kopior av varandra.** Ett styrkepass loggas set
  för set — en halv minut i taget, en dryg minut isär, med var sin puls.
  Utan sträcka att jämföra såg de likadana ut som två inspelningar av
  samma pass. Nu krävs att inspelningarna verkligen pågår samtidigt för
  att räknas som samma: två inspelningar av ett pass delar klocka, två
  set efter varandra gör det inte.
- **Garmin har företräde, utom när Garmin bara fångat en bit.** Normalt
  är det Garmins siffror som gäller. Men när klockan startats sent eller
  stoppats tidigt och bara fått med en bråkdel av passet behålls
  handledsinspelningen i stället — annars hade en tio kilometer lång
  runda krympt till de fyrahundrasextio meter Garmin hann med. Har
  Garmin spelat in passet i flera delar räknas delarna ihop, så en runda
  som delats på mitten fortfarande tillhör Garmin.
- **Oklara fall lämnas i fred.** När en inspelning saknar distans, eller
  när en fil verkar höra till två olika pass, går det inte att avgöra
  vilken rad som är dubbletten. Då rörs ingenting, i stället för att
  gissa bort ett pass.
- **`traning dedup` städar historiken.** Kommandot listar vad det skulle
  ta bort och skriver ingenting; `traning dedup --apply` gör
  borttagningen. Det städar både dubbletter mot Garmin och pass som
  klockan råkat spela in två gånger utan att Garmin varit med alls. På
  utvecklingsdatorn försvann 314 Apple Watch-dubbletter och nio
  Garmin-fragment, plus de rena kopiorna — ett fåtal, sedan pass som
  bara råkade ligga nära varandra i tiden slutat räknas dit.
- **Sessionerna pekar på rätt inspelning igen.** Den detaljerade
  pulskurvan för ett pass låg i en lista som sorterades separat från
  passlistan, så kopplingen mellan dem gled isär vid varje sparning.
  Listorna hålls nu ihop, och en cache som redan hunnit glida rättas vid
  nästa inläsning.
- **Importen berättar vad den faktiskt gjorde.** Ett pass som ersätter
  sin dubblett lämnar radantalet oförändrat, och sådana byten sparades
  förut inte alls utan levde bara till nästa körning. Nu sparas de, och
  sammanfattningen räknar de pass som verkligen tillkommit i stället för
  att gissa utifrån hur mycket listan växte — en import med enbart
  Apple Watch-pass rapporterade tidigare ingenting alls.

## 2026-07-24 — Tystnad räknas inte längre som vila

Systemet kunde tidigare inte skilja "du tränade inte" från "ingen data kom
in". När passflödet från Apple Health tystnade fortsatte kvällssummeringen
att rapportera vilodagar, och den dagliga hälsokontrollen lyste grönt hela
tiden — mottagaren svarade ju, tjänsterna var uppe. Nu bevakas varje
datainflöde för sig, och de påståenden som bygger på data hålls inne när
underlaget saknas.

- **Larm när ett datainflöde tystnar.** `traning doctor run` (och den
  dagliga automatiska körningen) kontrollerar nu hur länge sedan det var
  som data faktiskt kom in — hälsomätvärden och pass bedöms var för sig,
  och meddelandet namnger vilket av dem som tystnat. Hälsomätvärden
  kommer flera gånger om dagen och varnar efter 36 timmars tystnad;
  pass kommer bara när du tränat, och tolereras i fyra dygn. Fortsätter
  hälsodata strömma in medan passen uteblir skärps den gränsen till två
  dygn — det mönstret betyder nästan alltid att en enskild automation
  har slutat fungera, inte att du vilat. En import som fastnat — pass
  tas emot men kan inte läsas in — larmar också, även när nya pass
  fortsätter komma in, i stället för att den växande kön får det att se
  ut som om allt flödar.
- **Kvällssummeringen påstår inte längre vila utan täckning.** En dag
  utan registrerade pass skrivs numera som "Inga registrerade pass" med
  besked om att underlaget saknas, i stället för "Vilodag.", när
  passflödet varit tyst. Detsamma gäller när data ligger och väntar på
  att läsas in — då sägs det uttryckligen att inläsningen pågår. En
  äkta vilodag med färsk data ser ut precis som förut.
- **Vila skiljs från missad synk via dagens energiförbrukning.** När
  passflödet är tyst men hälsomätvärdena strömmar in avgörs "vila kontra
  avbrott" av dagens active_energy: ligger den i din översta tiondel för
  de senaste 30 dagarna hände nästan säkert ett pass som inte synkades,
  och dagen flaggas i stället för att kallas vilodag. En dag på vilonivå
  förblir en vilodag. Så en osynkad tung dag (som paddlingen 21 juli)
  fångas medan en verklig vilodag lämnas i fred.
- **Dagsform utan täckning presenteras inte som en siffra.** Beredskapen
  räknas fram ur upp till fem komponenter (HRV, sömn, vilopuls,
  belastning, handledstemperatur). Bygger kvällens verdikt på en enda av
  dem visas varken färg, poäng eller träningsråd — bara att dagsformen
  inte kan bedömas och vad som saknas. Med delvis underlag står verdiktet
  kvar men får med sig vilka komponenter som fattas. Fullt underlag
  formuleras som tidigare. Bakgrunden: kvällen den 21 juli gick det ut
  ett "🔴 Röd 21 — vila eller lugnt imorgon" som byggde på ett enda
  mätvärde; med hela underlaget på plats var dagens verkliga beredskap
  85, grön.
- **Rätt datum i notiser strax efter midnatt.** Data som kom in mellan
  midnatt och 02 på natten daterades en dag för tidigt i den svenska
  texten. Rättat.
- **Tydligare besked på utvecklingsmaskinen.** Färskhetskontrollen kräver
  åtkomst till mottagaren för att kunna uttala sig om pipelinen. Utan
  den svarar den nu "kan inte bedömas härifrån" i stället för att
  felaktigt rapportera en trasig pipeline när det bara är den lokala
  datakopian som är gammal. `.Renviron.example` och
  `docs/user/pipeline-setup.md` beskriver hur en utvecklingsmaskin
  konfigureras för att göra den riktiga kontrollen.

## 2026-07-23 — Alternativträning i kvällssummeringen

Kvällssummeringen är inte längre löpcentrisk. En dag med paddling,
cykling, styrka eller annan träning beskrivs nu kvalitativt och sätts i
veckans sammanhang, i stället för att bara listas som en rad — eller,
som tidigare, kallas "Vilodag".

- **Alternativpass får beskrivning och roll i veckan.** Ett icke-löppass
  klassas på hur länge och hur hårt det var och beskrivs därefter
  ("Mycket långt lågintensivt pass — stor aerob volym", "Hårt
  alternativpass — räknas som kvalitet i veckans dos"), med en
  återhämtningsrad när passet kostar. Saknas puls görs inget
  intensitetspåstående — passet beskrivs bara med vad det var och hur
  länge.
- **Pass räknas per sport och dag.** Ett pass som delats upp i flera
  segment räknas som ett pass och visas som "(N pass)" med summerad
  distans och tid, konsekvent i alla notiser.
- **Ett hårt block färgar dagen.** Om någon del av ett alternativpass
  låg på hög puls beskrivs hela passet som hårt — belastningen
  underskattas hellre än överskattas.
- **Tid visas bredvid distans för långa pass.** Ett pass på 90 minuter
  eller mer visar både distans och tid ("paddling 26,0 km / 6 h 5 min"),
  så ett långt pass känns igen på tiden och inte bara på kilometrarna.
  Gäller även långa löppass.
- **Veckans löpmått är märkta som löpmått.** Kvalitetspass- och
  mellanzon-raderna i veckokontexten säger nu "(löpning)", och en dag
  utan löpning men med hård alternativträning får ändå en veckorad.
  Veckans alternativa dos redovisas i timmar och som andel av
  belastningen.
- **Paddling räknas som kondition.** Kajak, kanot och SUP klassas nu som
  konditionsträning i stället för bollsport, och paddling går att välja
  i dashboardens sportväljare. Fler sporter har fått korrekta svenska
  namn (paddling, rodd, bordtennis, konditionsspel med flera) i stället
  för råa etiketter.
- **Svensk decimalkomma i all text.** Siffror i notiser och rapporter
  skrivs nu med komma ("26,0 km", "6,1 h") i stället för punkt.

## 2026-07-22 — Felsökningsguide för uteblivet HAE-inflöde

Hälsodata från telefonen kan sluta komma utan att något syns som trasigt:
mottagaren svarar friskt, inget felmeddelande visas i appen, och den enda
signalen är att inget nytt landar. Den här ändringen gör det läget läsbart.

- **Felsökningsguide när HAE-data uteblir.** `docs/user/pipeline-setup.md`
  har ett nytt avsnitt som går från serverns bild av läget till telefonen i
  fyra steg: vad mottagaren senast såg, hur utfallet ska tolkas (avvisad
  nyckel, avvisad payload, nätverksfel eller total tystnad), vad som
  kontrolleras på telefonen, och hur man bekräftar att flödet lever igen.
  Avsnittet dokumenterar också att metrik- och passflödena är oberoende och
  kan sluta var för sig, att de vaknar i olika takt efter en appstart, och
  att filerna på disk är det varaktiga beviset — statusräknarna nollställs
  vid omstart och är nollskilda bara fram till importen.
- **Känt felläge: tyst stopp efter appuppdatering.** Efter att Health Auto
  Export uppdaterats kan automationerna ligga vilande tills appen startats
  manuellt en gång. Guiden beskriver hur läget känns igen och åtgärdas.
- **Mottagaren loggar vem som pushar.** Varje push mot `/v1/health` och
  `/v1/workouts` loggar nu klientadress och User-Agent på en egen rad,
  skriven innan payloaden valideras — så även en avvisad push lämnar spår.
  User-Agent bär normalt appens version, vilket gör att ett avbrott i
  efterhand kan jämföras mot en appuppdatering. Övervakningens
  `/health`-anrop loggas inte.
- **Avvisade pushar namnger fältet.** En push som avvisas som felformad
  loggar vilket fält som fällde valideringen och varför, så en ändrad
  payload-form kan läsas direkt ur journalen. Värdena utelämnas medvetet —
  de är hälsodata.
## 2026-07-08 — Snabbare förstasida, förfinad dashboard

Förfining av dashboarden efter moderniseringen. Samma utseende och siffror,
mindre väntan och en tystare webbläsarkonsol.

- **Snabbare förstasida.** Översiktens nyckeltal (fitness, form, ACWR,
  beredskap, veckovolym) förberäknas nu vid import i stället för att räknas
  fram vid varje kall sidladdning, och den 89 MB stora pass-cachen som bara
  Prestation behöver laddas inte längre på förstasidan. Kall laddning gick
  från ~4 s till ~1 s.
- **Nya datumväljare.** Datumperiod-väljarna (Utveckling, Tävling och den
  globala rubriken) byttes till en modern kalenderwidget med svensk kalender
  (månads- och veckodagsnamn). Utseendet och snabbvalsknapparna
  (1v/1 mån/…/Allt) är oförändrade; bytet tar bort de föråldrade varningar
  som den gamla widgeten skrev i webbläsarkonsolen.
- **Ikon och mobilanpassning.** Sajten har nu en egen flik-ikon, och en
  bugg som slog ut mobilanpassningen på små skärmar är rättad.

Prestandaförbättringar och en genomgående konsolidering av backend. Inga
beteendeändringar i utdata utöver de nämnda snabbheterna.

- **Snabbare Vayu/MCP-svar.** R-bryggan som Vayu använder startade tidigare
  en ny R-process och läste in hela paketet vid varje verktygsanrop
  (~1,5 s). Den håller nu en varm, laddad R-process vid liv och återanvänder
  den — efterföljande anrop svarar på ~0,1 s. Färsk data plockas fortfarande
  upp automatiskt (cache-tidsstämplar kontrolleras per anrop), och vid minsta
  problem faller bryggan tillbaka till den gamla vägen, så svar aldrig hänger.
- **Snappigare dashboard.** De tunga panelerna (PMC, ACWR, monotoni,
  decoupling, beredskap) cachar nu sitt resultat, så att byta flik och komma
  tillbaka räknar inte om dem — cachen invalideras korrekt när ny data
  importeras.
- **Konsoliderad backend (internt, beteendebevarande).** Utspridd
  konfiguration samlades i ett centralt inställningsobjekt; tre kopierade
  HAE-nätverksklienter blev en; FastAPI-mottagaren validerar nu inkommande
  data med typade modeller; den varma temapaletten och metrik-taxonomin
  (summametriker) har var sin enda källa i stället för att dubbelunderhållas.

## 2026-07-08 — Robustare datainsamling, korrekt datumgräns, enhetlig datamodell

Beteendeförbättringar och en intern konsolidering av datamodellen.

- **Ofullständiga Garmin-hämtningar återförsöks.** Om detaljer eller TCX
  inte kunde laddas ned för en aktivitet räknades den tidigare ändå som
  hämtad och togs aldrig om — själva träningsdatan (TCX) kunde tyst gå
  förlorad. Nu behandlas en ofullständig hämtning som ej klar och tas om
  vid nästa körning.
- **Köade importer överlever en receiver-omstart.** Väntande hälso- och
  träningsfiler (debounce-kön) sparades bara i minnet och tappades om
  mottagaren startades om medan de låg i kö. Kön persistas nu och
  återupptas vid start.
- **Korrekt datumgräns i sessionsplottar.** Datumfiltret i EF-, HRE-,
  vilopuls- och decoupling-plottarna trunkerade tidigare tidsstämplar i
  UTC, vilket kunde utesluta en session nära lokal midnatt från en
  from-gräns. Jämförelsen sker nu i lokal tidszon.
- **Enhetlig datamodell (internt).** Analys- och plotfunktionerna
  konsoliderades kring ett enda `traning_data`-objekt med enhetliga
  signaturer och en tabell-driven dispatch, vilket tog bort den
  duplicerade argumenthanteringen mellan CLI:t och MCP-bryggan. Rent
  beteendebevarande — ingen skillnad i utdata.

## 2026-07-07 — Döda scripts borttagna, designdoc-status städad

Hygienstädning utan beteendeförändring.

- **Två döda standalone-scripts borttagna.** `scripts/gor_sa_har.r`
  (ursprunglig r-bloggers-anpassning som läste en manuell CSV-export
  vilken inte längre flödar genom systemet) och `scripts/aw_heartrate.r`
  (en engångs-Apple-Watch-HR-figur för en enda dag, 2020-12-16, aldrig
  parametriserad eller återanvänd). Bägges förmågor täcks sedan länge av
  paketets plot/report-lager, CLI:t och Shiny-appen. Ingen kod under
  `R/`, `inst/`, `app/`, `python/` eller `docs/` refererade dem. Övriga
  scripts (`garmin_fetch_import.sh`, `install_r_deps.sh`,
  `compute_config_digests.R`, `audit_r_libs.sh`, `migrate_to_canonical.py`)
  är fortsatt live driftsverktyg och orörda.
- **`docs/dev/visual-theme-design.md` markerad som levererad.** Docet var
  skrivet i framtida tempus ("There is no `theme_traning()`") trots att
  arbetet var klart sedan 2026-05-16. En statusbanner överst klargör nu
  att designen är genomförd; designresonemanget bevaras som historisk
  post. `docs/roadmap.md` fick en omfattningsnot överst som klargör att
  det bara spårar AUR-paketering, inte produktroadmapen.

## 2026-07-05 — Strava-trigger pensionerad, robustare pipeline-larm, get_sessions-fix

**Garmin-triggern är nu en 15-minuterstimer.** Strava flyttade sitt API
bakom ett betalabonnemang (appen står som `Inactive`, `athlete/activities`
ger 403), så Strava-webhook-kedjan (Garmin → Strava → ha_strava → HA →
`POST /v1/trigger/garmin`) är borttagen. `traning-garmin.timer` går nu var
15:e minut 06–23 och är enda triggern (tidigare 2-timmars-fallback). Ny tur
syns därmed inom ~15 min utan beroende av extern push; ingen data går
förlorad. `/v1/trigger/garmin`-endpointen finns kvar för manuellt bruk.

**Pipeline-status slår inte längre falsklarm.** `get_pipeline_status`
pingade hårdkodad `localhost:8421`, men receivern binder Tailscale-IP:t
(`TRANING_RECEIVER_HOST`) — vilket gav "receiver unreachable" trots frisk
pipeline. Den resolvar nu rätt host. Den dagliga `traning doctor`-kollen
gör dessutom en riktig HTTP `/health`-probe mot receivern (inte bara
`systemctl is-active`) och övervakar `traning-vayu`, så en uppe-men-hängd
tjänst faktiskt fångas och larmas via `OnFailure`.

**get_sessions returnerar senaste turerna igen.** Verktyget defaultade till
innevarande kalendermånad och kunde ge en tom lista tidigt i månaden; det
sorterade dessutom på dag-i-månad, så nyaste turen kunde trunkeras bort
över ett månadsskifte. Ett nytt `recent`-läge hämtar de senaste N turerna
oavsett månad, sorterat på full tidsstämpel. Tempo rapporteras nu som
mm:ss (`4:15`) i stället för decimalminuter (`4.26`, som lätt lästes som
klockslaget 4:26).

Belastnings- och dagsforms-bilden inkluderar nu vardagsrörelse, och
inkonsekvenser i defaultsport över PMC/ACWR/system-metriker har städats
upp. Princip: **löpningsprestation-vyer = löpning. Belastning, form,
hälsa = alla tillgängliga aktiviteter, inklusive vardagsrörelse.**

**Bakgrundsaktivitet → syntetisk TRIMP.** Daily
`walking_running_distance` från Health Auto Export (eller `step_count`
× 0.7 m/step som fallback) matar en ny `compute_background_trimp()`-
hjälpare. `compute_trimp()` summerar in bakgrunds-TRIMP i den dagliga
totalen när den resolvade sport-bucketen antingen är whole-system
(NULL/all/any) eller innehåller walking (gång, endurance, …) — rena
sport-specifika anrop (running, cycling) är opåverkade. Workout-km
från running/walking-pass dras av från daglig wrd för att undvika
dubbel-räkning, och step-count-fallbacken hoppas över på dagar med
non-walking-workouts (steg ackumuleras under inomhuscykling också).
Resultat: en dag med 30 000 steg utan startat workout läses inte
längre som noll belastning, så readiness slutar visa "tipptopp" på
vandringsdagar.

**PMC defaultar till alla sporter.** `fetch.plot.pmc()` och
`report_pmc()` defaultar nu till `sport = "all"` så plotten matchar
readiness / day_summary / overview-KPI. Plot-subtitle skriver ut
scope: "Träningsbelastning (alla sporter + vardagsrörelse)" resp.
"Träningsbelastning (löpning)" beroende på filter. `--sport=running`
ger fortsatt löpning-only PMC i CLI.

**TRIMP-baserad ACWR via mode-parameter.** `compute_acwr()` accepterar
`mode = c("km", "trimp")`. Default auto-resolverar: `"trimp"` för
`sport="all"` (km komponerar inte över sporter), `"km"` för
sport-specifika anrop. Overview-KPI och morgon-pushens ACWR-rad
använder TRIMP-mode så vandring och cykling räknas in. Löpnings-
rapporten (`report_acwr()`, `fetch.plot.acwr()`) står kvar som
km-baserad Hulin/Gabbett-formulering.

**Övriga metriker.** `compute_recovery_hr()` defaultar nu till
`sport = "all"` (sport-agnostisk HR-signal). `compute_monotony_strain()`
stannar på `sport = "running"` — Foster's monotony i nuvarande
implementation aggregerar km, så multisport-default skulle blanda
inkompatibla distansskalor. EF, HRE, decoupling och HR-zoner förblir
löpning-default — de är pace-baserade / sport-anchorerad fysiologi
och Garmin-zoner är per-sport-konfigurerade.

**Vayu MCP.** `get_training_load` routar per metric: `metric='pmc'`
defaultar till `sport='all'` (whole-system load, TRIMP komponerar
över sporter); `metric='acwr'` och `metric='monotony'` defaultar till
`sport='running'` (km-baserade metriker — multisport-default skulle
blanda inkompatibla distansskalor). PMC-pathen threadar in
`health_daily` via MCP-bridgen så background-TRIMP syns i Vayu/Shiny-
output, inte bara CLI. `get_recovery_hr` defaultar till `sport='all'`.
`get_zones` håller running default (sport-specifik zon-config).
`get_efficiency`, `get_decoupling` och `get_run_character` stannar på
running.

Ny dokumentation: `docs/dev/sport-filtering-policy.md` listar policyn
funktion för funktion.

## 2026-05-19 — PMC-beräkning ~50 % snabbare

Två lokala kodändringar som halverar kostnaden för readiness-rendering
över hela linjen, utan ny persistent state:

- `get_hr_rest()` (R/physiology.R) räknar nu rolling-mean per **unikt
  datum** istället för per sessionsrad. Vid ~15 000 sessioner med
  ~5 000 unika datum slipper man den redundanta omräkningen för
  flera sessioner samma dag. Samma fallback-policy och fönster-
  semantik som tidigare.
- `compute_readiness()` accepterar en valfri `pmc =`-parameter som
  låter callers skicka in ett redan beräknat PMC-tibble. Shiny-
  overview lyfter sin gemensamma `pmc_data()`-reactive och skickar
  in den i `readiness_data`, så samma TRIMP-scan tjänar både
  KPI-korten och readiness-panelen.

Mätningar på ~15 000 sessioner:

| Operation | Före | Efter |
|---|---:|---:|
| `compute_trimp` | 676 ms | 225 ms |
| `compute_pmc` | 680 ms | 291 ms |
| `compute_readiness` (default) | 1290 ms | 723 ms |
| `compute_readiness` (`pmc =`) | — | 520 ms |
| Shiny-overview första laddning | ~2000 ms | ~810 ms |

Beteendet är bitidentiskt: `compute_readiness(hd, s)` och
`compute_readiness(hd, s, pmc = compute_pmc(s))` ger exakt samma
output, och morgon-pushens prosa är oförändrad på sample-datum.

## 2026-05-19 — Multi-sport TRIMP + belastningsdriven veckosumma

`compute_trimp()` och `compute_pmc()` aggregerar nu Banister-TRIMP över
alla sporter med HR som standard (`sport = "all"`) istället för bara
löpning. ATL/CTL/TSB i morgonens dagsform-push, kvällens day_summary-
rad och Shiny-översiktens beredskaps-KPI:er läser därmed av samma
"hela träningsdosen"-skala. HR_max ärver det requestade bucket-scopet
(speciellt sport = "running" eller "cycling" honoreras), och ACWR
står kvar som löpspecifik km-baserad injury-risk-metrik.

Måndagens veckosammanfattning jämför veckor på **belastning** istället
för rena kilometer:

> Förra veckan: 89 km över 3 sporter (cykling 45, löpning 34, gång 10).
> +9 % belastning mot v.18.

- Faller tillbaka till km-delta när HR-data saknas i någon av veckorna.
- Refererar tidigare ISO-vecka explicit ("mot v.18") — eliminerar den
  dubbla användningen av "förra veckan" i samma mening.
- Per-sport km renderas som heltal när veckosumman når 10 km (sub-1
  km behåller en decimal så ett 0.3 km styrkepass inte läser som "0").
- Visade totalen härleds från de avrundade per-sport-värdena så raden
  alltid summerar — och km-delta beräknas mot samma visade totaler.
- Söndagsmorgonens delvecks-recap är borta; måndag är enda
  veckogenomgångspunkten.

Sömnetiketten i dagsformen demotar till neutral "sömn" istället för
"kort sömn" när delta vs personlig 7d-norm är icke-negativ. Flaggan
står kvar (linjen finns fortfarande i "Drar ner:"), bara polariteten
i ordvalet ändras så raden inte motsäger sig själv ("kort sömn (6.7 h,
+1.0 vs normalt)").

HR-anchor:er som passas till `health_insight_readiness()` trådas nu
genom hela veckorecapen, så `% belastning`-deltat och TSB i samma
morgon-push står på samma HR-skala även när explicita overrides
används.

## 2026-05-18 — Shiny: klickbara KPI-kort + 6-veckors default

Översikt-sidans fem KPI-kort (Beredskap, Vecka km, Fitness/CTL,
Form/TSB, ACWR) är nu klickbara genvägar till respektive detaljvy:
klick navigerar till tab:en och scrollar fram till metrikens
detaljgraf. Tangentbordsaktivering (Enter/Space) och ARIA-attribut
gör korten användbara med assistiv teknik.

Det globala tidsspann-filtret har fått ett nytt alternativ "6 v"
(senaste sex veckorna) som dessutom är ny default vid sidladdning
— tidigare default var "12 månader". "Anpassa…"-väljarens
startdatum synkar med det nya fönstret.

## 2026-05-18 — AUR-paketering: infrastruktur, 3 paket publicerade, 103 voteringar

Initierade systematisk AUR-takeover av r-cran-paket vi använder dagligen
på kailash, för att flytta från install.packages-fallback till user-lib
mot pacman-managed lifecycle som överlever R-uppgraderingar. Av 14 paket
i ursprungslistan (`roadmap.md`): 5 hanterade, 2 skippade (aktiva
maintainers), 9 återstår (pausat tills vidare; se `roadmap.md`).

- **Ny privat repo** `github.com/krissen/aurbuild` samlar tooling, drafts
  och tracking; synkad till kailash via clone.
- **`bin/aur-bootstrap`** (Python) genererar PKGBUILD + .SRCINFO från
  CRAN DESCRIPTION: parsar deps/optdepends, mappar R-paketnamn till
  `r-*` AUR-konvention, mappar licens till SPDX, beräknar b2sum, kör
  `makepkg --printsrcinfo`. Flaggan `--preserve-from <PKGBUILD>` bevarar
  Maintainer/Contributor-rader vid adoption (demotar tidigare Maintainer
  till Contributor).
- **`bin/aur-bump`** (Python) uppdaterar befintlig PKGBUILD till ny
  CRAN-version: bumpar `_cranver`, resettar `pkgrel=1`, hämtar nytt
  tarball + b2sum, regenererar .SRCINFO, optionellt commit + push.
- **`bin/aur-vote-installed`** (bash) batch-voterar på alla installerade
  r-* AUR-paket. Filtrerar bort: `r` självt (i [extra]), våra egna
  maintainade, auto-genererade `-debug`-paket. Slumpad 3-12s paus mellan
  votes. Körd 2026-05-18 → 103 votes, alla ok.
- **3 paket adopterade + publicerade** (orphan i AUR, snabbvinst):
  `r-viridislite` (0.4.2 → 0.4.3, 3 Contributors preserved),
  `r-backports` (1.5.0 → 1.5.1, 3 preserved),
  `r-lazyeval` (0.2.2 → 0.2.3, 5 preserved). Samma 3 ominstallerade på
  kailash via `makepkg -si` — ersätter tidigare hand-crafted lokala
  PKGBUILDs (r-lazyeval hade copy-paste-bug-metadata som nu är fixad).
- **Verifikation:** AUR HTML-pages visar `Maintainer: krissen` för alla
  5 paket vi äger; pacman -Qi visar korrekt metadata efter ominstall;
  R-laddning från `/usr/lib/R/library/` (pacman-path) bekräftad.

## 2026-05-17 — Beredskap KPI och mini-graf är synkade

KPI-kortet "Beredskap" och mini-grafen direkt under visade olika
värden — KPI dagens snapshot (t.ex. 56), graf gårdagens punkt
(t.ex. ~75) i rightmost-position. Rotorsak: KPI plockade
`slice_max(date)` från full historik medan grafen filtrerade med
halvöppet `[from, to)` där `to = Sys.Date()` exkluderade dagens
datum. Asymmetrin var dokumenterad ("today är pågående") men fel
för dagliga aggregat — readiness är en finaliserad daglig snapshot,
inte ett pågående aggregat.

- **Princip-fix:** date-baserade filter (dagliga/månadsvisa
  aggregat) använder nu inklusiv övre gräns `<= to`; datetime-
  baserade filter (sessionStart, POSIXct) behåller halvöppet
  `< to`. Encodat via `closed_upper`-parameter på två centrala
  helpers — `.filter_date_range` (`R/plot.R`) och
  `.tail_or_daterange` (`R/report.R`). Date-callers
  (ACWR/MS/PMC/readiness/HR-zoner/PI-zoner/metric) flippade till
  `closed_upper = TRUE`; sessionStart-callers (EF/HRE/recovery-HR/
  decoupling/run-mix/zone-per-pass) oförändrade.
- **Översikt-helpers:** `.filter_readiness_range` (`R/shiny_helpers.R`)
  flippad till `<= to` (date-baserad). `.filter_running_range`
  oförändrad (sessionStart). Mini-grafen visar nu samma rightmost-
  värde som KPI-boxen visar.
- **Data-lager:** `compute_readiness` (`R/readiness.R`) och
  `get_readiness` (`R/health_export.R`) `before`-filter flippade
  till `<=`. `get_readiness`-docstring sa redan "before = inclusive"
  — koden matchar nu doc:n istället för motsatsen.
- **Plot-callsites:** `R/plot_health.R` (RHR, HRV, sleep, AW VO2max,
  Garmin VO2max — alla daily) och `R/plot_zones.R` månadsaggregat
  (rad 107, 216) flippade till `<= to`.
- **Dokumentation:** `docs/dev/filter-consistency.md` får en
  princip-tabell "Date → inklusiv, datetime → halvöppet" och
  beskriver `closed_upper`-mönstret så framtida plotter undviker
  buggen.
- **Tester:** `tests/testthat/test-overview-filter.R` uppdaterad
  till inklusiv övre gräns för `.filter_readiness_range`. Två nya
  regressionstest assertar att KPI:s `slice_max(date)` matchar
  grafens `max(date)` för `to = Sys.Date()`, och att
  `compute_readiness(before = Sys.Date())` inkluderar today.
  `tests/testthat/test-hr-zones.R` flippad till `<= to`.
  SessionStart-tester (decoupling, EF/HRE/recovery) oförändrade.
- **Verifikation:** 1061/1061 tester gröna.

## 2026-05-17 — Universell auto-thinning av x-axel-etiketter

PMC och ACWR (och flera andra plottar i dashboarden) hade tidigare
överlappande månadsetiketter på x-axeln för 6–12-månadersspann.
Rotation per plot räckte inte — så fort spannet växte fylldes axeln
med fler etiketter än som fick plats. Lösningen är nu universell och
självupprätthållande.

- **`.adaptive_date_scale()` / `.adaptive_datetime_scale()`** i
  `R/plot.R` har byggts om kring ett gemensamt `.adaptive_date_spec()`
  som väljer break-intervall, label-format och rotation per span.
  Tröskelvärden tightenats: 180d → "1 month", 2y → "2 months",
  5y → "6 months", längre → "1 year". Rotationen ligger nu i scalen
  via `guide_axis(angle = ...)`, och `guide_axis(check.overlap = TRUE)`
  är ett skyddsnät som droppar etiketter som ändå skulle krocka på
  smala paneler.
- **Per-plot `axis.text.x` rotationer borttagna** från ~10 plot-
  funktioner i `R/plot.R`, `R/plot_health.R` och `R/plot_zones.R`.
  Dessa overrides krockade mot guiden och tvingade dessutom horisontell
  rendering över 60 dagars span — exakt när rotation behövs som mest.
- **Strukturellt enforcement-test** i
  `tests/testthat/test-adaptive-scales.R` skannar `R/` och `app/` efter
  direkt-användning av `scale_x_date()` / `scale_x_datetime()`. Test
  failar om callsite inte ligger inom helper-definitionerna eller har
  en `# AVVIKELSE FRÅN ADAPTIV X-AXEL: <skäl>`-kommentar på (eller
  precis ovanför) raden. Framtida plotter tvingas använda helpers
  utan att review behöver fånga det manuellt.
- **Konventionsdoc** `docs/dev/adaptive-x-axis.md` dokumenterar
  helper-API, tröskelvärden, AVVIKELSE-formuläret och hur test-
  mekanismen upprätthåller regeln.
- **DESCRIPTION**: `rprojroot` lagts till under Suggests så testet
  kan hitta projektroten via `has_file("DESCRIPTION")`.
- **Verifikation**: 1057/1057 tester gröna (1014 + 43 nya). Visuell
  smoke-sweep på PMC/ACWR/decoupling i 3m/1y/2y/5y/all bekräftar att
  inga etiketter överlappar på något span.

## 2026-05-16 — Enhetligt visuellt tema över alla plottar

Roadmap-itemet "Enhetligt visuellt tema (figurer + tabeller)"
(`docs/roadmap.md`) är åtgärdat. Designdocet ligger kvar i
`docs/dev/visual-theme-design.md`.

- **Ny modul `R/theme.R`** introducerar:
  - `traning_palette` — en namngiven lista som speglar Shiny-appens
    CSS-variabler (`--primary`, `--accent`, `--status-*` m.fl.) plus
    domän-specifika sub-paletter: HR-zoner (Z1–Z5), pace traffic-
    light, PMC-zon-bakgrunder, readiness-pastellbakgrunder,
    sömnstadier, säsongsband, run-profile-terracotta och en ordnad
    brun ramp (`sequence`). CSS-filen `app/tRanat/www/styles.css` är
    fortsatt source of truth — header-kommentaren i `R/theme.R` listar
    varje `--var → palette-entry`-mappning.
  - `theme_traning(base_size, rotated_x, angle)` — gemensam ggplot-
    theme som ersätter de tidigare `.theme_run_profile()` och
    `.theme_rotated_x()`. De gamla helpers ligger kvar som tunna
    wrappers så befintliga callsites slipper röras.
  - `scale_fill_traning()` och `scale_colour_traning()` — diskreta
    skalor på `traning_palette$sequence`.
- **Migrerade callsites (~40+):** `R/plot.R`, `R/plot_reports.R`,
  `R/plot_health.R`, `R/plot_zones.R` och
  `app/tRanat/modules/mod_overview.R` läser nu paletten istället för
  hex-literaler. Bland annat: `steelblue`/`firebrick`-trender och
  -staplar går till `primary`/`status$red`/`accent`, ACWR- och
  decoupling-zonband till `traffic_bg`, ATL/CTL-paret till
  Allen/Coggan-konventionen (zones$Z1 + traffic_bg$red), Seiler-zoner
  och säsongsband till sina respektive sub-paletter, och
  `plot_monthtop` får en interpolerad brun ramp över de år som råkar
  ingå i top-10 (istället för ggplot:s default-rainbow).
- **AVVIKELSE FRÅN TEMA-konvention:** sub-paletter som behöver
  saturerad domänfärg (HR-zoner, traffic-light, sleep stages,
  Material readiness, Wong VO2max-source-distinction) dokumenteras
  i `R/theme.R` med en `AVVIKELSE FRÅN TEMA`-kommentar som
  motiverar undantaget. När en hex-literal måste stå kvar inline i
  en plotfil (för att den är knuten till just det callsite) ligger
  AVVIKELSE-kommentaren på raden eller blocket ovanför — block-
  level för grupper av relaterade hex (t.ex. Wong-paret för Apple
  Watch/Garmin VO2max, eller Material readiness-trippeln) räknas
  som dokumenterat. Inline-hex utan dokumentation är efter
  migrationen att betrakta som bugg.
- **Tabeller** kontrollerades separat: alla fem `DT::datatable`-
  callsites i `app/tRanat/modules/` och `app/tRanat/pages/` är
  okolorerade på R-nivå och ärver styles.css direkt — ingen ändring
  behövdes där.
- **Tester:** ny `tests/testthat/test-theme.R` (27 tester) verifierar
  palettnycklar, CSS-mirrored hex-värden, väldefinierade hex-format,
  theme-applicering och scale-applicering. Full svit 1011/1011
  gröna; CLI render-sweep körde 9 typer (acwr, pmc, ef, decoupling,
  hre, monotony, readiness, zones, month-top, year-running,
  month-running) utan fel.

## 2026-05-16 — Översikt: mini-graferna följer globalt datumspann

Roadmap-itemet "Filter-konsistens: tabeller och figurer ska följa globala
datumspannet" (`docs/roadmap.md`) är åtgärdat för Översikt.

- **"Beredskap"- och "Veckovolym"-graferna** i `mod_overview.R` ignorerade
  tidigare navbar-presetet och visade hardcodade fönster (14 dagar resp.
  12 veckor). Båda läser nu `dates()$from` och `dates()$to` via två nya
  privata helpers i `R/shiny_helpers.R`: `.filter_readiness_range()` och
  `.filter_running_range()`. Kortrubrikerna förlorar parentesen
  ("Beredskap (14 dagar)" → "Beredskap") eftersom spannet nu styrs av
  navbar. Anropen är `traning:::`-kvalificerade så modulen funkar både
  under `devtools::load_all()` och installerat paket.
- **Halvöppet intervall `[from, to)`** används genomgående — samma
  konvention som `.filter_date_range()` (`R/plot.R:54`) och
  `filter_by_daterange()` (`R/daterange.R:115`). En preset som
  "7 dagar" (`from = today - 7, to = today`) ger då exakt 7
  kalenderdagar och **exkluderar** dagens pågående datum, i linje med
  resten av dashboarden.
- **NULL- och NA-säkerhet**: helpers normaliserar NULL, tomma och
  scalar-NA-gränser via en ny `.normalize_range_bound()`, så att en
  rensad `dateRangeInput` (`mod_date_preset` returnerar då NA) inte
  ger en rad av NA via base-subsetting. NA-datum droppas alltid,
  även när inga gränser är satta, så `min(date)`/`max(date)` och
  `floor_date()` aldrig faller på NA i mini-graferna.
- **Värde-boxarna** (`vb_readiness`, `vb_weekly_km`, `vb_ctl`, `vb_tsb`,
  `vb_acwr`) behåller sin "senaste snapshot"-semantik oberoende av
  navbar — en doc-kommentar i `overview_server` motiverar avvikelsen.
- **Ny konventionsdoc** `docs/dev/filter-consistency.md` dokumenterar
  regeln (dashboard-komponenter följer `dates()`), halvöppet-intervall-
  semantiken och de tre tillåtna avvikelse-typerna med fil:rad-
  referenser: snapshot-vyer (`mod_overview.R:87-148`), multi-år-
  jämförelser (`page_progress.R:58-64`) och karakterisering över alla
  år (`page_runprofile.R:43-47`).
- **Regressionstester** i `test-overview-filter.R`: bounded /
  halvöppna / öppna intervall, NULL/NA/zero-length-gränser, tomma
  data, NA-datum droppas både med och utan gränser. 28/28 nya tester
  gröna; full svit 984/984.

## 2026-05-16 — Dashboard render-buggar fixade i Löpprofil

Tre roadmap-items i "Dashboard — observerade rendering-buggar"
(`docs/roadmap.md`) är åtgärdade. PR #29.

- **Säsongsmönster i tempo — bakgrundsband renderas och säsongstexter
  hamnar rätt.** `fetch.plot.season_pace()` byggde tidigare bakgrunden
  med `geom_rect(ymin = -Inf, ymax = Inf)` vilket inte fungerade ihop
  med `scale_y_reverse()` — banden hamnade utanför paneldomänen.
  Bygger nu rektanglarna med `annotate("rect", ...)` och ändliga
  y-gränser från data-spannet (med 8 % padding, golv på 0,25 min/km
  för degenererade spann). Säsongsetiketterna (Vinter/Vår/Sommar/Höst)
  anchoras nu vid bandets topp i datakoordinater istället för
  `y = Inf` (som under `scale_y_reverse()` landade vid botten).
  `coord_cartesian(ylim = ..., expand = FALSE, clip = "off")` ser till
  att panelen täcker bandet exakt utan osysslade kanter, medan
  loess-CI:n får sticka utanför.
- **Veckokilometer per år — kvartalsetiketter klipps inte längre.**
  `fetch.plot.heatmap_km()` ritade "jan–mar / apr–jun / jul–sep /
  okt–dec" ovanför heatmap:en via `annotate("text", y = nrow + 0.6)`
  med smal topp-marginal — texterna klipptes eller överlappade
  titeln. Etiketterna ligger nu i ett `geom_text`-lager (överlever
  `plotly::ggplotly()` — sekundära axlar gör det inte, vilket är
  relevant eftersom `metric_panel_ui` defaultar till `use_plotly =
  TRUE`). Utrymmet ovanför panelen reserveras via `plot.title` /
  `plot.subtitle` bottom-marginaler.
- **Distans × tempo per epok — hover och fixad bredd.**
  `fetch.plot.distance_pace_era()` använde `geom_hex()` som inte
  stöds av `plotly::ggplotly()`. För-binnar nu datan med `cut()`
  (log10 på km, linjärt på tempo) och renderar med
  `geom_rect(xmin = …, xmax = …, ymin = …, ymax = …)`. `geom_rect`
  valdes över `geom_tile(width = , height = )` eftersom tile-bredder
  appliceras *efter* skaltransformation — log-skalade km-bins skulle
  annars renderas för breda i plotly. `page_runprofile.R` flippad
  till `use_plotly = TRUE`. Wide-screen-cap (max-width 1200 px) ligger
  i HTML-containern eftersom `theme(aspect.ratio)` tappas av plotly.
  En degenerat-data-vakt returnerar specifik empty-state
  ("För liten variation i distans/tempo") när alla pass i filtret
  har samma distans eller tempo — `cut()` skulle annars falla på
  duplicerade breakpoints.
- **`hexbin` borttagen från `DESCRIPTION` Imports** — enda konsumenten
  var det nu borttagna `geom_hex`-lagret.
- **Regressionstester** i `test-run-character.R`: plotly-conversion
  för `distance_pace_era` (filled-rect-traces > 0 + polygon-vertex-
  count > 50 låser geom_rect-valet); plotly-conversion för
  `heatmap_km` (text-trace innehåller alla fyra kvartalsetiketter);
  degenererat-spann-vakter (specifik empty-state-titel); samt
  single-week säsongsband (non-zero bandhöjd även när
  `diff(y_rng) == 0`). Full svit 956/956.

## 2026-05-16 — Shiny ser senaste cachen efter import (post-import flush)

Roadmap-itemet "Shiny-konsistens efter import" som beskrev hur dashboarden
visade stale data efter import (observerat 2026-05-15 ~21:00) är åtgärdat.

- **`load_session_data()` i R-paketet** (`R/shiny_helpers.R`) konsoliderar
  laddningen av alla fyra cacher (`summaries`, `myruns`, `decoupling_data`,
  `health_daily`) till en återanvändbar funktion. Anropas både vid app-start
  (från `global.R`, för bakåtkompatibel global-binding) och **per session**
  från `server()` i `app.R`. Varje ny eller omladdad dashboard ser därmed
  cachen som finns på disk just då — inte den som råkade ligga i minnet
  när R-processen startade.
- **`reactivePoll`-watcher i `app.R`** tittar på mtime för
  `summaries.RData` och `health_daily.RData` med 5 s poll + 2 s debounce.
  Vid förändring (jämfört mot en baseline capture:ad innan
  per-session-loaden, så ingen write missas under startup-race-fönstret)
  visas en icke-störande notis ("Ny träningsdata importerad. Ladda om
  sidan för att se den.") med "Uppdatera nu"-knapp. Existerande
  sessioner får prompten; nya/omladdade sessioner ser direkt
  färska data via per-session-loaden. Stabilt notis-id så
  back-to-back-imports inte staplar banners. Max latens ~7 s, väl
  under acceptanskriteriets 30 s-budget.
- **Inga Python-ändringar.** `save_atomic()` (R/utils.R) gör atomär
  rename så watchern aldrig läser en delvis skriven fil. Skrivflöden
  som triggar watchern: `_flush_pending_workouts()` och
  `_run_import_garmin()` shellar `cli.R --import` som via
  `my_dbs_save()` skriver `myruns.RData` följt av `summaries.RData`
  (trailing write); `_flush_pending_health()` går via
  `notify_helper.R` som anropar `import_health_export()` →
  `save_health_data()` och skriver `health_daily.RData`. Watchern
  täcker bägge filerna.
- **Tester:** 11 nya assertions i `test-shiny-helpers.R` för
  `load_session_data()` (returstruktur, objekt-equality mot
  `my_dbs_load()`, missing-cache-resilience, reentrans,
  env-var-validering, explicit `traning_data`-arg overrider env)
  och 5 nya för `load_decoupling(read_only = TRUE)` i
  `test-decoupling.R`. Full suite: 942/942.
- **`load_decoupling(read_only = TRUE)`:** Ny parameter på den
  publika hjälparen. Aktiverar all validering (sport, parametrar,
  incremental compute för nya sessioner) men hoppar över
  `save_atomic()`-skrivningen. Designad för in-process-konsumenter
  som Shiny som annars skulle generera disk-writes per session och
  race mot parallella anrop. CLI-vägen (`traning decoupling`)
  behåller default `read_only = FALSE`.
- **page_import.R-precisering:** Withings-backfill skriver enbart
  canonical JSON; för att få in dem i `health_daily.RData` krävs
  fortfarande `traning import health --force` (receiverns flush
  importerar bara den pushade fil-listan). Texten efter backfill
  påminner nu om kommandot och om att dashboarden visar reload-notis
  när den körningen är klar.

## 2026-05-16 — `traning doctor` health-check + ABI-resilience landat

PR #27 implementerar roadmap-itemet "Deploy healthcheck & ABI-resilience"
som adresserar grundorsakerna till 2026-05-14-incidenten (R 4.5→4.6
ABI-bump som silent failade hela pipelinen).

- **`traning doctor` CLI** (Python Click + R) med tre checks: stale
  R-paket-builds (jämför `Built`-tag mot current `R X.Y`), service
  liveness (`traning-receiver`, `traning-shiny`, `caddy` + Shiny
  HTTP 200), och pinnade SHA-256-digests av pacman-hooken +
  caddy-overriden. Subkommandon: `run`, `rebuild-stale`. Strukturerad
  JSON-output (`--json`) för systemd-konsumtion; human-läsbar default.
- **`traning-doctor.timer`** kör 03:30 dagligen, **OnFailure** triggar
  ny `traning-notify@.service` template-unit som forwarder till Home
  Assistant via `notify_cli.py` (återanvändbar för andra timers).
  `warn` räknas som not-ok så digest-drift når Telegram.
- **Pacman-hook** `traning-r-postupgrade.hook` skapar
  `/var/lib/traning/needs-rebuild` post-upgrade av `r`-paketet via
  `/bin/sh -c` (ALPM Exec splittar bara whitespace, ingen shell).
  Hookens marker triggas av doctor i nästa körning som föreslår
  `traning doctor rebuild-stale`.
- **`deploy.sh check`** kör doctor remote med samma env som
  systemd-unit:en (env-fil, R_LIBS_USER, cwd) så manuella checks ser
  identisk `.libPaths()`.
- **Tester:** 40 nya (29 unit + 11 CLI-smoke + warn-semantik); full
  suite 926/926. Bot review-loop över 6 rundor: 8 nya substantiva
  fynd adresserade (privatiserade konstanter, r_version-normalisering,
  HTTP 200 explicit, ssh stderr-capture, hook ownership, hooks-dir
  install, paste-target rename, helper validation).
- **End-to-end på kailash:** deploy.sh code + enable timer + check
  gröna. Första körningen fångade ett stale-built `traning`-paket i
  user-lib (kvar från devtools::install historiskt) som städades —
  vilket var precis det fall doctor är till för.

Roadmap-sektionen "Deploy healthcheck & ABI-resilience" borttagen.

## 2026-05-15 — Health-import-manifest återställd på kailash

Kailash-manifestet hade fallit ner till 19 entries efter rebooten
2026-05-14 — alla ~60K HAE-filer hade förlorats ur manifestet och
nästa `traning import health` skulle ha degenererat till en
flera-timmars-full-rebuild (tester visade ca 7 minuter och ingen synlig
progress, killed innan slutfört). Manifesten överwrite-buggen som
ursprungligen tomde den är fixad sedan PR #26
(`(health-export)` commit `330cf57`); det som saknades var en
re-base av manifesten på existerande data.

- **Rebuild på kedar.** Inkrementell `import_health_export()` på kedar
  fångade upp 23 nya rader på 42 sek (kedar hade redan ett komplett
  manifest från 2026-05-14 23:42). 73,372 rader totalt, period
  2012-07-24 → 2026-05-15, 62,458 manifest-entries.
- **scp till kailash.** `health_daily.RData` (323 KB) +
  `health_import_manifest.json` (5.6 MB) shippade. Kailash-manifestet
  växte från 19 → 62,458 entries. Receivern fortsätter att fylla på
  inkrementellt vid nästa push.
- **`.notify_state.json` + `health.db` gitignorade.** Båda är runtime
  state, inte data, och blockerade commit på kailash. `health.db` är
  också tom (0 bytes) sedan 2026-04-25 och kan tas bort separat.

## 2026-05-15 — User-lib dubbletter borttagna på kailash (Fas 4b)

`~/R/library/` på kailash innehöll 263 paket varav 99 hade en exakt
versionsidentisk kopia i `/usr/lib/R/library/` (pacman-managed system-lib).
Eftersom user-lib står först i `.libPaths()` skuggade dubbletterna
pacman-versionen, vilket betyder att framtida `pacman -Syu`-uppdateringar
av AUR-paketen inte skulle få effekt — man skulle fortsatt ladda gamla
user-lib-kopian. Roadmap-Fas 4b efter R 4.5→4.6-omläggningen.

- **Audit-skript.** `scripts/audit_r_libs.sh` rapporterar `system-orphan`
  (paket pacman inte äger), `user-duplicate` (skuggar system-lib) och
  `user-unique` (CRAN-fallback). Kör `--summary` för räkning,
  `--list <kategori>` för parseable utdata. Lämnas i repot för
  regelbunden kontroll innan framtida R-uppgraderingar.
- **Audit på kailash.** 0 system-orphans (Fas 4a redan klar efter
  R 4.6-städet), 99 user-duplicates, 164 user-uniques. Samtliga
  dubbletter hade identisk versionsnummer i båda lib-katalogerna —
  ingen "user newer"-konflikt att hantera manuellt.
- **Backup + radering.** 99 katalogerna paketerades först som
  `~/r-userlib-dupes-backup-2026-05-15.tar.gz` (112 MB) på kailash,
  därefter `rm -rf` på dubbletterna i user-lib. Efter: 164 unika
  paket kvar (CRAN-fallback), 0 dubbletter.
- **Smoke-test grön.** `.libPaths()` oförändrat, core libraries
  (rlang, ggplot2, plotly, dplyr, …) laddar nu från system-lib,
  `devtools::load_all(\"~/dev/traning\")` OK, traning-shiny restartad
  och svarar HTTP 200 med 100 KB HTML utan `Graphics API`-fel i
  journalen.
- **End-to-end via HAE-push.** Receiver-flushen 11:01:37 efter en
  riktig HAE-push (31 metrics + 1 workout) körde igenom hela R-kedjan
  utan fel; tier-1-triggern fyrade (Grön 84 → Gul 55) och Telegram-
  pushen levererades. Bekräftar att hela pipelinen är funktionellt
  identisk med pre-cleanup, bara renare under huven.

## 2026-05-15 — R-pipeline omläggning till pacman-managed på kailash

Arch pacman uppgraderade `r` `4.5.3-1 → 4.6.0-1` 2026-05-14 15:56. Det är
en major-ABI-bump där flera C-API-symboler togs bort (`SETLENGTH`,
`Rf_findVarInFrame`); alla R-paket i `~/R/library/` som var kompilerade
mot R 4.5 vägrar därefter laddas mot R 4.6. Första HAE-pushen efter
rebooten failade med `unable to load shared object '.../rlang.so':
undefined symbol: SETLENGTH` och hälsoimporten gick ner.

Felsökningen avslöjade att hela R-paketstacken på kailash hade varit
manuellt installerad (`sudo R -e install.packages` historiskt) till
`/usr/lib/R/library/` — pacman ägde bara `r` själv (base + recommended).
Av 281 paket i system-lib var 250 "orphans" som pacman inte trackade,
vilket innebar att de inte uppdaterades automatiskt vid `pacman -Syu`
och därför hängde sig kvar mot gammal R. Praxis ändrades:

- **R-paket installeras nu via pacman/AUR i första hand.** Av de 137
  paket projektet behöver finns 135 i AUR under namnkonventionen
  `r-<lowercase>`. `yay -S` installerar dem till `/usr/lib/R/library/`
  med pacman-DB-registrering, så nästa `pacman -Syu` håller dem i
  ABI-synk med R-uppgraderingar.
- **`r-tracker` och `r-bsicons` publicerade som nya AUR-paket** (krissen
  som maintainer). Båda saknades helt i AUR; vi behövde dem i pacman-
  trädet för att inte ha en stor exception från policyn. PKGBUILDs i
  `~/dev/aurbuild/`.
- **14 outdated AUR-paket fork-byggda lokalt.** AUR PKGBUILDs för
  `r-viridislite`, `r-uuid`, `r-getopt`, `r-data.table`, `r-backports`,
  `r-s7`, `r-selectr`, `r-rvest`, `r-optparse`, `r-dbplyr`, `r-ggstats`,
  `r-haven`, `r-httr2`, `r-lazyeval` pekar på CRAN-tarballs som flyttats
  till `src/contrib/Archive/`, så `yay` failar på download. Patchade
  versioner byggda lokalt i `~/aurbuild-local/` på kailash, flaggade
  som out-of-date på AUR. `r-getopt`, `r-rvest`, `r-uuid` hade också
  bug-fix för en typo (`${scrdir}` istället för `${srcdir}`) i sina
  PKGBUILDs.
- **System-lib rensad från 157 orphans.** Sedan installerades 70+
  pacman/AUR-byggda paket med `pacman -U`. Manifestet "vad har pacman
  ansvar för" är nu konsistent igen.
- **`install.packages` är dokumenterad fallback för paket AUR inte
  täcker.** ~110 paket lever fortsatt i user-lib (`~/R/library/`)
  eftersom inget AUR-paket finns för dem; de byggs om manuellt vid
  R-major-bump. Den vägen är begränsad och dokumenterad
  (se `feedback_pacman_first_on_arch`-memory).

**Graphics API mismatch (uppföljning).** Efter omläggningen kvarstod
två paket — `plotly` och `ragg` — byggda mot R 4.5 i user-lib. De
producerar grobs/grid-objekt som binder till nuvarande `grid`-API-
version vid creation; vid render mot R 4.6:s grid blev resultatet
`Graphics API version mismatch` på alla Shiny-plottar. Fixen:
installera `r-plotly` + `r-ragg` via yay, ta bort de stale user-lib-
kopiorna, rebuilda 6 paket (RSQLite, devtools, ggmap, pkgdown,
roxygen2, usethis) som saknar AUR-version mot R 4.6 via
`install.packages`. tRanat-dashboarden renderar plottar normalt igen.

**Caddy-startup-race.** Caddys `traning`-block binder explicit till
tailnet-IP:n `100.93.126.68`. Vid kall boot på kailash startar
`caddy.service` innan `tailscaled` hunnit aktivera interfacet, så
`bind: cannot assign requested address` failar hela Caddy — även
`fbkstats.niemi.cc` togs ner. Drop-in
(`/etc/systemd/system/caddy.service.d/override.conf`) med
`After=tailscaled.service` och `Wants=tailscaled.service` löser
ordningen. Versionshanterad i `vastushastra`-repot under
`enheter/kailash/caddy/caddy.service.d/`; installationsanvisningar
i Caddy-README:n där.

**Kailash är IPv4-only.** ISP:n routar inte IPv6 till bostaden; bara
Tailscale ger IPv6 (link-local + tailnet-prefix). Glibcs default-
prioritering föredrar IPv6 vid AAAA-svar, så `git clone` mot AUR
hängde i 10-sekunders-timeouter per paket innan IPv4-fallback. Fixen:
`/etc/gai.conf` med `precedence ::ffff:0:0/96 100` avkommenterad —
standardpraxis för IPv4-only Arch-hostar. Permanent.

## 2026-05-15 — Hälsoimport-manifest-bugg

Inkrementell hälsoimport hade fallit tillbaka till full re-parse av alla
60K+ HAE-filer flera gånger om dagen utan att vi märkt det. Symtomet syntes
först när R 4.5→4.6-uppgraden på kailash exponerade hur långsamma "snabba"
inkrementella körningar egentligen var.

- **Bug fixad: single-file-import skrev över hela manifesten.**
  `import_health_export(path = X)` (anropas av `notify_helper.R` på varje
  HAE-push) startade med en tom manifest istället för att ladda den
  existerande, mergade in `{X: md5}` och skrev tillbaka — alla andra
  entries försvann. Receivern's flush:ar gör detta flera gånger per dag,
  så manifest:en var i praktiken nollställd kontinuerligt. Nästa
  "inkrementell" import såg då alla 60K+ filer som "okända" och
  parserade om hela cachen. Fixen laddar manifest:en en gång i toppen
  av importen och återanvänder den som merge-bas vid save.

- **Bug fixad: metric-filter-tomt fall hoppade manifest-uppdatering.**
  Om alla ändrade filer filtrerades bort av `.import_metrics`-filter
  (de tillhör metrics vi inte importerar), gick funktionen via
  early-return utan att uppdatera manifest:en — så filerna hamnade i
  "okänd" på varje körning för alltid. Helper:n
  `.compute_manifest_to_save()` centraliserar nu save-policyn och kallas
  från varje exit-path; bygger entries från hela kandidat-setet
  (`files`), inte bara post-filter-listan.

- **Atomic manifest-skrivning.** `.save_manifest()` skrev tidigare direkt
  med `jsonlite::write_json`; en krasch mitt i en 10MB-skrivning kunde
  lämna en halv JSON på disk. Nu serialiseras till `.tmp` och rename:as
  atomiskt (POSIX-invariant; pipelinen är Linux/macOS-only).

- **Härdning mot korrupt manifest.** `.load_manifest()` validerar nu att
  parsed-JSON är en named list — skalär, unnamed array eller list med
  tomma keys degraderas till tom manifest med varning, istället för att
  passera vidare och krascha på `manifest[[key]]`-merge senare.
  `.filter_changed_files()` accepterar `NA_character_` i `$md5` som
  "ny fil" istället för att förgifta result-vektorn via `tools::md5sum(f)
  != NA → NA`.

- **Test-isolation.** Det existerande `test_force.json`-testet skrev tidigare
  till utvecklarens produktions-manifest eftersom det inte isolerade
  `$TRANING_DATA` — vilket är exakt så `"test_force.json"` ursprungligen
  smög in i produktionsmanifesten. `withr::local_envvar()` nu i testet,
  plus regressionstester som låser merge-not-overwrite-beteendet,
  filter-tomt-uppdateringen, corrupt-manifest-recovery och atomic-write-
  semantiken.

PR #26 — landade efter tre Codex/Copilot-ronder.

## 2026-05-14 — Roadmap-städning: filter-bug, defaults, två nya kort

Sju roadmap-punkter avklarade i ett svep, plus en ny dashboard-feature.
PR #24 — slutgiltigt landade efter sju Copilot/Codex-rondsfix.

- **Bug fixad: globalt "Allt"-filter visar nu hela historiken.** Tidigare
  silent-truncade `fetch.plot.acwr/monotony/pmc/readiness_score` och
  `plot_sport_calendar` till 365/90/366 dagar när Shiny skickade
  `from = NULL` (det "Allt"-presetet faktiskt levererar). De fem
  funktionerna refaktoriserades till den befintliga
  `.filter_date_range()`-helpern som tolkar `NULL` som "ingen gräns".
  `days`-parametern droppad från acwr/monotony/pmc-signaturerna (inga
  anropare skickade den explicit). CLI:s `--help` uppdaterad.
  `.compute_span_days()` tar nu en valfri `data_dates`-hint så
  `.adaptive_date_scale()` får rätt break-tätthet på multi-års-spans
  (annars råkade scale_x_date på 2-decennium-data med 1-månads-breaks
  som varnade om numerisk konvertering). `plot_sport_calendar` med
  `from = NULL` deriverar nu start från det sport-filtrerade subsetet
  så `sport = "ballsport"` på en 2004-dataset inte renderar 15 års
  tomt fält innan första bollsporten.
- **EF + aerob decoupling: veckokilometer-panelen tom**. Plottarna
  använder POSIXct på x-axeln, där `geom_col(width = 1)` betyder
  **en sekund** — bars blev sub-pixel-tunna över multi-års-spans och
  panelen såg tom ut. Bytt till `width = 86400` (1 dag i sekunder).
  ACWR/PMC var oberörda eftersom de använder Date-axel där `width = 1`
  redan är 1 dag.
- **Aerob decoupling: outliers** (–74.6 % och –53.1 % från 2011, båda
  med `NA avg_hr`) kommer från sessioner där per-second-HR-datat var
  trasigt men trackeR-objektet höll bogus-värden som överlevde
  validity-gaten. `compute_decoupling()` har nu ett fysiologiskt
  sanity-tak (`cap_pct = 25`, default ±25 %) som **markerar** sessioner
  utanför intervallet i en ny `capped`-kolumn istället för att tyst
  droppa dem. Den 28-dagars rullande genomsnittet exkluderar capped-
  rader så ett enstaka -75 %-artefakt inte drar ner trendlinjen i en
  månad. `fetch.plot.decoupling()` renderar capped-rader som röda
  trianglar clampade till ±cap_pct så y-skalan inte sprängs men
  användaren ser *vilka* datum som flaggades. Cache-fältet ingår i
  parameterhashen så äldre cacher auto-invalideras; cap_pct är en
  parameter på både compute- och plot-nivå (vidarebefordras
  konsistent).
- **Sport-mix förvalt mått: TRIMP** (tidigare distans). Reorder så
  TRIMP listas först i radioButtons.
- **Kronisk belastning förvalda sporter:** cykling, gång, löpning,
  paddel, styrka (tidigare `head(choices, 4)` som plockade fyra första
  sporterna i bucket-ordning). Implementerad som `intersect(preferred,
  choices)` så vi inte försöker pre-välja en sport som saknas i datat.
- **Ny widget: Trivia-accordion på Översikt** (`compute_fun_facts()`
  i ny `R/fun_facts.R`). Sex did-you-know-fakta: topp 5 sporter, första
  registrerade pass, längsta uppehåll mellan löpturer, antal hela
  kalendermånader utan ett enda pass, längsta löpningen, snabbaste
  löpturen >5 km. Kollapsad som default. Hanterar NA-sport på första
  passet med generisk "Aktivitet"-etikett (annars producerade
  `sport_label(NA)` literala "NANA" via paste0(NA, NA)).
- **Ny plot: Δ Mediantempo per vecka** på Träning-fliken
  (`fetch.plot.pace_week_delta()`). Per ISO-vecka: skillnad i
  mediantempo mot föregående vecka. Stapel under noll = veckan blev
  snabbare. Använder globalt tidsfilter och `.run_profile_*`-helpers
  med `pace_filter = FALSE` så cykling, gång och paddelsporter
  (utanför löpnings 2.5–10 min/km-band) också producerar data.
- **Fyra nya testfiler:** `test-plot-allt-filter.R` (regressionsskydd
  för Allt-buggen), `test-fun-facts.R` (inkl. NA-sport-edge case),
  `test-pace-week-delta.R`, plus utvidgade `test-decoupling.R`-tester
  för `capped`-kolumnen och rolling-mean-exklusion.

## 2026-05-14 — Löpprofil-fliken: åtta nya karaktärs-plottar

Åtta plottar från `tmp/run_type_plots/`-sandlådan flyttades in i paketet
som riktiga `fetch.plot.*`-funktioner och exponeras nu via Shiny, MCP
(Vayu) och `inst/mcp_bridge.R`. Två befintliga plottar ersattes där den
nya gav bättre svar på samma fråga.

- **Ny flik "Löpprofil"** mellan Prestation och Tävling. Sex kort:
  tempo per år som ridges (volym-färg), tempo-fördelning i lugn/medel/
  snabb, längsta pass per år (topp-5 staplat), säsongsmönster i tempo,
  veckokilometer per år som heatmap, distans × tempo per epok.
- **Utveckling-fliken polerad.** "Tempo"-kortet visar nu medianpace per
  år med 25–75 %-band och sex objektiva milstolpar (ersätter den enkla
  scatter+loess som låg där). "Löpande år"-kortet visar nu kumulativ
  km vecka-för-vecka med innevarande år framhävt (ersätter
  stapeldiagrammet med en enda stapel per år). Löpande år-tabellen i
  accordion är oförändrad (`report_yearstatus`); Tempo-tabellen byter
  schema från `fetch.my.mean.pace` (år / totDuration / meanPace /
  minPace) till `report_yearstop` (År / Km/dag / Km, tot / Km, max /
  Tempo, medel / Turer) — bredare data med samma medelpace-kolumn.
- **MCP**: nytt verktyg `get_run_character(chart=..., after, before,
  sport)` med åtta chart-värden — `pace_year`, `pace_ridges`,
  `tertile_share`, `longest_runs`, `season_pace`, `heatmap_km`,
  `cumulative_km`, `distance_pace_era`. Plot-only (Image-retur).
- **Borttagningar**: `fetch.my.mean.pace`, `fetch.plot.mean.pace`,
  `plot_yearstatus`. CLI:s `--year-running --plot` använder nu
  `fetch.plot.cumulative_km`; `--total-pace --plot` använder
  `fetch.plot.pace_year`; `--total-pace`-tabellen är nu
  `report_yearstop`.
- **DESCRIPTION**: nya Imports — `ggridges`, `ggrepel`, `hexbin`,
  `scales`, `viridisLite`.

## 2026-05-13 — Pipeline notification fixes + Telegram mirror

Three concurrent regressions resolved (PR #18, #20):

- **Strava webhook restored.** HA `rest_command.traning_fetch_garmin`
  pointed at `localhost:8421`, but the receiver was hardened to bind
  only on the Tailscale IP (`100.93.126.68:8421`) in `65f850d`
  (2026-05-11). Three Strava-triggered fetches had failed silently
  with `Connect call failed`. HA URL repointed to Tailscale.
- **Timer-driven Garmin notifications now visible.**
  `scripts/garmin_fetch_import.sh` suppressed notify stderr via
  `2>/dev/null` and never called `log_notification()`, so
  timer-triggered imports were invisible both in the systemd journal
  and in `notifications.jsonl`. Refactored to mirror the
  `notify` + `log_notification` pair from `app.py`, pass payload via
  env vars (safe against quote chars in messages), and surface logger
  output. Triggers `garmin_timer` and `garmin_timer_insight`.
- **Telegram mirror added.** All pipeline notifications now fan out
  to a personal Telegram DM in addition to iOS push. Implementation
  switched once during the work: `platform: group` (legacy fan-out)
  silently dropped the Telegram half because the modern
  `notify.telegram_bot_752463669_<chat>` integration is only
  addressable via `notify.send_message` with `target.entity_id`, not
  as a legacy notify service. Final design is a HA script
  (`script.traning_notify`) that calls both channels explicitly.
  Python receiver POSTs to `script/traning_notify` with `{title,
  message}`.

Removed: stale `automations/traning_garmin_fetch.yaml.bak` on kailash.

Follow-up: issue #19 — morning readiness prose mixes `load_flag`
(yesterday's TRIMP > 2× ATL) with TSB (positive form), producing texts
like "Drar ner: hög belastning (TSB +9.4)". Plus HRV trend addendum
can appear together with "OK: stark HRV" because the two are computed
on independent windows.

## 2026-05-11 — Smart insight context line

Roadmap item "Smart insight notifications" closed (PR #17). The
morning readiness push now appends at most one prioritised trend
sentence from a fixed chain — first match wins, the rest stay
silent:

1. **Streak comeback** — "Första löpningen på N dagar." when today
   is the first run after ≥ 3 calendar days.
2. **ACWR commentary** — "ACWR 0.68 — låg belastning, bra
   återhämtning." / "ACWR 1.62 — hög belastning, skadetröskeln i
   sikte." when the ratio sits outside the normal 0.8–1.3 band.
3. **HRV downtrend** — "HRV sjunkande trend — ta det lugnt idag."
   when the 7-day linear slope is below -0.5 ms/day.

Opt-out via `TRANING_NOTIFY_CONTEXT=false` in `.Renviron`. Helpers
live in `R/insight_context.R`; `health_insight_readiness()` calls
`.insight_context_line()` between the existing weekly recap and
the final paste.

Race-readiness context deliberately deferred — there's no source
of truth for "next race" in the pipeline today.

## 2026-05-11 — Phase 5d: Taper plan & race readiness

Roadmap item "Phase 5d: Taper planning & race analysis" closed
(PR #16). Two new R primitives plus surfaces on every layer:

- `compute_taper_plan(summaries, race_date, distance_km,
  taper_weeks)` returns one ISO-week row from this Monday through
  race week. Volume curve linearly interpolates between baseline
  (4-week median of running km, including no-run weeks) and a
  0.45 race-week floor.
- `compute_race_readiness(summaries, health_daily, target_date,
  taper_weeks)` returns a 0–100 composite (CTL trend / projected
  TSB / HRV stability / resting-HR stability) plus Swedish prose
  and a status label (Klar ≥ 70, Tveksam 40–69, Inte klar < 40).
  Missing components are dropped from the average rather than
  zero-scored, and the prose surfaces which ones weren't measured.

Surfaces:
- MCP: `get_taper_plan()`, `get_race_readiness()` —
  `python/traning_cli/mcp/tools.py`.
- Shiny: `app/tRanat/pages/page_race.R` replaces the Phase-5d
  placeholder with date + distance + taper-week inputs and three
  cards (weekly plan, prose, readiness status header).

Algorithm trade-offs documented in `docs/dev/race-taper-design.md`.

## 2026-05-11 — Shiny backfill upload page

Roadmap item "Shiny import UI" closed (PR #15). New **Import** tab
in tRanat lets the user drop a zip (Withings export today, any
future `identify_archive()` target tomorrow), preview which
metrics + how many new canonical files would be written via
`--dry-run`, and commit with a single click. Uses the existing
`traning backfill` CLI under the hood via a small system2 wrapper
in `R/python_cli.R` — no reticulate, no duplicated archive
parsing.

## 2026-05-11 — Smart sport-mix metric switcher

Roadmap item "Sport-mix per month: kcal/time, not just km" closed
(PR #14) with one substantive deviation: the third axis is
**TRIMP**, not kcal. Effort beats energy as a comparable axis
across endurance + strength sessions, and TRIMP is already what
CTL/ATL build on, so no new data source was needed.

Sport-mix bars are now switchable between **distance** (km,
default), **duration** (active minutes — visible for gym/strength
too) and **TRIMP** (Banister, requires HR + duration > 10 min).
Exposed via `plot_sport_mix(metric=)`, MCP `get_sport_mix(metric=)`,
and a radio-buttons row on the Sport-mix Shiny page.

## 2026-05-11 — Utveckling-fliken visar full historik igen

Roadmap bug "Shiny Utveckling-fliken: full historik visas inte"
closed (PR #13). The page presents historical comparisons (April
over the years, monthly trend vs previous years, etc.) but was
wired to the global 12-month date preset, so the comparisons
silently collapsed to one or two recent years.

`page_progress_server()` now ignores the global `dates` reactive
for its month/year/pace panels — they receive `summaries` and
`sport` only, so the report/plot helpers see `from = NULL, to =
NULL` and `filter_by_daterange()` returns the data unchanged. The
"Datumperiod" card at the bottom keeps its own dateRangeInput for
ad-hoc range queries.

## 2026-05-11 — Daily totals for high-volume health metrics

Roadmap item "Daily pre-aggregation for high-volume metrics"
closed (PR #11) with a hybrid approach: keep raw intra-day
samples on disk, but stamp every canonical file for a sum-metric
with a precomputed `daily_total` so the R reader never has to
parse 1000+ samples just to get the day's total.

`active_energy` and `walking_running_distance` join
`.import_metrics` — they used to be excluded because parsing was
too expensive. Older canonical files lacking `daily_total`
continue to work via the existing parse-then-aggregate path; both
produce the same value.

## 2026-05-11 — Service hardening + Caddy ingress

Off-roadmap but landed alongside the Phase 5d work. Tailscale-only
binds on `traning-receiver` (100.x.x.x:8421) and `traning-vayu`
(100.x.x.x:8422); `traning-shiny` bound to loopback (127.0.0.1:8423)
and exposed publicly only through Caddy at `traning.niemi.cc`. Env
vars in `/etc/traning/env` drive all three units so the same
templates work across hosts. Documented in
`docs/user/pipeline-setup.md`.

## 2026-05-11 — Vayu MCP plot pipeline (file race + image spec)

Two roadmap items closed together:

- "Vayu plot returns 'Plot file not found'" (PR #10). R's
  `tempfile()` lived under the subprocess's per-process tempdir,
  which was wiped on exit before Python could read the PNG.
  Python now owns `<tempdir>/vayu_plots_uid<uid>/` with `0o700`
  perms + symlink-refuse + age-based GC; the path is passed to R
  via `--plot_path`. TOCTOU on the dir is handled with
  `mkdir(exist_ok=False)` + `lstat()` re-validation; the
  resolution is `os.getuid()`-based so the path is locale- and
  USER-env-immune.
- "Vayu plots invisible in OpenClaw webchat" (PR #12,
  1B-followup). `r_plot()` used to return a bespoke
  `{type: "plot", base64, …}` dict that spec-compliant MCP clients
  silently dropped. It now returns a `fastmcp.utilities.types.Image`,
  which FastMCP serialises to the standard
  `{type: "image", data, mimeType}` ImageContent.

## 2026-04-08 — MCP transport: SSH stdio → persistent SSE

Roadmap item "MCP transport: SSH → SSE over Tailscale" closed out
(commit `af3cbac`). Vayu now runs as a persistent SSE server
(`http://kailash:8422/sse`) instead of SSH stdio. `--sse` flag in
`python/traning_cli/mcp/server.py:67` selects the transport; host/port
come from `VAYU_HOST` / `VAYU_PORT` env vars. The systemd unit
`traning-vayu.service` launches `vayu --sse` directly, so each Claude
Code MCP call avoids the SSH handshake + R session startup cost.

Stdio mode remains available locally (default when `--sse` is absent)
but is no longer wired into a systemd unit; the SSE path has been
production-stable since April.

## 2026-05-07 — Per-sport training load (CTL/ATL/TSB)

Roadmap item "Per-sport CTL overlay" closed out as part of the
multi-sport refactor. `compute_pmc()` and `compute_trimp()` in
`R/advanced_metrics.R` accept a `sport=` parameter (single sport or
bucket name), returning CTL/ATL/TSB series isolated to the selected
sport. The MCP tool `get_training_load(sport=<bucket>)`
(`python/traning_cli/mcp/tools.py:126`) exposes the same view; default
remains `running` for backwards compatibility.

The companion plot `plot_sport_ctl_overlay()` is documented separately
under "Multi-sport visualisations" below.

## 2026-05-07 — Multi-sport Shiny dashboard

Final piece of the sport-agnostic refactor. The tRanat dashboard now
has a global sport selector in the header that propagates into every
metric panel, plus a new **Sport-mix** tab that visualises activity
across sports.

- **Global sport selector** (header). Choices group "Direkta sporter"
  (running, cycling, walking, swimming, strength, badminton,
  bordtennis, övrigt) and "Sammansatta" (curated buckets: endurance,
  ballsport, gym, wintersport, all). The selected value is forwarded
  to all metric panels (PMC, ACWR, EF, HRE, decoupling, HR-zones,
  recovery HR, etc.) so the same dashboard now answers questions for
  any sport — not just running.
- **Sport-mix tab.** Three new cards built on `plot_sport_mix()`,
  `plot_sport_ctl_overlay()`, and `plot_sport_calendar()`. The CTL
  overlay's checkbox row is derived from the active bucket so
  selecting `gym`/`ballsport`/`wintersport` exposes the bucket's
  actual member sports; selecting `all` exposes the sports actually
  present in the data (capped at 12 most common).
- **Decoupling pace gate is now sport-aware.** Both
  `compute_decoupling()` and `load_decoupling()` resolve
  `max_pace_min_km` through a shared helper: 5.0 (running easy-pace),
  1.5 (cycling), 6.0 (walking), 15.0 (swimming), and disabled (0) for
  multi-sport selections where a single min/km cutoff doesn't fit.
  Previous default of 5.0 silently filtered out nearly every cycling
  or `all`-bucket session.
- **New public helpers** for UI/integration code:
  `traning::filter_sport()`, `sport_bucket_names()`, `sport_label()`,
  `sport_bucket_members()`. Replaces triple-colon access into
  `.SPORT_BUCKETS`/`.sport_label_sv` from app/MCP code.

## 2026-05-07 — Multi-sport visualisations

Three new plot families in `R/plot_multisport.R`, also exposed via
Vayu (`get_sport_mix`, `get_sport_ctl_overlay`, `get_sport_calendar`)
and the Shiny app:

- **`plot_sport_mix()`** — stacked bar of distance per period (week /
  month / year) × sport. Curated buckets and `all` aggregate
  consistently with the rest of the toolchain.
- **`plot_sport_ctl_overlay()`** — cross-sport CTL trajectories on a
  shared axis so cycling vs running fitness can be compared directly.
- **`plot_sport_calendar()`** — daily activity-calendar heatmap
  coloured by sport. Locale-independent (`%u` ISO weekdays) so
  rendering is identical on macOS dev and the Arch Linux Shiny host.

## 2026-05-07 — `--sport=` flag on CLI

Both the R CLI (`Rscript inst/cli.R`) and the Python CLI (`traning
report …`, `traning datesum`, etc.) accept `--sport=` to scope every
metric report to a single sport, a Swedish alias (`cykling`,
`löpning`, `gång`), or a curated bucket (`endurance`, `ballsport`,
`gym`, `wintersport`, `all`). Default remains `running` for
backwards compatibility — every existing invocation behaves as
before.

## 2026-05-07 — Sport-aware notifications

The daily readiness prose now surfaces actual training activity, not
just the health components. Two new lines may follow the existing
"Drar ner / OK"-block:

- **`Senaste dygnet: …`** — per-sport distance summary for the 24h
  window from the rendered date 00:00 UTC through the following
  midnight. Shown whenever any sport totals ≥ 0.1 km; sports without
  recorded distance (gym/strength) are silently dropped.  Example:
  `Senaste dygnet: löpning 13 km, gång 3.0 km.`
- **`Vecka: …`** (Sun) / **`Förra veckan: …`** (Mon) — ISO-week recap.
  - 1 sport: `Vecka: 32 km löpning. -5 km mot förra veckan.`
  - 2 sports: `Vecka: 45 km (löpning 30, cykling 15). +8 km mot förra veckan.`
  - 3+ sports: `Förra veckan: 102 km över 3 sporter (cykling 54, löpning 32, gång 17). -17 km mot förra veckan.`

Both lines are silent when there's nothing useful to say (no recent
activity, off-day for the weekly recap, all-zero week). Distances
render with one decimal under 10 km and as integers from 10 km up.

Set `TRANING_NOTIFY_SPORT=false` in `.Renviron` to suppress both lines
(default is on). Existing prose (`Dagsform`, `Drar ner`, `OK`) is
unchanged regardless of the setting, so iPhone push and Shiny
rendering remain backwards compatible.

## 2026-04-25 — Notification noise reduction

Trim push notifications to the signals that carry information:
- **Workouts** are saved silently. The receipt push (`Workouts: N
  mottagna`) was pure ack noise; the downstream health delta is the
  actual signal.
- **Garmin chain** collapses into a single combined notification per
  fetch. Was: trigger ack + import line + insight (3 pushes per run);
  now: insight only for single-pass batches, "Import: N pass …"
  prefixed for multi-pass batches.
- **Health pushes** are debounced. Multiple HAE batches arriving within
  `TRANING_HEALTH_DEBOUNCE` seconds (default 600) collapse into one
  import and at most one notification. An empty delta produces no
  notification (the old `"X filer importerade ✅"` fallback is gone).
- **Pass-only metrics** (cardio recovery, ground contact, power, speed,
  stride length, vertical oscillation) are no longer surfaced in the
  daily health delta — they belong to a per-session insight that does
  not yet exist. Labels/units are kept for that future use.
- Error notifications (import MISSLYCKADES, timeouts) are unchanged.

## 2026-04-09 — Delta-based health insights, notification logging

### Delta-based health insights
- Health insight notifications now report **only what changed** in the
  specific push, compared against a 7-day rolling average. Previously
  the same HRV/sleep/resting HR values were repeated every push.
- Three-tier metric classification:
  - **Tier 1 (always report):** VO2max, SpO2, cardio recovery,
    respiratory rate, running biomechanics (stride, ground contact,
    power, vertical oscillation), wrist temperature.
  - **Tier 2 (report if significant):** HRV (>=5 ms vs 7d), resting HR
    (>=4 bpm vs 7d), sleep total (>=30 min vs 7d or <5h30), deep sleep
    (>=18 min vs 7d).
  - **Tier 3 (ignore):** steps, active energy, flights climbed, heart
    rate min/avg/max, nutritional metrics, etc.
- Unknown metrics default to tier 1 (always report).
- Import + insight merged into a single atomic R process — eliminates
  the race where the insight script couldn't see pre-import state.
- Concurrent health pushes serialized via threading lock.

### Never-silent notifications
- The system **always** sends a notification after health import,
  regardless of outcome. Fallback messages for: no meaningful changes,
  import failure, timeout.
- Previously, insight R script failures were silently swallowed.

### Notification log
- All notifications (sent and failed) logged to
  `$TRANING_DATA/logs/notifications.jsonl` (JSONL, one line per event).
- Fields: timestamp, trigger type, title, message, sent status, error.
- Covers all notify points: health push, workout, garmin trigger,
  import, insight.

### Import performance
- Health import now only parses metrics that are actually consumed by
  R functions, reports, and MCP tools (~19 metrics). High-volume but
  unused metrics (active_energy, basal_energy_burned, etc.) are skipped
  — reducing import time from ~60s to ~5s on kailash.
- Canonical files remain on disk; add metric to `.import_metrics` and
  run `--import-health --force` to include.

### Withings backfill, HAE hostname fix

### Backfill from external exports
- New `traning backfill <zipfile>` CLI command: auto-detects archive
  type and writes canonical per-day JSON files for missing dates.
- First supported format: Withings data export (weight, body fat %,
  lean body mass). Extensible dispatcher for future formats.
- Backfilled 597 canonical files from Withings export (2012–2026),
  filling the HAE gap (2025-03 → 2026-04) and adding early data.

### HAE TCP host
- Default `HAE_HOST` changed from hardcoded LAN IP to Tailscale
  hostname, making TCP fetch work regardless of network.

---

## 2026-04-08 — Adaptive plot granularity, notification improvements

### Notification logging
- App-level logging now reaches systemd journal (`logging.basicConfig`
  in server `__init__.py`). Previously only uvicorn access logs were
  visible.
- `notify.py` logs full notification text: title + message on both
  success and failure.

### Notification quality
- **Import message:** now shows count, date range and total km
  ("Import: 1 pass (08 apr), 6.4 km totalt") instead of contextless
  "Distance: 169.83km total; 33.97km on average".
- **Garmin insight:** removed TRIMP (meaningless without context).
  Keeps km, pace, HR, and monthly comparison.
- **Health insight:** only shows metrics present in the import. Missing
  values are omitted entirely instead of showing "?".
- **Timeout:** `--import-health` now unlimited (background task, was
  600s and timed out after deploy). `--import` (garmin) set to 300s.
  Elapsed time logged as watchdog.

### Notification debugging docs
- New section in `docs/dev/pipeline-design.md`: ordered checklist of
  where to look (journal → HA log → HA logbook → data repo → iPhone).
- Updated troubleshooting in `docs/user/pipeline-setup.md` with
  concrete commands for each source.

### Plots adapt to date range
All time-series plots now respond to the span between `from` and `to`:
- **Short spans (< 60 days):** larger points, no loess smoother, no
  rolling average, angled date labels, daily/weekly aggregation
- **Medium spans (2–12 months):** weekly aggregation for zones,
  rolling averages shown, moderate loess span
- **Long spans (> 1 year):** monthly aggregation, sparse tick marks,
  small points with full smoothing

Affected plots: EF, HRE, decoupling, recovery HR, PMC, resting HR,
HRV, sleep stages, zone distribution, polarization index.

Shared helpers in `plot.R`: `.compute_span_days()`,
`.adaptive_date_scale()`, `.adaptive_datetime_scale()`,
`.filter_date_range()`.

### Test fixes
- Wrapped expected-warning calls in `expect_warning()` /
  `suppressWarnings()` (decoupling, MCP bridge)
- Set `HR_MAX` envvar in PMC test to avoid missing-envvar warning
- Test suite: 319 PASS, 0 WARN

---

## 2026-04-07 — Import correctness, notifications, cache portability

### trackeRdataSummary fix (root cause)
- **Root cause found:** `dplyr::mutate()` on a `trackeRdataSummary`
  object triggers the class's broken `[` method, expanding 1 row to 28
  (one per column). Same trackeR version (1.6.1) on both machines — the
  issue is the class, not the version.
- **Fix:** Strip `trackeRdataSummary` class immediately after
  `summary()` in `get_new_workouts()`, before any dplyr operations.
  Combined with the existing strip in `my_dbs_load()`, summaries are
  always plain data.frames.
- **Summaries sorted on save:** `my_dbs_save()` now sorts by
  `sessionStart` before writing. Gconnect files (T-format names) were
  sorted by filename, not chronologically.

### Push notifications (3-step pipeline)
Each data receive now triggers three notifications:
1. **Receive:** "Hälsodata: N metrics mottagna" / "Garmin fetch: ..."
2. **Import:** "Import garmin/hälsa: ..." (success or failure)
3. **Insight:** session summary or health snapshot

Garmin insight example:
  `Löpning 8.1 km, 5:00/km, puls 141, TRIMP 63. Snabbare än månadens snitt (5:07).`

Health insight example:
  `Hälsa 2026-04-07: vila 64 bpm, HRV 107 ms, sömn 6.2 h`

Insight always ends on a positive note: faster → longer → monthly total.

### HA automation
- Strava trigger now filters out `unavailable` and `unknown` states,
  preventing spurious Garmin fetches on sensor reconnect.

### Cache portability (kedar → kailash)
- `summaries.RData` is portable between machines: `get_new_workouts()`
  matches on `basename()`, not full paths. Copying kedar's cache to
  kailash lets it skip all known files and only import new ones.
- Verified: 4491 files matched as "Redan inläst", 1 new file imported
  (seconds instead of hours).

### Other
- `DESCRIPTION`: author email added

---

## 2026-04-06 — Pipeline and deploy fixes

### Import pipeline
- **Auto-import after data receive:** R import now runs automatically
  after every Garmin fetch (webhook + timer) and HAE data push (health +
  workouts). Previously, raw data was fetched but never parsed into
  RData cache on kailash.
- **Batch checkpoints:** `get_new_workouts()` saves cache every 500
  files during import, preventing data loss on crash. Critical for
  first-time imports (~4500 files).
- **Fixed NULL assignment crash:** `myruns[[i]] <- NULL` silently does
  nothing in R (NULL removes list elements), causing subscript-out-of-bounds
  on next access. Now uses intermediate variable.
- **Fixed empty summaries on first import:** `basename(summaries$file)`
  crashed when summaries had no `file` column (fresh install).
- **Stripped `trackeRdataSummary` class on load:** trackeR's `[` method
  expects exactly 6 columns, breaking all dplyr operations. Converted
  to plain `data.frame` at load time.

### Deploy (`deploy.sh`)
- **R dependency install:** `deploy.sh code` now runs
  `scripts/install_r_deps.sh` after Python deps. Script reads
  DESCRIPTION, checks pacman (Arch) first, falls back to CRAN with
  parallel compilation.
- **`.Renviron` generation:** Now includes `R_LIBS_USER=~/R/library`
  (user library for R packages not in system library) and
  `LANG=sv_SE.utf8` (prevents encoding warnings for Swedish column
  names).

### New files
- `scripts/install_r_deps.sh` — R dependency installer with
  pacman-first strategy and `--check` dry-run mode

---

## 2026-04-06 — Phase 5c: Vayu MCP server

### MCP server (`python/traning_cli/mcp/`)
- **Vayu** — FastMCP server exposing tRäning as 15 MCP tools for Claude
- Transport: stdio (Claude Code / Claude Desktop)
- Entry points: `vayu` command and `traning mcp`
- R bridge (`inst/mcp_bridge.R`): function dispatch with whitelisted
  functions, conditional data loading, JSON/PNG output
- Python bridge (`r_bridge.py`): subprocess helpers with input validation
  (control char stripping, date format validation, timeout clamping)
- Standardized response envelope: `{schema_version, summary, details, _meta}`

### Tools (15)
- **Health & Readiness:** `get_readiness`, `get_sleep`, `get_hrv`
- **Training Load:** `get_training_load` (PMC/ACWR/monotony),
  `get_efficiency` (EF/HRE), `get_zones` (Seiler 3-zone + PI)
- **Sessions:** `get_sessions`, `get_monthly_summary`, `get_yearly_summary`
- **Trends:** `get_decoupling`, `get_recovery_hr`, `get_resting_hr`,
  `get_vo2max`
- **Comparison:** `compare_periods` (two date ranges side by side)
- **Reference:** `explain_metric` (definitions, thresholds, references)
- All tools support `after`/`before` date filtering and `plot=True`
  for PNG chart output (base64-encoded)

### Resources
- `vayu://metrics` — available metrics with descriptions
- `vayu://thresholds` — reference thresholds for all metrics

### Prompts (Swedish)
- `daglig_check` — daily readiness + recent sessions + recommendation
- `veckoutvardering` — weekly volume, intensity balance, trends
- `konditionsbedomning` — 3-month fitness assessment (EF, CTL, zones)

### Dependencies
- `fastmcp>=2.0` added to `pyproject.toml`

### Tests
- 317 tests total (was 292), all passing
- New `test-mcp-bridge.R` (25 tests): function whitelist, data/plot
  output modes, date filtering, error handling

---

## 2026-05-11 — Service hardening for kailash ingress

### Deployment defaults (`python/traning_cli/server/deploy/`)
- `traning-shiny.service` now reads `TRANING_SHINY_HOST` /
  `TRANING_SHINY_PORT` from `/etc/traning/env` so the dashboard can stay on
  loopback behind a reverse proxy.
- `traning-receiver.service` now reads `TRANING_RECEIVER_HOST` /
  `TRANING_RECEIVER_PORT` from `/etc/traning/env` instead of binding to
  `0.0.0.0`.
- `traning-vayu.service` now relies on `VAYU_HOST` / `VAYU_PORT` from the env
  file rather than hardcoding a public bind in the unit.
- `traning-env.example` documents the kailash default: Shiny on loopback,
  receiver + Vayu on the Tailscale IP.

### Operations docs
- `docs/user/pipeline-setup.md` now points Health Auto Export and ad-hoc curls
  at kailash's Tailscale IP for the receiver.
- `docs/roadmap.md` gained an ingress-hardening item so the deployment model is
  explicit in the repo, not only in host-local config.

---

## 2026-04-06 — Phase 5b: Automated health and training data pipeline

### FastAPI receiver (`python/traning_cli/server/`)
- `POST /v1/health` — accepts HAE health metrics JSON, saves one file per
  metric to `health_export/metrics/` using same `{metric}_{first}_{last}.json`
  naming as TCP pipeline. Compatible with R-side manifest-based import.
- `POST /v1/workouts` — accepts HAE workout JSON, saves one file per workout
  to `health_export/workouts/` as `{name}-{timestamp}.json`
- `POST /v1/trigger/garmin` — triggers Garmin Connect fetch in background.
  Used by Home Assistant automation (HA runs in Docker, cannot call host binaries)
- `GET /v1/status` — uptime, last received, total pushes
- `GET /health` — healthcheck
- API key authentication on all `/v1/` endpoints (`X-API-Key` header)
- HA push notifications on data receipt via `notify.mobile_app_anandavani`
- Git commits only when data actually changed (`git diff --cached --quiet`):
  repeated HAE pushes with identical data produce no extra commits

### CLI commands (`python/traning_cli/main.py`)
- `traning serve` — start FastAPI receiver (default port 8421)
- `traning pull` — git pull data repo from GitHub remote
- All `sync` commands auto-pull from remote before fetching when configured

### Deployment infrastructure (`python/traning_cli/server/deploy/`)
- `deploy.sh` with subcommands: `code`, `secrets`, `tokens`, `status`, `all`
  - `code` — git pull on kailash + pip install + copy systemd units + restart
  - `secrets` — SCP credentials to /etc/traning/env, generate .Renviron
  - `tokens` — SCP Garmin auth tokens from kedar to kailash
  - `status` — systemctl status + journalctl tail
- Credentials never committed: `traning-env.local` gitignored, deployed via SCP
- Garmin auth done on kedar (browser-based), tokens SCP'd (~1 year validity)

### Systemd services on kailash (Arch Linux)
- `traning-receiver.service` — FastAPI on :8421 (auto-start at boot,
  restart on failure)
- `traning-garmin.timer` — fallback fetch every 2h, 06–22 (primary trigger
  is Strava webhook via HA)
- `traning-push.timer` — daily git push to GitHub at 03:00

### Strava → Home Assistant → Garmin fetch
- `ha_strava` HACS integration installed, connected to Strava account
- `sensor.strava_kristian_niemi_recent_activity` updates on each new activity
- HA automation triggers `rest_command.traning_fetch_garmin` which POSTs
  to `localhost:8421/v1/trigger/garmin` — works because HA container
  uses host networking
- HA sends push notification to anandavani on trigger
- Chain: Garmin watch → Garmin Connect → Strava → ha_strava → HA automation
  → FastAPI → `traning fetch garmin`

### Data sync
- Private GitHub repo (`krissen/traning-data`) for sync between kailash and kedar
- Deploy keys (no passphrase) for passwordless push/pull on kailash:
  `github-data` alias for traning-data, `github-code` for traning repo
- HAE (Health Auto Export) iOS app pushes health data automatically to kailash
- `traning pull` on kedar fetches kailash's data via GitHub

### Dependencies
- `fastapi>=0.100` and `uvicorn[standard]>=0.20` added to `pyproject.toml`

---

## 2026-04-06 — Phase 4g: Aerobic decoupling

### Aerobic decoupling metric (`R/advanced_metrics.R`)
- `compute_decoupling()` — compares pace:HR efficiency between first and
  second half of a run to quantify cardiac drift
- Time-based processing: warmup exclusion, smoothing window and midpoint
  split all use the `time` column, not row indices — critical because
  older Garmin devices (pre-2017) log at 3–7 second intervals
- Steady-state filter (`max_half_speed_diff_pct = 10`): rejects sessions
  where mean speed differs >10% between halves. Without this, pacing
  artefacts (warm-up progression, fartlek, negative splits) produce large
  spurious negative values. Empirically retains ~79% of sessions while
  eliminating virtually all extreme outliers
- Threshold bands: <3% well-coupled, 3–5% acceptable, 5–8% moderate
  drift, >8% significant aerobic limitation
- `load_decoupling()` — incremental RData cache with parameter-aware
  invalidation (duration, pace, warmup, smoothing, steady-state threshold)
- 534 qualifying sessions from 2005–2026

### HR data repair (`R/import.R`)
- `repair_myruns_hr()` — finds sessions where summaries has avgHR > 0
  but myruns per-second HR is all NA/zero, and re-parses the original
  TCX file. Root cause: older trackeR version silently dropped HR data
  during import for certain TCX format variants, despite the raw files
  being intact
- `--repair-hr` CLI flag
- Recovered 358 sessions (2007–2020), bringing per-second HR coverage
  from 3554 to 3904 running sessions

### Plot fix (`R/plot.R`)
- Fixed `xlim` crash when only `--after` or only `--before` is specified
  (was `c(from, NULL)` → length 1; now `c(from %||% NA, to %||% NA)`)
- Affects all plot functions with `from`/`to` parameters

### Visualization (`R/plot.R`)
- `fetch.plot.decoupling()` — two-panel faceted chart:
  upper panel: scatter + loess + 28-day rolling mean + threshold bands;
  lower panel: weekly km bars for volume context

### Report (`R/report.R`)
- `report_decoupling()` with columns: Datum, Km, Tempo, HR,
  Dekopp %, Dekopp 28d, Temp

### CLI
- R CLI: `--decoupling` flag with `--force` for cache bypass
- Python CLI: `traning decoupling [--plot] [--force] [--after/--before]`

### Tests
- 292 tests total (was 259), all passing
- New `test-decoupling.R` (33 tests): known decoupling values, zero/negative
  decoupling, sport/duration/pace filters, steady-state filter, NULL/missing
  data handling, temperature annotation, report formatting, cache roundtrip

---

## 2026-04-06 — Refactor: Unified report function signatures

### Unified `(summaries, n, from, to)` signature (`R/report.R`)
- All 6 basic report functions now accept `n`, `from`, `to` parameters:
  `report_monthtop`, `report_monthstatus`, `report_monthlast`,
  `report_yearstop`, `report_yearstatus`, `report_runs_year_month`
- New `.filter_input()` helper filters raw summaries by `from`/`to`
  on `sessionStart`, reusing `filter_by_daterange()` from `R/daterange.R`
- `report_runs_year_month` no longer uses `do_year`/`do_month` — replaced
  by `from`/`to` with default=current month
- `report_monthlast` `print()` side effect removed

### `--limit` on all commands (`inst/cli.R`)
- All basic report commands now support `--limit` (`report_monthstatus`,
  `report_monthlast`, `report_yearstop`, `report_yearstatus`,
  `report_runs_year_month` — `report_monthtop` already had it)
- `summaries_filtered` pre-filter variable removed — each function
  handles its own filtering via `from`/`to`
- `--total-pace` uses inline `filter_by_daterange()` call

### Plot pass-through (`R/plot_reports.R`)
- All 6 plot functions accept and forward `from`/`to` to their report functions
- `plot_runs_month` no longer uses `do_year`/`do_month`

### Shiny app (`app/tRanat/server.R`)
- 12 call sites (6 report + 6 plot) switched from `summaries_f()` to
  `summaries` + `from`/`to` from global date preset
- `summaries_f()` kept for pace tab only

### Tests
- 259 tests total (was 223), all passing
- New `test-report-basic.R` (38 tests): signature validation, `n` limiting,
  `from`/`to` filtering, descending sort, no side effects

---

## 2026-04-06 — Remove Phase 4h (FIT & Polar import) from roadmap

Data audit confirmed that all 2 093 FIT files (2012–2020) are already
covered by corresponding TCX files (~1:1 per year). The 265 SRD files
(2004–2006) were previously converted to TCX (in `tcx/srd-import/`).
Cache covers 4 619 activities from 2004-12-31 to 2026-04-05 — no gaps.
FIT/SRD import adds no new data; phase removed.

## 2026-04-06 — Phase 4f: HR zone distribution & polarization index

### Zone computation (`R/hr_zones.R`)
- Seiler 3-zone model: Z1 (low, <VT1), Z2 (threshold, VT1–VT2),
  Z3 (high, ≥VT2) with configurable thresholds (default 80%/90% HRmax)
- Two data sources with hybrid fallback:
  - Per-second HR classification from myruns (2932 sessions, 2004–2022)
  - Garmin JSON hrTimeInZone fallback for sessions without per-second
    data (317 sessions, 2023+)
- Treff (2019) Polarization Index: PI = log₁₀((Z1/Z2) × Z3 × 100)
  with edge-case handling (Z2=0 uses Eq. 2, Z3=0 → PI=0)
  - PI > 2.0 = polarized, PI ≤ 2.0 = non-polarized
- Cross-validation function comparing Garmin device zones vs per-second
- Incremental cache (`zone_distribution.RData`): first run ~8s for
  4500 sessions, subsequent runs ~2s; caches both computed and skipped
  sessions; `--force` clears cache

### Time-varying HRmax (`R/physiology.R`)
- `get_hr_max_at(date)` returns per-date HRmax that declines with age
- Priority: BIRTH_YEAR env + Tanaka formula (208 − 0.7 × age), then
  linear fit of yearly 98th percentile from garmin_maxHR, then fallback
- Zone thresholds now per-session: a 2004 run (HRmax 192) gets different
  VT1/VT2 than a 2026 run (HRmax 176)
- `BIRTH_YEAR` added to `.Renviron` / `.Renviron.example`

### Visualizations (`R/plot_zones.R`)
- `fetch.plot.hr_zones()` — stacked bar chart (monthly zone distribution)
  with 80% Z1 target line; auto-scaling x-axis for 1–20+ year spans
- `fetch.plot.polarization()` — PI trend with polarized/non-polarized bands
- `fetch.plot.zone_comparison()` — scatter cross-validation (Garmin vs
  per-second) with identity line and deviation coloring

### CLI
- R CLI: `--hr-zones` flag (table or `--plot`)
- Python CLI: `traning zones [--plot] [--force] [--after/--before]`

### Report sorting
- All `report_*()` tables now sort newest first (descending chronological)
- Applies to all 15 report commands via `.tail_or_daterange()` and
  individual `arrange(desc())` calls

### Tests
- 223 tests total (was 174), all passing
- New `test-hr-zones.R` (49 tests): zone distribution, PI formula with
  Treff 2019 reference values, report formatting, edge cases

---

## 2026-04-06 — Phase 5a+: Health import performance

### Incremental health import (`R/health_export.R`)
- File manifest (`health_import_manifest.json`) tracks mtime and size per
  imported JSON file in `$TRANING_DATA/cache/`
- `import_health_export()` compares files against manifest and only parses
  new or modified files — skips unchanged ones entirely
- Typical incremental import: 2–3 new files instead of 120+
- `--force` flag bypasses manifest and re-imports everything
- Manifest updated atomically after successful cache save

### CLI updates
- R CLI: new `--force` flag on `--import-health`
- Python CLI: `traning import health --force`, `traning sync health --force`

### Tests
- 174 tests total (was 159), all passing
- New manifest tests: new file detection, unchanged skip, modified detection,
  roundtrip save/load, force bypass

---

## 0.4.0 — Apple Watch integration & readiness model

### Apple Watch health data pipeline (`R/health_export.R`)
- New module parses Health Auto Export (HAE) iOS app JSON exports
- Handles 3 data formats: standard qty, heart rate Min/Avg/Max, nested sleep
- Source filtering: removes Garmin Connect contamination from resting HR
  (Connect reports ~100 bpm vs Apple Watch ~50 bpm; HAE averages them)
- Raw sleep segment parser: 96K+ segments across 13 years from 6+ sources
  (Sleep Cycle, Apple Watch, Oura, AutoSleep, etc.), with per-night source
  selection (prefers AW staging), segment deduplication, and overlap-safe
  aggregation
- Daily aggregation for non-aggregated exports (sum for steps/energy,
  mean for physiological metrics, min/max for heart rate)
- Cache I/O: `load_health_data()` / `save_health_data()` → `health_daily.RData`
- Convenience: `pivot_health_wide()`, `get_readiness()` with Ln(RMSSD)

### Data backfill
- TCP backfill script (`python/backfill_tcp.py`) queries HAE TCP server on
  iPhone in 3-month chunks, saves per-metric JSON files
- 117K rows, 91 metrics, 2013–2026 imported:
  - Sleep: 4471 nights (2013+), Resting HR: 2976 days (2017+),
    HRV: 2934 days (2017+), VO2max: 2204 days (2017+),
    Cardio recovery: 858 days (2022+), plus step count, active energy,
    walking metrics, body composition, running mechanics, etc.
- Known gaps: 2023-06 → 2024-03 and 2025-03 → 2025-12 (missing from HealthKit)

### Health visualizations (`R/plot_health.R`)
- `fetch.plot.resting_hr()` — 9-year trend with LOESS + annual means
- `fetch.plot.hrv()` — Ln(RMSSD) with 7-day rolling baseline ± 1 SD band
- `fetch.plot.sleep()` — total sleep LOESS + monthly stage breakdown
  (kärnsömn/REM/djupsömn/vaken) with 7h target line
- `fetch.plot.vo2max()` — Apple Watch VO2max estimate trend

### Readiness model (`R/readiness.R`)
- `compute_readiness()` — daily composite score (0–100) fusing Apple Watch
  health data with Garmin training load
- Four components via piecewise-linear scoring:
  - HRV (35%): Ln(RMSSD) z-score vs 7-day rolling baseline
  - Sleep (30%): total hours + staging quality bonus/penalty
  - Resting HR (20%): deviation from 30-day rolling baseline
  - Training load (15%): previous day's TRIMP ratio to ATL
- NA-aware weight redistribution when components are missing
- Warning flags: HRV suppression (z < -1), sustained RHR elevation
  (>5 bpm for 3+ consecutive days), poor sleep + suppressed HRV,
  acute load spike (>2× ATL)
- Traffic-light status: Grön (≥70), Gul (40–69), Röd (<40)
- Data quality tracking: full/partial/minimal
- `fetch.plot.readiness_score()` — 4-panel patchwork dashboard:
  score with zone bands, HRV with baseline ribbon + flag markers,
  sleep bars with flag coloring, ATL/CTL lines + TRIMP bars
- Based on Seshadri 2019, Plews 2013, Buchheit 2014, Simpson 2017

### Shiny app updates
- New top-level "Readiness" tab with integrated 4-panel dashboard + table
- New "Hälsa" menu with Vilopuls, HRV, Sömn, VO2max tabs
- Health data loaded at startup via `load_health_data()` in global.R
- Readiness dashboard uses renderPlot (patchwork incompatible with plotly)

### CLI updates
- `--readiness` — daily readiness table or 4-panel dashboard (with `--plot`)
- `--import-health` — import Apple Watch health data from HAE JSON files
- Supports `--after`/`--before`/`--limit` for date filtering
- `patchwork` added to Suggests in DESCRIPTION

### Tests
- 159 tests total (was 93), all passing
- New `test-health-export.R` (28 tests): parser formats, source cleaning,
  aggregation, pivot, readiness accessor
- New `test-readiness.R` (66 tests): piecewise scoring, component scores,
  weighted composite, consecutive flag, integration tests

---

## 0.3.0 — Unified output system

### Consistent table/plot toggle for all commands
- All 14 report commands now support both table and plot output via `--plot`
- Advanced metrics (EF, HRE, ACWR, monotony, PMC, recovery HR) previously
  plot-only — now default to table output like all other commands
- New `report_ef()`, `report_hre()`, `report_acwr()`, `report_monotony()`,
  `report_pmc()`, `report_recovery_hr()` functions in `R/report.R`
- `report_monthtop()` now accepts `n` parameter (was hardcoded to 10)
- `--limit` flag to control table row count on any command

### File output with format support
- `--output FILE` saves output to file (both plots and tables)
- `--format` for explicit format: plots (`pdf`, `png`), tables (`csv`,
  `json`, `jsonl`, `xlsx`)
- Default save location: `$TRANING_DATA/output/plots/` and
  `$TRANING_DATA/output/tables/` with timestamped filenames
- `--no-open` suppresses auto-opening of saved files (open is default)
- `save_plot()` and `save_table()` helpers in `R/utils.R`
- JSONL output in preparation for MCP server integration

### Configurable defaults via environment
- `TRANING_OUTPUT_DIR` — base directory for saved output
- `TRANING_PLOT_FORMAT` — default plot format (default: pdf)
- `TRANING_TABLE_FORMAT` — default table format (default: csv)
- `TRANING_OPEN` — auto-open after save (default: true)

### Date filtering fix for time-series metrics
- ACWR, monotony, PMC, EF, HRE, recovery HR now receive full unfiltered
  data for computation; date range applied to the output only
- Previously, `--after`/`--before` pre-filtered input data, corrupting
  rolling-window calculations at boundaries
- Time-series plot functions accept `from`/`to` parameters that override
  the `days=365` default

### Python CLI updates
- All commands forward `--output`, `--format`, `--no-open`, `--limit`
- Advanced metric commands now respect `--plot` toggle (was hardcoded to
  always-plot)

### Shiny app rebuilt from scratch
- `global.R` — data loading at startup with Garmin JSON augmentation
- `ui.R` — `navbarPage` with 5 sections: Månad (4 tabs), År (2 tabs),
  Tempo, Datumperiod (with date picker), Avancerat (6 tabs)
- `server.R` — all 14 report types with both plot and table output
- Each tab shows plot + interactive DT table simultaneously
- Recovery HR gracefully handles missing Garmin data

### Tests
- 65 tests total (was 36), all passing
- New `test-report-advanced.R` covering all 6 advanced report functions,
  `save_plot()`, and `save_table()` (CSV, JSON, JSONL)

---

## 2026-04-05 — Phase 4e: Literature-driven metric expansion

### Data pipeline: Garmin JSON integration (`R/garmin_json.R`)
- New module reads 4398 Garmin JSON file pairs (summary + details)
- Handles both old format (summaryDTO-nested, pre-late-2024) and new format
  (flat top-level keys)
- `import_garmin_json()` — batch-reads all JSON, extracts maxHR,
  hrTimeInZone_1..5, vO2MaxValue, recoveryHeartRate, directWorkoutRpe,
  averageTemperature, minHR
- `augment_summaries()` — joins Garmin JSON fields to summaries via
  timestamp matching (±120 s tolerance)
- Added `jsonlite` to DESCRIPTION Imports

### Physiological configuration (`R/physiology.R`)
- `import_resting_hr()` — parses Apple Watch resting HR CSV
  (2431 daily observations, 2017-09 to 2024-10); filters out Garmin
  "Connect" entries and physiological outliers
- `get_hr_max()` — four-level priority: HR_MAX env → 98th percentile of
  Garmin maxHR → Tanaka formula → 185 bpm fallback
- `get_hr_rest(date)` — time-varying resting HR from Apple Watch data
  (backward-looking 30-day rolling mean); falls back to HR_REST env or
  50 bpm for dates outside AW coverage
- `save_resting_hr()` / `load_resting_hr()` — RData cache

### New metric: HRE — Heart Rate Efficiency (`R/advanced_metrics.R`)
- `compute_hre()` — avgHR × avgPace = beats/km (Votyakov et al. 2025)
- Filter: running, >5 km, HR > 0; 28-day rolling mean
- Votyakov thresholds: <700 well-fitted, 700-750 fitted, >800 poorly-fitted
- `fetch.plot.hre()` — scatter + rolling mean + threshold bands
- CLI: `traning hre`

### New metric: TRIMP / CTL / ATL / TSB — Performance Management Chart
- `compute_trimp()` — Banister bTRIMP per session (Morton 1990 formula)
  with time-varying HRrest from Apple Watch data
- `compute_pmc()` — daily CTL (42-day EWMA), ATL (7-day EWMA),
  TSB = CTL - ATL (Murray 2017 EWMA method)
- `fetch.plot.pmc()` — three-panel chart: fitness/fatigue lines, TSB zone
  bars (with coaching heuristic caveat), daily TRIMP bars
- CLI: `traning pmc --after -1y`

### New metric: Recovery Heart Rate
- `compute_recovery_hr()` — extracts post-workout recovery HR from enriched
  summaries (520 activities, Nov 2023+), 28-day rolling mean
- `fetch.plot.recovery_hr()` — scatter + rolling mean trend
- CLI: `traning recovery-hr`

### ACWR corrections (literature-driven)
- Fixed underloading threshold 0.5 → 0.8 (Hulin 2016)
- Added uncoupled ACWR as dashed grey line on plot (Impellizzeri 2020:
  coupled variant systematically dampens spikes)
- Added `weekly_pct_change` column (Nielsen 2014: >30% = injury risk)

### EF improvements (literature-driven)
- Refactored `fetch.plot.ef()` to dual-panel chart with weekly km bars
  below (volume context, per Votyakov 2025 recommendation)

### CLI updates
- R CLI: new `--hre`, `--pmc`, `--recovery-hr` flags
- Python CLI: new `traning hre`, `traning pmc`, `traning recovery-hr`
  commands

---

## 2026-04-05 — Phase 4d: Evidence-based primer rework

All 6 research themes rewritten with actual literature findings:
1. Continuous Wearable Data (6 papers)
2. Cardiac Drift & Decoupling (5 papers)
3. Pace-HR Efficiency (6 papers)
4. HR Zone Distribution (7 papers)
5. Volume Periodization / ACWR (9 papers)
6. Training Load / TRIMP (12 papers)

Tracking: `research/_analys/PROGRESS.md` (all items complete).

---

## 2026-04-05 — Phase 4c: Flexible date ranges & plot variants

### Date range system (`R/daterange.R`)
- New `--after`, `--before`, `--span` flags on all report and plot commands
- Flexible date expressions: absolute (`2023`, `2023-03`, `2023-03-04`) and
  relative (`-3w`, `-1y`, `-6m`, `-10d`)
- `--span` for windowed queries: `--after -1y --span 3m` = 3-month window
  starting 1 year ago
- Legacy `--datesum YYYY-MM-DD--YYYY-MM-DD` format still works
- Pre-filters summaries upstream — existing report functions unchanged

### Plot variants for all table commands (`R/plot_reports.R`)
- New `--plot` flag switches table output to a chart
- `plot_monthtop()` — horizontal bar chart, colored by year
- `plot_runs_month()` — lollipop chart with pace color scale
- `plot_monthstatus()` — year-comparison bar chart for current month
- `plot_monthlast()` — year-comparison bar chart for last month
- `plot_yearstatus()` — year-to-date bar chart
- `plot_yearstop()` — full-year totals bar chart
- `plot_datesum()` — auto-aggregated bars (daily/weekly/monthly by span)
- Shared `.plot_year_bars()` helper for consistent styling
- `--total-pace --plot` wires to existing `fetch.plot.mean.pace()`

### Python CLI updates (`python/traning_cli/main.py`)
- Shared `report_options` decorator adds `--plot`/`--after`/`--before`/`--span`
  to all report commands
- `_r_report()` helper eliminates per-command boilerplate
- Plot commands (`ef`, `acwr`, `monotony`) also accept date range flags

### Tests
- `tests/testthat/test-daterange.R` — 15 test cases for parsing, range building,
  and filtering

---

## 2026-04-05 — Phase 4b: Unified CLI

- Single `traning` command replacing `Rscript inst/cli.R` and `python garmin_fetch.py`
- Python Click CLI dispatcher (`python/traning_cli/main.py`)
  - `traning fetch` — Garmin Connect fetch (pure Python, calls garmin modules directly)
  - `traning import` — TCX → RData cache (delegates to R)
  - `traning update` — fetch + import in one step
  - `traning report {month,year,pace,top,month-top,month-this,month-last}` — reports
  - `traning ef`, `traning acwr`, `traning monotony` — plot commands
  - `traning datesum RANGE` — date range summary
  - `traning shiny` — launch tRanat Shiny app
- Garmin modules restructured: `python/garmin_*.py` → `python/traning_cli/garmin/`
  - Proper Python package with relative imports
  - Path resolution updated for new directory depth
- `pyproject.toml` with `console_scripts` entry point (`pip install -e .`)
- `setup_venv.sh` updated to install CLI automatically
- Same pattern as bifrost CLI

## 2026-04-04 — Phase 4: Knowledge base & advanced metrics

### Knowledge base
- Literature search across 6 topics: training load (TRIMP), cardiac drift,
  HR zone distribution, pace-HR efficiency, volume periodization, wearable data
- 50 papers ingested in Vyasa, checked out as symlinks in `sources/`
- 6 analysis primers in `research/_analys/` with formulas, thresholds, and
  implementation guidance
- Analysis spec with prioritized implementation order in
  `research/_decisions/analysis-spec.md`
- Garmin Connect JSON field catalogue in `research/_decisions/garmin-json-fields.md`
  — discovered `hrTimeInZone_1..5`, `directWorkoutRpe`, `recoveryHeartRate`,
  `vO2MaxValue`, and `averageTemperature` fields

### Advanced metrics (`R/advanced_metrics.R`)
- `compute_efficiency_factor()` — pace:HR ratio per run + 28-day rolling mean
- `compute_acwr()` — acute:chronic workload ratio (coupled + uncoupled)
- `compute_monotony_strain()` — Foster's training monotony and strain indices
- All three use summaries data only (no per-second data needed)

### Visualizations (`R/plot.R`)
- `fetch.plot.ef()` — EF scatter + loess + rolling mean trend
- `fetch.plot.acwr()` — dual-panel ACWR zones + weekly km bars
- `fetch.plot.monotony()` — dual-panel monotony + strain
- CLI flags: `--ef`, `--acwr`, `--monotony`

### Import fixes (`R/import.R`)
- Fix trackeR 1.6.1 unit converter bug (`.onLoad()` copies all converters)
- Match files by basename to handle relative vs absolute path mismatch
- Improved error handling with actual error messages in Swedish
- Fix `report_mostrecent()` NA total distance (`na.rm = TRUE`)

## 2026-04-04 — Phase 3: Garmin data fetching

- Added Python-based Garmin Connect fetcher (`python/`)
  - `garmin_fetch.py` — CLI with `--limit`, `--all`, `--dry-run`, `--reauth`, `--login-method`
  - `garmin_auth.py` — Auth via pirate-garmin (browser login, DI tokens ~1 year)
  - `garmin_download.py` — Activity download (summary JSON, details JSON, TCX)
  - `garmin_utils.py` — Naming conventions matching existing gconnect/ format
- Authentication: pirate-garmin handles post-Cloudflare Garmin auth (mobile SSO + DI OAuth)
  - `--login-method browser` (default): pirate-garmin browser login
  - `--login-method native`: garminconnect TLS impersonation (fallback)
  - Credentials from `.Renviron` (GARMIN_EMAIL/GARMIN_PASSWORD) or interactive prompt
- `requirements.txt` (garminconnect, pirate-garmin, requests) and `setup_venv.sh`
- Symlinks in `tcx/` created automatically (relative paths, same convention as bulk export)
- Incremental fetching: scans existing files, only downloads new activities
- Auto-commits new activities to data repo after fetch
- Rate limiting with exponential backoff for Garmin API
- Documentation: `docs/user/` (setup + usage), `docs/dev/` (design)
- Added test bootstrap (`tests/testthat.R`) and smoke test for `dec_to_mmss()`

## 2026-04-03 — Phase 2: R package structure

- Restructured project as an R package (`DESCRIPTION`, `NAMESPACE`, `R/`)
- Split `read_my_fit.r` (747 lines) into 5 domain modules:
  - `R/utils.R` — `dec_to_mmss()`
  - `R/metrics.R` — `add_my_columns()`, `fix_zero_moving()`
  - `R/import.R` — data I/O functions (`my_dbs_load`, `get_new_workouts`, etc.)
  - `R/report.R` — all 8 `report_*` functions
  - `R/plot.R` — all 4 plot/data functions
- Created thin CLI wrapper at `inst/cli.R` (replaces `r/read_my_fit.r`)
- Fixed global variable leaks: `get_new_workouts(verbose=)`, `report_mostrecent(n_imported=)`
- Moved `r/` → `scripts/` (standalone scripts) and `r/tRanat/` → `app/tRanat/`
- Removed personal training graphs (PNG) from git tracking
- Consolidated `.Renviron` to project root
- All functions namespace-qualified (`dplyr::filter`, `ggplot2::ggplot`, etc.)

## 2026-04-03 — Phase 1: Externalize data

- Training data now lives in a separate repo (`~/Documents/traning-data/`)
- Data paths configured via `TRANING_DATA` env var in `.Renviron`
  - Updated `r/read_my_fit.r`, `r/gor_sa_har.r`, `r_aw/aw_heartrate.r`
  - Added `.Renviron.example` templates in `r/` and `r_aw/`
- Created public GitHub repo: https://github.com/krissen/traning

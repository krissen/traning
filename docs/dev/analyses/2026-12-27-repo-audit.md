# Genomgång av tRäning, master 14c34d0 (ORDER #1)

26 fynd: 13 på nivå 1 (fel siffror eller tyst förlorad data), 9 på nivå 2 (drift och säkerhet), 4 på nivå 3 (städning). Fynd 1–5 är mätta mot den riktiga cachen på kedar (senast importerad 2026-09-06). Cachen på kailash är inte kontrollerad, och det är den som notiserna, Vayu och dashboarden där läser. Första steget bör därför vara att köra samma mätning på kailash.

Föreslagen ordning: 1, 2, 4, 3, 5 (siffrorna), sedan 6–8 (de kan förstöra siffrorna igen). Kör inte `traning import garmin --repair` innan fynd 1 och 6 är rättade.

## Nivå 1: fel siffror eller tyst förlorad data

### 1. Sekunddatan sitter på fel pass

Var: `R/import.R:86-109` (`.align_myruns`), konsumenter `R/hr_zones.R:520` och `R/advanced_metrics.R:1225`.

Vad: `myruns` är kopplad till `summaries` enbart genom position. På kedar ligger 57 av 4 492 inspelningar på rätt rad (första tidsstämpeln inom 120 s från passets start). 4 490 av dem har en rätt rad någon annanstans i tabellen, oftast 266–267 rader bort. Felet fanns redan i säkerhetskopian från juli (0 rätt av 4 488).

Varför det inte upptäcks: `.align_myruns` rättar bara längden, genom att fylla på i slutet. Därefter är längderna lika och ingen varning kommer. Changelogen (`docs/changelog.md`, runt rad 306) säger att en cache som hunnit glida "rättas vid nästa inläsning". Det stämmer inte.

Följd: pulszoner och decoupling räknas på ett annat pass än det som visas. Räknat i minnet med rätt koppling: decoupling får 504 pass i stället för 208, och från 2020 och framåt 288 i stället för 6. Zonerna får 3 809 pass med sekunddata i stället för 2 322, och åren 2020–2023 och 2025 har i dag inga alls. Andelen zon 1 för 2014 är 43 procent nu och 19 procent med rätt koppling.

Minsta rättning: para om en gång efter tidsstämpel (4 483 av 4 492 gick att para i mätningen), bygg om `decoupling.RData` och `zone_distribution.RData`, och låt `my_dbs_save` kontrollera att inspelningens starttid stämmer med raden. Storlek M. Beslut: ja, historiska zoner och decoupling ändras.

### 2. Vilopulsens baslinje är fast på 50 sedan oktober 2024

Var: `R/physiology.R:181-222` (`get_hr_rest`), anropas från `R/readiness.R:233`, `R/advanced_metrics.R:727` och `R/plot_multisport.R:133`.

Vad: funktionen läser `resting_hr.RData`, som slutar 2024-10-05. För alla senare datum returneras reservvärdet 50. Enligt grep anropar ingen produktionskod `import_resting_hr()` eller `save_resting_hr()`. Aktuell vilopuls finns i `health_daily`, men används inte som baslinje.

Följd, mätt på 365 dagar till och med 2026-09-05: den verkliga baslinjen är i snitt 55,1. Vilopulspoängen blir 37 i stället för 72. Vilopulsflaggan är tänd 65 dagar i stället för 3. Av 183 dagar med fullständiga data byter 48 färgstatus om bara detta rättas, och dagsformen stiger i snitt 6,7 poäng. TRIMP för löpning blir drygt 5 procent för hög (jämfört med vilopuls 56).

Minsta rättning: låt `get_hr_rest` få sin serie ur `health_daily`, och varna när reservvärdet används. Storlek S–M, eftersom `health_daily` måste skickas med i tre anrop. Beslut: ja, dagsform och belastning ändras bakåt i tiden.

### 3. HRV-värdet är dygnets första mätning, inte ett dygnsvärde

Var: `R/health_export.R:803-807` och `:1036-1053`.

Vad: för mått som inte summeras skjuts aggregeringen upp till "the global pipeline", men där finns bara `distinct(date, metric)`. Första mätningen blir dygnets värde. `.aggregate_daily` (`:713`) anropas bara för summamått och för det gamla filformatet. Prov: mätningarna 100, 20 och 30 ger dygnsvärdet 100.

Följd, mätt på de 120 senaste dygnen: HRV är första mätningen alla 120 dygn, med 31 procent medianavvikelse från dygnsmedel. Över 394 dygn är korrelationen mellan lagrat värde och dygnsmedel 0,47, och flaggan för låg HRV slår olika 58 dygn (förenklad z-beräkning). Andningsfrekvens avviker 5,6 procent i median. Vilopuls avviker från dygnets lägsta värde 9 av 119 dygn.

Minsta rättning: aggregera nya data per källa med `.aggregate_daily` före sammanslagningen och kör om `--import-health --force`. Storlek S. Beslut: ja. HRV kan definieras som dygnsmedel eller nattmedel, och valet bör göras efter en jämförelse.

### 4. Gamla summor vinner över nya när källnamnet är okänt

Var: `R/health_export.R:1036-1053`, prioritetslistan `:357`.

Vad: sammanslagningen sorterar på källans rang före färskhet. En ny dygnssumma med okänd källa får rang 99 och förlorar mot det gamla värdet, även när filen är den kanoniska för dygnet.

Mätt: 15 dygn i april 2026 har fel stegantal i cachen. Exempel: 2026-04-12 har 0 i cachen och 24 707 i filen. En ny import av samma fil ger fortfarande 0. Aktiv energi har samma fel ett dygn, sträcka två och basal energi ett. Steg och sträcka ingår i bakgrundsbelastningen.

Minsta rättning: ta bort befintliga rader för de (datum, mått) som den kanoniska filen just levererat, före rangordningen. Storlek S. Beslut: nej.

### 5. Zoncachen tappar pass för gott

Var: `inst/mcp_bridge_shared.R:134`, `R/hr_zones.R:451-453`, `:520-525` och `:598`.

Vad, del ett: `fetch.plot.hr_zones` har beroendena `sgz` utan `m`, så `get_zones(plot=True)` i Vayu räknar zoner utan att ha laddat sekunddatan. Varje nytt pass hamnar då i `skipped_dates`, och cachen sparas. Senare anrop med sekunddata hoppar över passet. Återskapat: 2 pass, därefter 1 i resultatet.

Vad, del två: cachen nycklas på datum, inte på pass. Ett andra löppass samma dag, importerat efter att cachen byggts, kommer aldrig med. Återskapat: 2 pass i stället för 3. Decoupling har samma datumnyckel (`R/advanced_metrics.R:1637-1640` och `:1672`), där `distinct(sessionStart)` också slår ihop två pass samma dag.

Dessutom ignorerar `load_zone_distribution` argumentet `hr_max`, och varken HRmax eller `BIRTH_YEAR` ingår i cachens nyckel.

Minsta rättning: lägg till `m` i registret, nyckla på hela starttiden och spara aldrig när `myruns` saknas. Storlek S. Beslut: nej.

### 6. `--repair` förskjuter alla senare pass när en fil inte går att läsa

Var: `R/import.R:774-786`, sparas i `inst/cli.R:633-636`.

Vad: `myruns[[i]] <- tryCatch(..., error = function(e) NULL)` tar bort elementet i stället för att sätta det till NULL. Återskapat: fyra platser där nummer två inte går att läsa ger listan A, C, D. Alla senare pass flyttas ett steg, `.align_myruns` fyller på i slutet och felet sparas tyst. Det är en möjlig orsak till fynd 1, men det är inte belagt. Samma R-fälla har rättats tidigare i `get_new_workouts` enligt changelogen.

Minsta rättning: `myruns[i] <- list(värde)`, plus ett test med en trasig fil. Storlek S. Beslut: nej.

### 7. Hälsofiler försvinner ur kön om importen misslyckas

Var: `python/traning_cli/server/app.py:282-293`.

Vad: kön töms och den tomma kön sparas till disk innan importen körs. Om R faller, tidsgränsen på 180 s nås eller mottagaren startas om under importen, försöks filerna inte igen. Ingen systemd-enhet kör `--import-health` (grep). Dygnet kommer in först när samma fil skrivs om eller någon importerar för hand. Passkön gör rätt och behåller filerna.

Minsta rättning: lägg tillbaka filerna vid fel och spara kön först efter lyckad import. Storlek S. Beslut: nej.

### 8. Två processer kan skriva passcachen samtidigt

Var: `python/traning_cli/server/app.py:120`, `scripts/garmin_fetch_import.sh:26`, `R/import.R:155-156` och `inst/cli.R:371-409`.

Vad: `_import_lock` är ett trådlås i mottagaren. Garmin-timern kör `cli.R --import` i en egen process var femtonde minut och omfattas inte. `my_dbs_save` skriver dessutom två filer efter varandra. Överlappar två importer vinner den sista, och de två filerna kan komma från olika körningar. Även en vanlig rapport kan skriva cachen, via den automatiska uppgraderingen i `cli.R`. Kapplöpningen är läst ur koden, inte observerad.

Minsta rättning: `flock` runt alla anrop av `cli.R` som skriver. Kontrollen i fynd 1 fångar det som ändå slinker igenom. Storlek M. Beslut: nej.

### 9. `traning sync all` importerar inte det som hämtas med git

Var: `python/traning_cli/main.py:578-580`, `:690` och `:715`, samt `_maybe_pull` på `:40-57`.

Vad: importen körs bara om den egna datorn själv hämtade något nytt. På kedar kommer data normalt via `git pull`, och då hoppas importen över. CLAUDE.md rad 104 beskriver kommandot som "pull + import everything". En misslyckad `git pull` ger bara en loggvarning.

Minsta rättning: kör alltid den inkrementella importen, och skriv ut misslyckad pull. Storlek S. Beslut: nej.

### 10. En avbruten skrivning förstör ett dygn och blockerar senare leveranser

Var: `python/traning_cli/server/storage.py:276` och `:224-225`; samma mönster för pass i `save_workout_push`, runt `:727`.

Vad: filen skrivs på plats. Att skrivningen inte är atomisk står redan i roadmappen. Det som inte står där är följden: en halv fil får `json.load` att kasta fel vid varje senare leverans för dygnet. Svaret blir 500, och de mått som ligger efter i samma leverans sparas inte.

Minsta rättning: temporär fil plus `os.replace`, och felhantering per mått. Storlek S. Beslut: nej.

### 11. Ett halvhämtat Garmin-pass räknas som hämtat för alltid

Var: `python/traning_cli/garmin/download.py:311-314`, tidsgräns i `server/app.py:828`.

Vad: sammanfattningen skrivs först, och det är den som avgör om passet redan finns. Avbryts processen före TCX-filen (tidsgräns 120 s vid manuell trigger, eller omstart) hämtas passet aldrig igen.

Minsta rättning: skriv sammanfattningen sist. Storlek S. Beslut: nej.

### 12. En enda konstig fil kan stoppa eller tystna i importen

Var: `R/import.R:558-599` och `R/health_export_workouts.R:1150-1153`.

Vad: `summary(parsed)` och `add_my_columns()` ligger utanför `tryCatch`. En TCX-fil som går att läsa men inte att summera avbryter hela importen, och nästa körning stannar på samma fil. För Apple Watch-pass är det tvärtom: en oläsbar fil räknas som ogiltig, men antalet skrivs bara ut när importen också gjort något annat (`inst/cli.R:449-465`).

Minsta rättning: flytta in summeringen i `tryCatch`, och skriv alltid ut antalet oläsbara filer. Storlek S. Beslut: nej.

### 13. Flera pass samma dag slås ihop i kvällssummeringen (känt, issue #78)

Var: `.day_sport_units()` i `R/day_summary.R`. Issuen är öppen. Två skilda pass i samma sport blir en enhet. Storlek M. Beslut: ja, var gränsen mellan ett och två pass ska gå. Bör samordnas med spåret om notiserna.

## Nivå 2: drift och säkerhet

### 14. Garmin-timern larmar fel och rapporterar aldrig fel till systemd

Var: `scripts/garmin_fetch_import.sh:14-26`, samma stränglogik i `server/app.py:837-841`.

Vad: hämtningen avslutas med `|| true`, och bara texten "fetched 0" stoppar skriptet. Vid ett inloggningsfel saknas den texten. Skriptet importerar då ändå och skickar felraden plus en gammal passanalys som notis var femtonde minut mellan 06 och 23. Avslutningskoden är alltid 0. Även ett importfel sväljs.

Minsta rättning: avsluta med felkod vid misslyckad hämtning eller import, och låt fynd 15 larma. Storlek S. Beslut: nej.

### 15. Tre bakgrundsjobb kan falla utan larm

Var: `server/deploy/traning-garmin.service`, `traning-daysummary.service` och `traning-push.service`.

Vad: `OnFailure` finns bara i doctor- och workout-gaps-enheterna (grep). `traning-push.service:9` skriver "Nothing to push" även när upstream saknas eller `git rev-list` faller. En kvällssummering som inte går att skicka ger felkod 0 och försöks inte igen (`main.py:1022-1027`).

Minsta rättning: lägg till `OnFailure` i de tre, och låt felen ge felkod. Storlek S. Beslut: nej.

### 16. Morgonnotisen markeras som skickad även när den inte gick fram

Var: `server/app.py:220-232`.

Vad: `mark_morning_sent` anropas utan att `sent` kontrolleras. Är Home Assistant nere just då uteblir morgonnotisen den dagen. Kvällssummeringen gör rätt. Minsta rättning: villkora med `if sent`. Storlek S. Beslut: nej.

### 17. Kapplöpning om `.notify_state.json`

Var: `server/app.py:135` och `:235`.

Vad: mottagaren läser tillståndet, kör en import på upp till 180 s och skriver sedan tillbaka hela filen. Skickas kvällssummeringen under tiden, av en annan process, skrivs dess flagga över. Följden är en dubblerad notis. Läst ur koden, inte observerat. Minsta rättning: läs om filen under lås strax före skrivning. Storlek S. Beslut: nej.

### 18. Måttnamn används som sökväg utan kontroll

Var: `server/storage.py:207`.

Vad: `metric_name` ur anropet sätts direkt i sökvägen. Ett namn som `../../x`, eller en absolut sökväg, skriver utanför datakatalogen. Det kräver giltig API-nyckel, och mottagaren nås bara via Tailscale, så risken är låg.

Två mindre saker i samma område: nyckeln jämförs med `!=` i stället för `hmac.compare_digest` (`server/auth.py:22`), och `deploy.sh:116-119` lägger hemligheterna i `/tmp/traning-env` innan rättigheterna stramas åt.

Minsta rättning: godta bara `^[a-z0-9_]+$`, byt jämförelsen och ladda upp till en fil med läge 600. Storlek S. Beslut: nej.

### 19. HRmax kan skilja mellan Vayu och övriga ytor

Var: `server/deploy/traning-vayu.service:10` och `R/physiology.R:241-302`.

Vad: `BIRTH_YEAR` sätts bara i Vayu-enheten. Den finns varken i `traning-env.example`, i `traning-env.local` eller i den `.Renviron` som `deploy.sh:123-129` skriver. Utan den använder `get_hr_max_at` en linjär anpassning i stället för Tanaka. Zoner och belastning kan då skilja mellan Vayu, dashboarden och notiserna. Hur stor skillnaden är på kailash är inte mätt. `get_hr_max` och `get_hr_max_at` prövar dessutom källorna i olika ordning.

Minsta rättning: flytta variabeln till den gemensamma miljöfilen. Storlek S. Beslut: nej.

### 20. Fel som loggas som "inget nytt"

Var: `server/storage.py:762-765`, `server/app.py:828` och `garmin/download.py:236`.

Vad: en misslyckad git-commit loggas som "No new health data to commit". Tidsgränsen i den manuella Garmin-triggern fångas inte och ger ingen notis. När Garmin svarar 429 tills försöken är slut returneras en tom lista, som ser ut som att inga nya pass finns.

Minsta rättning: skilj fel från tomt resultat i de tre fallen. Storlek S. Beslut: nej.

### 21. Testsviten skriver i den riktiga cachen (känt, roadmappen)

Var: `tests/testthat/test-mcp-bridge.R:45-208`, som kör mot den `TRANING_DATA` som är satt.

Vad: `decoupling.RData` och `zone_distribution.RData` på kedar är från 2026-10-30, medan passcachen är från 2026-09-06. Tillsammans med fynd 5 kan en testkörning alltså märka riktiga pass som överhoppade. Roadmappen kallar filerna regenererbara, men det kräver `--force`.

Minsta rättning: låt testerna köra mot en temporär kopia. Storlek S–M. Beslut: nej.

### 22. Ytorna kan köra olika versioner av R-koden

Var: `inst/mcp_bridge_shared.R:43-69` mot `inst/cli.R:11`, `inst/notify_helper.R:18` och `app/tRanat/global.R:12`.

Vad: Vayu läser det installerade paketet. CLI, notiser och dashboard läser källkoden. Efter `git pull` utan ominstallation svarar Vayu med gammal kod. `deploy.sh code` installerar om, så felet uppstår bara när någon uppdaterar för hand. Minsta rättning: låt doctor jämföra den installerade versionen med källkoden. Storlek S. Beslut: nej.

## Nivå 3: städning

### 23. Exporterade funktioner utan anropare

Utan anrop i R, inst, app, scripts eller python (grep, tester och kommentarer borträknade): `classify_alt_session`, `fetch.plot.monthly.dist`, `fetch.plot.polarization`, `fetch.plot.readiness`, `fetch.plot.sum.dist`, `fetch.plot.zone_comparison`, `health_insight_delta`, `pivot_health_wide`, `scale_colour_traning`, `scale_fill_traning` och `session_prose_with_context`. `import_resting_hr` och `save_resting_hr` hör till fynd 2. Funktionerna kan vara tänkta för interaktiv användning. `health_insight_update` finns i R-bryggans register men inte i Pythons lista. Storlek S. Beslut: ja, vilka som ska vara kvar.

### 24. CLAUDE.md stämmer inte med koden

Rad 47 säger 15 MCP-verktyg, men 27 är registrerade i `mcp/server.py`. Filträdet saknar bland annat `alcohol.R`, `day_summary.R`, `dedup.R`, `devices.R`, `doctor.R`, `freshness.R`, `readiness.R` och `session_prose.R`, och på Python-sidan `devices/`, `settings.py`, `r_import.py` och `git_utils.py`. `git_utils.py:5` hänvisar fortfarande till Strava-webhooken. Minsta rättning: korta trädet till kataloger, så att det inte åldras. Storlek S. Beslut: nej.

### 25. Roadmap och changelog har inaktuella punkter

Bevakningspunkten med datum 2026-08-12 är passerad. Alkoholens "Driftsteg efter merge" ser utförda ut på kedar, där `alcohol_nights.RData` finns, men kailash är inte kontrollerad. Punkten om HTTP/MCP-läge är åtminstone delvis levererad genom `health/hae_mcp.py` och `traning fetch missing-workouts`. Changelogens påstående i fynd 1 behöver rättas. Storlek S. Beslut: nej.

### 26. Komplexitetsgränsen (känt, issue #88)

Gränsen är 50 i `.lintr` sedan 20a565e, och nästa steg är 25. Issuen är öppen. Storlek L. Beslut: ja, om det sista steget är värt arbetet. Fynden ovan ger mer.

## Metod och begränsningar

Fynd 3–6 är återskapade med små prov i en temporär katalog. Fynd 1–4 är mätta mot cachen på kedar. Övriga är lästa ur koden och kontrollerade med grep. Mätskripten ligger i `/private/tmp/claude-502/s/280009960364/scratchpad/audit/` (`pair.R`, `pair2.R`, `impact.R`, `chk.R`, `chk2.R`, `chk4.R`, `steps.R`, `zone.R`).

Inte granskat: kailash (varken cache, loggar eller miljöfil), plotfunktionerna rad för rad, `R/doctor.R`, `R/alcohol.R`, `python/traning_cli/devices/` och de flesta av dashboardens sidor. Testsviten är inte körd. Notisernas motsägande text och appens hastighet är utelämnade enligt ordern.

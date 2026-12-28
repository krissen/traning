# Filter-konsistens i tRanat-dashboarden

## Regeln

Det globala datumspannet i navbar (`mod_date_preset` →
`app.R:138`-reactivet `dates()`) är **sanningskällan** för vilket
tidsfönster en dashboard-komponent ska visa. Default är att varje
komponent honorerar `dates()$from` och `dates()$to`. Pages extraherar
gränserna som reactives:

```r
dr_from <- shiny::reactive(dates()$from)
dr_to   <- shiny::reactive(dates()$to)
```

…och skickar in dem i plot-/report-funktioner (`from = dr_from(),
to = dr_to()`). NULL/NULL ("Allt") motsvarar ingen filtrering.

### Båda ändarna ingår

`from` och `to` är kalenderdagar och båda ingår i perioden, på alla ytor: rapporter, grafer, dashboarden, kommandoraden och Vayu. En period "till i dag" innehåller dagens pass (beslutat 2026-12-28).

För sessionStart (POSIXct) gäller dagen i sessionens egen tidszon, inte UTC.

Ett förval på n dagar i dashboarden börjar därför n-1 dagar före i dag: "7 dagar" är sju kalenderdagar. Relativa uttryck i CLI och Vayu (`-7d`, `-3w`) betyder fortfarande n dagar före referensdagen.

### Implementation

All tillämpning av ett slutdatum går genom `.in_period()` i `R/daterange.R`:

- **`filter_by_daterange(data, list(from =, to =), date_col = "sessionStart")`** (exporterad) för datum- och tidskolumner.
- **`.filter_or_tail(data, n, from, to, date_col)`** (intern), samma urval med fallback till de sista `n` raderna, nyast först.
- I dashboardens JS är motsvarigheten `inRange()` i `app/dashboard/training.js`.

`build_date_range()` och MCP-bryggan tolkar ett slutår eller en slutmånad (`--before 2025`, `before="2026-03"`) som periodens sista dag, och `--span` räknar in startdagen (`--after 2023-01 --span 3m` slutar 2023-03-31). Ingen anropare lägger till eller drar ifrån en dag.

Testet `tests/testthat/test-period-end.R` kör varje yta med ett pass på periodens sista dag.

## Tillåtna avvikelser

Varje avvikelse kräver (1) inline-doc-kommentar direkt i koden som
förklarar varför, och (2) en rad i listan nedan.

### 1. Snapshot-vyer (Översikt → värde-boxar)

`app/tRanat/modules/mod_overview.R:87-148` (`vb_readiness`,
`vb_weekly_km`, `vb_ctl`, `vb_tsb`, `vb_acwr`) plockar
`slice_max(date, n = 1)` ur respektive `compute_*()`-output och
visar dagens snapshot oberoende av navbar.

**Varför:** dessa fem boxar är "nu-läge"-indikatorer (form, fitness,
beredskap, ACWR). Att låta dem följa ett historiskt datumspann skulle
ge förvirrande resultat — en användare som filtrerar 2 år bakåt vill
ändå se sin aktuella fitness.

### 2. Multi-år-jämförelser (`page_progress.R`)

`page_progress.R:58-64` förbigår `dates`-argumentet med avsikt.

**Varför:** "Utveckling"-sidan visar historiska jämförelser
(t.ex. "April över åren") som är meningsfulla först över hela
datasetet. Sidans egna "Datumperiod"-kort har lokal `dateRangeInput`
för ad-hoc-lookups.

### 3. Karakterisering över alla år (`page_runprofile.R`)

`page_runprofile.R:43-47` förbigår `dates`-argumentet med avsikt.

**Varför:** "Löpprofil"-sidans plotter visar årsvis karakterisering,
säsongsmönster över alla år och epok-jämförelse. Att tvinga in dem
i ett 12-månadersspann skulle kollapsa dem till ett enda år och
tappa hela poängen.

### 4. Plotter med internt warmup-krav

Plotter som behöver mer data än användarens spann för att räkna ut
stabila värden (typiskt PMC/CTL som behöver ~90d uppvärmning) ska
internt ladda extra historik men respektera `from`/`to` på x-axeln.
Det räknas inte som en avvikelse — användarens spann återspeglas
fortfarande visuellt.

## Hur man flaggar en ny avvikelse

1. Lägg en doc-kommentar precis ovanför koden som motiverar avvikelsen.
   Använd samma stil som `page_progress.R:58-64`.
2. Lägg till en post i listan ovan med fil:rad-referens och en mening
   om varför.

Avvikelser utan både kommentar och listpost ska behandlas som buggar.

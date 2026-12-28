# Filter-konsistens i dashboarden och rapporterna

## Regeln

Periodvalet i dashboarden (`dateRange()` i `app/dashboard/app.js`) ger `{from, to}`; null är en öppen ände.

### Båda ändarna ingår

`from` och `to` är kalenderdagar och båda ingår i perioden, på alla ytor: rapporter, grafer, dashboarden, kommandoraden och Vayu. En period "till i dag" innehåller dagens pass (beslutat 2026-12-28).

För sessionStart (POSIXct) gäller dagen i sessionens egen tidszon, inte UTC.

Ett förval på n dagar i dashboarden börjar därför n-1 dagar före i dag: "7 dagar" är sju kalenderdagar. Relativa uttryck i CLI och Vayu (`-7d`, `-3w`) betyder fortfarande n dagar före referensdagen.

### Implementation

All tillämpning av ett slutdatum går genom `.in_period()` i `R/daterange.R`:

- **`filter_by_daterange(data, list(from =, to =), date_col = "sessionStart")`** (exporterad) för datum- och tidskolumner.
- **`.filter_or_tail(data, n, from, to, date_col)`** (intern), samma urval med fallback till de sista `n` raderna, nyast först.
- **`.filter_running_range()`** i `R/load_data.R`, för passurval i paritetsreferensen.
- I dashboardens JS är motsvarigheten `inRange()` i `app/dashboard/training.js`.

`build_date_range()` och MCP-bryggan tolkar ett slutår eller en slutmånad (`--before 2025`, `before="2026-03"`) som periodens sista dag, och `--span` räknar in startdagen (`--after 2023-01 --span 3m` slutar 2023-03-31). Ingen anropare lägger till eller drar ifrån en dag.

Testet `tests/testthat/test-period-end.R` kör varje yta med ett pass på periodens sista dag.

## Avvikelser

1. Nyckeltalskorten på Översikt visar det senaste värdet oavsett period.
2. Utveckling och Löpprofil jämför hela historiken och har inget periodval. Kortet Datumperiod på Utveckling har ett eget.

En ny avvikelse får en kommentar i koden som säger varför och en rad i listan ovan.

# Filter-konsistens i dashboarden och rapporterna

## Regeln

Periodvalet i dashboarden (`dateRange()` i `app/dashboard/app.js`) ger `{from, to}`; null är en öppen ände. `from` är alltid inklusiv. Tolkningen av `to` beror på vad raden är:

| Rad | Övre gräns | Används av |
|-----|------------|------------|
| Ett dagligt eller månatligt aggregat (`Date`) | `<= to` | Översikt, Träning (PMC, ACWR, monotoni), Hälsa |
| Ett pass (`sessionStart`) | `< to` | Träning (tempoförändring per vecka), Utveckling (Datumperiod), Prestation, Sport-mix |

Ett dagsaggregat är en avslutad rad per kalenderdag, och kurvans sista punkt ska vara samma värde som nyckeltalskortet visar. Ett pågående dygns pass är ofta inte färdigt, så passfiltren stannar före periodens sista dag. För pass på Prestation och Sport-mix är det en öppen fråga till produktägaren.

I R gäller samma princip:

- `filter_by_daterange(summaries, date_range, date_col = "sessionStart", closed_upper = FALSE)` i `R/daterange.R`. `closed_upper = TRUE` för dagsaggregat (ACWR, MS, PMC, readiness, pulszoner, PI).
- `.filter_or_tail()` i samma fil, för `report_*()`: samma gränser, annars de `n` senaste raderna, nyast först.
- `.filter_running_range()` i `R/load_data.R`: halvöppet på `sessionStart`.

## Avvikelser

1. Nyckeltalskorten på Översikt visar det senaste värdet oavsett period.
2. Utveckling och Löpprofil jämför hela historiken och har inget periodval. Kortet Datumperiod på Utveckling har ett eget.

En ny avvikelse får en kommentar i koden som säger varför och en rad i listan ovan.

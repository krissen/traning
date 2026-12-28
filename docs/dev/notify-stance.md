# Hållningen i tillståndsraden

Dagsnotisen (21:30) och passnotisen har en tillståndsrad. Den renderas i `.day_state_line()` (R/day_summary.R) ur en enda hållning, `.day_stance()` (R/session_prose.R), så att två meningar inte kan ge motsatta råd. Morgonpushen har ingen hållning; den redovisar dagsform och komponenter utan råd ur domen (se nedan). Tunt underlag ger ingen dom på någon yta (se "Tunt underlag").

Indata: dagsform (Grön, Gul, Röd eller okänd), TSB och dagstyp (bekräftad vilodag eller annan dag, se "Dagar utan pass"). Vid minimalt underlag är dagsformen okänd. Reglerna prövas uppifrån.

| Villkor | Hållning |
|---|---|
| Röd, eller TSB under -20 | lugnt |
| Gul | håll |
| okänd dagsform | okänt |
| Grön, vilodag och TSB över 10 | gasa |
| Grön i övrigt | håll |

Endast hållningen gasa uppmanar till kvalitet eller tävling. Gul lägger till "avvakta med hårda pass" (utom när djup belastning redan ger rådet). Röd ger "Vila eller lugnt imorgon" utan TSB-mening. CTL-trenden visas inte som tal. Mot för sju dagar sedan skiljer den "Produktiv bygg-fas" från "Bär trötthet utan att forma" (TSB -20 till -5). Mot för 28 dagar sedan avgör den gasa-meningen: "Utvilad — bra läge för kvalitet eller tävling" när CTL fallit högst 2 poäng, annars "Utvilad, men träningsbelastningen har minskat de senaste veckorna". Saknade komponenter namnges på svenska; kvalitetsgraden skrivs aldrig ut.

TSB-banden följer `research/_analys/tsb-narrative__implications.md`. Trösklarna (TSB -20, -5 och 10, CTL-fallet 2 poäng, ACWR 80, 130 och 150 %) är praktiker- eller projektkonvention utan vetenskapligt belägg; ACWR-gränserna kommer från lagidrott och är inte validerade som skadeprediktor.

## Tunt underlag

Med bara en komponent (kvalitet "minimal", oftast träningsbalansen innan telefonen har synkat) finns ingen färg, ingen poäng och inget råd som bygger på dem. Ytorna säger i stället "Dagsformen kan inte bedömas än — HRV/sömn/vilopuls saknas." med de komponenter som saknas. Komponentraderna och belastningsmeningen står kvar, eftersom de redovisar fakta och inte domen. Kvaliteten "partial" behåller färg, poäng och parentesen med det som saknas.

Regeln finns på ett ställe var för tal och ord. `compute_readiness()` lämnar poäng och status tomma, så att ingen läsare av tabellen kan visa dem. `.readiness_quality_note()` formulerar meningen.

| Yta | Vid minimalt underlag |
|---|---|
| Morgonnotis, `get_form`, kvällssummering, dagsformskortet | Meningen ovan, utan färg |
| Översiktens KPI-kort för beredskap | "—" utan färg, inte gårdagens poäng |
| Beredskapspanelen, `report_readiness`, `get_readiness` | Dagen saknar poäng och status |
| Passnotisen | Säger ingenting om dagsformen; den handlar om passet |

Testas i `tests/testthat/test-readiness-surfaces.R`, som räknar från hälsodata till varje yta för full, partial och minimal.

## Dagar utan pass

Kvällssummeringen säger "Vilodag." bara när en workouts-leverans från telefonen har kommit in kl. 18:00 eller senare samma dag (`.EVENING_DELIVERY_HOUR`, R/day_summary.R). Annars säger den "Inga pass har kommit in ännu." och hållningen räknar inte dagen som vilodag, så att texten aldrig uppmanar till kvalitet eller tävling. Leveransen läses ur `data_freshness()`: mottagarens `last_workouts_import_ok` eller senaste skrivningen i inkorgen. En Garmin-import räknas inte som belägg, eftersom ett Garmin-pass från i dag hade gjort att dagen inte var tom. De äldre reglerna för kö, stoppad import och ovanligt hög aktiv energi prövas först och ger sin egen text.

Gränsen är vald efter mätning av de 90 kvällarna 2026-09-28 till 2026-12-26. Summeringen sade "Vilodag." 20 gånger, och alla 20 dagarna hade pass. Ingen gräns före kl. 18 fångar alla.

| Gräns | "Vilodag." kvar (alla fel) | "Inga pass har kommit in ännu." | Pass |
|---|---|---|---|
| Ingen (som förut) | 20 | 0 | 70 |
| Någon leverans samma dag | 11 | 9 | 70 |
| 12:00 | 2 | 18 | 70 |
| 15:00 till 17:00 | 1 | 19 | 70 |
| 18:00 och senare | 0 | 20 | 70 |

Perioden har ingen äkta vilodag, så mätningen visar inte hur ofta en sådan får den försiktiga texten. En push utan pass syns varken i underlaget eller i `last_workouts_import_ok`. Bara 14 av de 90 kvällarna hade en leverans mellan 18:00 och 21:30, så "Vilodag." blir ovanligt även på en äkta vilodag.

## Rättad summering

Kommer fler av dagens pass in efter summeringen skickas den en gång till, med inledningen "Rättad summering.". Kontrollen (`correct_day_summary()`, python/traning_cli/server/day_summary.py) körs efter varje lyckad passimport, både telefonens samlade import och Garmin-timern, och jämför antalet pass med det som summeringen byggde på. Ändrad distans eller en dubblett som tas bort ger ingen rättning.

Högst en rättning per dag, och aldrig efter midnatt: tillståndet i `$TRANING_DATA/.notify_state.json` (`day_summary_sessions`, `day_summary_corrected`) nollas vid datumbyte. Pass som kommer nästa morgon ger alltså ingen rättning. Rättningen loggas som `day_summary_correction`. I mätperioden hade högst 24 av 90 kvällar fått en, varav 7 av de 20 felaktiga vilodagarna.

Mätningen körs om med `Rscript scripts/analysis/notify_stance/evening.R LOGG ANKOMSTER SUMMARIES`; skriptets huvud beskriver indata.

## Morgonpushen

Samma invarianter gäller hela prosan från `health_insight_readiness()` och `health_insight_update()`: ingen uppmaning till kvalitet eller tävling, inga enumvärden, ingen återhämtningsutsaga eller instruktion som motsäger dagens status.

| Rad | Regel |
|---|---|
| Belastningskomponent | Flaggad: gårdagens belastning mot dagssnittet. Annars träningsbalansen (TSB) med talet och i ord: lättare period (över +5), i balans, tyngre period (under -5) |
| Veckan mot fyraveckorssnittet (ACWR) | Endast fakta. Under 80 % tiger raden när gårdagens volym är flaggad |
| Alkohol, "inte sämre än vanligt" | Utelämnas vid Gul eller Röd |

Invarianterna testas i `tests/testthat/test-notify-stance.R`. Loggen kan mätas med `Rscript scripts/analysis/notify_stance/measure.R [notifications.jsonl]`.

# Hållningen i tillståndsraden

Dagsnotisen (21:30) och passnotisen har en tillståndsrad. Den renderas i `.day_state_line()` (R/day_summary.R) ur en enda hållning, `.day_stance()` (R/session_prose.R), så att två meningar inte kan ge motsatta råd. Morgonpushen har ingen hållning; den redovisar dagsform och komponenter utan råd ur domen (se nedan). Tunt underlag ger ingen dom på någon yta (se "Tunt underlag").

Indata: dagsform (Grön, Gul, Röd eller okänd), TSB och dagstyp (vilodag eller dag med pass). Vid minimalt underlag är dagsformen okänd. Reglerna prövas uppifrån.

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

## Morgonpushen

Samma invarianter gäller hela prosan från `health_insight_readiness()` och `health_insight_update()`: ingen uppmaning till kvalitet eller tävling, inga enumvärden, ingen återhämtningsutsaga eller instruktion som motsäger dagens status.

| Rad | Regel |
|---|---|
| Belastningskomponent | Flaggad: gårdagens belastning mot dagssnittet. Annars träningsbalansen (TSB) med talet och i ord: lättare period (över +5), i balans, tyngre period (under -5) |
| Veckan mot fyraveckorssnittet (ACWR) | Endast fakta. Under 80 % tiger raden när gårdagens volym är flaggad |
| Alkohol, "inte sämre än vanligt" | Utelämnas vid Gul eller Röd |

Invarianterna testas i `tests/testthat/test-notify-stance.R`. Loggen kan mätas med `Rscript scripts/analysis/notify_stance/measure.R [notifications.jsonl]`.

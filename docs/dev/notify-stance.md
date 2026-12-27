# Hållningen i tillståndsraden

Dagsnotisen (21:30) och passnotisen har en tillståndsrad. Den renderas i `.day_state_line()` (R/day_summary.R) ur en enda hållning, `.day_stance()` (R/session_prose.R), så att två meningar inte kan ge motsatta råd. Morgonpushen har ingen hållning; den redovisar dagsform och komponenter utan råd ur domen (se nedan).

Indata: dagsform (Grön, Gul, Röd eller okänd), TSB och dagstyp (vilodag eller dag med pass). Vid minimalt underlag räknas dagsformen som okänd. Reglerna prövas uppifrån.

| Villkor | Hållning |
|---|---|
| Röd, eller TSB under -20 | lugnt |
| Gul | håll |
| okänd dagsform | okänt |
| Grön, vilodag och TSB över 10 | gasa |
| Grön i övrigt | håll |

Endast hållningen gasa uppmanar till kvalitet eller tävling. Gul lägger till "avvakta med hårda pass" (utom när djup belastning redan ger rådet). Röd ger "Vila eller lugnt imorgon" utan TSB-mening. CTL-trenden visas inte som tal; den skiljer bara "Produktiv bygg-fas" från "Bär trötthet utan att forma" (TSB -20 till -5). Saknade komponenter namnges på svenska; kvalitetsgraden skrivs aldrig ut.

TSB-banden följer `research/_analys/tsb-narrative__implications.md`. Gränserna är praktikerkonvention (TrainingPeaks) och inte validerade för löpare.

## Morgonpushen

Samma invarianter gäller hela prosan från `health_insight_readiness()` och `health_insight_update()`: ingen uppmaning till kvalitet eller tävling, inga enumvärden, ingen återhämtningsutsaga eller instruktion som motsäger dagens status.

| Rad | Regel |
|---|---|
| Belastningskomponent | Flaggad: gårdagens belastning mot dagssnittet. Annars träningsbalansen (TSB) med talet och i ord: lättare period (över +5), i balans, tyngre period (under -5) |
| Veckan mot fyraveckorssnittet (ACWR) | Endast fakta. Under 80 % tiger raden när gårdagens volym är flaggad |
| HRV-trend | "ta det lugnt idag" endast vid Gul eller Röd |
| Alkohol, "inte sämre än vanligt" | Utelämnas vid Gul eller Röd |

Invarianterna testas i `tests/testthat/test-notify-stance.R`. Loggen kan mätas med `Rscript scripts/analysis/notify_stance/measure.R [notifications.jsonl]`.

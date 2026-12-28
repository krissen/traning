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

Endast hållningen gasa uppmanar till kvalitet eller tävling. Gul lägger till ", så avvakta med hårda pass" (utom när mycket hög belastning redan ger rådet). Röd ger "Vila eller ta det lugnt i morgon." utan TSB-mening. CTL-trenden visas inte som tal. Mot för sju dagar sedan skiljer den "Träningen bygger upp formen." från "Du är trött, men träningsmängden ökar inte." (TSB -20 till -5). Mot för 28 dagar sedan avgör den gasa-meningen: "Utvilad, bra läge för ett kvalitetspass eller en tävling" när CTL fallit högst 2 poäng, annars "Utvilad, men träningsbelastningen har minskat de senaste veckorna". Saknade komponenter namnges på svenska; kvalitetsgraden skrivs aldrig ut.

TSB-banden följer `research/_analys/tsb-narrative__implications.md`. Trösklarna (TSB -20, -5 och 10, CTL-fallet 2 poäng, ACWR 80, 130 och 150 %) är praktiker- eller projektkonvention utan vetenskapligt belägg; ACWR-gränserna kommer från lagidrott och är inte validerade som skadeprediktor.

## Tunt underlag

Med bara en komponent (kvalitet "minimal", oftast träningsbalansen innan telefonen har synkat) finns ingen färg, ingen poäng och inget råd som bygger på dem. Ytorna säger i stället "Dagsformen kan inte bedömas än eftersom HRV/sömn/vilopuls saknas." med de komponenter som saknas. Komponentraderna och belastningsmeningen står kvar, eftersom de redovisar fakta och inte domen. Kvaliteten "partial" behåller färg, poäng och parentesen med det som saknas.

Regeln finns på ett ställe var för tal och ord. `compute_readiness()` lämnar poäng och status tomma, så att ingen läsare av tabellen kan visa dem. `.readiness_quality_note()` formulerar meningen.

| Yta | Vid minimalt underlag |
|---|---|
| Morgonnotis, `get_form`, kvällssummering, dagsformskortet | Meningen ovan, utan färg |
| Översiktens KPI-kort för beredskap | "—" utan färg, inte gårdagens poäng |
| Beredskapspanelen, `report_readiness`, `get_readiness` | Dagen saknar poäng och status |
| Passnotisen | Säger ingenting om dagsformen; den handlar om passet |

Testas i `tests/testthat/test-readiness-surfaces.R`, som räknar från hälsodata till varje yta för full, partial och minimal.

## Drar ner och OK

Texten delar in komponenterna efter samma poäng som vägs in i domen. En komponent drar ner när dess poäng är under 50. Har en Gul eller Röd dag ingen sådan komponent är det den lägsta poängen som drar ner, så att en nedsatt dom alltid har en uppgiven orsak. En sådan finns alltid, eftersom ett vägt medel under 70 kräver minst en poäng under 70. Utan dom gäller bara gränsen 50. En komponent utan poäng ingår inte i domen och nämns inte.

Regeln finns på ett ställe, `.pulls_down()` (R/readiness.R), som sätter kolumnerna `*_flag` i `compute_readiness()`. Morgonnotisen, uppdateringsnotisen, `get_form` (prosan och `details.*.flag`), dagsformskortet och sömnstaplarnas färg läser dem. `.form_lines()` (R/health_export.R) skriver raderna. Kvällssummeringen och passnotisen nämner bara domen och de komponenter som saknas.

Orden "kort sömn", "förhöjd vilopuls", "svag HRV" och "mycket träning i går" används bara under 50. Är orsaken den lägsta av normala värden står det neutrala ordet, till exempel "Drar ner: vilopuls (57 bpm, +3 mot normalt)".

Före ändringen avgjorde egna flaggor med andra villkor: sömn under 7 timmar och fallande HRV, vilopuls över +5 tre dagar i rad, handledstemperatur över +0,5 två dagar i rad. Mätt på 365 dagar till och med 2026-12-27:

| Komponent | Dagar under "OK:" | varav poäng under 25 | under 40 | under 50 | under 60 |
|---|---|---|---|---|---|
| HRV | 294 | 0 | 0 | 0 | 33 |
| Sömn | 236 | 7 | 21 | 44 | 80 |
| Vilopuls | 340 | 52 | 76 | 91 | 110 |
| Belastning | 347 | 0 | 0 | 24 | 81 |
| Handledstemperatur | 281 | 11 | 28 | 37 | 51 |

Åt andra hållet stod sömnen under "Drar ner:" 122 dagar, varav 80 med poäng 50 eller högre och 26 med 70 eller högre. De övriga flaggorna föll alltid på en låg poäng.

| Regel | Gul eller Röd utan orsak (av 172) | Grön med något under "Drar ner:" (av 193) | Komponenter per dag |
|---|---|---|---|
| Flaggorna | 57 | 40 | 0,54 |
| Poäng under 40 | 45 | 35 | 0,56 |
| Poäng under 50 | 15 | 64 | 0,86 |
| Poäng under 60 | 2 | 120 | 1,37 |
| Poäng under 70 | 0 | 166 | 1,98 |
| Under 50, och under 70 vid Gul eller Röd | 0 | 64 | 1,44 |
| **Under 50, annars den lägsta** | **0** | **64** | **0,90** |

Gränsen 50 är den undre kanten av HRV:s normalzon, så HRV-flaggan och poängen sade redan samma sak. Den motsvarar 6 timmars sömn, vilopuls 3 slag över baslinjen och en gårdag på 1,67 gånger dagssnittet. Med 60 eller 70 hamnar HRV inom den egna normalzonen och en vanlig träningsdag under "Drar ner:", även på de flesta gröna dagar. Med 40 saknar var fjärde nedsatt dom orsak.

Mätningen körs med `Rscript --vanilla scripts/analysis/notify_stance/components.R`. Flaggans siffror före ändringen fås genom att köra skriptet vid den commit som införde det.

## Längd och språk

Ingen notis är längre än 255 tecken, räknat som UTF-16-enheter så att en emoji är två. Telefonen visade exakt de första 255 tecknen av en längre text (2026-12-28). Siffran finns inte i någon leverantörsdokumentation vi hittat: APNs begränsar hela nyttolasten till 4096 byte och Telegram en text till 4096 tecken. Gränsen gäller brödtexten; titeln är ett eget fält. Telegramkopian får samma text. Konstanten är `.NOTIFY_MAX_CHARS` (R/notify_fit.R) och `NOTIFY_MAX_CHARS` (server/notify.py).

En notis byggs av hela meningar med en prioritet och en eller flera lydelser, längst först. `.fit_notification()` tar meningarna i prioritetsordning, var och en i den längsta lydelse som ryms, och visar dem i sin vanliga ordning. Det som inte ryms utelämnas helt; ingenting klipps. En mening med lägre prioritet kan komma med när en längre med högre inte gör det.

| Notistyp | Ordning, viktigast först |
|---|---|
| Kvällssummering | "Rättad summering.", dagens pass (kort form: antal och tid), dagsformen, varning för tre hårda pass, hårt alternativpass med återhämtningsråd, löppassets typ, belastningsmeningen, övrigt alternativpass, kvalitetspass under veckan, mellanzonsandelen, annan träning i timmar |
| Passnotisen | passets typ, dagsformen, varning för tre hårda pass, återhämtning, belastningsmeningen, mellanzonsandelen, tidigare pass i dag, "andra kvalitetspasset" |
| Morgonnotisen | dagsformen, "Drar ner:", gårdagens alkohol (kort form: glas och kcal), avvikelsen i dag, förra veckans träning, förra veckans alkohol, sviten eller veckobelastningen, "OK:" (kort form: bara namn), senaste dygnet, "inte sämre än vanligt" |
| Uppdateringsnotisen | domen och förändringen, det nya underlaget |
| Påminnelsen om saknade pass | dagen som ännu kan räddas, förlorade dagar (mejlet har hela texten) |
| Fel i tjänsterna | vad som stannade och var loggen finns, sista loggraden om den ryms |

Vayus `get_form` läses på skärm och får hela texten (`max_chars = Inf`). Dashboarden visar raderna utan gräns.

Språket kontrolleras maskinellt i `tests/testthat/test-notify-length.R` och `python/tests/test_notify_length.py`: notistyp gånger tillstånd, inga tankstreck, procenttecken med mellanrum, inga enumvärden eller dubbla blanksteg. Kontrollen ersätter inte läsning mot spraktvatt.

Längd och språk mäts med `Rscript scripts/analysis/notify_stance/measure.R [logg] [från-datum]`. Samma mått på dagens kod fås genom att först spela upp de senaste dagarna mot en datakopia med `scripts/analysis/notify_stance/replay.R`.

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
| "Drar ner:" och "OK:" | Komponentens poäng avgör, se "Drar ner och OK" |
| Belastningskomponent | Drar den ner: gårdagens belastning mot dagssnittet. Annars träningsbalansen (TSB) med talet och i ord: lättare period (över +5), i balans, tyngre period (under -5) |
| Veckan mot fyraveckorssnittet (ACWR) | Endast fakta. Under 80 % tiger raden när gårdagens volym drar ner dagsformen |
| Alkohol, "inte sämre än vanligt" | Utelämnas vid Gul eller Röd |

Invarianterna testas i `tests/testthat/test-notify-stance.R`. Loggen kan mätas med `Rscript scripts/analysis/notify_stance/measure.R [notifications.jsonl]`.

## Sömn som levereras innan natten är slut

Inte åtgärdat, underlag för beslut. Telefonen kan leverera nattens sömn medan den pågår, och uppdateringsnotisen nämner inte att värdet sedan vuxit, eftersom den bara räknar upp komponenter som saknades. Den 19 november 2026 gav 2,9 timmar kl. 03:47 "Grön 87 ⇒ Gul 46"; natten blev 5,7 timmar.

Mätt på 229 nätter 2026-04-07 till 2026-12-27 ur datarepots historik, med leveranser samma dag: 45 nätter ändrade värde efter första leveransen, 14 av dem växte minst en halvtimme och 7 minst två timmar.

| Regel på första leveransen | Nätter som hålls inne | varav växte minst 0,5 h | Växte men missas |
|---|---|---|---|
| Före 05:00 | 4 | 4 | 10 |
| Före 06:00 | 13 | 8 | 6 |
| Före 07:00 | 50 | 12 | 2 |
| Sömnens slut mindre än 30 min före leveransen | 49 | 6 | 8 |
| Sömnens slut mindre än 60 min före leveransen | 78 | 9 | 5 |

Sömnens sluttid skiljer inte ut de ofullständiga nätterna, eftersom telefonen ofta synkar precis vid uppvaknandet. Klockslaget gör det bättre. Alla 13 nätter med en första leverans före 06:00 fick en ny leverans senare samma dag. Mätningen körs med `Rscript scripts/analysis/notify_stance/sleep_delivery.R DATAREPO`.

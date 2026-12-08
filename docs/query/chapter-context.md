# Query: Chapter in context

One SPARQL query that takes a single chapter and returns everything needed to understand where it sits and what belongs to it:

1. 🟦 **Hierarchy** - where the chapter is in the report structure, each level colour-coded by type (🔴 🟠 🟡 🟢)
2. 🟩 **Authors** - contributors of the chapter or any higher level, with role, affiliation and country
3. 🟨 **Bibliographic info** - of the report container and of the chapter itself
4. 🟧 **Acronyms** - of the report the chapter belongs to, with expansion and description (first 9, alphabetical)
5. 🟪 **Glossary terms** - of that report, with definition and description (first 9, alphabetical)

The colour squares are part of the section name, so the sections are easy to tell apart in the result table (see [Colour coding](#colour-coding)).

| | |
|---|---|
| Query file | [`docs/sparql/chapter-context.rq`](../sparql/chapter-context.rq) (master, PROD host); per-environment versions `chapter-context.{local,dev,test,prod}.rq`, see [Ready-made versions](#ready-made-versions-per-environment) |
| Query UI example | Group "Chapter context" in the Examples button, published by `scripts/sparql-env-queries.py` (see [In the Query UI](#in-the-query-ui-examples-button)) |
| Default chapter | `Q127` = *Asia* (IPCC AR6 WGII, Chapter 10); other chapters: [Choosing a chapter](#choosing-a-chapter) |
| Also tested | `Q126` Africa, `Q130` Europe, `Q131` North America, `Q132` Small Islands, `Q104` Atlas |
| Result | One table, 11 columns, grouped by the `section` column; about 50 rows |
| Verified | PROD `https://climatekg.tibwiki.io`, 2026-12-04, about 3 s |
| Related | [SPARQL tests and graph queries](../sparql-api-tests-and-graph-queries.md) (data model table, other queries) |

---

## How to run it

### In the Query UI

1. Open the Query UI of the environment (`https://climatekg.tibwiki.io/query/`; DEV and TEST sit behind Basic Auth, see [temporary-web-password-protection.md](../temporary-web-password-protection.md)).
2. Paste the whole contents of `chapter-context.rq`.
3. The first line `#defaultView:Table` selects the table view. Click **Run**.
4. Use the column filter on `section` (or sort by it) to look at one block at a time.

The Query UI's "Link" menu gives a short link to the query for sharing.

### From the command line (PowerShell)

```powershell
$q = Get-Content docs\sparql\chapter-context.rq -Raw
$u = 'https://climatekg.tibwiki.io/query/proxy/sparql?format=json&query=' + [uri]::EscapeDataString($q)
$r = (Invoke-RestMethod -Uri $u -Headers @{Accept='application/sparql-results+json'}).results.bindings
$r | Group-Object { $_.section.value } | Select-Object Name, Count
```

Use `GET`. `POST` to the public proxy is blocked on purpose (it returns 403, to keep SPARQL Update out).

---

## Parameters

Only two things change between runs.

### 1. The chapter

```sparql
VALUES ?chapter { ent:Q127 }
```

Replace `Q127` with the chapter's item id **in all three places** where it appears: the main `VALUES ?chapter` line and the one inside each of the two sub-queries (acronyms and glossary). A sub-query is evaluated on its own and cannot see the outer `?chapter`, so it needs its own copy. If you miss one, the acronym or glossary section shows the lists of the old chapter's report.

In an editor, search for `ent:Q127` and replace all. To find an id, use the wiki search or the API:

```
https://climatekg.tibwiki.io/w/api.php?action=wbsearchentities&search=Asia&language=en&format=json
```

Check that the hit is a chapter (type "Chapter", `P1 = Q6`). Searching "Atlas" also returns an unrelated *ATLAS* acronym item (`Q3351`).

#### Choosing a chapter

The same list is in the comment block at the top of the query file. All ids verified on PROD, 2026-12-04.

**WGII regional chapters** (text division `Q110` "Chapters", report `Q106`). These are the natural alternatives to Asia:

| Id | Chapter | WGII chapter | Authors |
|---|---|---|---|
| `Q126` | Africa | 9 | 16 |
| `Q127` | **Asia** (default) | 10 | 16 |
| `Q128` | Australasia | 11 | |
| `Q129` | Central and South America | 12 | |
| `Q130` | Europe | 13 | 18 |
| `Q131` | North America | 14 | 15 |
| `Q132` | Small Islands | 15 | 12 |

(Author counts are blank where the chapter was not tested.)

**WGI Atlas, text division `Q104`.** The Atlas is **one single item**, `Q104`, which is both the text division and the chapter. It has no sub-chapters or `P4` parts in the data, so there are no alternative chapters inside it; `Q104` is the only choice there. It returns 19 authors, and its report is `Q77` (WGI). Its hierarchy has one level fewer than the WGII chapters (no separate chapters container), so the Atlas appears twice at level 0, once as *Chapter* and once as *Text Division*.

The other WGI chapters (for example `Q98` Ocean, Cryosphere and Sea Level Change, `Q100` Linking Global to Regional Climate Change, `Q103` Climate Change Information for Regional Impact and for Risk Assessment) sit in the WGI chapters container `Q81`, not in the Atlas.

To see which chapters belong to a division, run `SELECT ?c ?l WHERE { ?c dir:P3 ent:Q110 ; rdfs:label ?l FILTER(LANG(?l) = "en") }` with `Q110` (WGII), `Q81` (WGI) or another division id.

Selecting by name instead of id is possible for the main block only; the sub-queries would still need the id, so changing the id is the simpler and safer way.

### 2. The environment

The host appears **only** in the six `PREFIX` lines at the top. Concept URIs differ per environment, so the host must match the instance you query. A wrong host gives an empty result, not an error.

| Environment | Replace `https://climatekg.tibwiki.io` with |
|---|---|
| PROD | `https://climatekg.tibwiki.io` (as saved) |
| TEST | `https://test-climatekg.tibwiki.io` |
| DEV | `https://dev-climatekg.tibwiki.io` |
| LOCAL | `http://localhost:8080` |

Item ids are not guaranteed to be identical across environments if content was edited separately. Re-check the chapter id after a database promotion.

### Ready-made versions per environment

The four files below are the master query with **only the host in the six `PREFIX` lines changed** (verified: no other difference). They are generated from `chapter-context.rq`, so edit the master and regenerate instead of editing them:

| Environment | File | Host in the PREFIX lines |
|---|---|---|
| LOCAL | [`chapter-context.local.rq`](../sparql/chapter-context.local.rq) | `http://localhost:8080` |
| DEV | [`chapter-context.dev.rq`](../sparql/chapter-context.dev.rq) | `https://dev-climatekg.tibwiki.io` |
| TEST | [`chapter-context.test.rq`](../sparql/chapter-context.test.rq) | `https://test-climatekg.tibwiki.io` |
| PROD | [`chapter-context.prod.rq`](../sparql/chapter-context.prod.rq) | `https://climatekg.tibwiki.io` |

```powershell
python scripts\sparql-env-queries.py --write-files      # regenerate the four files from the master
```

The LOCAL file was run against the local Query UI (`http://localhost:8081`) and returned the same 53 rows as PROD (5 / 16 / 14 / 9 / 9). DEV and TEST were not run, because they sit behind Basic Auth.

### In the Query UI "Examples" button

The Query UI builds its **Examples** list from the wiki page `Project:SPARQL/examples` of the same environment (the `api.examples` block in `wdqs-custom-config*.json`). Each `=== heading ===` followed by a `<syntaxhighlight>` block is one example, and each `== heading ==` is a group. The chapter query is published as the group **Chapter context**, with the environment's own host in the prefixes.

```powershell
python scripts\sparql-env-queries.py --publish --env local            # dry run: shows what would change
python scripts\sparql-env-queries.py --publish --env local --apply    # edits the wiki page
```

`--env` is `local`, `dev`, `test` or `prod`. The script logs in as `admin` with the password from `C:\Wikibase\.env` (`WB_PASSWORD`, `DEV_MW_ADMIN_PASS`, `TEST_MW_ADMIN_PASS`, `PROD_MW_ADMIN_PASS`; `WEB_BASIC_AUTH_*` for DEV/TEST) and never prints them.

- The section sits between `<!-- chapter-context:start -->` and `<!-- chapter-context:end -->`. A second run replaces only that block and leaves the other examples alone; if nothing changed it reports "up to date".
- The version on the page has the long comment block removed (the public proxy rejects very long GET URLs); it keeps one hint line about the chapter id.
- If the page does not exist, it is created from `docs/project-sparql-examples.wikitext` (the five dataset samples) plus the chapter section.
- The example's `#defaultView:Table` line is kept, so the result opens as a table.

**Status (verified 2026-12-08, read-only from outside):**

| Environment | `Project:SPARQL/examples` page | Chapter example |
|---|---|---|
| LOCAL | exists (checked 2026-12-04) | published, tested in the UI: listed under "Chapter context", runs, 53 rows in about 7 s |
| DEV | exists (last edit 2026-12-04) | published, query returns rows |
| TEST | exists (last edit 2026-12-04) | published, query returns rows |
| PROD | exists (last edit 2026-12-04) | published, query returns rows |

On DEV, TEST and PROD the page also holds the five dataset samples from `docs/project-sparql-examples.wikitext`; each of them returns rows on the proxy of its environment.

**The page text contains the host.** After a database promotion (for example DEV -> TEST) the example on the target still carries the source's host and returns no rows there. Re-run `--publish --env <target> --apply` after every promotion. The config-only deploy scripts do not touch wiki pages either.

---

## Result columns

| Column | Meaning |
|---|---|
| `section` | `1 🟦 Hierarchy`, `2 🟩 Authors`, `3 🟨 Bibliographic info`, `4 🟧 Acronyms (first 9)`, `5 🟪 Glossary (first 9)` |
| `item` / `itemLabel` | The thing the row describes: a level in the hierarchy, an author, the report or chapter holding a bibliographic field, an acronym or a glossary term |
| `itemDescription` | The item's short description from the wiki. Filled for acronyms and glossary terms (see below); the label service also fills it for the other rows if the item has one |
| `field` | What `value` is (see the table below) |
| `value` | The data: type name, DOI, expansion, definition, ... |
| `affiliation` | Authors only: institution during IPCC AR6 (`P26`) |
| `country` | Authors only: country of citizenship (`P24`) |
| `scope` / `scopeLabel` | The chapter or report the row belongs to. Filled for authors, acronyms and glossary terms; empty otherwise |

**Country is citizenship, not necessarily where the author works.** The wiki also holds *country of residence during AR6* (`P25`). In the Asia data the two were equal for the authors checked. To show residence instead, use `dir:P25` in place of `dir:P24` in the Authors block. To show both, add a column.

What `field` and `value` hold per section:

| Section | `item` | `field` | `value` |
|---|---|---|---|
| 1 Hierarchy | The chapter (level 0) or an ancestor (levels 1 to 3) | `level 0 🔴`, `level 1 🟠`, ... | Type of that item (Chapter, Text Division, Report, Report Series, ...) |
| 2 Authors | The author | The author's role on this chapter (e.g. *Coordinating Lead Author*, *Lead Author*); `author (no role given)` if empty | empty (affiliation and country are in their own columns) |
| 3 Bibliographic info | The report or the chapter | Field name: DOI, Publisher, ISBN (electronic), ISBN (print), Date, Licence, Licence URL, OpenAlex ID, Wiki page, Source URL, PDF, Abstract | The value (truncated to 400 characters) |
| 4 Acronyms | The acronym | `acronym -> expansion` | The expansion; several expansions of the same acronym are joined with ` | ` in one row. `itemDescription` is *Acronym for: ...* |
| 5 Glossary | The glossary term | `term -> definition` | The definition; several definitions are joined with ` | `. `itemDescription` is *Subject, term, tag: ...* |

**What `itemDescription` contains.** It is the short description of the wiki item, not the glossary definition. For acronyms it is `Acronym for: <one expansion>`; for glossary terms it is `Subject, term, tag: <term>`, which only repeats the label. The long text is in `value` (`P13`). The description column is useful to see which expansion the wiki item itself carries when an acronym has several (for example `AAO`: the `value` lists two expansions, the description names one).

The result is sorted by `section`, then `field`, then label. The leading number in the section name keeps the sections in order.

### Colour coding

The Query UI table cannot colour rows from inside a query, so the colour is an emoji inside the text. There are two levels.

**Level one: the sections.** Each section name carries a colour square:

| Section | Colour | Why this block |
|---|---|---|
| 1 Hierarchy | 🟦 blue | structure |
| 2 Authors | 🟩 green | people |
| 3 Bibliographic info | 🟨 yellow | citation data |
| 4 Acronyms | 🟧 orange | short forms |
| 5 Glossary | 🟪 purple | definitions |

**Level two: the hierarchy rows.** In the Hierarchy section each row gets a circle in the `field` column, chosen by the **type** of the item (not by the level number), so the same type has the same colour in every report:

| Type of the item | Colour |
|---|---|
| Chapter | 🔴 red |
| Text Division | 🟠 orange |
| Report | 🟡 yellow |
| Report Series / Work / anything else | 🟢 green |
| No type found | ⚪ white |

Squares are used for sections and circles for rows, so the two levels are not confused. Colouring by type matters for the Atlas: its Chapter and Text Division are the same item at level 0, and they show as one 🔴 and one 🟠 row.

Use the same colours in slides or pages that describe the result. To change a colour, edit the emoji in the `BIND("... AS ?section)` line, or in the `IF(?type = ...)` chain of the hierarchy block (squares 🟥 🟧 🟨 🟩 🟦 🟪 🟫 ⬛ ⬜, circles 🔴 🟠 🟡 🟢 🔵 🟣 🟤 ⚫ ⚪). Keep the leading digit of the section, because the sort order depends on it.

---

## Example output (PROD, chapter `Q127` Asia)

**Rows per section:** 1 Hierarchy 5, 2 Authors 16, 3 Bibliographic info 14, 4 Acronyms 9, 5 Glossary 9 (53 rows in total). Other chapters: Africa `Q126` 16 authors, Europe `Q130` 18, North America `Q131` 15, Small Islands `Q132` 12, Atlas `Q104` 19. Without the 9-row limits the earlier version returned 1,378 rows for Europe (921 acronym rows and 420 glossary rows).

**1 🟦 Hierarchy**

| field | item | value |
|---|---|---|
| level 0 🔴 | Q127 Asia | Chapter |
| level 1 🟠 | Q110 Chapters (Text Division) | Text Division |
| level 2 🟡 | Q106 Working Group II: Climate Change 2022 - Impacts, Adaptation and Vulnerability | Report |
| level 3 🟢 | Q7 IPCC Sixth Assessment Report | Work |
| level 3 🟢 | Q7 IPCC Sixth Assessment Report | Report Series |

**2 🟩 Authors** (first 3 of 16; all 16 have affiliation and country, 8 different countries)

| field (role) | item | affiliation | country |
|---|---|---|---|
| Coordinating Lead Author | Rajib Shaw | Keio University | Japan |
| Coordinating Lead Author | Tae Sung Cheong | Ministry of Interior and Safety, National Disaster Management Institute | Republic of Korea |
| Coordinating Lead Author | Yong Luo | Department of Earth System Science, Tsinghua University | China |

**3 🟨 Bibliographic info** (sample)

| item | field | value |
|---|---|---|
| Asia | DOI | 10.1017/9781009325844.012 |
| Working Group II: Climate Change 2022 ... | DOI | 10.1017/9781009325844 |
| Working Group II: Climate Change 2022 ... | Publisher | Cambridge University Press |
| Working Group II: Climate Change 2022 ... | Licence | CC-BY-NC-ND 4.0 |
| Working Group II: Climate Change 2022 ... | Date | 2023-06-22 |
| Asia | Source URL | https://www.ipcc.ch/report/ar6/wg2/chapter/chapter-10/ |
| Asia | OpenAlex ID | W4382362799 |

**4 🟧 Acronyms** (the same 9 for every WGII chapter)

| item | value (expansion) | itemDescription |
|---|---|---|
| 3-PG | Physiological Processes Predicting Growth | Acronym for: Physiological Processes Predicting Growth |
| A/R | Afforestation and Reforestation \| afforestation/reforestation | Acronym for: Afforestation and Reforestation |
| AC | Air Conditioning \| alternating current \| Arctic Council | Acronym for: Arctic Council |

The other six are `AAI`, `AAO`, `AAS`, `ABNJ`, `ABS`, `ACCC`.

**5 🟪 Glossary** (first 3 of 9)

| item | value (definition, shortened) | itemDescription |
|---|---|---|
| 2030 Agenda for Sustainable Development | A UN resolution in September 2015 adopting a plan of action ... | Subject, term, tag: 2030 Agenda for Sustainable Development |
| Abrupt change | A change in the system that is substantially faster than ... | Subject, term, tag: Abrupt change |
| Abrupt climate change | A large-scale abrupt change in the climate system that takes ... | Subject, term, tag: Abrupt climate change |

Then *Access*, *Acclimatisation*, *Accumulation*, *Acute food insecurity*, *Adaptation*, *Adaptation Fund*.

---

## How it works

The query is five `UNION` branches that all share the same `?chapter` and the same output columns. Each branch sets its own `?section` label (number, colour square, name) with `BIND`.

### Data model it relies on

| Property | Meaning | Used for |
|---|---|---|
| `P1` | Instance of | Type tests: `Q6` Chapter, `Q5` Text Division, `Q4` Report, `Q3` Report Series, `Q1` Category (glossary term or topic tag), `Q2087` Acronym |
| `P3` | Part of | Hierarchy: chapter -> text division -> report -> series |
| `P27` | Contributed to chapter | Stored on the **author** item, pointing at the chapter |
| `P28` | Role | **Qualifier** on the `P27` statement |
| `P26` | Affiliation | Author item, `affiliation` column |
| `P24` | Citizenship | Author item, `country` column |
| `P25` | Country of residence (AR6) | Not used; swap in for `P24` if wanted |
| `P13` | Definition | Glossary definition, or the expansion of an acronym |
| `P10`, `P29`-`P31`, `P8`, `P11`, `P32`, `P33`, `P9`, `P5`-`P7` | DOI, publisher, ISBNs, date, licence, licence URL, abstract, OpenAlex ID, wiki / source / PDF URL | Bibliographic info |

Full property list: [SPARQL tests and graph queries](../sparql-api-tests-and-graph-queries.md#key-properties-discovered).

### The five branches

**1. Hierarchy.** Level 0 is the chapter itself, then `dir:P3`, `dir:P3/dir:P3` and `dir:P3/dir:P3/dir:P3` for levels 1 to 3. The type of each level comes from `P1` and the type item's English label. The circle in `field` is chosen from that type with a chain of `IF(?type = ent:Q6, ...)`, and `COALESCE` falls back to a white circle when no type exists. The depth is written out explicitly (see Limitations).

**2. Authors.** `?chapter dir:P3* ?scope` yields the chapter and all its ancestors. For each, it finds authors with `?author pr:P27 ?stmt . ?stmt st:P27 ?scope`. Roles are *qualifiers*, so this branch uses the full statement model (`pr:` / `st:` / `qu:` prefixes) rather than the direct `dir:` properties, which cannot reach qualifiers. This is also why authors of a higher level would appear without changing the query. Affiliation (`P26`) and citizenship (`P24`) are read from the author item with `OPTIONAL`, so an author without them still appears, with an empty cell. In the chapters tested every author had both.

**3. Bibliographic info.** The items are the report(s) above the chapter (`P3*` and `P1 = Q4`) plus the chapter. A `VALUES (?field ?p)` table lists the label and property pairs, so adding a field is one extra pair. Values are cut to 400 characters because abstracts are long.

**4. Acronyms.** A sub-query first finds the report the chapter belongs to (`?scope`, type `Q4`), then every acronym item (`P1 = Q2087`) that is part of that report (`P3`) and has a `P13` expansion. It groups by acronym, joins multiple expansions with `GROUP_CONCAT`, sorts by the English label and keeps the first 9 (`ORDER BY ?lbl LIMIT 9`). The grouping matters: without it the `LIMIT` counts rows, and an acronym with three expansions (such as `AC`) would use up three of the nine slots.

**5. Glossary.** The same, for items of type `Q1` that have a `P13` definition. The `P13` condition is what separates real glossary terms from plain topic tags, which are also `Q1` but carry no definition.

The `LIMIT` has to sit inside a sub-query, because a `LIMIT` on the whole query would cut all sections together. That is also why the chapter id appears three times.

`SERVICE wikibase:label` fills `itemLabel`, `itemDescription` and `scopeLabel`. Because `itemDescription` is requested in the `SELECT`, the label service looks up the English description of every `?item`, which is how the acronym and glossary descriptions arrive without extra triples.

---

## Customising

| Goal | Change |
|---|---|
| Only one block | Add `FILTER(?section = "5 Glossary")` just before `SERVICE wikibase:label` |
| Show more or fewer acronyms / glossary terms | Change `LIMIT 9` in the section 4 and section 5 sub-queries, and the "(first 9)" text in the section label. Without a limit, the blocks return hundreds of rows (921 acronym rows and 420 glossary rows for Europe) |
| Drop a block | Delete the branch for that section (each is one `UNION { ... }`) |
| Pick different terms instead of the alphabetical first | Change `ORDER BY ?lbl` in the sub-query, for example to a `FILTER(CONTAINS(LCASE(?lbl), "adapt"))` before the `GROUP BY` |
| Another language | Change `"en"` in `SERVICE wikibase:label` and in the `FILTER(LANG(?typeLabel) = "en")` |
| More bibliographic fields | Add `("Label" dir:Pnn)` to the `VALUES (?field ?p)` table |
| Several chapters at once | Add ids to `VALUES ?chapter { ent:Q127 ent:Q130 }` in the main block; use `?scope` to tell rows apart. The two sub-queries need the same list |
| Residence instead of citizenship | In the Authors block, replace `dir:P24` with `dir:P25` |
| Both country columns | Add `OPTIONAL { ?item dir:P25 ?res }`, `BIND(STR(?res) AS ?residence)` and `?residence` to the `SELECT` |
| Raise the 400-character cut | Change `SUBSTR(STR(?v), 1, 400)` |

---

## Limitations and known behaviour

- **Hierarchy depth is fixed at 3 levels above the chapter.** The current data has at most that (chapter -> text division -> report -> series). A deeper structure would need another `UNION` line. Authors, acronyms, glossary and bibliographic info use `P3*` and are not depth-limited.
- **A level can appear twice.** An item with two types gives two rows: `Q7` is both *Work* and *Report Series*, and the Atlas (`Q104`) is both *Text Division* and *Chapter*. This is the data, not a query fault. The Atlas also has one level less than the WGII chapters: it is at level 0 twice, the report `Q77` at level 1 and the series `Q7` at level 2.
- **The descriptions of glossary terms add little.** They are `Subject, term, tag: <label>`. The meaningful text is the definition in `value`.
- **Country means citizenship** (`P24`), see Result columns.
- **Several expansions are merged into one row.** An item with several `P13` values (for example `AC` = *Air Conditioning | alternating current | Arctic Council*) shows them joined with ` | `. The nine limit counts acronyms, not expansions.
- **The 9 are the alphabetical first 9, not the most relevant.** Acronyms and glossary terms belong to the report, not the chapter, so every chapter of the same report returns the same nine. They are a sample to show the model works, not a chapter-specific selection. The chapter-specific links are the topic tags `P12`, which this query does not return.
- **Sorting is by label text.** Numbers and symbols sort before letters (`1.5°C pathway`, `13C`), and the order is case-sensitive in some SPARQL engines; check the output if a term seems missing.
- **Glossary and acronym entries without an English label are skipped** by the `FILTER(LANG(?lbl) = "en")` in the sub-queries.
- **Authors exist at chapter level only.** Today no report or series item has authors, so section 2 shows chapter contributors. Hence "or higher level" returns nothing extra yet.
- **The `P5` Wiki page value comes from the item statement.** On PROD on 2026-12-04, the database statement for Europe (`Q130`, checked through the API) still pointed at `https://dev-climatekg.tibwiki.io/wiki/IPCC:AR6/WGII/Chapter-13`, while the SPARQL index held the PROD URL, so the two disagreed. The cause was not investigated. After a content promotion the P5 URLs must be re-applied, see [p5-url-update-guide.md](../p5-url-update-guide.md); compare the item on the wiki with the query result if a link looks wrong.
- **URL length.** The public proxy rejects very long GET URLs with HTTP 431. The file as saved (about 6.7 KB encoded, comments included) is accepted. A first draft with a long comment header was rejected, so keep comments short. Every emoji counts for 12 encoded characters, and the chapter list in the comment block is the biggest comment, so keep that in mind before adding more alternatives there; the full list lives in this document.
- **Performance.** About 3 s on PROD. The report-wide lists are cut in the sub-queries, so the result is about 50 rows.

---

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| Empty result | The `PREFIX` host does not match the environment, or the chapter id does not exist there |
| Only section 1 returns rows | The chapter has no `P3` parent chain to a type `Q4` report, or no acronyms / glossary were imported for that report |
| Acronyms or glossary belong to another report | The chapter id was changed in the main `VALUES` line but not in the two sub-queries |
| Colour squares show as boxes or letters | The viewer's font has no emoji; the section number and name still work |
| `HTTP 431` from the proxy | Query URL too long: shorten comments, or run it in the Query UI |
| `HTTP 403` | The request was a `POST`; use `GET` |
| `401` on DEV / TEST | Basic Auth is required (credentials in `.env`, `WEB_BASIC_AUTH_*`) |
| Section 2 empty | The chapter has no author items pointing to it (`P27`) |
| `affiliation` or `country` empty for an author | The author item has no `P26` / `P24` statement |
| `itemDescription` shows the Q-id | The item has no English description |
| Wrong or `dev-` wiki links in section 3 | The `P5` statements still carry the source environment's host; see the note above |

---

## Change log

| Date | Change |
|---|---|
| 2026-12-04 | First version, built against the PROD data model; tested with `Q130` (Europe) and `Q104` (Atlas) |
| 2026-12-04 | Acronyms and glossary limited to the first 9 each (sub-queries with `GROUP_CONCAT` + `LIMIT 9`); sections colour-coded with emoji squares; result down from 1,378 to 55 rows for Europe |
| 2026-12-04 | Per-environment query files generated (`chapter-context.{local,dev,test,prod}.rq`, only the PREFIX host differs); published as an example in the LOCAL Query UI via `scripts/sparql-env-queries.py` |
| 2026-12-04 | Default chapter changed from Europe `Q130` to Asia `Q127`; authors get `affiliation` and `country` columns; `itemDescription` column added; hierarchy rows colour-coded by type (level two colouring); chapter alternatives (WGII regional chapters, Atlas `Q104`) listed in the query comment and in this document |

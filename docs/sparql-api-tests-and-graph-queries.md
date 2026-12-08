# SPARQL and API Tests + Graph Queries for ClimateKG Wikibase

This document contains working SPARQL queries for visualizing the ClimateKG knowledge graph.

## Verified SPARQL Interfaces (climatekg.tibwiki.io)

The public site is protected by nginx basic auth to reduce bot traffic.

- Username: `ckg`
- Password: `fairdata`

Working addresses:

- Query UI (interactive editor): https://climatekg.tibwiki.io/query/
- SPARQL endpoint (API): https://climatekg.tibwiki.io/query/proxy/sparql

### Quick Smoke Tests

Use these quick checks when you need to confirm the stack is up.

1. SPARQL UI is reachable

```powershell
curl.exe -u ckg:fairdata -s -o NUL -w "%{http_code}`t%{content_type}`t%{url_effective}" https://climatekg.tibwiki.io/query/
```

Expected: `200` and content type containing `text/html`.

2. SPARQL endpoint executes a query

```powershell
curl.exe -u ckg:fairdata -s -G --data-urlencode "query=SELECT * WHERE { ?s ?p ?o } LIMIT 1" -H "Accept: application/sparql-results+json" -o NUL -w "%{http_code}`t%{content_type}`t%{url_effective}" https://climatekg.tibwiki.io/query/proxy/sparql
```

Expected: `200` and content type containing `application/sparql-results+json`.

3. MediaWiki API responds

```powershell
curl.exe -u ckg:fairdata -s -o NUL -w "%{http_code}`t%{content_type}`t%{url_effective}" "https://climatekg.tibwiki.io/w/api.php?action=query&meta=siteinfo&format=json"
```

Expected: `200` and content type containing `application/json`.

### One-Command Smoke Test

Run this PowerShell snippet to check all three endpoints in one go:

```powershell
$checks = @(
  @('SPARQL UI', 'https://climatekg.tibwiki.io/query/', 'text/html'),
  @('SPARQL endpoint', 'https://climatekg.tibwiki.io/query/proxy/sparql?query=SELECT%20*%20WHERE%20%7B%20%3Fs%20%3Fp%20%3Fo%20%7D%20LIMIT%201', 'application/sparql-results+json'),
  @('MediaWiki API', 'https://climatekg.tibwiki.io/w/api.php?action=query&meta=siteinfo&format=json', 'application/json')
)

foreach ($check in $checks) {
  $name = $check[0]
  $url = $check[1]
  $expectedType = $check[2]
  $result = curl.exe -u ckg:fairdata -s -o NUL -w "%{http_code}`t%{content_type}" $url
  $parts = $result -split "`t", 2
  $status = $parts[0]
  $contentType = if ($parts.Count -gt 1) { $parts[1] } else { '' }
  if ($status -eq '200' -and $contentType -like "*$expectedType*") {
    Write-Output "PASS`t$name`t$status`t$contentType"
  } else {
    Write-Output "FAIL`t$name`t$status`t$contentType"
  }
}
```

Expected output shape:

```text
PASS    SPARQL UI        200     text/html; charset=UTF-8
PASS    SPARQL endpoint  200     application/sparql-results+json;charset=utf-8
PASS    MediaWiki API    200     application/json; charset=utf-8
```

### Date-Stamped Connectivity Test

Test date: **2026-10-07**

Test query:

```sparql
SELECT * WHERE { ?s ?p ?o } LIMIT 1
```

Command used:

```powershell
curl.exe -u ckg:fairdata -s -G --data-urlencode "query=SELECT * WHERE { ?s ?p ?o } LIMIT 1" -H "Accept: application/sparql-results+json" -o NUL -w "%{http_code}`t%{content_type}`t%{url_effective}" https://climatekg.tibwiki.io/query/proxy/sparql
```

Observed result:

```text
200	application/sparql-results+json;charset=utf-8	https://climatekg.tibwiki.io/query/proxy/sparql?query=SELECT+%2A+WHERE+%7B+%3Fs+%3Fp+%3Fo+%7D+LIMIT+1
```

UI execution check on the same date:

- https://climatekg.tibwiki.io/query/ returned results for the same query.
- Query executed successfully in the Wikibase Query Service table view.

### API Running Test (MediaWiki API)

Test date: **2026-10-07**

API endpoint:

- https://climatekg.tibwiki.io/w/api.php

Command used:

```powershell
curl.exe -u ckg:fairdata -s -o NUL -w "%{http_code}`t%{content_type}`t%{url_effective}" "https://climatekg.tibwiki.io/w/api.php?action=query&meta=siteinfo&format=json"
```

Observed result:

```text
200	application/json; charset=utf-8	https://climatekg.tibwiki.io/w/api.php?action=query&meta=siteinfo&format=json
```

Optional content check (returns JSON including `query.general.sitename`):

```powershell
curl.exe -u ckg:fairdata -s "https://climatekg.tibwiki.io/w/api.php?action=query&meta=siteinfo&format=json"
```

Expected indicator in response body:

- `"sitename":"ClimateKG"`

## Important Notes

- **Use full property URIs**: The `wdt:` prefix may not work consistently. Use full URIs like `<https://climatekg.tibwiki.io/prop/direct/P12>` instead.
- **Graph view trigger**: Add `#defaultView:Graph` as the first line to automatically switch to graph visualization.
- **Query interface**: https://climatekg.tibwiki.io/query/

## Key Properties Discovered

Verified against PROD, 2026-12-04. Full list: `Special:ListProperties`.

| Property | Meaning | Notes |
|----------|---------|-------|
| P1 | Instance of | Q6 Chapter, Q5 Text Division, Q4 Report, Q3 Report Series, Q1 Category (glossary term / topic tag), Q2087 Acronym, Q3998 Author |
| P3 | Part of | Hierarchy: chapter -> text division -> report -> series (Atlas chapters link straight to the report) |
| P4 | Parts | Inverse of P3 |
| P12 | Has TAG | Subject/topic tags of a chapter or report |
| P13 | Definition | Glossary definition, or the expansion of an acronym |
| P27 | Contributed to chapter | Set on the **author** item; qualifier P28 = role |
| P20-P26 | Author ID, last/first name, gender, citizenship, residence, affiliation | Author items |
| P10 / P29 / P30 / P31 | DOI / Publisher / ISBN electronic / ISBN print | Chapter and report |
| P8 / P11 / P32 / P33 | Date / Licence / Licence URL / Abstract | Report |
| P5 / P6 / P7 | Wiki / Source / PDF URL | Chapter |
| P9 | OpenAlex ID | Chapter |

The `Q110` "Chapters" item is only the chapters container of the WGII report, not a general chapter type; use `P1 = Q6` for "is a chapter" (88 chapters).

## Working Graph Queries

### 1. Topic Relationships (Simple)

Shows connections between items via the P12 (related topics) property.

```sparql
#defaultView:Graph
SELECT ?item ?itemLabel ?linkTo ?linkToLabel
WHERE {
  ?item <https://climatekg.tibwiki.io/prop/direct/P12> ?linkTo .
  SERVICE wikibase:label { bd:serviceParam wikibase:language "en". }
}
LIMIT 200
```

### 2. All Direct Connections (Comprehensive)

Shows all entity-to-entity connections across all direct properties.

```sparql
#defaultView:Graph
SELECT ?item ?itemLabel ?linkTo ?linkToLabel
WHERE {
  ?item ?property ?linkTo .
  FILTER(STRSTARTS(STR(?property), "https://climatekg.tibwiki.io/prop/direct/P"))
  FILTER(STRSTARTS(STR(?linkTo), "https://climatekg.tibwiki.io/entity/Q"))
  SERVICE wikibase:label { bd:serviceParam wikibase:language "en". }
}
LIMIT 300
```

**Recommended**: Try this query first to see the full knowledge graph structure.

### 3. Chapters and Their Topic Tags

All chapters (`P1 = Q6`) and the topic tags (P12) attached to them.

```sparql
#defaultView:Graph
SELECT ?chapter ?chapterLabel ?related ?relatedLabel
WHERE {
  ?chapter <https://climatekg.tibwiki.io/prop/direct/P1> <https://climatekg.tibwiki.io/entity/Q6> .
  ?chapter <https://climatekg.tibwiki.io/prop/direct/P12> ?related .
  SERVICE wikibase:label { bd:serviceParam wikibase:language "en". }
}
```

> The earlier version of this query used `P3 = Q110`, which only matched the WGII chapters (Q110 is the WGII chapters container, P3 is "Part of").

### 3b. One Chapter in Full Context (hierarchy, authors, bibliography, acronyms, glossary)

File: [`docs/sparql/chapter-context.rq`](sparql/chapter-context.rq). Full documentation: [`docs/query/chapter-context.md`](query/chapter-context.md). Paste it into the Query UI, or use it as a template. It takes **one chapter** and returns a single table with a `section` column:

| Section | What it shows |
|---|---|
| 1 🟦 Hierarchy | The chapter and each level above it (text division, report, report series) with its type; rows coloured by type (🔴 chapter, 🟠 division, 🟡 report, 🟢 series) |
| 2 🟩 Authors | People who contributed to the chapter **or any higher level**, with role (P28), `affiliation` (P26) and `country` (citizenship, P24); `scope` says which item they belong to |
| 3 🟨 Bibliographic info | DOI, publisher, ISBN, date, licence, abstract, OpenAlex ID, wiki/source/PDF links, for the **report container and the chapter** |
| 4 🟧 Acronyms (first 9) | Acronyms of the report the chapter belongs to, with expansion and the item description; first 9 alphabetically |
| 5 🟪 Glossary (first 9) | Glossary terms of that report, with definitions and the item description; first 9 alphabetically |

The colour squares are part of the section name (the Query UI cannot colour table rows from a query).

Usage:
- Change the chapter in `VALUES ?chapter { ent:Q127 }` (default Q127 = Asia, AR6 WGII Chapter 10) **in all three places** it appears (main block plus the acronym and glossary sub-queries). Alternatives: the WGII regional chapters Africa `Q126`, Australasia `Q128`, Central and South America `Q129`, Europe `Q130`, North America `Q131`, Small Islands `Q132`; the WGI Atlas is a single item, `Q104`, with no sub-chapters. Full list and notes in [`docs/query/chapter-context.md`](query/chapter-context.md#choosing-a-chapter).
- Filter in the result table by `section`.
- The 9-row limits are `LIMIT 9` in the two sub-queries.
- Other environment: use the ready-made `docs/sparql/chapter-context.{local,dev,test,prod}.rq` (only the host in the six `PREFIX` lines differs: LOCAL `http://localhost:8080`, DEV `https://dev-climatekg.tibwiki.io`, TEST `https://test-climatekg.tibwiki.io`, PROD `https://climatekg.tibwiki.io`). They are generated from the master with `python scripts\sparql-env-queries.py --write-files`.
- Query UI "Examples" button: `python scripts\sparql-env-queries.py --publish --env <local|dev|test|prod> [--apply]` adds the query to that environment's `Project:SPARQL/examples` page (dry run without `--apply`). Published on LOCAL, DEV, TEST and PROD (checked 2026-12-08); see [`docs/query/chapter-context.md`](query/chapter-context.md#in-the-query-ui-examples-button).
- Check on PROD (2026-12-04, about 3 s): Asia returns 53 rows (5 hierarchy, 16 authors, 14 bibliographic, 9 acronyms, 9 glossary terms); Atlas returns 56. Without the limits Europe returned 1,378 rows.

Model notes (what the query relies on):
- The hierarchy uses `P3` (part of). Chapters sit under a text division, which sits under a report, which sits under the report series; Atlas chapters link directly to the report, so the number of levels varies. Section 1 lists up to 3 levels above the chapter explicitly; the other sections walk `P3*` and are not depth-limited.
- Authors are linked from the **author** item (`author P27 chapter`), with the role as a **statement qualifier** (`P28`), so the query uses `p:`/`ps:`/`pq:` instead of direct `wdt`-style properties. Authors are only attached to chapters here (not to reports), but the query matches any level so it keeps working if report-level authors are added.
- Acronyms and glossary terms belong to a report via `P3`; acronyms are `P1 = Q2087`, glossary terms are `P1 = Q1` and have a `P13` definition. `P1 = Q1` is also used for plain topic tags (no definition), which is why `P13` is required.
- Glossary and acronym lists belong to the report, so every chapter of the same report gets the same nine; they are a sample, not chapter-specific. Several expansions of one acronym are merged into one row.
- The file is about 4 KB (about 6.7 KB URL-encoded) and runs as a plain GET against the public proxy, comments included. An earlier draft with a long comment header was rejected with HTTP 431, so keep the comment block short.

### 4. Instance-of Relationships

Shows the type hierarchy (P1 = instance of).

```sparql
#defaultView:Graph
SELECT ?item ?itemLabel ?type ?typeLabel
WHERE {
  ?item <https://climatekg.tibwiki.io/prop/direct/P1> ?type .
  SERVICE wikibase:label { bd:serviceParam wikibase:language "en". }
}
LIMIT 150
```

### 5. Two-Hop Network (Explore from One Item)

Shows items connected to Q114 (Oceans chapter) and their connections.

```sparql
#defaultView:Graph
SELECT ?item1 ?item1Label ?item2 ?item2Label
WHERE {
  {
    <https://climatekg.tibwiki.io/entity/Q114> ?prop1 ?item2 .
    BIND(<https://climatekg.tibwiki.io/entity/Q114> AS ?item1)
  } UNION {
    <https://climatekg.tibwiki.io/entity/Q114> ?prop1 ?mid .
    ?mid ?prop2 ?item2 .
    BIND(?mid AS ?item1)
    FILTER(?mid != <https://climatekg.tibwiki.io/entity/Q114>)
  }
  FILTER(STRSTARTS(STR(?item2), "https://climatekg.tibwiki.io/entity/Q"))
  FILTER(STRSTARTS(STR(?item1), "https://climatekg.tibwiki.io/entity/Q"))
  SERVICE wikibase:label { bd:serviceParam wikibase:language "en". }
}
LIMIT 200
```

**Usage**: Replace Q114 with any item ID to explore its neighborhood.

## Non-Graph Queries (List Views)

### List All Items

```sparql
SELECT DISTINCT ?item ?itemLabel
WHERE {
  ?item ?p ?o .
  SERVICE wikibase:label { bd:serviceParam wikibase:language "en". }
}
LIMIT 100
```

### Explore One Item's Properties

Replace Q114 with your target item.

```sparql
SELECT ?propertyLabel ?value ?valueLabel
WHERE {
  <https://climatekg.tibwiki.io/entity/Q114> ?property ?value .
  FILTER(STRSTARTS(STR(?property), "https://climatekg.tibwiki.io/prop/direct/"))
  SERVICE wikibase:label { bd:serviceParam wikibase:language "en". }
}
```

### Discover Available Properties

```sparql
SELECT DISTINCT ?prop
WHERE {
  ?s ?prop ?o .
  FILTER(STRSTARTS(STR(?prop), "https://climatekg.tibwiki.io/prop/direct/P"))
}
LIMIT 50
```

## Troubleshooting

### Query Returns Empty Results

- Check that you're using full URIs: `<https://climatekg.tibwiki.io/...>` instead of prefixed names
- Verify the property/item exists in your instance
- Try reducing LIMIT or removing filters

### Graph View Not Appearing

- Ensure the query returns two connected variables (e.g., `?item` and `?linkTo`)
- Add `#defaultView:Graph` as the first line
- Click the "Graph" button above the results table if needed

### Performance Issues

- Reduce the LIMIT value
- Add more specific FILTER conditions
- Focus on specific properties rather than querying all properties

## Example Items in ClimateKG

| ID | Label | Type |
|----|-------|------|
| Q114 | Oceans and Coastal Ecosystems and Their Services | Chapter |
| Q116 | Water | Chapter |
| Q117 | Food, Fibre and Other Ecosystem Products | Chapter |
| Q110 | Chapters | Type/Category |
| Q102 | Climate services | Topic |
| Q115 | Water security | Topic |

## See Also

- [Multi-Environment Workflow](multi-env-workflow.md) — Environment URLs and access
- [Wikidata SPARQL Query Help](https://www.wikidata.org/wiki/Wikidata:SPARQL_query_service/Wikidata_Query_Help) — General SPARQL guidance


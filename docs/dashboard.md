# Home page dashboard (count panels)

Six count panels as the second row of the Main Page (row 1 = the "ClimateKG is a knowledge graph for the IPCC's Sixth Assessment Report (AR6)" heading with the AR6 graph; row 3 = the three cards). `apply-dashboard-panels.py` inserts the block just before `<div class="climatekg-home-grid">`: **Chapters, Authors, Glossary terms, Acronyms, Images, IPCC words**. (Reports was removed on 2026-12-04; the seven reports are listed by title under "Policymakers" instead. "IPCC pages" was replaced by the word count the same day.) Five are live; **IPCC words is a stored number** that must be refreshed with a script (see below). Same idea as the CPS wiki (`https://cps.tibwiki.io/wiki/Main_Page`, repo `C:\gitlab\cps-deploy-1`, files `config/mediawiki/resources/cps-dashboard.{css,js}` and the hook in `config/mediawiki/Extensions.php`), adapted to ClimateKG.

| | |
|---|---|
| Panels from SPARQL | Chapters (`P1 = Q6`), Authors (`Q3998`), Glossary terms (`Q1` with a `P13` definition), Acronyms (`Q2087`) |
| Panels from the MediaWiki API | **Images**: files of type JPEG or PNG (`image/jpeg\|image/png`), counted live; **IPCC words**: words in the text of all pages of the `IPCC` namespace (id 3000), a stored number |
| Counts on LOCAL (2026-12-04) | Chapters 88, Authors 932, Glossary terms 919, Acronyms 1,910, Images 2,163 (556 JPEG + 1,607 PNG), **IPCC words 7,440,006** (99 pages). PROD gave the same for chapters, authors, glossary, acronyms and images, and the same 99 IPCC pages; the word count was run on LOCAL only |
| Each panel | the number plus a **Browse →** button: SPARQL panels open the rendered result list (Query UI `embed.html` view) at a short URL (`/r/<code>`, made with `action=shortenurl` the first time the button is hovered, focused or touched; the same query always gets the same code; falls back to the long result URL if shortening fails), Images opens `Special:MediaStatistics`, IPCC words opens `Special:AllPages` for the IPCC namespace. Hovering IPCC words shows how many pages were counted and when |
| Layout | 6 in a row from 1100 px, 3 per row from 600 px, 2 per row below |
| Verified | LOCAL: desktop Minerva, Vector 2022 and legacy Vector; mobile phone and tablet format (MobileFrontend) |
| Not done yet | DEV, TEST, PROD (see [Rolling out](#rolling-out)) |

## How it works

| Part | File | Role |
|---|---|---|
| Markup | [`docs/dashboard-panels.wikitext`](dashboard-panels.wikitext) | Six empty cards with fixed ids (`ckg-stat-chapters`, `ckg-stat-images`, ...). Plain wikitext, no `$wgRawHtml` needed |
| Styles | [`resources/dashboard/ckg-dashboard.css`](../resources/dashboard/ckg-dashboard.css) | Blue gradient cards; 2 / 3 / 6 columns by width; red when a count fails; pulses while loading. Also holds the `.ckg-button` style (see below) |
| Script | [`resources/dashboard/ckg-dashboard.js`](../resources/dashboard/ckg-dashboard.js) | One small `COUNT` SPARQL query per SPARQL panel (about 0.1-0.25 s each) a paged MediaWiki API count for Images, and a read of the stored word count for IPCC words; fills the number, adds the Browse link. DOM is built with `textContent` only |
| Loader | [`LocalSettings.dashboard.php`](../LocalSettings.dashboard.php) | Registers the two ResourceLoader modules and loads them **on the Main Page only**; passes the endpoint, Query UI address, concept-URI base and the IPCC namespace id (`NS_IPCC`) to the script as `mw.config` `wgClimateKGDashboard` |
| Mounts | `docker-compose.yml` (wikibase service) | `LocalSettings.dashboard.php` into `/config/LocalSettings.d/`, `resources/dashboard` into `/climatekg-resources/dashboard`. Because this is the base file, DEV, TEST and PROD get it too |
| Page content | [`scripts/apply-dashboard-panels.py`](../scripts/apply-dashboard-panels.py) | Puts the markup into the Main Page of an environment |
| LOCAL only | `wdqs-frontend-nginx.local.conf`, mounted by `docker-compose.override.yml` | One CORS header on the read-only SPARQL proxy (see below) |

### Where the numbers come from

The wiki and the Query UI are different origins on LOCAL (`:8080` and `:8081`) but one origin on DEV, TEST and PROD (`/` and `/query/`). The script therefore asks the loader for the right endpoint:

| Environment | SPARQL endpoint used by the script | Cross-origin? |
|---|---|---|
| LOCAL | `http://localhost:8081/proxy/sparql` | yes, so the LOCAL Query UI nginx sends `Access-Control-Allow-Origin: http://localhost:8080` |
| DEV / TEST / PROD | `/query/proxy/sparql` | no |

The concept-URI base (`https://<host>/entity/`, `.../prop/direct/`) is taken from `MW_WG_SERVER`, which every compose file already sets from `WIKIBASE_DOMAIN`. Nothing in the JavaScript or the wikitext contains a host name, so the same files serve every environment.

The CORS header is limited to the wiki origin, the proxy stays `GET/HEAD/OPTIONS` only, and a `POST` is still refused (`403`, checked). The script sends a plain `GET` with no custom headers, so the browser does not need a preflight request.

### The two wiki-content panels (Images, IPCC words)

These are wiki content, not graph data, so they come from the MediaWiki API of the same site (`/w/api.php`, same origin, so no CORS on any environment).

**Images** is counted live: `list=allimages&aimime=image/jpeg|image/png&aiprop=&ailimit=max`. One call accepts both types. SVG drawings (1 file) are not counted: 2,163 of the 2,164 files. Anonymous users get 500 per request, so the script follows the continuation (5 requests, about 1 s). It stops after 20 requests so it can never loop. If the count would exceed about 10,000 files, switch to the cached `meta=siteinfo&siprop=statistics` total instead. That total covers all file types and is not split by type.

**IPCC words** is a stored number, because it cannot be computed in the browser. The 99 pages hold about 61 MB of wikitext, and the renderer needs 0.4 to 3.6 s per large page. Instead [`scripts/count-ipcc-words.py`](../scripts/count-ipcc-words.py) reads every page, counts the words, and saves the result as the text of the wiki page `MediaWiki:Ckg-ipcc-words`, in the form `<words>|<date>|<pages>` (now `7440006|2026-12-04|99`). The dashboard reads that page (one small request) and shows the number; it shows `?` on a red card if the page does not exist yet.

```powershell
python scripts\count-ipcc-words.py --env local            # count and print, writes nothing (about 1-2 minutes)
python scripts\count-ipcc-words.py --env local --apply    # also stores the number in MediaWiki:Ckg-ipcc-words
```

`--env` is `local`, `dev`, `test` or `prod`. `--apply` needs the admin password from `.env` (never printed); DEV and TEST also need `WEB_BASIC_AUTH_*`.

**What counts as a word.** The same rule everywhere: pages of the IPCC namespace (redirects excluded, none exist today); the **rendered** page, so templates are expanded as a reader sees them; scripts, styles, hidden elements, citation markers such as `[12]` and edit links are left out; a word is a run of non-space characters that contains a letter or digit, so a lone `-`, `•` or `|` is not a word. Counts per page range from 234 words (`AR6/SYR`) to 166,433 (`AR6/SR15/Chapter-3`); the average is 75,151. For comparison, three sample pages (`AR6/SYR`, `AR6/WGII/Chapter-13`, `AR6/SR15/Chapter-3`) gave 254 / 91,679 / 180,765 words when split on whitespace in the raw wikitext, 259 / 88,264 / 177,444 on the rendered page with every whitespace-separated piece counted, and **234 / 81,475 / 166,433** with the rule above. The raw count is the highest because markup and template code count as words; the chosen rule is the lowest because it also drops citation markers and pieces with no letter or digit.

**It is a snapshot, not live.** The number does not change when pages are edited or imported. Re-run the script with `--apply` after IPCC pages change, and after each database promotion if the target's pages differ. A run that cannot render one page stops without writing, so a partial total is never stored. The panel's tooltip shows the page count and the date counted. Because it is stored page content, it travels with a database promotion; a promoted value is that of the source environment until you re-run the script on the target.

Also worth knowing: the images count is a **live** database count, whereas the four SPARQL panels follow the WDQS index. Special:MIMESearch accepts only one MIME type, which is why Browse for Images opens `Special:MediaStatistics` (it shows the JPEG and PNG totals and sizes).

### The four SPARQL queries

Each SPARQL panel runs one query of this shape (the host is the environment's concept URI):

```sparql
SELECT (COUNT(DISTINCT ?s) AS ?n) WHERE { ?s <https://climatekg.tibwiki.io/prop/direct/P1> <https://climatekg.tibwiki.io/entity/Q6> . }
```

Glossary terms add the definition: `?s <.../P1> <.../Q1> ; <.../P13> ?d .` Plain topic tags are also `Q1` (1,001 items in total) but have no `P13`, which is why the glossary count is 919, not 1,001.

Why separate small queries and not one: a single combined `GROUP BY` with `VALUES` returned no rows, a version that matched the host with `REGEX` took 12-25 s, and a `UNION` of counts worked but gives no per-panel failure handling. Explicit-host counts take about 0.1-0.25 s each.

## Other Main Page changes (2026-12-04, LOCAL)

**Link buttons.** The four links of the home page (`Learn more`, `Browse Full Text`, `Explore Projects`, `Access Data`) are buttons: solid blue (`#1e5f8e`), white bold text, 6 px radius, lighter blue on hover and focus, a visible keyboard focus outline. Markup in the Main Page wikitext, one per link:

```wikitext
<div class="ckg-button">[[IPCC:AR6|Browse Full Text]]</div>
```

The style (`.ckg-button`) lives in `ckg-dashboard.css`, which MediaWiki loads on the Main Page for every skin, so the buttons look the same in Minerva, Vector 2022 and legacy Vector (checked, at 1300 px and 420 px width; none overflows its card). The class works for any new button: wrap a link in `<div class="ckg-button">`. The earlier markup was `'''[[Page|Label]]'''` (bold text).

**Reports table.** Under "Policymakers" a plain wikitable lists the seven reports by title, each linking to its `IPCC:AR6/...` overview page (`WGI`, `WGII`, `WGIII`, `SYR`, `SR15`, `SRCCL`, `SROCC`). Source: [`docs/home-policymakers-reports.wikitext`](home-policymakers-reports.wikitext), placed between `<!-- home-reports:start -->` and `<!-- home-reports:end -->` in the Main Page.

Both changes are **page content plus one CSS block**: the Main Page text travels with a database promotion; the button style travels with the config-only deploy (it is in the repo CSS file). If the CSS is not deployed yet on a target, the buttons show as ordinary bold links, which still work.

## AR6 graph next to the heading

The Main Page intro ("ClimateKG is a knowledge graph for the IPCC's Sixth Assessment Report (AR6)") shows a small graph to its right (below the heading on screens narrower than 900 px). It is built by `buildHeroGraph()` in `ckg-dashboard.js` and styled by `.ckg-hero*` in `ckg-dashboard.css`.

- **What it shows:** one node per report (7) plus the series node `AR6`, each report linked to the series. A label on the graph reads `AR6 and its N reports`; N is counted live with a SPARQL `COUNT`, so it stays correct if reports are added.
- **Node names:** every report item has ONE English alias holding two names, `IPCC_AR6; IPCC_AR6_WGI`. The node shows only the part after `; IPCC_AR6_`, i.e. `WGI`, `WGII`, `WGIII`, `SYR`, `SR15`, `SRCCL`, `SROCC`. The series item (Q3) is shown with its alias `AR6`.
- **Query:** [`docs/sparql/ar6-reports-graph.rq`](sparql/ar6-reports-graph.rq) (LOCAL prefixes). The script builds the same query at run time from the host-specific entity/property URLs in `mw.config` (`wgClimateKGDashboard`: `entityBase`, `propBase`, `queryUi`), so it works unchanged on DEV/TEST/PROD.
- **Rendering:** an `<iframe>` of the Query UI `embed.html#<query>` (graph view), on LOCAL `http://localhost:8081`, on remotes `/query/embed.html`. A small "Open in Query Service" link below opens the full query. The graph does not need the six count panels (it works even if they are absent).
- **Rollout:** CSS/JS only, travels with the config-only deploy. No wiki content change is needed.

## ER model in the "Scientists" card

A simple entity-relationship diagram of the top-level items sits in the **Scientists** card, above the "Access Data" button. It shows only the eight top-level types: `WORK`, `REPORT_SERIES`, `REPORT`, `TEXT_DIVISION`, `CHAPTER`, `AUTHOR`, `GLOSSARY_TERM`, `ACRONYM` (QIDs Q2, Q3, Q4, Q5, Q6, Q3998, Q1, Q2087). Source of truth for the full model with all properties: the Data Bench ERM page (`https://tibhannover.github.io/ClimateKG-Data-Bench/research_data/data-xml-dtd/erm/erm-diagram.html`, files in `C:\git\Climate-KG-data\research_data\data-xml-dtd\erm`).

- **Mermaid source:** [`home-er-model.mmd`](home-er-model.mmd). Relations as in the Data Bench diagram: WORK contains REPORT_SERIES, REPORT_SERIES contains REPORT, REPORT contains TEXT_DIVISION, TEXT_DIVISION contains CHAPTER, REPORT has GLOSSARY_TERM and ACRONYM, CHAPTER is written by AUTHOR (the Data Bench draws "AUTHOR contributes to CHAPTER"; here it is many-to-many, as one author can write several chapters).
- **Why an SVG file and not live Mermaid:** MediaWiki here has no Mermaid extension, and loading a script from a CDN on the home page would be an external dependency. So the diagram is rendered once to [`home-er-model.svg`](home-er-model.svg) and uploaded as `File:ClimateKG-ER-model.svg`.
- **How it was rendered:** Mermaid 11, theme `neutral`, `fontSize: 14`, `htmlLabels: false` (plain SVG text; the default HTML labels use `foreignObject`, which MediaWiki rejects and the converters cannot draw), ER spacing `nodeSpacing: 10, rankSpacing: 20, minEntityWidth: 60, entityPadding: 5` so it is narrow enough (453 x 698) for the card. In the saved file the root element got an explicit `width="453" height="698"` (Mermaid writes `100%`, which MediaWiki cannot size) and the id was renamed to `ckg-er`.
- **On the page:** `<div class="ckg-er-model">[[File:ClimateKG-ER-model.svg|280px|center|alt=...|...]]</div>` between `<!-- home-er:start -->` and `<!-- home-er:end -->`, with a text alternative for screen readers.
- **To change it:** edit the `.mmd`, render again as above, then upload a new version of the file (Special:Upload on the file page, or `action=upload` with `ignorewarnings`). The page itself needs no edit.
- **Rollout:** page content plus an uploaded file, so it travels with a database promotion (the file with the images archive). Not part of the config-only deploy. On a target without the file the card shows a red file link.

### Native Mermaid version (primary, with SVG fallback)

The card shows a client-side Mermaid rendering with a "View full screen" link (overlay that fills the viewport, closes with Close or Esc, uses real browser full screen where available).

- **Page block:** [home-er-mermaid.wikitext](home-er-mermaid.wikitext) (between <!-- home-er-mermaid:start/end -->, applied with scripts/apply-home-er-mermaid.py): an empty #ckg-er-mermaid div plus the diagram source in a hidden <pre id="ckg-er-mermaid-src">. The SVG above stays in the page as the fallback: it is hidden only after Mermaid has rendered, so without JavaScript, or if Mermaid fails to load/render (e.g. an old mobile browser), the SVG shows. To go back to SVG-only, remove the `home-er-mermaid` block from the Main Page. MediaWiki turns the space before : into a no-break space, so `buildErMermaid()` in [ckg-dashboard.js](../resources/dashboard/ckg-dashboard.js) normalises it before rendering.
- **Self-hosted bundle:** 
esources/dashboard/mermaid.min.js (mermaid 11.17.2, MIT, 3.5 MB, licence in mermaid-LICENSE.txt), module `ext.climatekg.mermaid`. ResourceLoader's JS minifier corrupts this bundle (it breaks lines inside arrow functions), so [mermaid-boot.js](../resources/dashboard/mermaid-boot.js) gets the bundle text as a generated data file and runs it as a global script.
- **Loading:** only when the placeholder is within 400 px of the viewport (IntersectionObserver); theme neutral, `securityLevel: 'strict'`.
- **Needs** `docker restart wikibase` when first deployed (new module).
## Authors-by-country chart in the "Citizen Science Projects" card

A Plotly bar chart sits in the **Citizen Science Projects** card, above the "Explore Projects" button. It is the last chart of the Data Bench notebook `C:\git\Climate-KG-data\research_data\data-vis\gender-distribution-simple.ipynb` (section "Authors from India": 43 authors, 4.6% of 932 unique authors): the 15 countries with the most authors, India highlighted in orange, the others blue.

- **Data:** two live SPARQL queries from `ckg-dashboard.js` (`buildIndiaChart()`), the same logic as the notebook. Authors (P1 = Q3998) are counted once by ClimateKG Author ID (P20); the country is the citizenship (P24); the total is the number of distinct author IDs (932). The title and the share are computed, so they follow the data.
- **Differences from the notebook:** horizontal bars (largest on top) instead of vertical, so the 15 country names stay readable in a card only about 300 px wide; shorter two-line title; no mode bar. The notebook's colours (`#E07B39` India, `#5B8DB8` others) are kept.
- **Plotly.js is self-hosted:** `resources/dashboard/plotly-basic.min.js` (plotly.js-basic-dist-min 4.3.1, MIT, licence in `plotly-LICENSE.txt`, 1.2 MB) is registered as ResourceLoader module `ext.climatekg.plotly` in `LocalSettings.dashboard.php`. No CDN script is loaded (the notebook uses `include_plotlyjs='cdn'`). The module is only fetched when the Main Page has the placeholder `<div id="ckg-india-chart">`, and the browser caches it.
- **On the page:** between `<!-- home-chart:start -->` and `<!-- home-chart:end -->`: the placeholder `div` (with a no-JavaScript fallback text) and a one-line source note. The chart has an `aria-label` that states the numbers.
- **Rollout:** the JS, CSS, PHP and the Plotly file travel with the config-only deploy (the whole `resources/dashboard` folder is mounted). The placeholder is page content (Main Page), so it travels with a database promotion. Without the placeholder nothing is drawn and nothing is loaded. Public SPARQL proxy: GET only, so the charts' queries work on DEV/TEST/PROD the same way as the count panels.

## Speed (2026-12-04, LOCAL only so far)

- **SPARQL response cache (LOCAL).** `wdqs-frontend-nginx.local.conf` caches the home page's own queries for 5 minutes in the Query UI container (`proxy_cache`), and sends `Cache-Control: public, max-age=300` for them. Only requests carrying `&ckg=dash` are cached; `ckg-dashboard.js` adds that marker to every query it sends. The Query UI's own queries have no marker, so they are never cached (`X-Cache-Status: BYPASS`). Blazegraph ignores the extra parameter. POST is still 403. Measured: the author-by-country query went from about 0.2 s (MISS) to 0.03-0.05 s (HIT); a repeat visit within 5 minutes needs no SPARQL network request at all. Nginx variables in that file are written `${DOLLAR}name` because the image entrypoint runs `envsubst` over the template.
- **Remote hosts: not done yet.** DEV/TEST/PROD send `/query/proxy/sparql` from the host nginx straight to Blazegraph on `127.0.0.1:9999`, so the container cache does not apply there. The equivalent is a `proxy_cache` block in the host nginx site file (and in `scripts/deploy/deploy.sh`), on each host. Until then the `&ckg=dash` marker is harmless.
- **Plotly is loaded lazily.** The 1.2 MB module (about 400 KB gzipped) is only requested when the chart is within 400 px of the viewport (`IntersectionObserver` in `buildIndiaChart()`); on a phone it is not fetched until the user scrolls. The browser already caches it for 30 days (`max-age=2592000`).
- **A bar-only Plotly build was tried and rejected.** `plotly.js` 4.3.1 core + bar trace via esbuild: 1,155 KB (398 KB gzipped) against the stock basic bundle's 1,194 KB (399 KB gzipped), under 1% smaller, so the stock file stays.

## Rolling out

LOCAL is done: the code is in the repo and the LOCAL Main Page has the block (revision 11447, six panels). Nothing was changed on DEV, TEST or PROD.

1. Commit and push (`git push origin HEAD:master; git push github HEAD:master`).
2. Deploy the code with the config-only scripts, in order: `sync-local-to-newdev-config-only.ps1`, `migrate-newdev-to-newtest-config-only.ps1`, `migrate-newtest-to-newprod-config-only.ps1`. They pull, `up -d wikibase`, which recreates the container because the mounts changed, and restart it.
3. Put the markup on that environment's Main Page:

```powershell
python scripts\apply-dashboard-panels.py --env dev            # dry run
python scripts\apply-dashboard-panels.py --env dev --apply    # edit Main_Page
```

`--env` is `local`, `dev`, `test` or `prod`. The block is wrapped in `<!-- ckg-dashboard:start -->` and `<!-- ckg-dashboard:end -->`. A second run replaces only that block (and reports "already up to date" if nothing changed); the rest of the Main Page is not touched. The block is placed directly under `__NOTOC__`.

**After a DB promotion** (DEV -> TEST -> PROD) the Main Page block travels with the database, because it is page content, and it keeps working: it contains no host name. The JavaScript and CSS come from the repo and the container, not from the database. If a promotion ever overwrites the page with a copy that lacks the block, re-run the apply script.

## Things to know

- **It needs JavaScript.** Without it the cards stay at "..." (the note under the title says so).
- **A failed count** shows `?` and turns that card red; the other panels are independent.
- **Figure size.** The numbers on the cards are `1.6em` (about 26 px in Minerva, 22 px in Vector 2022). At the earlier `2em` the IPCC word count (7,440,006) did not fit the roughly 150 px Minerva cards when six sit in a row and wrapped onto two lines. At `1.6em` it needs 117 px and fits at every width from 1100 to 2560 px in both skins. A number of up to 88,888,888 (eight digits) would still fit in Minerva (132 px of 132 px available), and a nine-digit figure would wrap, at which point the size in `ckg-dashboard.css` (`.ckg-stat-value`) should be reduced again.
- **Four counts follow the SPARQL index (WDQS), not the database.** After an import, those cards show the new number only when the WDQS updater has loaded it. Images is a live database count; IPCC words is a stored snapshot (see above).
- **The Reports count was dropped** (it was 7). The seven reports are in the table under "Policymakers", so the number is visible there.
- **Stale script after a change:** ResourceLoader caches the module in the browser; hard-reload after editing `ckg-dashboard.js` (or add `?debug=true` for one load).
- **The type ids are fixed in the script** (`Q4`, `Q6`, `Q3998`, `Q1`, `Q2087`, property `P13`). They are the same on every environment today; if a promotion ever renumbers items, update `PANELS` in `ckg-dashboard.js`.
- **Old draft:** `docs/dashboard-page.wikitext` (a page `ClimateKG:Dashboard` with iframes, hard-coded to the DEV host) was never created on any wiki and is separate from this feature.
- **Discussion button:** unrelated; it is not shown to anonymous visitors in Minerva.

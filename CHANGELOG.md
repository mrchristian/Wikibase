# Changelog

All notable changes to this project will be documented in this file.

The format is based on Keep a Changelog, and this project follows semantic-style release notes where practical.

## [Unreleased]

### Added
- Minerva desktop view now has the UrlShortener "Get shortened URL" (short link + QR code) entry in the page-actions "More" menu, same as the mobile view: `SkinTemplateNavigation::Universal` hook in `LocalSettings.general.php`, guarded to the `minerva` skin.
- Query UI short links (query link, result link, embed) now use the wiki's own UrlShortener: new `local` provider patched into the WDQS frontend by `scripts/wdqs-frontend/patch-urlshortener.sh`; all `wdqs-custom-config*.json` set `"urlShortener": "local"`. See `docs/url-shortener.md` Step 6.
- Added `LICENCE` with GNU General Public License v3.0 text.
- Added `CHANGELOG.md` to track project changes.
- Added `LocalSettings.restrict-login.php` (mounted by `docker-compose.prod.yml` only): no self-registration, and login limited to `sysop`/`bureaucrat`/`interface-admin` via an AuthManager pre-authentication provider.
- Added `scripts/deploy/switch-git-remote.sh` to point a server's `/opt/wikibase` clone at TIB GitLab (read-only deploy key or token); old remote kept as `github`.
- Added `--env newdev` to `scripts/update-chapter-wiki-urls.py` (targets `dev-climatekg.tibwiki.io`; `--env dev` still targets the old DEV).
- Added `--env newtest` to `scripts/update-chapter-wiki-urls.py` (targets `test-climatekg.tibwiki.io`; password from `NEWTEST_MW_ADMIN_PASS` in `.env`, or prompted). Also works with `remove-stale-sitelink.py`.
- `get_password()` in `scripts/update-chapter-wiki-urls.py` now treats an empty `.env` value as missing and prompts instead of attempting an empty password.
- Added `scripts/remove-stale-sitelink.py` to remove a retired sitelink site id (e.g. `mywiki`) from item JSON via `wbeditentity`.

### Changed
- WDQS frontend config is now mounted at `/config/wdqs-frontend-config.json:ro` in `docker-compose.{dev,test,prod,import}.yml` (was `custom-config.json`, which the image entrypoint overwrote on every start); `Dockerfile.wdqs-frontend` bakes the LOCAL config at the same path. `LocalSettings.urlshortener.php` allows `localhost:8081` when `$wgServer` is localhost.
- `scripts/deploy/deploy.sh` `REPO_URL` now defaults to TIB GitLab (override with `REPO_URL=...`).
- `scripts/deploy/init-sitelinks.sh` is idempotent for duplicate `mywiki` sitelinks (`UPDATE IGNORE` + delete leftovers) and upserts the interwiki row.

### Deployed (new-DEV, 2026-10-29)
- new-DEV (`dev-climatekg.tibwiki.io`) upgraded to MW 1.46.2 with OpenSearch/CirrusSearch; WDQS reloaded (~141.7k triples); P5 URLs on `tibwiki.io`.
- Lesson: removing the `mywiki` row from `sites` leaves `mywiki` in item JSON; `Special:EntityData` then prints PHP warnings into the Turtle output and the wdqs-updater gives up on that item (`RDF parsing error`). Fix: re-register the site temporarily (`importSites`), run `remove-stale-sitelink.py`, rerun `wikibase-sitelinks-init`. Check before TEST/PROD: `SELECT` pages in ns 120 whose text contains `"mywiki"`.
- Lesson: an auto-created plain `mywiki_content` index blocks `UpdateSearchIndexConfig --startOver`; delete it first and build the Cirrus index before any API edits.
- Lesson: keep `wdqs-updater` stopped until the WDQS reload finishes; the updater only retries a failed entity on a new edit.
- Docs (`docs/multi-env-workflow.md`, `docs/hetzner-deploy-guide.md`) now describe TIB GitLab as the source of truth, GitHub as a backup mirror.

### Deployed (new-PROD, 2026-11-11)
- new-PROD (`climatekg.tibwiki.io`, `climatekg21.service.tib.eu`) upgraded to MW 1.46.2 with OpenSearch/CirrusSearch, brought to parity with new-DEV/new-TEST. Verified: WDQS 141,714 triples / 88 chapters, stale `mywiki` sitelink (Q128) removed first, CirrusSearch content 4,101 + general 2,188 = 6,289 pages, P5 on 88 chapters on `tibwiki.io`, public SPARQL POST update returns 403, all containers healthy, `wdqs-updater` running.
- Added `--env newprod` to `scripts/update-chapter-wiki-urls.py` (password from `NEWPROD_MW_ADMIN_PASS` in `.env`, or prompted). Added `temp-mywiki-sites.newprod.xml`.
- Basic Auth removed from PROD nginx (2026-11-11); the site is now public. `/query/proxy/sparql` still rejects POST (403). `deploy-prod-new.sh` (Basic Auth off) now matches the real state.
- Login and account creation restricted on PROD (2026-11-11) via `LocalSettings.restrict-login.php`, mounted by `docker-compose.prod.yml` at `/config/LocalSettings.d/`. No self-registration; only `sysop`/`bureaucrat`/`interface-admin` can log in (existing accounts: `Admin` and `Laura`, both admins). Anonymous reading unchanged. Tested locally (admin login passes, non-admin refused, anonymous account creation denied).
  - To reverse: on the server in `/opt/wikibase`, delete the `LocalSettings.restrict-login.php` mount line from `docker-compose.prod.yml` (or `git revert` the commit `1c16eca`), then `sudo docker compose -f docker-compose.yml -f docker-compose.prod.yml up -d wikibase`. Do not edit the file in place and leave the mount: a PHP error in it takes the whole site down.
  - To let another group log in: add it to `$ckgLoginAllowedGroups` in `LocalSettings.restrict-login.php`, commit, pull, and recreate `wikibase` as above.
  - Lock-out recovery: if no admin can log in, remove the mount as above, or add a user to `sysop` with `php maintenance/run.php createAndPromote <name> <password> --sysop` inside the `wikibase` container.
- Lesson: the temp `mywiki` site row can vanish if `wikibase-sitelinks-init` runs first; re-import it before removing the sitelink.
- Lesson: `wbgetentities`/edit calls can drop connections (`RemoteDisconnected`) while services restart; the P5 script is idempotent, so re-run it.

### Deployed (new-TEST, 2026-10-30)
- new-TEST (`test-climatekg.tibwiki.io`, `climatekg11.test.service.tib.eu`) restored and upgraded to WBS 8 / MW 1.46.2, brought to parity with new-DEV. Verified: WDQS 3,956 items / 30 properties / 88 chapters, Q128 loaded without `mywiki`, CirrusSearch index built (content 4,101 + general 2,188 = 6,289 pages), P5 on 88 chapters on `tibwiki.io`, public SPARQL POST update returns 403, job backlog drained (except `enotifNotify`).
- Lesson: new-TEST's admin password is the server's own `/opt/wikibase/.env` `MW_ADMIN_PASS` (the migration resets it), not the DEV one. Keep it in the workstation `.env` as `NEWTEST_MW_ADMIN_PASS`; `TEST_MW_ADMIN_PASS` is the legacy TEST server.
- Lesson: a cloned server has no `.env`; it is not in git and must be recreated.
- Lesson: re-registering `mywiki` for `remove-stale-sitelink.py` only works if the temporary site's group is in `siteLinkGroups` (`climatekg-wiki`); with group `mywiki` the API answers `Unknown site`. Edit `<group>` in the temporary XML before `importSites`, then restart `wikibase` (APCu site cache), then run the script, then rerun `wikibase-sitelinks-init`.
- Lesson: a one-off WDQS fill must bypass the image entrypoint: `docker compose run --rm --no-deps --entrypoint sh wdqs-updater -c 'cd /wdqs && ./runUpdate.sh -h http://wdqs:9999 -- --wikibaseUrl http://wikibase --conceptUri "$WIKIBASE_CONCEPT_URI" --entityNamespaces 120,122 --idrange 1-<maxQ>'`. With the default entrypoint `sh -c` fails silently (`can't cd to /nonexistent`) and a wrapper script can still report success. `--idrange` takes numbers only (items); properties need `--ids P1,P2,...`.
- Lesson: WDQS keeps a bare `wikibase:timestamp` triple for ids that no longer exist, so subject counts overstate the data. Count with `?s schema:version ?v` instead.

### Security
- Moved OpenSearch ports 9200/9600 from `docker-compose.yml` to `docker-compose.override.yml` (local only) so DEV/TEST/PROD do not publish an unauthenticated OpenSearch on all interfaces.
- Fixed: the public `/query/proxy/sparql` endpoint accepted SPARQL Update (POST `update=...`) behind Basic Auth only, so anyone with the login could modify WDQS. `scripts/deploy/deploy.sh` and `docs/hetzner-deploy-guide.md` now add `limit_except GET HEAD OPTIONS { deny all; }` to that nginx location. Already-deployed hosts need the same line added to `/etc/nginx/sites-available/wikibase` by hand (new-DEV and new-TEST: applied and verified, POST returns 403; PROD pending). Found 2026-10-29 on new-DEV; a test triple (`<urn:x:a> <urn:x:b> <urn:x:c>`) was inserted and removed.
- `wdqs-frontend-nginx.conf`: the Query UI container's `/proxy/sparql` is now read-only too (same `limit_except`).
- LOCAL: `docker-compose.override.yml` publishes Blazegraph `9999` on `127.0.0.1` only (was all interfaces). Direct writes on `localhost:9999` remain possible from the local machine (the workbench needs POST).
- Known: OpenSearch `9200`/`9600` in `docker-compose.override.yml` are still published on all interfaces (LOCAL only).

## [2026-10-28]

### Fixed
- Local `wikibase-wdqs-updater` crash loop ("RDF store reports the last update time is before the minimum safe poll time"). Wiped the local `wdqs_data` volume and reloaded WDQS from a fresh `dumpRdf.php` export (3,986 entities, 141,715 triples, concept URI `http://localhost:8080`). The updater now starts from the dump timestamp and polls normally.

### Changed
- `docs/mw-update-checklist.md`: SPARQL check now points to `http://localhost:9999/bigdata/namespace/wdq/sparql` (the root URL returns 404 by design); added a local graph query to the Query UI check.

### Verified (LOCAL, mw1.46.2)
- All containers healthy with 0 restarts; MariaDB 10.11.19; OpenSearch cluster green (3 indices green).
- Wiki pages, custom namespaces (IPCC 3000, Item 120, Property 122, EntitySchema 640) and full-text/entity search respond correctly.
- All SPARQL queries from `docs/sparql-api-tests-and-graph-queries.md` return data on localhost when the base URI is changed to `http://localhost:8080`.

### Known issues
- DEV/TEST/PROD (mw1.45) have not yet been updated or tested with the OpenSearch/mw1.46.2 changes; DEV update planned next.
- `docs/sparql-api-tests-and-graph-queries.md` queries use `prod-climatekg.semanticclimate.org` URIs; each environment needs its own base URI.
- No scripted WDQS wipe/reload exists yet; the local reload was run manually.

## [2026-10-27]

### Added
- Added `opensearch` service (`wikibase/opensearch:os1.3.20`, ports 9200/9600, `opensearch_data` volume) to `docker-compose.yml`.
- Installed Elastica, CirrusSearch, WikibaseCirrusSearch and MobileFrontend in `Dockerfile.wikibase`.
- Added `scripts/deploy/ensure-localsettings-d.sh` bootstrap entrypoint so project `LocalSettings.d` drop-ins load under the mw1.46 config layout.
- Added `.gitattributes` forcing LF line endings for `*.sh` and `Dockerfile*`.

### Changed
- Upgraded local Wikibase images from `mw1.45.0` to `mw1.46.2` (`Dockerfile.wikibase`, `docker-compose.yml`, `docker-compose.base-image.yml`).
- LocalSettings drop-ins now mounted at `/config/LocalSettings.d/` (loaded via `MW_CONFIG_FILE`/`InstanceSettings.php`).
- `LocalSettings.general.php`: CirrusSearch enabled as search backend (`opensearch:9200`, index base name `mywiki`); extension loading guarded on `extension.json`; default skin set to Minerva with MobileFrontend.
- `LocalSettings.namespaces.php`: IPCC (3000), Item (120) and Property (122) now searched by default alongside Main. Changing this requires rebuilding the Cirrus indices (`UpdateSearchIndexConfig --startOver` then `ForceSearchIndex`).
- `scripts/deploy/init-sitelinks.sh` now uses `MW_CONFIG_FILE` so `$wgServer` is set under mw1.46 (fixes `wikibase-sitelinks-init` failure).
- README refocused to TIB-first DevOps deployment workflow.
- Added TIB infrastructure ASCII schematic at the top of README.
- Main workflow emphasized as DEV -> TEST -> PROD.
- IMPORT documented as a disconnected clean sandbox for import tests.
- Added local experimental loop documentation (CLEAN -> EXPERIMENTAL -> approve/rollback).

### Known issues
- `wikibase-wdqs-updater` crash-looped locally (RDF store last update time is before the minimum safe poll time); resolved 2026-10-28.
- DEV/TEST/PROD (mw1.45) have not yet been updated or tested with the OpenSearch/mw1.46.2 changes.

### Infrastructure
- Primary git remote switched to TIB GitLab deployment repository.
- GitHub remote retained as backup mirror.

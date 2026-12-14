# Multi-Environment Workflow — ClimateKG Wikibase

> **Documentation hierarchy**
> | Doc | Role |
> |---|---|
> | **`docs/multi-env-workflow.md`** (this file) | **Master reference** — how to operate all environments, run scripts, promote content |
> | `devops-plan.md` | Planning log — itemised task list, design decisions, build rationale |
> | `docs/deployment-protocol.md` | Historical deployment log; server registry |
> | `docs/new-tib-machines-provisioning-plan.md` | Parallel rollout plan for the new TIB environments and cutover strategy |
> | `docs/hetzner-deploy-guide.md` | One-time server provisioning on Hetzner |
> | `docs/server-admin.md` | Server resource management — disk, Docker logs, maintenance |
> | `docs/sync-guide.md` | Background reference — sync strategy options (context only) |
> | `docs/p5-url-update-guide.md` | P5 (Wiki URL) update — applying canonical URLs to Chapter items across all environments |
> | `docs/url-shortener.md` | URLShortener + QR setup (LOCAL first), optional WDQS Query UI short links, reusable pattern for other Wikibase instances |
> | `scripts/deploy/switch-git-remote.sh` | Points a server clone's `origin` at TIB GitLab — see §3 |
> | `docs/temporary-web-password-protection.md` | Temporary web access gate (Basic Auth) for DEV/TEST/PROD, including rollback |
> | Sync scripts — see §4 | [`sync-local-to-dev.ps1`](../scripts/legacy/sync/sync-local-to-dev.ps1) · [`sync-local-to-test.ps1`](../scripts/legacy/sync/sync-local-to-test.ps1) · [`sync-dev-to-test.ps1`](../scripts/legacy/sync/sync-dev-to-test.ps1) · [`sync-dev-to-prod.ps1`](../scripts/legacy/sync/sync-dev-to-prod.ps1) · [`sync-test-to-prod.ps1`](../scripts/legacy/sync/sync-test-to-prod.ps1) · [`pull-from-dev.ps1`](../scripts/legacy/sync/pull-from-dev.ps1) |
> | Experimental workflow — see §11 | [`experimental-import-workflow.ps1`](../scripts/experimental-import-workflow.ps1) |
> | Backup scripts — see §12 | [`backup-local-db.ps1`](../scripts/backup/backup-local-db.ps1) |
> | Verification script — see §10 | [`verify-env-sync.ps1`](../scripts/verify-env-sync.ps1) |
> | WDQS maintenance — see §13 | [`wdqs-reindex-prod.ps1`](../scripts/wdqs-reindex-prod.ps1) |
> | Patching & component versions — see §14 | Host OS / nginx CVE checks, container refresh, per-environment rollout order |
> | Deploy scripts — see §6 | [`deploy.sh`](../scripts/deploy/deploy.sh) · [`deploy-dev.sh`](../scripts/deploy/deploy-dev.sh) · [`deploy-test.sh`](../scripts/deploy/deploy-test.sh) · [`deploy-prod.sh`](../scripts/deploy/deploy-prod.sh) |

This document is the master reference for the 4-tier Docker DevOps workflow.

> **Patch status (2026-09-09)**
> A sitelinks safety patch has been applied in `scripts/deploy/init-sitelinks.sh` to prevent remote environments (DEV/TEST/PROD) from keeping `localhost` URLs if a LOCAL `sites.xml` import is run accidentally.
> The patch uses `MW_WG_SERVER` to set the correct remote domain/protocol and now writes environment-aware interwiki URLs.
> Runtime repair has also been applied on DEV by re-running `wikibase-sitelinks-init` with `docker-compose.dev.yml` and restarting `wikibase`.
> Temporary host-level Basic Auth protection for DEV/TEST/PROD was also applied; see `docs/temporary-web-password-protection.md`.

---

## Current Setup Diagram (as of 2026-10-01)

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                  CLIMATEKG CURRENT INFRASTRUCTURE (PARALLEL ROLLOUT)          │
└─────────────────────────────────────────────────────────────────────────────┘

LEGACY ENVIRONMENTS (still live, unchanged for now):
┌──────────────┐        ┌──────────────┐        ┌──────────────┐
│ OLD DEV      │        │ OLD TEST     │        │ OLD PROD     │
│ semanticclim.│        │ semanticclim.│        │ semanticclim.│
│ DB + files   │        │ DB + files   │        │ public site  │
└──────┬───────┘        └──────┬───────┘        └──────┬───────┘
       │                        │                        │
       │                        │                        │
       └────────────────────────┼────────────────────────┘
                                │
                                ▼
                    [validation / migration window]

NEW TIB ENVIRONMENTS (parallel validation / cutover target):
┌──────────────┐   ┌──────────────┐   ┌──────────────┐   ┌──────────────┐
│ new-IMPORT   │   │ new-DEV      │   │ new-TEST     │   │ new-PROD     │
│ import-...   │   │ dev-...      │   │ test-...     │   │ climatekg... │
│ sandbox/db   │   │ migrated     │   │ validated    │   │ production   │
│              │   │ data         │   │ data         │   │ target       │
└──────┬───────┘   └──────┬───────┘   └──────┬───────┘   └──────┬───────┘
       │                   │                   │                   │
       │                   │                   │                   │
       └───────────────────┼───────────────────┼───────────────────┘
                           │
                           ▼
                new tibwiki.io domains (parallel to legacy domains)

CONTROL PLANE / WORKSTATION:
┌─────────────────────────────────────────────────────────────────────────────┐
│ Windows workstation / repo                                                         │
│ - runs sync / validation / migration scripts                                     │
│ - compares old vs new environments during staged rollout                          │
└─────────────────────────────────────────────────────────────────────────────┘

ROLL-OUT MODEL:
old DEV/TEST/PROD  ──────► keep running as live legacy systems
       │
       └───── migrate / validate / compare ──────► new-DEV → new-TEST → new-PROD
                                                    │
                                                    └────► new-IMPORT is sandbox
```

> This is the current operating model: old environments remain in service while the new TIB stack is validated in parallel. The legacy workflow diagram below remains as the historical operating model and the canonical script/command set for the existing live environments.

---

## Workflow Diagram

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                          CLIMATEKG DEVOPS WORKFLOW                          │
└─────────────────────────────────────────────────────────────────────────────┘

CODE/CONFIG FLOW (via TIB GitLab; GitHub = backup mirror):
┌──────────────┐
│   LOCAL      │  1. Make changes, commit
│ (workstation)│  2. Push to origin (TIB GitLab) and github (mirror)
└──────┬───────┘
       │ push
       ↓
┌──────────────┐
│ TIB GitLab   │  Master branch = source of truth
│   master     │  (git.tib.eu/OSL/climate-knowledge-graph/climatekg-deploy)
└──┬───┬───┬───┘
   │   │   │ git pull (manual on each server)
   ↓   ↓   ↓
┌──────┐ ┌──────┐ ┌──────┐
│ DEV  │ │ TEST │ │ PROD │  Redeploy with docker compose up -d --build
└──────┘ └──────┘ └──────┘

DATABASE/CONTENT FLOW (via sync scripts):
┌──────────────┐                    ┌──────────────┐
│   LOCAL      │◄───pull-from-dev───│     DEV      │  DEV = DB source of truth
│ (workstation)│                    │ (178...88)   │  Content edited here
└──────┬───────┘                    └──────┬───────┘
       │                                   │
       │ sync-local-to-test                │ sync-dev-to-test
       │ (staging from local)              │ (standard promotion)
       │                                   │
       ↓                                   ↓
   ┌──────────────┐                  ┌──────────────┐
   │    TEST      │──────────────────│    TEST      │
   │ (46...24)    │  (same target)   │ (46...24)    │
   └──────────────┘                  └──────┬───────┘
                                            │
                                            │ sync-dev-to-prod  (or sync-test-to-prod)
                                            │
                                            ↓
                                       ┌──────────────┐
                                       │    PROD      │  Public instance
                                       │ (178...174)  │
                                       └──────────────┘

EXPERIMENTAL WORKFLOW (LOCAL only):
┌─────────────────────────────────────────────────────┐
│  LOCAL DATABASE STATES                              │
│                                                     │
│  ┌─────────────┐          start (snapshot)          │
│  │   CLEAN     │─────────────────────────┐          │
│  │ (DEV sync)  │                         │          │
│  └─────┬───────┘                         ↓          │
│        ↑                          ┌──────────────┐  │
│        │                          │EXPERIMENTAL  │  │
│        │                          │ (+ imports)  │  │
│        │                          └──────┬───────┘  │
│        │                                 │          │
│        │ rollback                        │ approve  │
│        └─────────────────────────────────┘          │
│                                                     │
│  sync (pull-from-dev) only allowed when CLEAN       │
└─────────────────────────────────────────────────────┘

SERVICES & PORTS:
LOCAL:     8080 (wiki) | 8081 (query UI) | 9999 (SPARQL)
REMOTE:    443/HTTPS for all services (wiki at /, query at /query/)
```

---

## Command Cheat Sheet

Quick reference for operators. Run from `C:\Wikibase`. Full details: §4 (sync), §11 (experiments), §12 (backups).

### Start / Stop LOCAL (prerequisite before any sync/experiment)

```powershell
# 1. Make sure Docker Desktop (Windows) is running first — start it from the Start Menu if not.
# 2. Bring up the local stack (auto-loads docker-compose.override.yml):
docker compose up -d

# 3. Confirm all 5 containers are healthy:
docker compose ps

# 4. Load the wiki to review changes before promoting:
#    http://localhost:8080

# 5. When finished for the session, stop the local stack:
docker compose down
```

### Safe Local Update + Auto-Rollback

Use the safe local deployment helper before upgrading the Wikibase application suite or pulling new Docker config. It records the current commit, backs up the live MariaDB, rebuilds the local custom images with `docker compose build --pull`, restarts the stack, and automatically restores the previous Git state plus the database if the site does not return healthy.

```powershell
# Preview only: show what would happen without making a change
.\scripts\deploy\safe-local-update.ps1 -WhatIf

# Safe update against the local Docker Desktop stack
.\scripts\deploy\safe-local-update.ps1

# Override the default check URL if needed
.\scripts\deploy\safe-local-update.ps1 -HealthUrl "http://localhost:8080/wiki/Main_Page"
```

> The script refuses to proceed if the working tree is dirty, backs up the database to `backups\safe-update-<timestamp>\`, rebuilds the custom local images with the freshest base layers, and restores the last Git commit plus the SQL backup if the health check fails.

### Push / Pull Between Environments (one pair at a time)

```powershell
# LOCAL -> DEV   (promote local content; DEV is DB source of truth; type PROMOTE)
.\scripts\legacy\sync\sync-local-to-dev.ps1
.\scripts\legacy\sync\sync-local-to-dev.ps1 -DbOnly

# LOCAL -> DEV   (config/CSS only; no DB or uploads/images)
.\scripts\legacy\sync\sync-local-to-dev-config-only.ps1

# LOCAL -> TEST  (stage local content directly on TEST)
.\scripts\legacy\sync\sync-local-to-test.ps1
.\scripts\legacy\sync\sync-local-to-test.ps1 -DbOnly

# DEV -> TEST    (standard promotion)
.\scripts\legacy\sync\sync-dev-to-test.ps1
.\scripts\legacy\sync\sync-dev-to-test.ps1 -DbOnly

# DEV -> TEST    (config/CSS only; no DB or uploads/images)
.\scripts\legacy\sync\sync-dev-to-test-config-only.ps1

# DEV -> PROD    (DB; type PROMOTE)
.\scripts\legacy\sync\sync-dev-to-prod.ps1

# DEV -> PROD    (uploads/images only; type PROMOTE)
.\scripts\legacy\sync\sync-dev-to-prod-files.ps1

# TEST -> PROD   (DB; type PROMOTE)
.\scripts\legacy\sync\sync-test-to-prod.ps1
.\scripts\legacy\sync\sync-test-to-prod.ps1 -IncludeImages

# TEST -> PROD   (config/CSS only; no DB or uploads/images)
.\scripts\legacy\sync\sync-test-to-prod-config-only.ps1

# DEV -> LOCAL   (pull DEV DB down for local testing)
.\scripts\legacy\sync\pull-from-dev.ps1
.\scripts\legacy\sync\pull-from-dev.ps1 -IncludeImages

# Verify all environments are in sync with DEV
.\scripts\verify-env-sync.ps1
```

> Use the config-only variants only when you are intentionally avoiding database and upload changes. They are safe when the update is limited to repo-based config, PHP, CSS, or MediaWiki settings, but they do not carry over content/state from the source environment.


### New TIB Machines (parallel validation / staged cutover)

```powershell
# Deploy the new TIB hosts during the parallel validation window.
# These are temporary wrappers and are kept separate from the legacy old-host scripts.
ssh <new-import-host> "cd /opt/wikibase && bash scripts/deploy/deploy-import.sh"
ssh <new-dev-host>    "cd /opt/wikibase && bash scripts/deploy/deploy-dev-new.sh"
ssh <new-test-host>   "cd /opt/wikibase && bash scripts/deploy/deploy-test-new.sh"
ssh <new-prod-host>   "cd /opt/wikibase && bash scripts/deploy/deploy-prod-new.sh"

# Validate the new stack side-by-side with the legacy stack.
.\scripts\verify-env-sync.ps1

# LOCAL -> new-DEV (current workstation state; not old DEV migration)
.\scripts\sync\sync-local-to-newdev.ps1
.\scripts\sync\sync-local-to-newdev-config-only.ps1

# Historical one-off migration from the legacy old DEV box (kept for audit / traceability)
.\scripts\legacy\sync\migrate-olddev-to-newdev.ps1
.\scripts\legacy\sync\migrate-olddev-to-newdev.ps1 -DbOnly

# new-DEV -> new-TEST -> new-PROD (promotion chain)
.\scripts\sync\migrate-newdev-to-newtest.ps1
.\scripts\sync\migrate-newtest-to-newprod.ps1

# Repo-only config/CSS updates for the new TIB machines (no DB / no images).
.\scripts\sync\migrate-newdev-to-newtest-config-only.ps1
.\scripts\sync\migrate-newtest-to-newprod-config-only.ps1

# External checks against the new tibwiki.io domains.
curl -I https://import-climatekg.tibwiki.io/wiki/Main_Page
curl -I https://dev-climatekg.tibwiki.io/wiki/Main_Page
curl -I https://test-climatekg.tibwiki.io/wiki/Main_Page
curl -I https://climatekg.tibwiki.io/wiki/Main_Page
```

#### Config-only scripts for the new TIB hosts: what they do and don't do

`sync-local-to-newdev-config-only.ps1`, `migrate-newdev-to-newtest-config-only.ps1` and `migrate-newtest-to-newprod-config-only.ps1` (type `APPLY` to confirm). Run them in order DEV -> TEST -> PROD, **after committing and pushing** (`git push origin HEAD:master; git push github HEAD:master`); the servers only see pushed commits.

Steps on the target host (since 2026-12-03):
1. Back up and stash known local edits (`.env`, `LocalSettings*.php`, `wdqs-custom-config*.json`, `sites.*.xml`, `docker-compose*.yml`), then `git pull --ff-only`.
2. `build wikibase wdqs-frontend` -- **rebuilds the images**. A restart alone is not enough when the `Dockerfile` changes (new extensions) or the Query UI patch changes.
3. `up -d`, restart `wikibase-sitelinks-init`, restart `wikibase`, then `php maintenance/run.php update --quick` (creates tables for newly added extensions, e.g. `urlshortcodes`).
4. Verify: HTTP 200 locally and externally, `urlshortener:loaded`, and `skin:skin-minerva`.

The remote block runs with `set -e`: a failed build/up/update now makes the script stop with an error instead of reporting success on the old image. Expect a few minutes per run because of the image build.

What config-only does **not** carry over (needs a DB sync or a manual redo per environment):
- Wiki pages and system messages: `MediaWiki:Common.css`, `ClimateKG:About`, Imprint / Accessibility / Data protection pages, Main Page content.
- Per-user preferences, e.g. a saved skin; a user who chose Vector keeps Vector.
- Host-level things: nginx config, Basic Auth, firewall (see §14).
- The Main Page **dashboard count panels** (Reports, Chapters, Authors, Glossary terms, Acronyms): the code and the module mounts travel with the config-only scripts, but the panel markup is page content. Put it on an environment with `python scripts\apply-dashboard-panels.py --env <local|dev|test|prod> --apply` (dry run without `--apply`). See `docs/dashboard.md`.
- The Query UI **Examples** list: it is the wiki page `Project:SPARQL/examples` of each environment, and the chapter example contains that environment's host. Publish or refresh it with `python scripts\sparql-env-queries.py --publish --env <local|dev|test|prod> --apply` (dry run without `--apply`), also after a DB promotion. See `docs/query/chapter-context.md`.

Settings that live in the repo and so *do* travel with config-only:
- `$wgDefaultSkin = 'minerva'` on every environment (`LocalSettings.general.php`).
- **Meta description** (2026-12-04, `LocalSettings.general.php`, `BeforePageDisplay` hook): MediaWiki sends none by default. Main Page gets a fixed site summary; other existing pages in view mode get `<page title> - <site summary>`; Special pages and non-view actions get none; pages that already have one (Wikibase item pages use the item description) are left alone. It also adds `og:title`, `og:description`, `og:site_name`, `og:type` and `twitter:card` for link previews. To change the wording edit `$site` in that hook. A restart of the `wikibase` container loads it. Page text is not used, so IPCC chapter pages share the same summary after their title.
- UrlShortener: extension clone in `Dockerfile.wikibase`, `LocalSettings.urlshortener.php` (guarded by `file_exists` on `extension.json`), `/r/<code>` redirect (`php/urlshortener-apache.conf`, baked into the image), `"urlShortener": "local"` in `wdqs-custom-config*.json` (patch baked into the `wdqs-frontend` image). See `docs/url-shortener.md`.

> **Lesson (2026-12-03):** TEST failed with "UrlShortener configuration error ... filemtime(): stat failed ... extension.json" because the config-only script pulled `LocalSettings.urlshortener.php` and restarted, but the running image had no extension. Any change to `Dockerfile.wikibase`, `Dockerfile.wdqs-frontend` or `php/*.conf` requires the rebuild step; the scripts now do it and the guard keeps the wiki up if it is ever skipped.

### Local Experiments (sandbox for imports/testing)

```powershell
.\scripts\experimental-import-workflow.ps1 status    # CLEAN or EXPERIMENTAL?
.\scripts\experimental-import-workflow.ps1 start      # snapshot, begin experiment
# ...run your import scripts...
.\scripts\experimental-import-workflow.ps1 approve    # keep changes as new clean base
.\scripts\experimental-import-workflow.ps1 rollback   # discard, restore clean base
.\scripts\experimental-import-workflow.ps1 sync       # pull fresh DEV data (CLEAN state only)
```

### Local Backups

```powershell
.\scripts\backup\backup-local-db.ps1   # dumps local DB to backups\mw_db_<timestamp>.sql
```

### Special Post-Sync Fixups (instance-specific URLs)

Each environment (LOCAL/DEV/TEST/PROD) has its own domain, so URLs baked into the DB from the source environment can be wrong on the target. Standard sync scripts fix the first item automatically — the other two are only needed if URLs still look wrong or after a manual/out-of-band import.

```powershell
# 1. Sitelinks (site_domain/protocol) — AUTOMATIC in all sync-*.ps1 / pull-from-dev.ps1 scripts.
#    They restart wikibase-sitelinks-init, which re-runs init-sitelinks.sh and rewrites
#    site_domain/site_protocol from that environment's MW_WG_SERVER. No manual step needed.
#    Manual re-run if ever required (run ON the target server):
docker compose -f docker-compose.yml -f docker-compose.<env>.yml restart wikibase-sitelinks-init

# 2. P5 "Wiki URL" on Chapter items — NOT automatic; run manually if links point to the
#    wrong domain (e.g. after a raw/manual sites.xml import outside the sync scripts).
#    Replace --env with the environment you just synced INTO (local, dev, test, or prod).
#    Always preview with --dry-run first, then re-run without it to apply.
#
#    Example - fixing DEV after a LOCAL -> DEV sync:
python scripts\update-chapter-wiki-urls.py --env dev --dry-run   # preview: shows old -> new URLs, changes nothing
python scripts\update-chapter-wiki-urls.py --env dev             # apply: writes the new URLs

#    Same pattern for the other environments:
python scripts\update-chapter-wiki-urls.py --env test --dry-run
python scripts\update-chapter-wiki-urls.py --env test
python scripts\update-chapter-wiki-urls.py --env prod --dry-run
python scripts\update-chapter-wiki-urls.py --env prod
#    (DEV/TEST/PROD are behind Nginx Basic Auth - credentials are picked up
#    automatically from .env, see docs/temporary-web-password-protection.md)

# 3. Sanity check after any sync/import
.\scripts\verify-env-sync.ps1
```
> See §7 for the per-environment `sites.xml` / `wdqs-custom-config.json` files, and [`docs/p5-url-update-guide.md`](p5-url-update-guide.md) for full P5 details.

---

## 1. Environment Overview

| Env   | Server IP        | Domain                                   | Purpose                                      |
|-------|-----------------|------------------------------------------|----------------------------------------------|
| LOCAL | workstation     | localhost:8080                           | Config development; experimental data imports (with snapshot/rollback) |
| DEV   | climatekg01.develop.service.tib.eu | dev-climatekg.tibwiki.io        | Live content editing; source of truth for DB |
| TEST  | climatekg11.test.service.tib.eu    | test-climatekg.tibwiki.io       | Staging; validating DB + code before PROD    |
| PROD  | climatekg21.service.tib.eu         | climatekg.tibwiki.io            | Public production instance                   |

### Port Configuration

| Service       | LOCAL Port | Remote (DEV/TEST/PROD) |
|---------------|------------|------------------------|
| Wiki          | 8080       | 443 (HTTPS)            |
| Query UI      | 8081       | 443 (HTTPS at /query/) |
| WDQS/SPARQL   | 9999       | 443 (HTTPS at /query/proxy/sparql) |

**LOCAL URLs:**
- Wiki: http://localhost:8080
- Query UI: http://localhost:8081
- SPARQL: http://localhost:9999

**Remote URLs (example for DEV):**
- Wiki: https://dev-climatekg.tibwiki.io
- Query UI: https://dev-climatekg.tibwiki.io/query/
- SPARQL: https://dev-climatekg.tibwiki.io/query/proxy/sparql

---

## 2. Source of Truth

| What          | Where                        | Notes                                                      |
|---------------|------------------------------|------------------------------------------------------------|
| Code / config | TIB GitLab `master` branch   | Pushed from LOCAL (GitHub is a backup mirror); new TIB servers `git pull` from TIB `origin` on demand |
| Database      | DEV server                   | Content is edited on DEV, then promoted upward             |

---

## 3. Git Workflow (Code Changes)

```
LOCAL  →  push to TIB GitLab master (+ GitHub mirror)  →  manual git pull on each server  →  redeploy
```

| Remote | Role | URL |
|---|---|---|
| `origin` (LOCAL) | Source of truth (TIB GitLab) | `git@git.tib.eu:OSL/climate-knowledge-graph/climatekg-deploy.git` |
| `github` (LOCAL) | Backup mirror | `https://github.com/mrchristian/Wikibase.git` |

1. **LOCAL**: Make configuration changes (compose files, LocalSettings, etc.) and commit.
2. Push to both remotes (the servers must be able to see the commit, so always push before deploying):
   ```powershell
   git push origin HEAD:master; git push github HEAD:master
   ```
3. SSH to each **new TIB server** (`worthingtons`, sudo required) and pull from TIB:
   ```sh
   cd /opt/wikibase
   sudo git pull --ff-only
   sudo docker compose -f docker-compose.yml -f docker-compose.<env>.yml up -d --build
   ```

#### One-off: point a server clone at TIB git

New TIB servers were originally cloned from GitHub. Switch each one's `origin` to TIB GitLab with [`scripts/deploy/switch-git-remote.sh`](../scripts/deploy/switch-git-remote.sh) (run on the server, as root):

```sh
cd /opt/wikibase
sudo git pull --ff-only                              # make sure the script is present
sudo bash scripts/deploy/switch-git-remote.sh        # SSH deploy key (default)
sudo bash scripts/deploy/switch-git-remote.sh <url>  # or an HTTPS URL carrying a read-only deploy token
```

- If no deploy key exists, the script generates `/root/.ssh/id_ed25519_ckg_deploy`, prints the public key and exits (code 2). Add it in GitLab as a **read-only deploy key**, then re-run.
- It verifies read access before changing anything, keeps the old remote as `github`, sets the upstream, and does **not** pull.
- `scripts/deploy/deploy.sh` now defaults `REPO_URL` to the TIB SSH URL (override with `REPO_URL=...`). A fresh box needs the deploy key before its first clone.

> Legacy tibwiki.io servers are retired from active operations. Use only tibwiki.io targets.

---

## 4. DB Promotion Flow (Content Changes)

Content is edited on DEV and flows upward, or LOCAL can push directly to TEST for staging:

```
LOCAL  →  TEST  (immediate staging from local)
DEV    →  TEST  →  PROD  (standard promotion path)
```

### LOCAL → DEV  (push local DB + files + LocalSettings to DEV)

> **Use case**: promoting content created or bulk-imported locally (e.g. a data import tested via the experimental workflow) back to DEV as the new source of truth.

```powershell
# Full sync (DB + images + git pull + container restart):
.\scripts\legacy\sync\sync-local-to-dev.ps1

# DB + git pull + restart only (skip images — faster when only data changed):
.\scripts\legacy\sync\sync-local-to-dev.ps1 -DbOnly
```
> Script: [scripts/legacy/sync/sync-local-to-dev.ps1](../scripts/legacy/sync/sync-local-to-dev.ps1)
> **Note**: requires typing `PROMOTE` at the confirmation prompt — DEV is the DB source of truth.

Required entries in `C:\Wikibase\.env`:
```
DEV_DB_PASS=<dev-mariadb-password>
DEV_MW_ADMIN_PASS=<dev-mediawiki-admin-password>
```

### LOCAL → TEST  (push local DB + files + LocalSettings to TEST)

```powershell
# Full sync (DB + images + git pull + container restart):
.\scripts\legacy\sync\sync-local-to-test.ps1

# DB + git pull + restart only (skip images):
.\scripts\legacy\sync\sync-local-to-test.ps1 -DbOnly
```
> Script: [scripts/legacy/sync/sync-local-to-test.ps1](../scripts/legacy/sync/sync-local-to-test.ps1)

Covers: database dump (395 MB, `--result-file` pattern), uploads/images (unless `-DbOnly`), `git pull` of LocalSettings on TEST, Admin password reset to `TEST_MW_ADMIN_PASS`, cache flush, `run.php update`, container restart.

Required entries in `C:\Wikibase\.env`:
```
TEST_DB_PASS=<test-mariadb-password>
TEST_MW_ADMIN_PASS=<test-mediawiki-admin-password>
```

### DEV → TEST

```powershell
# Full sync (DB + images)
.\scripts\legacy\sync\sync-dev-to-test.ps1

# DB only (skip uploads/images sync)
.\scripts\legacy\sync\sync-dev-to-test.ps1 -DbOnly
```
> Script: [scripts/legacy/sync/sync-dev-to-test.ps1](../scripts/legacy/sync/sync-dev-to-test.ps1)

### DEV → PROD  (DB)

```powershell
.\scripts\legacy\sync\sync-dev-to-prod.ps1
```
> Script: [scripts/legacy/sync/sync-dev-to-prod.ps1](../scripts/legacy/sync/sync-dev-to-prod.ps1)
> **Note**: requires typing `PROMOTE` at the confirmation prompt to prevent accidental overwrites.

### TEST → PROD  (DB)

> **Use case**: promoting staged content directly from TEST to PROD when TEST is the validated source (e.g. after a bulk import was reviewed on TEST).

```powershell
# DB only
.\scripts\legacy\sync\sync-test-to-prod.ps1

# DB + uploaded images (wikibase_images volume)
.\scripts\legacy\sync\sync-test-to-prod.ps1 -IncludeImages
```
> Script: [scripts/legacy/sync/sync-test-to-prod.ps1](../scripts/legacy/sync/sync-test-to-prod.ps1)
> **Note**: requires typing `PROMOTE` at the confirmation prompt to prevent accidental overwrites.
> `-IncludeImages` tars `/var/www/html/images` (excluding `thumb/`) from the TEST container,
> stages it via this Windows machine, copies it into the PROD container and extracts it,
> then fixes `www-data` ownership and clears stale thumbnails.

Required entries in `C:\Wikibase\.env`:
```
TEST_DB_PASS=<test-mariadb-password>
PROD_DB_PASS=<prod-mariadb-password>
PROD_MW_ADMIN_PASS=<prod-mediawiki-admin-password>
```

### DEV → PROD  (uploads/images only)

```powershell
.\scripts\legacy\sync\sync-dev-to-prod-files.ps1
```
> Script: [scripts/legacy/sync/sync-dev-to-prod-files.ps1](../scripts/legacy/sync/sync-dev-to-prod-files.ps1)
> **Note**: also requires `PROMOTE` confirmation.

### DEV → LOCAL  (pull DEV DB to LOCAL for testing)

```powershell
# DB only
.\scripts\legacy\sync\pull-from-dev.ps1

# DB + uploaded images (wikibase_images volume)
.\scripts\legacy\sync\pull-from-dev.ps1 -IncludeImages
```
> Script: [scripts/legacy/sync/pull-from-dev.ps1](../scripts/legacy/sync/pull-from-dev.ps1)
> `-IncludeImages` tars `/var/www/html/images` (excluding `thumb/`) from the DEV container, SCPs it to local,
> then serves it via a temporary Python HTTP server so the local container can fetch it with `curl`
> (avoids the `docker cp` large-file pipe crash on Windows Docker Desktop).
> Requires `python` on PATH when using `-IncludeImages`.

---

## 5. Compose Commands Quick Reference

### LOCAL

```powershell
# Auto-loads docker-compose.override.yml
# Exposes: 8080 (wiki), 9999 (SPARQL), 8081 (query UI)
docker compose up -d
```

### DEV  (on climatekg01.develop.service.tib.eu)

```sh
docker compose -f docker-compose.yml -f docker-compose.dev.yml up -d
```

### TEST  (on climatekg11.test.service.tib.eu)

```sh
docker compose -f docker-compose.yml -f docker-compose.test.yml up -d
```

### PROD  (on climatekg21.service.tib.eu)

```sh
docker compose -f docker-compose.yml -f docker-compose.prod.yml up -d
```

---

## 6. Full Server Build (fresh Ubuntu OS)

Run once from LOCAL to bootstrap a brand-new server:

```sh
# DEV
cat scripts/deploy/deploy-dev.sh scripts/deploy/deploy.sh | ssh worthingtons@climatekg01.develop.service.tib.eu 'sudo bash -s'

# TEST
cat scripts/deploy/deploy-test.sh scripts/deploy/deploy.sh | ssh worthingtons@climatekg11.test.service.tib.eu 'sudo bash -s'

# PROD
cat scripts/deploy/deploy-prod.sh scripts/deploy/deploy.sh | ssh worthingtons@climatekg21.service.tib.eu 'sudo bash -s'
```

Scripts: [deploy.sh](../scripts/deploy/deploy.sh) · [deploy-dev.sh](../scripts/deploy/deploy-dev.sh) · [deploy-test.sh](../scripts/deploy/deploy-test.sh) · [deploy-prod.sh](../scripts/deploy/deploy-prod.sh)

> **Why `cat ... | ssh 'bash -s'` and not `ssh 'bash -s' < wrapper.sh`?**
> When a single script is piped to `bash -s`, `BASH_SOURCE[0]` is empty so the wrapper cannot locate `deploy.sh` on the remote server (it hasn't been cloned yet). Concatenating both files into the pipe means `deploy.sh` content flows inline immediately after the wrapper sets its variables.

Each deploy script:
1. Updates the OS and installs Docker and Nginx
2. Clones the repo to `/opt/wikibase`
3. Creates `/opt/wikibase/.env` from the matching env template with auto-generated passwords
4. Configures Nginx reverse proxy for that domain
5. Configures UFW firewall (ports 22 and 80 for externally terminated TLS)
6. Starts the Docker stack
7. Skips Certbot because TLS is terminated by the external TIB proxy

---

## 7. Compose & Config Files per Environment

| File                           | Used by         |
|--------------------------------|-----------------|
| `docker-compose.yml`           | All envs (base) |
| `docker-compose.override.yml`  | LOCAL (auto)    |
| `docker-compose.dev.yml`       | DEV             |
| `docker-compose.test.yml`      | TEST            |
| `docker-compose.prod.yml`      | PROD            |
| `sites.xml`                    | LOCAL sitelinks |
| `sites.dev.xml`                | DEV sitelinks   |
| `sites.test.xml`               | TEST sitelinks  |
| `sites.prod.xml`               | PROD sitelinks  |
| `wdqs-custom-config.json`      | LOCAL query UI  |
| `wdqs-custom-config.dev.json`  | DEV query UI    |
| `wdqs-custom-config.test.json` | TEST query UI   |
| `wdqs-custom-config.prod.json` | PROD query UI   |
| `.env.dev.template`            | DEV .env seed   |
| `.env.test.template`           | TEST .env seed  |
| `.env.production`              | PROD .env seed  |

---

## 8. SSH Key Setup (Windows — one-time)

SSH key setup instructions are stored in `.ssh-setup.md` (gitignored for security).

Quick summary:
1. Generate key: `ssh-keygen -t ed25519 -f C:\Users\<user>\.ssh\id_wikibase_sync -N ""`
2. Copy public key to all servers
3. Enable SSH agent and add key

See `.ssh-setup.md` in the repository root for complete instructions.

---

## 9. .env Password Variables

Add these to `C:\Wikibase\.env` (gitignored) so sync scripts can read them non-interactively:

```
DEV_DB_PASS=<dev-mariadb-password>
TEST_DB_PASS=<test-mariadb-password>
PROD_DB_PASS=<prod-mariadb-password>
```

The actual passwords are stored in `/opt/wikibase/.env` on each server (printed once during initial deploy).

---

## 10. Verification Checklist

### Quick cross-environment sync check

Run [`verify-env-sync.ps1`](../scripts/verify-env-sync.ps1) from `C:\Wikibase` to compare LOCAL, DEV, TEST, and PROD against DEV as the DB source of truth:

```powershell
.\scripts\verify-env-sync.ps1

# Skip LOCAL when it is being used for experimental work
.\scripts\verify-env-sync.ps1 -ExcludeLocal
```

The script checks:
- Wiki responds
- Query UI responds
- SPARQL responds
- `MAX(rc_timestamp)` from `recentchanges`
- Chapter count in SPARQL for `P1=Q6` (expected: 88)
- Whether `Q128` is present in SPARQL

Treat an environment as fully in sync only when its DB timestamp, chapter count, and `Q128` SPARQL status all match DEV.

After deploying or syncing an environment, verify:

**For LOCAL (localhost):**
- [ ] Wiki responds at http://localhost:8080/wiki/Main_Page (200 OK)
- [ ] Query UI responds at http://localhost:8081 (200 OK)
- [ ] SPARQL endpoint responds at http://localhost:9999/bigdata/namespace/wdq/sparql (200 OK)
- [ ] All 5 containers healthy: `docker compose ps` → all `healthy` or `running`
- [ ] Sitelinks: visit http://localhost:8080/wiki/Special:Sites — `climatekg-wiki` registered

**For remote environments (DEV/TEST/PROD):**
- [ ] Wiki responds at `https://<domain>/wiki/Main_Page` (200 OK)
- [ ] Query UI responds at `https://<domain>/query/` (200 OK)
- [ ] SPARQL endpoint responds at `https://<domain>/query/proxy/sparql` (200 OK)
- [ ] All 5 containers healthy: `docker compose ps` → all `healthy` or `running`
- [ ] Sitelinks: visit `Special:Sites` — `climatekg-wiki` registered with correct domain URLs
- [ ] SSL certificate valid (green padlock in browser)

---

## 11. Experimental Import Workflow (LOCAL)

When testing new data imports or reviewing Wikibase items before committing to production, use the experimental workflow to safely test changes without affecting your clean LOCAL database.

### Workflow States

Your LOCAL database can be in one of two states:

| State | Description | Actions Available |
|-------|-------------|-------------------|
| **CLEAN** | Pure DEV data or approved experiments | Start new experiment, sync from DEV |
| **EXPERIMENTAL** | Has unapproved experimental changes | Review → approve or rollback |

### Basic Workflow

**1. Check current state:**
```powershell
.\scripts\experimental-import-workflow.ps1 status
```

**2. Start an experiment:**
```powershell
# Creates snapshot of current CLEAN state
.\scripts\experimental-import-workflow.ps1 start
```

**3. Run your experimental imports:**
```powershell
# Your import scripts here
.\scripts\import\your-import-script.ps1
```

**4. Review at http://localhost:8080**

**5. Decide:**

**If approved:**
```powershell
.\scripts\experimental-import-workflow.ps1 approve
# Experimental changes become the new clean base
```

**If rejected:**
```powershell
.\scripts\experimental-import-workflow.ps1 rollback
# Discards all experimental changes, restores clean base
```

### Syncing from DEV

**Pull fresh DEV data (only when CLEAN):**
```powershell
.\scripts\experimental-import-workflow.ps1 sync
# Wrapper around pull-from-dev.ps1 with state tracking
```

> **Important**: Cannot sync from DEV while in EXPERIMENTAL state. Must approve or rollback first.

### Common Scenarios

**Scenario 1: Simple experiment**
```powershell
.\scripts\experimental-import-workflow.ps1 start
.\scripts\import\my-import.ps1
# Review in browser
.\scripts\experimental-import-workflow.ps1 approve
```

**Scenario 2: Failed experiment, try again**
```powershell
.\scripts\experimental-import-workflow.ps1 start
.\scripts\import\my-import.ps1
# Data looks wrong
.\scripts\experimental-import-workflow.ps1 rollback
# Fix your import script
.\scripts\experimental-import-workflow.ps1 start
.\scripts\import\my-import.ps1
# Now it looks good
.\scripts\experimental-import-workflow.ps1 approve
```

**Scenario 3: Need fresh DEV data mid-experiment**
```powershell
.\scripts\experimental-import-workflow.ps1 start
.\scripts\import\my-import.ps1
# Wait, DEV was updated with new content I need
.\scripts\experimental-import-workflow.ps1 rollback
.\scripts\experimental-import-workflow.ps1 sync
# Now re-run experiment on fresh DEV base
.\scripts\experimental-import-workflow.ps1 start
.\scripts\import\my-import.ps1
.\scripts\experimental-import-workflow.ps1 approve
```

### Key Rules

1. **Only sync from DEV when CLEAN** — Never pull DEV updates while mid-experiment
2. **Always snapshot before experiments** — Use `start` to create a rollback point
3. **Approve or rollback before syncing** — Finish one experiment before starting another
4. **Track your state** — Use `status` to see where you are

### State Management

State is tracked in `C:\Wikibase\backups\.workflow_state.json`:
- Current workflow state (CLEAN or EXPERIMENTAL)
- Last DEV sync timestamp
- Last state change timestamp

Snapshots are stored in `C:\Wikibase\backups\`:
- `experimental_snapshot.sql` — Active rollback point
- `approved_experiment_YYYYMMDD_HHMMSS.sql` — Archived approved snapshots

---

## 12. Backup Strategy

### Taking a local backup

Run [`backup-local-db.ps1`](../scripts/backup/backup-local-db.ps1) from `C:\Wikibase` to dump the local MariaDB database to a timestamped `.sql` file in `C:\Wikibase\backups\`:

```powershell
.\scripts\backup\backup-local-db.ps1
```

Outputs `mw_db_YYYYMMDD_HHMMSS.sql`.

### What is already covered

| Asset | How it is backed up |
|-------|---------------------|
| Config / scripts / docs | TIB GitLab (`climatekg-deploy` `master`), mirrored to GitHub (`mrchristian/Wikibase`) — push to both after every change |
| Database (authoritative) | DEV server — Hetzner infrastructure; supplemented by SQL dumps in `C:\Wikibase\backups\` |
| Database (point-in-time) | [`backup-local-db.ps1`](../scripts/backup/backup-local-db.ps1) and `pull-from-dev.ps1` write timestamped `.sql` files to `C:\Wikibase\backups\` |
| Experimental snapshots | `C:\Wikibase\backups\approved_experiment_*.sql` (created by experimental workflow) |

### Gitignored items that need separate backup

The following are excluded from the git repo (TIB GitLab and the GitHub mirror) and must be backed up independently:

| Item | Why gitignored | Recommended backup |
|------|---------------|--------------------|
| `C:\Wikibase\.env` | Contains passwords | Store key/value pairs in a password manager (Bitwarden, KeePass, etc.) |
| `C:\Wikibase\backups\*.sql` | Large binary files | Enable cloud sync on `C:\Wikibase\backups\` (e.g. OneDrive) |
| Uploads / images | Large binaries | DEV server is authoritative; `sync-local-to-dev.ps1` keeps DEV current |
| `data-import/` | Large data files | Keep source files in their own repo or cloud storage |
| `.ssh-setup.md` | Security | Copy to password manager or encrypted notes |

### Minimum backup checklist

- [ ] All config changes pushed to TIB GitLab and the GitHub mirror (`git push origin HEAD:master; git push github HEAD:master`)
- [ ] `C:\Wikibase\.env` passwords recorded in password manager
- [ ] `C:\Wikibase\backups\` folder synced to cloud storage (OneDrive or equivalent)
- [ ] SSH key `C:\Users\<user>\.ssh\id_wikibase_sync` backed up securely (or regeneratable — pub key is on servers)

---

## 13. WDQS Maintenance

### Full re-index (SPARQL index out of date)

Use when the SPARQL/Query UI is returning stale or missing results that don't match the Wikibase database — for example after a database restore, or when the wdqs-updater has fallen too far behind and incremental updates are no longer catching up.

```powershell
.\scripts\wdqs-reindex-prod.ps1
```

> Script: [scripts/wdqs-reindex-prod.ps1](../scripts/wdqs-reindex-prod.ps1)
> Type `REINDEX` at the confirmation prompt.

**What it does:**
1. Stops `wdqs-updater` (incremental updater)
2. Stops `wdqs` (Blazegraph)
3. Deletes the Blazegraph journal file from the `wdqs_data` Docker volume
4. Restarts `wdqs` with a fresh empty journal
5. Waits for `wdqs` to become healthy (up to 5 minutes)
6. Restarts `wdqs-updater` — with no stored timestamp it loads **all items from scratch**

> **Downtime**: WDQS/SPARQL is unavailable during the re-index. Expect **10–30+ minutes** depending on item count.

**Monitor progress:**
```sh
ssh -i C:\Users\<user>\.ssh\id_wikibase_sync worthingtons@climatekg21.service.tib.eu 'sudo docker logs -f wikibase-wdqs-updater'
```

**Verify complete:**
- Query UI responds at https://climatekg.tibwiki.io/query/
- SPARQL returns results at https://climatekg.tibwiki.io/query/proxy/sparql

### Partial fill on a new TIB host (database restored, WDQS incomplete)

Use when `recentchanges` is too short for the updater to catch up (e.g. new-TEST after a DB migration), so the wipe-and-restart procedure above is not suitable. Run on the server in `/opt/wikibase`, with `C="sudo docker compose -f docker-compose.yml -f docker-compose.<env>.yml"`:

```sh
$C stop wdqs-updater
# items: --idrange takes plain numbers up to the highest Q id
$C run -T --rm --no-deps --entrypoint sh wdqs-updater -c 'cd /wdqs && ./runUpdate.sh -h http://wdqs:9999 -- --wikibaseUrl http://wikibase --conceptUri "$WIKIBASE_CONCEPT_URI" --entityNamespaces 120,122 --idrange 1-<maxQ>'
# properties (and single items): --ids with an explicit list
IDS=$(seq -s, -f 'P%g' 1 60)
$C run --rm --no-deps -e IDS="$IDS" --entrypoint sh wdqs-updater -c 'cd /wdqs && ./runUpdate.sh -h http://wdqs:9999 -- --wikibaseUrl http://wikibase --conceptUri "$WIKIBASE_CONCEPT_URI" --entityNamespaces 120,122 --ids "$IDS"'
$C up -d wdqs-updater
```

> `--entrypoint sh` is required: with the image's default entrypoint, `sh -c "cd /wdqs ..."` fails with `can't cd to /nonexistent` and does nothing.

Count real entities with `schema:version` (ids that no longer exist keep a bare `wikibase:timestamp` triple):

```sparql
SELECT (COUNT(DISTINCT ?s) AS ?n) WHERE { ?s <http://schema.org/version> ?v . FILTER(REGEX(STR(?s),"/entity/Q[0-9]+$")) }
```

### Stale `mywiki` sitelink on an item

An item whose JSON still contains the retired `mywiki` sitelink breaks `Special:EntityData` (PHP warnings in the output) and the updater skips it. Fix from the workstation:

1. On the server, set `<group>` in `temp-mywiki-sites.xml` to `climatekg-wiki` (inside the container copy) and run `php maintenance/run.php importSites <file>`, then restart `wikibase`.
2. `python scripts\remove-stale-sitelink.py --env <env> --site mywiki <Qid> --dry-run`, then without `--dry-run`.
3. Restart `wikibase-sitelinks-init` so the `sites` table is normalised again, then reload the item into WDQS with `--ids <Qid>`.

---

## 14. Patching & Component Versions

What runs where, how to check it, and the procedure used for the 2026-11-22 refresh of LOCAL -> DEV -> TEST -> PROD. Run all remote commands on the server in `/opt/wikibase`, with `DC="sudo docker compose -f docker-compose.yml -f docker-compose.<env>.yml"`.

### 14.1 Components and who patches them

| Component | Where it lives | Patched by | Check version |
|---|---|---|---|
| Host OS, kernel, Docker, **host nginx** | each TIB server (Debian 13 trixie) | `apt` on the host (reboot for kernel) | `dpkg -l nginx`, `uname -r`, `sudo docker version` |
| nginx reverse proxy (port 80, Basic Auth on DEV/TEST) | host | Debian security package | `dpkg -l nginx` (the binary is in `/usr/sbin`, not on a user's `PATH`: use `sudo nginx -v`) |
| MediaWiki + Wikibase + Apache + PHP | `wikibase` container (`wikibase-climatekg`, built on `wikibase/wikibase:mw1.46.2`) | rebuild image (`build --pull`) | `api.php?action=query&meta=siteinfo`, `docker exec wikibase php -v` |
| Query UI nginx | `wikibase-wdqs-frontend` container (built on `wikibase/wdqs-frontend:2`) | rebuild image (`build --pull`) | `docker exec wikibase-wdqs-frontend nginx -v` |
| Blazegraph, OpenSearch, MariaDB | `wdqs`, `wdqs-updater`, `opensearch`, `mariadb` containers | pull a newer image tag | `docker images` |
| TLS termination (and any HTTP/2) | **TIB reverse proxy in front of the hosts** | TIB, not us | ask TIB |

The containers do **not** share anything with the host: patching host nginx does not touch the frontend container's nginx, and vice versa. Containers are only updated by rebuilding or pulling images, never by `apt` on the host.

### 14.2 Checking a CVE against our nginx (example: CVE-2026-123007)

CVE-2026-123007 (HTTP/2 flow-control memory corruption) lists nginx 1.9.5-1.31.8 as vulnerable and 1.30.7 / 1.31.9 as fixed. Debian does not move to those versions: it **backports** the fix, so a 1.26.3 host can be safe. Check three things:

1. **Host package** is at or above the fixed Debian version. Source: `https://security-tracker.debian.org/tracker/<CVE-ID>`. For this CVE, trixie is fixed in `nginx 1.26.3-3+deb13u11` (DSA-6642-1); `deb13u9` and `deb13u10` are vulnerable.
   ```sh
   dpkg -l nginx nginx-common | awk '/^ii/ {print $2, $3}'
   zcat /usr/share/doc/nginx/changelog.Debian.gz | grep -n <CVE-ID>   # patch listed = backported
   ```
2. **The running process uses that package**: it was started after the upgrade (`ps -o lstart -C nginx`; `ls -l /proc/<master-pid>/exe` must not say `(deleted)`). Restart nginx if not.
3. **Is the vulnerable feature reachable?** Our host config only has `listen 80;` (no `http2`, no TLS), and HTTP/2 is terminated by the TIB proxy upstream of us:
   ```sh
   sudo nginx -T | grep -n -E 'listen|http2'
   ```

The frontend container ships its own nginx (1.30.7 at the time of writing, a fixed upstream release); `build --pull` is what refreshes it. Container ports 8080/8081/9999 are bound to `127.0.0.1` only, so everything external goes through the host nginx.

> The TIB reverse proxy is outside our control; ask TIB which nginx version it runs.

### 14.3 Procedure per environment

Order: **LOCAL -> DEV -> TEST -> PROD**. Verify each before moving to the next. A one-off refresh on LOCAL can use [`safe-local-update.ps1`](../scripts/deploy/safe-local-update.ps1) (§Safe Local Update).

**1. Preflight (read-only)** on the server:
```sh
git status --short; git log --oneline -1          # sudo; note stashes: git stash list (do NOT drop)
df -h /                                            # need ~2 GB free for the dump + image rebuild
sudo docker ps -a; sudo docker volume ls           # all 6 volumes must exist
dpkg -l nginx | awk '/^ii/ {print $3}'; systemctl is-active nginx; systemctl is-enabled nginx
[ -f /var/run/reboot-required ] && echo REBOOT REQUIRED
sudo nginx -t                                      # config must pass before it is ever started
```

**2. OS patching + reboot** (containers may be stopped or running; `restart: unless-stopped` brings running ones back):
```sh
sudo apt update && sudo apt upgrade -y
dpkg -l nginx | awk '/^ii/ {print $3}'             # must be the fixed version
sudo reboot
```
If `unattended-upgrades` holds the apt lock, wait and retry. Do not run several rapid SSH connections right after a reboot (the server may refuse with `kex_exchange_identification`; wait ~20 s).

**3. Backup first** (MariaDB only, nothing else needs to be running):
```sh
$DC up -d mariadb
TS=$(date +%Y%m%d_%H%M%S)
sudo docker exec wikibase-mariadb sh -c 'mysqldump -u"$MYSQL_USER" -p"$MYSQL_PASSWORD" --single-transaction --databases "$MYSQL_DATABASE" --result-file=/tmp/pre-update.sql'
sudo docker cp wikibase-mariadb:/tmp/pre-update.sql ~/<env>_pre_upgrade_$TS.sql
sudo docker exec wikibase-mariadb rm -f /tmp/pre-update.sql
ls -l ~/<env>_pre_upgrade_$TS.sql                  # ~900 MB; 0 bytes = failed, STOP
tail -c 200 ~/<env>_pre_upgrade_$TS.sql | grep 'Dump completed'
sudo docker tag wikibase-climatekg:latest wikibase-climatekg:pre-update-$TS    # rollback image
```
Never redirect mysqldump with `>` from Windows PowerShell (UTF-16 corruption); always `--result-file` inside the container.

**4. Deploy**
```sh
sudo git pull --ff-only
$DC build --pull
$DC up -d --no-build
```
`build --pull` pulls fresh base layers for the two custom images (`wikibase-climatekg`, `wikibase-wdqs-frontend-custom`). It does **not** retag `wikibase/wikibase:mw1.46.2`, which `wikibase-sitelinks-init` uses; refresh that with `sudo docker pull wikibase/wikibase:mw1.46.2`.

**5. Verify**
```sh
$DC ps                                                                  # all healthy
sudo docker exec wikibase php maintenance/run.php update --quick | tail -3    # nothing pending
curl -s -o /dev/null -w '%{http_code}\n' http://localhost:8080/wiki/Main_Page
sudo docker logs wikibase --since 15m 2>&1 | grep -c -E 'Fatal|Exception'    # 0
```
Then compare before/after counts (pages, images, items in namespace 120, users) and check WDQS against the database:
```sparql
# chapters: expect 88 (host-independent, works on every environment)
SELECT (COUNT(DISTINCT ?s) AS ?n) WHERE { ?s ?p ?o . FILTER(REGEX(STR(?p),"/prop/direct/P1$") && REGEX(STR(?o),"/entity/Q6$")) }
```
Do not count chapters with a hard-coded `http://localhost:8080/...` prefix on remote hosts: their concept URI is `https://<env>-climatekg.tibwiki.io`, so it returns 0. Entities with `schema:version` include properties (items in the database + 30 properties).

If the stack was stopped for days, check the `recentchanges` window: entity edits after the WDQS updater's last position need a partial fill (§13); if there are none, no reindex is needed.

**6. Make it reachable.** After the stack is healthy, the host nginx may be `inactive` and `disabled` (it was on all three hosts). Back up `/etc/nginx/sites-available/wikibase`, run `sudo nginx -t`, then:
```sh
sudo systemctl enable --now nginx
```
Common fault: a hand-applied SPARQL write-block patch applied twice gives `"limit_except" directive is duplicate` and `nginx -t` fails; remove the duplicated line and re-test before starting.

Checks after starting (Host header test locally, then from outside):

| Check | DEV / TEST | PROD |
|---|---|---|
| `GET /wiki/Main_Page`, `/query/` without credentials | 401 (Basic Auth) | 200 |
| same, with the Basic Auth login (`WEB_BASIC_AUTH_*` in `.env`) | 200 | n/a |
| `POST /query/proxy/sparql` (`update=x`) | **403** | **403** |
| anonymous rights (`meta=userinfo&uiprop=rights`) | read only | read only, no `createaccount` / `edit` |

**7. PROD only: the login restriction.** [`LocalSettings.restrict-login.php`](../LocalSettings.restrict-login.php) is mounted in `docker-compose.prod.yml`. After every PROD deploy confirm it is active: `Special:CreateAccount` shows "you do not have permission" for a logged-out visitor, the `ClimateKGAdminOnlyLogin` pre-auth provider is registered, and the user count is unchanged. Rollback of the restriction = remove the mount line and `up -d wikibase`.

### 14.4 Rollback

```sh
sudo docker tag wikibase-climatekg:pre-update-<TS> wikibase-climatekg:latest
$DC up -d --no-build
# only if the database itself was damaged: restore ~/<env>_pre_upgrade_<TS>.sql via docker cp + mysql source inside the container
```
Packages are not rolled back; fix forward. `update.php` is additive, so an image rollback normally needs no database restore.

### 14.5 Housekeeping after a rollout

- Remove the unused `wikibase/wikibase:mw1.45.0` image (2.9 GB) and, after a few days, the dump files in the home directory of each host.
- Keep the git stashes on the servers (`git stash list`); do not `git stash drop` without checking them.
- Basic Auth credentials for DEV/TEST are still hard-coded in the deploy scripts and should be rotated and moved to `.env`.
- If you used the Git Bash SSH agent from the workstation, stop it: `SSH_AUTH_SOCK=/tmp/ckg-agent.sock ssh-agent -k`.

### 14.6 Rollout log

| Date | Change | Environments |
|---|---|---|
| 2026-11-22 | Containers rebuilt on refreshed `mw1.46.2` (= 8.3.0) and `wdqs-frontend` 2.2.2 (nginx 1.30.7); code `2f06914`; host `nginx 1.26.3-3+deb13u11` (CVE-2026-123007); TEST/PROD apt upgrade + reboot | LOCAL, DEV, TEST, PROD |
| 2026-12-03 | Repo fixes (not yet confirmed as deployed on each host): Minerva default skin everywhere; UrlShortener load guard; config-only scripts now rebuild `wikibase` + `wdqs-frontend`, run `update.php --quick`, fail fast (`set -e`) and print UrlShortener/skin checks | repo; DEV, TEST, PROD pending a config-only run |
| 2026-12-14 | Extension:UnlinkedWikibase 4.1.1 (Gerrit master; REL1_46 4.0.0 breaks with BagOStuff cache): cloned in `Dockerfile.wikibase`, settings in `LocalSettings.unlinkedwikibase.php` (`CACHE_DB`, TTL 300 s), mounted in all compose files; code `44ca9d5`. Cache misses queue `UnlinkedWikibaseFetch` jobs and `$wgJobRunRate = 0`: on TEST/PROD a job loop inside the `wikibase` container (enabled by `UNLINKED_JOBRUNNER=1` in `docker-compose.<env>.yml`, started from `scripts/deploy/ensure-localsettings-d.sh`; runs only `UnlinkedWikibaseFetch`, every 30 s, output in `docker logs wikibase`) fills the cache, so a second render after about a minute hits it; on LOCAL/DEV run `php maintenance/run.php runJobs --type UnlinkedWikibaseFetch` manually. DEV verified with `Module:UnlinkedTest` (miss, runJobs, hit); TEST/PROD verified only by extension loaded, HTTP 200, no errors. Rollback tags `wikibase-climatekg:pre-unlinked-<TS>` | LOCAL, DEV, TEST, PROD |
| 2026-12-14 | Extension:Lockdown (REL1_46) cloned in `Dockerfile.wikibase`; `LocalSettings.lockdown.php` loads it and defines namespace `tdm-research` (3002) / `tdm-research talk` (3003) with `$wgNamespacePermissionLockdown[...]['read'] = ['user']` (logged-in users only; namespace and rule live together in that file). Mounted on LOCAL and TEST only (`docker-compose.override.yml`, `docker-compose.test.yml`); code `5ad2731`. Rollout = pull + `build wikibase` + `up -d --no-build wikibase` + `update.php --quick`; no DB change. Verified on TEST with a throwaway page (deleted): anonymous API gives `accessdenied` and HTML omits the text, logged-in admin reads it, Main Page stays 200, 0 log errors, job loop still running. Not covered by Lockdown: search results, parts of the API, Wikibase/SPARQL data. Rollback tag `wikibase-climatekg:pre-lockdown-20261214_171933` (TEST); to undo remove the mount line and `up -d wikibase` | LOCAL, TEST (DEV, PROD pending) |



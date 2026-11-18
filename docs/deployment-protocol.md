# Deployment Protocol — ClimateKG Wikibase

> **Documentation hierarchy**
> | Doc | Role |
> |---|---|
> | [`docs/multi-env-workflow.md`](multi-env-workflow.md) | **Master reference** — how to operate all environments, run scripts, promote content |
> | `devops-plan.md` | Planning log — itemised task list, design decisions, build rationale |
> | **`docs/deployment-protocol.md`** (this file) | Historical deployment log; server registry |
> | `docs/hetzner-deploy-guide.md` | One-time server provisioning on Hetzner |
> | `docs/sync-guide.md` | Background reference — sync strategy options (context only) |
> | Sync scripts | [`sync-local-to-test.ps1`](../scripts/legacy/sync/sync-local-to-test.ps1) · [`sync-dev-to-test.ps1`](../scripts/legacy/sync/sync-dev-to-test.ps1) · [`sync-dev-to-prod.ps1`](../scripts/legacy/sync/sync-dev-to-prod.ps1) · [`pull-from-dev.ps1`](../scripts/legacy/sync/pull-from-dev.ps1) |
> | Deploy scripts | [`deploy.sh`](../scripts/deploy/deploy.sh) · [`deploy-dev.sh`](../scripts/deploy/deploy-dev.sh) · [`deploy-test.sh`](../scripts/deploy/deploy-test.sh) · [`deploy-prod.sh`](../scripts/deploy/deploy-prod.sh) |

**Date**: 9 April 2026 (updated May 2026 for 4-tier multi-environment workflow)

---

## Server Registry

| Env  | IP               | Domain                                   | Status                              |
|------|-----------------|------------------------------------------|-------------------------------------|
| DEV  | climatekg01.develop.service.tib.eu  | dev-climatekg.tibwiki.io        | Existing server — reassigned from PROD |
| TEST | climatekg11.test.service.tib.eu    | test-climatekg.tibwiki.io       | Re-provisioned fresh Ubuntu OS (May 2026)  |
| PROD | climatekg21.service.tib.eu | climatekg.tibwiki.io       | New server (Hetzner, Ubuntu 24.04)  |

> See [docs/multi-env-workflow.md](multi-env-workflow.md) for the full 4-tier workflow, compose commands, and sync procedures.

---

## Original Deployment Notes (April 2026) — Server now assigned to DEV

**Original server**: Hetzner Cloud CX22, Ubuntu 24.04, Nuremberg  
**IP**: climatekg01.develop.service.tib.eu  
**Original domain**: dev-climatekg.tibwiki.io

---

## 1. Production Configuration Files Created

The following files were created locally to support a production deployment separate from the local `docker-compose.yml` (which remains for localhost development):

| File | Purpose |
|------|---------|
| `.env.production` | Template with domain (`dev-climatekg.tibwiki.io`) and placeholder passwords |
| `docker-compose.prod.yml` | Production overrides: binds ports to `127.0.0.1`, sets env vars via `$WIKIBASE_DOMAIN` |
| `docker-compose.override.yml` | Local dev port bindings (auto-loaded by `docker compose up`) |
| `sites.prod.xml` | Sitelinks XML with `https://dev-climatekg.tibwiki.io` paths |
| `wdqs-custom-config.prod.json` | Query service config pointing to production SPARQL proxy at `/query/proxy/sparql` |
| `deploy.sh` | Automated server setup script (Docker, Nginx, firewall, credentials, stack start) |
| `.gitignore` | Excludes `.env` (real credentials) and `.venv/` from version control |

### Key design decision: ports moved out of `docker-compose.yml`

Ports were removed from `docker-compose.yml` and placed in:
- `docker-compose.override.yml` — for local dev (auto-loaded)
- `docker-compose.prod.yml` — for production (`127.0.0.1` bindings)

**Reason**: Docker Compose merges port lists additively across files. Having `8080:80` in `docker-compose.yml` and `127.0.0.1:8080:80` in the prod override caused "address already in use" because both bindings were applied simultaneously.

## 2. Git Push

All files committed and pushed to `mrchristian/Wikibase` on `master`:
- Commit `6963a18`: Initial production config files
- Commit `14c073b`: Fix port conflict (move ports to override files)
- Commit `5689211`: Fix wdqs-frontend `:ro` mount issue

## 3. Hetzner VM Provisioned

- Server created in Hetzner Cloud Console (CX22, Ubuntu 24.04, Nuremberg)
- SSH key added; root access confirmed
- Public IPv4: `climatekg01.develop.service.tib.eu`

## 4. DNS Configured

A record created in DNS for `tibwiki.io`:
- `dev-climatekg` → `climatekg01.develop.service.tib.eu`

## 5. Deploy Script Executed

Ran `deploy.sh` on the server via:
```
Get-Content deploy.sh -Raw | ssh root@climatekg01.develop.service.tib.eu 'bash -s'
```

The script performed:
1. System update (`apt-get update && upgrade`)
2. Docker installation via `get.docker.com`
3. Nginx + Certbot installation
4. Repository cloned to `/opt/wikibase`
5. `.env` created from `.env.production` with auto-generated passwords:
   - `DB_PASS`: *(stored in `/opt/wikibase/.env` on server — not recorded here)*
   - `MW_ADMIN_PASS`: *(stored in `/opt/wikibase/.env` on server — not recorded here)*
6. Nginx reverse proxy configured (port 80 → 8080, /query/ → 8081, /query/proxy/sparql → 9999)
7. UFW firewall enabled (ports 22, 80, 443 only)
8. Docker stack started

## 6. Issues Encountered and Fixed

### 6a. Port 8080 "address already in use"

**Symptom**: `docker compose up` failed with `failed to bind host port 127.0.0.1:8080/tcp: address already in use`.

**Cause**: Docker Compose merges port lists from multiple files additively. Both `docker-compose.yml` (`8080:80`) and `docker-compose.prod.yml` (`127.0.0.1:8080:80`) were applied, creating two conflicting bindings.

**Fix**: Removed ports from `docker-compose.yml`. Created `docker-compose.override.yml` for local dev ports. Production ports remain only in `docker-compose.prod.yml`.

### 6b. wdqs-frontend restart loop

**Symptom**: `wdqs-frontend` container kept restarting with `cp: cannot create regular file '/usr/share/nginx/html/custom-config.json': Read-only file system`.

**Cause**: The volume mount in `docker-compose.prod.yml` used `:ro` (read-only), but the container's entrypoint script copies the config file to that location at startup.

**Fix**: Removed `:ro` flag from the `wdqs-custom-config.prod.json` mount.

### 6c. Certbot "Timeout during connect"

**Symptom**: `certbot --nginx` failed with `Timeout during connect (likely firewall problem)`.

**Cause**: Hetzner Cloud Firewall (separate from the VM's UFW) was blocking inbound ports 80 and 443.

**Fix**: Opened TCP ports 22, 80, and 443 in the Hetzner Cloud Console firewall settings.

## 7. SSL Certificate Obtained

```
certbot --nginx -d dev-climatekg.tibwiki.io --non-interactive --agree-tos -m simon.worthington@tib.eu
```

- Certificate saved at `/etc/letsencrypt/live/dev-climatekg.tibwiki.io/`
- Expires: 8 July 2026
- Auto-renewal configured via systemd timer

## 8. Sitelinks Configuration for Production

All steps from `deployment-guide.md` were completed:

| Step | Status | Detail |
|------|--------|--------|
| Update `sites.xml` with domain + HTTPS | Done | `sites.prod.xml` uses `https://dev-climatekg.tibwiki.io` |
| Re-run `init-sitelinks.sh` | Done | Init container exited (0); `mywiki` registered in sites table with `site_language=en`, `site_group=mywiki` |
| Update `docker-compose.yml` env vars | Done | `docker-compose.prod.yml` sets `MW_WG_SERVER`, `WIKIBASE_CONCEPT_URI`, `WDQS_PUBLIC_URL` etc. |
| Configure SSL certificates | Done | Let's Encrypt via Certbot |
| Restart all containers | Done | All 5 containers healthy |

### Sitelinks configuration files:

- **`sites.prod.xml`**: Defines the `mywiki` site with production URLs
- **`LocalSettings.sitelinks.php`**: Sets `siteLinkGroups` to `['mywiki']`, `siteGlobalID` to `'mywiki'`, and `repoUrl` to `$wgServer` (dynamic)
- **`WikibaseSitelinksMessages.php`**: i18n label "Local wiki" for the sitelink group heading

### Outstanding sitelinks issue:

When using `Special:SetSiteLink` on the live site, entering `mywiki` as the Site value returns:
> *The site ID "mywiki" is unknown. Please use an existing site ID, such as "enwiki".*

The sites table confirms `mywiki` is in the database. Investigation is ongoing — likely requires a container restart or cache clear for Wikibase to pick up the newly imported site.

## 9. Final Deployment State

### Container Status (all healthy)

| Container | Status |
|-----------|--------|
| wikibase | Up (healthy) |
| wikibase-mariadb | Up (healthy) |
| wikibase-wdqs | Up (healthy) |
| wikibase-wdqs-frontend | Up (healthy) |
| wikibase-wdqs-updater | Up |

### URLs

| Service | URL | Status |
|---------|-----|--------|
| Wiki | https://dev-climatekg.tibwiki.io/wiki/Main_Page | 200 OK |
| Query UI | https://dev-climatekg.tibwiki.io/query/ | 200 OK |
| SPARQL endpoint | https://dev-climatekg.tibwiki.io/query/proxy/sparql | 200 OK |
| Admin login | https://dev-climatekg.tibwiki.io/wiki/Special:UserLogin | — |

### Architecture

```
Browser → Nginx (443/SSL) → 127.0.0.1:8080  (Wikibase/MediaWiki)
                           → 127.0.0.1:8081  (WDQS Frontend at /query/)
                           → 127.0.0.1:9999  (Blazegraph SPARQL at /query/proxy/sparql)
```

### Credentials (stored in `/opt/wikibase/.env` on server)

- **Admin user**: `admin`
- **Admin password**: *(see `/opt/wikibase/.env` on server)*
- **DB password**: *(see `/opt/wikibase/.env` on server)*

### Production compose command

```bash
cd /opt/wikibase
docker compose -f docker-compose.yml -f docker-compose.prod.yml up -d
```

---

## 10. Updating Production (Routine Update Workflow)

Use this procedure whenever pushing config changes or a new image build to production.

### When a Dockerfile change is involved (new image required)

Run these steps in order from your local machine:

```bash
# 1. Commit and push changes to GitHub
git add <changed files>
git commit -m "describe change"
git push

# 2. SSH to production server
ssh root@climatekg01.develop.service.tib.eu

# 3. On the server: sync repo, rebuild image, restart container
cd /opt/wikibase
git pull
docker build --no-cache -t wikibase-climatekg:latest -f Dockerfile.wikibase .
docker compose -f docker-compose.yml -f docker-compose.prod.yml up -d wikibase

# 4. Verify
curl -s -o /dev/null -w '%{http_code}' https://dev-climatekg.tibwiki.io/wiki/Main_Page
docker inspect wikibase --format 'Health: {{.State.Health.Status}}'
```

> **Note**: Use `--no-cache` on `docker build` whenever the Dockerfile itself has changed. Without it, Docker may reuse stale intermediate layers from the previous (upstream) image that was tagged `wikibase-climatekg:latest`, causing the build to silently pick up wrong cached layers.

### When only config files change (no image rebuild needed)

```bash
# 1. Commit and push locally
git add <changed files>
git commit -m "describe change"
git push

# 2. On server
ssh root@climatekg01.develop.service.tib.eu
cd /opt/wikibase
git pull
docker compose -f docker-compose.yml -f docker-compose.prod.yml up -d wikibase
```

### Dealing with "local changes would be overwritten by merge"

If `git pull` fails on the server because files were placed there manually (outside git), force-sync to the repo:

```bash
cd /opt/wikibase
git fetch origin
git reset --hard origin/master
git clean -fd   # removes untracked files; .env is gitignored and safe
```

> **Important**: `git clean -fd` deletes untracked files. The `.env` credentials file is listed in `.gitignore` and will NOT be touched.

### Known issues and lessons learned

| Issue | Cause | Fix |
|-------|-------|-----|
| `git pull` fails: "local changes would be overwritten" | Files placed on server manually instead of via git | `git reset --hard origin/master && git clean -fd` |
| Container unhealthy after pull: SPARQL extension not found | `wikibase-climatekg:latest` was the upstream image re-tagged, never rebuilt from `Dockerfile.wikibase` | Run `docker build --no-cache -t wikibase-climatekg:latest -f Dockerfile.wikibase .` on the server |
| `composer require` fails: "Permission denied" writing `composer.json` | Base image files are owned by `nobody:nogroup`; PHP's `file_put_contents` cannot overwrite them during a Docker build | Use `git clone` to install extensions with no external PHP library deps; for extensions that do need Composer, `cp` files to `/tmp`, modify there, `cp` back |
| `composer update` blocked by security advisories | Composer audit blocks packages with known CVEs that are locked in the base image | Avoid full `composer update`; use `git clone` for extensions where possible |



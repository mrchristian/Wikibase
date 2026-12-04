#Requires -Version 5.1
<#
.SYNOPSIS
    Apply config/code updates on new-PROD without touching DB or images.

.DESCRIPTION
    This script is a config-only companion to migrate-newtest-to-newprod.ps1.
    It does NOT migrate database content and does NOT sync images.

        It performs:
            1) Safety checks and confirmation
            2) Dirty worktree handling on new-PROD (auto stash for known local config files)
            3) git pull --ff-only on new-PROD
            4) wikibase-sitelinks-init + wikibase restart

    Use this when you only need repo-based changes such as theme/footer/config updates.

.NOTES
    Target host: new-PROD (climatekg21.service.tib.eu)
    SSH key: C:\Users\<user>\.ssh\id_rsa
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# ---------------------------------------------------------------------------
# Safety confirmation
# ---------------------------------------------------------------------------
Write-Host ""
Write-Host "WARNING: This will update code/config on new-PROD only (no DB/images migration)." -ForegroundColor Yellow
Write-Host "Target: new-PROD (climatekg21.service.tib.eu / climatekg.tibwiki.io)" -ForegroundColor Yellow
Write-Host ""
$confirm = Read-Host "Type APPLY to continue"
if ($confirm -ne "APPLY") {
    Write-Host "Aborted - no changes made." -ForegroundColor Yellow
    exit 0
}

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
$DST_HOST       = "climatekg21.service.tib.eu"
$DST_USER       = "worthingtons"
$DST_REMOTE_DIR = "/opt/wikibase"
$DST_COMPOSE    = "docker compose -f docker-compose.yml -f docker-compose.prod.yml"

$SSH_KEY = "C:\Users\$env:USERNAME\.ssh\id_rsa"

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
function Step([string]$msg) { Write-Host ""; Write-Host "=== $msg ===" -ForegroundColor Cyan }
function OK([string]$msg)   { Write-Host "[OK] $msg" -ForegroundColor Green }
function Die([string]$msg)  { Write-Host "[ERROR] $msg" -ForegroundColor Red; exit 1 }

# ---------------------------------------------------------------------------
# Pre-flight checks
# ---------------------------------------------------------------------------
Step "Pre-flight checks"

if (-not (Get-Command ssh -ErrorAction SilentlyContinue)) { Die "ssh not found." }
if (-not (Test-Path $SSH_KEY)) { Die "SSH key not found at $SSH_KEY." }

Write-Host "Testing SSH to new-PROD ($DST_HOST)..." -ForegroundColor Yellow
if (-not (Test-NetConnection -ComputerName $DST_HOST -Port 22 -InformationLevel Quiet -WarningAction SilentlyContinue)) {
    Die "Cannot reach new-PROD port 22."
}
OK "SSH port reachable"

# ---------------------------------------------------------------------------
# Step 1 -- Ensure clean pull conditions on new-PROD
# ---------------------------------------------------------------------------
Step "1/4  Checking repository state on new-PROD"

$gitStatusOutput = @(ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" "cd ${DST_REMOTE_DIR}; sudo git status --porcelain=v1")
if ($LASTEXITCODE -ne 0) {
    Die "Failed to inspect git status on new-PROD before pull."
}

$trackedDirty = @($gitStatusOutput | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and -not $_.StartsWith("?? ") })
if ($trackedDirty.Count -gt 0) {
    $allowedDirtyPaths = @(
        ".env.production",
        "wdqs-custom-config.prod-new.json",
        "LocalSettings.sparql.php"
    )

    $dirtyPaths = @()
    foreach ($line in $trackedDirty) {
        if ($line.Length -ge 4) {
            $dirtyPaths += $line.Substring(3).Trim()
        }
    }

    $unknownDirty = @($dirtyPaths | Where-Object { $allowedDirtyPaths -notcontains $_ })
    if ($unknownDirty.Count -gt 0) {
        $dirtyList = ($trackedDirty -join "; ")
        Die "new-PROD has tracked local changes that would block git pull: $dirtyList . Resolve/stash these changes first, then re-run."
    }

    $backupStamp = Get-Date -Format "yyyyMMdd_HHmmss"
    Write-Host "[WARN] new-PROD has known local config edits; creating backups + stash before git pull..." -ForegroundColor Yellow

    foreach ($filePath in $dirtyPaths) {
        ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" "cd ${DST_REMOTE_DIR}; sudo cp ${filePath} ${filePath}.backup_${backupStamp}"
        if ($LASTEXITCODE -ne 0) {
            Die "Failed to create backup for ${filePath} on new-PROD before git pull."
        }
    }

    ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" "cd ${DST_REMOTE_DIR}; sudo git stash push -m pre_pull_known_local_config_auto -- $($dirtyPaths -join ' ')"
    if ($LASTEXITCODE -ne 0) {
        Die "Failed to stash known local config edits on new-PROD before git pull."
    }

    OK "Backed up and stashed known local config edits on new-PROD"
} else {
    OK "Repository is clean enough for pull on new-PROD"
}

# ---------------------------------------------------------------------------
# Step 2 -- Pull latest repo config on new-PROD
# ---------------------------------------------------------------------------
Step "2/4  Pulling latest repo config on new-PROD"

ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" (@"
cd ${DST_REMOTE_DIR}
sudo git pull --ff-only
"@ -replace "`r`n", "`n")
if ($LASTEXITCODE -ne 0) {
    Die "git pull failed on new-PROD."
}
OK "new-PROD repository updated"

# ---------------------------------------------------------------------------
# Step 3 -- Refresh services
# ---------------------------------------------------------------------------
Step "3/4  Refreshing wikibase services on new-PROD"

ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" (@"
set -e
cd ${DST_REMOTE_DIR}
sudo $DST_COMPOSE build wikibase wdqs-frontend
sudo $DST_COMPOSE up -d wikibase wikibase-sitelinks-init wdqs-frontend
sudo $DST_COMPOSE restart wikibase-sitelinks-init
sleep 20
sudo $DST_COMPOSE restart wikibase
sleep 20
sudo $DST_COMPOSE exec -T wikibase php maintenance/run.php update --quick
"@ -replace "`r`n", "`n")
if ($LASTEXITCODE -ne 0) {
    Die "Service refresh failed on new-PROD."
}
OK "wikibase-sitelinks-init and wikibase refreshed on new-PROD"

# ---------------------------------------------------------------------------
# Step 4 -- Verify
# ---------------------------------------------------------------------------
Step "4/4  Verifying new-PROD after config apply"

ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" 'curl -s -o /dev/null -w "wiki:%{http_code}\n" http://127.0.0.1:8080/wiki/Main_Page'
ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" 'curl -s "http://127.0.0.1:8080/w/api.php?action=query&meta=siteinfo&siprop=extensions&format=json" | grep -q UrlShortener && echo "urlshortener:loaded" || echo "urlshortener:MISSING"; echo -n "skin:"; curl -s http://127.0.0.1:8080/wiki/Main_Page | grep -o "skin-[a-z0-9-]*" | head -1'
curl.exe -s -o NUL -w "external-wiki:%{http_code}`n" https://climatekg.tibwiki.io/wiki/Main_Page

Write-Host ""
Write-Host "============================================================" -ForegroundColor Green
Write-Host " new-PROD config-only update complete!" -ForegroundColor Green
Write-Host "============================================================" -ForegroundColor Green
Write-Host ""
Write-Host "No DB migration was performed." -ForegroundColor Yellow
Write-Host "No images migration was performed." -ForegroundColor Yellow
Write-Host ""
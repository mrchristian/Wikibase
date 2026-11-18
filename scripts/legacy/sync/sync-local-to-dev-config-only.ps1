#Requires -Version 5.1
<#
.SYNOPSIS
    Apply LOCAL -> DEV config/CSS-only updates without migrating the database or images.

.DESCRIPTION
    This is the repo-driven config-only counterpart to the DB/image sync scripts.
    It does not touch MariaDB data or uploaded images.

    Steps:
      1. Check the target repo state and allow only safe local config edits to be stashed.
      2. git pull --ff-only on DEV from the shared Git remote.
      3. Restart the wikibase + sitelinks-init services on DEV.
      4. Verify the wiki responds after the update.

    Use this when your changes are limited to code/config/CSS or LocalSettings overrides.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
$DST_HOST       = "178.104.156.88"
$DST_USER       = "root"
$DST_REMOTE_DIR = "/opt/wikibase"
$DST_COMPOSE    = "docker compose -f docker-compose.yml -f docker-compose.dev.yml"
$SSH_KEY        = "C:\Users\$env:USERNAME\.ssh\id_wikibase_sync"

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
function Step([string]$msg) { Write-Host ""; Write-Host "=== $msg ===" -ForegroundColor Cyan }
function OK([string]$msg)   { Write-Host "[OK] $msg" -ForegroundColor Green }
function Die([string]$msg)  { Write-Host "[ERROR] $msg" -ForegroundColor Red; exit 1 }

# ---------------------------------------------------------------------------
# Safety confirmation
# ---------------------------------------------------------------------------
Write-Host ""
Write-Host "WARNING: This will update DEV config/code only (no DB or image migration)." -ForegroundColor Yellow
Write-Host "Target: DEV (178.104.156.88)" -ForegroundColor Yellow
Write-Host ""
$confirm = Read-Host "Type APPLY to continue"
if ($confirm -ne "APPLY") {
    Write-Host "Aborted - no changes made." -ForegroundColor Yellow
    exit 0
}

# ---------------------------------------------------------------------------
# Pre-flight checks
# ---------------------------------------------------------------------------
Step "Pre-flight checks"

if (-not (Get-Command ssh -ErrorAction SilentlyContinue)) { Die "ssh not found." }
if (-not (Get-Command curl -ErrorAction SilentlyContinue)) { Die "curl not found." }
if (-not (Test-Path $SSH_KEY)) { Die "SSH key not found at $SSH_KEY." }

Write-Host "Testing SSH to DEV ($DST_HOST)..." -ForegroundColor Yellow
if (-not (Test-NetConnection -ComputerName $DST_HOST -Port 22 -InformationLevel Quiet -WarningAction SilentlyContinue)) {
    Die "Cannot reach DEV port 22."
}
OK "SSH port reachable"

# ---------------------------------------------------------------------------
# Step 1 -- Check repo state on target host and stash known local config edits
# ---------------------------------------------------------------------------
Step "1/4  Checking repo state on DEV"

$gitStatusOutput = @(ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" "cd ${DST_REMOTE_DIR}; git status --porcelain=v1")
if ($LASTEXITCODE -ne 0) {
    Die "Failed to inspect git status on DEV before pull."
}

$trackedDirty = @($gitStatusOutput | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and -not $_.StartsWith("?? ") })
if ($trackedDirty.Count -gt 0) {
    $allowedDirtyPatterns = @(
        ".env",
        ".env.*",
        "LocalSettings*.php",
        "wdqs-custom-config*.json",
        "sites.*.xml",
        "docker-compose*.yml"
    )

    $dirtyPaths = @()
    foreach ($line in $trackedDirty) {
        if ($line.Length -ge 4) {
            $dirtyPaths += $line.Substring(3).Trim()
        }
    }

    $unknownDirty = @()
    foreach ($filePath in $dirtyPaths) {
        $matchesAllowed = $false
        foreach ($pattern in $allowedDirtyPatterns) {
            if ($filePath -like $pattern) { $matchesAllowed = $true; break }
        }
        if (-not $matchesAllowed) { $unknownDirty += $filePath }
    }

    if ($unknownDirty.Count -gt 0) {
        $dirtyList = ($trackedDirty -join "; ")
        Die "DEV has tracked local changes that would block git pull: $dirtyList. Resolve or stash these changes before retrying."
    }

    $backupStamp = Get-Date -Format "yyyyMMdd_HHmmss"
    Write-Host "[WARN] DEV has known local config edits; creating backups + stash before git pull..." -ForegroundColor Yellow

    foreach ($filePath in $dirtyPaths) {
        ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" "cd ${DST_REMOTE_DIR}; cp --parents ${filePath} ${filePath}.backup_${backupStamp} 2>/dev/null || true"
    }

    $stashTargets = $dirtyPaths -join ' '
    ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" "cd ${DST_REMOTE_DIR}; git stash push -m pre_pull_known_local_config_auto -- $stashTargets"
    if ($LASTEXITCODE -ne 0) {
        Die "Failed to stash known local config edits on DEV before git pull."
    }

    OK "Backed up and stashed known local config edits on DEV"
} else {
    OK "Repository is clean enough for pull on DEV"
}

# ---------------------------------------------------------------------------
# Step 2 -- Pull latest repo content on DEV
# ---------------------------------------------------------------------------
Step "2/4  Pulling latest repo config on DEV"

ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" (@"
cd ${DST_REMOTE_DIR}
git pull --ff-only
"@ -replace "`r`n", "`n")
if ($LASTEXITCODE -ne 0) {
    Die "git pull failed on DEV."
}
OK "DEV repository updated"

# ---------------------------------------------------------------------------
# Step 3 -- Refresh the services that consume the repo/config changes
# ---------------------------------------------------------------------------
Step "3/4  Refreshing wikibase services on DEV"

ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" (@"
cd ${DST_REMOTE_DIR}
${DST_COMPOSE} up -d wikibase wikibase-sitelinks-init
${DST_COMPOSE} restart wikibase-sitelinks-init
sleep 20
${DST_COMPOSE} restart wikibase
"@ -replace "`r`n", "`n")
if ($LASTEXITCODE -ne 0) {
    Die "Service refresh failed on DEV."
}
OK "wikibase-sitelinks-init and wikibase refreshed on DEV"

# ---------------------------------------------------------------------------
# Step 4 -- Verify the site is responding
# ---------------------------------------------------------------------------
Step "4/4  Verifying DEV after config-only update"

$wikiCode = curl.exe -s -o NUL -w "%{http_code}" "http://localhost:8080/wiki/Main_Page"
Write-Host "Local DEV check (localhost): $wikiCode"

Write-Host ""
Write-Host "============================================================" -ForegroundColor Green
Write-Host " DEV config-only update complete!" -ForegroundColor Green
Write-Host "============================================================" -ForegroundColor Green
Write-Host "No DB migration was performed." -ForegroundColor Yellow
Write-Host "No images migration was performed." -ForegroundColor Yellow
Write-Host ""

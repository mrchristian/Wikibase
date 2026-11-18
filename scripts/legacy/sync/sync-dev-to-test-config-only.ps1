#Requires -Version 5.1
<#
.SYNOPSIS
    Apply DEV -> TEST config/CSS-only updates without migrating the database or images.

.DESCRIPTION
    This script updates the TEST server from the repo only.
    It does not copy the DEV database or uploads, and it does not touch content data.

    Use this for static config, CSS, PHP, or MediaWiki settings changes that only affect
    the TEST deployment while leaving the data model and content intact.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
$DST_HOST       = "46.224.66.24"
$DST_USER       = "root"
$DST_REMOTE_DIR = "/opt/wikibase"
$DST_COMPOSE    = "docker compose -f docker-compose.yml -f docker-compose.test.yml"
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
Write-Host "WARNING: This will update TEST config/code only (no DB or image migration)." -ForegroundColor Yellow
Write-Host "Target: TEST (46.224.66.24)" -ForegroundColor Yellow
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

Write-Host "Testing SSH to TEST ($DST_HOST)..." -ForegroundColor Yellow
if (-not (Test-NetConnection -ComputerName $DST_HOST -Port 22 -InformationLevel Quiet -WarningAction SilentlyContinue)) {
    Die "Cannot reach TEST port 22."
}
OK "SSH port reachable"

# ---------------------------------------------------------------------------
# Step 1 -- Check repo state on target host and stash known local config edits
# ---------------------------------------------------------------------------
Step "1/4  Checking repo state on TEST"

$gitStatusOutput = @(ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" "cd ${DST_REMOTE_DIR}; git status --porcelain=v1")
if ($LASTEXITCODE -ne 0) {
    Die "Failed to inspect git status on TEST before pull."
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
        Die "TEST has tracked local changes that would block git pull: $dirtyList. Resolve or stash these changes before retrying."
    }

    $backupStamp = Get-Date -Format "yyyyMMdd_HHmmss"
    Write-Host "[WARN] TEST has known local config edits; creating backups + stash before git pull..." -ForegroundColor Yellow

    foreach ($filePath in $dirtyPaths) {
        ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" "cd ${DST_REMOTE_DIR}; cp --parents ${filePath} ${filePath}.backup_${backupStamp} 2>/dev/null || true"
    }

    $stashTargets = $dirtyPaths -join ' '
    ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" "cd ${DST_REMOTE_DIR}; git stash push -m pre_pull_known_local_config_auto -- $stashTargets"
    if ($LASTEXITCODE -ne 0) {
        Die "Failed to stash known local config edits on TEST before git pull."
    }

    OK "Backed up and stashed known local config edits on TEST"
} else {
    OK "Repository is clean enough for pull on TEST"
}

# ---------------------------------------------------------------------------
# Step 2 -- Pull latest repo content on TEST
# ---------------------------------------------------------------------------
Step "2/4  Pulling latest repo config on TEST"

ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" (@"
cd ${DST_REMOTE_DIR}
git pull --ff-only
"@ -replace "`r`n", "`n")
if ($LASTEXITCODE -ne 0) {
    Die "git pull failed on TEST."
}
OK "TEST repository updated"

# ---------------------------------------------------------------------------
# Step 3 -- Refresh the services that consume the repo/config changes
# ---------------------------------------------------------------------------
Step "3/4  Refreshing wikibase services on TEST"

ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" (@"
cd ${DST_REMOTE_DIR}
${DST_COMPOSE} up -d wikibase wikibase-sitelinks-init
${DST_COMPOSE} restart wikibase-sitelinks-init
sleep 20
${DST_COMPOSE} restart wikibase
"@ -replace "`r`n", "`n")
if ($LASTEXITCODE -ne 0) {
    Die "Service refresh failed on TEST."
}
OK "wikibase-sitelinks-init and wikibase refreshed on TEST"

# ---------------------------------------------------------------------------
# Step 4 -- Verify the site is responding
# ---------------------------------------------------------------------------
Step "4/4  Verifying TEST after config-only update"

$wikiCode = curl.exe -s -o NUL -w "%{http_code}" "https://test-climatekg.semanticclimate.org/wiki/Main_Page"
Write-Host "TEST check: $wikiCode"

Write-Host ""
Write-Host "============================================================" -ForegroundColor Green
Write-Host " TEST config-only update complete!" -ForegroundColor Green
Write-Host "============================================================" -ForegroundColor Green
Write-Host "No DB migration was performed." -ForegroundColor Yellow
Write-Host "No images migration was performed." -ForegroundColor Yellow
Write-Host ""

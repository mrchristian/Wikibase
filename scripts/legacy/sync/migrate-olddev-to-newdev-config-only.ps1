#Requires -Version 5.1
<#
.SYNOPSIS
    Apply config/code updates on new-DEV without touching DB or images.

.DESCRIPTION
    This is the repo-only config companion to migrate-olddev-to-newdev.ps1.
    It does NOT migrate database content and does NOT sync images.

    It performs:
      1) Safety checks and confirmation
      2) Dirty worktree handling on new-DEV (auto stash for known local config files)
      3) git pull --ff-only on new-DEV
      4) wikibase-sitelinks-init + wikibase restart

    Use this when the change is limited to code/config/CSS or LocalSettings overrides on
    the new TIB new-DEV host.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# ---------------------------------------------------------------------------
# Safety confirmation
# ---------------------------------------------------------------------------
Write-Host ""
Write-Host "WARNING: This will update code/config on new-DEV only (no DB/images migration)." -ForegroundColor Yellow
Write-Host "Target: new-DEV (climatekg01.develop.service.tib.eu / dev-climatekg.tibwiki.io)" -ForegroundColor Yellow
Write-Host ""
$confirm = Read-Host "Type APPLY to continue"
if ($confirm -ne "APPLY") {
    Write-Host "Aborted - no changes made." -ForegroundColor Yellow
    exit 0
}

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
$DST_HOST       = "climatekg01.develop.service.tib.eu"
$DST_USER       = "worthingtons"
$DST_REMOTE_DIR = "/opt/wikibase"
$DST_COMPOSE    = "docker compose -f docker-compose.yml -f docker-compose.dev.yml"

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

Write-Host "Testing SSH to new-DEV ($DST_HOST)..." -ForegroundColor Yellow
if (-not (Test-NetConnection -ComputerName $DST_HOST -Port 22 -InformationLevel Quiet -WarningAction SilentlyContinue)) {
    Die "Cannot reach new-DEV port 22."
}
OK "SSH port reachable"

# ---------------------------------------------------------------------------
# Step 1 -- Ensure clean pull conditions on new-DEV
# ---------------------------------------------------------------------------
Step "1/4  Checking repository state on new-DEV"

$gitStatusOutput = @(ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" "cd ${DST_REMOTE_DIR}; sudo git status --porcelain=v1")
if ($LASTEXITCODE -ne 0) {
    Die "Failed to inspect git status on new-DEV before pull."
}

$trackedDirty = @($gitStatusOutput | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and -not $_.StartsWith("?? ") })
if ($trackedDirty.Count -gt 0) {
    $allowedDirtyPaths = @(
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
        foreach ($allowed in $allowedDirtyPaths) {
            if ($filePath -like $allowed) { $matchesAllowed = $true; break }
        }
        if (-not $matchesAllowed) { $unknownDirty += $filePath }
    }

    if ($unknownDirty.Count -gt 0) {
        $dirtyList = ($trackedDirty -join "; ")
        Die "new-DEV has tracked local changes that would block git pull: $dirtyList . Resolve/stash these changes first, then re-run."
    }

    $backupStamp = Get-Date -Format "yyyyMMdd_HHmmss"
    Write-Host "[WARN] new-DEV has known local config edits; creating backups + stash before git pull..." -ForegroundColor Yellow

    foreach ($filePath in $dirtyPaths) {
        ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" "cd ${DST_REMOTE_DIR}; sudo cp ${filePath} ${filePath}.backup_${backupStamp}"
        if ($LASTEXITCODE -ne 0) {
            Die "Failed to create backup for ${filePath} on new-DEV before git pull."
        }
    }

    ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" "cd ${DST_REMOTE_DIR}; sudo git stash push -m pre_pull_known_local_config_auto -- $($dirtyPaths -join ' ')"
    if ($LASTEXITCODE -ne 0) {
        Die "Failed to stash known local config edits on new-DEV before git pull."
    }

    OK "Backed up and stashed known local config edits on new-DEV"
} else {
    OK "Repository is clean enough for pull on new-DEV"
}

# ---------------------------------------------------------------------------
# Step 2 -- Pull latest repo config on new-DEV
# ---------------------------------------------------------------------------
Step "2/4  Pulling latest repo config on new-DEV"

ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" (@"
cd ${DST_REMOTE_DIR}
sudo git pull --ff-only
"@ -replace "`r`n", "`n")
if ($LASTEXITCODE -ne 0) {
    Die "git pull failed on new-DEV."
}
OK "new-DEV repository updated"

# ---------------------------------------------------------------------------
# Step 3 -- Refresh services
# ---------------------------------------------------------------------------
Step "3/4  Refreshing wikibase services on new-DEV"

ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" (@"
cd ${DST_REMOTE_DIR}
sudo $DST_COMPOSE up -d wikibase wikibase-sitelinks-init
sudo $DST_COMPOSE restart wikibase-sitelinks-init
sleep 20
sudo $DST_COMPOSE restart wikibase
"@ -replace "`r`n", "`n")
if ($LASTEXITCODE -ne 0) {
    Die "Service refresh failed on new-DEV."
}
OK "wikibase-sitelinks-init and wikibase refreshed on new-DEV"

# ---------------------------------------------------------------------------
# Step 4 -- Verify
# ---------------------------------------------------------------------------
Step "4/4  Verifying new-DEV after config apply"

ssh -i $SSH_KEY "${DST_USER}@${DST_HOST}" 'curl -s -o /dev/null -w "wiki:%{http_code}\n" http://127.0.0.1:8080/wiki/Main_Page'
curl.exe -s -o NUL -w "external-wiki:%{http_code}`n" https://dev-climatekg.tibwiki.io/wiki/Main_Page

Write-Host ""
Write-Host "============================================================" -ForegroundColor Green
Write-Host " new-DEV config-only update complete!" -ForegroundColor Green
Write-Host "============================================================" -ForegroundColor Green
Write-Host ""
Write-Host "No DB migration was performed." -ForegroundColor Yellow
Write-Host "No images migration was performed." -ForegroundColor Yellow
Write-Host ""

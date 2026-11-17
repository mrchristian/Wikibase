#Requires -Version 5.1
<#
.SYNOPSIS
    Promote the LOCAL Wikibase database (and optionally uploads/files) to the new TIB new-DEV host.

.DESCRIPTION
    This is the LOCAL -> new-DEV path, not the old-DEV -> new-DEV migration.
    It copies the current local working database into the new TIB DEV machine.

    Use this when you want the workstation's current local content to be promoted to
    climatekg01.develop.service.tib.eu without involving the legacy old DEV environment.

    NOTE: the historical script migrate-olddev-to-newdev.ps1 is a one-off migration from the
    old legacy DEV box and should not be confused with this LOCAL -> new-DEV workflow.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Write-Host ""
Write-Host "WARNING: This promotes LOCAL content to new-DEV, not old DEV content." -ForegroundColor Yellow
Write-Host "Target: new-DEV (climatekg01.develop.service.tib.eu / dev-climatekg.tibwiki.io)" -ForegroundColor Yellow
Write-Host ""
$confirm = Read-Host "Type PROMOTE to continue"
if ($confirm -ne "PROMOTE") {
    Write-Host "Aborted - no changes made." -ForegroundColor Yellow
    exit 0
}

$LOCAL_CONTAINER    = "wikibase-mariadb"
$LOCAL_WB_CONTAINER = "wikibase"
$LOCAL_DB_USER      = "wikibase"
$LOCAL_DB_PASS      = "wikibase"
$LOCAL_DB_NAME      = "my_wiki"

$NEW_HOST         = "climatekg01.develop.service.tib.eu"
$NEW_USER         = "worthingtons"
$NEW_DB_USER      = "wikibase"
$NEW_DB_NAME      = "my_wiki"
$NEW_CONTAINER    = "wikibase-mariadb"
$NEW_REMOTE_DIR   = "/opt/wikibase"
$NEW_COMPOSE      = "docker compose -f docker-compose.yml -f docker-compose.dev.yml"

$SSH_KEY = "C:\Users\$env:USERNAME\.ssh\id_rsa"
$BACKUP_DIR      = "C:\Wikibase\backups"
$TIMESTAMP       = Get-Date -Format "yyyyMMdd_HHmmss"
$DUMP_FILENAME   = "local_to_newdev_$TIMESTAMP.sql"
$LOCAL_FILE      = Join-Path $BACKUP_DIR $DUMP_FILENAME
$REMOTE_TEMP     = "/tmp/$DUMP_FILENAME"

function Step([string]$msg) { Write-Host ""; Write-Host "=== $msg ===" -ForegroundColor Cyan }
function OK([string]$msg)   { Write-Host "[OK] $msg" -ForegroundColor Green }
function Die([string]$msg)  { Write-Host "[ERROR] $msg" -ForegroundColor Red; exit 1 }

Step "Pre-flight checks"
if (-not (Test-Path $BACKUP_DIR)) { New-Item -ItemType Directory -Path $BACKUP_DIR -Force | Out-Null }
if (-not (Get-Command ssh -ErrorAction SilentlyContinue)) { Die "ssh not found." }
if (-not (Get-Command scp -ErrorAction SilentlyContinue)) { Die "scp not found." }
if (-not (Test-Path $SSH_KEY)) { Die "SSH key not found at $SSH_KEY." }

$runningContainers = docker ps --format "{{.Names}}"
if ($runningContainers -notcontains $LOCAL_CONTAINER) { Die "LOCAL container '$LOCAL_CONTAINER' is not running." }
if ($runningContainers -notcontains $LOCAL_WB_CONTAINER) { Die "LOCAL wikibase container '$LOCAL_WB_CONTAINER' is not running." }
if (-not (Test-NetConnection -ComputerName $NEW_HOST -Port 22 -InformationLevel Quiet -WarningAction SilentlyContinue)) { Die "Cannot reach new-DEV port 22." }
OK "Pre-flight passed"

Step "1/7  Dumping LOCAL database"
docker exec $LOCAL_CONTAINER mysqldump -u $LOCAL_DB_USER -p"$LOCAL_DB_PASS" --default-character-set=utf8mb4 --single-transaction --quick --max_allowed_packet=512M --result-file=/tmp/local_to_newdev.sql $LOCAL_DB_NAME
if ($LASTEXITCODE -ne 0) { Die "Local mysqldump failed." }

docker cp "${LOCAL_CONTAINER}:/tmp/local_to_newdev.sql" $LOCAL_FILE
if ($LASTEXITCODE -ne 0) { Die "Copying dump from local container failed." }
$fileSize = (Get-Item $LOCAL_FILE).Length
if ($fileSize -lt 1MB) { Die "Dump is too small ($fileSize bytes)." }
OK "Dump created: $LOCAL_FILE"

docker exec $LOCAL_CONTAINER rm -f /tmp/local_to_newdev.sql

Step "2/7  Upload dump to new-DEV"
scp -i $SSH_KEY $LOCAL_FILE "${NEW_USER}@${NEW_HOST}:${REMOTE_TEMP}"
if ($LASTEXITCODE -ne 0) { Die "SCP of dump to new-DEV failed." }
OK "Dump uploaded to new-DEV"

Step "3/7  Import into new-DEV database"
ssh -i $SSH_KEY "${NEW_USER}@${NEW_HOST}" "sudo docker exec ${NEW_CONTAINER} mysql -u ${NEW_DB_USER} -p'$(sudo grep -E '^DB_PASS=' ${NEW_REMOTE_DIR}/.env | cut -d= -f2)' --default-character-set=utf8mb4 ${NEW_DB_NAME} -e 'source /tmp/${DUMP_FILENAME}'"
if ($LASTEXITCODE -ne 0) { Die "Import into new-DEV failed." }
OK "DB imported on new-DEV"

Step "4/7  Clearing stale cache tables"
ssh -i $SSH_KEY "${NEW_USER}@${NEW_HOST}" "sudo docker exec ${NEW_CONTAINER} mysql -u ${NEW_DB_USER} -p'$(sudo grep -E '^DB_PASS=' ${NEW_REMOTE_DIR}/.env | cut -d= -f2)' ${NEW_DB_NAME} -e 'DELETE FROM objectcache; DELETE FROM l10n_cache;'"
OK "Cache tables cleared"

Step "5/7  Running MediaWiki update on new-DEV"
ssh -i $SSH_KEY "${NEW_USER}@${NEW_HOST}" "cd ${NEW_REMOTE_DIR}; sudo docker compose -f docker-compose.yml -f docker-compose.dev.yml up -d wikibase wikibase-sitelinks-init; sudo docker compose -f docker-compose.yml -f docker-compose.dev.yml exec -T wikibase php maintenance/update.php --quick; sudo docker compose -f docker-compose.yml -f docker-compose.dev.yml exec -T wikibase php maintenance/rebuildrecentchanges.php"
if ($LASTEXITCODE -ne 0) { Die "MediaWiki update on new-DEV failed." }
OK "Wiki update complete"

Step "6/7  Re-registering sitelinks and restarting new-DEV"
ssh -i $SSH_KEY "${NEW_USER}@${NEW_HOST}" "cd ${NEW_REMOTE_DIR}; sudo docker compose -f docker-compose.yml -f docker-compose.dev.yml restart wikibase-sitelinks-init; sudo docker compose -f docker-compose.yml -f docker-compose.dev.yml restart wikibase"
if ($LASTEXITCODE -ne 0) { Die "Restart on new-DEV failed." }
OK "new-DEV refreshed"

Step "7/7  Verification"
ssh -i $SSH_KEY "${NEW_USER}@${NEW_HOST}" "curl -s -o /dev/null -w 'wiki:%{http_code}\n' http://127.0.0.1:8080/wiki/Main_Page"
curl.exe -s -o NUL -w "external-wiki:%{http_code}`n" https://dev-climatekg.tibwiki.io/wiki/Main_Page
Write-Host ""
Write-Host "LOCAL -> new-DEV promotion complete." -ForegroundColor Green
Write-Host "This path does NOT use the old-DEV migration flow." -ForegroundColor Yellow

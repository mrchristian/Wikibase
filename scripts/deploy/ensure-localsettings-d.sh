#!/usr/bin/env bash
set -eu

# Ensure the WBS-generated configuration exists before we add project overrides.
if [ ! -f /config/LocalSettings.php ] || [ ! -f /config/InstanceSettings.php ]; then
    /var/www/html/extensions/WikibaseSuite/setup/setup.sh
fi

mkdir -p /config/LocalSettings.d

# The upstream WBS config generator writes /config/LocalSettings.php but does not
# automatically include project-local drop-ins. Add the project config bundle once
# so namespace and branding overrides remain active across rebuilds.
if [ -f /config/LocalSettings.php ] && ! grep -Fq "LocalSettings.d/*.php" /config/LocalSettings.php; then
    cat >> /config/LocalSettings.php <<'PHP'

# Project-local overrides installed from the repository.
foreach ( glob( __DIR__ . '/LocalSettings.d/*.php' ) as $projectConfigFile ) {
    require_once $projectConfigFile;
}
PHP
fi

# Optional job runner for Extension:UnlinkedWikibase (enabled with UNLINKED_JOBRUNNER=1).
# The stack runs with $wgJobRunRate = 0, so cache misses would otherwise never be filled.
# The loop only processes UnlinkedWikibaseFetch jobs (other queued jobs are left alone) and
# must run inside this container because the fetch job calls http://localhost/wiki/.
# Output goes to the container log (docker logs wikibase); it is quiet while the queue is empty.
if [ "${UNLINKED_JOBRUNNER:-0}" = "1" ]; then
    (
        sleep 90
        while true; do
            cd /var/www/html && php maintenance/run.php runJobs --type UnlinkedWikibaseFetch --maxjobs 50 >> /proc/1/fd/1 2>&1 < /dev/null || true
            sleep 30
        done
    ) &
fi

# Start the application with the standard PHP+Apache entrypoint used by the base image.
exec docker-php-entrypoint apache2-foreground "$@"

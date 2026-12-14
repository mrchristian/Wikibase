<?php
// Mounted on LOCAL (docker-compose.override.yml), DEV, TEST and PROD (docker-compose.<env>.yml)
// Extension:UnlinkedWikibase -- cached reads of OUR OWN Wikibase (not Wikidata).
// https://www.mediawiki.org/wiki/Extension:UnlinkedWikibase
//
// Lua (needs Scribunto, loaded in LocalSettings.sparql.php):
//   mw.ext.UnlinkedWikibase.getEntity( 'Q14' )   -- entity JSON, cached
//   mw.ext.UnlinkedWikibase.query( 'SELECT ...' ) -- SPARQL, cached
// Do NOT enable imitation mode: this wiki already runs the Wikibase extension.

if ( file_exists( "$IP/extensions/UnlinkedWikibase/extension.json" ) ) {
	wfLoadExtension( 'UnlinkedWikibase' );

	// The wiki fetches from itself: inside the container Apache listens on :80.
	// Entities: <base>/Special:EntityData/Q1.json ; API: <base minus /wiki>/w/api.php
	$wgUnlinkedWikibaseBaseUrl = 'http://localhost/wiki/';

	// Internal Blazegraph (same endpoint as LocalSettings.sparql.php).
	$wgUnlinkedWikibaseBaseQueryEndpoint = 'http://wdqs:9999/bigdata/namespace/wdq/sparql';

	// Short TTLs while experimenting; a stale copy is served if a refresh fails.
	$wgUnlinkedWikibaseQueryTTL = 300;
	$wgUnlinkedWikibaseEntityTTL = 300;

	// Durable cache in the database (objectcache table). The default main cache here is
	// APCu (per-process, not shared with CLI), so jobs run via runJobs would never be seen
	// by web requests. Note: a cache miss queues an 'UnlinkedWikibaseFetch' job and this
	// stack has $wgJobRunRate = 0, so the jobs need a runner. TEST and PROD set
	// UNLINKED_JOBRUNNER=1 (docker-compose.<env>.yml): scripts/deploy/ensure-localsettings-d.sh
	// then runs a background loop (every 30 s, UnlinkedWikibaseFetch jobs only). On LOCAL/DEV
	// run them manually:
	//   docker exec wikibase php maintenance/run.php runJobs --type UnlinkedWikibaseFetch
	$wgUnlinkedWikibaseCache = CACHE_DB;

	// Keep imitation mode OFF (conflicts with the real Wikibase extension).
	$wgUnlinkedWikibaseImitationMode = false;
}

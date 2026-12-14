<?php
// EXPERIMENT: LOCAL only (docker-compose.override.yml); not mounted on DEV/TEST/PROD
// Extension:Lockdown -- per-namespace / per-page-action / per-special-page access restrictions.
// https://www.mediawiki.org/wiki/Extension:Lockdown
//
// Loading the extension changes nothing by itself: restrictions only apply once a
// $wgNamespacePermissionLockdown / $wgSpecialPageLockdown / $wgActionLockdown rule is set.
// Examples (uncomment to try; NS_* constants or numeric namespace ids, e.g. 120 = Item):
//   $wgNamespacePermissionLockdown[NS_PROJECT]['read'] = [ 'sysop' ];   // project namespace readable by sysops only
//   $wgNamespacePermissionLockdown[NS_MAIN]['edit']    = [ 'sysop' ];   // main namespace editable by sysops only
//   $wgNamespacePermissionLockdown['*']['read']        = [ 'user' ];    // every namespace: logged-in users only
//   $wgSpecialPageLockdown['Statistics'] = [ 'sysop' ];
//   $wgActionLockdown['history'] = [ 'user' ];
// Limits: Lockdown does not secure search results, the API (partly), feeds, transclusion
// or other extensions' data (Wikibase items/SPARQL are separate). It is not a full
// access-control system; see the extension page before relying on it.

if ( file_exists( "$IP/extensions/Lockdown/extension.json" ) ) {
	wfLoadExtension( 'Lockdown' );
}

<?php
// Mounted on LOCAL (docker-compose.override.yml) and TEST (docker-compose.test.yml); not yet on DEV/PROD.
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

	// --- tdm-research: new namespace, readable by logged-in users only -------------------
	// Defined here (not in LocalSettings.namespaces.php, which is mounted on every
	// environment) so the namespace and its restriction always travel together; the
	// namespace must never exist on an environment without Lockdown. Move both when rolling out.
	// Even id = content namespace, odd id = its talk namespace (3000/3001 are IPCC).
	define( 'NS_TDM_RESEARCH',      3002 );
	define( 'NS_TDM_RESEARCH_TALK', 3003 );
	$wgExtraNamespaces[ NS_TDM_RESEARCH      ] = 'tdm-research';
	$wgExtraNamespaces[ NS_TDM_RESEARCH_TALK ] = 'tdm-research_talk';
	$wgNamespacesWithSubpages[ NS_TDM_RESEARCH      ] = true;
	$wgNamespacesWithSubpages[ NS_TDM_RESEARCH_TALK ] = true;

	// Logged-in users only: anonymous visitors cannot read pages in either namespace.
	// (Editing is already limited to logged-in users by LocalSettings.general.php.)
	$wgNamespacePermissionLockdown[ NS_TDM_RESEARCH      ]['read'] = [ 'user' ];
	$wgNamespacePermissionLockdown[ NS_TDM_RESEARCH_TALK ]['read'] = [ 'user' ];
}

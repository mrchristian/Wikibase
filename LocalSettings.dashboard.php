<?php
// Home page dashboard: five live count panels (Reports, Chapters, Authors, Glossary
// terms, Acronyms) on the Main Page. Styles and script are loaded on the Main Page only.
// Files: resources/dashboard/ckg-dashboard.{css,js} (mounted at /climatekg-resources).
// Page content: docs/dashboard-panels.wikitext (applied by scripts/apply-dashboard-panels.py).

if ( is_dir( '/climatekg-resources/dashboard' ) ) {
	$wgResourceModules['ext.climatekg.dashboard.styles'] = [
		'localBasePath' => '/climatekg-resources/dashboard',
		'remoteBasePath' => $wgScriptPath,
		'styles' => [ 'ckg-dashboard.css' ],
	];
	// Plotly.js (MIT, plotly.js-basic-dist-min 4.3.1, self-hosted so the home page loads no CDN script).
	// Loaded on demand by ckg-dashboard.js only when the page has a chart placeholder; the bundle is
	// the module's main package file and is read with require().
	$wgResourceModules['ext.climatekg.plotly'] = [
		'localBasePath' => '/climatekg-resources/dashboard',
		'remoteBasePath' => $wgScriptPath,
		'packageFiles' => [ 'plotly-basic.min.js' ],
	];
	$wgResourceModules['ext.climatekg.dashboard'] = [
		'localBasePath' => '/climatekg-resources/dashboard',
		'remoteBasePath' => $wgScriptPath,
		'scripts' => [ 'ckg-dashboard.js' ],
		'dependencies' => [ 'mediawiki.util' ],
	];

	$wgHooks['BeforePageDisplay'][] = static function ( \MediaWiki\Output\OutputPage $out, \Skin $skin ) {
		$title = $out->getTitle();
		if ( !$title || !$title->isMainPage() ) {
			return;
		}

		// Concept URI base = the public server URL (the same host the SPARQL data uses).
		$server = (string)getenv( 'MW_WG_SERVER' );
		if ( $server === '' ) {
			$server = (string)$GLOBALS['wgServer'];
		}
		if ( strpos( $server, '//' ) === 0 ) {
			$server = 'https:' . $server;
		}
		$server = rtrim( $server, '/' );

		// LOCAL runs the Query UI on a second port; remote hosts serve it under /query/ of the
		// same origin, so no cross-origin request is needed there.
		if ( parse_url( $server, PHP_URL_HOST ) === 'localhost' ) {
			$endpoint = 'http://localhost:8081/proxy/sparql';
			$queryUi = 'http://localhost:8081/';
		} else {
			$endpoint = '/query/proxy/sparql';
			$queryUi = '/query/';
		}

		$out->addJsConfigVars( 'wgClimateKGDashboard', [
			'endpoint' => $endpoint,
			'queryUi' => $queryUi,
			'entityBase' => $server . '/entity/',
			'propBase' => $server . '/prop/direct/',
			// Namespace of the IPCC report pages (LocalSettings.namespaces.php), for the "IPCC pages" panel.
			'ipccNamespace' => defined( 'NS_IPCC' ) ? NS_IPCC : 3000,
		] );
		$out->addModuleStyles( [ 'ext.climatekg.dashboard.styles' ] );
		$out->addModules( [ 'ext.climatekg.dashboard' ] );
	};
}

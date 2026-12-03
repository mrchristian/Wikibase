<?php
// Extension:UrlShortener
// https://www.mediawiki.org/wiki/Extension:UrlShortener

// Guard: if the running image predates the Dockerfile change that clones this
// extension, skip it instead of taking the whole wiki down (rebuild the image to enable it).
if ( file_exists( "$IP/extensions/UrlShortener/extension.json" ) ) {
	wfLoadExtension( 'UrlShortener' );

	// Pretty short links under /r/<code>.
	$wgUrlShortenerTemplate = '/r/$1';

	// Long SPARQL links can exceed the default 2000-byte limit.
	$wgUrlShortenerUrlSizeLimit = 8000;

	// Always generate QR codes for the shortened URL variant.
	$wgUrlShortenerQrCodeShortenLimit = 0;

	// LOCAL only: the Query UI runs on localhost:8081 while the wiki is on :8080,
	// and UrlShortener rejects non-standard ports unless explicitly allowed.
	// Remote environments serve the Query UI on the wiki host (443), so need nothing.
	if ( parse_url( $wgServer, PHP_URL_HOST ) === 'localhost' ) {
		$wgUrlShortenerAllowArbitraryPorts = true;
	}
}

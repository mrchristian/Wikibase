<?php
// Extension:UrlShortener
// https://www.mediawiki.org/wiki/Extension:UrlShortener

wfLoadExtension( 'UrlShortener' );

// Pretty short links under /r/<code>.
$wgUrlShortenerTemplate = '/r/$1';

// Long SPARQL links can exceed the default 2000-byte limit.
$wgUrlShortenerUrlSizeLimit = 8000;

// Always generate QR codes for the shortened URL variant.
$wgUrlShortenerQrCodeShortenLimit = 0;

<?php
# General site settings (localhost overrides)

$wgSitename = "ClimateKG";
$wgMetaNamespace = "ClimateKG";

$wgLogos = [
	'1x' => "$wgResourceBasePath/images/ckglogo1.png",
	'icon' => "$wgResourceBasePath/images/ckglogo1.svg",
];

# Minerva is the default skin on all environments (LOCAL, DEV, TEST, PROD), desktop and mobile.
# MobileFrontend also uses Minerva via $wgMFDefaultSkinClass below.
$wgDefaultSkin = 'minerva';

# OpenSearch / CirrusSearch backend wiring for the local Wikibase stack.
# These extensions are present in the WBS image and need to be enabled explicitly.
if ( file_exists( "$IP/extensions/Elastica/extension.json" ) ) {
	wfLoadExtension( 'Elastica' );
}
if ( file_exists( "$IP/extensions/CirrusSearch/extension.json" ) ) {
	wfLoadExtension( 'CirrusSearch' );
}
if ( file_exists( "$IP/extensions/WikibaseCirrusSearch/extension.json" ) ) {
	wfLoadExtension( 'WikibaseCirrusSearch' );
	$wgWBCSUseCirrus = true;
}

$wgSearchType = 'CirrusSearch';
$wgCirrusSearchServers = [
	[
		'host' => 'opensearch',
		'port' => 9200,
		'transport' => 'http',
		'path' => '',
	],
];
$wgCirrusSearchIndexBaseName = 'mywiki';

# Enable MobileFrontend explicitly when the extension is available in the image.
# This keeps the container bootable even before the mobile extension is added,
# but it configures the site to use the installed Minerva mobile skin once present.
if ( file_exists( "$IP/extensions/MobileFrontend/extension.json" ) ) {
	wfLoadExtension( 'MobileFrontend' );
	$wgMFDefaultSkinClass = 'SkinMinerva';
	$wgMFAutodetectMobileView = true;
	$wgMFShowMobileViewToTablets = true;
	$wgMFVaryOnUA = true;

	# Mobile view (Minerva): show article section headings expanded by default instead of collapsed.
	# Users can still change this in their mobile preferences.
	$wgDefaultUserOptions['mf-expand-sections'] = 1;
}

# Minerva "More" (ellipsis) page-actions menu (What links here, Permanent link, Page information, shortened URL).
# Minerva's default is on only for AMC mode and logged-in users; "base" => true also gives it to anonymous
# visitors in the mobile view, matching the desktop Minerva.
$wgMinervaOverflowInPageActions = [ 'base' => true, 'amc' => true, 'loggedin' => true ];

# Permissions hardening: anonymous visitors are read-only.
# Logged-in users retain standard editing rights.
$wgGroupPermissions['*']['edit'] = false;
$wgGroupPermissions['*']['createpage'] = false;
$wgGroupPermissions['*']['createtalk'] = false;
$wgGroupPermissions['*']['createaccount'] = false;

$wgGroupPermissions['user']['edit'] = true;
$wgGroupPermissions['user']['createpage'] = true;
$wgGroupPermissions['user']['createtalk'] = true;

# Default Vector Appearance menu to collapsed on all hosts.
# This primarily affects anonymous users and users without an explicit saved preference.
$wgHooks['SetupAfterCache'][] = static function () {
	global $wgDefaultUserOptions;
	$wgDefaultUserOptions['vector-appearance-pinned'] = 0;
};

# Hide Vector Appearance controls for anonymous users on all hosts.
$wgHooks['BeforePageDisplay'][] = static function ( OutputPage $out, Skin $skin ) {
	if ( $out->getUser()->isRegistered() ) {
		return true;
	}

	$out->addInlineStyle(
		'#vector-appearance-dropdown,' .
		'.vector-appearance-landmark,' .
		'#vector-appearance-pinned-container{display:none !important;}'
	);

	return true;
};

# Meta description (search results and link previews). MediaWiki emits none by default.
# - Main Page: a fixed summary of the site.
# - Other pages: "<page title> - <short site summary>", so every page has its own, non-empty description.
# - Special pages, actions other than view, and pages that already set a description (e.g. through an
#   extension) are left alone. Open Graph tags give the same text to link previews (chat, social).
$wgHooks['BeforePageDisplay'][] = static function ( OutputPage $out, Skin $skin ) {
	if ( $out->getRequest()->getVal( 'action', 'view' ) !== 'view' ) {
		return true;
	}
	$title = $out->getTitle();
	if ( !$title || $title->isSpecialPage() || !$title->exists() ) {
		return true;
	}
	foreach ( $out->getMetaTags() as $tag ) {
		if ( ( $tag[0] ?? '' ) === 'description' ) {
			return true;
		}
	}

	$site = 'ClimateKG is a knowledge graph for the IPCC Sixth Assessment Report (AR6): browse the full text, '
		. 'query the data with SPARQL, and explore chapters, authors, glossary terms and acronyms.';
	if ( $title->isMainPage() ) {
		$description = $site;
	} else {
		$description = $title->getPrefixedText() . ' - ' . $site;
	}
	if ( mb_strlen( $description ) > 300 ) {
		$description = mb_substr( $description, 0, 297 ) . '...';
	}

	$out->addMeta( 'description', $description );
	$out->addMeta( 'og:description', $description );
	$out->addMeta( 'og:title', $title->isMainPage() ? 'ClimateKG' : $title->getPrefixedText() . ' - ClimateKG' );
	$out->addMeta( 'og:site_name', 'ClimateKG' );
	$out->addMeta( 'og:type', 'website' );
	$out->addMeta( 'twitter:card', 'summary' );

	return true;
};

# Logged-out visitors should not see the Vector Add languages menu.
$wgVectorLanguageInHeader = [
	'logged_in' => true,
	'logged_out' => false,
];

# Footer links (standard SkinAddFooterLinks hook): Data protection, Imprint and Accessibility statement.
# About, Disclaimers and Privacy policy use MediaWiki's built-in message slots (defaults).
$wgHooks['SkinAddFooterLinks'][] = static function ( Skin $skin, string $key, array &$footerItems ) {
	if ( $key !== 'places' ) {
		return;
	}

	$links = [
		'data-protection' => [ 'Project:Data protection', 'Data protection' ],
		'imprint' => [ 'Imprint', 'Imprint' ],
		'accessibility' => [ 'Accessibility statement', 'Accessibility statement' ],
	];

	foreach ( $links as $id => [ $pageName, $label ] ) {
		$title = \MediaWiki\Title\Title::newFromText( $pageName );
		if ( !$title ) {
			continue;
		}
		$footerItems[$id] = \MediaWiki\Html\Html::element(
			'a',
			[ 'href' => $title->getLocalURL() ],
			$label
		);
	}
};

# Minerva hides the About footer link (duplicate of the hamburger menu entry); show it first in the footer.
# The SkinAddFooterLinks hook cannot reorder existing items, so order is set with CSS flex.
# Also hide mobile menu duplicates and keep custom report-header covers at their natural aspect ratio.
$wgHooks['BeforePageDisplay'][] = static function ( OutputPage $out, Skin $skin ) {
	if ( in_array( $skin->getSkinName(), [ 'minerva', 'vector-2022' ], true ) ) {
		$out->addInlineStyle(
			'#footer-places{display:flex;flex-wrap:wrap;}' .
			'#footer-places-about{display:inline-block !important;order:-1;}'
		);
	}

	# Desktop (Vector 2022): hide the Disclaimers footer item (the hook can only add items, not remove them).
	if ( $skin->getSkinName() === 'vector-2022' ) {
		$out->addInlineStyle( '#footer-places-disclaimers,#n-randompage{display:none !important;}' );
	}

	if ( $skin->getSkinName() === 'minerva' ) {
		$out->addInlineStyle(
			'.menu__item--about,.menu__item--disclaimers{display:none !important;}' .
			'.toggle-list-item:has(>.menu__item--random),.toggle-list-item:has(>.menu__item--speechBubbles){display:none !important;}' .
			'.skin-minerva .rh-banner-top{display:block;}' .
			'.skin-minerva .rh-banner-img{display:block;width:auto;min-width:0;padding:12px 12px 0;border-right:none;border-bottom:1px solid #1a2260;}' .
			'.skin-minerva .rh-banner-img img{display:block;width:auto;max-width:100%;height:auto;margin:0 auto;}' .
			'.skin-minerva .rh-banner-right{display:block;}'
		);
	}
};

# Minerva desktop: add the UrlShortener "Get shortened URL" (short link + QR code) entry to the page-actions
# overflow menu. The extension only adds it when MobileFrontend's mobile view is active, so Minerva used as
# the desktop skin would otherwise lack it. Same item and icon as the mobile view; the extension's
# ext.urlShortener.toolbar module (already loaded on all pages) opens the short link + QR code dialog.
$wgHooks['SkinTemplateNavigation::Universal'][] = static function ( $sktemplate, array &$links ) {
	if (
		$sktemplate->getSkinName() !== 'minerva'
		|| !\ExtensionRegistry::getInstance()->isLoaded( 'UrlShortener' )
		|| $sktemplate->getTitle()->isSpecial( 'UrlShortener' )
		|| !$sktemplate->getAuthority()->isAllowed( 'urlshortener-create-url' )
	) {
		return;
	}

	$query = $sktemplate->getRequest()->getQueryValues();
	unset( $query['title'] );
	$fullUrl = $sktemplate->getTitle()->getFullURL( $query, false, PROTO_CANONICAL );

	$links['actions']['urlshortener'] = [
		'icon' => 'qrCode',
		'href' => \MediaWiki\SpecialPage\SpecialPage::getTitleFor( 'UrlShortener' )->getLocalURL( [ 'url' => $fullUrl ] ),
		'text' => $sktemplate->msg( 'urlshortener-toolbox' )->plain(),
	];
};

# Increase multi-language string length limit so full definitions fit in descriptions.
# Default is 250; raising to 2500 accommodates the longest IPCC glossary entry (~2103 chars).
$wgWBRepoSettings['string-limits']['multilang']['length'] = 2500;

# Increase monolingualtext property value limit (default 400) for IPCC definition statements.
$wgWBRepoSettings['string-limits']['VT:monolingualtext']['length'] = 2500;

# Increase string property value limit (default 400) to accommodate DOI abstracts (~1100 chars).
$wgWBRepoSettings['string-limits']['VT:string']['length'] = 2500;

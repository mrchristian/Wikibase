/**
 * ClimateKG home page dashboard: fills the six count panels.
 *   From the SPARQL endpoint: Chapters, Authors, Glossary terms, Acronyms.
 *   From the MediaWiki API of the same wiki: Images (JPEG and PNG files), counted live, and
 *   IPCC words (words in all pages of the IPCC namespace), read from the number stored in
 *   MediaWiki:Ckg-ipcc-words by scripts/count-ipcc-words.py. These two are wiki content,
 *   not graph data.
 *
 * Also builds the AR6 graph to the right of the home page heading ("ClimateKG is a knowledge
 * graph for the IPCC's Sixth Assessment Report (AR6)"): one node per report, each linked to the
 * report series AR6. It wraps the existing .climatekg-home-intro block, so the page text is not
 * touched and a later edit of the heading cannot break it.
 *
 * Loaded on the Main Page only (see LocalSettings.dashboard.php). The endpoint, the
 * Query UI address and the wiki's concept-URI base come from mw.config
 * ("wgClimateKGDashboard") so the same file works on LOCAL, DEV, TEST and PROD.
 * The DOM is built with textContent only (no HTML injection).
 */
( function () {
	'use strict';

	var cfg = mw.config.get( 'wgClimateKGDashboard' );
	if ( !cfg ) {
		return;
	}

	// The count panels and the graph are independent: each one is skipped when its markup is absent.
	var hasDashboard = !!document.getElementById( 'ckg-dashboard' );

	var E = cfg.entityBase;
	var P = cfg.propBase;

	// The wikitext links to {{SERVER}}/query/, which is right on DEV/TEST/PROD but not on LOCAL
	// (Query UI on :8081). Point the link at the configured Query UI everywhere.
	var noteLink = document.querySelector( '#ckg-dashboard .ckg-dashboard-note a' );
	if ( noteLink ) {
		noteLink.href = cfg.queryUi;
	}

	// One SPARQL panel = one cheap COUNT query (about 0.2 s each). The type ids are the same on
	// every environment: Q6 Chapter, Q3998 Author, Q2087 Acronym, Q1 Category.
	// Glossary terms are the Q1 items that carry a definition (P13); plain topic tags do not.
	var PANELS = {
		chapters: { where: '?s <' + P + 'P1> <' + E + 'Q6> .' },
		authors: { where: '?s <' + P + 'P1> <' + E + 'Q3998> .' },
		glossary: { where: '?s <' + P + 'P1> <' + E + 'Q1> ; <' + P + 'P13> ?d .' },
		acronyms: { where: '?s <' + P + 'P1> <' + E + 'Q2087> .' }
	};

	// Panels counted with the MediaWiki API (same origin as the page, so no CORS).
	// images: files whose MIME type is image/jpeg or image/png (SVG drawings are not counted).
	//         Special:MIMESearch takes only one type, so Browse opens Special:MediaStatistics,
	//         which lists the JPEG and PNG totals (and sizes).
	var WIKI_PANELS = {
		images: {
			list: 'allimages',
			params: { aimime: 'image/jpeg|image/png', aiprop: '', ailimit: 'max' },
			continueKey: 'aicontinue',
			browse: mw.util.getUrl( 'Special:MediaStatistics' )
		}
	};

	// ipcc: the word count of the IPCC namespace. 99 pages hold about 61 MB of wikitext, far too
	// much to read on every page view, so scripts/count-ipcc-words.py counts the rendered text
	// once and stores  <words>|<date>|<pages>  as the text of this wiki page.
	var WORDS = {
		id: 'ipcc',
		page: 'MediaWiki:Ckg-ipcc-words',
		browse: mw.util.getUrl( 'Special:AllPages', { namespace: String( cfg.ipccNamespace ) } )
	};

	function sparql( query ) {
		// No custom headers: a plain GET stays a "simple" request, so no CORS preflight.
		// ckg=dash marks the home page's own queries: the proxy may cache these for a few minutes
		// (the Query UI's queries carry no marker and are never cached). Harmless where no cache exists.
		return fetch( cfg.endpoint + '?format=json&ckg=dash&query=' + encodeURIComponent( query ) )
			.then( function ( response ) {
				if ( !response.ok ) {
					throw new Error( 'HTTP ' + response.status );
				}
				return response.json();
			} )
			.then( function ( data ) {
				return data.results.bindings;
			} );
	}

	function card( id ) {
		return document.getElementById( 'ckg-stat-' + id );
	}

	function setValue( id, text, failed ) {
		var el = card( id );
		if ( !el ) {
			return;
		}
		var value = el.querySelector( '.ckg-stat-value' );
		if ( value ) {
			value.textContent = text;
		}
		el.classList.remove( 'ckg-loading' );
		if ( failed ) {
			el.classList.add( 'ckg-error' );
		}
	}

	function addBrowseLink( id, panel ) {
		var el = card( id );
		if ( !el || el.querySelector( '.ckg-stat-link' ) ) {
			return;
		}
		var list = 'SELECT ?item ?itemLabel WHERE { ' +
			panel.where.replace( /\?s\b/g, '?item' ) +
			' SERVICE wikibase:label { bd:serviceParam wikibase:language "en". } } ' +
			'ORDER BY ?itemLabel LIMIT 500';
		var a = document.createElement( 'a' );
		a.className = 'ckg-stat-link';
		a.href = cfg.queryUi + '#' + encodeURIComponent( list );
		a.textContent = 'Browse \u2192';
		el.appendChild( a );
	}

	// Count the members of an API list module by following the continuation (500 per request
	// for anonymous users). Stops after 20 requests so a runaway never loops forever.
	function countApiList( panel ) {
		var total = 0;
		var requests = 0;

		function step( cont ) {
			var query = {
				action: 'query',
				format: 'json',
				formatversion: '2',
				list: panel.list
			};
			var key;
			for ( key in panel.params ) {
				query[ key ] = panel.params[ key ];
			}
			if ( cont ) {
				for ( key in cont ) {
					query[ key ] = cont[ key ];
				}
			}
			var parts = [];
			for ( key in query ) {
				parts.push( encodeURIComponent( key ) + '=' + encodeURIComponent( query[ key ] ) );
			}
			return fetch( mw.util.wikiScript( 'api' ) + '?' + parts.join( '&' ) )
				.then( function ( response ) {
					if ( !response.ok ) {
						throw new Error( 'HTTP ' + response.status );
					}
					return response.json();
				} )
				.then( function ( data ) {
					if ( !data.query ) {
						throw new Error( 'no query result' );
					}
					total += ( data.query[ panel.list ] || [] ).length;
					requests++;
					if ( data.continue && requests < 20 ) {
						return step( data.continue );
					}
					return total;
				} );
		}

		return step( null );
	}

	function addLink( id, href ) {
		var el = card( id );
		if ( !el || el.querySelector( '.ckg-stat-link' ) ) {
			return;
		}
		var a = document.createElement( 'a' );
		a.className = 'ckg-stat-link';
		a.href = href;
		a.textContent = 'Browse \u2192';
		el.appendChild( a );
	}

	( hasDashboard ? Object.keys( PANELS ) : [] ).forEach( function ( id ) {
		var panel = PANELS[ id ];
		sparql( 'SELECT (COUNT(DISTINCT ?s) AS ?n) WHERE { ' + panel.where + ' }' )
			.then( function ( rows ) {
				var n = rows[ 0 ] && rows[ 0 ].n ? parseInt( rows[ 0 ].n.value, 10 ) : 0;
				setValue( id, n.toLocaleString() );
				addBrowseLink( id, panel );
			} )
			.catch( function () {
				setValue( id, '?', true );
			} );
	} );

	( hasDashboard ? Object.keys( WIKI_PANELS ) : [] ).forEach( function ( id ) {
		var panel = WIKI_PANELS[ id ];
		countApiList( panel )
			.then( function ( n ) {
				setValue( id, n.toLocaleString() );
				addLink( id, panel.browse );
			} )
			.catch( function () {
				setValue( id, '?', true );
			} );
	} );

	function loadWords() {
		var url = mw.util.wikiScript( 'api' ) + '?action=query&format=json&formatversion=2' +
			'&prop=revisions&rvprop=content&rvslots=main&titles=' + encodeURIComponent( WORDS.page );
		fetch( url )
			.then( function ( response ) {
				if ( !response.ok ) {
					throw new Error( 'HTTP ' + response.status );
				}
				return response.json();
			} )
			.then( function ( data ) {
				var page = data.query.pages[ 0 ];
				if ( page.missing || !page.revisions ) {
					throw new Error( 'word count not stored yet' );
				}
				// Stored as <words>|<date counted>|<pages counted>
				var parts = page.revisions[ 0 ].slots.main.content.trim().split( '|' );
				var n = parseInt( parts[ 0 ], 10 );
				if ( isNaN( n ) ) {
					throw new Error( 'bad word count' );
				}
				setValue( WORDS.id, n.toLocaleString() );
				var el = card( WORDS.id );
				if ( el && parts[ 1 ] ) {
					el.title = 'Words in the text of ' + ( parts[ 2 ] || 'all' ) + ' IPCC pages, counted ' + parts[ 1 ];
				}
				addLink( WORDS.id, WORDS.browse );
			} )
			.catch( function () {
				setValue( WORDS.id, '?', true );
			} );
	}

	if ( hasDashboard ) {
		loadWords();
	}

	// ---- AR6 graph next to the home page heading --------------------------------------------
	// Mirrors docs/sparql/ar6-reports-graph.rq (that file is the readable reference copy).
	// One node per report (P1 = Q4), linked by "part of" (P3) to the report series (Q3) whose
	// English alias is "AR6". Every report has ONE alias holding two names, "IPCC_AR6; IPCC_AR6_WGI",
	// so its node shows the part after "; IPCC_AR6_" (WGI, WGII, ..., SROCC). The ?rgb column colours the series node.
	var SKOS = 'http://www.w3.org/2004/02/skos/core#';
	var GRAPH_WHERE =
		'?item <' + P + 'P1> <' + E + 'Q4> ; <' + P + 'P3> ?linkTo ; <' + SKOS + 'altLabel> ?alias . ' +
		'?linkTo <' + P + 'P1> <' + E + 'Q3> ; <' + SKOS + 'altLabel> ?series . ' +
		'FILTER( LANG( ?alias ) = "en" && CONTAINS( ?alias, "; IPCC_AR6_" ) ) ' +
		'FILTER( LANG( ?series ) = "en" && STR( ?series ) = "AR6" ) ';
	var GRAPH_QUERY = '#defaultView:Graph\n' +
		'SELECT DISTINCT ?item ?itemLabel ?linkTo ?linkToLabel ?rgb WHERE { ' + GRAPH_WHERE +
		'BIND( STRAFTER( STR( ?alias ), "; IPCC_AR6_" ) AS ?itemLabel ) ' +
		'BIND( STR( ?series ) AS ?linkToLabel ) ' +
		'BIND( "2D8DD4" AS ?rgb ) }';

	function buildHeroGraph() {
		var intro = document.querySelector( '.climatekg-home-intro' );
		if ( !intro || intro.querySelector( '.ckg-hero-graph' ) ) {
			return;
		}

		// Left column: everything that is already in the intro block (heading, button).
		var text = document.createElement( 'div' );
		text.className = 'ckg-hero-text';
		while ( intro.firstChild ) {
			text.appendChild( intro.firstChild );
		}
		intro.appendChild( text );
		intro.classList.add( 'ckg-hero' );

		// Right column: the graph, drawn by the Query UI's embed view.
		var box = document.createElement( 'div' );
		box.className = 'ckg-hero-graph';

		var label = document.createElement( 'div' );
		label.className = 'ckg-hero-label';
		label.textContent = 'AR6 and its reports';

		var frame = document.createElement( 'iframe' );
		frame.title = 'Graph: AR6 and its reports';
		frame.loading = 'lazy';
		frame.setAttribute( 'sandbox', 'allow-scripts allow-same-origin allow-popups allow-popups-to-escape-sandbox' );
		frame.src = cfg.queryUi + 'embed.html#' + encodeURIComponent( GRAPH_QUERY );

		var open = document.createElement( 'a' );
		open.className = 'ckg-hero-open';
		open.href = cfg.queryUi + '#' + encodeURIComponent( GRAPH_QUERY );
		open.textContent = 'Open in Query Service \u2192';

		box.appendChild( label );
		box.appendChild( frame );
		box.appendChild( open );
		intro.appendChild( box );

		// The label states the number of reports in the graph, counted with the same pattern.
		sparql( 'SELECT ( COUNT( DISTINCT ?item ) AS ?n ) WHERE { ' + GRAPH_WHERE + '}' )
			.then( function ( rows ) {
				var n = rows[ 0 ] && rows[ 0 ].n ? parseInt( rows[ 0 ].n.value, 10 ) : 0;
				if ( n > 0 ) {
					label.textContent = 'AR6 and its ' + n + ' reports';
				}
			} )
			.catch( function () {
				// keep the generic label
			} );
	}

	buildHeroGraph();

	// ---- Authors-by-country chart in the "Citizen Science Projects" card ----------------------
	// Plotly bar chart of the 15 countries with most authors, India highlighted (same chart as the
	// last one of research_data/data-vis/gender-distribution-simple.ipynb in the Data Bench).
	// Authors are counted once by ClimateKG Author ID (P20), country = citizenship (P24).
	function buildIndiaChart() {
		var host = document.getElementById( 'ckg-india-chart' );
		if ( !host ) {
			return;
		}

		function fail() {
			host.textContent = 'The chart could not be loaded.';
			host.classList.remove( 'ckg-chart-loading' );
		}

		var byCountry = sparql(
			'SELECT ?c ( COUNT( DISTINCT ?id ) AS ?n ) WHERE { ' +
			'?a <' + P + 'P1> <' + E + 'Q3998> ; <' + P + 'P20> ?id ; <' + P + 'P24> ?c } ' +
			'GROUP BY ?c ORDER BY DESC( ?n ) LIMIT 15'
		);
		var total = sparql(
			'SELECT ( COUNT( DISTINCT ?id ) AS ?n ) WHERE { ' +
			'?a <' + P + 'P1> <' + E + 'Q3998> ; <' + P + 'P20> ?id }'
		);
		// Plotly (about 1.2 MB of script to parse) is only loaded when the chart is about to scroll
		// into view, so it does not compete with the count panels and the graph on first paint.
		// The SPARQL data above is fetched straight away (small, and cached by the proxy).
		var plotly = new Promise( function ( resolve ) {
			function start() {
				resolve( mw.loader.using( 'ext.climatekg.plotly' ).then( function ( req ) {
					return req( 'ext.climatekg.plotly' );
				} ) );
			}
			if ( !( 'IntersectionObserver' in window ) ) {
				start();
				return;
			}
			var observer = new IntersectionObserver( function ( entries ) {
				if ( entries.some( function ( entry ) {
					return entry.isIntersecting;
				} ) ) {
					observer.disconnect();
					start();
				}
			}, { rootMargin: '400px 0px' } );
			observer.observe( host );
		} );

		Promise.all( [ byCountry, total, plotly ] ).then( function ( r ) {
			var rows = r[ 0 ].map( function ( b ) {
				return { country: b.c.value, count: parseInt( b.n.value, 10 ) };
			} );
			var all = parseInt( r[ 1 ][ 0 ].n.value, 10 );
			var Plotly = r[ 2 ];
			if ( !rows.length || !all ) {
				throw new Error( 'no data' );
			}

			var india = rows.filter( function ( x ) {
				return x.country === 'India';
			} )[ 0 ];
			var indiaCount = india ? india.count : 0;
			var pct = function ( n ) {
				return ( n / all * 100 ).toFixed( 1 );
			};

			// Horizontal bars (largest on top) so the 15 country names stay readable in a narrow card.
			function trace( name, color, isIndia ) {
				var part = rows.filter( function ( x ) {
					return ( x.country === 'India' ) === isIndia;
				} );
				return {
					type: 'bar',
					orientation: 'h',
					name: name,
					x: part.map( function ( x ) {
						return x.count;
					} ),
					y: part.map( function ( x ) {
						return x.country;
					} ),
					text: part.map( function ( x ) {
						return x.count + ' (' + pct( x.count ) + '%)';
					} ),
					textposition: 'outside',
					cliponaxis: false,
					hoverinfo: 'y+text',
					marker: { color: color }
				};
			}

			host.textContent = '';
			host.classList.remove( 'ckg-chart-loading' );
			host.setAttribute( 'aria-label', 'Bar chart: IPCC AR6 authors from India, ' + indiaCount +
				' (' + pct( indiaCount ) + '% of ' + all + ' unique authors), shown among the 15 countries with most authors.' );
			Plotly.newPlot( host, [ trace( 'India', '#E07B39', true ), trace( 'Other countries', '#5B8DB8', false ) ], {
				title: { text: '<b>Authors from India: ' + indiaCount + ' (' + pct( indiaCount ) + '%)</b><br>' +
					'<sub>of ' + all + ' unique IPCC AR6 authors; top 15 countries</sub>', font: { size: 13 }, x: 0.02, xanchor: 'left' },
				barmode: 'overlay',
				height: 460,
				margin: { l: 78, r: 70, t: 60, b: 50 },
				font: { size: 11 },
				xaxis: { title: { text: 'Number of authors' }, range: [ 0, rows[ 0 ].count * 1.35 ], fixedrange: true },
				yaxis: { autorange: 'reversed', fixedrange: true },
				legend: { orientation: 'h', x: 0.5, xanchor: 'center', y: -0.14 },
				paper_bgcolor: 'rgba(0,0,0,0)',
				plot_bgcolor: 'rgba(0,0,0,0)'
			}, { responsive: true, displayModeBar: false } );
		} ).catch( fail );
	}

	buildIndiaChart();
}() );

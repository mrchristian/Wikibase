// Runs the self-hosted Mermaid bundle (mermaid-code.json = text of mermaid.min.js).
// ResourceLoader's JS minifier breaks the bundle (it splits lines inside arrow functions), so the
// bundle travels as a string and is executed as a global script, which also gives it its expected
// global scope.
( function () {
	var s = document.createElement( 'script' );
	s.text = require( './mermaid-code.json' );
	document.head.appendChild( s );
	module.exports = window.mermaid;
}() );

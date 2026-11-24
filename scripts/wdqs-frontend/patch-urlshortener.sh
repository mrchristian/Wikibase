#!/bin/sh
# Adds a "local" URL shortener provider to the WDQS Query UI.
#
# The upstream UI only knows tinyurl / wmf / wikibeta. The "local" provider
# calls action=shortenurl on this wiki's own API (api.wikibase.uri from
# custom-config.json), i.e. the MediaWiki UrlShortener extension. It covers
# every short link in the UI: "Link > Short URL to this query" and
# "Short URL to result" (full UI) and the embed view.
#
# Enable per environment with  "urlShortener": "local"  in wdqs-custom-config*.json.
# The script fails the image build if upstream changes and an anchor is missing.
set -eu

DIR=/usr/share/nginx/html/wikibase

patch_file() {
    f="$DIR/$1"
    # 1. constructor takes the wiki API URL as 2nd argument
    sed -i 's#function r(t){this._service=e\[t\]||this._badService}#function r(t,a){this._apiUri=a;this._service=e[t]||this._badService}#' "$f"
    # 2. register the "local" provider
    sed -i 's#wikibeta:function(t){return this._getWikiShort(t,"en.wikipedia.beta.wmflabs.org")}}#wikibeta:function(t){return this._getWikiShort(t,"en.wikipedia.beta.wmflabs.org")},local:function(t){return this._getWikiShort(t,this._apiUri)}}#' "$f"
    # 3. allow a full API URL (not just a hostname) in _getWikiShort
    sed -i 's#url:"https://"+r+"/w/api.php"#url:r.indexOf("/")>=0?r:"https://"+r+"/w/api.php"#' "$f"
    # 4. pass api.wikibase.uri when the shortener is created
    sed -i 's#UrlShortener(e\.api\.urlShortener)#UrlShortener(e.api.urlShortener,e.api.wikibase.uri)#' "$f"

    for needle in \
        'function r(t,a){this._apiUri=a;' \
        'local:function(t){return this._getWikiShort(t,this._apiUri)}' \
        'r.indexOf("/")>=0?r:"https://"' \
        'UrlShortener(e.api.urlShortener,e.api.wikibase.uri)'
    do
        if ! grep -qF "$needle" "$f"; then
            echo "patch-urlshortener: anchor not found in $f: $needle" >&2
            exit 1
        fi
    done
}

patch_file init.mjs
patch_file embedInit.mjs
echo "patch-urlshortener: OK"

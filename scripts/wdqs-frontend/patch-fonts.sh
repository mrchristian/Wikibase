#!/bin/sh
# Query UI icon-font loading (Lighthouse "Font display" insight).
#
# The upstream CSS declares Glyphicons Halflings, FontAwesome and gijgo-material
# without font-display, so icons stay blocked until the font file arrives. This:
#   1. adds font-display:swap to every @font-face in the built CSS
#   2. preloads the two woff2 icon fonts the UI always uses, so they download in
#      parallel with the stylesheet instead of after it
# The script fails the image build if upstream changes and an anchor is missing.
set -eu

DIR=/usr/share/nginx/html

for f in "$DIR"/css/*.css; do
    sed -i 's|@font-face{|@font-face{font-display:swap;|g' "$f"
    grep -q '@font-face{font-display:swap;font-family:"Glyphicons Halflings"' "$f" \
        || { echo "patch-fonts: glyphicons @font-face not patched in $f" >&2; exit 1; }
done

# '|' is the sed delimiter so the URLs need no escaping.
PRELOAD='<link rel="preload" href="fonts/glyphicons-halflings-regular.woff2" as="font" type="font/woff2" crossorigin><link rel="preload" href="fonts/fontawesome-webfont.woff2?v=4.7.0" as="font" type="font/woff2" crossorigin>'
for page in index.html embed.html; do
    sed -i "s|<link rel=\"stylesheet\" href=\"css/|${PRELOAD}<link rel=\"stylesheet\" href=\"css/|" "$DIR/$page"
    grep -q 'rel="preload" href="fonts/glyphicons-halflings-regular.woff2"' "$DIR/$page" \
        || { echo "patch-fonts: preload not added to $page" >&2; exit 1; }
done
#!/bin/sh
set -eu
node=$1
renderer=$2
split=$3
shift 3
# Binaryen ships the tool and its shared libraries in one filegroup.
binaryen=
while [ "$1" != -- ]; do
    case "$1" in */bin/wasm-split) binaryen=$1 ;; esac
    shift
done
test -x "$binaryen"
site=$2
shift 2
for page do
    "$node" "$renderer" "$site" "$page"
    # Isomer chooses the number and names of screens from the layout.
    # WebCapture verifies which screen is actually visible at each width.
    grep -Eq '<div data-iso-prebuilt="[^"]+"' "$site/$page"
done

# Profile every entry point together so that opening the Gallery from
# Examples can use the same cached module. Isomer restamps the entire site
# and writes the parts at its root. Keep them beside the Gallery runtime.
cp "$site/app/app.wasm" "$site/app.wasm"
chmod u+w "$site/app.wasm" "$site/app"
find "$site/app" -type f \( -name '*.html' -o -name '*.js' \) -exec chmod u+w {} +
"$split" --wasm-split "$binaryen" --node "$node" --prerender "$renderer" \
    "$site" "$@" app/index.html
mv -f "$site"/app*.wasm "$site/app/"

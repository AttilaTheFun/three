#!/bin/sh
set -eu
node=$1
renderer=$2
site=$3
shift 3
for page do
    "$node" "$renderer" "$site" "$page"
    grep -q 'data-iso-prebuilt="phone"' "$site/$page"
    grep -q 'data-iso-prebuilt="desktop"' "$site/$page"
done

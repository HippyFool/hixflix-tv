#!/bin/bash
# Builds HixFlix for LG TVs: Moonfin for Smart TVs at a known version, with HixFlix as its Home. Needs Node 22 or newer.
# Leaves lg/out/hixflix-lg.ipk. Add a path to keep the work folder; HixFlix can be pointed elsewhere with VITE_HIXFLIX_URL.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
commit=25c2de35cc60cfb8589c02e2c0202aba12ae74ce
work="${1:-$(mktemp -d)}"
git init -q "$work" && cd "$work"
git fetch -q --depth 1 https://github.com/Moonfin-Client/Smart-TV.git "$commit" && git checkout -q -f FETCH_HEAD
git apply "$here/moonfin.patch"
mkdir -p src/hixflix && cp "$here"/src/* src/hixflix/
cp "$here"/art/icon-*.png "$here/art/splash.png" packaging/webos/
cp "$here/art/logo-and-text.webp" public/resources/
npm ci --no-audit --no-fund
npm install --no-save --no-audit --no-fund @webos-tools/cli@3.2.6
npm run check
npm run build:webos & legacy=$!
npm run build:webos:modern
wait $legacy
PATH="$PWD/node_modules/.bin:$PATH" node scripts/package.mjs webos
mkdir -p "$here/out" && cp out/hixflix-lg.ipk "$here/out/"

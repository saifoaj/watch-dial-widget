#!/usr/bin/env bash
# Pulls the three.js pieces dial-3d.html needs into ./vendor (gitignored).
# The standalone file that bundle.py writes does not need this folder at runtime.
set -euo pipefail
cd "$(dirname "$0")"
V=0.170.0
B="https://cdn.jsdelivr.net/npm/three@$V"
mkdir -p vendor
fetch() { curl -sfL "$B/$1" -o "vendor/$2" && printf '  %-22s %8s bytes\n' "$2" "$(wc -c < "vendor/$2")"; }
echo "three.js $V ->"
fetch build/three.module.js                              three.module.js
fetch examples/jsm/controls/OrbitControls.js             OrbitControls.js
fetch examples/jsm/loaders/FontLoader.js                 FontLoader.js
fetch examples/jsm/geometries/TextGeometry.js            TextGeometry.js
fetch examples/fonts/helvetiker_regular.typeface.json    helvetiker.json

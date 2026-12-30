#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
OUT="$(mktemp -d)"; trap 'rm -rf "$OUT"' EXIT
swiftc -O -swift-version 5 Shared/Movement.swift Shared/MoonSetting.swift Shared/Quantieme.swift Shared/Schedule.swift Shared/Daylight.swift Shared/Strap.swift Sources/Show.swift Sources/StrapChange.swift Sources/Travel.swift Sources/Flip.swift Sources/Sway.swift Sources/Soundtrack.swift Sources/Artwork.swift Sources/Works.swift Tests/main.swift -o "$OUT/t" && "$OUT/t"

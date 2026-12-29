#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
OUT="$(mktemp -d)"; trap 'rm -rf "$OUT"' EXIT
swiftc -swift-version 5 Sources/Movement.swift Shared/MoonSetting.swift Shared/Quantieme.swift Tests/main.swift -o "$OUT/t" && "$OUT/t"

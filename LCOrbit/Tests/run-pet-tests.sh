#!/bin/sh
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/orbit-pet.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT HUP INT TERM
cd "$ROOT/LCOrbit/Core"
xcrun --sdk macosx clang -fobjc-arc -Wall -Werror -I. -I../Tests/Stubs \
    -framework Foundation -framework CoreGraphics -framework ImageIO -lcompression \
    LCOrbitPetArchive.m LCOrbitPetManifest.m LCOrbitPetRuntime.m LCOrbitPetSvg.m \
    LCOrbitPetSvgAnim.m LCOrbitSettingsPolicy.m LCOrbitStorage.m ../Tests/pet_tests.m \
    -o "$WORK/pet-tests"
"$WORK/pet-tests" "$WORK"

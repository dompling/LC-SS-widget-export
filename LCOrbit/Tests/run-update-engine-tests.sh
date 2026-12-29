#!/bin/sh
set -eu
cd "$(dirname "$0")"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/orbit-update.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT HUP INT TERM
xcrun --sdk macosx clang -fobjc-arc -Wall -IStubs -I../Core -framework Foundation -framework Security -lz \
    ../Core/LCOrbitUpdateEngine.m ../Core/LCOrbitUpdateBinding.m ../Core/LCOrbitUpdateQueue.m \
    ../Core/LCOrbitBackupZip.m ../Core/LCOrbitStorage.m ../Core/LCOrbitSettingsPolicy.m \
    ../Core/LCOrbitLog.m ../Core/LCOrbitGitHub.m update_engine_tests.m -o "$WORK/test"
LC_HOME_PATH="$(cd "$WORK" && pwd -P)" "$WORK/test"

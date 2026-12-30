#!/bin/sh
set -eu
cd "$(dirname "$0")"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/orbit-backup.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT HUP INT TERM
xcrun --sdk macosx clang -fobjc-arc -Wall -Werror -IStubs -I../Core -framework Foundation -lz \
    ../Core/LCOrbitBackupEngine.m ../Core/LCOrbitBackupZip.m ../Core/LCOrbitBackupRestore.m \
    ../Core/LCOrbitStorage.m ../Core/LCOrbitBackupCheckpoint.m ../Core/LCOrbitSideloadBackup.m \
    ../Core/LCOrbitBackupSource.m ../Core/LCOrbitSettingsPolicy.m \
    backup_tests.m -o "$WORK/test"
"$WORK/test" "$(cd "$WORK" && pwd -P)"

#!/bin/sh
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/orbit-hook-tests.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT HUP INT TERM
python3 - "$ROOT" "$WORK/guard.m" <<'PY'
from pathlib import Path
import sys
source=(Path(sys.argv[1])/'LCOrbit/Core/LCOrbitMultitaskUI.m').read_text()
start=source.index('BOOL OrbitMethodMatches(')
end=source.index('\n// End of Foundation-only ABI guard.',start)
Path(sys.argv[2]).write_text('#import <Foundation/Foundation.h>\n#import <objc/runtime.h>\n#import <string.h>\n'+source[start:end]+'\n')
menu=(Path(sys.argv[1])/'LCFloatingMenu/LCFloatingMenu.m').read_text()
start=menu.index('static void FMHookAppDelegate(')
end=menu.index('\n}',start)+2
(Path(sys.argv[2]).parent/'delegate.inc').write_text(menu[start:end])
PY
xcrun --sdk macosx clang -fobjc-arc -Wall -Wextra -Wno-unused-parameter -I "$WORK" \
    -framework Foundation "$ROOT/LCOrbit/Tests/multitask_hook_tests.m" \
    "$WORK/guard.m" -o "$WORK/hook-tests"
"$WORK/hook-tests"

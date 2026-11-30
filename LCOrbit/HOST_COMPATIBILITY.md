# Host compatibility contract

The plugin checks capabilities, not version names. Legacy four-argument and scoped five-argument window initializers use separate typed IMPs. Both may coexist; completion is deduplicated per window. Unknown ABI is rejected before hooks are installed; runtime logs contain each failed selector, expected/actual encoding and host/OS versions.

Scoped launches pass selectedAppScope and validate the resolved app folder. No guessing new method signatures or bypassing guards. Optional native task-window APIs remain optional; stock LC does not gain native Orbit windows automatically.

For LC upgrades: compare window, scene, dock and launch interfaces, add a typed adapter and fixtures for any new ABI, run run-multitask-hook-tests.sh, build and verify the iOS dylib, then test physical devices (legacy and scoped host, private/shared same-name apps, Dock, fullscreen, switch/close, rotation, safe areas, native windows if supported). Do not release solely on source or fixture tests. Existing unsupported host diagnostics are exported in runtime logs as multitask-host-compatibility.

Baseline: LC-SS-shortcuts feat/dynamic-shortcut-bridge 1fc31e6; LC-SS-widget-export lcss-original db53c8a.

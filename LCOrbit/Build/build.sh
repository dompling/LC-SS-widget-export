#!/bin/sh
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
OUT="${1:-$ROOT/dist/LCFloatingMenu.dylib}"
# Embed the source commit so Settings can compare against GitHub accurately.
BUILD_COMMIT="$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || true)"
case "$BUILD_COMMIT" in
    *[!0-9a-f]*|"") BUILD_COMMIT="unknown" ;;
esac
BUILD_COMMIT_FLAG="-DFM_BUILD_COMMIT=@\"$BUILD_COMMIT\""

# Exercise production scanning, menu selection, favorite persistence and the
# complete plugin-management flow. A failed regression stops this build.
sh "$ROOT/LCOrbit/Tests/run-core-lifecycle-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-storage-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-storage-status-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-drawer-entry-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-json-log-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-github-access-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-update-release-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-dock-visibility-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-guest-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-jit-favorites-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-tweak-center-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-multitask-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-task-ownership-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-native-window-registry-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-native-startup-cancellation-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-automatic-pip-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-side-notch-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-floating-launch-tests.sh"
python3 "$ROOT/LCOrbit/Tests/check-running-close-controls.py"
sh "$ROOT/LCOrbit/Tests/run-multitask-hook-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-dock-surface-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-multitask-restore-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-multitask-parent-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-bootstrap-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-multitask-scene-tests.sh"
python3 "$ROOT/LCOrbit/Tests/check-adaptive-dock-layout.py"
sh "$ROOT/LCOrbit/Tests/run-multitask-viewport-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-app-compatibility-tests.sh"
python3 "$ROOT/LCOrbit/Tests/check-guest-uikit-diagnostics.py"
sh "$ROOT/LCOrbit/Tests/run-multitask-menu-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-host-settings-tests.sh"
python3 "$ROOT/LCOrbit/Tests/check-host-gestures.py"
sh "$ROOT/LCOrbit/Tests/run-settings-reorg-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-pet-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-backup-tests.sh"
sh "$ROOT/LCOrbit/Tests/run-update-engine-tests.sh"
mkdir -p "$(dirname "$OUT")"
xcrun clang "$BUILD_COMMIT_FLAG" -arch arm64 -isysroot "$SDK" -miphoneos-version-min=16.0 -fobjc-arc -O2 \
    -dynamiclib -framework Foundation -framework UIKit -framework QuartzCore \
    -framework ImageIO -framework UniformTypeIdentifiers -lcompression -lz \
    -framework CoreGraphics -framework Security -framework UserNotifications -framework AVFoundation -install_name '@rpath/LCFloatingMenu.dylib' \
    "$ROOT/LCOrbit/Core/LCOrbitCore.m" \
    "$ROOT/LCOrbit/Core/LCOrbitHost.m" \
    "$ROOT/LCOrbit/Core/LCOrbitGuestUIKitDiagnostics.m" \
    "$ROOT/LCOrbit/Core/LCOrbitGuestService.m" \
    "$ROOT/LCOrbit/Core/LCOrbitMultitask.m" \
    "$ROOT/LCOrbit/Core/LCOrbitAutomaticPiP.m" \
    "$ROOT/LCOrbit/Core/LCOrbitMultitaskUI.m" \
    "$ROOT/LCOrbit/Core/LCOrbitTaskSwitcher.m" \
    "$ROOT/LCOrbit/Core/LCOrbitHostSettings.m" \
    "$ROOT/LCOrbit/Core/LCOrbitEventBus.m" \
    "$ROOT/LCOrbit/Core/LCOrbitOverlayManager.m" \
    "$ROOT/LCOrbit/Core/LCOrbitStorage.m" \
    "$ROOT/LCOrbit/Core/LCOrbitGitHub.m" \
    "$ROOT/LCOrbit/Core/LCOrbitUpdateRelease.m" \
    "$ROOT/LCOrbit/Core/LCOrbitLog.m" \
    "$ROOT/LCOrbit/Core/LCOrbitTweakAudit.m" \
    "$ROOT/LCOrbit/Core/LCOrbitTweakSync.m" \
    "$ROOT/LCOrbit/Core/LCOrbitTweakCenter.m" \
    "$ROOT/LCOrbit/Core/LCOrbitPluginUpdater.m" \
    "$ROOT/LCOrbit/Core/LCOrbitTweakCenterViews.m" \
    "$ROOT/LCOrbit/Core/LCOrbitSharedTweaksViewController.m" \
    "$ROOT/LCOrbit/Core/LCOrbitLogViewer.m" \
    "$ROOT/LCOrbit/Core/LCOrbitSettingsPolicy.m" \
    "$ROOT/LCOrbit/Core/LCOrbitSettingsViews.m" \
    "$ROOT/LCOrbit/Core/LCOrbitAppDetailVC.m" \
    "$ROOT/LCOrbit/Core/LCOrbitValuePickerSheet.m" \
    "$ROOT/LCOrbit/Core/LCOrbitPetSettingsVC.m" \
    "$ROOT/LCOrbit/Core/LCOrbitPetManifest.m" \
    "$ROOT/LCOrbit/Core/LCOrbitPetArchive.m" \
    "$ROOT/LCOrbit/Core/LCOrbitPetRuntime.m" \
    "$ROOT/LCOrbit/Core/LCOrbitPetSvg.m" \
    "$ROOT/LCOrbit/Core/LCOrbitPetSvgAnim.m" \
    "$ROOT/LCOrbit/Core/LCOrbitPetCatalog.m" \
    "$ROOT/LCOrbit/Core/LCOrbitPetBeadView.m" \
    "$ROOT/LCOrbit/Core/LCOrbitPetStoreVC.m" \
    "$ROOT/LCOrbit/Core/LCOrbitPetGalleryVC.m" \
    "$ROOT/LCOrbit/Core/LCOrbitUpdateSettingsVC.m" \
    "$ROOT/LCOrbit/Core/LCOrbitKeepAlive.m" \
    "$ROOT/LCOrbit/Core/LCOrbitUpdateEngine.m" \
    "$ROOT/LCOrbit/Core/LCOrbitUpdateInstall.m" \
    "$ROOT/LCOrbit/Core/LCOrbitUpdateSearch.m" \
    "$ROOT/LCOrbit/Core/LCOrbitUpdateBadge.m" \
    "$ROOT/LCOrbit/Core/LCOrbitUpdateBinding.m" \
    "$ROOT/LCOrbit/Core/LCOrbitUpdateInstallDownload.m" \
    "$ROOT/LCOrbit/Core/LCOrbitUpdateQueue.m" \
    "$ROOT/LCOrbit/Core/LCOrbitUpdateLaunchGuard.m" \
    "$ROOT/LCOrbit/Core/LCOrbitUpdateNotify.m" \
    "$ROOT/LCOrbit/Core/LCOrbitBackupCenterVC.m" \
    "$ROOT/LCOrbit/Core/LCOrbitBackupEngine.m" \
    "$ROOT/LCOrbit/Core/LCOrbitBackupSource.m" \
    "$ROOT/LCOrbit/Core/LCOrbitBackupCheckpoint.m" \
    "$ROOT/LCOrbit/Core/LCOrbitSideloadBackup.m" \
    "$ROOT/LCOrbit/Core/LCOrbitBackupRestore.m" \
    "$ROOT/LCOrbit/Core/LCOrbitBackupWebDAV.m" \
    "$ROOT/LCOrbit/Core/LCOrbitBackupZip.m" \
    "$ROOT/LCFloatingMenu/LCFloatingMenu.m" \
    -o "$OUT"
# iOS dlopen 要求 dylib 带有效签名；没签会报 "code signature invalid"（以前
# 只靠 LC 装的时候重签，单独 dlopen 就失败）。跟 LCUpdateChecker/build.sh 一致，
# 这里用 adhoc 签名，免得每次手动补。
codesign --force --sign - "$OUT"
SYMBOLS_DIR="$(dirname "$OUT")/symbols"
mkdir -p "$SYMBOLS_DIR"
UNSTRIPPED="$SYMBOLS_DIR/$(basename "$OUT")"
cp "$OUT" "$UNSTRIPPED"
codesign --verify --strict "$UNSTRIPPED"
EXPORTS_BEFORE="$(xcrun nm -gjU "$UNSTRIPPED")"
xcrun strip -x "$OUT"
codesign --force --sign - "$OUT"
codesign --verify --strict "$OUT"
EXPORTS_AFTER="$(xcrun nm -gjU "$OUT")"
if [ -z "$EXPORTS_BEFORE" ] || [ "$EXPORTS_BEFORE" != "$EXPORTS_AFTER" ]; then
    echo "剥离前后导出符号为空或不一致，已中止构建。" >&2
    exit 1
fi
file "$OUT"
xcrun lipo -info "$OUT"
sh "$ROOT/LCOrbit/Tests/verify.sh" "$OUT"

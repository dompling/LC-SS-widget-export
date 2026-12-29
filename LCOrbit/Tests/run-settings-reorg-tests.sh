#!/bin/sh
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/orbit-settings-reorg.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT HUP INT TERM

xcrun --sdk macosx clang -fobjc-arc -Wall -Wextra -Werror -framework Foundation \
    "$ROOT/LCOrbit/Tests/settings_reorg_tests.m" \
    "$ROOT/LCOrbit/Core/LCOrbitSettingsPolicy.m" \
    -o "$WORK/settings-reorg-tests"
"$WORK/settings-reorg-tests"

python3 - "$ROOT" <<'PY'
from pathlib import Path
import sys

root = Path(sys.argv[1])
menu = (root / "LCFloatingMenu/LCFloatingMenu.m").read_text()
pet = (root / "LCOrbit/Core/LCOrbitPetSettingsVC.m").read_text()
pet += (root / "LCOrbit/Core/LCOrbitPetStoreVC.m").read_text()
upd = (root / "LCOrbit/Core/LCOrbitUpdateSettingsVC.m").read_text()
bak = (root / "LCOrbit/Core/LCOrbitBackupCenterVC.m").read_text()

# 1. Root page structure: 4 grouped sections + bottom reset, exclusive form entry, no inline switches/sliders
root_start = menu.index("@implementation FMSettingsRootController")
root_end = menu.index("@implementation FMSettingsSectionController", root_start)
root_impl = menu[root_start:root_end]
rebuild_start = root_impl.index("- (void)rebuild {")
root_rebuild = root_impl[rebuild_start:]

for section in ['@"界面设置"', '@"通用设置"', '@"管理与支持"', '@"配置与更新"', 'appendResetStyleRow:']:
    assert section in root_rebuild, f"Missing root section {section}"
for row in ['@"主题设置"', '@"侧边栏"', '@"微珠形态"', '@"宠物"',
            '@"多任务"', '@"屏幕"', '@"应用切换"',
            '@"应用管理"', '@"插件管理"', '@"诊断日志"', '@"备份管理"',
            '@"当前版本"', '@"检测插件更新"', '@"GitHub 访问"', '@"GitHub 仓库"']:
    assert row in root_rebuild, f"Missing root navigation row {row}"

assert "if(!petMode)" in root_rebuild and "else {" in root_rebuild, "Form sidebar/pet must be mutually exclusive"
for forbidden in ["UISwitch", "UISlider", "UISegmentedControl", "populateSettingsCategory:"]:
    assert forbidden not in root_rebuild, f"Root page must not inline {forbidden}"

# 2. Card radius 12 in managePage & dock page, and zero descriptive notes in dock page
manage_start = menu.index("- (void)managePage:(UIStackView*)stack {")
manage_body = menu[manage_start:menu.index("- (void)compatibilityPage:", manage_start)]
assert "group.layer.cornerRadius=12;" in manage_body, "managePage card radius must be 12"
assert "cornerRadius=17" not in manage_body, "old 17 radius must be gone"

dock_start = menu.index("@implementation FMDockSettingsController")
dock_end = menu.index("// The old standalone entrypoint is now one Orbit module.", dock_start)
dock_impl = menu[dock_start:dock_end]
assert "addNote:" not in dock_impl and "applyHandleNote" not in dock_impl, "Dock page notes must be removed"
assert 'valueRow:@"把手样式"' in dock_impl and 'valueRow:@"弹出动画"' in dock_impl and 'valueRow:@"材质"' in dock_impl

# 3. Pet preferences isolated from micro-bead orb preferences, and only 2 store sources
for bead_key in ["orbScale", "idleAlpha", "fadeDelay", "fadedOpacity"]:
    assert bead_key not in pet, f"Pet module must not touch bead key {bead_key}"
assert '@[@"Codex Pets", @"Clawd 官方"]' in pet, "Pet store must only offer Codex Pets and Clawd official"
for disallowed in ["鲸鱼娘", "哈希仙人", "Muse", "触发方式", "触发指数", "摇一摇"]:
    assert disallowed not in pet, f"Disallowed pet item present: {disallowed}"

# 4. Update & Backup subpage rows present
for item in ['@"自动检测更新"', '@"立即检测"', '@"检测间隔"', '@"检测范围"']:
    assert item in upd, f"Update settings missing {item}"
for item in ['@"备份目录"', '@"立即备份"', '@"恢复备份"', '@"校验备份"', '@"自定义"', '@"WebDAV"', '@"侧载信息备份"']:
    assert item in bak, f"Backup center missing {item}"

# 5. 应用管理列表的行必须真的入栈（曾经漏掉 [group addArrangedSubview:row]，整页空白点不进详情）
detail = (root / "LCOrbit/Core/LCOrbitAppDetailVC.m").read_text()
assert "[group addArrangedSubview:row];" in manage_body, "managePage rows must be added to the stack"
assert "action:@selector(openAppDetail:)" in manage_body, "managePage rows must open the App detail page"
for item in ['@"收藏"', '@"离开 LC 自动画中画"', '@"兼容性启动方式"', '@"GitHub 仓库"', '@"检测渠道"',
            '@"忽略此 App"', '@"忽略此版本"', '@"立即检测更新"', '@"独立设置"', '@"启用独立设置"',
            '@"微珠透明度"', '@"双击展开（游戏防误触）"', '@"当前 App 切换前确认"']:
    assert item in detail, f"App detail missing {item}"

print("Settings Center static layout contracts: PASS")
PY

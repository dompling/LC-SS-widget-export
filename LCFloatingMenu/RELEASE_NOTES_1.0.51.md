### 更新内容

1. 修复新版 LiveContainer 下「检测插件更新」失败的问题：自动更新会按实际加载位置定位微珠插件，兼容 Tweaks/UIAddOns、Tweaks/global 与 Tweaks 根目录三种布局，并继续兼容旧版 ZSign 与新版本 SecuritySigner 两套签名接口。
2. 关闭「自动检测更新」后，App 列表的更新红点和右上角刷新按钮会一并隐藏，开关切换即时生效；重新开启会恢复已缓存的更新提示，不影响正在进行的安装任务。
3. 更正自动更新失败时提到 ZSign 的旧提示文案。

本次为 LCFloatingMenu 1.0.51 正式版。首次手动导入 dylib 仍需在 LC+SS 中重新签名。

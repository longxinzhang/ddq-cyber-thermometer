# 测试报告：打开访达下载文件夹菜单项

此报告记录 2026-11-26 的实现。2026-12-04 已调整为每次新建下载窗口，见[后续测试报告](2026-12-04-new-downloads-window.md)。

- 日期：2026-11-26；基于 main / d004e09，App 版本号保持 0.8.2。
- 位置：菜单第一项“打开访达下载文件夹”，位于三个现有快捷网页入口上方。
- 实现：独立 `DownloadsFolderMenuItem`，通过系统下载目录 URL 和 Finder Bundle ID 调用 NSWorkspace；失败时显示提示。
- 交互：沿用 `statusItem.menu = menu`，菜单使用原生即时响应；未添加双击、延迟任务、AppleScript 或自动化权限。

## 已验证

| 检查 | 结果 |
| --- | --- |
| `swift test`（完整 Xcode 工具链） | 37 项通过 |
| Release / App 构建 | PASS，arm64 |
| `codesign --verify --deep --strict` | PASS |
| `git diff --check` | PASS |
| 菜单指令调用 | 独立验证程序创建真实菜单项，并通过 NSApplication 发送其 action，成功执行 |
| Finder 结果 | 界面工具确认前台窗口为“下载”，侧栏“下载”被选中 |

菜单项在顶部的顺序由 AppDelegate 构建顺序核对，未通过自动化点击真实顶栏入口进行视觉验收。独立验证程序位于被忽略的 `build/` 目录。

此入口打开下载目录；已有下载窗口可以被系统复用。现有三个网页快捷入口及用户配置保持原样。本次未创建 GitHub Release。

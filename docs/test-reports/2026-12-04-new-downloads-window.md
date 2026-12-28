# 测试报告：每次新建下载窗口

- 日期：2026-12-04；本地 App 版本号仍为 0.8.2，未发布 GitHub Release。
- 变更：菜单“打开访达下载文件夹”由 NSWorkspace 打开目录改为 Finder 的新建窗口命令，避免复用已有下载窗口。
- 顶栏保持 `statusItem.menu = menu`，菜单项仍在所有快捷入口上方，未修改鼠标事件或增加点击等待。

## 已执行验证

| 检查 | 结果 |
| --- | --- |
| 完整 Xcode 工具链 `swift test` | 42 项通过 |
| 新增 5 项测试 | 固定脚本可编译；拒绝授权、超时、Finder 错误和缺少错误详情均正确处理 |
| 连续创建窗口 | 独立验证程序调用真实 `DownloadsWindowOpener.openNewWindow()` 两次，Finder 返回 116249、116250 两个不同的新窗口 ID |
| Release / App 构建 | PASS，arm64 |
| 配置与格式 | `plutil -lint`、构建脚本语法检查、`git diff --check` 通过 |

## 实现与权限

固定脚本使用系统 `path to downloads folder`，创建 `Finder window` 后返回其 ID；未将用户输入拼接到脚本。菜单项捕获错误并提示，不会在失败时回退为复用旧窗口。

`Info.plist` 声明菜单创建窗口的 Apple Events 用途，`App.entitlements` 声明相应自动化权限，构建脚本在签名时加载。首次使用可能需要用户允许本 App 控制“访达”；拒绝后会提示自动化设置路径。

连续窗口验证复用真实创建逻辑，未通过界面工具点击已安装 App 的实际顶栏菜单；独立程序的授权状态不代表最终 App 的授权状态。首次授权与拒绝的真实系统弹窗仍需用户操作验收。

# DDQ's Cyber Thermometer

中文名：**动动枪赛博体温计**。

一个安静待在 macOS 顶栏里的赛博体温计。内存、CPU、核心温度、实时网络流量，一眼看完。

![DDQ's Cyber Thermometer 主视觉](docs/assets/hero-preview.png)

## 下载

公开版本会放在 GitHub Release：

- 下载最新版：`Releases` 页面里的 `DDQs-Cyber-Thermometer-0.8.2.dmg`
- 当前版本：`v0.8.2`
- 许可证：MIT

安装方式：打开 DMG，把 `动动枪赛博体温计.app` 拖到 `Applications`。

> 当前安装包是本地临时签名，未做 Apple Developer ID 公证。首次打开时如遇到系统拦截，可右键 App 选择“打开”，或到“系统设置 > 隐私与安全性”里允许打开。

## 它显示什么

![顶栏小组件展示](docs/assets/widget-closeup.png)

- 顶栏迷你柱：内存压力、内存占用率、CPU 占用率
- 紧贴的数字：核心温度、实时下载速率、实时上传速率
- 鼠标悬停：显示完整的内存、CPU、核心温度和网络流量
- 点击菜单：顶部提供“打开访达下载文件夹”，并显示 CPU 占用前三名进程、网络流量、风扇当前转速和极简月历，支持快捷打开网页、管理快捷入口、调整顶栏显示项、开机启动、检查更新、复制诊断信息、刷新或退出

## 介绍页面

静态介绍页在：

```text
docs/index.html
```

推到 GitHub 后可以直接启用 GitHub Pages，发布 `docs/` 目录。

## 维护文档

设计文档和工程规范在：

```text
docs/design/README.md
```

当前包含项目结构、工程规范、测试规范和测试报告模板。

## 本地打包

```bash
cd /Users/zhanglongxin/Desktop/longxincode/mac-health-guardian
chmod +x Scripts/build-app.sh Scripts/package-dmg.sh
Scripts/package-dmg.sh
```

生成：

```text
dist/DDQs-Cyber-Thermometer-0.8.2.dmg
dist/DDQs-Cyber-Thermometer-0.8.2.dmg.sha256
dist/DDQs-Cyber-Thermometer-0.8.2.app.zip
dist/DDQs-Cyber-Thermometer-0.8.2.app.zip.sha256
```

只构建 App：

```bash
Scripts/build-app.sh
open "build/动动枪赛博体温计.app"
```

终端采样：

```bash
".build/release/MacHealthGuardian" --sample
```

查看当前 CPU 占用前三名：

```bash
".build/release/MacHealthGuardian" --top-cpu
```

## CPU 占用前三名

当前源码已实现此功能，尚未发布到 GitHub Release。

展开菜单后，CPU 占用下方会在约一秒后显示当前占用最高的 3 个进程及百分比，随后每两秒刷新。关闭菜单会停止进程采样。鼠标停在名称上可查看完整进程名和 PID。

排名使用最近采样区间内的 CPU 时间增量，便于排查持续发热的进程。百分比与“活动监视器”一致：100% 表示占满一个逻辑核心，多核进程可超过 100%。它反映 CPU 占用，不代表各进程的独立温度；系统无法读取的进程会跳过。

## 温度说明

Apple Silicon 机器会优先读取系统里的 `PMU tdie` 温度传感器，并取最高核心温度显示。其他机型或读取失败时，会自动尝试本机已安装的命令：

- `osx-cpu-temp`
- `istats`
- `smc`

如果直接读取和外部命令都失败，顶栏温度会显示 `--`，但内存和 CPU 仍会正常显示。

## 风扇说明

v0.2.1 起，点击顶栏图标后菜单会显示风扇当前转速。工具会优先读取 AppleSMC 风扇键，失败时尝试 `istats` 或 `smc` 命令。

v0.5.0 修复了 macOS 26.4 / Apple Silicon M5 机型上 AppleSMC 风扇读取结构偏移和 `flt` 浮点解码问题。

部分 Apple Silicon 机型没有风扇，或系统不向普通 App 暴露风扇转速；这时菜单会显示 `无风扇` 或 `未读取`。

## 网络流量说明

v0.7.0 起，顶栏会显示实时下载和上传速率，自动在 `KB/s` 和 `MB/s` 间切换。统计会观察常规网卡和 VPN/隧道接口，例如 `en*`、`utun*`、`ppp*`、`tun*`、`tap*`、`wg*`，因此 VPN 流量也会计入；展示速率会尽量避免把同一条 VPN 流量在物理网卡和隧道接口上重复计算。

v0.7.2 起，顶栏紧凑流量使用固定三位有效数字显示，超过当前单位后自动升到更高单位，例如 `999KB` 显示为 `0.99MB`，`120MB` 显示为 `0.12GB`。

## 快捷入口

本地开发版在菜单最顶部提供“打开访达下载文件夹”。每次点击都会新建一个 Finder 下载窗口，即使已有下载窗口也会另开一个，现有窗口保持不动。单击顶栏仍会立即弹出菜单。

首次使用时，macOS 可能询问是否允许体温计控制“访达”；选择允许后即可新建窗口。若此前拒绝，可在“系统设置 > 隐私与安全性 > 自动化”中开启。

v0.8.0 起，点击顶栏图标后菜单顶部提供 3 个快捷网页入口。默认入口为“雪鸡号池用量”，打开 `https://ddq.stats.trytrythisai.com/`。

空入口点击后可填写名称和链接；已有入口可通过“管理快捷入口…”修改或清空。链接会用系统默认浏览器打开。

## 菜单月历

v0.8.2 起，点击顶栏图标后，“内存压力”下方会显示极简月历。月历默认周一开始、周日结束，并支持切换上个月和下个月。

## 应用图标

v0.8.1 起，App 使用项目根目录的 `icon.png` 作为应用图标源图。状态栏顶部小组件仍显示实时指标，不使用应用图标占位。

## 在线升级

v0.3.0 起，点击顶栏图标后可以选择“检查更新…”。工具会读取 GitHub 最新 Release，比对当前版本，显示更新内容。

v0.4.0 起，App 内更新会优先下载 `.app.zip`，校验 SHA256，并在退出当前 App 后自动替换安装、重新打开；如果 Release 没有 zip 更新包，会回退到 DMG 更新流程。

v0.4.1 起，检查更新不再依赖 `api.github.com`，避免 GitHub 匿名 API 频率限制导致 HTTP 403。

如果自动安装因为权限或运行位置失败，工具会打开下载好的更新包，用户仍可手动安装。

## 开机启动

v0.4.0 起，点击顶栏图标后可以勾选“开机启动”。这个设置使用 macOS 登录项能力，不需要额外后台进程。

## 发布到 GitHub

本机需要先登录 GitHub CLI：

```bash
gh auth login
```

然后运行：

```bash
Scripts/publish-github.sh
```

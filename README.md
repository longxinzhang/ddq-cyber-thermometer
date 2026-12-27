<p align="center">
  <img src="Assets/AppIcon.png" width="96" height="96" alt="抱着温度计的雪鸡">
</p>

<h1 align="center">动动枪赛博体温计</h1>

<p align="center">
  在 Mac 菜单栏看温度和负载。刚才卡了一下？点一下，回看当时的曲线和进程。
</p>

<p align="center">
  <strong>DDQ’s Cyber Thermometer</strong> · macOS 13+ · Apple Silicon / Intel · <a href="LICENSE">MIT</a>
</p>

<p align="center">
  <a href="#菜单栏">菜单栏</a>　·　<a href="#简约总览">简约总览</a>　·　<a href="#卡顿回看">卡顿回看</a>　·　<a href="#桌面组件">桌面组件</a>　·　<a href="#数据管理">数据管理</a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/showcase/monitor-dark.jpg">
  <img src="docs/assets/showcase/monitor-light.jpg" width="100%" alt="监控窗口与菜单栏面板。核心温度现在是 42°C，过去一分钟曾升到 68°C。">
</picture>

<p align="center"><sub>原生界面截图，使用示例读数和进程名。图片跟随页面的深浅色模式切换。</sub></p>

## 菜单栏

单击雪鸡，默认面板先显示**当前温度、近一分钟的峰值和热状态**。上图中温度已经回落到 42°C，但折线还保留着刚才 68°C 的峰值。

| 想做什么 | 在哪里操作 |
| --- | --- |
| 单击直接打开总览 | 右键雪鸡，在「显示设置 → 菜单栏弹窗 → 单击菜单栏」选择「简约总览」。总览在雪鸡正下方弹出，沿用上次的单列或九宫格布局。按住 <kbd>⌥</kbd> 单击可临时打开另一种视图，右键始终打开显示设置。 |
| 自定义弹窗 | 点面板顶部的铅笔，再点主图、任一小卡或下面三行更换指标。也可右键点击指标直接更换。选择已在使用的指标时会交换位置，设置自动保存。 |
| 给菜单栏腾出空间 | 右键雪鸡，进入「显示设置」。可选图标与数值、纯文字、迷你柱或经典样式，字号可调至 10–15 pt。 |
| 切换关注的指标 | 选择极简、日常、开发、网络或 AI 推理预设，也可以按自己想要的顺序勾选指标。 |
| 打开常用网页 | 在面板底部点「快捷」→「管理快捷入口」，可以新增、编辑、排序和删除。旁边的「日历」可直接查日期。 |

面板默认用两张小卡显示**内存压力**和**系统功耗**，下方依次是 CPU 占用、风扇转速和网络流量。无风扇机型会用电量或磁盘读写替代风扇。想使用上图中的 CPU 和内存组合，直接更换左右卡片即可。选择「还原面板」只会恢复这六个位置。

![菜单栏弹窗的三种示例。左侧是默认布局，中间是编辑模式，右侧把内存压力放在主图并同时显示网络和磁盘双线。](docs/assets/showcase/panel.jpg)

内存压力按 0–100 分估算，和内存占用率分开显示。点击压力折线可直接进入压力详情。「高占用进程」默认显示 CPU 占用最高的进程，点开后可查看前三名。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/showcase/states-dark.png">
  <img src="docs/assets/showcase/states-light.png" width="100%" alt="雪鸡的五种状态，从左到右为平稳、忙碌、持续高负载、系统热警告、温度未读。">
</picture>

CPU 占用达到 70% 并持续 5 秒，雪鸡会提示「忙碌」。达到 85% 并持续 10 秒，或估算的内存压力达到 80 分时，会提示「持续高负载」。系统热警告优先显示。

## 简约总览

点面板底部的「总览」，即可在菜单栏下方查看所有指标。点弹窗外即可收起。若已把单击菜单栏设为总览，再次单击雪鸡也能收起。单列适合窄屏，九宫格方便同时对照温度、CPU、功耗、内存、GPU、风扇、网络、磁盘和内存压力。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/showcase/layouts-dark.jpg">
  <img src="docs/assets/showcase/layouts-light.jpg" width="100%" alt="同一组示例数据的两种布局。左侧是单列，右侧是九宫格，功耗和 CPU 曲线在相近时刻出现了峰值。">
</picture>

- **对齐时间**　把指针停在任意折线上，其他曲线会一起标出同一时刻的读数。网络和磁盘的实线、虚线分别区分两个方向。
- **展开细节**　点指标进入详情，已选的 1、5 或 15 分钟范围会保留。详细窗口按 <kbd>⌘</kbd> <kbd>1</kbd> 回到总览，总览按 <kbd>⌘</kbd> <kbd>2</kbd> 返回详情。
- **换布局**　右上角的布局按钮切换单列和九宫格。弹窗跟随菜单栏图标，空间不足时按当前屏幕调整。
- **常驻桌面**　点总览右上角的窗口图标，进入可拖动、可置顶的独立窗口。独立窗口会记住位置和尺寸，不会因打开过弹窗而移动。

不同 Mac 能读取的传感器有所不同。无风扇机型会将风扇卡片换成电量或内存换出。有电池的 Mac 还可查看充电状态。暂时读不到的数值显示为横线。系统功耗和 CPU、GPU 的估算功耗分开展示。

## 卡顿回看

感觉到卡顿时，点菜单面板或监控窗口里的 **「刚才卡了」**。应用会标记最近一次采样，并打开「卡顿回看」。先看标记前的变化，后续 30 秒的曲线会随采样补齐。

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/showcase/replay-dark.jpg">
  <img src="docs/assets/showcase/replay-light.jpg" width="100%" alt="10:09:11 的卡顿标记。CPU 曲线展示 10:08:41 到 10:09:41 的读数，视频导出位列 CPU 占用第一。">
</picture>

图中 **10:09:11** 的整机 CPU 占用是 **99%**，而「视频导出」显示 **680%**。整机按所有核心的总能力计，进程按单个逻辑核心 100% 计，因此 680% 相当于占用了约 6.8 个逻辑核心。

| 想查什么 | 可以看到什么 |
| --- | --- |
| 刚才哪项指标突增 | 标记前后各 30 秒内已采到的读数。可切换 CPU、内存、核心温度、内存换出、磁盘写入和 GPU。 |
| 当时哪个进程最忙 | 事件附近的一次快照。CPU、内存、磁盘读取和写入各保留最多 3 项。排行可提供排查线索，单凭一次快照无法确定原因。 |
| 现在还有没有异常 | 「资源排行」按所选指标列出实时前 5 名。保持页面打开约一分钟，还可比较各进程的内存增长。 |
| 过一会儿再看 | 内存缓存保留最近 15 分钟的逐次采样。样本过期或应用重启后，已保存的事件仍可查看，并可对照有记录的相邻分钟峰值。 |

## 桌面组件

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/assets/showcase/desktop-dark.jpg">
  <img src="docs/assets/showcase/desktop-light.jpg" width="100%" alt="从左到右为带温度、CPU 和内存曲线的置顶小窗，三项仪表组成的系统卡片，以及显示上下行速率的网络卡片。">
</picture>

**置顶小窗**适合在编译、渲染或导出时观察变化。点菜单面板右上角的图钉，温度、CPU 和内存折线会按秒更新。

**桌面卡片**在「监控窗口 → 桌面组件」里添加，每 30 秒更新一次快照。拖动标题或读数可以移动卡片。找不到卡片时，点「找回」让它暂时显示在最前面。

## 数据管理

「运行报告」汇总有采样记录的时段，可以按天查看温度峰值、高负载时长、网络流量和磁盘读写量。「数据管理」可以导出分钟汇总或每日统计 CSV。

- **本地存储**　默认保留 30 天的分钟汇总，日报最多保留 90 天，事件最多保留最近 200 条。数据库容量上限默认 32 MB，可设为 16–1000 MB，按需使用。可选保留时长随容量变化。
- **进程记录**　默认开启。关闭「记录事件附近的进程与占用」会清除已保存的进程名和占用明细。没有采集到的进程无法事后补录。
- **停止或清空**　关闭「记录历史数据」会停止写入并保留已有文件。要删除本地历史和当前趋势，请使用清空功能。已导出的 CSV 不受影响。

<details>
<summary>开发与测试</summary>

使用 Swift 6 和 macOS SDK。核心采样、排行与存储在 [MacHealthGuardianCore](Sources/MacHealthGuardianCore)，菜单栏、窗口与交互在 [MacHealthGuardian](Sources/MacHealthGuardian)。应用内桌面卡片与可选的 [WidgetKit 扩展](Widget) 分开实现，后者需要配置签名和 App Group。

```sh
swift test
BUILD_UNIVERSAL=1 Scripts/build-app.sh
```

[测试目录](Tests) 包含采样、历史容量、进程排行、窗口复用和界面渲染用例。设置 `DDQ_LIVE=1` 启用实机测试，`DDQ_STRESS=1` 启用长周期存储测试，`DDQ_SNAPSHOTS` 指定本地界面截图的输出目录。

</details>

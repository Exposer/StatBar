# StatBar

macOS 菜单栏系统监控，iStat Menus 的轻量替代。纯 Swift（SwiftUI + AppKit），无第三方依赖。

![菜单栏](docs/menubar.png)

左键点任意菜单栏项弹出详情，右键打开「设置 / 活动监视器 / 退出」菜单。

<p>
  <img src="docs/popover-cpu.png" width="260" alt="CPU 详情">
  <img src="docs/popover-gpu.png" width="260" alt="GPU">
  <img src="docs/popover-memory.png" width="260" alt="内存">
</p>

<p>
  <img src="docs/popover-network.png" width="260" alt="网络">
  <img src="docs/popover-disk.png" width="260" alt="磁盘">
  <img src="docs/popover-fans.png" width="260" alt="风扇">
</p>

<p>
  <img src="docs/popover-sensors.png" width="260" alt="传感器">
  <img src="docs/popover-clock.png" width="260" alt="时钟">
</p>

## 功能

| 模块 | 菜单栏显示 | 详情 |
| --- | --- | --- |
| CPU | 占用率 + 用量条 | 用户/系统/空闲、平均负载、各核心当前与历史占用、历史曲线、占用最高的进程 |
| GPU | 占用率 + 用量条 | 型号、渲染器/Tiler 占用、显存占用、温度 |
| 内存 | 占用率 + 压力颜色 | 内存压力历史曲线、App/联动/压缩/缓存、交换、占用最高的进程 |
| 磁盘 | 可用空间 | 可选挂载卷宗的容量、全设备实时读写速率和历史曲线 |
| 网络 | 上/下行速率 | 速率历史曲线、当前选择网卡的累计流量（自动汇总活动 `en*` 网卡） |
| 电池 | 电量 + 图标 | 电量历史曲线、状态、剩余时间、功率、健康度、循环次数、电池温度 |
| 传感器 | CPU 温度 | 全部温度传感器、热状态 |
| 风扇 | 转速 (RPM) | 每个风扇的当前转速、历史曲线和最小/最大范围 |
| 时钟 | 星期 + 时间 | 日历、多时区时间 |

CPU、GPU、内存默认**合并成菜单栏上的一项**，点开后用顶部分段按钮切换，菜单栏空间紧张时很有用。

可选开启系统状态通知：低电量、CPU 持续高负载、内存压力升高、CPU 温度过高，以及系统热状态达到严重或危急时提醒。CPU、电量和温度阈值可在设置中调整；CPU 高负载延迟也可配置，同一异常阶段只提醒一次，状态恢复后再次越界才会重新提醒。

## 系统要求

- macOS 14 或更新
- Xcode / Swift 工具链（从源码构建）
- 传感器和风扇读数在 Apple silicon 上验证过；Intel 机型未测试

## 构建与安装

```bash
# 只构建到 ./build/StatBar.app
./build_app.sh

# 构建、安装到 /Applications、开启登录时启动并启动
./build_app.sh --install
```

应用使用 ad-hoc 签名，仅供本机使用。它是菜单栏应用（`LSUIElement`），没有 Dock 图标。

## 使用

- **左键**菜单栏项：弹出详情窗口。
- **右键**菜单栏项：设置、打开活动监视器、退出。
- 没有任何模块开启时，菜单栏会保留一个齿轮图标用于打开设置，启动时也会自动打开设置窗口；再次打开应用（如在 Finder 中双击）同样会打开设置。

### 设置

| 选项 | 说明 |
| --- | --- |
| 界面语言 | 可即时切换简体中文或 English |
| 菜单栏模块 | 勾选要显示的模块，并调整菜单栏从左到右的顺序 |
| 合并 CPU / GPU / 内存为一项 | 默认开启，节省菜单栏空间 |
| 菜单栏显示迷你图 | 关闭可以让单独显示的 CPU/GPU/内存更窄（合并时不显示迷你图） |
| 刷新间隔 | 1 / 2 / 5 秒 |
| 历史图表范围 | 最近 1 / 2 / 5 / 15 分钟 |
| 导出历史 CSV | 导出当前内存中保留的监控样本（最多 15 分钟） |
| 网络接口 | 自动汇总活动 `en*` 网卡，或选择单个 VPN/虚拟网卡 |
| 使用华氏度 | 温度单位 |
| 状态提醒 | 开启 macOS 通知，可调整 CPU、电量和温度阈值，以及 CPU 高负载提醒延迟（10 / 30 / 60 / 120 秒） |
| 登录时启动 | 通过系统登录项（`SMAppService`）实现，建议先安装到 `/Applications` |

默认开启 CPU、GPU、内存、电池、传感器、磁盘、时钟；风扇只在检测到风扇的机型上默认开启。

> 菜单栏空间有限时（刘海屏、前台应用菜单很宽），系统会把放不下的项折叠或直接不显示。可以合并模块、关闭迷你图或关掉不常看的模块。

### 命令行选项

```bash
/Applications/StatBar.app/Contents/MacOS/StatBar --login-status    # 查看登录项状态
/Applications/StatBar.app/Contents/MacOS/StatBar --enable-login    # 开启登录时启动
/Applications/StatBar.app/Contents/MacOS/StatBar --disable-login   # 关闭登录时启动
```

通过 `defaults write com.local.StatBar ...` 从终端改设置后，需要重启 StatBar 才会生效；在设置窗口里的修改是即时生效的。

## 数据来源

| 数据 | 来源 |
| --- | --- |
| CPU | `host_processor_info` |
| 内存 | `host_statistics64`、`vm.swapusage`、`kern.memorystatus_vm_pressure_level` |
| 磁盘 | 卷容量 + IOKit `IOBlockStorageDriver` 统计 |
| 网络 | `sysctl NET_RT_IFLIST2`（64 位计数器） |
| 电池 | IOKit 电源信息 + `AppleSmartBattery` |
| GPU | IOKit `IOAccelerator` 的 `PerformanceStatistics` |
| 温度 | IOHID 温度传感器（私有接口，Apple silicon） |
| 风扇 | SMC（`Sources/CSMC` 中的小型 C 模块） |
| 进程列表 | `ps`，仅在弹出 CPU/内存详情时刷新 |

## 项目结构

```
Sources/StatBar/   应用代码（采集器、菜单栏渲染、SwiftUI 详情页、设置）
Sources/CSMC/      读取 SMC 的 C 模块（风扇）
Resources/         应用图标（AppIcon.icns）
Tools/make_icon.swift   图标生成脚本：swift Tools/make_icon.swift .
build_app.sh       构建 / 打包 / 安装脚本
docs/              README 截图
```

## 已知限制

- 没有天气和蓝牙设备电量监控。
- 温度和风扇依赖私有接口，系统升级后可能失效。
- 网络自动模式汇总活动的 `en*` 网卡；VPN/虚拟接口可单独选择，设置列表仅显示当前活动接口。

## 许可证

[MIT](LICENSE)

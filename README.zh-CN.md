[English](README.md) | [简体中文](README.zh-CN.md)

# almost

**一款专为 Apple Silicon 与 macOS 26+ Liquid Glass（液态玻璃）打造的原生菜单栏效率工具箱。**

**almost** 将五个日常高频 Mac 工具整合进同一个零外部依赖的轻量原生 Swift 应用：深度集成 **键盘与屏幕清洁模式**、**Dock 窗口悬停实时预览**、**Apple Silicon 实时系统监控**、**高颜值截图与标注编辑器（含 11 台真实 CC0 经典相机快门声）** 与 **菜单栏图标工坊**，全程遵循原生液态玻璃美学与「关闭即零后台残留」架构。

---

## 核心特性

### 1. 键盘与屏幕清洁模式（Clean Mode）
- **严格区分「功能模块开关」与「黑屏锁定状态」**：在设置中开启清洁模式模块仅控制入口与快捷键可用性，**开启开关或启动 App 绝不会自动黑屏**，仅在主动触发时进入。
- **多屏纯黑覆盖与全量输入拦截**：自动覆盖所有已连接显示器（含热插拔副屏），隐藏鼠标指针、Dock 与菜单栏，通过 `CGEventTap` 拦截键盘、鼠标、滚轮、系统媒体键与触控板手势。
- **连按 6 次 `⌘ Command` 键安全解锁**：仅在设定时间窗口（默认 `1.8s`，支持 `1.0s~3.0s` 微调）内连续敲击 6 次纯净左/右 `⌘ Command` 单键方可解锁；夹杂任意其他按键或组合键立即归零，杜绝擦拭误触。
- **双保险防锁死熔断**：进入前预检「辅助功能」与「输入监控」权限，运行时实时监测事件监听存活状态，确保绝不锁死桌面。

### 2. Dock 窗口悬停实时预览（Dock Window Preview）
- **零侵入悬停感知与防闪烁走廊**：通过 Accessibility API 动态解析运行中应用的 Dock 图标坐标，适配底部/左侧/右侧及自动隐藏 Dock，内置连接走廊（Hover Corridor）与防抖宽限期。
- **`ScreenCaptureKit` 高清实时缩略图与优雅降级**：异步并发抓取目标应用所有空间、全屏及最小化窗口的高清预览；未授「屏幕录制」权限时自动降级为应用图标 + 窗口信息卡片。
- **四项即时窗口操作 + `⌥⌘D` 全局总览**：直接在预览卡片上点击切换、最小化/恢复、铺满/还原原位或关闭窗口，并可随时按 `⌥⌘D` 呼出全应用多窗口总览。

### 3. Apple Silicon 实时系统监控（System Monitor）
- **精炼 2×2 实时仪表盘**：覆盖 CPU 占用率与 P/E 核拓扑、GPU 占用率与 Metal 芯片型号、`AppleSMC` + `IOHIDEventSystem` 双引擎芯片温度采样，以及物理内存拆解（应用/联动/压缩）、内核内存压力徽章与 **Top 2 内存占用应用**。
- **灵活菜单栏显示与 30 点平滑折线图**：支持在紧凑数值、完整标签与仅图标三种模式间切换。

### 4. 高颜值截图、标注编辑器与 11 台经典相机 CC0 快门声
- **极速选区/窗口/全屏截图与标注**：支持默认 `⌥⌘S` 与多组顺手快捷键预设；内置标注编辑器（矩形/椭圆/箭头/文字/马赛克打码/序号/裁剪）、桌面悬浮贴图与 OCR 识字。
- **0ms 预热真实相机快门声引擎**：除 macOS 原生快门声与自定义音效导入外，内置 **11 组真实立体声 CC0 经典相机快门录音**：
  - 哈苏 Hasselblad 500C · 富士 Fujifilm X100S · 徕卡 Leica M10 · 佳能 Canon AE-1 · 拍立得 Polaroid SX-70 · 奥林巴斯 Olympus Trip 35 · 尼康 Nikon FM2 · 佳能 Canon 5D Mark II · 索尼 Sony A7 III · 禄来 Rolleiflex 双反 · 尼康 Nikon F4 过片

### 5. 菜单栏图标工坊（Icon Workshop）
- 内置 **3 套精选工作室矢量图标包（18 枚）** 与经典系列，同时支持直接导入自定义 **Emoji / PNG / SVG** 渲染为 18×18 Retina 菜单栏图标，自由切换系统模板色或原彩模式。

### 6. 原生 macOS 26+ Liquid Glass 与零后台残留架构
- 全量采用原生 `.glassEffect` 材质，融入细腻弹簧微动效与完整系统「减弱动态效果」适配，以及多显示器热插拔防飘窗保护。
- 所有模块统一经由 `FeatureSwitchboard` 调度：关闭任意功能开关立即销毁其后台定时器、事件监听、抓取任务与传感器句柄，做到真正零残留。

---

## 项目架构

零外部依赖的 Swift Package：

```text
almost/
├── Package.swift                  # SwiftPM 配置（macOS 26.0+、HIDEventSystem C 桥接、Swift Testing）
├── Sources/
│   ├── HIDEventSystem/            # Apple Silicon IOHID 芯片温度传感器 C 桥接模块
│   └── almost/
│       ├── App/                   # 生命周期、菜单栏控制器、液态玻璃主面板、七分页设置中心
│       ├── Core/                  # 设计 Token、持久化配置、Switchboard 调度中枢、权限管理、图标工坊
│       ├── CleanMode/             # 多屏黑屏遮罩、CGEventTap 拦截器、6 连击 Command 检测器
│       ├── DockPreview/           # Dock 悬停几何感知、防闪烁走廊、ScreenCaptureKit 缩略图渲染
│       ├── SystemMonitor/         # Mach CPU/内存、IOAccelerator GPU、AppleSMC/IOHID 温度采样
│       ├── Screenshot/            # 选区截图、标注编辑器、贴图/OCR、0ms 预热 CC0 快门声引擎
│       └── Resources/ShutterSounds/# 内置 11 组立体声 CC0 经典相机快门 .wav 录音
├── Tests/
│   └── almostTests/               # 完整 Swift Testing 单测套件（84 项测试）
└── scripts/
    ├── test.sh                    # 运行全量 Swift Testing 单测（无需完整 Xcode）
    ├── generate-icon.swift        # 纯 CoreGraphics 矢量渲染液态玻璃 AppIcon.icns
    ├── setup-signing.sh           # 创建稳定本地签名证书，避免重打包后重复弹出系统权限授权框
    └── build-app.sh               # /tmp 隔离 Release 编译、签名校验与 --install 一键安装
```

---

## 环境要求

- **macOS 26.0+** 且为 **Apple Silicon (`arm64`)** 机型
- **Xcode Command Line Tools**（Swift 5.9 / 6+，**无需安装完整版 Xcode**）

---

## 快速开始（编译、测试与安装）

```bash
# 1. 克隆仓库
git clone https://github.com/Sisyphus731/almost.git
cd almost

# 2. 运行全量 Swift Testing 单元测试
./scripts/test.sh

# 3. 编译、使用稳定本地证书签名并一键安装至 /Applications/almost.app
./scripts/build-app.sh --install

# 4. 启动应用
open /Applications/almost.app
```

- **左键点击菜单栏图标**：展开液态玻璃主控制台。
- **右键点击菜单栏图标**：呼出原生快捷上下文菜单。
- **点击齿轮图标或按 `⌘,`** ：打开独立七分页设置中心（`通用` / `图标工坊` / `截图与标注` / `清洁模式` / `Dock 预览` / `系统监控` / `权限与关于`）。

### 更新到最新版

```bash
git pull
./scripts/build-app.sh --install
open /Applications/almost.app
```

个人偏好设置保存在系统 `UserDefaults` 中，且 `setup-signing.sh` 会复用本机稳定签名证书，更新代码绝不影响现有配置，也无需反复重授隐私权限。

---

## 系统隐私权限说明

各模块按需使用对应权限，未授权时均内置安全降级保护：

| 权限名称 | 系统设置路径 | 用途说明 | 未授权时的安全行为 |
| :--- | :--- | :--- | :--- |
| **辅助功能 (Accessibility)** | `隐私与安全性 → 辅助功能` | 清洁模式拦截键鼠输入；Dock 预览解析图标位置与控制目标窗口。 | 清洁模式拒绝黑屏并提示引导；Dock 预览降级展示基础信息。 |
| **输入监控 (Input Monitoring)** | `隐私与安全性 → 输入监控` | 清洁模式黑屏期间全局监听「连按 6 次 `⌘ Command` 键」安全退出。 | 触发防锁死熔断，拒绝进入黑屏状态并提示授权。 |
| **屏幕录制 (Screen Recording)** | `隐私与安全性 → 屏幕录制` | `ScreenCaptureKit` 实时窗口缩略图与高分截图。 | Dock 预览优雅降级为应用图标 + 窗口卡片，绝不崩溃。 |

---

## 关于本项目与分发方式

- **自用起步、按现状分享**：**almost** 最初是作者为自己的 Apple Silicon 日常效率流打造的原生工具箱，因顺手而基于 MIT 协议免费开源分享给同好。项目按「现状（AS IS）」提供，不承诺商业级售后（欢迎符合原生轻量定位的 PR）。
- **源码本地编译（无公证弹窗误会）**：作为个人免费开源项目，本项目未购买付费 Apple 开发者公证证书，因此以零外部依赖的干净源码方式发布。任何 macOS 26+ Apple Silicon Mac 只需运行 `./scripts/build-app.sh --install`，即可在数秒内完成本地编译、稳定自签名并安装至「应用程序」。

---

## 独立性、音频与商标免责声明

- **快门音频资源**：`Sources/almost/Resources/ShutterSounds/` 下的全部 11 组相机快门录音均为公共领域 **CC0** 音频素材。
- **无官方关联声明**：**almost** 是一款 100% 独立原创开源软件，与 Apple Inc.、Hasselblad、Fujifilm、Leica、Canon、Polaroid、Olympus、Nikon、Sony、Rollei 或任何用于兼容避让说明的第三方软件均无任何官方关联、赞助或背书关系。

---

## 请我喝杯咖啡

**almost** 基于 MIT 协议完全免费开源。如果它让你的 Mac 菜单栏日常体验更顺手了一点，欢迎随缘请我喝杯咖啡：

- **USDT (TRC20)**：`TGxRzitV26HPjcTXzZCjGjUnGpBnQvGC34`

<details>
<summary>展开收款二维码（USDT · TRC20）</summary>
<br>
<img src="docs/assets/support-usdt-trc20.png" alt="USDT TRC20 收款码" width="180" />
</details>

---

## 开源协议

基于 [MIT License](LICENSE) 开源发布。

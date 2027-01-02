<div align="center">

<img src="docs/media/hero-zh.jpg" width="100%" alt="ScreenDial 双屏联动示意图">

**用 Mac 的亮度键控制两块屏幕，在菜单栏切换 HiDPI 和刷新率。**

[English](README.md) · **简体中文**

[![Build](https://github.com/vlv-squid/ScreenDial/actions/workflows/release.yml/badge.svg)](https://github.com/vlv-squid/ScreenDial/actions/workflows/release.yml)
![Platform](https://img.shields.io/badge/macOS-15%2B%20%7C%20Apple%20Silicon-16181d?logo=apple)
![Swift](https://img.shields.io/badge/Swift-AppKit%20%2B%20SwiftUI-F05138?logo=swift&logoColor=white)
[![License: MITNC-1.1](https://img.shields.io/badge/License-MITNC--1.1-red.svg)](LICENSE)

[下载 DMG 安装包](https://github.com/vlv-squid/ScreenDial/releases/latest) · [核心功能](#核心功能) · [安装与快速开始](#安装与快速开始) · [本地构建](#本地构建) · [更新记录](CHANGELOG.md) · [反馈问题](https://github.com/vlv-squid/ScreenDial/issues/new/choose)

[中文官网](https://vlv-squid.github.io/ScreenDial/zh/) · [24 秒演示](https://vlv-squid.github.io/ScreenDial/zh/#demo) · [v3.13.0](https://github.com/vlv-squid/ScreenDial/releases/tag/v3.13.0)

</div>

---

## 3.13.0 · 组合记忆、菜单定制与预设副本

![菜单定制](docs/media/settings-zh.png)

- **记住桌面**　连接多台显示器，应用排列后点「记住组合」。启动、唤醒或重连时会等待连接稳定，按设备身份、数量和逻辑尺寸匹配排列与主屏。相同组合只保留一份记录。已记住的组合在确认新排列后更新。进入「自动恢复」可暂停或忘记记录。此功能不调整旋转或分辨率，独立于参数预设恢复。
- **定制菜单**　在「菜单定制」内用上下箭头调整顺序，用开关隐藏功能。下次打开即生效。按住 Option 打开菜单可临时显示隐藏的可用项，设置和退出始终保留。
- **复用预设**　铅笔用于改名，叠加图标用于复制。副本可单独保存、应用、删除或设为恢复目标。最初三个预设的快捷键保持不变。

开发验证可运行 `zsh Scripts/test.sh`。仅在单内屏 Mac 上手动运行 `zsh Scripts/test-layout.sh`，它会临时添加虚拟显示器、切换主屏并测试重连，期间可能移动窗口。

<details>
<summary>多屏设置、按键授权、HDR 与硬件实测记录</summary>

## 多屏排列与预设

![显示器排列面板](docs/layout-312.png)

在「设置 → 显示器」点「识别」显示屏幕编号。拖动预览中的屏幕使边缘相接，用主屏菜单指定白条所在的屏幕，再点「应用排列」。也可在菜单栏展开目标屏幕，点「设为主屏」。请在 15 秒内确认，否则尝试恢复原排列。

保存预设时会记录外屏旋转、布局和主屏。旧预设可正常读取，重新保存即可补齐这些信息。手动应用时才会恢复方向和排列。镜像、身份重复、未激活或连接组合不一致时不会套用布局。

## 独立亮度键助手与外屏旋转

1. 在「设置 → 键盘快捷键」开启软件亮度跟随，点击「启用独立助手」。
2. 将 Finder 选中的 **ScreenDialKeys.app** 加到「系统设置 → 隐私与安全性 → 输入监控」，允许后重新打开 ScreenDial。看到「独立助手已连接」即可。
3. 正常替换主程序即可升级。已授权的助手保存在 `~/Library/Application Support/ScreenDial/ScreenDialKeys.app`。请保留该文件和应用偏好设置。

助手只传递亮度方向和连接状态。关闭跟随、拔掉所有外屏、启用完整接管或退出主程序后，助手停止。仅在第一次迁移时需单独授权；助手本身被替换、系统重置权限等情况仍可能需要授权。完整接管依赖主程序的辅助功能权限，不在此次迁移范围内。

**旋转**　在菜单栏展开外屏控制，或进入「设置 → 显示器」，选择 0°、90°、180° 或 270°。确认保留后生效，15 秒未确认会尝试恢复原方向。内屏、镜像、重复身份及不支持的配置不提供直接切换。该功能依赖 macOS 私有接口。

实测 Mac mini M4 与小米 G Pro 27U 在 90°、180°、270° 下均保持 160 Hz 和 HDR10 10 bit。三次测试均在未确认后自动回到原来的 0° 横屏。

## 3.10.0 · 软件亮度跟随系统按键

**设置 → 键盘快捷键 → 软件亮度跟随系统亮度键** 默认开启。在外屏使用软件调光时，F1/F2 按设置的步长调整 20% 到 100% 的亮度。使用标准功能键布局时可能需要配合 Fn。

- 仅跟随模式保留系统音量、静音和内屏亮度处理，遵循当前鼠标、固定显示器或多屏同步目标。完整接管开启并生效时由它处理，避免重复调节。
- 内屏的 HDR 播放由 macOS 自动管理，当前 EDR 余量不是 HDR 开关。

### 单击与权限

| 操作 | 默认步长下的预期结果 |
| --- | --- |
| 轻点调暗一次 | 100% → 95% |
| 保持按住或收到重复事件 | 跟随模式不自动连发 |
| 松开后再次轻点调亮 | 95% → 100% |

在「键盘快捷键」里查看最近收到的亮度键。没有提示时先检查权限和目标显示器。已有提示但亮度不变时，请确认外屏正在使用软件调光，且亮度未达到上下限。完整接管模式使用独立的辅助功能权限。

> **升级提示**　3.10.0 使用临时签名，macOS 可能要求重新授权。升级前先退出旧版，替换应用后保留一份安装副本。若权限开关已打开但仍无响应，在「输入监控」中选中旧条目并点减号，拖入当前使用的 ScreenDial.app，启用后退出并重开。

实测环境为 Mac mini M4、蓝牙妙控键盘与小米 G Pro 27U。单独轻点一次调暗，菜单与软件亮度曲线均从 100% 变为 95%，保持 12 秒未继续下降。软件调光不会修改显示器背光。

## 3.9.0 · HDR10 与 SDR

展开外接显示器，在菜单栏选 **高动态范围**，或打开 **设置 → 显示器 → HDR**。切换时可能短暂黑屏。看到正常画面后选择「保留」，15 秒内未确认会尝试恢复原输出。

- 菜单读取实际输出信号。EDR 余量和 macOS 的 HDR 偏好可能与当前信号不同。
- 仅匹配相同分辨率、刷新率、VRR 状态和编码的模式，优先保留色深。镜像、设备标识冲突或无兼容模式时不提供直接开关。
- HDR10 和 SDR 独立记忆软件亮度与对比度。重新保存预设即可记录输出格式。旧预设继续沿用当前格式。唤醒或重连自动套用时只做回读验证，不弹确认框。
- 使用系统私有接口，macOS 更新可能影响兼容性。已在 Mac mini M4 与 REDMI G Pro 27U 的 HDMI 4K 160 Hz 固定刷新、10 位 4:4:4 链路验证。

## 3.8.0 · 外屏控制自动适配

ScreenDial 会分别检测亮度、对比度和屏幕音量。首次连接请等待检测完成，连续三轮读取失败的项目会单独切换。

| 外屏响应 | 菜单中的控制 |
| --- | --- |
| DDC/CI 可用 | 直接调节对应的硬件参数 |
| 亮度或对比度不可读 | 使用软件亮度（20–100%）或软件对比度（70–130%），100% 为原始值 |
| 屏幕音量不可读 | 隐藏该行，保留可用的 Mac 音量控制。系统音量不会改变显示器内置扬声器的音量设置 |

软件调光可能影响 HDR 动态范围。更换线缆或启用 DDC/CI 后，打开 **色彩与色域 → 重新检测硬件控制**。命令行参数 `--check-controls` 可只读检查当前路径。

**REDMI G Pro 27U（实验性）** 在已验证的 XMI 产品 ID 10163 上，可通过 **色彩与色域 → 小米遥控** 手动输入显示器的 Bonjour 主机名（`MiTV-….local`）。可使用 `dns-sd -B _airkan._tcp local.` 查找设备，再用 `dns-sd -L "设备名称" _airkan._tcp local.` 查看主机名。仅在可信局域网使用。该功能默认关闭，使用明文 HTTP 模拟遥控器音量键，不接管快捷键或预设。

## 让两块屏幕一起调亮

1. 在外接显示器的实体菜单里打开 DDC/CI，并确认 ScreenDial 可以调节它的亮度。
2. 打开 **设置 → 键盘快捷键**，启用原生功能键接管，按提示授予辅助功能权限，选择多屏同步。
3. 按 F1 或 F2 试调亮度。调好后，打开 **配置预设**，把每块屏幕的参数保存到办公、阅读或影音。

<img src="docs/presets-zh.png" width="760" alt="配置预设页中两块屏幕的办公、阅读和影音参数">

</details>

## 核心功能

| 类别 | 能力 |
| --- | --- |
| **显示模式与 HiDPI** | 菜单栏连续缩放滑块、HiDPI / 标准切换、刷新率切换、常用分辨率收藏、切换后 **15 秒确认与自动回滚**、**通用 HiDPI 配置派生**（首次写入自动备份 + 一键恢复）与显示器自定义别名 |
| **硬件控制（DDC/CI）** | 内屏亮度、软件对比度与内置扬声器音量；外屏 DDC/CI 亮度、对比度与音量，支持 **高频突发指令合并**、任意满量程换算、滚轮微调及重复标识自动保护 |
| **色彩、色域与 HDR** | 统一 `ColorEngine` 色彩管线（超低亮度 `20–100%`、对比度、暖色温、Gamma、RGB 增益，退出自动恢复）；**显示器 RGB ICC 色域快捷切换**（`Display P3`、`sRGB`、`Adobe RGB`、`DCI-P3`、`Rec.709`、`Rec.2020` 等）；外屏 **DDC `0x14` 硬件色彩预设与 `0x16/0x18/0x1A` RGB 增益**；公开 API **HDR/EDR 状态检测** |
| **原生功能键与快捷键** | 可选接管 `F1/F2/F10–F12`（鼠标所在外屏并保留内屏系统原生、固定显示器、多屏同步）；另备可自由录制的全局快捷键（含冲突检查与录制期间暂停拦截） |
| **HUD、预设与恢复** | 目标屏幕底部原生材质 HUD（不抢焦点、不拦截点击）；办公 / 阅读 / 影音预设按屏隔离失败重试；唤醒与重连自动恢复；脱敏「诊断与关于」页面 |
| **轻量与安全更新** | 纯 Swift 多文件构建（无需 Xcode 工程，零第三方依赖）；内置 GitHub Releases 自动更新检查、进度下载、**`SHA256SUMS` / 包标识 / 版本号 / `codesign` 校验**、原子替换与失败回滚 |

<div align="center">

| 显示器、色域与 HDR | 睡眠唤醒与重连恢复 |
| :---: | :---: |
| <img src="docs/displays-zh.png" width="372" alt="显示器设置页，含 ColorEngine 滑块、ICC 色域切换与 HDR 状态"> | <img src="docs/recovery-zh.png" width="372" alt="唤醒与重连时恢复预设"> |

| 亮度 HUD | 音量 HUD |
| :---: | :---: |
| <img src="docs/brightness.png" width="320" alt="外屏亮度浮窗"> | <img src="docs/sound.png" width="320" alt="外屏音量浮窗"> |

</div>

## 安装与快速开始

### Homebrew

[安装与卸载说明](https://github.com/vlv-squid/homebrew-screendial)

```sh
brew install --cask vlv-squid/screendial/screendial
```

退出 ScreenDial 后更新

```sh
brew update && brew upgrade --cask screendial
```

这是项目维护的第三方 Tap。若已有手动安装版，先退出并将旧应用移出应用程序目录备份，避免重复安装。后续请统一用 Homebrew 更新。临时签名版本未经 Apple 公证，首次打开仍可能被拦截，请先核实来源。

### DMG 安装包（推荐）

1. 前往 [Releases](https://github.com/vlv-squid/ScreenDial/releases/latest) 下载 `ScreenDial-<version>-arm64.dmg` 与 `SHA256SUMS`。
2. *（可选）* 校验下载完整性：
   ```sh
   shasum -a 256 -c SHA256SUMS --ignore-missing
   ```
3. 退出旧版后打开 DMG，将 **ScreenDial.app** 拖入 **Applications**。
4. 当前为临时签名（未 Apple 公证），如遇提示请在「系统设置 → 隐私与安全性」中放行，或审阅源码后本地构建。

> 每个 Release 同时附带 `ScreenDial-<version>-arm64.zip`，供应用内自动更新与免挂载升级使用。

### 快捷键与权限

<div align="center">
<img src="docs/shortcuts-zh.png" width="720" alt="快捷键录制、控制目标、调节步长和 HUD 开关">
</div>

| 默认快捷键 | 功能 |
| --- | --- |
| `⌃⌥⌘ ↑ / ↓` | 增减亮度 |
| `⌃⌥⌘ ← / →` | 降低或提高音量 |
| `⌃⌥⌘ 1 / 2 / 3` | 办公 / 阅读 / 影音预设 |
| `⌃⌥⌘ ,` | 打开设置 |

- **原生功能键（`F1/F2/F10–F12`）**：默认关闭。在「ScreenDial 设置 → 键盘快捷键」开启后，按引导授予「辅助功能」权限即可；默认模式下鼠标停在内屏时保留 macOS 原生响应，避免重复调节。

## 兼容性与安全说明

| 功能 | 说明 |
| --- | --- |
| **外屏 DDC/CI** | 按厂商、产品和序列号与 `DCPAVServiceProxy` 唯一匹配；检测到重复标识或镜像冲突时自动暂停写入。单外屏已实测，多外屏已完成匹配与路由模拟测试，欢迎更多实机反馈。 |
| **色域切换（ICC）与 DDC `0x14`** | 按 `ColorSync` 头文件签名（`mntr` + `RGB `）严格过滤，剔除 CMYK、灰度与滤镜配置，支持一键恢复系统默认；DDC `0x14` 具体档位含义随显示器固件而异，仅在探测确认支持时显示。 |
| **HDR 与软件色彩** | 支持匹配模式的 HDR10 / SDR 切换与 EDR 余量检测。软件色彩通过统一 Gamma 管线合成，恢复或退出时调用 `CGDisplayRestoreColorSyncSettings()` 以减少与夜览/原彩冲突。 |
| **自定义 / 通用 HiDPI** | 两组验证型号保留精确参数；其余型号按原生像素比例（`gcd`）派生实验性配置。写入 `/Library/Displays` 需管理员授权与重启，**首次写入自动备份至 `/Library/Application Support/ScreenDial`**，可从「显示模式 → 一键恢复原始 HiDPI 配置…」还原。 |
| **更新与签名** | 当前使用临时签名，未做 Apple 公证。应用内更新严格校验 `SHA256SUMS`、包标识、版本号与 `codesign --verify --strict --deep`。 |

## 本地构建

环境要求：Apple Silicon、macOS 15+、Xcode Command Line Tools（开发验证于 macOS 27、Swift 6.4）。

```sh
git clone https://github.com/vlv-squid/ScreenDial.git
cd ScreenDial
zsh Scripts/test.sh     # 零硬件写入多文件回归测试
zsh Scripts/build.sh    # 多文件 swiftc 编译并临时签名 ScreenDial.app
zsh Scripts/package.sh  # 生成 dist/ 下的 DMG、ZIP 与 SHA256SUMS
open ScreenDial.app
```

只读硬件与 HDR 诊断（不含序列号）：

```sh
./ScreenDial.app/Contents/MacOS/ScreenDial --diagnose
```

## 项目结构

```text
Sources/
  App/        # main.swift、ScreenDial.swift、Controls.swift
  Hardware/   # Hardware.swift、ColorEngine.swift、MediaKeys.swift
  Features/   # Studio.swift、Updater.swift
Tests/        # Tests.swift（零硬件写入回归测试）
Scripts/      # Icon.swift、build.sh、test.sh、package.sh
docs/         # 应用图标与 README 截图
```

## 版本历史与路线图

- **V3.4**：核心稳定性与性能优化、DDC 指令合并、原生功能键、通用 HiDPI 派生、GitHub Releases 自动更新与 DMG 安装包
- **V3.5**：目录重组与多文件编译、统一色彩引擎、HDR/EDR 状态检测、独立「显示器」设置页与 `MITNC-1.1` 发布包
- **V3.6**：色域/色彩空间快捷切换（显示器 RGB ICC 筛选）、外屏 DDC `0x14` 硬件色彩预设与 RGB 增益调节、显示器自定义名称
- **V3.7**：应用内中英文实时切换（跟随系统 / 简体中文 / English，侧边栏 `中/EN` 一键切换）、修复侧边栏底部白边与全页像素级对齐（`820×620`）
- **V4.0+**：菜单栏定制、输入源切换与自动化规则

## License

**Source available under [MIT + No Capture License (MITNC-1.1)](LICENSE) (`LicenseRef-MITNC-1.1`).** This is a source-available license, not OSI open source. All text and data mining rights are reserved (including EU Directive 2019/790 Art. 4(3)), and rights are excluded for Excluded Parties as defined in Section 2 of [LICENSE](LICENSE).

Copyright (c) 2026 vlv-squid. [MITNC-1.1 upstream source](https://github.com/the-shop/mitnc/blob/v1.1/LICENSE).

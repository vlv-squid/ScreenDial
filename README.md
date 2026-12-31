<div align="center">

<img src="docs/icon.png" width="116" height="116" alt="ScreenDial App Icon">

# ScreenDial

**轻量、原生、零第三方依赖的 macOS 菜单栏显示器管理工具**

[![Build](https://github.com/vlv-squid/ScreenDial/actions/workflows/release.yml/badge.svg)](https://github.com/vlv-squid/ScreenDial/actions/workflows/release.yml)
![Platform](https://img.shields.io/badge/macOS-15%2B%20%7C%20Apple%20Silicon-16181d?logo=apple)
![Swift](https://img.shields.io/badge/Swift-AppKit%20%2B%20SwiftUI-F05138?logo=swift&logoColor=white)
[![License: MITNC-1.1](https://img.shields.io/badge/License-MITNC--1.1-red.svg)](https://github.com/the-shop/mitnc/blob/v1.1/LICENSE)

[下载 DMG 安装包](https://github.com/vlv-squid/ScreenDial/releases/latest) · [功能亮点](#核心功能) · [本地构建](#本地构建) · [更新记录](CHANGELOG.md) · [反馈问题](https://github.com/vlv-squid/ScreenDial/issues/new/choose)

<br>

<img src="docs/presets.png" width="760" alt="ScreenDial 设置窗口，按屏幕保存办公、阅读及影音参数">

</div>

---

在菜单栏切换 HiDPI 与刷新率，用 **原生 F1/F2/F10–F12 功能键** 或自定义快捷键调节每块屏幕的亮度与音量；为办公、阅读、影音分别保存双屏配置，并在唤醒或重连后自动恢复。

## 核心功能

| 类别 | 能力 |
| --- | --- |
| **显示模式 & HiDPI** | 菜单栏连续缩放滑块、HiDPI / 标准切换、刷新率切换、常用分辨率收藏、切换后 **15 秒确认与自动回滚**、**通用 HiDPI 配置派生**（首次写入自动备份，支持一键恢复） |
| **硬件控制** | 内屏亮度 / 软件对比度 / 内置扬声器音量；外屏 DDC/CI 亮度、对比度与音量，支持 **高频突发指令合并**、任意满量程换算及滚轮微调 |
| **原生功能键 & 快捷键** | 可选接管 `F1/F2/F10–F12`（鼠标所在外屏、固定显示器、多屏同步），内屏默认保留系统原生控制；另备可自由录制的全局快捷键（含冲突检测与暂停拦截） |
| **HUD 与预设恢复** | 目标屏幕底部原生材质 HUD（不抢焦点、不拦截点击）；办公 / 阅读 / 影音预设按屏隔离失败重试，唤醒与重连自动恢复 |
| **轻量与安全更新** | 零第三方依赖原生 Swift 构建；内置 GitHub Releases 自动更新检查、进度下载、**SHA256 与签名校验**、原子替换与失败回滚 |

<div align="center">

| 亮度 HUD | 音量 HUD |
| :---: | :---: |
| <img src="docs/brightness.png" width="320" alt="外屏亮度浮窗"> | <img src="docs/sound.png" width="320" alt="外屏音量浮窗"> |

</div>

## 安装与快速开始

### 方式一：DMG 安装包（推荐）

1. 前往 [Releases](https://github.com/vlv-squid/ScreenDial/releases/latest) 下载 `ScreenDial-<version>-arm64.dmg` 与 `SHA256SUMS`。
2. （可选）校验下载完整性：
   ```sh
   shasum -a 256 -c SHA256SUMS --ignore-missing
   ```
3. 打开 DMG，将 **ScreenDial.app** 拖入 **Applications**（升级前请先退出旧版）。
4. 若提示未公证（当前为临时签名），在「系统设置 → 隐私与安全性」中放行，或审阅源码后本地构建。

> Release 中同时提供 `ScreenDial-<version>-arm64.zip`，用于应用内自动更新与免挂载升级。

### 方式二：快捷键与权限

<div align="center">
<img src="docs/shortcuts.png" width="720" alt="快捷键录制、控制目标、调节步长和 HUD 开关">
</div>

| 默认快捷键 | 功能 |
| --- | --- |
| `⌃⌥⌘ ↑ / ↓` | 增减亮度 |
| `⌃⌥⌘ ← / →` | 降低或提高音量 |
| `⌃⌥⌘ 1 / 2 / 3` | 办公 / 阅读 / 影音预设 |
| `⌃⌥⌘ ,` | 打开设置 |

- **原生功能键（F1/F2/F10–F12）**：默认关闭。在「ScreenDial 设置 → 键盘快捷键」开启后，按引导授予「辅助功能」权限即可；鼠标停在内屏时默认保留 macOS 原生响应，避免重复调节。

## 兼容性与恢复

| 功能 | 说明 |
| --- | --- |
| **外屏 DDC/CI** | 按厂商、产品和序列号与 `DCPAVServiceProxy` 唯一匹配；检测到重复标识或镜像冲突时自动暂停写入。单外屏已实测，多外屏已完成匹配与路由模拟测试，仍欢迎更多实机反馈。 |
| **自定义 / 通用 HiDPI** | 两组验证型号使用精确档案；其余型号按原生显示比例（`gcd`）派生实验性配置。写入 `/Library/Displays` 需管理员授权与重启，**首次写入自动备份至 `/Library/Application Support/ScreenDial`**，可从「显示模式 → 一键恢复原始 HiDPI 配置…」还原。 |
| **色彩与接口** | 硬件亮度/音量依赖非公开 `DisplayServices` / `IOAVService` 接口；内屏软件对比度修改 Gamma 曲线，可能与夜览或色彩管理工具冲突。 |
| **更新与签名** | 当前使用临时签名（未 Apple 公证）。应用内更新会严格校验 `SHA256SUMS`、包标识、版本号与 `codesign --verify --strict --deep`。未来接入 Developer ID 后可平滑迁移至 Sparkle 2 EdDSA 更新。 |

## 本地构建

环境要求：Apple Silicon、macOS 15+、Xcode Command Line Tools（开发验证于 macOS 27、Swift 6.4）。

```sh
git clone https://github.com/vlv-squid/ScreenDial.git
cd ScreenDial
zsh test.sh        # 零硬件写入回归测试
zsh build.sh       # 编译并临时签名 ScreenDial.app
zsh package.sh     # 生成 dist/ 下的 DMG、ZIP 与 SHA256SUMS
open ScreenDial.app
```

只读硬件诊断（不打印序列号）：

```sh
./ScreenDial.app/Contents/MacOS/ScreenDial --diagnose
```

## 路线图

- **V3.4**：核心稳定性与性能优化、DDC 指令合并、原生功能键、通用 HiDPI 派生、GitHub Releases 自动更新与 DMG 安装包
- **V3.5**：全新设置侧边栏、菜单栏定制、中英文国际化
- **V3.6+**：显示器排列/旋转/主屏切换、输入源切换、自定义自动化规则与快捷指令

## License

**Source available under [MIT + No Capture License (MITNC-1.1)](LICENSE) (`LicenseRef-MITNC-1.1`).** This is a source-available license, not OSI open source. All text and data mining rights are reserved (including EU Directive 2019/790 Art. 4(3)), and rights are excluded for Excluded Parties as defined in Section 2 of [LICENSE](LICENSE).

Copyright (c) 2026 vlv-squid. [MITNC-1.1 upstream source](https://github.com/the-shop/mitnc/blob/v1.1/LICENSE).

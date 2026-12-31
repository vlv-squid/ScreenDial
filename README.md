<div align="center">

# ScreenDial

**在 Mac 菜单栏调节每块屏幕**

[![Build](https://github.com/vlv-squid/ScreenDial/actions/workflows/release.yml/badge.svg)](https://github.com/vlv-squid/ScreenDial/actions/workflows/release.yml)
![platform](https://img.shields.io/badge/macOS-Apple%20Silicon-16181d?logo=apple)
![Swift](https://img.shields.io/badge/Swift-AppKit%20%2B%20SwiftUI-F05138?logo=swift&logoColor=white)

[下载最新版本](https://github.com/vlv-squid/ScreenDial/releases/latest) · [构建指南](#本地构建) · [更新记录](CHANGELOG.md) · [反馈问题](https://github.com/vlv-squid/ScreenDial/issues/new/choose)

<img src="docs/presets.png" width="760" alt="ScreenDial 设置窗口，按屏幕保存办公、阅读及影音参数">

</div>

在菜单栏切换 HiDPI 和刷新率，用键盘调节鼠标所在屏幕的亮度和音量。为办公、阅读和影音分别保存一套双屏配置，唤醒时恢复选定的预设。

| 亮度反馈 | 音量反馈 |
|:--:|:--:|
| ![外屏亮度浮窗](docs/brightness.png) | ![外屏音量浮窗](docs/sound.png) |

浮窗出现在目标屏幕底部，约 1.25 秒后隐藏。它不会接收点击或抢走当前应用的键盘焦点。

## 快速开始

1. 从 [Releases](https://github.com/vlv-squid/ScreenDial/releases) 下载 Apple Silicon 压缩包和校验文件。在同一目录运行 `shasum -a 256 -c SHA256SUMS`。
2. 退出旧版后将解压的 ScreenDial.app 移至「应用程序」。应用采用临时签名，未在 Apple 公证。也可以审阅源码后本地构建。
3. 点击菜单栏的屏幕图标，展开显示器名称。首次连接外屏时，等待读取 DDC/CI 参数。
4. 在「ScreenDial 设置 → 键盘快捷键」点击要替换的组合，按下新组合或 F 键，Esc 取消。用「自动恢复」选择唤醒和重连策略。

<div align="center">
<img src="docs/shortcuts.png" width="720" alt="快捷键录制、控制目标、调节步长和 HUD 开关">
</div>

| 默认快捷键 | 功能 |
| --- | --- |
| ⌃⌥⌘ ↑ / ↓ | 增减亮度 |
| ⌃⌥⌘ ← / → | 降低或提高音量 |
| ⌃⌥⌘ 1 / 2 / 3 | 办公、阅读、影音 |
| ⌃⌥⌘ , | 打开设置 |

## 本地构建

Apple Silicon，构建目标 macOS 15+。开发环境为 macOS 27、Swift 6.4。安装 Xcode Command Line Tools 后执行以下命令，无需第三方运行库。

```sh
git clone https://github.com/vlv-squid/ScreenDial.git
cd ScreenDial
zsh test.sh
zsh build.sh
open ScreenDial.app
```

## 兼容性与恢复

| 功能 | 范围 |
|---|---|
| HiDPI / 刷新率 | 由系统枚举。切换分辨率后请在 15 秒内确认，否则尝试恢复。 |
| 外屏 DDC/CI | 按厂商、产品和序列号匹配。遇到标识重复或无法确定目标时跳过硬件写入。单外屏已实测，多外屏只做了匹配逻辑测试。 |
| 亮度和音量 | 内屏音量控制内置扬声器，不切换音频输出。外屏需要开启 DDC/CI，部分扩展坞无法转发。预设及快捷键仅支持满量程 100。 |
| 自动恢复 | 默认恢复办公预设。可单独关闭唤醒与重连恢复。实际睡眠、热插拔仍需更多验证。 |

**自定义 HiDPI** 仅开放给代码中验证过的两组型号。安装需管理员授权，会替换对应型号的显示覆盖文件，影响同型号屏幕。首次写入会备份到 `/Library/Application Support/ScreenDial`。如需还原，请在卸载前从「显示模式 → 缩放与自定义 HiDPI → 恢复原配置」操作并重启。日常切换已有模式无需管理员权限。

硬件控制依赖非公开接口，系统更新后可能失效。内屏对比度使用软件曲线，可能与色彩管理工具冲突。预设和偏好均保存在本机。

## 开发与发布

- 提交前运行 `zsh test.sh`。该脚本不会写入显示器。通过 `zsh package.sh` 在 dist 目录生成应用 ZIP 和 SHA256SUMS。
- 拉取请求仅测试和构建。维护者在主分支更新 VERSION 与 CHANGELOG.md 后，GitHub Actions 验证构建并发布对应版本，已有版本跳过。也可从 Actions 页面手动触发。
- 提交问题时请注明设备和连接方式，隐去序列号等个人信息。

## License

**Source available under [MIT-No-Claude 2.0 (draft)](LICENSE). Use with Claude, including Claude Code, is prohibited without written authorization.** This is a restricted license, not standard MIT.

Copyright (c) 2026 vlv-squid. [MNC-2.0 draft source](https://github.com/Lucas8888-admin/MIT-No-Claude/blob/HEAD/LICENSE).
